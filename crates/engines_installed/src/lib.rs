//! The engines installed in this build, the one place that names them (docs/live_database_connections.xml: core and
//! the server pass a connection's id; the engine does the rest). axon asks by an engine's id, as the store keeps it in
//! cortex.engines, and gets the engine's form, its saving of a connection, its list and its test.

use std::collections::HashMap;

use deadpool_postgres::Pool;
pub use engine_live::{Form, SecretKept, Summary, TestResult};
use serde_json::{Map, Value};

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

/// The engine's test of one of its connections.
pub async fn test(engine: &str, reader: &Pool, id: &str) -> Result<TestResult, String> {
    match engine {
        engine_mysql::ENGINE => engine_mysql::test(reader, id).await,
        _ => Err(format!("no installed engine {engine} can connect")),
    }
}
