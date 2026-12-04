//! MySQL's live part (docs/live_database_connections.xml, MySQL's connection): the form it declares, saving a
//! connection as its own account (engine_mysql_service, both rows in one transaction, decision plugin-operations), and
//! the five steps of its test against a server, with mysql_async (decision connection-profiles). Its row is
//! engine_mysql.connections; its secret is the app's to keep (engine_live::secrets), never a column.

use std::time::{Duration, Instant};

use deadpool_postgres::Pool;
use engine_live::{Choice, Field, FieldKind, Form, Outcome, SecretKept, Step, Summary, TestResult, secrets, skip_after};
use mysql_async::{Conn, OptsBuilder, SslOpts, prelude::Queryable};
use serde_json::{Map, Value};

pub mod schema_reader;

pub const ENGINE: &str = "mysql";
pub const ACCOUNT: &str = "engine_mysql_service";

const REACH_WAIT: Duration = Duration::from_secs(5);
const SIGN_IN_WAIT: Duration = Duration::from_secs(10);

/// The form: where the server is (a host and port, or a socket), the account, and how TLS is checked; the columns of
/// engine_mysql.connections, with their checks.
pub fn form() -> Form {
    let text = |key, label, required, default, hint| Field { key, label, kind: FieldKind::Text, required, default, hint, choices: vec![] };
    Form {
        title: "Connection Details",
        fields: vec![
            text("host", "Host", false, Some("127.0.0.1"), Some("a host name or address; leave empty for a socket")),
            Field { key: "port", label: "Port", kind: FieldKind::Number, required: false, default: Some("3306"), hint: None, choices: vec![] },
            Field {
                key: "tls", label: "TLS Mode", kind: FieldKind::Choice, required: true, default: Some("required"), hint: None,
                choices: vec![
                    Choice { id: "off", label: "Off" },
                    Choice { id: "required", label: "Required (certificate not checked)" },
                    Choice { id: "verified", label: "Verified (certificate checked)" },
                ],
            },
            text("user_name", "User", true, None, Some("the account to sign in as, root included: your choice")),
            text("socket", "Socket (instead of host and port)", false, None, Some("a Unix socket's path")),
            text("ca_file", "Certificate authority file (verified only)", false, None, Some("a CA bundle's path; empty: the web's roots")),
        ],
    }
}

fn text(values: &Map<String, Value>, key: &str) -> Option<String> {
    match values.get(key) {
        Some(Value::String(s)) if !s.trim().is_empty() => Some(s.trim().to_string()),
        Some(Value::Number(n)) => Some(n.to_string()),
        _ => None,
    }
}

/// Saves a connection as the engine's own account: its cortex.workspace_connections row and its
/// engine_mysql.connections row in one transaction, the secret kept in the keychain before the commit (and removed
/// if the commit fails), or named as an environment variable. Returns the connection's id.
pub async fn save(engine: &Pool, name: &str, comment: Option<&str>, values: &Map<String, Value>, kept: SecretKept) -> Result<String, String> {
    let socket = text(values, "socket");
    let (host, port) = match &socket {
        Some(_) => (None, None),
        None => {
            let host = text(values, "host").ok_or("a host, or a socket")?;
            let port: i32 = text(values, "port").unwrap_or_else(|| "3306".into()).parse().map_err(|_| "the port is a number from 1 to 65535")?;
            (Some(host), Some(port))
        }
    };
    let user = text(values, "user_name").ok_or("a user to sign in as")?;
    let tls = text(values, "tls").unwrap_or_else(|| "required".into());
    let ca_file = text(values, "ca_file");
    let (password_kept, password_env) = match &kept {
        SecretKept::Keychain(_) => ("keychain", None),
        SecretKept::Env(var) => ("env", Some(var.clone())),
    };

    let mut client = engine.get().await.map_err(|e| format!("the store: {e}"))?;
    let tx = client.transaction().await.map_err(|e| format!("the store: {e}"))?;
    let id: String = tx
        .query_one("INSERT INTO cortex.workspace_connections (name, engine, comment) VALUES ($1, $2, $3) RETURNING id::text", &[&name, &ENGINE, &comment])
        .await
        .map_err(|e| said_by_store(&e, name))?
        .get(0);
    tx.execute(
        "INSERT INTO engine_mysql.connections (id, host, port, socket, user_name, password_kept, password_env, tls, ca_file)
         VALUES ($1::text::uuid, $2, $3, $4, $5, $6, $7, $8, $9)",
        &[&id, &host, &port, &socket, &user, &password_kept, &password_env, &tls, &ca_file],
    )
    .await
    .map_err(|e| said_by_store(&e, name))?;
    // the keychain may wait on the person (macOS asks to allow access): off the async workers
    let in_keychain = matches!(kept, SecretKept::Keychain(_));
    if let SecretKept::Keychain(value) = kept {
        let id = id.clone();
        tokio::task::spawn_blocking(move || secrets::keep(&id, "password", &value)).await.map_err(|e| format!("the keychain: {e}"))??;
    }
    if let Err(e) = tx.commit().await {
        if in_keychain {
            let id = id.clone();
            let _ = tokio::task::spawn_blocking(move || secrets::forget(&id, "password")).await;
        }
        return Err(format!("the store did not keep the connection: {e}"));
    }
    Ok(id)
}

/// What the store said, in its own words; a name already taken said plainly.
fn said_by_store(e: &tokio_postgres::Error, name: &str) -> String {
    match e.as_db_error() {
        Some(db) if db.constraint() == Some("workspace_connections_name_key") => format!("a connection named {name} exists already"),
        Some(db) => format!("the store refused it: {} ({})", db.message(), db.constraint().unwrap_or(db.code().code())),
        None => format!("the store: {e}"),
    }
}

fn security(tls: &str, ca_file: &Option<String>) -> String {
    match (tls, ca_file) {
        ("off", _) => "TLS off".into(),
        ("required", _) => "TLS required · certificate not checked".into(),
        (_, Some(_)) => "TLS verified · its own CA".into(),
        _ => "TLS verified".into(),
    }
}

/// Every MySQL connection as the Connections page lists it, read as the given account.
pub async fn list(reader: &Pool) -> Result<Vec<Summary>, String> {
    let db = reader.get().await.map_err(|e| format!("the store: {e}"))?;
    let rows = db
        .query("SELECT id::text, host, port, socket, user_name, tls, ca_file FROM engine_mysql.connections", &[])
        .await
        .map_err(|e| format!("the store: {e}"))?;
    Ok(rows
        .iter()
        .map(|r| {
            let (host, port, socket): (Option<String>, Option<i32>, Option<String>) = (r.get(1), r.get(2), r.get(3));
            Summary {
                id: r.get(0),
                points_to: socket.unwrap_or_else(|| format!("{}:{}", host.unwrap_or_default(), port.unwrap_or_default())),
                user: r.get(4),
                security: security(r.get(5), &r.get(6)),
            }
        })
        .collect())
}

struct Row {
    host: Option<String>,
    port: Option<i32>,
    socket: Option<String>,
    user: String,
    kept: String,
    env: Option<String>,
    tls: String,
    ca_file: Option<String>,
}

/// A connection's row, read as `reader`; the store's client goes back to the pool before the server is reached.
async fn load_row(reader: &Pool, id: &str) -> Result<Row, String> {
    let db = reader.get().await.map_err(|e| format!("the store: {e}"))?;
    let row = db
        .query_opt(
            "SELECT host, port, socket, user_name, password_kept, password_env, tls, ca_file FROM engine_mysql.connections WHERE id = $1::text::uuid",
            &[&id],
        )
        .await
        .map_err(|e| format!("the store: {e}"))?
        .ok_or("no such connection")?;
    Ok(Row { host: row.get(0), port: row.get(1), socket: row.get(2), user: row.get(3), kept: row.get(4), env: row.get(5), tls: row.get(6), ca_file: row.get(7) })
}

/// The connection's password, from where the app keeps it: the variable named, or the keychain, read off the async
/// workers (macOS may wait on the person to allow access).
async fn secret_of(c: &Row, id: &str) -> Result<String, String> {
    match (c.kept.as_str(), &c.env) {
        ("env", Some(var)) => secrets::from_env(var),
        _ => {
            let id = id.to_string();
            tokio::task::spawn_blocking(move || secrets::read(&id, "password")).await.unwrap_or_else(|e| Err(format!("the keychain: {e}")))
        }
    }
}

/// The driver's options for the connection: where, who, and TLS as the connection asks.
fn opts_of(c: &Row, secret: String) -> OptsBuilder {
    let mut opts = OptsBuilder::default().user(Some(c.user.clone())).pass(Some(secret)).prefer_socket(false);
    opts = match (&c.socket, &c.host, c.port) {
        (Some(path), _, _) => opts.socket(Some(path.clone())),
        (None, Some(host), Some(port)) => opts.ip_or_hostname(host.clone()).tcp_port(port as u16),
        _ => opts,
    };
    match c.tls.as_str() {
        "off" => opts.ssl_opts(None::<SslOpts>),
        "required" => opts.ssl_opts(SslOpts::default().with_danger_accept_invalid_certs(true).with_danger_skip_domain_validation(true)),
        _ => match &c.ca_file {
            Some(ca) => opts.ssl_opts(SslOpts::default().with_root_certs(vec![std::path::PathBuf::from(ca).into()])),
            None => opts.ssl_opts(SslOpts::default()),
        },
    }
}

/// Signs in as the connection's account, as its test does, for a read: the session, or what stopped it.
async fn sign_in(reader: &Pool, id: &str) -> Result<(Conn, Row), String> {
    let c = load_row(reader, id).await?;
    let secret = secret_of(&c, id).await?;
    match tokio::time::timeout(SIGN_IN_WAIT, Conn::new(opts_of(&c, secret))).await {
        Ok(Ok(conn)) => Ok((conn, c)),
        Ok(Err(mysql_async::Error::Server(e))) => Err(format!("the server refused the account {}: {} (error {})", c.user, e.message, e.code)),
        Ok(Err(e)) => Err(format!("could not sign in: {e}")),
        Err(_) => Err(format!("no answer within {} s", SIGN_IN_WAIT.as_secs())),
    }
}

/// The test's five steps against the server (docs/live_database_connections.xml, The test), run in order; a failed
/// step stops the test and the steps after it are skipped. Reads the connection's row as `reader`; the version step
/// names the version a design read from it is made for, as cortex.engine_versions declares.
pub async fn test(reader: &Pool, id: &str) -> Result<TestResult, String> {
    let c = load_row(reader, id).await?;
    let mut steps = Vec::with_capacity(5);
    let mut result = TestResult { steps: vec![], source_version: None, rights: vec![] };

    // reach
    let start = Instant::now();
    let reached = match (&c.socket, &c.host, c.port) {
        (Some(path), _, _) => tokio::time::timeout(REACH_WAIT, tokio::net::UnixStream::connect(path)).await.map(|r| r.map(|_| ())),
        (None, Some(host), Some(port)) => tokio::time::timeout(REACH_WAIT, tokio::net::TcpStream::connect((host.as_str(), port as u16))).await.map(|r| r.map(|_| ())),
        _ => return Err("the connection names neither a host and port nor a socket".into()),
    };
    let place = c.socket.clone().unwrap_or_else(|| format!("{}:{}", c.host.clone().unwrap_or_default(), c.port.unwrap_or_default()));
    match reached {
        Ok(Ok(())) => steps.push(Step { step: "reach", outcome: Outcome::Passed, said: format!("{place} answered in {} ms", start.elapsed().as_millis()) }),
        Ok(Err(e)) => return Ok(stop(steps, result, "reach", format!("{place} did not answer: {e}"))),
        Err(_) => return Ok(stop(steps, result, "reach", format!("{place} did not answer within {} s", REACH_WAIT.as_secs()))),
    }

    let secret = match secret_of(&c, id).await {
        Ok(s) => s,
        Err(e) => {
            steps.push(Step { step: "secure", outcome: Outcome::Skipped, said: "not run: the secret could not be read".into() });
            return Ok(stop(steps, result, "sign_in", e));
        }
    };

    let mut conn = match tokio::time::timeout(SIGN_IN_WAIT, Conn::new(opts_of(&c, secret))).await {
        Ok(Ok(conn)) => conn,
        Ok(Err(mysql_async::Error::Server(e))) => {
            // TLS is settled before the account is: the server refusing the account means the channel stood
            steps.push(secure_before_sign_in(&c));
            return Ok(stop(steps, result, "sign_in", format!("the server refused the account {}: {} (error {})", c.user, e.message, e.code)));
        }
        Ok(Err(e)) if c.tls != "off" => return Ok(stop(steps, result, "secure", format!("no {} channel: {e}", c.tls))),
        Ok(Err(e)) => {
            steps.push(secure_before_sign_in(&c));
            return Ok(stop(steps, result, "sign_in", format!("signing in did not work: {e}")));
        }
        Err(_) => return Ok(stop(steps, result, if c.tls == "off" { "sign_in" } else { "secure" }, format!("no answer within {} s", SIGN_IN_WAIT.as_secs()))),
    };

    // secure: what the session itself says
    let ssl: Vec<(String, String)> = conn
        .query("SHOW SESSION STATUS WHERE Variable_name IN ('Ssl_version', 'Ssl_cipher')")
        .await
        .map_err(|e| format!("the server: {e}"))?;
    let get = |k: &str| ssl.iter().find(|(n, _)| n == k).map(|(_, v)| v.clone()).unwrap_or_default();
    let (version, cipher) = (get("Ssl_version"), get("Ssl_cipher"));
    steps.push(match c.tls.as_str() {
        "off" => Step { step: "secure", outcome: Outcome::Warned, said: "TLS off: nothing between here and the server is encrypted".into() },
        _ if version.is_empty() => {
            let _ = conn.disconnect().await;
            return Ok(stop(steps, result, "secure", "the session is not encrypted though TLS was asked for".into()));
        }
        "required" => Step { step: "secure", outcome: Outcome::Warned, said: format!("{version}, {cipher}; the certificate not checked") },
        _ => Step { step: "secure", outcome: Outcome::Passed, said: format!("{version}, {cipher}; the certificate verified") },
    });

    // sign in
    let as_who: Option<String> = conn.query_first("SELECT CURRENT_USER()").await.map_err(|e| format!("the server: {e}"))?;
    steps.push(Step { step: "sign_in", outcome: Outcome::Passed, said: format!("signed in as {}", as_who.unwrap_or_else(|| c.user.clone())) });

    // version, and the version a design read from it is made for
    let (full, comment): (String, String) = conn
        .query_first("SELECT VERSION(), @@version_comment")
        .await
        .map_err(|e| format!("the server: {e}"))?
        .unwrap_or_default();
    let major_minor: String = full.split('.').take(2).collect::<Vec<_>>().join(".");
    let declared: Option<String> = reader
        .get()
        .await
        .map_err(|e| format!("the store: {e}"))?
        .query_opt("SELECT name FROM cortex.engine_versions WHERE engine = $1 AND version = $2", &[&ENGINE, &major_minor])
        .await
        .map_err(|e| format!("the store: {e}"))?
        .map(|r| r.get(0));
    result.source_version = Some(full.clone());
    steps.push(match declared {
        Some(name) => Step { step: "version", outcome: Outcome::Passed, said: format!("{full} ({comment}); a design read from it is made for {name}") },
        None => Step { step: "version", outcome: Outcome::Warned, said: format!("{full} ({comment}); the cortex declares no version {major_minor} of this engine") },
    });

    // rights: what the server will not let this account read, found by asking it (never judged)
    let grants: Vec<String> = conn.query("SHOW GRANTS").await.map_err(|e| format!("the server: {e}"))?;
    let held: Vec<String> = conn
        .query(
            "SELECT PRIVILEGE_TYPE FROM information_schema.USER_PRIVILEGES
             WHERE GRANTEE = CONCAT('''', SUBSTRING_INDEX(CURRENT_USER(), '@', 1), '''@''', SUBSTRING_INDEX(CURRENT_USER(), '@', -1), '''')",
        )
        .await
        .map_err(|e| format!("the server: {e}"))?;
    let missing: Vec<&str> = [("SELECT", "tables"), ("SHOW VIEW", "views' definitions"), ("TRIGGER", "triggers"), ("EVENT", "events"), ("SHOW_ROUTINE", "routines' bodies")]
        .iter()
        .filter(|(p, _)| !held.iter().any(|h| h == p))
        .filter(|(p, _)| *p != "SHOW_ROUTINE" || shows_routines(&full))
        .map(|(_, what)| *what)
        .collect();
    result.rights = grants;
    steps.push(if missing.is_empty() {
        Step { step: "rights", outcome: Outcome::Passed, said: format!("the account may read every definition on the whole server ({} grants)", result.rights.len()) }
    } else {
        Step { step: "rights", outcome: Outcome::Warned, said: format!("not granted on the whole server, so read only where a database grants it: {}", missing.join(", ")) }
    });
    let _ = conn.disconnect().await;
    result.steps = steps;
    Ok(result)
}

/// SHOW_ROUTINE exists from MySQL 8.0.20.
fn shows_routines(version: &str) -> bool {
    let n: Vec<u32> = version.split(|c: char| !c.is_ascii_digit()).filter(|s| !s.is_empty()).take(3).filter_map(|s| s.parse().ok()).collect();
    n.len() == 3 && (n[0], n[1], n[2]) >= (8, 0, 20)
}

fn secure_before_sign_in(c: &Row) -> Step {
    match c.tls.as_str() {
        "off" => Step { step: "secure", outcome: Outcome::Warned, said: "TLS off: nothing between here and the server is encrypted".into() },
        "required" => Step { step: "secure", outcome: Outcome::Warned, said: "encrypted; the certificate not checked".into() },
        _ => Step { step: "secure", outcome: Outcome::Passed, said: "encrypted; the certificate verified".into() },
    }
}

fn stop(mut steps: Vec<Step>, mut result: TestResult, at: &'static str, said: String) -> TestResult {
    steps.push(Step { step: at, outcome: Outcome::Failed, said });
    skip_after(&mut steps, at);
    result.steps = steps;
    result
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn show_routine_from_8_0_20() {
        assert!(shows_routines("8.0.20"));
        assert!(shows_routines("8.4.3"));
        assert!(!shows_routines("8.0.19"));
        assert!(!shows_routines("5.7.44-log"));
    }

    #[test]
    fn a_failed_step_skips_the_rest() {
        let r = stop(vec![], TestResult { steps: vec![], source_version: None, rights: vec![] }, "reach", "no".into());
        assert_eq!(r.steps.len(), 5);
        assert_eq!(r.steps[0].outcome, Outcome::Failed);
        assert!(r.steps[1..].iter().all(|s| s.outcome == Outcome::Skipped));
    }
}
