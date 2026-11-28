//! engine_mysql: a live MySQL server read into the plugin's tables, and a design written back as SQL.
//!
//! It is designed from MySQL's catalog and the plugin's tables, never from the Python prototype: the catalog's sources
//! are typed structs ([`catalog`]), `SHOW CREATE` is read only for what the catalog does not give ([`show`]), the read is
//! gentle and concurrent over a small pool ([`read`]), each destination table is one struct of vectors stored by one
//! statement ([`rows`], [`store`]), and a design is written back in the order the server checks ([`sql`]). What is read
//! lands exactly as the server holds it and is written back as the same server (decision exact-migration).
//!
//! The only public item is [`Mysql`]; every other module is the crate's own, so the compiler reports what is dead.

mod build;
mod catalog;
mod load;
mod quote;
mod read;
mod rows;
mod show;
mod sql;
mod store;
mod types;

use std::sync::Arc;
use std::time::Instant;

use async_trait::async_trait;
use schema_forge_engine::{Engine, EngineError, ImportReport, Mapped, Probe, Source};
use schema_forge_store::{Account, Store};
use uuid::Uuid;

/// The engine's id in `cortex.engines`.
const ID: &str = "mysql";

/// The engine's namespace, and the account that writes it is `engine_mysql_service`.
const NAMESPACE: &str = "engine_mysql";

/// The MySQL engine, with its flavors: MySQL itself and Percona Server.
#[derive(Clone, Copy, Debug, Default)]
pub struct Mysql;

/// The versions the cortex declares for the engine, in order.
async fn declared_versions(store: &Store) -> Result<Vec<String>, EngineError> {
    Ok(store
        .read(&Account::Reader, async |tx| {
            let rows = tx
                .query(
                    "SELECT version FROM cortex.engine_versions WHERE engine = $1 ORDER BY position",
                    &[&ID],
                )
                .await?;
            Ok(rows.iter().map(|r| r.get::<_, String>(0)).collect())
        })
        .await?)
}

#[async_trait]
impl Engine for Mysql {
    fn id(&self) -> &'static str {
        ID
    }

    fn namespace(&self) -> &'static str {
        NAMESPACE
    }

    async fn probe(&self, store: &Store, source: &Source) -> Result<Probe, EngineError> {
        let identity = read::identify_source(source).await?;
        // a version the cortex does not declare is refused before anything else is read
        let version = identity.version.design();
        let declared = declared_versions(store).await?;
        if !declared.contains(&version) {
            return Err(EngineError::Source(format!(
                "the server is MySQL {} (version {version}), which engine mysql does not declare: it declares {}",
                identity.info.version,
                declared.join(", ")
            )));
        }
        Ok(Probe {
            version,
            flavor: identity.flavor,
        })
    }

    async fn import(
        &self,
        store: &Store,
        source: &Source,
        design: Uuid,
        turn: Uuid,
    ) -> Result<ImportReport, EngineError> {
        // the server is read first, holding no transaction in the store
        let started = Instant::now();
        let read = read::read(source).await?;
        let read_time = started.elapsed();
        let rows = build::build(&read.catalog, &read.identity, design)?;
        let (objects, count) = (rows.objects.len(), rows.count());
        let started = Instant::now();
        let summary = format!("imported {} from {}", read.identity.info.version, read::host(source)?);
        let statements = store::store_rows(
            store,
            &Account::Plugin(NAMESPACE.into()),
            Arc::new(rows),
            design,
            turn,
            &summary,
        )
        .await?;
        Ok(ImportReport {
            version: read.identity.info.version.clone(),
            flavor: read.identity.flavor.clone(),
            objects,
            rows: count,
            statements,
            read: read_time,
            stored: started.elapsed(),
        })
    }

    async fn write(&self, store: &Store, design: Uuid) -> Result<String, EngineError> {
        let design = load::load(store, &Account::Plugin(NAMESPACE.into()), design).await?;
        sql::write(&design)
    }

    fn arrow_type(&self, column_type: &str) -> Mapped {
        types::arrow_type(column_type)
    }
}
