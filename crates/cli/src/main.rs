//! `schema-forge`, the one binary. `serve` is the app: a person works through its pages (decision interfaces).
//! `check` signs in to `schema_forge` as every account in the accounts file and compares every object of the store
//! with the schema the binary was built from (decision schema-dump). `import` and `write` are the proofs' harnesses:
//! `import` reads a live server into a new design through the one import path the app uses (crates/core
//! source_read.rs), `write` prints a design's SQL. `import` and `write` first compare the store the same way and do
//! nothing on a store that differs.

use std::path::PathBuf;
use std::process::ExitCode;
use std::sync::Arc;
use std::time::Duration;

use anyhow::{Context, anyhow};
use clap::{Parser, Subcommand};
use schema_forge_core::{Cortex, ReadInto, ReadRequest};
use schema_forge_engine::{
    EnvironmentSecrets, Kept, Location, ReadEvent, ReadProgress, ReadScope, Registry, Source, StepState,
};
use schema_forge_engine_mysql::Mysql;
use schema_forge_store::{Account, Accounts, Endpoint, Store, Tls, Verdict, built_objects};

#[derive(Parser)]
#[command(
    name = "schema-forge",
    version,
    about = "SchemaForge: design databases with people and agents."
)]
struct Cli {
    #[command(subcommand)]
    command: Command,
}

#[derive(Subcommand)]
enum Command {
    /// Signs in to `schema_forge` as every account in the accounts file and reports; changes nothing.
    Check {
        /// The store's host, or the folder of its Unix socket.
        #[arg(long, default_value = "127.0.0.1")]
        host: String,
        /// The store's port.
        #[arg(long, default_value_t = 5432)]
        port: u16,
        /// The accounts file the installer wrote (mode 600).
        #[arg(long, default_value = "~/schema-forge-lab-private/local-accounts.env")]
        accounts_file: String,
        /// Require TLS.
        #[arg(long)]
        tls: bool,
    },
    /// The proofs' harness: reads a live server into a new design, everything it holds, through the one import path
    /// the app uses. A person reads a schema in through the app's pages (schema-forge serve), never through this.
    Import {
        /// The engine of the server (`mysql`).
        #[arg(long)]
        engine: String,
        /// Where the server is and as whom, without its password: `mysql://user@host:port`.
        #[arg(long)]
        source: String,
        /// The name of the design to make.
        #[arg(long)]
        design: String,
        /// The flavor of the design (`mysql`, `percona`, `aurora`); the server's own where it can be told.
        #[arg(long)]
        flavor: Option<String>,
        /// Require TLS to the server, its certificate checked against the web's trusted roots.
        #[arg(long)]
        tls: bool,
        /// How many connections the read may open at once.
        #[arg(long, default_value_t = 4)]
        connections: usize,
        /// The environment variable that holds the server's password: a password is never an argument.
        #[arg(long)]
        password_env: Option<String>,
        /// The store's host, or the folder of its Unix socket.
        #[arg(long, default_value = "127.0.0.1")]
        host: String,
        /// The store's port.
        #[arg(long, default_value_t = 5432)]
        port: u16,
        /// The accounts file the installer wrote (mode 600).
        #[arg(long, default_value = "~/schema-forge-lab-private/local-accounts.env")]
        accounts_file: String,
    },
    /// Serves the app: prints its address and opens it in the browser, where a person connects to a source, reads a
    /// schema in and opens it. Compares the store with this binary's schema first and refuses a store that differs.
    Serve {
        /// Where the server listens: 127.0.0.1 unless told otherwise (decision local-origin).
        #[arg(long, default_value = "127.0.0.1")]
        host: String,
        /// The port it listens on; 0 takes any free one.
        #[arg(long, default_value_t = 7410)]
        port: u16,
        /// Prints the address without opening the browser.
        #[arg(long)]
        no_open: bool,
        /// The store's host, or the folder of its Unix socket.
        #[arg(long, default_value = "127.0.0.1")]
        store_host: String,
        /// The store's port.
        #[arg(long, default_value_t = 5432)]
        store_port: u16,
        /// The accounts file the installer wrote (mode 600); the server reads as cortex_service and writes the
        /// canvas's rows as ui_service.
        #[arg(long, default_value = "~/schema-forge-lab-private/local-accounts.env")]
        accounts_file: String,
    },
    /// Prints the server's OpenAPI description, which the canvas's types are generated from; needs no store.
    Openapi,
    /// Prints the SQL that makes a design.
    Write {
        /// The name of the design.
        #[arg(long)]
        design: String,
        /// The store's host, or the folder of its Unix socket.
        #[arg(long, default_value = "127.0.0.1")]
        host: String,
        /// The store's port.
        #[arg(long, default_value_t = 5432)]
        port: u16,
        /// The accounts file the installer wrote (mode 600).
        #[arg(long, default_value = "~/schema-forge-lab-private/local-accounts.env")]
        accounts_file: String,
    },
}

#[tokio::main]
async fn main() -> ExitCode {
    let result = match Cli::parse().command {
        Command::Check {
            host,
            port,
            accounts_file,
            tls,
        } => check(host, port, &accounts_file, tls).await,
        Command::Import {
            engine,
            source,
            design,
            flavor,
            tls,
            connections,
            password_env,
            host,
            port,
            accounts_file,
        } => {
            import(
                &registry(),
                &engine,
                &harness_request(design, flavor, source, password_env, tls, connections),
                host,
                port,
                &accounts_file,
            )
            .await
        }
        Command::Write {
            design,
            host,
            port,
            accounts_file,
        } => write(&registry(), &design, host, port, &accounts_file).await,
        Command::Serve {
            host,
            port,
            no_open,
            store_host,
            store_port,
            accounts_file,
        } => serve(&host, port, !no_open, store_host, store_port, &accounts_file).await,
        Command::Openapi => {
            use schema_forge_server::utoipa::OpenApi;
            match schema_forge_server::ApiDoc::openapi().to_pretty_json() {
                Ok(json) => {
                    println!("{json}");
                    Ok(true)
                }
                Err(e) => Err(anyhow!(e)),
            }
        }
    };
    match result {
        Ok(true) => ExitCode::SUCCESS,
        Ok(false) => ExitCode::FAILURE,
        Err(e) => {
            println!("FAIL  {e:#}");
            ExitCode::FAILURE
        }
    }
}

/// The engines this binary holds.
fn registry() -> Registry {
    Registry::new().with(Box::new(Mysql))
}

fn expand(path: &str) -> PathBuf {
    match (path.strip_prefix("~/"), std::env::var_os("HOME")) {
        (Some(rest), Some(home)) => PathBuf::from(home).join(rest),
        _ => PathBuf::from(path),
    }
}

/// The store, as the accounts of the accounts file.
fn store(host: String, port: u16, accounts_file: &str) -> anyhow::Result<Store> {
    let accounts = Accounts::read(&expand(accounts_file))?;
    Ok(Store::new(Endpoint::new(host, port), accounts))
}

/// The harness's read: everything, into a new design of the name given, from the address as the command line gave it,
/// which only the engine parses, its password read from the variable named, by the engine, when it opens the connection.
fn harness_request(
    name: String,
    flavor: Option<String>,
    address: String,
    password_env: Option<String>,
    tls: bool,
    connections: usize,
) -> ReadRequest {
    ReadRequest {
        into: ReadInto::New { name, flavor },
        connection: None,
        source: Source {
            location: Location::Address {
                address,
                password: password_env.map(|name| Kept::Env { name }),
                tls,
            },
            secrets: Arc::new(EnvironmentSecrets),
            connections: connections.max(1),
        },
        scope: ReadScope::everything(),
        author: "schema-forge".into(),
        pause: Duration::from_millis(500),
    }
}

/// The harness's watcher: each step's start and end printed as it happens; the statements are counted, not printed.
struct Printed;

impl ReadProgress for Printed {
    fn event(&self, event: ReadEvent) {
        let counts: Vec<String> = event.counts.iter().map(|(label, n)| format!("{n} {label}")).collect();
        match event.state {
            StepState::Started => println!("  step  {}", event.step),
            StepState::Sent => {}
            StepState::Done => println!(
                "  done  {}: {} statements{}",
                event.step,
                event.statements,
                if counts.is_empty() {
                    String::new()
                } else {
                    format!(", {}", counts.join(", "))
                }
            ),
            StepState::Skipped | StepState::Failed => println!(
                "  {}  {}: {}",
                if event.state == StepState::Skipped {
                    "skip"
                } else {
                    "FAIL"
                },
                event.step,
                event.why.as_deref().unwrap_or("")
            ),
        }
    }
}

/// Reads through the one import path (crates/core source_read.rs, rule no-second-path), the read recorded as the app's
/// are, and prints what it stored.
async fn import(
    registry: &Registry,
    engine: &str,
    request: &ReadRequest,
    host: String,
    port: u16,
    accounts_file: &str,
) -> anyhow::Result<bool> {
    let held: Vec<&str> = registry.ids();
    let engine = registry
        .get(engine)
        .ok_or_else(|| anyhow!("no engine {engine}: this binary holds {}", held.join(", ")))?;
    let cortex = Cortex::new(store(host, port, accounts_file)?);
    in_sync(cortex.store(), &Account::Service).await?;
    let done = cortex.read_source(engine, request, &Printed).await?;
    let r = &done.report;
    println!(
        "pass  imported {} ({}) as design {}: {} objects, {} rows, {} statements, read {:.2} s, stored {:.2} s, turn {}",
        r.version,
        r.flavor,
        done.design.name,
        r.objects,
        r.rows,
        r.statements,
        r.read.as_secs_f64(),
        r.stored.as_secs_f64(),
        done.seq
    );
    Ok(true)
}

async fn write(
    registry: &Registry,
    design: &str,
    host: String,
    port: u16,
    accounts_file: &str,
) -> anyhow::Result<bool> {
    let store = store(host, port, accounts_file)?;
    in_sync(&store, &Account::Reader).await?;
    let (id, engine) = store
        .read(&Account::Reader, async |tx| {
            Ok(tx
                .query_opt("SELECT id, engine FROM cortex.designs WHERE name = $1", &[&design])
                .await?
                .map(|row| (row.get::<_, uuid::Uuid>(0), row.get::<_, String>(1))))
        })
        .await?
        .ok_or_else(|| anyhow!("no design {design}"))?;
    let held: Vec<&str> = registry.ids();
    let engine = registry.get(&engine).ok_or_else(|| {
        anyhow!(
            "the design {design} is of the engine {engine}, which this binary does not hold: it holds {}",
            held.join(", ")
        )
    })?;
    print!("{}", engine.write(&store, id).await?);
    Ok(true)
}

/// Serves the app until the process ends, once the store is the schema this binary was built from.
async fn serve(
    host: &str,
    port: u16,
    open: bool,
    store_host: String,
    store_port: u16,
    accounts_file: &str,
) -> anyhow::Result<bool> {
    let store = store(store_host, store_port, accounts_file)?;
    in_sync(&store, &Account::Service).await?;
    schema_forge_server::serve(Cortex::new(store), registry(), host, port, open)
        .await
        .context("the server stopped")?;
    Ok(true)
}

/// Each account signs in, and says who it is, the server's version, the cortex's version (the cortex's accounts; a
/// plugin's may not read the plugs, by least privilege) and how many designs it sees (a plugin's, its own engine's
/// alone). True when every account did.
async fn check(host: String, port: u16, accounts_file: &str, tls: bool) -> anyhow::Result<bool> {
    let accounts = Accounts::read(&expand(accounts_file))?;
    let mut endpoint = Endpoint::new(host, port);
    if tls {
        endpoint.tls = Tls::Require;
    }
    println!("== schema_forge on {}:{}", endpoint.host, endpoint.port);
    let held: Vec<Account> = accounts.accounts().cloned().collect();
    let store = Store::new(endpoint, accounts).with_pool_size(1);
    let mut failed = 0;
    for account in &held {
        let cortex = if matches!(account, Account::Plugin(_)) {
            "NULL::int4"
        } else {
            "(SELECT version FROM cortex.plugins WHERE id = 'cortex')"
        };
        let sql = format!(
            "SELECT current_user::text, current_setting('server_version'), {cortex}, (SELECT count(*) FROM cortex.designs)"
        );
        let seen = store
            .read(account, async |tx| {
                let row = tx.query_one(&sql, &[]).await?;
                Ok((
                    row.get::<_, String>(0),
                    row.get::<_, String>(1),
                    row.get::<_, Option<i32>>(2),
                    row.get::<_, i64>(3),
                ))
            })
            .await;
        match seen {
            Ok((user, server, cortex, designs)) if user == account.role() => println!(
                "  pass  {user} signs in: PostgreSQL {server}, {}sees {designs} designs",
                cortex.map_or_else(String::new, |v| format!("cortex version {v}, "))
            ),
            Ok((user, ..)) => {
                failed += 1;
                println!("  FAIL  {account} signed in as {user}");
            }
            Err(e) => {
                failed += 1;
                println!("  FAIL  {account}: {e}");
            }
        }
    }
    println!(
        "{}  check: {} of {} accounts",
        if failed == 0 { "pass" } else { "FAIL" },
        held.len() - failed,
        held.len()
    );
    let reader = [Account::Reader, Account::Service, Account::Agent]
        .into_iter()
        .find(|a| held.contains(a));
    let clean = match reader {
        Some(account) => report_drift(&store, &account).await?,
        None => {
            println!("FAIL  drift: the accounts file holds none of the cortex's accounts, which read every object");
            false
        }
    };
    Ok(failed == 0 && clean)
}

/// The startup check (decision schema-dump): every object of the store compared with the schema this binary was
/// built from (`schema/dump/schema_forge_inventory.tsv`), each one that differs printed with both sides. True when
/// none differs. Nothing is repaired.
async fn report_drift(store: &Store, account: &Account) -> anyhow::Result<bool> {
    let drift = store.drift(account).await?;
    for d in &drift.differences {
        let verdict = match d.verdict {
            Verdict::Differs => "differs",
            Verdict::Missing => "missing from the store:",
            Verdict::Extra => "extra in the store:",
        };
        println!("  FAIL  {verdict} {} {}", d.kind, d.name);
        if let Some(built) = &d.built {
            println!("          built:  {built}");
        }
        if let Some(found) = &d.store {
            println!("          store:  {found}");
        }
    }
    println!(
        "{}  drift: {} objects of the store compared one by one with the schema this binary was built from ({} built in): {} differ",
        if drift.is_clean() { "pass" } else { "FAIL" },
        drift.checked,
        built_objects(),
        drift.differences.len()
    );
    Ok(drift.is_clean())
}

/// Before a command works on the store: the store must be the schema this binary was built from, object by object;
/// else the command does nothing and says so (`schema-forge check` names every object that differs).
async fn in_sync(store: &Store, account: &Account) -> anyhow::Result<()> {
    let drift = store.drift(account).await?;
    if drift.is_clean() {
        return Ok(());
    }
    let first = &drift.differences[0];
    Err(anyhow!(
        "the store is not the schema this binary was built from: {} of {} objects differ, the first {} {}; nothing done (schema-forge check names every one)",
        drift.differences.len(),
        drift.checked,
        first.kind,
        first.name
    ))
}

#[cfg(test)]
mod tests {
    use std::path::Path;
    use std::sync::Mutex;

    use async_trait::async_trait;
    use schema_forge_engine::{
        BodyLink, ConnectionField, Engine, EngineError, ExposeSecret, Fidelity, FieldValue, ImportReport, Inventory,
        Live, Mapped, Probe, ReadStepDecl, SavedConnection, TestStep,
    };
    use uuid::Uuid;

    use super::*;

    fn env(name: &str) -> String {
        std::env::var(name).unwrap_or_else(|_| panic!("{name} is not set: run python3 tools/app/app_proofs.py"))
    }

    /// An engine of the test's own, its id one the cortex declares. Its probe keeps the source it was handed and the
    /// password it read through the source's secrets; its read tells one step and stores nothing.
    #[derive(Default)]
    struct Test {
        handed: Mutex<Option<(Location, Option<String>)>>,
    }

    #[async_trait]
    impl Engine for Test {
        fn id(&self) -> &'static str {
            "mysql"
        }
        fn namespace(&self) -> &'static str {
            "engine_mysql"
        }
        async fn probe(&self, _: &Store, source: &Source) -> Result<Probe, EngineError> {
            let password = match &source.location {
                Location::Address {
                    password: Some(kept), ..
                } => Some(source.secrets.secret(None, kept).await?.expose_secret().to_string()),
                _ => None,
            };
            *self.handed.lock().expect("the lock") = Some((source.location.clone(), password));
            Ok(Probe {
                version: "8.0".into(),
                flavor: "mysql".into(),
                identity: None,
                account: "harness@%".into(),
            })
        }
        async fn import(
            &self,
            _: &Store,
            _: &Source,
            _: &ReadScope,
            progress: &dyn ReadProgress,
            _: Uuid,
            _: Uuid,
        ) -> Result<ImportReport, EngineError> {
            for state in [StepState::Started, StepState::Done] {
                progress.event(ReadEvent {
                    step: "version".into(),
                    state,
                    statement: None,
                    statements: 1,
                    counts: Vec::new(),
                    why: None,
                });
            }
            Ok(ImportReport {
                version: "8.0.46".into(),
                flavor: "mysql".into(),
                objects: 0,
                rows: 0,
                statements: 2,
                read: Duration::ZERO,
                stored: Duration::ZERO,
            })
        }
        async fn write(&self, _: &Store, _: Uuid) -> Result<String, EngineError> {
            Ok(String::new())
        }
        async fn write_object(&self, _: &Store, _: Uuid, _: Uuid) -> Result<String, EngineError> {
            Ok(String::new())
        }
        async fn write_objects(
            &self,
            _: &Store,
            _: Uuid,
        ) -> Result<std::collections::BTreeMap<Uuid, String>, EngineError> {
            Ok(std::collections::BTreeMap::new())
        }
        async fn read_links(&self, _: &Store, _: Uuid) -> Result<Vec<BodyLink>, EngineError> {
            Ok(Vec::new())
        }
        fn arrow_type(&self, _: &str) -> Mapped {
            Mapped {
                data_type: arrow_schema::DataType::Utf8,
                fidelity: Fidelity::Exact,
            }
        }
        fn live(&self) -> Option<&dyn Live> {
            Some(self)
        }
    }

    #[async_trait]
    impl Live for Test {
        fn connection_fields(&self) -> Vec<ConnectionField> {
            Vec::new()
        }
        async fn save(
            &self,
            _: &Store,
            _: Option<Uuid>,
            _: &str,
            _: Option<&str>,
            _: &[FieldValue],
        ) -> Result<Uuid, EngineError> {
            Err(EngineError::Unsupported("the test's engine saves nothing".into()))
        }
        async fn saved(&self, _: &Store, _: &[Uuid]) -> Result<Vec<SavedConnection>, EngineError> {
            Ok(Vec::new())
        }
        async fn remove(&self, _: &Store, _: Uuid) -> Result<Vec<String>, EngineError> {
            Ok(Vec::new())
        }
        async fn test(&self, _: &Store, _: &Source) -> Vec<TestStep> {
            Vec::new()
        }
        async fn inventory(&self, _: &Store, _: &Source) -> Result<Inventory, EngineError> {
            Err(EngineError::Unsupported("the test's engine lists nothing".into()))
        }
        fn read_steps(&self, _: &str) -> Vec<ReadStepDecl> {
            vec![ReadStepDecl {
                id: "version".into(),
                name: "the version".into(),
                gathers: "the server's version".into(),
                why: "what the server is".into(),
            }]
        }
        fn limits(&self, _: usize) -> Vec<String> {
            Vec::new()
        }
    }

    fn accounts_file() -> String {
        env("SF_TEST_ACCOUNTS")
    }

    fn store_port() -> u16 {
        env("SF_TEST_PORT").parse().expect("SF_TEST_PORT")
    }

    #[tokio::test]
    #[ignore = "needs a store in a container: python3 tools/app/app_proofs.py runs it"]
    async fn the_cli_and_the_server_read_through_the_same_core_function() {
        // the command's own import, as main runs it: through Cortex::read_source, which the server's reads run as its
        // two halves (Cortex::claim_read, then Cortex::run_read; crates/server). Only that path writes a source read
        // and its steps, so finding them proves the command took it.
        let name = format!("harness_{}", Uuid::now_v7().simple());
        let registry = Registry::new().with(Box::new(Test::default()));
        let request = harness_request(name.clone(), None, "mysql://harness@127.0.0.1:1".into(), None, false, 1);
        let passed = import(
            &registry,
            "mysql",
            &request,
            env("SF_TEST_HOST"),
            store_port(),
            &accounts_file(),
        )
        .await
        .expect("the import");
        assert!(passed);
        let accounts = Accounts::read(Path::new(&accounts_file())).expect("the accounts file");
        let store = Store::new(Endpoint::new(env("SF_TEST_HOST"), store_port()), accounts);
        let recorded = store
            .read(&Account::Reader, async |tx| {
                Ok(tx
                    .query_one(
                        "SELECT r.outcome, r.account, r.connection IS NULL, \
                         (SELECT string_agg(s.step || ':' || s.state, ',') FROM cortex.source_read_steps s WHERE s.read = r.id) \
                         FROM cortex.source_reads r JOIN cortex.designs d ON d.id = r.design WHERE d.name = $1",
                        &[&name],
                    )
                    .await
                    .map(|r| {
                        (
                            r.get::<_, String>(0),
                            r.get::<_, String>(1),
                            r.get::<_, bool>(2),
                            r.get::<_, Option<String>>(3),
                        )
                    })?)
            })
            .await
            .expect("the command's read, recorded as the app's are");
        assert_eq!(
            recorded,
            (
                "stored".to_string(),
                "harness@%".to_string(),
                true,
                Some("version:done".to_string())
            )
        );
    }

    #[tokio::test]
    #[ignore = "needs a store in a container: python3 tools/app/app_proofs.py runs it"]
    async fn the_cli_s_source_is_handed_to_its_engine_whole_and_its_password_read_from_the_variable_it_names() {
        // the address as typed, its user percent-encoded, which only the engine parses; the password named by a
        // variable every test process has (setting one would take unsafe code, which the workspace forbids)
        let address = "mysql://h%40rness@127.0.0.1:1".to_string();
        let name = format!("handed_{}", Uuid::now_v7().simple());
        let engine = Test::default();
        let request = harness_request(name, None, address.clone(), Some("HOME".into()), true, 3);
        let accounts = Accounts::read(Path::new(&accounts_file())).expect("the accounts file");
        let cortex = Cortex::new(Store::new(Endpoint::new(env("SF_TEST_HOST"), store_port()), accounts));
        cortex.read_source(&engine, &request, &Printed).await.expect("the read");
        let handed = engine.handed.lock().expect("the lock").clone();
        assert_eq!(
            handed,
            Some((
                Location::Address {
                    address,
                    password: Some(Kept::Env { name: "HOME".into() }),
                    tls: true,
                },
                Some(env("HOME"))
            ))
        );
        assert_eq!(request.source.connections, 3);
    }
}
