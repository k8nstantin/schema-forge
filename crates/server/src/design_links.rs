//! A design's links (task SF-158, step 10; decision insight-layer): what each object states about the others, the
//! facts its body states as the engine reads them, and the model's own (a dependency the engine declares, a foreign
//! key), a body's fact winning over the same fact from the model. They are worked out from the design, never typed and
//! never logged: written as `insight_service` with the number of the turn they are current for, and worked out again
//! when they are asked for after a turn that changed anything but `ui`'s rows. The server keeps them in memory, as it
//! keeps a design's SQL, so a screen never asks the store for them (rule no-query-per-screen).

use std::collections::HashSet;

use schema_forge_engine::{BodyLink, LinkVerb};
use schema_forge_store::{Account, Accounts, Endpoint, Store, StoreError};
use serde::Serialize;
use tokio::sync::{mpsc, oneshot};
use utoipa::ToSchema;
use uuid::Uuid;

use crate::design_rows::DesignView;

/// The account that writes insight's rows.
fn insight_account() -> Account {
    Account::Plugin("insight".into())
}

/// One link: a row of `insight.links`.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, ToSchema)]
pub struct LinkRow {
    /// Its id.
    pub id: Uuid,
    /// The object that states it.
    pub object: Uuid,
    /// What it does to the other: calls, reads, writes, creates, alters, drops, on, references or uses.
    pub verb: String,
    /// The object it names, when it resolved.
    pub target: Option<Uuid>,
    /// The namespace of the name, as written or implied.
    pub target_namespace: Option<String>,
    /// The name as written; none for a name built while it runs.
    pub target_name: Option<String>,
    /// For a name built while it runs, the LIKE pattern of its fixed parts.
    pub pattern: Option<String>,
    /// `body`, read from the object's definition; `model`, a dependency the engine declares, a foreign key or a
    /// trigger's table.
    pub source: String,
    /// For a fact read from a body, the line of the body it is on.
    pub line: Option<i32>,
    /// For a fact read from a body, the statement it is in.
    pub statement: Option<String>,
    /// Its place among its object's links.
    pub position: i32,
}

/// A design's links, and the turn they are current for.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, ToSchema)]
pub struct Links {
    /// The number of the design's newest turn they are current for.
    pub seq: i32,
    /// Every link.
    pub links: Vec<LinkRow>,
}

/// The model's verb for a dependency the engine declares (`cortex.dependencies.as`).
fn dependency_verb(r#as: &str) -> LinkVerb {
    match r#as {
        "reads" => LinkVerb::Reads,
        "calls" => LinkVerb::Calls,
        _ => LinkVerb::Uses,
    }
}

/// What a model's fact names: an object of the design, or one the design does not hold, by its name as the server
/// holds it (decision exact-migration: a read that left it out keeps the reference).
enum ModelTarget {
    Id(Uuid),
    Named(Option<String>, String),
}

/// The links of a design: the engine's body facts, then the model's facts no body fact already states, each numbered
/// in its object's order. A fact is already stated when one names the same object, verb and target: by id where the
/// target resolved, by namespace and name where the design does not hold it, so a view's body that reads a table left
/// out of the read and the model's dependency on that table by its name are one link.
pub(crate) fn merged(view: &DesignView, body: Vec<BodyLink>) -> Vec<LinkRow> {
    let name_of = |id: Uuid| view.objects.iter().find(|o| o.id == id);
    let namespace_of = |ns: Uuid| view.namespaces.iter().find(|n| n.id == ns).map(|n| n.name.clone());
    let mut stated: HashSet<(Uuid, &'static str, Uuid)> = HashSet::new();
    let mut stated_by_name: HashSet<(Uuid, &'static str, Option<String>, String)> = HashSet::new();
    let mut rows: Vec<LinkRow> = Vec::new();
    for b in body {
        match (b.target, &b.target_name) {
            (Some(t), _) => {
                stated.insert((b.object, b.verb.as_str(), t));
            }
            (None, Some(name)) => {
                stated_by_name.insert((b.object, b.verb.as_str(), b.target_namespace.clone(), name.clone()));
            }
            (None, None) => {}
        }
        let (source, line, statement) = match b.evidence {
            Some(e) => ("body", Some(e.line), Some(e.statement)),
            None => ("model", None, None),
        };
        rows.push(LinkRow {
            id: Uuid::now_v7(),
            object: b.object,
            verb: b.verb.as_str().into(),
            target: b.target,
            target_namespace: b.target_namespace,
            target_name: b.target_name,
            pattern: b.pattern,
            source: source.into(),
            line,
            statement,
            position: 0,
        });
    }
    let target_of = |id: Option<Uuid>, namespace: &Option<String>, name: &Option<String>| match (id, name) {
        (Some(t), _) => Some(ModelTarget::Id(t)),
        (None, Some(n)) => Some(ModelTarget::Named(namespace.clone(), n.clone())),
        (None, None) => None,
    };
    let mut model: Vec<(Uuid, LinkVerb, ModelTarget)> = view
        .dependencies
        .iter()
        .filter_map(|d| {
            target_of(d.uses, &d.uses_namespace, &d.uses_name).map(|t| (d.object, dependency_verb(&d.r#as), t))
        })
        .collect();
    model.extend(view.constraints.iter().filter(|c| c.kind == "foreign").filter_map(|c| {
        target_of(c.to_object, &c.to_namespace, &c.to_name).map(|t| (c.object, LinkVerb::References, t))
    }));
    for (object, verb, target) in model {
        let (target, target_namespace, target_name) = match target {
            ModelTarget::Id(target) => {
                if object == target || !stated.insert((object, verb.as_str(), target)) {
                    continue;
                }
                let t = name_of(target);
                (
                    Some(target),
                    t.and_then(|t| namespace_of(t.namespace)),
                    t.map(|t| t.name.clone()),
                )
            }
            ModelTarget::Named(namespace, name) => {
                if !stated_by_name.insert((object, verb.as_str(), namespace.clone(), name.clone())) {
                    continue;
                }
                (None, namespace, Some(name))
            }
        };
        rows.push(LinkRow {
            id: Uuid::now_v7(),
            object,
            verb: verb.as_str().into(),
            target,
            target_namespace,
            target_name,
            pattern: None,
            source: "model".into(),
            line: None,
            statement: None,
            position: 0,
        });
    }
    // each object's links numbered in the order they came: the body's as it states them, then the model's
    let mut next: std::collections::HashMap<Uuid, i32> = std::collections::HashMap::new();
    for r in &mut rows {
        let n = next.entry(r.object).or_insert(0);
        *n += 1;
        r.position = *n;
    }
    rows
}

/// One read or write of a design's links, and where its answer goes.
enum Job {
    Read {
        design: Uuid,
        answer: oneshot::Sender<Result<Option<Links>, String>>,
    },
    Write {
        design: Uuid,
        seq: i32,
        rows: Vec<LinkRow>,
        answer: oneshot::Sender<Result<(), String>>,
    },
}

/// Where the links are read and written: one thread with a runtime of its own and its own connections to the store,
/// as the canvas's writer is (crates/server/src/canvas_changes.rs), since the store's retrying closures cannot be proven
/// `Send` for every lifetime in a handler (rust-lang/rust#100013). Links are worked out one design at a time anyway.
pub(crate) struct LinkStore {
    jobs: mpsc::UnboundedSender<Job>,
}

const STOPPED: &str = "the links' thread has stopped";

impl LinkStore {
    /// Starts the thread, signing in as the store's own accounts.
    pub(crate) fn start(endpoint: Endpoint, accounts: Accounts) -> LinkStore {
        let (jobs, mut queue) = mpsc::unbounded_channel::<Job>();
        std::thread::spawn(move || {
            let runtime = match tokio::runtime::Builder::new_current_thread().enable_all().build() {
                Ok(runtime) => runtime,
                Err(e) => {
                    tracing::error!(error = %e, "the links' thread could not start");
                    return;
                }
            };
            runtime.block_on(async move {
                let store = Store::new(endpoint, accounts);
                while let Some(job) = queue.recv().await {
                    match job {
                        Job::Read { design, answer } => {
                            let _ = answer.send(read(&store, design).await.map_err(|e| e.to_string()));
                        }
                        Job::Write {
                            design,
                            seq,
                            rows,
                            answer,
                        } => {
                            let _ = answer.send(write(&store, design, seq, &rows).await.map_err(|e| e.to_string()));
                        }
                    }
                }
            });
        });
        LinkStore { jobs }
    }

    /// A design's links as they were last written, when no turn since changed its model; else `None`.
    pub(crate) async fn read(&self, design: Uuid) -> Result<Option<Links>, String> {
        let (answer, answered) = oneshot::channel();
        self.jobs
            .send(Job::Read { design, answer })
            .map_err(|_| STOPPED.to_string())?;
        answered.await.map_err(|_| STOPPED.to_string())?
    }

    /// Writes a design's links, current for turn `seq`.
    pub(crate) async fn write(&self, design: Uuid, seq: i32, rows: Vec<LinkRow>) -> Result<(), String> {
        let (answer, answered) = oneshot::channel();
        self.jobs
            .send(Job::Write {
                design,
                seq,
                rows,
                answer,
            })
            .map_err(|_| STOPPED.to_string())?;
        answered.await.map_err(|_| STOPPED.to_string())?
    }
}

/// Writes a design's links as `insight_service`, in one transaction: the old ones gone, the new ones in, and the
/// turn they are current for.
async fn write(store: &Store, design: Uuid, seq: i32, rows: &[LinkRow]) -> Result<(), StoreError> {
    let ids: Vec<Uuid> = rows.iter().map(|r| r.id).collect();
    let objects: Vec<Uuid> = rows.iter().map(|r| r.object).collect();
    let verbs: Vec<String> = rows.iter().map(|r| r.verb.clone()).collect();
    let targets: Vec<Option<Uuid>> = rows.iter().map(|r| r.target).collect();
    let namespaces: Vec<Option<String>> = rows.iter().map(|r| r.target_namespace.clone()).collect();
    let names: Vec<Option<String>> = rows.iter().map(|r| r.target_name.clone()).collect();
    let patterns: Vec<Option<String>> = rows.iter().map(|r| r.pattern.clone()).collect();
    let sources: Vec<String> = rows.iter().map(|r| r.source.clone()).collect();
    let lines: Vec<Option<i32>> = rows.iter().map(|r| r.line).collect();
    let statements: Vec<Option<String>> = rows.iter().map(|r| r.statement.clone()).collect();
    let positions: Vec<i32> = rows.iter().map(|r| r.position).collect();
    let count = i32::try_from(rows.len()).unwrap_or(i32::MAX);
    store
        .write(&insight_account(), async |tx| {
            tx.execute("DELETE FROM insight.links WHERE design = $1", &[&design]).await?;
            tx.execute(
                "INSERT INTO insight.links (id, design, object, verb, target, target_namespace, target_name, pattern, \
                   source, line, statement, position) \
                 SELECT u.id, $1, u.object, u.verb, u.target, u.ns, u.name, u.pattern, u.source, u.line, u.statement, u.position \
                   FROM unnest($2::uuid[], $3::uuid[], $4::text[], $5::uuid[], $6::text[], $7::text[], $8::text[], $9::text[], \
                               $10::int4[], $11::text[], $12::int4[]) \
                        AS u(id, object, verb, target, ns, name, pattern, source, line, statement, position)",
                &[
                    &design,
                    &ids,
                    &objects,
                    &verbs,
                    &targets,
                    &namespaces,
                    &names,
                    &patterns,
                    &sources,
                    &lines,
                    &statements,
                    &positions,
                ],
            )
            .await?;
            tx.execute(
                "INSERT INTO insight.link_builds (design, seq, links) VALUES ($1, $2, $3) \
                 ON CONFLICT (design) DO UPDATE SET seq = EXCLUDED.seq, links = EXCLUDED.links, built_at = now()",
                &[&design, &seq, &count],
            )
            .await?;
            Ok(())
        })
        .await
}

/// A design's links as they were last written, and the turn they are current for; `None` when they never were, or
/// when a committed turn after them changed anything but `ui`'s rows (only the turns after them are looked at).
async fn read(store: &Store, design: Uuid) -> Result<Option<Links>, StoreError> {
    store
        .read(&Account::Service, async |tx| {
            let Some(build) = tx
                .query_opt(
                    "SELECT b.seq, EXISTS (SELECT 1 FROM cortex.turns t \
                       JOIN cortex.operations o ON o.design = t.design AND o.turn = t.id \
                       JOIN cortex.row_changes r ON r.design = o.design AND r.operation = o.id \
                      WHERE t.design = b.design AND t.seq > b.seq AND r.tab NOT LIKE 'ui.%') \
                     FROM insight.link_builds b WHERE b.design = $1",
                    &[&design],
                )
                .await?
            else {
                return Ok(None);
            };
            if build.get::<_, bool>(1) {
                return Ok(None);
            }
            let links = tx
                .query(
                    "SELECT id, object, verb, target, target_namespace, target_name, pattern, source, line, statement, position \
                       FROM insight.links WHERE design = $1 ORDER BY object, position",
                    &[&design],
                )
                .await?
                .iter()
                .map(|r| LinkRow {
                    id: r.get(0),
                    object: r.get(1),
                    verb: r.get(2),
                    target: r.get(3),
                    target_namespace: r.get(4),
                    target_name: r.get(5),
                    pattern: r.get(6),
                    source: r.get(7),
                    line: r.get(8),
                    statement: r.get(9),
                    position: r.get(10),
                })
                .collect();
            Ok(Some(Links {
                seq: build.get(0),
                links,
            }))
        })
        .await
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::design_rows::{ConstraintRow, DependencyRow, DesignSummary, NamespaceRow, ObjectRow};
    use schema_forge_engine::Evidence;

    fn view() -> (DesignView, Uuid, Uuid) {
        let design = Uuid::now_v7();
        let (shop, recent, orders) = (Uuid::now_v7(), Uuid::now_v7(), Uuid::now_v7());
        let object = |id: Uuid, kind: &str, name: &str| ObjectRow {
            id,
            design,
            engine: "test".into(),
            namespace: shop,
            kind: kind.into(),
            name: name.into(),
            signature: String::new(),
            parent: None,
            position: 1.0,
            comment: None,
            notes: None,
        };
        let view = DesignView {
            summary: DesignSummary {
                id: design,
                name: "partial".into(),
                engine: "test".into(),
                version: "1".into(),
                flavor: "test".into(),
                seq: 1,
                touched_at: None,
                connection: None,
                last_read: None,
            },
            namespaces: vec![NamespaceRow {
                id: shop,
                design,
                parent: None,
                name: "shop".into(),
                position: 1.0,
                comment: None,
            }],
            objects: vec![object(recent, "view", "recent"), object(orders, "table", "orders")],
            columns: vec![],
            indexes: vec![],
            index_parts: vec![],
            // the read left customers out: the view's dependency and the foreign key keep it by its name
            constraints: vec![ConstraintRow {
                id: Uuid::now_v7(),
                design,
                object: orders,
                position: 1,
                name: Some("fk_orders_customers".into()),
                kind: "foreign".into(),
                expression: None,
                to_object: None,
                on_delete: Some("restrict".into()),
                on_update: Some("restrict".into()),
                enforced: true,
                deferrable: false,
                initially_deferred: false,
                to_namespace: Some("shop".into()),
                to_name: Some("customers".into()),
            }],
            constraint_columns: vec![],
            dependencies: vec![DependencyRow {
                id: Uuid::now_v7(),
                design,
                object: recent,
                uses: None,
                r#as: "reads".into(),
                position: 1,
                uses_namespace: Some("shop".into()),
                uses_name: Some("customers".into()),
                uses_kind: Some("test/table".into()),
            }],
            subject_areas: vec![],
            object_places: vec![],
            layout_pins: vec![],
            pinned_notes: vec![],
            custom_perspectives: vec![],
            perspective_members: vec![],
        };
        (view, recent, orders)
    }

    #[test]
    fn a_views_dependency_on_a_table_not_in_the_design_is_one_link() {
        let (view, recent, orders) = view();
        // the view's body reads customers, which the design does not hold
        let body = vec![BodyLink {
            object: recent,
            verb: LinkVerb::Reads,
            target: None,
            target_namespace: Some("shop".into()),
            target_name: Some("customers".into()),
            pattern: None,
            evidence: Some(Evidence {
                line: 1,
                statement: "select * from customers".into(),
            }),
        }];
        let links = merged(&view, body);
        let reads: Vec<&LinkRow> = links.iter().filter(|l| l.object == recent).collect();
        assert_eq!(reads.len(), 1, "{reads:?}");
        assert_eq!(
            (
                reads[0].source.as_str(),
                reads[0].target,
                reads[0].target_name.as_deref()
            ),
            ("body", None, Some("customers"))
        );
        // with no body fact, the model's dependency by name is the link
        let links = merged(&view, vec![]);
        let reads: Vec<&LinkRow> = links.iter().filter(|l| l.object == recent).collect();
        assert_eq!(reads.len(), 1);
        assert_eq!(
            (
                reads[0].verb.as_str(),
                reads[0].target,
                reads[0].target_namespace.as_deref(),
                reads[0].target_name.as_deref()
            ),
            ("reads", None, Some("shop"), Some("customers"))
        );
        // and a foreign key to a table not in the design references it by its name
        let references: Vec<&LinkRow> = links.iter().filter(|l| l.object == orders).collect();
        assert_eq!(references.len(), 1);
        assert_eq!(
            (
                references[0].verb.as_str(),
                references[0].target,
                references[0].target_name.as_deref()
            ),
            ("references", None, Some("customers"))
        );
    }
}
