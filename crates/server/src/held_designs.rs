//! The designs the server holds in memory (decision work-from-memory): each read whole on its first request, one query
//! per table, then kept current from the log after every ring of the bell, the turns after the number held read in
//! order (decision bell-catch-up). A ring that skips a number reloads the design; so does the bell coming back after a
//! break. The changes of the turns since it was read are kept, so the canvas asks for what changed after the number it
//! holds and is answered from memory; asked from before that, it is told to read the design again (a gap).

use std::collections::{BTreeMap, BTreeSet, HashMap, VecDeque};
use std::sync::Arc;

use schema_forge_core::Shape;
use schema_forge_store::{Account, Store, StoreError};
use tokio::sync::RwLock;
use uuid::Uuid;

use crate::design_links::Links;
use crate::design_rows::{Change, ChangeAction, DesignRow, DesignSummary, DesignView};

/// How many turns' changes a held design keeps; asked from before them, the canvas reads the design again.
const KEPT_TURNS: usize = 1000;

/// A design held in memory.
pub(crate) struct Held {
    /// Every row the canvas draws, current to `view.summary.seq`.
    pub view: DesignView,
    /// The design's main branch, where the canvas's changes are made.
    pub main: Uuid,
    /// The kinds of object of its engine that have columns: what the shape draws.
    pub drawn: BTreeSet<String>,
    /// The number the design was read at: changes after it are kept, from it back are a gap.
    pub read_at: i32,
    /// The changes of each turn since the design was read, in commit order.
    pub log: VecDeque<(i32, Vec<Change>)>,
    /// The shape, worked out at the number it holds.
    pub shape: Option<(i32, Arc<Shape>)>,
    /// Every object's SQL, written at the number it holds.
    pub sql: Option<(i32, Arc<BTreeMap<Uuid, String>>)>,
    /// The number of the newest turn that changed anything but `ui`'s rows: links older than it are worked out again.
    pub model_at: i32,
    /// The design's links, as last worked out or read (`crates/server/src/design_links.rs`).
    pub links: Option<Arc<Links>>,
}

/// What the canvas is told when it asks for the changes after a number.
pub(crate) enum Since {
    /// Every change after it, and the number they reach.
    Changes(i32, Vec<Change>),
    /// The number is older than memory holds: read the design again.
    Gap(i32),
}

/// Every design held.
#[derive(Default)]
pub(crate) struct HeldDesigns {
    held: RwLock<HashMap<Uuid, Arc<RwLock<Held>>>>,
}

/// Reads a design whole, in one snapshot: its summary, its main branch, the kinds its shape draws, and every row.
async fn read(store: &Store, design: Uuid) -> Result<Option<Held>, StoreError> {
    store
        .read(&Account::Service, async |tx| {
            let Some(row) = tx
                .query_opt(
                    "SELECT d.id, d.name, d.engine, d.engine_version, d.flavor, \
                     coalesce((SELECT max(seq) FROM cortex.turns t WHERE t.design = d.id), 0), \
                     (SELECT id FROM cortex.branches b WHERE b.design = d.id AND b.name = 'main') \
                     FROM cortex.designs d WHERE d.id = $1",
                    &[&design],
                )
                .await?
            else {
                return Ok(None);
            };
            let summary = DesignSummary {
                id: row.get(0),
                name: row.get(1),
                engine: row.get(2),
                version: row.get(3),
                flavor: row.get(4),
                seq: row.get(5),
            };
            let drawn = tx
                .query(
                    "SELECT kind FROM cortex.object_kinds WHERE engine = $1 AND has_columns",
                    &[&summary.engine],
                )
                .await?
                .iter()
                .map(|r| r.get::<_, String>(0))
                .collect();
            let main: Uuid = row.get(6);
            let read_at = summary.seq;
            // the newest turn that changed anything but ui's rows: its links are current only from it on
            let model_at: i32 = tx
                .query_one(
                    "SELECT coalesce(max(t.seq), 0) FROM cortex.row_changes r \
                     JOIN cortex.operations o ON o.id = r.operation JOIN cortex.turns t ON t.id = o.turn \
                     WHERE r.design = $1 AND r.tab NOT LIKE 'ui.%' AND t.seq IS NOT NULL",
                    &[&design],
                )
                .await?
                .get(0);
            let view = DesignView::read(tx, summary).await?;
            Ok(Some(Held {
                view,
                main,
                drawn,
                read_at,
                log: VecDeque::new(),
                shape: None,
                sql: None,
                model_at,
                links: None,
            }))
        })
        .await
}

/// Every design, as the canvas lists them.
pub(crate) async fn list(store: &Store) -> Result<Vec<DesignSummary>, StoreError> {
    store
        .read(&Account::Service, async |tx| {
            Ok(tx
                .query(
                    "SELECT d.id, d.name, d.engine, d.engine_version, d.flavor, \
                     coalesce((SELECT max(seq) FROM cortex.turns t WHERE t.design = d.id), 0) \
                     FROM cortex.designs d ORDER BY d.name, d.id",
                    &[],
                )
                .await?
                .iter()
                .map(|row| DesignSummary {
                    id: row.get(0),
                    name: row.get(1),
                    engine: row.get(2),
                    version: row.get(3),
                    flavor: row.get(4),
                    seq: row.get(5),
                })
                .collect())
        })
        .await
}

/// One committed turn, as the server follows it: its number, the rows it changed that the canvas draws, and whether it
/// changed anything but `ui`'s rows (the model, or an engine's own rows, such as a body).
struct Followed {
    seq: i32,
    changes: Vec<Change>,
    model: bool,
}

/// The committed turns after `after`, in commit order: each turn that changed a row, with the rows the canvas draws.
async fn changes_after(store: &Store, design: Uuid, after: i32) -> Result<Vec<Followed>, StoreError> {
    let rows = store
        .read(&Account::Service, async |tx| {
            Ok(tx
                .query(
                    "SELECT t.seq, r.tab, r.action, r.before, r.after FROM cortex.row_changes r \
                     JOIN cortex.operations o ON o.id = r.operation JOIN cortex.turns t ON t.id = o.turn \
                     WHERE r.design = $1 AND t.seq > $2 ORDER BY t.seq, r.id",
                    &[&design, &after],
                )
                .await?)
        })
        .await?;
    let mut out: Vec<Followed> = Vec::new();
    for row in rows {
        let (seq, table, action): (i32, String, String) = (row.get(0), row.get(1), row.get(2));
        if out.last().is_none_or(|f| f.seq != seq) {
            out.push(Followed {
                seq,
                changes: Vec::new(),
                model: false,
            });
        }
        if !table.starts_with("ui.")
            && let Some(f) = out.last_mut()
        {
            f.model = true;
        }
        let action = match action.as_str() {
            "insert" => ChangeAction::Insert,
            "update" => ChangeAction::Update,
            "delete" => ChangeAction::Delete,
            other => {
                return Err(StoreError::Invalid(format!(
                    "a row change of an action not known: {other}"
                )));
            }
        };
        let image: Option<serde_json::Value> = if action == ChangeAction::Delete {
            row.get(3)
        } else {
            row.get(4)
        };
        let Some(image) = image else { continue };
        let Some(parsed) = DesignRow::from_image(&table, image) else {
            continue;
        };
        let row = parsed.map_err(|e| StoreError::Invalid(format!("a logged row of {table}: {e}")))?;
        if let Some(f) = out.last_mut() {
            f.changes.push(Change {
                turn_seq: seq,
                action,
                row,
            });
        }
    }
    Ok(out)
}

impl HeldDesigns {
    /// A design, read on its first request; `None` when there is no such design.
    pub(crate) async fn get(&self, store: &Store, design: Uuid) -> Result<Option<Arc<RwLock<Held>>>, StoreError> {
        if let Some(held) = self.held.read().await.get(&design) {
            return Ok(Some(held.clone()));
        }
        let Some(held) = read(store, design).await? else {
            return Ok(None);
        };
        let mut all = self.held.write().await;
        Ok(Some(
            all.entry(design).or_insert_with(|| Arc::new(RwLock::new(held))).clone(),
        ))
    }

    /// A turn of `design` numbered `seq` committed: a held design takes the turns after the number it holds, in order,
    /// or is read again when the ring skipped a number. A design not held is read when first asked for.
    pub(crate) async fn rang(&self, store: &Store, design: Uuid, seq: i32) -> Result<(), StoreError> {
        let Some(held) = self.held.read().await.get(&design).cloned() else {
            return Ok(());
        };
        let mut held = held.write().await;
        let at = held.view.summary.seq;
        if seq <= at {
            return Ok(());
        }
        if seq > at + 1 {
            // a gap in the bell's numbers: what was missed is read whole
            if let Some(fresh) = read(store, design).await? {
                *held = fresh;
            }
            return Ok(());
        }
        for Followed {
            seq: turn,
            changes,
            model,
        } in changes_after(store, design, at).await?
        {
            for c in &changes {
                held.view.apply(c.action, &c.row);
            }
            held.view.summary.seq = turn;
            if model {
                held.model_at = turn;
            }
            held.log.push_back((turn, changes));
            while held.log.len() > KEPT_TURNS {
                if let Some((dropped, _)) = held.log.pop_front() {
                    held.read_at = dropped;
                }
            }
        }
        Ok(())
    }

    /// The bell came back after a break: every held design is read again.
    pub(crate) async fn reload_all(&self, store: &Store) -> Result<(), StoreError> {
        let designs: Vec<(Uuid, Arc<RwLock<Held>>)> =
            self.held.read().await.iter().map(|(k, v)| (*k, v.clone())).collect();
        for (design, held) in designs {
            if let Some(fresh) = read(store, design).await? {
                *held.write().await = fresh;
            }
        }
        Ok(())
    }
}

impl Held {
    /// The changes after `after`, from memory.
    pub(crate) fn since(&self, after: i32) -> Since {
        let seq = self.view.summary.seq;
        if after < self.read_at {
            return Since::Gap(seq);
        }
        let changes = self
            .log
            .iter()
            .filter(|(turn, _)| *turn > after)
            .flat_map(|(_, changes)| changes.iter().cloned())
            .collect();
        Since::Changes(seq, changes)
    }

    /// The shape at the number held, worked out once per number.
    pub(crate) fn shape(&mut self) -> Arc<Shape> {
        let seq = self.view.summary.seq;
        if let Some((at, shape)) = &self.shape
            && *at == seq
        {
            return shape.clone();
        }
        let shape = Arc::new(schema_forge_core::shape(&self.view.model(), &self.drawn));
        self.shape = Some((seq, shape.clone()));
        shape
    }
}

#[cfg(test)]
mod tests {
    use std::path::Path;

    use schema_forge_core::{Cortex, Design, NewDesign, TurnKind};
    use schema_forge_store::{Accounts, Endpoint};

    use super::*;

    fn env(name: &str) -> String {
        std::env::var(name).unwrap_or_else(|_| panic!("{name} is not set: run python3 tools/app/app_proofs.py"))
    }

    fn cortex() -> Cortex {
        let accounts = Accounts::read(Path::new(&env("SF_TEST_ACCOUNTS"))).expect("the accounts file");
        let endpoint = Endpoint::new(env("SF_TEST_HOST"), env("SF_TEST_PORT").parse().expect("SF_TEST_PORT"));
        Cortex::new(Store::new(endpoint, accounts))
    }

    async fn add(c: &Cortex, d: &Design, name: &str, position: i32) {
        let t = c
            .open_turn(&Account::Service, d.id, d.main, TurnKind::Edit, "test", None)
            .await
            .expect("a turn");
        let id = d.id;
        c.operate(&Account::Service, &t, "add_namespace", name, async |tx, _| {
            tx.execute(
                "INSERT INTO cortex.namespaces (design, name, position) VALUES ($1, $2, $3::int4)",
                &[&id, &name, &position],
            )
            .await?;
            Ok(())
        })
        .await
        .expect("an operation");
        c.commit(&Account::Service, &t, None).await.expect("committed");
    }

    #[tokio::test]
    #[ignore = "needs a store in a container: python3 tools/app/app_proofs.py runs it"]
    async fn a_gap_in_the_bell_s_numbers_reloads_the_design() {
        let c = cortex();
        let d = c
            .create_design(&NewDesign {
                name: format!("g_{}", Uuid::now_v7().simple()),
                engine: "mysql".into(),
                version: "8.0".into(),
                flavor: "mysql".into(),
                comment: None,
            })
            .await
            .expect("a design");
        add(&c, &d, "first", 1).await;
        let designs = HeldDesigns::default();
        let held = designs.get(c.store(), d.id.0).await.expect("read").expect("the design");
        assert_eq!(held.read().await.view.summary.seq, 1);
        // two turns land while the bell is silent; its next ring skips a number
        add(&c, &d, "second", 2).await;
        add(&c, &d, "third", 3).await;
        designs.rang(c.store(), d.id.0, 3).await.expect("the ring");
        let held = held.read().await;
        assert_eq!(held.view.summary.seq, 3, "the design read again");
        assert_eq!(held.view.namespaces.len(), 3);
        assert_eq!(
            held.read_at, 3,
            "what was missed is not served as changes: it was read whole"
        );
    }
}
