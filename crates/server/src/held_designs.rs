//! The designs the server holds in memory (decision work-from-memory): each read whole on its first request, one query
//! per table, then kept current from the log after every ring of the bell, the turns after the number held read in
//! order (decision bell-catch-up). A ring that skips a number reloads the design; so does the bell coming back after a
//! break. The changes of the turns since it was read are kept, so the canvas asks for what changed after the number it
//! holds and is answered from memory; asked from before that, it is told to read the design again (a gap).

use std::collections::{BTreeMap, BTreeSet, HashMap, VecDeque};
#[cfg(test)]
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::{Arc, PoisonError};

use schema_forge_core::Shape;
use schema_forge_store::{Account, Store, StoreError};
use tokio::sync::{Mutex, RwLock};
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
    /// The number of the newest turn followed since the design was read that changed anything but `ui`'s rows (0
    /// when none has): links held from before it are worked out again. Turns from before the read are judged against
    /// the links as written, when they are first asked for (`crates/server/src/design_links.rs`).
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
    /// One gate per design being read on its first request: the requests that arrive while it is read wait at it and
    /// then find it held, so a design is read once however many ask at once (the canvas asks for a design, its shape and
    /// its links together).
    /// A std mutex, never held across an await, so a request dropped mid-read (its client gone) can still take its
    /// design's gate out of the map from Drop (Release).
    loading: std::sync::Mutex<HashMap<Uuid, Arc<Mutex<()>>>>,
    /// How many times a design was read whole on its first request (what the coalescing test counts).
    #[cfg(test)]
    reads: AtomicUsize,
}

/// Takes a design's gate out of the map when the last request at it ends, however it ends: done, failed, or dropped
/// because its client went away, while it read or while it waited at the gate. Made before the wait, so the gate's
/// guard drops first: the gate opens, then the entry goes if no other request holds the gate. A request the opened
/// gate wakes holds it still, so it is counted; and the design (when read) is in the map before the gate opens.
struct Release<'a> {
    loading: &'a std::sync::Mutex<HashMap<Uuid, Arc<Mutex<()>>>>,
    design: Uuid,
    /// The gate this request took from the map.
    gate: &'a Arc<Mutex<()>>,
}

impl Drop for Release<'_> {
    fn drop(&mut self) {
        // Only this request's own gate, and only when no other request holds it: one dropped mid-read while others
        // wait leaves it for them, so a request arriving then waits too rather than making a second gate and reading
        // again; and a request never takes out a gate made after its own. Counted under the map's lock, which every
        // request takes its clone under, so none can take one between the count and the removal. Two holders: the
        // map, and this request's own `gate` (a waiter holds a third).
        let mut loading = self.loading.lock().unwrap_or_else(PoisonError::into_inner);
        if loading
            .get(&self.design)
            .is_some_and(|g| Arc::ptr_eq(g, self.gate) && Arc::strong_count(self.gate) == 2)
        {
            loading.remove(&self.design);
        }
    }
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
            let view = DesignView::read(tx, summary).await?;
            Ok(Some(Held {
                view,
                main,
                drawn,
                read_at,
                log: VecDeque::new(),
                shape: None,
                sql: None,
                model_at: 0,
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
    /// A design, read on its first request, once however many ask for it at once; `None` when there is no such design.
    pub(crate) async fn get(&self, store: &Store, design: Uuid) -> Result<Option<Arc<RwLock<Held>>>, StoreError> {
        if let Some(held) = self.held.read().await.get(&design) {
            return Ok(Some(held.clone()));
        }
        let gate = self
            .loading
            .lock()
            .unwrap_or_else(PoisonError::into_inner)
            .entry(design)
            .or_default()
            .clone();
        // made before the wait, so a request dropped while it waits at the gate counts as ending there too
        let _release = Release {
            loading: &self.loading,
            design,
            gate: &gate,
        };
        let _reading = gate.lock().await;
        // whoever read it while this request waited at the gate has put it in the map
        if let Some(held) = self.held.read().await.get(&design) {
            return Ok(Some(held.clone()));
        }
        #[cfg(test)]
        self.reads.fetch_add(1, Ordering::Relaxed);
        match read(store, design).await? {
            Some(held) => {
                let mut all = self.held.write().await;
                Ok(Some(
                    all.entry(design).or_insert_with(|| Arc::new(RwLock::new(held))).clone(),
                ))
            }
            None => Ok(None),
        }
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
            // a gap in the bell's numbers: what was missed is read whole; a design no longer in the store is let go
            match read(store, design).await? {
                Some(fresh) => *held = fresh,
                None => {
                    drop(held);
                    self.held.write().await.remove(&design);
                }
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

    /// How many times a design was read whole on its first request.
    #[cfg(test)]
    pub(crate) fn reads(&self) -> usize {
        self.reads.load(Ordering::Relaxed)
    }

    /// How many designs have a gate in the map: none once every request has ended.
    #[cfg(test)]
    pub(crate) fn gates(&self) -> usize {
        self.loading.lock().unwrap_or_else(PoisonError::into_inner).len()
    }

    /// Whether a design is held in memory.
    #[cfg(test)]
    pub(crate) async fn holds(&self, design: Uuid) -> bool {
        self.held.read().await.contains_key(&design)
    }

    /// A design was deleted (the bell rang `schema_forge_designs`, or this server deleted it): it is let go at once. It
    /// waits at the design's gate first, as a first read does, so a read of it already under way puts it in the map
    /// before it is taken out, never after.
    pub(crate) async fn let_go(&self, design: Uuid) {
        let gate = self
            .loading
            .lock()
            .unwrap_or_else(PoisonError::into_inner)
            .entry(design)
            .or_default()
            .clone();
        let _release = Release {
            loading: &self.loading,
            design,
            gate: &gate,
        };
        let _reading = gate.lock().await;
        self.held.write().await.remove(&design);
    }

    /// The bell came back after a break: every held design is read again, and one no longer in the store is let go,
    /// since a deletion rung while the bell was away was never heard.
    pub(crate) async fn reload_all(&self, store: &Store) -> Result<(), StoreError> {
        let designs: Vec<(Uuid, Arc<RwLock<Held>>)> =
            self.held.read().await.iter().map(|(k, v)| (*k, v.clone())).collect();
        let mut gone = Vec::new();
        for (design, held) in designs {
            match read(store, design).await? {
                Some(fresh) => *held.write().await = fresh,
                None => gone.push(design),
            }
        }
        if !gone.is_empty() {
            let mut all = self.held.write().await;
            for design in gone {
                all.remove(&design);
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

    #[test]
    fn a_gate_another_request_still_waits_at_stays_until_the_last_of_them_ends() {
        let designs = HeldDesigns::default();
        let design = Uuid::now_v7();
        let gate = designs
            .loading
            .lock()
            .unwrap_or_else(PoisonError::into_inner)
            .entry(design)
            .or_default()
            .clone();
        // a second request took the same gate and waits at it (its client gone, the first is dropped mid-read)
        let waiting = gate.clone();
        drop(Release {
            loading: &designs.loading,
            design,
            gate: &gate,
        });
        assert_eq!(
            designs.gates(),
            1,
            "the gate stays while a request waits at it, so a third finds it and waits too"
        );
        // a gate put in its place is never taken out by a request that holds the one before it
        let newer = designs
            .loading
            .lock()
            .unwrap_or_else(PoisonError::into_inner)
            .insert(design, Arc::default());
        assert!(newer.is_some_and(|old| Arc::ptr_eq(&old, &gate)));
        drop(Release {
            loading: &designs.loading,
            design,
            gate: &waiting,
        });
        assert_eq!(designs.gates(), 1, "another request's gate stays");
        designs.loading.lock().unwrap_or_else(PoisonError::into_inner).clear();
        // the last request at a gate takes it out
        let only = designs
            .loading
            .lock()
            .unwrap_or_else(PoisonError::into_inner)
            .entry(design)
            .or_default()
            .clone();
        drop(Release {
            loading: &designs.loading,
            design,
            gate: &only,
        });
        assert_eq!(designs.gates(), 0, "the last request at its gate takes it out");
    }

    #[tokio::test]
    #[ignore = "needs a store in a container: python3 tools/app/app_proofs.py runs it"]
    async fn a_request_dropped_while_it_waits_at_a_gate_leaves_no_gate_behind() {
        let c = cortex();
        let designs = HeldDesigns::default();
        let design = Uuid::now_v7();
        // a first request holds the design's gate, reading it
        let gate = designs
            .loading
            .lock()
            .unwrap_or_else(PoisonError::into_inner)
            .entry(design)
            .or_default()
            .clone();
        let reading = gate.lock().await;
        // a second asks for it, and waits at the gate
        let mut waiting = Box::pin(designs.get(c.store(), design));
        assert!(
            tokio::time::timeout(std::time::Duration::ZERO, &mut waiting)
                .await
                .is_err(),
            "the second request waits at the gate"
        );
        // the first ends while the second still waits: the gate stays for it
        drop(Release {
            loading: &designs.loading,
            design,
            gate: &gate,
        });
        drop(reading);
        drop(gate);
        assert_eq!(designs.gates(), 1, "the gate stays while a request waits at it");
        // the second's client goes away before it runs again
        drop(waiting);
        assert_eq!(
            designs.gates(),
            0,
            "a request dropped while it waits takes its gate out"
        );
    }

    async fn new_design(c: &Cortex, prefix: &str) -> Design {
        c.create_design(&NewDesign {
            name: format!("{prefix}_{}", Uuid::now_v7().simple()),
            engine: "mysql".into(),
            version: "8.0".into(),
            flavor: "mysql".into(),
            comment: None,
        })
        .await
        .expect("a design")
    }

    #[tokio::test]
    #[ignore = "needs a store in a container: python3 tools/app/app_proofs.py runs it"]
    async fn a_design_not_yet_held_asked_for_by_three_requests_at_once_is_read_once() {
        let c = cortex();
        let d = new_design(&c, "once").await;
        add(&c, &d, "first", 1).await;
        let designs = HeldDesigns::default();
        // the canvas asks for a design, its shape and its links together when it opens one
        let (a, b, e) = tokio::join!(
            designs.get(c.store(), d.id.0),
            designs.get(c.store(), d.id.0),
            designs.get(c.store(), d.id.0)
        );
        let (a, b, e) = (
            a.expect("read").expect("the design"),
            b.expect("read").expect("the design"),
            e.expect("read").expect("the design"),
        );
        assert!(Arc::ptr_eq(&a, &b) && Arc::ptr_eq(&b, &e), "one design held");
        assert_eq!(designs.reads(), 1, "read whole once, not once per request");
    }

    #[tokio::test]
    #[ignore = "needs a store in a container: python3 tools/app/app_proofs.py runs it"]
    async fn a_request_dropped_while_it_reads_a_design_leaves_no_gate_behind() {
        let c = cortex();
        let d = new_design(&c, "dropped").await;
        add(&c, &d, "first", 1).await;
        let designs = HeldDesigns::default();
        // a timeout of nothing polls the request until it waits on the store, then drops it: a client gone mid-read
        let dropped = tokio::time::timeout(std::time::Duration::ZERO, designs.get(c.store(), d.id.0)).await;
        assert!(dropped.is_err(), "the request was dropped while it read");
        assert_eq!(designs.reads(), 1, "it had begun to read");
        assert_eq!(designs.gates(), 0, "its gate went with it");
        assert!(designs.get(c.store(), d.id.0).await.expect("read").is_some());
        assert_eq!(designs.gates(), 0);
    }

    #[tokio::test]
    #[ignore = "needs a store in a container: python3 tools/app/app_proofs.py runs it"]
    async fn a_held_design_deleted_from_the_store_is_dropped_when_it_is_read_again() {
        let c = cortex();
        let d = new_design(&c, "gone").await;
        add(&c, &d, "first", 1).await;
        let designs = HeldDesigns::default();
        designs.get(c.store(), d.id.0).await.expect("read").expect("the design");
        assert!(designs.holds(d.id.0).await);
        c.delete_design(d.id).await.expect("deleted");
        // the bell came back after a break: every held design is read again, and one that is gone is let go
        designs.reload_all(c.store()).await.expect("reloaded");
        assert!(
            !designs.holds(d.id.0).await,
            "a deleted design is let go once it is read again"
        );
        assert!(designs.get(c.store(), d.id.0).await.expect("read").is_none());
        // the same through a ring that skips a number
        let e = new_design(&c, "gone").await;
        add(&c, &e, "first", 1).await;
        designs.get(c.store(), e.id.0).await.expect("read").expect("the design");
        c.delete_design(e.id).await.expect("deleted");
        designs.rang(c.store(), e.id.0, 3).await.expect("the ring");
        assert!(!designs.holds(e.id.0).await);
    }
}
