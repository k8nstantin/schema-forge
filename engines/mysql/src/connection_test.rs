//! A connection's test (docs/live_database_connections.xml, the test; task SF-88, step 3), its five steps in order:
//!
//! 1. reach: a TCP connect within 5 seconds (or the Unix socket opened);
//! 2. secure and 3. sign in, by one connection of its own: a TLS or I/O failure, or the server requiring TLS of a
//!    connection without it (`ER_SECURE_TRANSPORT_REQUIRED`, 3159), fails secure; a refused account
//!    (`ER_ACCESS_DENIED_ERROR`, 1045) fails sign in (MySQL's server error reference). Off is warned (not encrypted),
//!    required is warned (the certificate not checked), verified passes; each says the TLS version and cipher the
//!    server reports (`Ssl_version`, `Ssl_cipher`), since the driver tells nothing more of the certificate;
//! 4. version: identify, and the version a design of it is made for, as the cortex declares;
//! 5. rights: what the server will not let this account read, found by asking it, never by reading its grants: each
//!    catalog source as the read sends it, with LIMIT 1; whether a routine's definition comes back; and `SHOW CREATE`
//!    of one object of each kind the server holds. The account is the person's choice, root included: the test never
//!    judges it.

use std::time::{Duration, Instant};

use mysql_async::prelude::Queryable;
use mysql_async::{Conn, Error as MysqlError};
use schema_forge_engine::{EngineError, Outcome, Source, TestStep, TestStepKind, completed};
use schema_forge_store::Store;

use crate::catalog_rows::{Queries, SYSTEM, SYSTEM_ACCOUNTS, Sources};
use crate::saved_connection::{self, Endpoint, Reach, Tls};
use crate::server_reader;
use crate::server_reader::{Identity, identify_on};
use crate::show_create_parser::{Name, RoutineKind, RoutineName, UserName};

/// How long reaching the server may take.
const REACH: Duration = Duration::from_secs(5);

/// How long signing in may take, the TLS handshake among it.
const SIGN_IN: Duration = Duration::from_secs(10);

/// `ER_ACCESS_DENIED_ERROR`: the account or its password refused.
const ACCESS_DENIED: u16 = 1045;

/// `ER_SECURE_TRANSPORT_REQUIRED`: the server takes only encrypted connections.
const SECURE_TRANSPORT_REQUIRED: u16 = 3159;

fn step(step: TestStepKind, outcome: Outcome, said: impl Into<String>) -> TestStep {
    TestStep {
        step,
        outcome,
        said: said.into(),
    }
}

/// The five steps, in order, each after a failed one skipped, saying why.
pub(crate) async fn test(store: &Store, source: &Source, declared: Result<Vec<String>, EngineError>) -> Vec<TestStep> {
    let mut ran = Vec::new();
    let reach = match saved_connection::reach(store, source).await {
        Ok(reach) => reach,
        Err(e) => {
            ran.push(step(
                TestStepKind::Reach,
                Outcome::Failed,
                format!("the connection: {e}"),
            ));
            return completed(ran);
        }
    };
    let reached = reach_step(&reach).await;
    let failed = reached.outcome == Outcome::Failed;
    ran.push(reached);
    if failed {
        return completed(ran);
    }
    // the password, asked of the app's keeping only now, where the connection opens
    let password = match reach.secret(source).await {
        Ok(password) => password,
        Err(e) => {
            ran.push(step(
                TestStepKind::Secure,
                Outcome::Skipped,
                "not tried: the password could not be read",
            ));
            ran.push(step(
                TestStepKind::SignIn,
                Outcome::Failed,
                format!("the password: {e}"),
            ));
            return completed(ran);
        }
    };
    let opened = tokio::time::timeout(SIGN_IN, Conn::new(reach.with_password(password.as_ref()))).await;
    drop(password);
    let mut conn = match opened {
        Err(_) => {
            ran.push(step(
                TestStepKind::Secure,
                Outcome::Failed,
                format!(
                    "{} did not finish connecting within {} seconds",
                    reach.host(),
                    SIGN_IN.as_secs()
                ),
            ));
            return completed(ran);
        }
        Ok(Err(e)) => {
            ran.extend(refused(&reach, &e));
            return completed(ran);
        }
        Ok(Ok(conn)) => conn,
    };
    let result = signed_in(&mut conn, &reach, declared, &mut ran).await;
    let _ = conn.disconnect().await;
    result.unwrap_or(());
    completed(ran)
}

/// The server answers where the connection says.
async fn reach_step(reach: &Reach) -> TestStep {
    let started = Instant::now();
    let answered: Result<(), String> = match &reach.endpoint {
        Endpoint::Tcp { host, port } => {
            match tokio::time::timeout(REACH, tokio::net::TcpStream::connect((host.as_str(), *port))).await {
                Err(_) => Err(format!("nothing answered within {} seconds", REACH.as_secs())),
                Ok(Err(e)) => Err(e.to_string()),
                Ok(Ok(_)) => Ok(()),
            }
        }
        Endpoint::Socket(path) => socket(path).await,
    };
    match answered {
        Ok(()) => step(
            TestStepKind::Reach,
            Outcome::Passed,
            format!("{} answered in {} ms", reach.host(), started.elapsed().as_millis()),
        ),
        Err(why) => step(TestStepKind::Reach, Outcome::Failed, format!("{}: {why}", reach.host())),
    }
}

#[cfg(unix)]
async fn socket(path: &str) -> Result<(), String> {
    match tokio::time::timeout(REACH, tokio::net::UnixStream::connect(path)).await {
        Err(_) => Err(format!("nothing answered within {} seconds", REACH.as_secs())),
        Ok(Err(e)) => Err(e.to_string()),
        Ok(Ok(_)) => Ok(()),
    }
}

#[cfg(not(unix))]
async fn socket(_: &str) -> Result<(), String> {
    Err("a Unix socket on a system that has none".into())
}

/// What a connection that was not made says: secure failed, or sign in.
fn refused(reach: &Reach, e: &MysqlError) -> Vec<TestStep> {
    match e {
        MysqlError::Server(s) if s.code == ACCESS_DENIED => vec![
            secure_unknown(reach),
            step(
                TestStepKind::SignIn,
                Outcome::Failed,
                format!("the server refused the account {}: {}", reach.user, s.message),
            ),
        ],
        MysqlError::Server(s) if s.code == SECURE_TRANSPORT_REQUIRED => vec![step(
            TestStepKind::Secure,
            Outcome::Failed,
            format!("the server takes only encrypted connections: {}", s.message),
        )],
        MysqlError::Server(s) => vec![
            secure_unknown(reach),
            step(
                TestStepKind::SignIn,
                Outcome::Failed,
                format!("{} ({})", s.message, s.code),
            ),
        ],
        MysqlError::Io(_) | MysqlError::Driver(_) | MysqlError::Other(_) => vec![step(
            TestStepKind::Secure,
            Outcome::Failed,
            match reach.tls {
                Tls::Off => format!("the connection broke before signing in: {e}"),
                Tls::Required | Tls::Verified => format!("TLS failed: {e}"),
            },
        )],
        MysqlError::Url(_) => vec![step(TestStepKind::Secure, Outcome::Failed, e.to_string())],
    }
}

/// Secure, as far as a connection refused at sign in shows it: the transport went as the connection asked.
fn secure_unknown(reach: &Reach) -> TestStep {
    match reach.tls {
        Tls::Off => step(TestStepKind::Secure, Outcome::Warned, "not encrypted"),
        Tls::Required => step(
            TestStepKind::Secure,
            Outcome::Warned,
            "encrypted, the certificate not checked",
        ),
        Tls::Verified => step(TestStepKind::Secure, Outcome::Passed, checked_against(reach)),
    }
}

fn checked_against(reach: &Reach) -> String {
    match &reach.ca_file {
        Some(ca) => format!("encrypted, the server's certificate checked against {ca}"),
        None => "encrypted, the server's certificate checked against the web's roots".into(),
    }
}

/// Secure, sign in, version and rights, on a connection made.
async fn signed_in(
    conn: &mut Conn,
    reach: &Reach,
    declared: Result<Vec<String>, EngineError>,
    ran: &mut Vec<TestStep>,
) -> Result<(), ()> {
    let ssl: Vec<(String, String)> = conn
        .query("SHOW SESSION STATUS WHERE Variable_name IN ('Ssl_version', 'Ssl_cipher')")
        .await
        .unwrap_or_default();
    let said = |name: &str| {
        ssl.iter()
            .find(|(n, _)| n == name)
            .map(|(_, v)| v.clone())
            .unwrap_or_default()
    };
    let (version, cipher) = (said("Ssl_version"), said("Ssl_cipher"));
    let how = if version.is_empty() {
        String::new()
    } else {
        format!(" ({version}, {cipher})")
    };
    ran.push(match reach.tls {
        Tls::Off => step(TestStepKind::Secure, Outcome::Warned, "not encrypted"),
        Tls::Required => step(
            TestStepKind::Secure,
            Outcome::Warned,
            format!("encrypted{how}, the certificate not checked"),
        ),
        Tls::Verified => step(
            TestStepKind::Secure,
            Outcome::Passed,
            format!("{}{how}", checked_against(reach)),
        ),
    });
    let identity = match identify_on(conn).await {
        Ok(identity) => identity,
        Err(e) => {
            ran.push(step(TestStepKind::SignIn, Outcome::Failed, e.to_string()));
            return Err(());
        }
    };
    ran.push(step(
        TestStepKind::SignIn,
        Outcome::Passed,
        format!("signed in as {}", identity.info.signed_in_as),
    ));
    let declared = match declared {
        Ok(declared) => declared,
        Err(e) => {
            ran.push(step(
                TestStepKind::Version,
                Outcome::Failed,
                format!("the store's versions: {e}"),
            ));
            return Err(());
        }
    };
    let made_for = identity.version.design();
    if !declared.contains(&made_for) {
        ran.push(step(
            TestStepKind::Version,
            Outcome::Failed,
            format!(
                "the server is MySQL {} (version {made_for}), which engine mysql does not declare: it declares {}",
                identity.info.version,
                declared.join(", ")
            ),
        ));
        return Err(());
    }
    ran.push(step(
        TestStepKind::Version,
        Outcome::Passed,
        format!(
            "{} {} ({}): a design of version {made_for}{}",
            if identity.flavor == "percona" {
                "Percona Server"
            } else {
                "MySQL"
            },
            identity.info.version,
            identity.info.version_comment,
            identity
                .info
                .server_uuid
                .as_deref()
                .map_or_else(String::new, |u| format!("; the server's identity {u}")),
        ),
    ));
    ran.push(rights(conn, &identity).await);
    Ok(())
}

/// What the server will not let this account read, found by asking it.
async fn rights(conn: &mut Conn, identity: &Identity) -> TestStep {
    let sources = match Sources::probe(conn).await {
        Ok(sources) => sources,
        Err(e) => {
            return step(
                TestStepKind::Rights,
                Outcome::Warned,
                format!("which catalog sources the server has could not be read: {e}; a read lacks them all"),
            );
        }
    };
    let q = Queries::for_sources(&sources);
    let catalog: [(&str, Option<&String>); 32] = [
        ("databases", Some(&q.schemata)),
        ("databases' read-only setting", q.schemata_extensions.as_ref()),
        ("tables", Some(&q.tables)),
        ("columns", Some(&q.columns)),
        ("indexes", Some(&q.statistics)),
        ("foreign keys", Some(&q.foreign_key_columns)),
        ("checks", q.check_constraints.as_ref()),
        ("partitions", Some(&q.partitions)),
        ("views", Some(&q.views)),
        ("what views read", q.view_table_usage.as_ref()),
        ("routines", Some(&q.routines)),
        ("routines' parameters", Some(&q.parameters)),
        ("triggers", Some(&q.triggers)),
        ("events", Some(&q.events)),
        ("libraries", q.libraries.as_ref()),
        ("routines' libraries", q.routine_libraries.as_ref()),
        ("tablespaces", q.tablespaces.as_ref()),
        ("spatial reference systems", q.spatial_reference_systems.as_ref()),
        ("resource groups", q.resource_groups.as_ref()),
        ("compression dictionaries", q.compression_dictionaries.as_ref()),
        ("global privileges", Some(&q.user_privileges)),
        ("database privileges", Some(&q.schema_privileges)),
        ("table privileges", Some(&q.table_privileges)),
        ("column privileges", Some(&q.column_privileges)),
        ("accounts and roles", Some(&q.accounts)),
        ("role grants", q.role_edges.as_ref()),
        ("default roles", q.default_roles.as_ref()),
        ("routine privileges", Some(&q.proc_privs)),
        ("proxy grants", Some(&q.proxy_privs)),
        ("servers", Some(&q.servers)),
        ("loadable functions", Some(&q.loadable_functions)),
        ("components", q.components.as_ref()),
    ];
    let mut lacks: Vec<String> = Vec::new();
    for (what, sql) in catalog {
        let Some(sql) = sql else { continue };
        if let Err(e) = conn.query_drop(format!("{sql} LIMIT 1")).await {
            lacks.push(format!("{what} ({})", short(&e)));
        }
    }
    // a routine's definition comes back where a routine exists
    let hidden: Result<Option<(String, String)>, MysqlError> = conn
        .query_first(format!(
            "SELECT ROUTINE_SCHEMA, ROUTINE_NAME FROM information_schema.ROUTINES \
             WHERE ROUTINE_SCHEMA NOT IN {SYSTEM} AND ROUTINE_DEFINITION IS NULL LIMIT 1"
        ))
        .await;
    match hidden {
        Ok(Some((database, name))) => lacks.push(format!("routines' definitions ({database}.{name} gives none)")),
        Ok(None) => {}
        Err(e) => lacks.push(format!("routines' definitions ({})", short(&e))),
    }
    // SHOW CREATE of one object of each kind the server holds
    for (what, statement) in one_of_each(conn, identity).await {
        if let Err(e) = conn.query_drop(&statement).await {
            lacks.push(format!("{what}' definitions ({})", short(&e)));
        }
    }
    if lacks.is_empty() {
        step(
            TestStepKind::Rights,
            Outcome::Passed,
            "the server lets this account read every catalog source, routine definition and SHOW CREATE the read asks",
        )
    } else {
        step(
            TestStepKind::Rights,
            Outcome::Warned,
            format!(
                "the server will not let this account read: {}; a read lacks them",
                lacks.join("; ")
            ),
        )
    }
}

/// A server's error in a few words: its code and message.
fn short(e: &MysqlError) -> String {
    match e {
        MysqlError::Server(s) => format!("{}: {}", s.code, s.message),
        other => other.to_string(),
    }
}

/// `SHOW CREATE` of the first table, view, procedure, function and account the server holds, each named for the kind.
async fn one_of_each(conn: &mut Conn, identity: &Identity) -> Vec<(&'static str, String)> {
    let mut out = Vec::new();
    let first = async |conn: &mut Conn, sql: String| -> Option<(String, String)> {
        conn.query_first::<(String, String), _>(sql).await.ok().flatten()
    };
    if let Some((database, name)) = first(
        conn,
        format!(
            "SELECT TABLE_SCHEMA, TABLE_NAME FROM information_schema.TABLES \
             WHERE TABLE_SCHEMA NOT IN {SYSTEM} AND TABLE_TYPE = 'BASE TABLE' ORDER BY TABLE_SCHEMA, TABLE_NAME LIMIT 1"
        ),
    )
    .await
    {
        out.push((
            "tables",
            server_reader::job_statement(&server_reader::Job::Table(Name { database, name })),
        ));
    }
    if let Some((database, name)) = first(
        conn,
        format!(
            "SELECT TABLE_SCHEMA, TABLE_NAME FROM information_schema.VIEWS \
             WHERE TABLE_SCHEMA NOT IN {SYSTEM} ORDER BY TABLE_SCHEMA, TABLE_NAME LIMIT 1"
        ),
    )
    .await
    {
        out.push((
            "views",
            server_reader::job_statement(&server_reader::Job::View(Name { database, name })),
        ));
    }
    for (kind, what) in [
        (RoutineKind::Procedure, "procedures"),
        (RoutineKind::Function, "functions"),
    ] {
        if let Some((database, name)) = first(
            conn,
            format!(
                "SELECT ROUTINE_SCHEMA, ROUTINE_NAME FROM information_schema.ROUTINES \
                 WHERE ROUTINE_SCHEMA NOT IN {SYSTEM} AND ROUTINE_TYPE = '{}' ORDER BY ROUTINE_SCHEMA, ROUTINE_NAME LIMIT 1",
                kind.keyword()
            ),
        )
        .await
        {
            out.push((
                what,
                server_reader::job_statement(&server_reader::Job::Routine(
                    RoutineName { database, kind, name },
                    String::new(),
                )),
            ));
        }
    }
    if let Some((user, host)) = first(
        conn,
        format!("SELECT User, Host FROM mysql.user WHERE NOT {SYSTEM_ACCOUNTS} ORDER BY User, Host LIMIT 1"),
    )
    .await
    {
        let what = if identity.version.major >= 8 {
            "accounts and roles"
        } else {
            "accounts"
        };
        out.push((
            what,
            server_reader::job_statement(&server_reader::Job::Account(UserName { user, host })),
        ));
    }
    out
}
