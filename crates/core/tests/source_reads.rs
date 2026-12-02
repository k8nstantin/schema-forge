//! The one import path (task SF-88, step 4) against a real `schema_forge`: the store `python3 tools/app/app_proofs.py`
//! makes and names in `SF_TEST_*`. The engine is the test's own, its id one the cortex declares; each test reads from a
//! connection of its own into a design of its own, so the tests run side by side.

use std::path::Path;
use std::time::Duration;

use async_trait::async_trait;
use schema_forge_core::{CoreError, Cortex, DIED, DesignId, ReadInto, ReadRequest, TurnKind};
use schema_forge_engine::{
    BodyLink, ConnectionField, Engine, EngineError, EnvironmentSecrets, Fidelity, FieldValue, ImportReport, Inventory,
    Live, Location, Mapped, NoProgress, Probe, ReadEvent, ReadProgress, ReadScope, ReadStepDecl, SavedConnection,
    ScopeObject, Source, StepState, TestStep,
};
use schema_forge_store::{Account, Accounts, Endpoint, Store};
use uuid::Uuid;

fn env(name: &str) -> String {
    std::env::var(name).unwrap_or_else(|_| panic!("{name} is not set: run python3 tools/app/app_proofs.py"))
}

fn store() -> Store {
    let accounts = Accounts::read(Path::new(&env("SF_TEST_ACCOUNTS"))).expect("the accounts file");
    Store::new(
        Endpoint::new(env("SF_TEST_HOST"), env("SF_TEST_PORT").parse().expect("SF_TEST_PORT")),
        accounts,
    )
}

fn cortex() -> Cortex {
    Cortex::new(store())
}

/// A cortex whose turns are held only this long from each push.
fn leased(seconds: u64) -> Cortex {
    Cortex::new(store()).with_lease(Duration::from_secs(seconds))
}

/// What the test engine's import does.
#[derive(Clone, Copy)]
enum Imports {
    /// Tells its two steps and stores nothing.
    Stores,
    /// Fails in its definitions step, storing nothing.
    Fails,
    /// Ends its own turn, as a commit does, so the read's commit never lands.
    EndsTheTurn,
    /// Never ends: a read whose process is alive, or one that dies when it is dropped.
    Hangs,
}

/// An engine of the test's own, with a live part.
struct Test(Imports);

fn event(step: &str, state: StepState, statement: Option<&str>, statements: u32) -> ReadEvent {
    ReadEvent {
        step: step.into(),
        state,
        statement: statement.map(Into::into),
        statements,
        counts: Vec::new(),
        why: None,
    }
}

#[async_trait]
impl Engine for Test {
    fn id(&self) -> &'static str {
        "mysql"
    }
    fn namespace(&self) -> &'static str {
        "engine_mysql"
    }
    async fn probe(&self, _: &Store, _: &Source) -> Result<Probe, EngineError> {
        Ok(Probe {
            version: "8.0".into(),
            flavor: "mysql".into(),
            identity: Some("3e11fa47-71ca-11e1-9e33-c80aa9429562".into()),
            account: "reader@%".into(),
        })
    }
    async fn import(
        &self,
        store: &Store,
        _: &Source,
        _: &ReadScope,
        progress: &dyn ReadProgress,
        _: Uuid,
        turn: Uuid,
    ) -> Result<ImportReport, EngineError> {
        match self.0 {
            Imports::Stores => {
                progress.event(event("version", StepState::Started, None, 0));
                progress.event(event("version", StepState::Sent, Some("SELECT @@version"), 1));
                let mut done = event("version", StepState::Done, None, 1);
                done.counts = vec![("tables".into(), 3)];
                progress.event(done);
                let mut skipped = event("definitions", StepState::Skipped, None, 0);
                skipped.why = Some("no kind of it chosen".into());
                progress.event(skipped);
            }
            Imports::Fails => {
                progress.event(event("definitions", StepState::Started, None, 0));
                progress.event(event(
                    "definitions",
                    StepState::Sent,
                    Some("SHOW CREATE TABLE `shop`.`orders`"),
                    1,
                ));
                let mut failed = event("definitions", StepState::Failed, None, 1);
                failed.why = Some("the server went away".into());
                progress.event(failed);
                return Err(EngineError::Source("the server went away".into()));
            }
            Imports::EndsTheTurn => {
                store
                    .write(&Account::Service, async move |tx| {
                        tx.execute(
                            "UPDATE cortex.turns SET state = 'committed', ended_at = now() WHERE id = $1 AND state = 'open'",
                            &[&turn],
                        )
                        .await?;
                        Ok(())
                    })
                    .await?;
            }
            Imports::Hangs => {
                progress.event(event("version", StepState::Started, None, 0));
                std::future::pending::<()>().await;
            }
        }
        Ok(ImportReport {
            version: "8.0.46".into(),
            flavor: "mysql".into(),
            objects: 0,
            rows: 0,
            statements: 2,
            read: Duration::ZERO,
            stored: Duration::ZERO,
        })
    }
    async fn write(&self, _: &Store, _: Uuid) -> Result<String, EngineError> {
        Ok(String::new())
    }
    async fn write_object(&self, _: &Store, _: Uuid, _: Uuid) -> Result<String, EngineError> {
        Ok(String::new())
    }
    async fn write_objects(&self, _: &Store, _: Uuid) -> Result<std::collections::BTreeMap<Uuid, String>, EngineError> {
        Ok(std::collections::BTreeMap::new())
    }
    async fn read_links(&self, _: &Store, _: Uuid) -> Result<Vec<BodyLink>, EngineError> {
        Ok(Vec::new())
    }
    fn arrow_type(&self, _: &str) -> Mapped {
        Mapped {
            data_type: arrow_schema::DataType::Utf8,
            fidelity: Fidelity::Exact,
        }
    }
    fn live(&self) -> Option<&dyn Live> {
        Some(self)
    }
}

#[async_trait]
impl Live for Test {
    fn connection_fields(&self) -> Vec<ConnectionField> {
        Vec::new()
    }
    async fn save(
        &self,
        _: &Store,
        _: Option<Uuid>,
        _: &str,
        _: Option<&str>,
        _: &[FieldValue],
    ) -> Result<Uuid, EngineError> {
        Err(EngineError::Unsupported("the test's engine saves nothing".into()))
    }
    async fn saved(&self, _: &Store, _: &[Uuid]) -> Result<Vec<SavedConnection>, EngineError> {
        Ok(Vec::new())
    }
    async fn remove(&self, _: &Store, _: Uuid) -> Result<Vec<String>, EngineError> {
        Ok(Vec::new())
    }
    async fn test(&self, _: &Store, _: &Source) -> Vec<TestStep> {
        Vec::new()
    }
    async fn inventory(&self, _: &Store, _: &Source) -> Result<Inventory, EngineError> {
        Err(EngineError::Unsupported("the test's engine lists nothing".into()))
    }
    fn read_steps(&self, _: &str) -> Vec<ReadStepDecl> {
        ["version", "definitions"]
            .iter()
            .map(|id| ReadStepDecl {
                id: (*id).into(),
                name: format!("the {id}"),
                gathers: String::new(),
                why: String::new(),
            })
            .collect()
    }
    fn limits(&self, _: usize) -> Vec<String> {
        Vec::new()
    }
}

/// A connection of the workspace, written as the engine's own account writes one.
async fn connection(c: &Cortex) -> Uuid {
    let name = format!("c_{}", Uuid::now_v7().simple());
    c.store()
        .write(&Account::Plugin("engine_mysql".into()), async |tx| {
            Ok(tx
                .query_one(
                    "INSERT INTO cortex.workspace_connections (name, engine) VALUES ($1, 'mysql') RETURNING id",
                    &[&name],
                )
                .await?
                .get(0))
        })
        .await
        .expect("a connection")
}

fn request(into: ReadInto, connection: Uuid, scope: ReadScope) -> ReadRequest {
    ReadRequest {
        into,
        connection: Some(connection),
        source: Source {
            location: Location::Saved(connection),
            secrets: std::sync::Arc::new(EnvironmentSecrets),
            connections: 2,
        },
        scope,
        author: "test".into(),
        pause: Duration::from_millis(10),
    }
}

fn new_design(prefix: &str) -> ReadInto {
    ReadInto::New {
        name: format!("{prefix}_{}", Uuid::now_v7().simple()),
        flavor: None,
    }
}

/// A read's outcome, its error and its turn's state.
async fn read_row(c: &Cortex, read: Uuid) -> (String, Option<String>, Option<String>) {
    c.store()
        .read(&Account::Reader, async |tx| {
            let r = tx
                .query_one(
                    "SELECT r.outcome, r.error, t.state FROM cortex.source_reads r LEFT JOIN cortex.turns t ON t.id = r.turn \
                     WHERE r.id = $1",
                    &[&read],
                )
                .await?;
            Ok((r.get(0), r.get(1), r.get(2)))
        })
        .await
        .expect("the read")
}

/// How many rows a query of one parameter counts.
async fn count(c: &Cortex, sql: &str, id: Uuid) -> i64 {
    c.store()
        .read(&Account::Reader, async |tx| {
            Ok(tx.query_one(sql, &[&id]).await?.get::<_, i64>(0))
        })
        .await
        .expect("a count")
}

#[tokio::test]
#[ignore = "needs a store in a container: python3 tools/app/app_proofs.py runs it"]
async fn a_read_writes_its_source_read_its_steps_and_its_counts_and_the_design_s_connection_names_its_choice() {
    let c = cortex();
    let conn = connection(&c).await;
    let scope = ReadScope {
        everything: false,
        kinds: vec!["mysql/table".into()],
        objects: vec![ScopeObject {
            kind: Some("mysql/table".into()),
            namespace: Some("shop".into()),
            name: Some("orders".into()),
            pattern: None,
        }],
    };
    let stored = c
        .read_source(
            &Test(Imports::Stores),
            &request(new_design("w"), conn, scope),
            &NoProgress,
        )
        .await
        .expect("the read");
    let read = stored.read;
    let row = c
        .store()
        .read(&Account::Reader, async |tx| {
            let r = tx
                .query_one(
                    "SELECT outcome, connection, source_version, flavor, source_identity, account, connections, objects, statements, \
                     scope, turn IS NOT NULL FROM cortex.source_reads WHERE id = $1",
                    &[&read],
                )
                .await?;
            Ok((
                (
                    r.get::<_, String>(0),
                    r.get::<_, Option<Uuid>>(1),
                    r.get::<_, Option<String>>(2),
                    r.get::<_, Option<String>>(3),
                    r.get::<_, Option<String>>(4),
                    r.get::<_, Option<String>>(5),
                ),
                (
                    r.get::<_, i32>(6),
                    r.get::<_, Option<i32>>(7),
                    r.get::<_, Option<i32>>(8),
                    r.get::<_, Option<Uuid>>(9),
                    r.get::<_, bool>(10),
                ),
            ))
        })
        .await
        .expect("the read's row");
    assert_eq!(
        row.0,
        (
            "stored".into(),
            Some(conn),
            Some("8.0.46".into()),
            Some("mysql".into()),
            Some("3e11fa47-71ca-11e1-9e33-c80aa9429562".into()),
            Some("reader@%".into())
        )
    );
    let (connections, objects, statements, scope, has_turn) = row.1;
    assert_eq!(
        (connections, objects, statements, has_turn),
        (2, Some(0), Some(1), true)
    );
    let scope = scope.expect("the read names its choice");
    // the steps as they went, each at its place, with what it sent and counted, and why one was skipped
    let steps = c
        .store()
        .read(&Account::Reader, async |tx| {
            Ok(tx
                .query(
                    "SELECT s.position, s.step, s.name, s.state, s.why, s.statements, s.last_statement, \
                     (SELECT string_agg(k.label || '=' || k.value, ',' ORDER BY k.position) FROM cortex.source_read_counts k WHERE k.step = s.id) \
                     FROM cortex.source_read_steps s WHERE s.read = $1 ORDER BY s.position",
                    &[&read],
                )
                .await?
                .iter()
                .map(|r| {
                    (
                        r.get::<_, i32>(0),
                        r.get::<_, String>(1),
                        r.get::<_, String>(2),
                        r.get::<_, String>(3),
                        r.get::<_, Option<String>>(4),
                        r.get::<_, i32>(5),
                        r.get::<_, Option<String>>(6),
                        r.get::<_, Option<String>>(7),
                    )
                })
                .collect::<Vec<_>>())
        })
        .await
        .expect("the steps");
    assert_eq!(
        steps,
        vec![
            (
                1,
                "version".into(),
                "the version".into(),
                "done".into(),
                None,
                1,
                Some("SELECT @@version".into()),
                Some("tables=3".into())
            ),
            (
                2,
                "definitions".into(),
                "the definitions".into(),
                "skipped".into(),
                Some("no kind of it chosen".into()),
                0,
                None,
                None
            ),
        ]
    );
    // the choice, as typed rows, and the design's connection naming it
    let choice = c
        .store()
        .read(&Account::Reader, async |tx| {
            let s = tx
                .query_one(
                    "SELECT s.connection, s.everything, \
                     (SELECT string_agg(kind, ',') FROM cortex.read_scope_kinds WHERE scope = s.id), \
                     (SELECT string_agg(kind || ' ' || namespace || '.' || name, ',') FROM cortex.read_scope_objects WHERE scope = s.id), \
                     (SELECT connection = s.connection AND scope = s.id FROM cortex.workspace_design_connections WHERE design = $2) \
                     FROM cortex.read_scopes s WHERE s.id = $1",
                    &[&scope, &stored.design.id],
                )
                .await?;
            Ok((
                s.get::<_, Uuid>(0),
                s.get::<_, bool>(1),
                s.get::<_, Option<String>>(2),
                s.get::<_, Option<String>>(3),
                s.get::<_, Option<bool>>(4),
            ))
        })
        .await
        .expect("the choice");
    assert_eq!(
        choice,
        (
            conn,
            false,
            Some("mysql/table".into()),
            Some("mysql/table shop.orders".into()),
            Some(true)
        )
    );
}

#[tokio::test]
#[ignore = "needs a store in a container: python3 tools/app/app_proofs.py runs it"]
async fn a_read_that_fails_leaves_its_turn_rejected_its_design_empty_and_its_source_read_failed_with_where_and_why() {
    let c = cortex();
    let conn = connection(&c).await;
    let failed = c
        .read_source(
            &Test(Imports::Fails),
            &request(new_design("f"), conn, ReadScope::everything()),
            &NoProgress,
        )
        .await;
    let Err(CoreError::ReadFailed { read, design, why }) = failed else {
        panic!("the read failed: {failed:?}");
    };
    assert!(
        why.contains("the definitions") && why.contains("the server went away"),
        "{why}"
    );
    let (outcome, error, turn) = read_row(&c, read).await;
    assert_eq!(
        (outcome.as_str(), error.as_deref(), turn.as_deref()),
        ("failed", Some(why.as_str()), Some("rejected"))
    );
    // its design kept, holding nothing: no turn but the rejected one, no row of the model
    assert_eq!(
        count(
            &c,
            "SELECT count(*) FROM cortex.turns WHERE design = $1 AND state <> 'rejected'",
            design.0
        )
        .await,
        0
    );
    assert_eq!(
        count(&c, "SELECT count(*) FROM cortex.designs WHERE id = $1", design.0).await,
        1
    );
    assert_eq!(
        count(&c, "SELECT count(*) FROM cortex.objects WHERE design = $1", design.0).await,
        0
    );
    // the step it failed at, failed with its why
    assert_eq!(
        count(
            &c,
            "SELECT count(*) FROM cortex.source_read_steps WHERE read = $1 AND step = 'definitions' AND state = 'failed' \
             AND why = 'the server went away' AND last_statement = 'SHOW CREATE TABLE `shop`.`orders`'",
            read
        )
        .await,
        1
    );
}

#[tokio::test]
#[ignore = "needs a store in a container: python3 tools/app/app_proofs.py runs it"]
async fn a_read_into_a_design_that_holds_nothing_stores_and_one_into_a_design_that_holds_something_is_refused() {
    let c = cortex();
    let conn = connection(&c).await;
    let Err(CoreError::ReadFailed { design, .. }) = c
        .read_source(
            &Test(Imports::Fails),
            &request(new_design("e"), conn, ReadScope::everything()),
            &NoProgress,
        )
        .await
    else {
        panic!("the first read failed");
    };
    // read again into the design the failed read left holding nothing
    let stored = c
        .read_source(
            &Test(Imports::Stores),
            &request(ReadInto::Empty(design), conn, ReadScope::everything()),
            &NoProgress,
        )
        .await
        .expect("a read into a design that holds nothing stores");
    assert_eq!(stored.design.id, design);
    // now it holds something: a read into it is refused, and makes nothing
    let reads = count(
        &c,
        "SELECT count(*) FROM cortex.source_reads WHERE design = $1",
        design.0,
    )
    .await;
    let refused = c
        .read_source(
            &Test(Imports::Stores),
            &request(ReadInto::Empty(design), conn, ReadScope::everything()),
            &NoProgress,
        )
        .await;
    let Err(CoreError::ReadRefused(why)) = refused else {
        panic!("refused: {refused:?}");
    };
    assert!(why.contains("holds something"), "{why}");
    assert_eq!(
        count(
            &c,
            "SELECT count(*) FROM cortex.source_reads WHERE design = $1",
            design.0
        )
        .await,
        reads
    );
}

#[tokio::test]
#[ignore = "needs a store in a container: python3 tools/app/app_proofs.py runs it"]
async fn a_read_stored_whose_commit_never_lands_removes_its_design_and_its_source_read() {
    let c = cortex();
    let conn = connection(&c).await;
    let removed = c
        .read_source(
            &Test(Imports::EndsTheTurn),
            &request(new_design("r"), conn, ReadScope::everything()),
            &NoProgress,
        )
        .await;
    let Err(CoreError::ReadRemoved { design, why }) = removed else {
        panic!("removed: {removed:?}");
    };
    assert!(why.contains("the design is removed"), "{why}");
    assert_eq!(
        count(&c, "SELECT count(*) FROM cortex.designs WHERE id = $1", design.0).await,
        0
    );
    assert_eq!(
        count(
            &c,
            "SELECT count(*) FROM cortex.source_reads WHERE design = $1",
            design.0
        )
        .await,
        0
    );
    assert_eq!(
        count(
            &c,
            "SELECT count(*) FROM cortex.source_reads WHERE connection = $1",
            conn
        )
        .await,
        0,
        "its source read went with it"
    );
}

#[tokio::test]
#[ignore = "needs a store in a container: python3 tools/app/app_proofs.py runs it"]
async fn a_read_whose_process_died_is_ended_its_turn_ended_and_its_connection_freed() {
    let c = leased(1);
    let conn = connection(&c).await;
    let engine = Test(Imports::Hangs);
    let req = request(new_design("d"), conn, ReadScope::everything());
    let claimed = c.claim_read(&engine, &req).await.expect("claimed");
    let read = claimed.read;
    // the process dies: the read is dropped mid-way, its turn open, its heartbeat gone
    let dropped = tokio::time::timeout(
        Duration::from_millis(500),
        c.run_read(&engine, &req, claimed, &NoProgress),
    )
    .await;
    assert!(dropped.is_err(), "the read was dropped while it ran");
    assert_eq!(read_row(&c, read).await.0, "running");
    tokio::time::sleep(Duration::from_millis(1500)).await;
    c.end_dead_reads("test").await.expect("ended");
    let (outcome, error, turn) = read_row(&c, read).await;
    assert_eq!(
        (outcome.as_str(), error.as_deref(), turn.as_deref()),
        ("failed", Some(DIED), Some("rejected"))
    );
    // its connection freed: a new read of it is claimed
    let again = c
        .read_source(
            &Test(Imports::Stores),
            &request(new_design("d"), conn, ReadScope::everything()),
            &NoProgress,
        )
        .await;
    assert!(again.is_ok(), "{again:?}");
}

#[tokio::test]
#[ignore = "needs a store in a container: python3 tools/app/app_proofs.py runs it"]
async fn a_read_whose_process_died_after_its_commit_is_ended_stored() {
    let c = cortex();
    let conn = connection(&c).await;
    let req = request(new_design("a"), conn, ReadScope::everything());
    let claimed = c.claim_read(&Test(Imports::Stores), &req).await.expect("claimed");
    // what run_read does up to the commit, then the process dies before the read says it stored
    let turn = c
        .open_turn(
            &Account::Service,
            claimed.design.id,
            claimed.design.main,
            TurnKind::Import,
            "test",
            None,
        )
        .await
        .expect("its turn");
    let (read, turn_id) = (claimed.read, turn.id);
    c.store()
        .write(&Account::Service, async |tx| {
            tx.execute(
                "UPDATE cortex.source_reads SET turn = $2 WHERE id = $1",
                &[&read, &turn_id],
            )
            .await?;
            Ok(())
        })
        .await
        .expect("the read names its turn");
    c.commit(&Account::Service, &turn, None).await.expect("committed");
    c.end_dead_reads("test").await.expect("ended");
    let (outcome, error, state) = read_row(&c, read).await;
    assert_eq!(
        (outcome.as_str(), error, state.as_deref()),
        ("stored", None, Some("committed"))
    );
}

#[tokio::test]
#[ignore = "needs a store in a container: python3 tools/app/app_proofs.py runs it"]
async fn a_read_another_process_is_running_is_never_ended() {
    let c = leased(3);
    let conn = connection(&c).await;
    let engine = Test(Imports::Hangs);
    let req = request(new_design("l"), conn, ReadScope::everything());
    let claimed = c.claim_read(&engine, &req).await.expect("claimed");
    let read = claimed.read;
    // the read runs, its heartbeat pushing its lease; another process looks for dead reads past the lease
    let other = leased(3);
    tokio::select! {
        _ = c.run_read(&engine, &req, claimed, &NoProgress) => panic!("the read never ends"),
        () = async {
            tokio::time::sleep(Duration::from_secs(4)).await;
            other.end_dead_reads("another process").await.expect("looked");
        } => {}
    }
    let (outcome, _, turn) = read_row(&other, read).await;
    assert_eq!((outcome.as_str(), turn.as_deref()), ("running", Some("open")));
}

#[tokio::test]
#[ignore = "needs a store in a container: python3 tools/app/app_proofs.py runs it"]
async fn two_reads_of_one_connection_at_once_leave_one_design_and_one_read() {
    let c = cortex();
    let conn = connection(&c).await;
    let engine = Test(Imports::Stores);
    let (one, two) = (
        request(new_design("t"), conn, ReadScope::everything()),
        request(new_design("t"), conn, ReadScope::everything()),
    );
    let (a, b) = tokio::join!(c.claim_read(&engine, &one), c.claim_read(&engine, &two));
    let refused = match (&a, &b) {
        (Ok(_), Err(CoreError::ReadRefused(why))) | (Err(CoreError::ReadRefused(why)), Ok(_)) => why.clone(),
        _ => panic!("one claimed, one refused: {a:?} {b:?}"),
    };
    assert!(refused.contains("already being read"), "{refused}");
    let names: Vec<String> = [&one, &two]
        .iter()
        .map(|r| match &r.into {
            ReadInto::New { name, .. } => name.clone(),
            ReadInto::Empty(_) => String::new(),
        })
        .collect();
    let designs = c
        .store()
        .read(&Account::Reader, async |tx| {
            Ok(tx
                .query_one("SELECT count(*) FROM cortex.designs WHERE name = ANY($1)", &[&names])
                .await?
                .get::<_, i64>(0))
        })
        .await
        .expect("the designs");
    assert_eq!(designs, 1, "one design");
    assert_eq!(
        count(
            &c,
            "SELECT count(*) FROM cortex.source_reads WHERE connection = $1",
            conn
        )
        .await,
        1,
        "one read"
    );
}

#[tokio::test]
#[ignore = "needs a store in a container: python3 tools/app/app_proofs.py runs it"]
async fn a_read_whose_turn_never_opened_is_ended_once_a_lease_has_passed() {
    let c = leased(1);
    let conn = connection(&c).await;
    let claimed = c
        .claim_read(
            &Test(Imports::Stores),
            &request(new_design("n"), conn, ReadScope::everything()),
        )
        .await
        .expect("claimed");
    // its process died between the claim and the turn: within a lease it may be alive, so it is left
    c.end_dead_reads("test").await.expect("looked");
    assert_eq!(read_row(&c, claimed.read).await.0, "running");
    tokio::time::sleep(Duration::from_millis(1500)).await;
    c.end_dead_reads("test").await.expect("ended");
    let (outcome, error, turn) = read_row(&c, claimed.read).await;
    assert_eq!((outcome.as_str(), error.as_deref(), turn), ("failed", Some(DIED), None));
    assert_eq!(
        count(
            &c,
            "SELECT count(*) FROM cortex.turns WHERE design = $1",
            claimed.design.id.0
        )
        .await,
        0,
        "its design holds nothing"
    );
}

#[tokio::test]
#[ignore = "needs a store in a container: python3 tools/app/app_proofs.py runs it"]
async fn a_read_whose_turn_cannot_open_ends_failed_at_once_and_frees_its_connection() {
    let c = cortex();
    let conn = connection(&c).await;
    let engine = Test(Imports::Stores);
    let req = request(new_design("h"), conn, ReadScope::everything());
    let claimed = c.claim_read(&engine, &req).await.expect("claimed");
    let design: DesignId = claimed.design.id;
    // another process holds the design before the read's turn opens
    c.open_turn(
        &Account::Service,
        design,
        claimed.design.main,
        TurnKind::Edit,
        "another process",
        None,
    )
    .await
    .expect("the other turn");
    let read = claimed.read;
    let failed = c.run_read(&engine, &req, claimed, &NoProgress).await;
    let Err(CoreError::ReadFailed { why, .. }) = failed else {
        panic!("failed: {failed:?}");
    };
    assert!(why.contains("another process"), "it says who holds it: {why}");
    let (outcome, error, turn) = read_row(&c, read).await;
    assert_eq!(
        (outcome.as_str(), error.as_deref(), turn),
        ("failed", Some(why.as_str()), None)
    );
    // its connection freed at once
    c.claim_read(&engine, &request(new_design("h"), conn, ReadScope::everything()))
        .await
        .expect("the connection is free");
}
