//! engine_mysql: a live MySQL server read into the plugin's tables, and a design written back as SQL.
//!
//! It is designed from MySQL's catalog and the plugin's tables, never from the Python prototype: the catalog's sources
//! are typed structs ([`catalog`]), `SHOW CREATE` is read only for what the catalog does not give ([`show`]), the read is
//! gentle and concurrent over a small pool ([`read`]), each destination table is one struct of vectors stored by one
//! statement ([`rows`], [`store`]), and a design is written back in the order the server checks ([`sql`]). What is read
//! lands exactly as the server holds it and is written back as the same server (decision exact-migration).
//!
//! The only public item is [`Mysql`]; every other module is the crate's own, so the compiler reports what is dead.

mod body_links;
mod catalog_rows;
mod column_type_map;
mod ddl_writer;
mod design_loader;
mod server_reader;
mod show_create_parser;
mod sql_quoting;
mod store_rows;
mod store_rows_builder;
mod store_writer;

use std::collections::BTreeMap;
use std::sync::Arc;
use std::time::Instant;

use async_trait::async_trait;
use schema_forge_engine::{
    BodyLink, Engine, EngineError, ImportReport, Mapped, Probe, ReadProgress, ReadScope, Source,
};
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
        let identity = server_reader::identify_source(source).await?;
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
            identity: identity.info.server_uuid,
            account: identity.info.current_user,
        })
    }

    async fn import(
        &self,
        store: &Store,
        source: &Source,
        scope: &ReadScope,
        _progress: &dyn ReadProgress,
        design: Uuid,
        turn: Uuid,
    ) -> Result<ImportReport, EngineError> {
        if !scope.everything {
            return Err(EngineError::Unsupported(
                "a read of chosen kinds or objects is not built yet: read everything".into(),
            ));
        }
        // the server is read first, holding no transaction in the store
        let started = Instant::now();
        let read = server_reader::read(source).await?;
        let read_time = started.elapsed();
        let rows = store_rows_builder::build(&read.catalog, &read.identity, design)?;
        let (objects, count) = (rows.objects.len(), rows.count());
        let started = Instant::now();
        let summary = format!(
            "imported {} from {}",
            read.identity.info.version,
            server_reader::host(source)?
        );
        let statements = store_writer::store_rows(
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
        let design = design_loader::load(store, &Account::Plugin(NAMESPACE.into()), design).await?;
        ddl_writer::write(&design)
    }

    async fn write_object(&self, store: &Store, design: Uuid, object: Uuid) -> Result<String, EngineError> {
        let design = design_loader::load(store, &Account::Plugin(NAMESPACE.into()), design).await?;
        ddl_writer::write_object(&design, object)
    }

    async fn write_objects(&self, store: &Store, design: Uuid) -> Result<BTreeMap<Uuid, String>, EngineError> {
        let design = design_loader::load(store, &Account::Plugin(NAMESPACE.into()), design).await?;
        let (sql, spans) = ddl_writer::write_tagged(&design)?;
        let mut out: BTreeMap<Uuid, String> = BTreeMap::new();
        for s in spans {
            out.entry(s.object).or_default().push_str(&sql[s.start..s.end]);
        }
        Ok(out)
    }

    async fn read_links(&self, store: &Store, design: Uuid) -> Result<Vec<BodyLink>, EngineError> {
        let design = design_loader::load(store, &Account::Plugin(NAMESPACE.into()), design).await?;
        Ok(body_links::read(&design))
    }

    fn arrow_type(&self, column_type: &str) -> Mapped {
        column_type_map::arrow_type(column_type)
    }
}
