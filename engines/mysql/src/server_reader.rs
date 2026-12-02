//! The read of a live server: gentle, concurrent over a small pool, typed, told as it goes.
//!
//! A pool of `Source::connections` connections. Each connection's session is set on every new connection and again
//! after every reset (quirk driver-session-reset): mysql_async's pool resets a connection each time it is returned,
//! which clears the session, so the settings go to `setup`, which it runs after every reset, never to `init`, which
//! it runs once. Every statement names its database; nothing is ever `USE`d.
//!
//! The read's steps (decision read-screen; task SF-88, step 3): 1 the version (identify); 2 what it offers
//! ([`Sources::probe`]); 3 the inventory (every catalog query, the whole server); 4 the definitions (`SHOW CREATE` of
//! each chosen object only, as many at once as the read's connections, decision gentle-read); 5 into the design (the
//! store's operation, [`crate::store_writer`]). Every statement is told to the read's progress as it is sent.

use std::sync::atomic::{AtomicU32, Ordering};

use futures_util::stream::{self, StreamExt};
use futures_util::try_join;
use mysql_async::prelude::{FromRow, Queryable};
use mysql_async::{Opts, OptsBuilder, Pool, PoolConstraints, PoolOpts};
use schema_forge_engine::{EngineError, ReadEvent, ReadProgress, ReadScope, ReadStepDecl, Source, StepState};
use schema_forge_store::Store;

use crate::catalog_rows::{Catalog, Queries, Sources, Version};
use crate::read_choice::{self, Held};
use crate::saved_connection::{self, Reach};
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
pub(crate) const SESSION: [&str; 6] = [
    "SET SESSION TRANSACTION READ ONLY",
    "SET SESSION lock_wait_timeout = 5",
    "SET SESSION max_execution_time = 10000",
    "SET SESSION sql_mode = ''",
    "SET NAMES utf8mb4",
    "SET @schema_forge_read = 1 /*!80017 , SESSION print_identified_with_as_hex = ON */",
];

/// The read's steps, by the engine's id for each.
pub(crate) const VERSION: &str = "version";
pub(crate) const OFFERS: &str = "offers";
pub(crate) const INVENTORY: &str = "inventory";
pub(crate) const DEFINITIONS: &str = "definitions";
pub(crate) const STORE: &str = "store";

/// The read's steps, the same at every version the engine reads.
pub(crate) fn read_steps() -> Vec<ReadStepDecl> {
    let step = |id: &str, name: &str, gathers: &str, why: &str| ReadStepDecl {
        id: id.into(),
        name: name.into(),
        gathers: gathers.into(),
        why: why.into(),
    };
    vec![
        step(
            VERSION,
            "The version",
            "the server's version, flavor and identity",
            "a design is made for one version, and only what that version has is asked",
        ),
        step(
            OFFERS,
            "What it offers",
            "which catalog tables and columns this server has",
            "each version lists a little differently: the read asks only what is there",
        ),
        step(
            INVENTORY,
            "The inventory",
            "every database, table, view, routine, trigger, event and account the server holds",
            "what is chosen is read, and what is left out is kept by its name",
        ),
        step(
            DEFINITIONS,
            "The definitions",
            "each chosen object's definition, exactly as the server writes it (SHOW CREATE)",
            "the design holds every object exactly as the server holds it",
        ),
        step(
            STORE,
            "Into the design",
            "every row of the design, in one operation of the import's turn",
            "the whole read lands at once, or not at all, and can be undone",
        ),
    ]
}

/// The gentle read's limits in force (decision gentle-read), in words.
pub(crate) fn limits(connections: usize) -> Vec<String> {
    vec![
        format!(
            "at most {} connection{} at once, each one statement at a time",
            connections.max(1),
            if connections.max(1) == 1 { "" } else { "s" }
        ),
        "a read-only session: nothing is changed, nothing counts or touches the data".into(),
        "a lock it waits for is given up after 5 seconds".into(),
        "each statement stops after 10 seconds".into(),
        "every statement names its database; none is run inside one".into(),
    ]
}

/// One step of a read as it is told: started when made, every statement sent told, then done, skipped or failed.
pub(crate) struct Told<'a> {
    progress: &'a dyn ReadProgress,
    step: &'static str,
    sent: AtomicU32,
}

impl<'a> Told<'a> {
    /// The step, started.
    pub(crate) fn start(progress: &'a dyn ReadProgress, step: &'static str) -> Told<'a> {
        let told = Told {
            progress,
            step,
            sent: AtomicU32::new(0),
        };
        told.tell(StepState::Started, None, Vec::new(), None);
        told
    }

    fn tell(&self, state: StepState, statement: Option<String>, counts: Vec<(String, u32)>, why: Option<String>) {
        self.progress.event(ReadEvent {
            step: self.step.into(),
            state,
            statement,
            statements: self.sent.load(Ordering::Relaxed),
            counts,
            why,
        });
    }

    /// A statement, as it is sent.
    pub(crate) fn sent(&self, statement: &str) {
        self.sent.fetch_add(1, Ordering::Relaxed);
        self.tell(StepState::Sent, Some(statement.to_string()), Vec::new(), None);
    }

    /// The step ended, with what came back, and what it left out.
    pub(crate) fn done(&self, counts: Vec<(&str, usize)>, why: Option<String>) {
        let counts = counts
            .into_iter()
            .map(|(label, n)| (label.to_string(), u32::try_from(n).unwrap_or(u32::MAX)))
            .collect();
        self.tell(StepState::Done, None, counts, why);
    }

    /// The step was left out, and why.
    pub(crate) fn skipped(&self, why: &str) {
        self.tell(StepState::Skipped, None, Vec::new(), Some(why.into()));
    }

    /// The step failed: told, and the error given back.
    pub(crate) fn failed(&self, e: EngineError) -> EngineError {
        self.tell(StepState::Failed, None, Vec::new(), Some(e.to_string()));
        e
    }
}

/// The driver's options for a pool of at most `connections`: the source reached as its location says, its password
/// asked of the app's keeping only here, where the connection opens, and the session's settings run after every reset.
pub(crate) async fn opts(store: &Store, source: &Source, connections: usize) -> Result<(Opts, Reach), EngineError> {
    let reach = saved_connection::reach(store, source).await?;
    let password = reach.secret(source).await?;
    let constraints = PoolConstraints::new(1, connections.max(1))
        .ok_or_else(|| EngineError::Source("a pool of no connection".into()))?;
    let opts = OptsBuilder::from_opts(reach.with_password(password.as_ref()))
        .pool_opts(PoolOpts::default().with_constraints(constraints))
        .setup(SESSION.to_vec())
        .into();
    Ok((opts, reach))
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
    /// The account the read signed in as (`CURRENT_USER()`; `current_user` is a reserved word, so not its alias),
    /// which a read records.
    pub signed_in_as: String,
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

/// What identify asks.
pub(crate) const IDENTIFY: &str = "SELECT VERSION() AS version, @@version_comment AS version_comment, \
     @@character_set_server AS character_set_server, @@collation_server AS collation_server, \
     @@lower_case_table_names AS lower_case_table_names, @@sql_mode AS sql_mode, \
     @@server_uuid AS server_uuid, CURRENT_USER() AS signed_in_as";

/// Asks the server its version first, on a connection given.
pub(crate) async fn identify_on(conn: &mut mysql_async::Conn) -> Result<Identity, EngineError> {
    let info: Option<ServerInfo> = conn.query_first(IDENTIFY).await.map_err(source)?;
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

/// Asks the server its version first.
pub(crate) async fn identify(pool: &Pool) -> Result<Identity, EngineError> {
    let mut conn = pool.get_conn().await.map_err(source)?;
    identify_on(&mut conn).await
}

/// Asks a server what it is, over a connection of its own, and lets it go.
pub(crate) async fn identify_source(store: &Store, source: &Source) -> Result<Identity, EngineError> {
    let (opts, _) = opts(store, source, 1).await?;
    let pool = Pool::new(opts);
    let identity = identify(&pool).await;
    let _ = pool.disconnect().await;
    identity
}

/// What a read returns: the server, the catalog of the objects chosen, and the names of everything it holds.
#[derive(Debug)]
pub(crate) struct Read {
    pub identity: Identity,
    pub catalog: Catalog,
    pub held: Held,
    /// The server, for a message: never its user or its password.
    pub host: String,
}

/// Reads the server by the choice: its version, what it offers, every catalog source at once (the inventory), then
/// what only `SHOW CREATE` says of each chosen object, `connections` at a time; each step and statement told.
pub(crate) async fn read(
    store: &Store,
    source: &Source,
    scope: &ReadScope,
    progress: &dyn ReadProgress,
) -> Result<Read, EngineError> {
    let connections = source.connections.max(1);
    let (opts, reach) = match opts(store, source, connections).await {
        Ok(found) => found,
        Err(e) => return Err(Told::start(progress, VERSION).failed(e)),
    };
    let pool = Pool::new(opts);
    let result = read_with(&pool, connections, scope, progress).await;
    let _ = pool.disconnect().await;
    let (identity, catalog, held) = result?;
    Ok(Read {
        identity,
        catalog,
        held,
        host: reach.host(),
    })
}

/// The version, what the server offers, and the whole catalog: the read's first three steps, the inventory's too.
pub(crate) async fn read_catalog(
    pool: &Pool,
    progress: &dyn ReadProgress,
) -> Result<(Identity, Sources, Catalog), EngineError> {
    let told = Told::start(progress, VERSION);
    told.sent(IDENTIFY);
    let identity = identify(pool).await.map_err(|e| told.failed(e))?;
    told.done(Vec::new(), None);
    let told = Told::start(progress, OFFERS);
    let sources = async {
        let mut conn = pool.get_conn().await.map_err(source)?;
        told.sent(&Sources::statement());
        Sources::probe(&mut conn).await
    }
    .await
    .map_err(|e| told.failed(e))?;
    told.done(Vec::new(), None);
    let told = Told::start(progress, INVENTORY);
    let catalog = catalog(pool, &sources, &told).await.map_err(|e| told.failed(e))?;
    told.done(
        vec![
            ("databases", catalog.schemata.len()),
            ("tables", catalog.tables.len()),
            ("views", catalog.views.len()),
            ("routines", catalog.routines.len()),
            ("triggers", catalog.triggers.len()),
            ("events", catalog.events.len()),
            ("accounts and roles", catalog.accounts.len()),
        ],
        None,
    );
    Ok((identity, sources, catalog))
}

async fn read_with(
    pool: &Pool,
    connections: usize,
    scope: &ReadScope,
    progress: &dyn ReadProgress,
) -> Result<(Identity, Catalog, Held), EngineError> {
    let (identity, _, catalog) = read_catalog(pool, progress).await?;
    let (mut catalog, held) = read_choice::choose(catalog, scope, identity.version.major);
    let told = Told::start(progress, DEFINITIONS);
    let jobs = jobs(&catalog)?;
    if jobs.is_empty() {
        told.skipped("no object chosen has a definition SHOW CREATE gives");
    } else {
        let (tables, views, routines, accounts) = (
            catalog.tables.len(),
            catalog.views.len(),
            catalog.routines.len(),
            catalog.accounts.len(),
        );
        show_all(pool, connections, jobs, &mut catalog, &told)
            .await
            .map_err(|e| told.failed(e))?;
        let left: Vec<&str> = [
            ("tables", tables),
            ("views", views),
            ("routines", routines),
            ("accounts and roles", accounts),
        ]
        .into_iter()
        .filter(|(_, n)| *n == 0)
        .map(|(label, _)| label)
        .collect();
        told.done(
            vec![
                ("tables", tables),
                ("views", views),
                ("routines", routines),
                ("accounts and roles", accounts),
            ],
            (!left.is_empty() && !scope.everything).then(|| format!("none chosen, so not asked: {}", left.join(", "))),
        );
    }
    Ok((identity, catalog, held))
}

/// One catalog source, told as it is sent: a connection of the pool for one statement, its rows typed. A source this
/// server lacks gives none, and sends nothing.
async fn fetch_told<T: FromRow + Send + 'static>(
    pool: &Pool,
    sql: Option<&String>,
    told: &Told<'_>,
) -> Result<Vec<T>, EngineError> {
    let Some(sql) = sql else {
        return Ok(Vec::new());
    };
    let mut conn = pool.get_conn().await.map_err(source)?;
    told.sent(sql);
    conn.query(sql.as_str()).await.map_err(source)
}

/// Every catalog source at once, each one statement over the pool.
async fn catalog(pool: &Pool, sources: &Sources, told: &Told<'_>) -> Result<Catalog, EngineError> {
    let q = Queries::for_sources(sources);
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
        fetch_told(pool, Some(&q.schemata), told),
        fetch_told(pool, q.schemata_extensions.as_ref(), told),
        fetch_told(pool, Some(&q.tables), told),
        fetch_told(pool, Some(&q.columns), told),
        fetch_told(pool, Some(&q.statistics), told),
        fetch_told(pool, Some(&q.foreign_key_columns), told),
        fetch_told(pool, q.check_constraints.as_ref(), told),
        fetch_told(pool, Some(&q.partitions), told),
        fetch_told(pool, Some(&q.views), told),
        fetch_told(pool, q.view_table_usage.as_ref(), told),
        fetch_told(pool, Some(&q.routines), told),
        fetch_told(pool, Some(&q.parameters), told),
        fetch_told(pool, Some(&q.triggers), told),
        fetch_told(pool, Some(&q.events), told),
        fetch_told(pool, q.libraries.as_ref(), told),
        fetch_told(pool, q.routine_libraries.as_ref(), told),
        fetch_told(pool, q.tablespaces.as_ref(), told),
        fetch_told(pool, q.spatial_reference_systems.as_ref(), told),
        fetch_told(pool, q.resource_groups.as_ref(), told),
        fetch_told(pool, q.compression_dictionaries.as_ref(), told),
        fetch_told(pool, Some(&q.user_privileges), told),
        fetch_told(pool, Some(&q.schema_privileges), told),
        fetch_told(pool, Some(&q.table_privileges), told),
        fetch_told(pool, Some(&q.column_privileges), told),
        fetch_told(pool, Some(&q.accounts), told),
        fetch_told(pool, q.role_edges.as_ref(), told),
        fetch_told(pool, q.default_roles.as_ref(), told),
        fetch_told(pool, Some(&q.proc_privs), told),
        fetch_told(pool, Some(&q.proxy_privs), told),
        fetch_told(pool, Some(&q.servers), told),
        fetch_told(pool, Some(&q.loadable_functions), told),
        fetch_told(pool, q.components.as_ref(), told),
    )?;
    Ok(Catalog {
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
    })
}

/// One `SHOW CREATE` to ask.
pub(crate) enum Job {
    Table(Name),
    View(Name),
    Routine(RoutineName, String),
    Account(UserName),
}

/// What one `SHOW CREATE` answered.
pub(crate) enum Shown {
    Table(Name, TableShow),
    View(Name, ViewShow),
    Routine(RoutineName, RoutineShow),
    Account(UserName, AccountShow),
}

/// What `SHOW CREATE` is asked for: every table, view, routine and account of the catalog given.
fn jobs(catalog: &Catalog) -> Result<Vec<Job>, EngineError> {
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
    Ok(jobs)
}

/// Asks `SHOW CREATE` for each job, `connections` at a time over the pool, in any order: each answer is placed by its
/// key.
async fn show_all(
    pool: &Pool,
    connections: usize,
    jobs: Vec<Job>,
    catalog: &mut Catalog,
    told: &Told<'_>,
) -> Result<(), EngineError> {
    let mut answers = stream::iter(jobs)
        .map(|job| show_one(pool, job, told))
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

/// The statement a job sends.
pub(crate) fn job_statement(job: &Job) -> String {
    match job {
        Job::Table(name) => format!(
            "SHOW CREATE TABLE {}.{}",
            sql_quoting::ident(&name.database),
            sql_quoting::ident(&name.name)
        ),
        Job::View(name) => format!(
            "SHOW CREATE VIEW {}.{}",
            sql_quoting::ident(&name.database),
            sql_quoting::ident(&name.name)
        ),
        Job::Routine(name, _) => format!(
            "SHOW CREATE {} {}.{}",
            name.kind.keyword(),
            sql_quoting::ident(&name.database),
            sql_quoting::ident(&name.name)
        ),
        Job::Account(name) => format!("SHOW CREATE USER {}", sql_quoting::account(&name.user, &name.host)),
    }
}

pub(crate) async fn show_one(pool: &Pool, job: Job, told: &Told<'_>) -> Result<Shown, EngineError> {
    let mut conn = pool.get_conn().await.map_err(source)?;
    let sql = job_statement(&job);
    told.sent(&sql);
    match job {
        Job::Table(name) => {
            let row: Option<(String, String)> = conn.query_first(&sql).await.map_err(source)?;
            let (_, create) = row.ok_or_else(|| gone(&sql))?;
            let show = parse_table(&create).map_err(|e| failed(&sql, &e))?;
            Ok(Shown::Table(name, show))
        }
        Job::View(name) => {
            let row: Option<(String, String, String, String)> = conn.query_first(&sql).await.map_err(source)?;
            let (_, create, _, _) = row.ok_or_else(|| gone(&sql))?;
            let show = parse_view(&create, &name.database).map_err(|e| failed(&sql, &e))?;
            Ok(Shown::View(name, show))
        }
        Job::Routine(name, sql_mode) => {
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
            location: schema_forge_engine::Location::Address {
                address: "mysql://reader@127.0.0.1:3306".into(),
                password: None,
                tls: false,
            },
            secrets: std::sync::Arc::new(schema_forge_engine::EnvironmentSecrets),
            connections: 4,
        };
        // an address needs nothing of the store: one that is never reached
        let store = Store::new(
            schema_forge_store::Endpoint::new("127.0.0.1", 1),
            schema_forge_store::Accounts::default(),
        );
        let (opts, _) = opts(&store, &source, source.connections).await.expect("options");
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
