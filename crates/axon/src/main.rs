//! axon, SchemaForge's server: it carries the cortex out to the UI, and later the agent's MCP, as an API over the
//! store, read as a service account (decisions axon, app-stack). The UI talks to this
//! API alone and the server never serves or names the UI (docs/ui_screens.xml, the module). Every request's Host is
//! checked first (decision local-origin). Nothing here names an engine: engines, versions, flavours and kinds are the
//! store's rows.
//!
//!   schema-forge serve [--port 7878]
//!
//! The store: SF_STORE_HOST (127.0.0.1), SF_STORE_PORT (5432), SF_STORE_DB (schema_forge), SF_STORE_USER
//! (cortex_reader, the reads); cortex_service (the record of tests) and each installed engine's account (its
//! connections) sign in too. Passwords from the accounts file the install wrote (SF_ACCOUNTS_FILE,
//! ~/schema-forge-lab-private/local-accounts.env, <USER>_PASSWORD=); SF_STORE_PASSWORD, when set, is the reader's.

mod caught_panics;
mod routes;
mod source_reads;

use std::net::SocketAddr;

use anyhow::{Context, Result, bail};
use axum::Router;
use deadpool_postgres::{Manager, ManagerConfig, Pool, RecyclingMethod};

/// What every handler shares: the store read as cortex_reader (`pool`), written as cortex_service (`service`, the
/// record of tests), and each installed engine's own account (`engines`, by account name: a connection is written by
/// its engine alone, decision plugin-writes).
#[derive(Clone)]
pub struct AppState {
    pub pool: Pool,
    pub service: Pool,
    pub engines: std::sync::Arc<std::collections::HashMap<&'static str, Pool>>,
    pub store: String,
    /// the reads running in this process (source_reads.rs)
    pub running: source_reads::Running,
}

fn env_or(name: &str, default: &str) -> String {
    std::env::var(name).unwrap_or_else(|_| default.to_string())
}

/// The service account's password: SF_STORE_PASSWORD, else its line of the accounts file.
fn password(user: &str) -> Result<String> {
    if let Ok(p) = std::env::var("SF_STORE_PASSWORD")
        && user == env_or("SF_STORE_USER", "cortex_reader")
    {
        return Ok(p);
    }
    let home = std::env::var("HOME").context("HOME is not set")?;
    let path = std::env::var("SF_ACCOUNTS_FILE")
        .unwrap_or_else(|_| format!("{home}/schema-forge-lab-private/local-accounts.env"));
    let text = std::fs::read_to_string(&path).with_context(|| format!("reading {path}"))?;
    let key = format!("{}_PASSWORD=", user.to_uppercase());
    match text.lines().find_map(|l| l.strip_prefix(&key)) {
        Some(p) => Ok(p.trim().to_string()),
        None => bail!("{path} holds no password of {user}"),
    }
}

fn store_pool(user: &str) -> Result<(Pool, String)> {
    let (host, port, db) = (env_or("SF_STORE_HOST", "127.0.0.1"), env_or("SF_STORE_PORT", "5432"), env_or("SF_STORE_DB", "schema_forge"));
    let mut cfg = tokio_postgres::Config::new();
    cfg.host(&host)
        .port(port.parse().context("SF_STORE_PORT is not a port")?)
        .dbname(&db)
        .user(user)
        .password(password(user)?)
        .application_name("schema-forge serve");
    let manager = Manager::from_config(cfg, tokio_postgres::NoTls, ManagerConfig { recycling_method: RecyclingMethod::Fast });
    let pool = Pool::builder(manager).max_size(8).build().context("building the store's pool")?;
    Ok((pool, format!("{db} at {host}:{port} as {user}")))
}

fn port_arg() -> Result<u16> {
    let args: Vec<String> = std::env::args().collect();
    match args.get(1).map(String::as_str) {
        Some("serve") => {}
        _ => bail!("usage: schema-forge serve [--port 7878]"),
    }
    match args.iter().position(|a| a == "--port") {
        Some(i) => args.get(i + 1).context("--port needs a value")?.parse().context("--port is not a port"),
        None => Ok(7878),
    }
}

#[tokio::main]
async fn main() -> Result<()> {
    let port = port_arg()?;
    let (pool, store) = store_pool(&env_or("SF_STORE_USER", "cortex_reader"))?;
    let (service, _) = store_pool("cortex_service")?;
    let mut engines = std::collections::HashMap::new();
    for e in engines_installed::INSTALLED {
        engines.insert(e.account, store_pool(e.account)?.0);
    }
    // the store answers every account before the server listens: a wrong password or a missing store is said now
    for (who, p) in [("the reader", &pool), ("cortex_service", &service)].into_iter().chain(engines.iter().map(|(a, p)| (*a, p))) {
        p.get().await.with_context(|| format!("signing in to the store as {who}"))?.query_one("SELECT 1", &[]).await.context("reading the store")?;
    }
    // a read found running was cut off when the last axon stopped
    let abandoned = source_reads::fail_abandoned(&service).await.map_err(anyhow::Error::msg).context("marking reads cut off by the last stop")?;
    if abandoned > 0 {
        println!("schema-forge serve: {abandoned} read(s) cut off when the last axon stopped, marked failed");
    }
    let state = AppState { pool, service, engines: std::sync::Arc::new(engines), store: store.clone(), running: Default::default() };
    let app: Router = routes::router(state, port);
    let addr = SocketAddr::from(([127, 0, 0, 1], port));
    let listener = tokio::net::TcpListener::bind(addr).await.with_context(|| format!("listening on {addr}"))?;
    println!("schema-forge serve: http://{addr}/api, the store {store}");
    axum::serve(listener, app).with_graceful_shutdown(async { let _ = tokio::signal::ctrl_c().await; }).await?;
    Ok(())
}
