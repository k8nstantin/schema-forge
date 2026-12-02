//! A live part's save against a real `schema_forge` (task SF-88, step 2): the store `python3 tools/app/app_proofs.py`
//! installs and names in `SF_TEST_*`. The test's engine takes the id and namespace of the engine the store has plugged
//! in, since a connection's rows need an engine the cortex declares and a table that extends the connection; what it
//! writes is the test's own data.

use std::path::Path;

use async_trait::async_trait;
use schema_forge_engine::{
    ConnectionField, EngineError, FieldValue, Inventory, Live, ReadStepDecl, SavedConnection, Source, TestStep, Value,
    completed,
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

/// The engine the store has plugged in, by its id and namespace: the test's data, not a name in shared code.
const ENGINE: &str = "mysql";
const NAMESPACE: &str = "engine_mysql";

/// A live part of the test's own: a connection is the cortex's row and the engine's, written as the engine's account
/// in one transaction, two statements (a row a statement inserts is not yet seen by that statement's own fence).
struct Saving;

#[async_trait]
impl Live for Saving {
    fn connection_fields(&self) -> Vec<ConnectionField> {
        Vec::new()
    }
    async fn save(
        &self,
        store: &Store,
        _: Option<Uuid>,
        name: &str,
        comment: Option<&str>,
        values: &[FieldValue],
    ) -> Result<Uuid, EngineError> {
        let port = values
            .iter()
            .find_map(|v| match (&v.key[..], &v.value) {
                ("port", Value::Number(n)) => i32::try_from(*n).ok(),
                _ => None,
            })
            .ok_or_else(|| EngineError::Refused {
                field: "port".into(),
                why: "a whole number is needed".into(),
            })?;
        let (name, comment) = (name.to_string(), comment.map(str::to_string));
        let insert = format!(
            "INSERT INTO {NAMESPACE}.connections (id, host, port, user_name, password_kept, tls) \
             VALUES ($1, '127.0.0.1', $2, 'root', 'keychain', 'off')"
        );
        Ok(store
            .write(&Account::Plugin(NAMESPACE.into()), async move |tx| {
                let id: Uuid = tx
                    .query_one(
                        "INSERT INTO cortex.workspace_connections (name, engine, comment) VALUES ($1, $2, $3) RETURNING id",
                        &[&name, &ENGINE, &comment],
                    )
                    .await?
                    .get(0);
                tx.execute(insert.as_str(), &[&id, &port]).await?;
                Ok(id)
            })
            .await?)
    }
    async fn saved(&self, _: &Store, _: &[Uuid]) -> Result<Vec<SavedConnection>, EngineError> {
        Ok(Vec::new())
    }
    async fn remove(&self, store: &Store, connection: Uuid) -> Result<Vec<String>, EngineError> {
        store
            .write(&Account::Plugin(NAMESPACE.into()), async move |tx| {
                tx.execute("DELETE FROM cortex.workspace_connections WHERE id = $1", &[&connection])
                    .await?;
                Ok(())
            })
            .await?;
        Ok(vec!["password".into()])
    }
    async fn test(&self, _: &Store, _: &Source) -> Vec<TestStep> {
        completed(Vec::new())
    }
    async fn inventory(&self, _: &Store, _: &Source) -> Result<Inventory, EngineError> {
        Ok(Inventory::default())
    }
    fn read_steps(&self, _: &str) -> Vec<ReadStepDecl> {
        Vec::new()
    }
    fn limits(&self, _: usize) -> Vec<String> {
        Vec::new()
    }
}

/// The connection of a name, as the cortex's reader sees it: its id, and whether the engine's own row is there.
async fn connection_of(store: &Store, name: &str) -> Option<(Uuid, bool)> {
    let name = name.to_string();
    let own = format!("SELECT EXISTS (SELECT 1 FROM {NAMESPACE}.connections WHERE id = $1)");
    store
        .read(&Account::Reader, async |tx| {
            let Some(row) = tx
                .query_opt("SELECT id FROM cortex.workspace_connections WHERE name = $1", &[&name])
                .await?
            else {
                return Ok(None);
            };
            let id: Uuid = row.get(0);
            let has_own: bool = tx.query_one(own.as_str(), &[&id]).await?.get(0);
            Ok(Some((id, has_own)))
        })
        .await
        .expect("the connection's rows")
}

fn port(n: i64) -> Vec<FieldValue> {
    vec![FieldValue {
        key: "port".into(),
        value: Value::Number(n),
    }]
}

#[tokio::test]
#[ignore = "needs a store in a container: python3 tools/app/app_proofs.py runs it"]
async fn a_saved_connection_s_values_are_written_by_the_engine_whole_or_not_at_all() {
    let store = store();
    let live: &dyn Live = &Saving;
    // whole: both rows
    let whole = format!("whole_{}", Uuid::now_v7().simple());
    let id = live
        .save(&store, None, &whole, Some("a test's"), &port(3306))
        .await
        .expect("saved");
    assert_eq!(connection_of(&store, &whole).await, Some((id, true)));
    // not at all: the engine's row is refused (a port its table's check refuses), and the cortex's row goes with it
    let refused = format!("refused_{}", Uuid::now_v7().simple());
    let error = live
        .save(&store, None, &refused, None, &port(0))
        .await
        .expect_err("a port of 0 is refused");
    assert!(error.to_string().contains("check"), "{error}");
    assert_eq!(
        connection_of(&store, &refused).await,
        None,
        "the cortex's row was kept alone"
    );
    live.remove(&store, id).await.expect("removed");
    assert_eq!(connection_of(&store, &whole).await, None);
}
