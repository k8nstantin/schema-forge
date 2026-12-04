//! A read of a source into a design (specs/tasks/SF-208-ui-phases.xml, step 3; docs/live_database_connections.xml,
//! the flow's fourth step), kept in the store's read rows as cortex_service: the design and its branch, the choice
//! (cortex.read_scopes), the read (cortex.source_reads), each step with its counts and every statement as the source
//! answered it. The objects are written in one import turn: a read stores the whole design or none of its objects.
//! The engine is asked by its id (crates/engines_installed); nothing here names one.

use std::collections::HashMap;
use std::sync::{Arc, Mutex};
use std::time::SystemTime;

use deadpool_postgres::{GenericClient, Pool};
use engines_installed::{Model, Object, ReadEvent};
use tokio::sync::mpsc;
use tokio::task::AbortHandle;

use crate::AppState;

/// The reads running in this process, by the read's id, so one can be cancelled.
pub type Running = Arc<Mutex<HashMap<String, AbortHandle>>>;

/// Why a read could not start.
pub enum NotStarted {
    /// no such connection, or no such design to read again into
    Missing(String),
    /// the source could not be reached or signed in to, or is of a version the cortex does not declare
    Unreachable(String),
    /// what was asked cannot be done: a name taken, a design that holds objects or is being read
    Refused(String),
    Store(String),
}

impl<E: std::fmt::Display> From<E> for NotStarted {
    fn from(e: E) -> Self {
        NotStarted::Store(e.to_string())
    }
}

/// Starts a read of `namespace` through `connection`: into a new design named after the namespace, or again into
/// `into`, a design of the same engine and version that holds no object. Signs in first (the probe), so a source
/// that cannot be read makes no design. Returns the read's id and the design's.
pub async fn start(s: &AppState, connection: &str, namespace: &str, into: Option<&str>) -> Result<(String, String), NotStarted> {
    let engine: String = s
        .pool
        .get()
        .await?
        .query_opt("SELECT engine FROM cortex.workspace_connections WHERE id = $1::text::uuid", &[&connection])
        .await?
        .map(|r| r.get(0))
        .ok_or_else(|| NotStarted::Missing(format!("no connection {connection}")))?;
    let probe = engines_installed::probe(&engine, &s.pool, connection).await.map_err(NotStarted::Unreachable)?;

    let mut db = s.service.get().await?;
    let tx = db.transaction().await?;
    let (design, branch) = match into {
        None => {
            let made = tx
                .query_one(
                    "INSERT INTO cortex.designs (name, engine, engine_version, flavor) VALUES ($1, $2, $3, $4) RETURNING id::text",
                    &[&namespace, &engine, &probe.version, &probe.flavor],
                )
                .await;
            let design: String = match made {
                Ok(r) => r.get(0),
                Err(e) if e.as_db_error().and_then(|d| d.constraint()) == Some("designs_name_key") => {
                    return Err(NotStarted::Refused(format!("a schema named {namespace} exists already")));
                }
                Err(e) => return Err(e.into()),
            };
            let branch: String =
                tx.query_one("INSERT INTO cortex.branches (design, name) VALUES ($1::text::uuid, 'main') RETURNING id::text", &[&design]).await?.get(0);
            (design, branch)
        }
        Some(design) => {
            // the design held while it is checked, so two reads into it cannot both start
            let row = tx
                .query_opt(
                    "SELECT engine, engine_version,
                            (SELECT count(*) FROM cortex.objects o WHERE o.design = d.id),
                            (SELECT count(*) FROM cortex.source_reads r WHERE r.design = d.id AND r.outcome = 'running'),
                            (SELECT b.id::text FROM cortex.branches b WHERE b.design = d.id AND b.name = 'main')
                     FROM cortex.designs d WHERE d.id = $1::text::uuid FOR UPDATE",
                    &[&design],
                )
                .await?
                .ok_or_else(|| NotStarted::Missing(format!("no design {design}")))?;
            let (e, version, objects, running, branch): (String, String, i64, i64, Option<String>) = (row.get(0), row.get(1), row.get(2), row.get(3), row.get(4));
            if e != engine || version != probe.version {
                return Err(NotStarted::Refused(format!("the design is made for {e} {version}; the source is {engine} {}", probe.version)));
            }
            if objects > 0 {
                return Err(NotStarted::Refused("the design holds objects already: it is read into only while it holds none".into()));
            }
            if running > 0 {
                return Err(NotStarted::Refused("the design is being read already".into()));
            }
            (design.to_string(), branch.ok_or_else(|| NotStarted::Store("the design has no main branch".into()))?)
        }
    };
    let scope: String = tx
        .query_one("INSERT INTO cortex.read_scopes (connection, everything) VALUES ($1::text::uuid, false) RETURNING id::text", &[&connection])
        .await?
        .get(0);
    tx.execute("INSERT INTO cortex.read_scope_objects (scope, namespace, pattern) VALUES ($1::text::uuid, $2, '%')", &[&scope, &namespace]).await?;
    let read: String = tx
        .query_one(
            "INSERT INTO cortex.source_reads (design, connection, scope, connections, source_version, flavor, account, statements)
             VALUES ($1::text::uuid, $2::text::uuid, $3::text::uuid, 1, $4, $5, $6, 0) RETURNING id::text",
            &[&design, &connection, &scope, &probe.source_version, &probe.flavor, &probe.account],
        )
        .await?
        .get(0);
    tx.commit().await?;

    let (state, job) = (s.clone(), Job { read: read.clone(), design: design.clone(), branch, engine, connection: connection.into(), namespace: namespace.into() });
    // the handle is kept before the task can end, and the task removes it when it ends: the lock is held across both
    let mut running = lock(&s.running);
    let task = tokio::spawn(async move { job.run(state).await });
    running.insert(read.clone(), task.abort_handle());
    drop(running);
    // a read's task that panics is marked failed with why and leaves the running reads; a cancelled one (aborted)
    // was marked by the cancel
    let (watched, s2) = (read.clone(), s.clone());
    tokio::spawn(async move {
        if let Some(Err(why)) = crate::caught_panics::joined(task).await {
            eprintln!("schema-forge serve: the read {watched} failed inside axon: {why}");
            let _ = fail(&s2.service, &watched, &format!("axon failed while reading: {why}")).await;
            lock(&s2.running).remove(&watched);
        }
    });
    Ok((read, design))
}

/// The running reads, even when a task panicked while holding them (the map stays whole: each change is one call).
fn lock(running: &Running) -> std::sync::MutexGuard<'_, HashMap<String, AbortHandle>> {
    running.lock().unwrap_or_else(|poisoned| poisoned.into_inner())
}

/// Stops a running read: its task ended where it is (a turn not committed is rolled back with its transaction), the
/// read and its running step marked failed. False when no read of that id runs in this process, or when it ended
/// (stored or failed) before the cancel reached it: what it ended as stands.
pub async fn cancel(s: &AppState, read: &str) -> Result<bool, String> {
    let handle = lock(&s.running).remove(read);
    match handle {
        Some(h) => {
            h.abort();
            Ok(fail(&s.service, read, "cancelled").await? > 0)
        }
        None => Ok(false),
    }
}

/// Marks every read left running as failed: reads are tasks of one process, so one found running when axon starts
/// was cut off when the last axon stopped.
pub async fn fail_abandoned(service: &Pool) -> Result<u64, String> {
    let db = service.get().await.map_err(|e| e.to_string())?;
    let why = "axon stopped while the read ran";
    db.execute("UPDATE cortex.source_read_steps SET state = 'failed', why = $1, ended_at = now() WHERE state = 'running'", &[&why])
        .await
        .map_err(|e| e.to_string())?;
    db.execute("UPDATE cortex.source_reads SET outcome = 'failed', error = $1, ended_at = now() WHERE outcome = 'running'", &[&why])
        .await
        .map_err(|e| e.to_string())
}

/// The read failed: its running step and the read itself, saying why (never a secret: the engine's words). Returns
/// 1 when the read was running and is now failed, 0 when it had ended already.
async fn fail(service: &Pool, read: &str, why: &str) -> Result<u64, String> {
    let db = service.get().await.map_err(|e| e.to_string())?;
    db.execute(
        "UPDATE cortex.source_read_steps SET state = 'failed', why = $2, ended_at = now() WHERE read = $1::text::uuid AND state = 'running'",
        &[&read, &why],
    )
    .await
    .map_err(|e| e.to_string())?;
    db.execute(
        "UPDATE cortex.source_reads SET outcome = 'failed', error = $2, ended_at = now() WHERE id = $1::text::uuid AND outcome = 'running'",
        &[&read, &why],
    )
    .await
    .map_err(|e| e.to_string())
}

struct Job {
    read: String,
    design: String,
    branch: String,
    engine: String,
    connection: String,
    namespace: String,
}

impl Job {
    async fn run(self, s: AppState) {
        let (events, mut heard) = mpsc::channel::<ReadEvent>(256);
        let reading = async {
            let r = engines_installed::read(&self.engine, &s.pool, &self.connection, &self.namespace, &events).await;
            drop(events);
            r
        };
        let logging = async {
            let mut log = Log { read: &self.read, design: &self.design, step: None, steps: 0, counts: 0, statements: 0, sent: None };
            while let Some(e) = heard.recv().await {
                // the store stopped taking the record: stop listening, which stops the read
                log.keep(&s.service, e).await?;
            }
            Ok::<(), String>(())
        };
        let (model, logged) = tokio::join!(reading, logging);
        let outcome = match (model, logged) {
            (_, Err(e)) => Err(format!("the store did not keep the read's record: {e}")),
            (Err(f), Ok(())) => Err(f.why),
            (Ok(model), Ok(())) => self.store(&s.service, &model).await.map_err(|e| format!("storing the design: {e}")),
        };
        if let Err(why) = outcome {
            let _ = fail(&s.service, &self.read, &why).await;
        }
        lock(&s.running).remove(&self.read);
    }

    /// The model written as one import turn, as the app's own account; the read marked stored in the same transaction.
    async fn store(&self, service: &Pool, model: &Model) -> anyhow::Result<()> {
        let mut db = service.get().await?;
        let tx = db.transaction().await?;
        let turn: String = tx
            .query_one(
                "INSERT INTO cortex.turns (design, branch, kind, author) VALUES ($1::text::uuid, $2::text::uuid, 'import', 'app') RETURNING id::text",
                &[&self.design, &self.branch],
            )
            .await?
            .get(0);
        let op: String = tx
            .query_one(
                "INSERT INTO cortex.operations (design, turn, position, kind, summary) VALUES ($1::text::uuid, $2::text::uuid, 1, 'import', $3) RETURNING id::text",
                &[&self.design, &turn, &format!("read {} from its source", self.namespace)],
            )
            .await?
            .get(0);
        tx.query_one("SELECT set_config('schema_forge.operation', $1, true)", &[&op]).await?;
        let objects = write_model(&tx, &self.design, &self.engine, model).await?;
        tx.execute("UPDATE cortex.turns SET state = 'committed', ended_at = now() WHERE id = $1::text::uuid", &[&turn]).await?;
        tx.execute(
            "UPDATE cortex.source_reads SET turn = $2::text::uuid, outcome = 'stored', objects = $3, ended_at = now() WHERE id = $1::text::uuid",
            &[&self.read, &turn, &(objects as i32)],
        )
        .await?;
        tx.commit().await?;
        Ok(())
    }
}

/// The record of a running read, kept as its events come.
struct Log<'a> {
    read: &'a str,
    design: &'a str,
    step: Option<String>,
    steps: i32,
    counts: i32,
    statements: i32,
    /// the statement sent and not yet answered, and when it was sent
    sent: Option<(String, SystemTime)>,
}

impl Log<'_> {
    async fn keep(&mut self, service: &Pool, e: ReadEvent) -> Result<(), String> {
        let db = service.get().await.map_err(|e| e.to_string())?;
        let r = match e {
            ReadEvent::Source { version, flavor, identity, .. } => db
                .execute(
                    "UPDATE cortex.source_reads SET source_version = $2, flavor = $3, source_identity = $4 WHERE id = $1::text::uuid",
                    &[&self.read, &version, &flavor, &identity],
                )
                .await
                .map(|_| ()),
            ReadEvent::Step { step, name } => {
                self.steps += 1;
                self.counts = 0;
                db.query_one(
                    "INSERT INTO cortex.source_read_steps (design, read, position, step, name) VALUES ($1::text::uuid, $2::text::uuid, $3, $4, $5) RETURNING id::text",
                    &[&self.design, &self.read, &self.steps, &step, &name],
                )
                .await
                .map(|r| self.step = Some(r.get(0)))
            }
            ReadEvent::Sent { statement } => {
                self.sent = Some((statement.clone(), SystemTime::now()));
                let step = self.step.clone().unwrap_or_default();
                db.execute(
                    "UPDATE cortex.source_read_steps SET statements = statements + 1, last_statement = $2 WHERE id = $1::text::uuid",
                    &[&step, &statement],
                )
                .await
                .and(db.execute("UPDATE cortex.source_reads SET statements = statements + 1 WHERE id = $1::text::uuid", &[&self.read]).await)
                .map(|_| ())
            }
            ReadEvent::Answered { rows } => {
                let (statement, at) = self.sent.take().ok_or("an answer to no statement sent")?;
                self.statements += 1;
                db.execute(
                    "INSERT INTO cortex.source_read_statements (design, read, step, position, statement, outcome, rows_returned, sent_at, answered_at)
                     VALUES ($1::text::uuid, $2::text::uuid, $3::text::uuid, $4, $5, 'answered', $6, $7, now())",
                    &[&self.design, &self.read, &self.step, &self.statements, &statement, &(rows as i64), &at],
                )
                .await
                .map(|_| ())
            }
            ReadEvent::Refused { errno, sqlstate, message } => {
                let (statement, at) = self.sent.take().ok_or("a refusal of no statement sent")?;
                self.statements += 1;
                let message = if message.is_empty() { "(the source gave no message)".to_string() } else { message };
                db.execute(
                    "INSERT INTO cortex.source_read_statements (design, read, step, position, statement, outcome, errno, sqlstate, message, sent_at, answered_at)
                     VALUES ($1::text::uuid, $2::text::uuid, $3::text::uuid, $4, $5, 'refused', $6, $7, $8, $9, now())",
                    &[&self.design, &self.read, &self.step, &self.statements, &statement, &(errno as i32), &sqlstate, &message, &at],
                )
                .await
                .map(|_| ())
            }
            ReadEvent::Counted { label, value } => {
                self.counts += 1;
                db.execute(
                    "INSERT INTO cortex.source_read_counts (design, step, position, label, value) VALUES ($1::text::uuid, $2::text::uuid, $3, $4, $5)",
                    &[&self.design, &self.step, &self.counts, &label, &(value as i32)],
                )
                .await
                .map(|_| ())
            }
            ReadEvent::StepDone => db
                .execute("UPDATE cortex.source_read_steps SET state = 'done', ended_at = now() WHERE id = $1::text::uuid", &[&self.step])
                .await
                .map(|_| ()),
        };
        r.map_err(|e| e.to_string())
    }
}

/// The shared model's rows, every id the store's own (uuidv7 by default), each list in the model's order. Returns how
/// many objects it wrote.
async fn write_model<C: GenericClient>(db: &C, design: &str, engine: &str, model: &Model) -> anyhow::Result<usize> {
    let ns_insert = db.prepare("INSERT INTO cortex.namespaces (design, name, position) VALUES ($1::text::uuid, $2, $3::int) RETURNING id::text").await?;
    let obj_insert = db
        .prepare(
            "INSERT INTO cortex.objects (design, engine, namespace, kind, name, parent, position, comment)
             VALUES ($1::text::uuid, $2, $3::text::uuid, $4, $5, $6::text::uuid, $7::int, $8) RETURNING id::text",
        )
        .await?;
    let col_insert = db
        .prepare(
            "INSERT INTO cortex.columns (design, object, position, name, type, nullable, default_value, generated_expression, generated_stored, \"collation\", comment)
             VALUES ($1::text::uuid, $2::text::uuid, $3, $4, $5, $6, $7, $8, $9, $10, $11) RETURNING id::text",
        )
        .await?;
    let key_insert = db
        .prepare(
            "INSERT INTO cortex.constraints (design, object, position, name, kind, expression, to_object, to_namespace, to_name, on_delete, on_update, enforced)
             VALUES ($1::text::uuid, $2::text::uuid, $3, $4, $5, $6, $7::text::uuid, $8, $9, $10, $11, $12) RETURNING id::text",
        )
        .await?;
    let key_col_insert = db
        .prepare(
            "INSERT INTO cortex.constraint_columns (design, \"constraint\", position, \"column\", to_column, to_column_name)
             VALUES ($1::text::uuid, $2::text::uuid, $3, $4::text::uuid, $5::text::uuid, $6)",
        )
        .await?;
    let idx_insert = db
        .prepare("INSERT INTO cortex.indexes (design, object, position, name, \"unique\", method) VALUES ($1::text::uuid, $2::text::uuid, $3, $4, $5, $6) RETURNING id::text")
        .await?;
    let part_insert = db
        .prepare(
            "INSERT INTO cortex.index_parts (design, \"index\", position, \"column\", expression, descending) VALUES ($1::text::uuid, $2::text::uuid, $3, $4::text::uuid, $5, $6)",
        )
        .await?;

    let mut ns_ids: HashMap<&str, String> = HashMap::new();
    for (i, ns) in model.namespaces.iter().enumerate() {
        let id: String = db.query_one(&ns_insert, &[&design, ns, &(i as i32 + 1)]).await?.get(0);
        ns_ids.insert(ns.as_str(), id);
    }
    // positions in the model's order within each namespace; an object with a parent (a trigger's table) written after
    // every object without one, so its parent's id is known
    let mut next: HashMap<&str, i32> = HashMap::new();
    let positions: Vec<i32> = model
        .objects
        .iter()
        .map(|o| {
            let n = next.entry(o.namespace.as_str()).or_insert(0);
            *n += 1;
            *n
        })
        .collect();
    let mut obj_ids: HashMap<(&str, &str, &str), String> = HashMap::new();
    for pass in [false, true] {
        for (o, pos) in model.objects.iter().zip(&positions).filter(|(o, _)| o.parent.is_some() == pass) {
            let parent = o.parent.as_ref().and_then(|(k, n)| obj_ids.get(&(o.namespace.as_str(), k.as_str(), n.as_str())).cloned());
            let ns = ns_ids.get(o.namespace.as_str()).ok_or_else(|| anyhow::anyhow!("{}.{} is in a namespace the read did not name", o.namespace, o.name))?;
            let id: String = db
                .query_one(&obj_insert, &[&design, &engine, ns, &o.kind, &o.name, &parent, pos, &o.comment])
                .await?
                .get(0);
            obj_ids.insert((o.namespace.as_str(), o.kind.as_str(), o.name.as_str()), id);
        }
    }
    let id_of = |o: &Object| {
        obj_ids
            .get(&(o.namespace.as_str(), o.kind.as_str(), o.name.as_str()))
            .cloned()
            .ok_or_else(|| anyhow::anyhow!("{}.{} was not written", o.namespace, o.name))
    };
    let mut col_ids: HashMap<(&str, &str, &str), String> = HashMap::new();
    for o in &model.objects {
        let oid = &id_of(o)?;
        for c in &o.columns {
            let id: String = db
                .query_one(&col_insert, &[&design, oid, &c.position, &c.name, &c.r#type, &c.nullable, &c.default, &c.generated, &c.stored, &c.collation, &c.comment])
                .await?
                .get(0);
            col_ids.insert((o.namespace.as_str(), o.name.as_str(), c.name.as_str()), id);
        }
    }
    for o in &model.objects {
        let oid = &id_of(o)?;
        for (n, k) in o.constraints.iter().enumerate() {
            // a foreign key's table read with this design is kept by its id; one outside it, by its name
            let target = k.to.as_ref().and_then(|(ns, t)| obj_ids.get(&(ns.as_str(), "table", t.as_str())).map(|id| (id.clone(), ns.as_str(), t.as_str())));
            let (to_object, to_namespace, to_name) = match (&k.to, &target) {
                (_, Some((id, _, _))) => (Some(id.clone()), None, None),
                (Some((ns, t)), None) => (None, Some(ns.clone()), Some(t.clone())),
                (None, None) => (None, None, None),
            };
            let expression = if k.kind == "check" { k.expression.clone() } else { None };
            let kid: String = db
                .query_one(
                    &key_insert,
                    &[&design, oid, &(n as i32 + 1), &k.name, &k.kind, &expression, &to_object, &to_namespace, &to_name, &k.on_delete, &k.on_update, &k.enforced],
                )
                .await?
                .get(0);
            for (m, c) in k.columns.iter().enumerate() {
                let to_col = k.to_columns.get(m);
                let (to_column, to_column_name) = match (&target, to_col) {
                    (Some((_, ns, t)), Some(tc)) => (col_ids.get(&(*ns, *t, tc.as_str())).cloned(), None),
                    (None, Some(tc)) => (None, Some(tc.clone())),
                    _ => (None, None),
                };
                let column = col_ids
                    .get(&(o.namespace.as_str(), o.name.as_str(), c.as_str()))
                    .ok_or_else(|| anyhow::anyhow!("the key {} of {}.{} names a column {c} the source did not list", k.name, o.namespace, o.name))?;
                db.execute(&key_col_insert, &[&design, &kid, &(m as i32 + 1), column, &to_column, &to_column_name]).await?;
            }
        }
        for (n, i) in o.indexes.iter().enumerate() {
            let iid: String = db.query_one(&idx_insert, &[&design, oid, &(n as i32 + 1), &i.name, &i.unique, &i.method]).await?.get(0);
            for (m, p) in i.parts.iter().enumerate() {
                let column = p.column.as_ref().and_then(|c| col_ids.get(&(o.namespace.as_str(), o.name.as_str(), c.as_str())).cloned());
                let expression = if column.is_some() { None } else { p.expression.clone().or_else(|| Some("(expression)".into())) };
                db.execute(&part_insert, &[&design, &iid, &(m as i32 + 1), &column, &expression, &p.descending]).await?;
            }
        }
    }
    Ok(model.objects.len())
}
