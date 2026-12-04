//! The engines installed in this build, the one place that names them (docs/live_database_connections.xml: core and
//! the server pass a connection's id; the engine does the rest). axon asks by an engine's id, as the store keeps it in
//! cortex.engines, and gets the engine's form, its saving of a connection, its list and its test.

use std::collections::HashMap;

use deadpool_postgres::Pool;
pub use engine_live::model::{Model, Object};
pub use engine_live::{Form, Namespaces, Probe, ReadEvent, ReadFailure, SecretKept, Summary, TestResult};
use serde_json::{Map, Value};
use tokio::sync::mpsc::Sender;

/// An installed engine with a live part: its id in the store and the account that writes its connections.
pub struct Installed {
    pub engine: &'static str,
    pub account: &'static str,
}

pub const INSTALLED: &[Installed] = &[Installed { engine: engine_mysql::ENGINE, account: engine_mysql::ACCOUNT }];

/// The engine's connection form, or none when no installed engine has that id.
pub fn form(engine: &str) -> Option<Form> {
    match engine {
        engine_mysql::ENGINE => Some(engine_mysql::form()),
        _ => None,
    }
}

/// Saves a connection with the engine's own account (`accounts` holds each installed engine's pool by its account).
pub async fn save(engine: &str, accounts: &HashMap<&'static str, Pool>, name: &str, comment: Option<&str>, values: &Map<String, Value>, kept: SecretKept) -> Result<String, String> {
    match engine {
        engine_mysql::ENGINE => {
            let pool = accounts.get(engine_mysql::ACCOUNT).ok_or("the engine's account is not signed in")?;
            engine_mysql::save(pool, name, comment, values, kept).await
        }
        _ => Err(format!("no installed engine {engine} can connect")),
    }
}

/// Every installed engine's connections, each with its engine's id.
pub async fn list(reader: &Pool) -> Result<Vec<(&'static str, Summary)>, String> {
    let mut out = Vec::new();
    out.extend(engine_mysql::list(reader).await?.into_iter().map(|s| (engine_mysql::ENGINE, s)));
    Ok(out)
}

/// What a design read from the connection is made for, found by signing in (before any design is made).
pub async fn probe(engine: &str, reader: &Pool, id: &str) -> Result<Probe, String> {
    match engine {
        engine_mysql::ENGINE => engine_mysql::schema_reader::probe(reader, id).await,
        _ => Err(format!("no installed engine {engine} can read")),
    }
}

/// The namespaces the connection can read, and the system ones its engine hides.
pub async fn namespaces(engine: &str, reader: &Pool, id: &str) -> Result<Namespaces, String> {
    match engine {
        engine_mysql::ENGINE => engine_mysql::schema_reader::namespaces(reader, id).await,
        _ => Err(format!("no installed engine {engine} can read")),
    }
}

/// One namespace read whole into the shared model, every step and statement reported on `events`.
pub async fn read(engine: &str, reader: &Pool, id: &str, namespace: &str, events: &Sender<ReadEvent>) -> Result<Model, ReadFailure> {
    match engine {
        engine_mysql::ENGINE => engine_mysql::schema_reader::read(reader, id, namespace, events).await,
        _ => Err(ReadFailure { why: format!("no installed engine {engine} can read"), refused: false }),
    }
}

/// The steps of the engine's read in order, each its id, its name in words and its short name.
pub fn read_steps(engine: &str) -> &'static [(&'static str, &'static str, &'static str)] {
    match engine {
        engine_mysql::ENGINE => &engine_mysql::schema_reader::STEPS,
        _ => &[],
    }
}

/// The grant, as the engine writes it, that lets `account` read every definition in `namespace`, when the source's
/// refusal (errno) was a missing privilege.
pub fn remedy(engine: &str, account: &str, namespace: &str, errno: u16, source_version: &str) -> Option<String> {
    match engine {
        engine_mysql::ENGINE => engine_mysql::schema_reader::remedy(account, namespace, errno, source_version),
        _ => None,
    }
}

/// The engine's test of one of its connections.
pub async fn test(engine: &str, reader: &Pool, id: &str) -> Result<TestResult, String> {
    match engine {
        engine_mysql::ENGINE => engine_mysql::test(reader, id).await,
        _ => Err(format!("no installed engine {engine} can connect")),
    }
}
