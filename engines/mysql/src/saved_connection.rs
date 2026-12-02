//! MySQL's connection (`engine_mysql.connections`, its version 2; decision connection-profiles): the form a person fills
//! in once they picked MySQL, the same for MySQL, Percona Server, RDS, Aurora and Cloud SQL; saving it, both rows in one
//! transaction as `engine_mysql_service`; reading it back; and the driver's options for a source, from a saved row or
//! from the proofs' harness's address. No row and no value holds a secret: the password is asked of the app's keeping
//! (`Secrets`) only where the connection opens.

use std::path::PathBuf;

use mysql_async::{Opts, OptsBuilder, SslOpts};
use schema_forge_engine::{
    Choice, ConnectionField, EngineError, ExposeSecret, FieldKind, FieldValue, Kept, Location, SavedConnection,
    SecretString, Source, Value,
};
use schema_forge_store::{Account, Store, StoreError};
use uuid::Uuid;

/// The engine's id in `cortex.engines`.
const ENGINE: &str = "mysql";

/// The account that writes and reads the engine's rows.
fn account() -> Account {
    Account::Plugin("engine_mysql".into())
}

/// The key of the one secret MySQL's form names, and so of its keychain entry (`schema-forge/<id>/password`).
pub(crate) const PASSWORD: &str = "password";

/// How a connection is encrypted.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum Tls {
    /// Not at all.
    Off,
    /// Encrypted, the certificate not checked.
    Required,
    /// Encrypted, the certificate checked: against `ca_file` when one is given, the web's roots otherwise.
    Verified,
}

impl Tls {
    fn parse(text: &str) -> Option<Tls> {
        match text {
            "off" => Some(Tls::Off),
            "required" => Some(Tls::Required),
            "verified" => Some(Tls::Verified),
            _ => None,
        }
    }

    fn as_str(self) -> &'static str {
        match self {
            Tls::Off => "off",
            Tls::Required => "required",
            Tls::Verified => "verified",
        }
    }
}

/// Where the server is.
#[derive(Clone, Debug, PartialEq, Eq)]
pub(crate) enum Endpoint {
    /// A host and a port.
    Tcp {
        /// Its host name or address.
        host: String,
        /// Its port.
        port: u16,
    },
    /// A Unix socket, by its path.
    Socket(String),
}

/// One saved connection, as its row holds it.
#[derive(Clone, Debug, PartialEq, Eq)]
pub(crate) struct Saved {
    pub endpoint: Endpoint,
    pub user_name: String,
    pub password: Kept,
    pub tls: Tls,
    pub ca_file: Option<String>,
}

impl Saved {
    /// The engine's one line for the list: `user@host:port`, or `user@socket`.
    pub(crate) fn points_to(&self) -> String {
        match &self.endpoint {
            Endpoint::Tcp { host, port } => format!("{}@{host}:{port}", self.user_name),
            Endpoint::Socket(path) => format!("{}@{path}", self.user_name),
        }
    }

    /// The fields as saved, to edit; never a secret.
    fn values(&self) -> Vec<FieldValue> {
        let text = |key: &str, value: &str| FieldValue {
            key: key.into(),
            value: Value::Text(value.into()),
        };
        let choice = |key: &str, value: &str| FieldValue {
            key: key.into(),
            value: Value::Choice(value.into()),
        };
        let mut values = Vec::new();
        match &self.endpoint {
            Endpoint::Tcp { host, port } => {
                values.push(text("host", host));
                values.push(FieldValue {
                    key: "port".into(),
                    value: Value::Number(i64::from(*port)),
                });
            }
            Endpoint::Socket(path) => values.push(text("socket", path)),
        }
        values.push(text("user_name", &self.user_name));
        match &self.password {
            Kept::Keychain { .. } => values.push(choice("password_kept", "keychain")),
            Kept::Env { name } => {
                values.push(choice("password_kept", "env"));
                values.push(text("password_env", name));
            }
        }
        values.push(choice("tls", self.tls.as_str()));
        if let Some(ca) = &self.ca_file {
            values.push(text("ca_file", ca));
        }
        values
    }
}

/// MySQL's form, in its order.
pub(crate) fn fields() -> Vec<ConnectionField> {
    let field =
        |key: &str, label: &str, kind: FieldKind, default: Option<Value>, help: &str, required: bool| ConnectionField {
            key: key.into(),
            label: label.into(),
            kind,
            default,
            help: help.into(),
            required,
            shown_when: None,
        };
    let choice = |value: &str, label: &str| Choice {
        value: value.into(),
        label: label.into(),
    };
    vec![
        field(
            "host",
            "Host",
            FieldKind::Text,
            None,
            "the server's host name or address; leave it empty for a socket",
            false,
        ),
        field(
            "port",
            "Port",
            FieldKind::Number,
            Some(Value::Number(3306)),
            "the server's port, with a host",
            false,
        ),
        field(
            "socket",
            "Socket",
            FieldKind::File,
            None,
            "the server's Unix socket, instead of a host and a port",
            false,
        ),
        field(
            "user_name",
            "User",
            FieldKind::Text,
            None,
            "the account to sign in as, root included: your choice",
            true,
        ),
        field(
            PASSWORD,
            "Password",
            FieldKind::Secret,
            None,
            "kept in the operating system's keychain, never in a table",
            false,
        ),
        field(
            "password_kept",
            "Password kept in",
            FieldKind::OneOf(vec![
                choice("keychain", "the keychain"),
                choice("env", "an environment variable"),
            ]),
            Some(Value::Choice("keychain".into())),
            "where the app finds the password when it signs in",
            true,
        ),
        ConnectionField {
            shown_when: Some(("password_kept".into(), "env".into())),
            ..field(
                "password_env",
                "Environment variable",
                FieldKind::Text,
                None,
                "its name; the app sees it as it was when the app started",
                true,
            )
        },
        field(
            "tls",
            "TLS",
            FieldKind::OneOf(vec![
                choice("verified", "verified: encrypted, the certificate checked"),
                choice("required", "required: encrypted, the certificate not checked"),
                choice("off", "off: not encrypted"),
            ]),
            Some(Value::Choice("verified".into())),
            "how the connection is encrypted",
            true,
        ),
        ConnectionField {
            shown_when: Some(("tls".into(), "verified".into())),
            ..field(
                "ca_file",
                "Certificate authority",
                FieldKind::File,
                None,
                "the bundle a verified connection is checked against (Amazon RDS and Cloud SQL give their own); empty: the web's roots",
                false,
            )
        },
    ]
}

fn refused(field: &str, why: impl Into<String>) -> EngineError {
    EngineError::Refused {
        field: field.into(),
        why: why.into(),
    }
}

/// The values of the form checked, as one connection: every value refused is named by its field.
pub(crate) fn from_values(values: &[FieldValue]) -> Result<Saved, EngineError> {
    let known: Vec<String> = fields().into_iter().map(|f| f.key).collect();
    for v in values {
        if v.key == PASSWORD {
            return Err(refused(PASSWORD, "a secret is never saved with the connection"));
        }
        if !known.contains(&v.key) {
            return Err(refused(&v.key, "not a field of MySQL's connection"));
        }
        if values.iter().filter(|w| w.key == v.key).count() > 1 {
            return Err(refused(&v.key, "given twice"));
        }
    }
    let text = |key: &str| -> Result<Option<String>, EngineError> {
        match values.iter().find(|v| v.key == key).map(|v| &v.value) {
            None => Ok(None),
            Some(Value::Text(t) | Value::Choice(t)) if t.is_empty() => Ok(None),
            Some(Value::Text(t) | Value::Choice(t)) => Ok(Some(t.clone())),
            Some(Value::Number(_)) => Err(refused(key, "text is needed")),
        }
    };
    let host = text("host")?;
    let socket = text("socket")?;
    let port = match values.iter().find(|v| v.key == "port").map(|v| &v.value) {
        None => None,
        Some(Value::Number(n)) => Some(
            u16::try_from(*n)
                .ok()
                .filter(|p| *p >= 1)
                .ok_or_else(|| refused("port", "a port is from 1 to 65535"))?,
        ),
        Some(Value::Text(t) | Value::Choice(t)) if t.is_empty() => None,
        Some(Value::Text(t) | Value::Choice(t)) => Some(
            t.parse::<u16>()
                .ok()
                .filter(|p| *p >= 1)
                .ok_or_else(|| refused("port", "a port is from 1 to 65535"))?,
        ),
    };
    let endpoint = match (host, port, socket) {
        (Some(host), Some(port), None) => {
            if host.chars().count() > 255 {
                return Err(refused("host", "at most 255 characters"));
            }
            Endpoint::Tcp { host, port }
        }
        (Some(_), None, None) => return Err(refused("port", "a host needs a port")),
        (None, Some(_), None) => return Err(refused("host", "a port needs a host")),
        (None, _, Some(path)) => Endpoint::Socket(path),
        (Some(_), _, Some(_)) => return Err(refused("socket", "a host and port, or a socket: not both")),
        (None, None, None) => return Err(refused("host", "a host and port, or a socket, is needed")),
    };
    let user_name = text("user_name")?.ok_or_else(|| refused("user_name", "the account to sign in as is needed"))?;
    let password = match text("password_kept")?.as_deref() {
        Some("keychain") | None => {
            if text("password_env")?.is_some() {
                return Err(refused("password_env", "only with a password kept in the environment"));
            }
            Kept::Keychain {
                secret: PASSWORD.into(),
            }
        }
        Some("env") => {
            let name = text("password_env")?
                .ok_or_else(|| refused("password_env", "the environment variable's name is needed"))?;
            let mut chars = name.chars();
            let first_ok = chars.next().is_some_and(|c| c.is_ascii_uppercase() || c == '_');
            if !first_ok || !chars.all(|c| c.is_ascii_uppercase() || c.is_ascii_digit() || c == '_') {
                return Err(refused(
                    "password_env",
                    "a variable's name: capital letters, digits and _, not starting with a digit",
                ));
            }
            Kept::Env { name }
        }
        Some(other) => return Err(refused("password_kept", format!("not a choice: {other}"))),
    };
    let tls = match text("tls")? {
        None => Tls::Verified,
        Some(t) => Tls::parse(&t).ok_or_else(|| refused("tls", format!("not a choice: {t}")))?,
    };
    let ca_file = text("ca_file")?;
    if ca_file.is_some() && tls != Tls::Verified {
        return Err(refused("ca_file", "only for a verified connection"));
    }
    Ok(Saved {
        endpoint,
        user_name,
        password,
        tls,
        ca_file,
    })
}

/// A taken name, named by its field; any other refusal as it is.
fn named(e: StoreError) -> EngineError {
    match &e {
        StoreError::Refused { code, constraint, .. }
            if code == "23505" && constraint.as_deref() == Some("workspace_connections_name_key") =>
        {
            refused("name", "another connection has this name")
        }
        _ => EngineError::Store(e),
    }
}

/// Writes a connection, both rows in one transaction as the engine's account: a new one, or the one given.
pub(crate) async fn save(
    store: &Store,
    connection: Option<Uuid>,
    name: &str,
    comment: Option<&str>,
    values: &[FieldValue],
) -> Result<Uuid, EngineError> {
    if name.is_empty() || name.chars().count() > 100 {
        return Err(refused("name", "a name of 1 to 100 characters is needed"));
    }
    let saved = from_values(values)?;
    let (name, comment) = (name.to_string(), comment.map(str::to_string));
    let (host, port, socket) = match &saved.endpoint {
        Endpoint::Tcp { host, port } => (Some(host.clone()), Some(i32::from(*port)), None),
        Endpoint::Socket(path) => (None, None, Some(path.clone())),
    };
    // every value the closure takes is its own: a borrowed one would keep its future from being Send (rust-lang/rust#100013)
    let (kept, env) = match &saved.password {
        Kept::Keychain { .. } => ("keychain".to_string(), None),
        Kept::Env { name } => ("env".to_string(), Some(name.clone())),
    };
    let (user, tls, ca) = (
        saved.user_name.clone(),
        saved.tls.as_str().to_string(),
        saved.ca_file.clone(),
    );
    let engine = ENGINE.to_string();
    store
        .write(&account(), async move |tx| {
            // two statements, never one: a row a statement inserts is not yet seen by that statement's own fence
            let id = match connection {
                None => tx
                    .query_one(
                        "INSERT INTO cortex.workspace_connections (name, engine, comment) VALUES ($1, $2, $3) RETURNING id",
                        &[&name, &engine, &comment],
                    )
                    .await?
                    .get::<_, Uuid>(0),
                Some(id) => {
                    let changed = tx
                        .execute(
                            "UPDATE cortex.workspace_connections SET name = $2, comment = $3 WHERE id = $1",
                            &[&id, &name, &comment],
                        )
                        .await?;
                    if changed != 1 {
                        return Err(StoreError::Invalid(format!("no connection {id} of engine {engine}")));
                    }
                    tx.execute("DELETE FROM engine_mysql.connections WHERE id = $1", &[&id])
                        .await?;
                    id
                }
            };
            tx.execute(
                "INSERT INTO engine_mysql.connections \
                 (id, host, port, socket, user_name, password_kept, password_env, tls, ca_file) \
                 VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9)",
                &[&id, &host, &port, &socket, &user, &kept, &env, &tls, &ca],
            )
            .await?;
            Ok(id)
        })
        .await
        .map_err(named)
}

/// One row of `engine_mysql.connections`, as the query reads it.
type Row = (
    Uuid,
    Option<String>,
    Option<i32>,
    Option<String>,
    String,
    String,
    Option<String>,
    String,
    Option<String>,
);

fn from_row(row: Row) -> Result<(Uuid, Saved), EngineError> {
    let (id, host, port, socket, user_name, kept, env, tls, ca_file) = row;
    let endpoint = match (host, port, socket) {
        (Some(host), Some(port), None) => Endpoint::Tcp {
            host,
            port: u16::try_from(port).map_err(|_| EngineError::Source(format!("connection {id}: port {port}")))?,
        },
        (None, None, Some(path)) => Endpoint::Socket(path),
        _ => {
            return Err(EngineError::Source(format!(
                "connection {id}: neither a host and port nor a socket"
            )));
        }
    };
    let password = match (kept.as_str(), env) {
        ("env", Some(name)) => Kept::Env { name },
        _ => Kept::Keychain {
            secret: PASSWORD.into(),
        },
    };
    let tls = Tls::parse(&tls).ok_or_else(|| EngineError::Source(format!("connection {id}: TLS {tls}")))?;
    Ok((
        id,
        Saved {
            endpoint,
            user_name,
            password,
            tls,
            ca_file,
        },
    ))
}

/// The connections asked for, read as the engine's account in one query.
pub(crate) async fn load(store: &Store, connections: &[Uuid]) -> Result<Vec<(Uuid, Saved)>, EngineError> {
    let ids = connections.to_vec();
    let rows: Vec<Row> = store
        .read(&account(), async move |tx| {
            Ok(tx
                .query(
                    "SELECT id, host, port, socket, user_name, password_kept, password_env, tls, ca_file \
                     FROM engine_mysql.connections WHERE id = ANY($1) ORDER BY id",
                    &[&ids],
                )
                .await?
                .iter()
                .map(|r| {
                    (
                        r.get(0),
                        r.get(1),
                        r.get(2),
                        r.get(3),
                        r.get(4),
                        r.get(5),
                        r.get(6),
                        r.get(7),
                        r.get(8),
                    )
                })
                .collect())
        })
        .await?;
    rows.into_iter().map(from_row).collect()
}

/// One saved connection, or an error naming it.
pub(crate) async fn load_one(store: &Store, connection: Uuid) -> Result<Saved, EngineError> {
    load(store, &[connection])
        .await?
        .into_iter()
        .next()
        .map(|(_, saved)| saved)
        .ok_or_else(|| EngineError::Source(format!("no connection {connection} of engine {ENGINE}")))
}

/// The connections asked for, as the list shows them.
pub(crate) async fn saved(store: &Store, connections: &[Uuid]) -> Result<Vec<SavedConnection>, EngineError> {
    Ok(load(store, connections)
        .await?
        .into_iter()
        .map(|(connection, saved)| SavedConnection {
            connection,
            points_to: saved.points_to(),
            values: saved.values(),
            secrets: vec![(PASSWORD.into(), saved.password.clone())],
        })
        .collect())
}

/// Deletes a connection, its row and the cortex's together, and answers the secrets its form names.
pub(crate) async fn remove(store: &Store, connection: Uuid) -> Result<Vec<String>, EngineError> {
    let removed = store
        .write(&account(), async move |tx| {
            Ok(tx
                .execute("DELETE FROM cortex.workspace_connections WHERE id = $1", &[&connection])
                .await?)
        })
        .await?;
    if removed != 1 {
        return Err(EngineError::Source(format!(
            "no connection {connection} of engine {ENGINE}"
        )));
    }
    Ok(vec![PASSWORD.into()])
}

/// How a source is reached and signed in to, before its password is asked for.
#[derive(Clone, Debug)]
pub(crate) struct Reach {
    /// The driver's options without the password.
    pub opts: Opts,
    /// Where the server is, for the reach step and for messages.
    pub endpoint: Endpoint,
    /// The account.
    pub user: String,
    /// Where the password is kept; None for an account with no password.
    pub password: Option<Kept>,
    /// The connection's id, for the app's keeping; None for the harness's address.
    pub connection: Option<Uuid>,
    /// How it is encrypted.
    pub tls: Tls,
    /// The bundle a verified connection is checked against.
    pub ca_file: Option<String>,
}

impl Reach {
    /// The server, for a message: never its user or its password.
    pub(crate) fn host(&self) -> String {
        match &self.endpoint {
            Endpoint::Tcp { host, port } => format!("{host}:{port}"),
            Endpoint::Socket(path) => path.clone(),
        }
    }

    /// The password, asked of the app's keeping only now, where the connection opens.
    pub(crate) async fn secret(&self, source: &Source) -> Result<Option<SecretString>, EngineError> {
        match &self.password {
            Some(kept) => Ok(Some(source.secrets.secret(self.connection, kept).await?)),
            None => Ok(None),
        }
    }

    /// The driver's options with the password given.
    pub(crate) fn with_password(&self, password: Option<&SecretString>) -> Opts {
        OptsBuilder::from_opts(self.opts.clone())
            .pass(Some(
                password.map_or_else(String::new, |p| p.expose_secret().to_string()),
            ))
            .into()
    }
}

/// The TLS options for a connection.
fn ssl(tls: Tls, ca_file: Option<&str>) -> Option<SslOpts> {
    match tls {
        Tls::Off => None,
        Tls::Required => Some(
            SslOpts::default()
                .with_danger_accept_invalid_certs(true)
                .with_danger_skip_domain_validation(true),
        ),
        Tls::Verified => Some(match ca_file {
            Some(ca) => SslOpts::default()
                .with_root_certs(vec![PathBuf::from(ca).into()])
                .with_disable_built_in_roots(true),
            None => SslOpts::default(),
        }),
    }
}

/// How a source is reached: from its saved row, read as the engine's account, or from the harness's address, which
/// only this engine parses.
pub(crate) async fn reach(store: &Store, source: &Source) -> Result<Reach, EngineError> {
    match &source.location {
        Location::Saved(connection) => {
            let saved = load_one(store, *connection).await?;
            let builder = match &saved.endpoint {
                Endpoint::Tcp { host, port } => OptsBuilder::default()
                    .ip_or_hostname(host.clone())
                    .tcp_port(*port)
                    .prefer_socket(false),
                Endpoint::Socket(path) => OptsBuilder::default().socket(Some(path.clone())),
            };
            let opts: Opts = builder
                .user(Some(saved.user_name.clone()))
                .ssl_opts(ssl(saved.tls, saved.ca_file.as_deref()))
                .into();
            Ok(Reach {
                opts,
                endpoint: saved.endpoint.clone(),
                user: saved.user_name.clone(),
                password: Some(saved.password.clone()),
                connection: Some(*connection),
                tls: saved.tls,
                ca_file: saved.ca_file,
            })
        }
        Location::Address { address, password, tls } => {
            let base =
                Opts::from_url(address).map_err(|e| EngineError::Source(format!("the source's address: {e}")))?;
            let endpoint = match base.socket() {
                Some(path) => Endpoint::Socket(path.to_string()),
                None => Endpoint::Tcp {
                    host: base.ip_or_hostname().to_string(),
                    port: base.tcp_port(),
                },
            };
            let user = base.user().unwrap_or_default().to_string();
            let tls = if *tls { Tls::Verified } else { Tls::Off };
            let opts: Opts = OptsBuilder::from_opts(base)
                .prefer_socket(false)
                .ssl_opts(ssl(tls, None))
                .into();
            Ok(Reach {
                opts,
                endpoint,
                user,
                password: password.clone(),
                connection: None,
                tls,
                ca_file: None,
            })
        }
    }
}
