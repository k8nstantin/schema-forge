//! The read of a live server: gentle, concurrent over a small pool, typed.
//!
//! A pool of `Source::connections` connections. Each connection's session is set on every new connection and again
//! after every reset (quirk driver-session-reset): mysql_async's pool resets a connection each time it is returned,
//! which clears the session, so the settings go to `setup`, which it runs after every reset, never to `init`, which
//! it runs once. Every statement names its database; nothing is ever `USE`d.

use futures_util::stream::{self, StreamExt};
use futures_util::try_join;
use mysql_async::prelude::{FromRow, Queryable};
use mysql_async::{Opts, OptsBuilder, Pool, PoolConstraints, PoolOpts, SslOpts};
use schema_forge_engine::{EngineError, ExposeSecret, Location, Source};

use crate::catalog_rows::{Catalog, Queries, Sources, Version, fetch};
use crate::show_create_parser::{
    AccountShow, Name, RoutineKind, RoutineName, RoutineShow, TableShow, UserName, ViewShow, parse_account,
    parse_routine, parse_table, parse_view,
};
use crate::sql_quoting;

/// A failure of the server's driver, as the engine's error.
pub(crate) fn source(e: mysql_async::Error) -> EngineError {
    EngineError::Source(e.to_string())
}

/// The settings of a read's session: read only, a short wait for a lock, a time limit on every statement, no SQL mode
/// (so every statement is written plainly), utf8mb4 on the wire, and the password hashes as `0x` hex where binary
/// (`print_identified_with_as_hex`, 8.0.17 and later: the versioned comment is skipped by older servers).
const SESSION: [&str; 6] = [
    "SET SESSION TRANSACTION READ ONLY",
    "SET SESSION lock_wait_timeout = 5",
    "SET SESSION max_execution_time = 10000",
    "SET SESSION sql_mode = ''",
    "SET NAMES utf8mb4",
    "SET @schema_forge_read = 1 /*!80017 , SESSION print_identified_with_as_hex = ON */",
];

/// The harness's address (`mysql://user@host:port`), parsed by the driver: only this engine reads it.
fn address_opts(address: &str) -> Result<Opts, EngineError> {
    Opts::from_url(address).map_err(|e| EngineError::Source(format!("the source's address: {e}")))
}

/// The driver's options for a source: where it is, its password asked of the app's keeping only here, where the
/// connection opens, its pool, its TLS, and the session's settings run after every reset.
pub(crate) async fn opts(source: &Source) -> Result<Opts, EngineError> {
    let (base, password, tls) = match &source.location {
        Location::Address { address, password, tls } => {
            let password = match password {
                Some(kept) => Some(source.secrets.secret(None, kept).await?),
                None => None,
            };
            (address_opts(address)?, password, *tls)
        }
        Location::Saved(connection) => {
            return Err(EngineError::Unsupported(format!(
                "connection {connection}: a saved connection is not read by this build"
            )));
        }
    };
    let constraints = PoolConstraints::new(1, source.connections.max(1))
        .ok_or_else(|| EngineError::Source("a pool of no connection".into()))?;
    let mut builder = OptsBuilder::from_opts(base)
        .pass(Some(
            password
                .as_ref()
                .map_or_else(String::new, |p| p.expose_secret().to_string()),
        ))
        .pool_opts(PoolOpts::default().with_constraints(constraints))
        .setup(SESSION.to_vec())
        .prefer_socket(false);
    if tls {
        builder = builder.ssl_opts(Some(SslOpts::default()));
    }
    Ok(builder.into())
}

/// What the server says it is.
#[derive(Clone, Debug, FromRow)]
pub(crate) struct ServerInfo {
    pub version: String,
    pub version_comment: String,
    pub character_set_server: String,
    pub collation_server: String,
    pub lower_case_table_names: i64,
    pub sql_mode: String,
    /// The server's own identity (`@@server_uuid`, 5.6 on), which a read records.
    pub server_uuid: Option<String>,
    /// The account the read signed in as (`CURRENT_USER()`), which a read records.
    pub current_user: String,
}

/// The server's version and flavor, read before anything else.
#[derive(Clone, Debug)]
pub(crate) struct Identity {
    pub info: ServerInfo,
    pub version: Version,
    /// `percona` when the server's version comment says so, `mysql` otherwise: a managed service cannot be told from
    /// the server and is only given by the caller.
    pub flavor: String,
}

/// Asks the server its version first.
pub(crate) async fn identify(pool: &Pool) -> Result<Identity, EngineError> {
    let mut conn = pool.get_conn().await.map_err(source)?;
    let info: Option<ServerInfo> = conn
        .query_first(
            "SELECT VERSION() AS version, @@version_comment AS version_comment, \
             @@character_set_server AS character_set_server, @@collation_server AS collation_server, \
             @@lower_case_table_names AS lower_case_table_names, @@sql_mode AS sql_mode, \
             @@server_uuid AS server_uuid, CURRENT_USER() AS current_user",
        )
        .await
        .map_err(source)?;
    let info = info.ok_or_else(|| EngineError::Source("the server did not say its version".into()))?;
    let version = Version::parse(&info.version)
        .ok_or_else(|| EngineError::Source(format!("a version that is not read: {}", info.version)))?;
    let flavor = if info.version_comment.contains("Percona") {
        "percona"
    } else {
        "mysql"
    };
    Ok(Identity {
        info,
        version,
        flavor: flavor.to_string(),
    })
}

/// Asks a server what it is, over a connection of its own, and lets it go.
pub(crate) async fn identify_source(source: &Source) -> Result<Identity, EngineError> {
    let pool = Pool::new(opts(source).await?);
    let identity = identify(&pool).await;
    let _ = pool.disconnect().await;
    identity
}

/// The server's host and port, for a message: never its user or its password.
pub(crate) fn host(source: &Source) -> Result<String, EngineError> {
    match &source.location {
        Location::Address { address, .. } => {
            let opts = address_opts(address)?;
            Ok(format!("{}:{}", opts.ip_or_hostname(), opts.tcp_port()))
        }
        Location::Saved(connection) => Ok(format!("connection {connection}")),
    }
}

/// What a read returns.
#[derive(Debug)]
pub(crate) struct Read {
    pub identity: Identity,
    pub catalog: Catalog,
}

/// Reads the whole server: its version, every catalog source at once, each one statement over the pool, then what only
/// `SHOW CREATE` says, `connections` at a time.
pub(crate) async fn read(source: &Source) -> Result<Read, EngineError> {
    let pool = Pool::new(opts(source).await?);
    let result = read_with(&pool, source.connections.max(1)).await;
    let _ = pool.disconnect().await;
    result
}

async fn read_with(pool: &Pool, connections: usize) -> Result<Read, EngineError> {
    let identity = identify(pool).await?;
    let sources = {
        let mut conn = pool.get_conn().await.map_err(source)?;
        Sources::probe(&mut conn).await?
    };
    let q = Queries::for_sources(&sources);
    let (
        schemata,
        schemata_extensions,
        tables,
        columns,
        statistics,
        foreign_key_columns,
        check_constraints,
        partitions,
        views,
        view_table_usage,
        routines,
        parameters,
        triggers,
        events,
        libraries,
        routine_libraries,
        tablespaces,
        spatial_reference_systems,
        resource_groups,
        compression_dictionaries,
        user_privileges,
        schema_privileges,
        table_privileges,
        column_privileges,
        accounts,
        role_edges,
        default_roles,
        proc_privs,
        proxy_privs,
        servers,
        loadable_functions,
        components,
    ) = try_join!(
        fetch(pool, Some(&q.schemata)),
        fetch(pool, q.schemata_extensions.as_ref()),
        fetch(pool, Some(&q.tables)),
        fetch(pool, Some(&q.columns)),
        fetch(pool, Some(&q.statistics)),
        fetch(pool, Some(&q.foreign_key_columns)),
        fetch(pool, q.check_constraints.as_ref()),
        fetch(pool, Some(&q.partitions)),
        fetch(pool, Some(&q.views)),
        fetch(pool, q.view_table_usage.as_ref()),
        fetch(pool, Some(&q.routines)),
        fetch(pool, Some(&q.parameters)),
        fetch(pool, Some(&q.triggers)),
        fetch(pool, Some(&q.events)),
        fetch(pool, q.libraries.as_ref()),
        fetch(pool, q.routine_libraries.as_ref()),
        fetch(pool, q.tablespaces.as_ref()),
        fetch(pool, q.spatial_reference_systems.as_ref()),
        fetch(pool, q.resource_groups.as_ref()),
        fetch(pool, q.compression_dictionaries.as_ref()),
        fetch(pool, Some(&q.user_privileges)),
        fetch(pool, Some(&q.schema_privileges)),
        fetch(pool, Some(&q.table_privileges)),
        fetch(pool, Some(&q.column_privileges)),
        fetch(pool, Some(&q.accounts)),
        fetch(pool, q.role_edges.as_ref()),
        fetch(pool, q.default_roles.as_ref()),
        fetch(pool, Some(&q.proc_privs)),
        fetch(pool, Some(&q.proxy_privs)),
        fetch(pool, Some(&q.servers)),
        fetch(pool, Some(&q.loadable_functions)),
        fetch(pool, q.components.as_ref()),
    )?;
    let mut catalog = Catalog {
        schemata,
        schemata_extensions,
        tables,
        columns,
        statistics,
        foreign_key_columns,
        check_constraints,
        partitions,
        views,
        view_table_usage,
        has_view_table_usage: sources.view_table_usage(),
        routines,
        parameters,
        triggers,
        events,
        libraries,
        routine_libraries,
        tablespaces,
        spatial_reference_systems,
        resource_groups,
        compression_dictionaries,
        user_privileges,
        schema_privileges,
        table_privileges,
        column_privileges,
        accounts,
        role_edges,
        default_roles,
        proc_privs,
        proxy_privs,
        servers,
        loadable_functions,
        components,
        shows: crate::show_create_parser::Shows::default(),
    };
    show_all(pool, connections, &mut catalog).await?;
    Ok(Read { identity, catalog })
}

/// One `SHOW CREATE` to ask.
enum Job {
    Table(Name),
    View(Name),
    Routine(RoutineName, String),
    Account(UserName),
}

/// What one `SHOW CREATE` answered.
enum Shown {
    Table(Name, TableShow),
    View(Name, ViewShow),
    Routine(RoutineName, RoutineShow),
    Account(UserName, AccountShow),
}

/// Asks `SHOW CREATE` for everything the catalog does not give, `connections` at a time over the pool, in any order:
/// each answer is placed by its key.
async fn show_all(pool: &Pool, connections: usize, catalog: &mut Catalog) -> Result<(), EngineError> {
    let mut jobs = Vec::new();
    for t in &catalog.tables {
        jobs.push(Job::Table(Name {
            database: t.table_schema.clone(),
            name: t.table_name.clone(),
        }));
    }
    for v in &catalog.views {
        jobs.push(Job::View(Name {
            database: v.table_schema.clone(),
            name: v.table_name.clone(),
        }));
    }
    for r in &catalog.routines {
        let kind = RoutineKind::parse(&r.routine_type)
            .ok_or_else(|| EngineError::Source(format!("a routine of a kind not known: {}", r.routine_type)))?;
        jobs.push(Job::Routine(
            RoutineName {
                database: r.routine_schema.clone(),
                kind,
                name: r.routine_name.clone(),
            },
            r.sql_mode.clone(),
        ));
    }
    for a in &catalog.accounts {
        jobs.push(Job::Account(UserName {
            user: a.user.clone(),
            host: a.host.clone(),
        }));
    }
    let mut answers = stream::iter(jobs)
        .map(|job| show_one(pool, job))
        .buffer_unordered(connections);
    while let Some(answer) = answers.next().await {
        match answer? {
            Shown::Table(name, show) => {
                catalog.shows.tables.insert(name, show);
            }
            Shown::View(name, show) => {
                catalog.shows.views.insert(name, show);
            }
            Shown::Routine(name, show) => {
                catalog.shows.routines.insert(name, show);
            }
            Shown::Account(name, show) => {
                catalog.shows.accounts.insert(name, show);
            }
        }
    }
    Ok(())
}

async fn show_one(pool: &Pool, job: Job) -> Result<Shown, EngineError> {
    let mut conn = pool.get_conn().await.map_err(source)?;
    match job {
        Job::Table(name) => {
            let sql = format!(
                "SHOW CREATE TABLE {}.{}",
                sql_quoting::ident(&name.database),
                sql_quoting::ident(&name.name)
            );
            let row: Option<(String, String)> = conn.query_first(&sql).await.map_err(source)?;
            let (_, create) = row.ok_or_else(|| gone(&sql))?;
            let show = parse_table(&create).map_err(|e| failed(&sql, &e))?;
            Ok(Shown::Table(name, show))
        }
        Job::View(name) => {
            let sql = format!(
                "SHOW CREATE VIEW {}.{}",
                sql_quoting::ident(&name.database),
                sql_quoting::ident(&name.name)
            );
            let row: Option<(String, String, String, String)> = conn.query_first(&sql).await.map_err(source)?;
            let (_, create, _, _) = row.ok_or_else(|| gone(&sql))?;
            let show = parse_view(&create, &name.database).map_err(|e| failed(&sql, &e))?;
            Ok(Shown::View(name, show))
        }
        Job::Routine(name, sql_mode) => {
            let sql = format!(
                "SHOW CREATE {} {}.{}",
                name.kind.keyword(),
                sql_quoting::ident(&name.database),
                sql_quoting::ident(&name.name)
            );
            let row: Option<(String, String, Option<String>, String, String, String)> =
                conn.query_first(&sql).await.map_err(source)?;
            let (_, _, create, _, _, _) = row.ok_or_else(|| gone(&sql))?;
            let create = create.ok_or_else(|| {
                EngineError::Source(format!(
                    "{sql}: no definition: the account lacks the routine's privileges"
                ))
            })?;
            let show = parse_routine(&create, name.kind, &sql_mode).map_err(|e| failed(&sql, &e))?;
            Ok(Shown::Routine(name, show))
        }
        Job::Account(name) => {
            let sql = format!("SHOW CREATE USER {}", sql_quoting::account(&name.user, &name.host));
            let row: Option<String> = conn.query_first(&sql).await.map_err(source)?;
            let create = row.ok_or_else(|| gone(&sql))?;
            let show = parse_account(&create).map_err(|e| failed(&sql, &e))?;
            Ok(Shown::Account(name, show))
        }
    }
}

fn gone(sql: &str) -> EngineError {
    EngineError::Source(format!(
        "{sql}: the server gave no row: the object went away or the account may not see it"
    ))
}

fn failed(sql: &str, why: &str) -> EngineError {
    EngineError::Source(format!("{sql}: {why}"))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[tokio::test]
    async fn the_read_s_session_settings_are_set_to_run_after_every_reset_of_a_connection_and_none_only_once() {
        let source = Source {
            location: Location::Address {
                address: "mysql://reader@127.0.0.1:3306".into(),
                password: None,
                tls: false,
            },
            secrets: std::sync::Arc::new(schema_forge_engine::EnvironmentSecrets),
            connections: 4,
        };
        let opts = opts(&source).await.expect("options");
        // mysql_async's pool resets each connection when it is returned, which clears its session (reset_connection is
        // on by default): only `setup` runs again after a reset, `init` runs once (mysql_async 0.37.1, src/opts/mod.rs)
        assert!(opts.pool_opts().reset_connection());
        assert_eq!(opts.setup(), SESSION.map(String::from).as_slice());
        assert!(opts.init().is_empty());
        for setting in [
            "READ ONLY",
            "lock_wait_timeout",
            "max_execution_time",
            "sql_mode",
            "utf8mb4",
            "print_identified_with_as_hex",
        ] {
            assert!(
                opts.setup().iter().any(|s| s.contains(setting)),
                "{setting} is not set after a reset"
            );
        }
        assert_eq!(opts.pool_opts().constraints().max(), 4);
    }
}
