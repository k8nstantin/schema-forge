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
mod connection_test;
mod ddl_writer;
mod design_loader;
mod read_choice;
mod saved_connection;
mod server_reader;
mod show_create_parser;
mod source_inventory;
mod sql_quoting;
mod store_rows;
mod store_rows_builder;
mod store_writer;

use std::collections::BTreeMap;
use std::sync::Arc;
use std::time::Instant;

use async_trait::async_trait;
use schema_forge_engine::{
    BodyLink, ConnectionField, Engine, EngineError, FieldValue, ImportReport, Inventory, Live, Mapped, Probe,
    ReadProgress, ReadScope, ReadStepDecl, SavedConnection, Source, TestStep,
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
        let identity = server_reader::identify_source(store, source).await?;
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
            account: identity.info.signed_in_as,
        })
    }

    async fn import(
        &self,
        store: &Store,
        source: &Source,
        scope: &ReadScope,
        progress: &dyn ReadProgress,
        design: Uuid,
        turn: Uuid,
    ) -> Result<ImportReport, EngineError> {
        // the server is read first, holding no transaction in the store: the chosen objects alone, every reference to
        // one left out kept by its name
        let started = Instant::now();
        let read = server_reader::read(store, source, scope, progress).await?;
        let read_time = started.elapsed();
        let told = server_reader::Told::start(progress, server_reader::STORE);
        let rows =
            store_rows_builder::build(&read.catalog, &read.held, &read.identity, design).map_err(|e| told.failed(e))?;
        let (objects, count) = (rows.objects.len(), rows.count());
        let started = Instant::now();
        let summary = format!("imported {} from {}", read.identity.info.version, read.host);
        let statements = store_writer::store_rows(
            store,
            &Account::Plugin(NAMESPACE.into()),
            Arc::new(rows),
            design,
            turn,
            &summary,
            &told,
        )
        .await
        .map_err(|e| told.failed(e))?;
        told.done(vec![("objects", objects), ("rows", count)], None);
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

    fn live(&self) -> Option<&dyn Live> {
        Some(self)
    }
}

/// MySQL's live part: its connection, its test, its inventory, its read's steps and limits (task SF-88, step 3).
#[async_trait]
impl Live for Mysql {
    fn connection_fields(&self) -> Vec<ConnectionField> {
        saved_connection::fields()
    }

    async fn save(
        &self,
        store: &Store,
        connection: Option<Uuid>,
        name: &str,
        comment: Option<&str>,
        values: &[FieldValue],
    ) -> Result<Uuid, EngineError> {
        saved_connection::save(store, connection, name, comment, values).await
    }

    async fn saved(&self, store: &Store, connections: &[Uuid]) -> Result<Vec<SavedConnection>, EngineError> {
        saved_connection::saved(store, connections).await
    }

    async fn remove(&self, store: &Store, connection: Uuid) -> Result<Vec<String>, EngineError> {
        saved_connection::remove(store, connection).await
    }

    async fn test(&self, store: &Store, source: &Source) -> Vec<TestStep> {
        connection_test::test(store, source, declared_versions(store).await).await
    }

    async fn inventory(&self, store: &Store, source: &Source) -> Result<Inventory, EngineError> {
        source_inventory::inventory(store, source).await
    }

    fn read_steps(&self, _version: &str) -> Vec<ReadStepDecl> {
        server_reader::read_steps()
    }

    fn limits(&self, connections: usize) -> Vec<String> {
        server_reader::limits(connections)
    }
}
