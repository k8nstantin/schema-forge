//! `schema-forge`, the one binary. `check` signs in to `schema_forge` as every account in the accounts file and
//! compares every object of the store with the schema the binary was built from (decision schema-dump); `import`
//! reads a live server into a new design as one import turn; `write` prints a design's SQL. `import` and `write`
//! first compare the store the same way and do nothing on a store that differs.

use std::path::PathBuf;
use std::process::ExitCode;
use std::time::Duration;

use anyhow::{Context, anyhow};
use clap::{Parser, Subcommand};
use schema_forge_core::{Cortex, NewDesign, Turn, TurnKind};
use schema_forge_engine::{
    Engine, EnvironmentSecrets, ImportReport, Kept, Location, NoProgress, ReadScope, Registry, Source,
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
    /// Reads a live server into a new design, as one import turn: the server's version first, then everything it holds.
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
    /// Serves the canvas: a design drawn in the browser, live as turns land (task SF-158). Prints the address to open,
    /// with this launch's token in it; compares the store with this binary's schema first and refuses a store that
    /// differs.
    Serve {
        /// Where the server listens: 127.0.0.1 unless told otherwise (decision local-origin).
        #[arg(long, default_value = "127.0.0.1")]
        host: String,
        /// The port it listens on; 0 takes any free one.
        #[arg(long, default_value_t = 7410)]
        port: u16,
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
                ImportRequest {
                    name: design,
                    flavor,
                    // the address as given, which only the engine parses; its password read from the variable named,
                    // by the engine, when it opens the connection
                    source: Source {
                        location: Location::Address {
                            address: source,
                            password: password_env.map(|name| Kept::Env { name }),
                            tls,
                        },
                        secrets: std::sync::Arc::new(EnvironmentSecrets),
                        connections: connections.max(1),
                    },
                    pause: Duration::from_millis(500),
                },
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
            store_host,
            store_port,
            accounts_file,
        } => serve(&host, port, store_host, store_port, &accounts_file).await,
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

/// What `import` is asked for.
struct ImportRequest {
    /// The name of the design to make.
    name: String,
    /// The flavor, when the caller gives one; the server's own otherwise.
    flavor: Option<String>,
    /// The server.
    source: Source,
    /// How long to wait before a commit that failed is tried again.
    pause: Duration,
}

/// What an import made.
struct Imported {
    design: String,
    turn: i32,
    report: ImportReport,
}

async fn import(
    registry: &Registry,
    engine: &str,
    request: ImportRequest,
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
    let done = run_import(&cortex, engine, &request).await?;
    let r = &done.report;
    println!(
        "pass  imported {} ({}) as design {}: {} objects, {} rows, {} statements, read {:.2} s, stored {:.2} s, turn {}",
        r.version,
        r.flavor,
        done.design,
        r.objects,
        r.rows,
        r.statements,
        r.read.as_secs_f64(),
        r.stored.as_secs_f64(),
        done.turn
    );
    Ok(true)
}

/// The import: the server's version first (a version the cortex does not declare is refused before a design exists),
/// a design with it, an import turn as the app, the import, the commit.
///
/// When the import fails, the turn, which holds no operation (the import is one transaction), is rejected, so the design
/// is never left held. When it succeeds and its commit fails (a lost connection), the turn holds the import's operation
/// and cannot be rejected: the commit is tried again, twice, after a short pause, and if it still fails the design this
/// command made is deleted, so it is never left held either.
async fn run_import(cortex: &Cortex, engine: &dyn Engine, request: &ImportRequest) -> anyhow::Result<Imported> {
    let probe = engine.probe(cortex.store(), &request.source).await?;
    let design = cortex
        .create_design(&NewDesign {
            name: request.name.clone(),
            engine: engine.id().to_string(),
            version: probe.version.clone(),
            flavor: request.flavor.clone().unwrap_or(probe.flavor),
            comment: None,
        })
        .await?;
    let turn = cortex
        .open_turn(
            &Account::Service,
            design.id,
            design.main,
            TurnKind::Import,
            "schema-forge",
            None,
        )
        .await?;
    // the import is one long operation: its turn's lease is pushed forward while it runs (decision turn-lease)
    let report = match cortex
        .holding(
            &turn,
            engine.import(
                cortex.store(),
                &request.source,
                &ReadScope::everything(),
                &NoProgress,
                design.id.0,
                turn.id.0,
            ),
        )
        .await
    {
        Ok(report) => report,
        Err(e) => {
            return Err(match cortex.reject(&Account::Service, &turn).await {
                Ok(()) => anyhow!(e).context(format!(
                    "the import of design {} failed; its turn is rejected",
                    request.name
                )),
                Err(r) => anyhow!(
                    "{e}; and the turn {} of design {} could not be rejected: {r}",
                    turn.id,
                    request.name
                ),
            });
        }
    };
    let summary = format!("imported {} from {}", report.version, engine.id());
    match commit(cortex, &turn, &summary, request.pause).await {
        Ok(seq) => Ok(Imported {
            design: request.name.clone(),
            turn: seq,
            report,
        }),
        Err(e) => Err(match cortex.delete_design(design.id).await {
            Ok(()) => anyhow!(e).context(format!(
                "the import of design {} was read and stored but its turn would not commit; the design is removed",
                request.name
            )),
            Err(d) => anyhow!(
                "{e}; and design {} (turn {}) could not be removed: {d}",
                request.name,
                turn.id
            ),
        }),
    }
}

/// Commits the turn, trying again twice after a short pause.
async fn commit(cortex: &Cortex, turn: &Turn, summary: &str, pause: Duration) -> anyhow::Result<i32> {
    let mut attempt = 0;
    loop {
        match cortex.commit(&Account::Service, turn, Some(summary)).await {
            Ok(seq) => return Ok(seq),
            Err(e) if attempt < 2 => {
                attempt += 1;
                eprintln!("note  the commit failed ({e}); trying again ({attempt} of 2)");
                tokio::time::sleep(pause).await;
            }
            Err(e) => return Err(anyhow!(e)).context("the commit failed three times"),
        }
    }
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

/// Serves the canvas until the process ends, once the store is the schema this binary was built from.
async fn serve(
    host: &str,
    port: u16,
    store_host: String,
    store_port: u16,
    accounts_file: &str,
) -> anyhow::Result<bool> {
    let store = store(store_host, store_port, accounts_file)?;
    in_sync(&store, &Account::Service).await?;
    schema_forge_server::serve(Cortex::new(store), registry(), host, port)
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
    use std::time::Duration;

    use async_trait::async_trait;
    use schema_forge_engine::{BodyLink, EngineError, Fidelity, Mapped, Probe};
    use uuid::Uuid;

    use super::*;

    fn env(name: &str) -> String {
        std::env::var(name).unwrap_or_else(|_| panic!("{name} is not set: run python3 tools/app/app_proofs.py"))
    }

    fn cortex() -> Cortex {
        let accounts = Accounts::read(Path::new(&env("SF_TEST_ACCOUNTS"))).expect("the accounts file");
        Cortex::new(Store::new(
            Endpoint::new(env("SF_TEST_HOST"), env("SF_TEST_PORT").parse().expect("SF_TEST_PORT")),
            accounts,
        ))
    }

    /// What a test engine's import does.
    enum Imports {
        /// It fails before storing anything.
        Fails,
        /// It succeeds, but ends the turn itself (as `Cortex::commit` does), so the command's own commit finds none open.
        EndsTheTurn,
    }

    /// An engine of the test's own. A design needs an engine the cortex declares, and the cortex declares one.
    struct Test(Imports);

    #[async_trait]
    impl Engine for Test {
        fn id(&self) -> &'static str {
            "mysql"
        }
        fn namespace(&self) -> &'static str {
            "engine_mysql"
        }
        async fn probe(&self, _: &Store, _: &Source) -> Result<Probe, EngineError> {
            Ok(Probe {
                version: "8.0".into(),
                flavor: "mysql".into(),
                identity: None,
                account: "nobody@%".into(),
            })
        }
        async fn import(
            &self,
            store: &Store,
            _: &Source,
            _: &ReadScope,
            _: &dyn schema_forge_engine::ReadProgress,
            _: Uuid,
            turn: Uuid,
        ) -> Result<ImportReport, EngineError> {
            match self.0 {
                Imports::Fails => Err(EngineError::Source("the server went away".into())),
                Imports::EndsTheTurn => {
                    store
                        .write(&Account::Service, async move |tx| {
                            tx.execute(
                                "UPDATE cortex.turns SET state = 'committed', ended_at = now() WHERE id = $1 AND state = 'open'",
                                &[&turn],
                            )
                            .await?;
                            Ok(())
                        })
                        .await?;
                    Ok(report())
                }
            }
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
    }

    fn report() -> ImportReport {
        ImportReport {
            version: "8.0.46".into(),
            flavor: "mysql".into(),
            objects: 0,
            rows: 0,
            statements: 2,
            read: Duration::ZERO,
            stored: Duration::ZERO,
        }
    }

    fn request(name: &str) -> ImportRequest {
        ImportRequest {
            name: name.into(),
            flavor: None,
            source: Source {
                location: Location::Address {
                    address: "mysql://nobody@127.0.0.1:1".into(),
                    password: None,
                    tls: false,
                },
                secrets: std::sync::Arc::new(EnvironmentSecrets),
                connections: 1,
            },
            pause: Duration::from_millis(10),
        }
    }

    /// The design of a name: its id, and its turns' states.
    async fn design_of(cortex: &Cortex, name: &str) -> Option<(Uuid, Vec<String>)> {
        let name = name.to_string();
        cortex
            .store()
            .read(&Account::Reader, async |tx| {
                let Some(row) = tx
                    .query_opt("SELECT id FROM cortex.designs WHERE name = $1", &[&name])
                    .await?
                else {
                    return Ok(None);
                };
                let id: Uuid = row.get(0);
                let states = tx
                    .query(
                        "SELECT state FROM cortex.turns WHERE design = $1 ORDER BY started_at",
                        &[&id],
                    )
                    .await?
                    .iter()
                    .map(|r| r.get::<_, String>(0))
                    .collect();
                Ok(Some((id, states)))
            })
            .await
            .expect("a design's turns")
    }

    #[tokio::test]
    #[ignore = "needs a store in a container: python3 tools/app/app_proofs.py runs it"]
    async fn a_failed_import_leaves_its_turn_rejected_and_the_design_free_for_the_next_turn() {
        let cortex = cortex();
        let engine = Test(Imports::Fails);
        let name = format!("failed_{}", Uuid::now_v7().simple());
        let failed = run_import(&cortex, &engine, &request(&name)).await;
        let message = format!("{:#}", failed.err().expect("the import failed"));
        assert!(message.contains("the server went away"), "{message}");
        let (id, states) = design_of(&cortex, &name).await.expect("the design is kept");
        assert_eq!(states, ["rejected"]);
        // free: a person's turn opens on it at once
        let main = cortex
            .store()
            .read(&Account::Reader, async |tx| {
                Ok(tx
                    .query_one("SELECT id FROM cortex.branches WHERE design = $1", &[&id])
                    .await?
                    .get::<_, Uuid>(0))
            })
            .await
            .expect("its branch");
        cortex
            .open_turn(
                &Account::Service,
                schema_forge_core::DesignId(id),
                schema_forge_core::BranchId(main),
                TurnKind::Edit,
                "test",
                None,
            )
            .await
            .expect("the design is free for the next turn");
    }

    #[tokio::test]
    #[ignore = "needs a store in a container: python3 tools/app/app_proofs.py runs it"]
    async fn when_the_commit_of_a_successful_import_fails_the_design_the_command_made_is_removed() {
        let cortex = cortex();
        // an engine whose import ends the turn itself, so the command's own commit finds no open turn
        let engine = Test(Imports::EndsTheTurn);
        let name = format!("ended_{}", Uuid::now_v7().simple());
        let failed = run_import(&cortex, &engine, &request(&name)).await;
        let message = format!("{:#}", failed.err().expect("the commit failed"));
        assert!(message.contains("the design is removed"), "{message}");
        assert!(
            design_of(&cortex, &name).await.is_none(),
            "the design the command made is kept"
        );
    }
}
