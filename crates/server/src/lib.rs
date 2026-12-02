//! `schema-forge serve`: the app's server (tasks SF-158 and SF-88, step 5). It reads as `cortex_service`, whose read is
//! broad (every design, the cortex, every plugin's tables, the log), holds each open design in memory and answers every
//! screen from it (decision work-from-memory), and follows the bell to keep them current. It writes a change a person
//! makes on the canvas, as a turn (opened and committed as `cortex_service`, written as `ui_service`); a connection,
//! through its engine; a connection's secret, into the keychain; and a read from a connection, through the one import
//! path (crates/core/src/source_read.rs). It never names an engine: what an engine knows comes through the `Engine`
//! trait and its live part.

mod api_routes;
mod canvas_changes;
mod canvas_files;
mod connection_routes;
mod design_links;
mod design_rows;
mod held_designs;
mod json_body;
mod keychain_secrets;
mod live_types;
mod read_routes;
mod request_guard;
mod store_thread;

use std::sync::Arc;
use std::time::Duration;

use axum::Router;
use axum::routing::{get, post, put};
use schema_forge_core::Cortex;
use schema_forge_engine::Registry;
use schema_forge_store::{Account, Bell, BellOptions, Ring as BellRing};
use tokio::net::TcpListener;
use tokio::sync::broadcast;

pub use api_routes::{ApiDoc, Changes, Committed, ObjectSql, Refusal, Ring};
pub use canvas_changes::CanvasChange;
pub use canvas_files::NOT_BUILT;
pub use connection_routes::{
    ConnectionLastTest, ConnectionSaved, ConnectionSummary, ConnectionTest, EngineSummary, NewConnection, Secret,
    SecretKept,
};
pub use design_links::{LinkRow, Links};
pub use design_rows::{Change, ChangeAction, DesignConnection, DesignLastRead, DesignRow, DesignSummary, DesignView};
pub use keychain_secrets::{SERVICE as KEYCHAIN_SERVICE, account as keychain_account};
pub use live_types::{
    ConnectionFieldView, FieldChoice, FieldKindView, FieldValueView, InventoryObjectView, InventoryView, KeyedValue,
    KindView, NeedView, ShownWhen, TestStepView,
};
pub use read_routes::{NewRead, ReadCount, ReadObject, ReadStarted, ReadStepView, ReadView};
/// The OpenAPI crate the description is made with, for `schema-forge openapi`.
pub use utoipa;

/// The server: the cortex it reads and writes through, the engines it holds, the designs in memory, the authorities and
/// origins it answers, the rings it passes to every open websocket, and the threads its store's writes run on.
pub struct Server {
    cortex: Cortex,
    registry: Registry,
    designs: held_designs::HeldDesigns,
    /// The Hosts it answers: the address it listens on with its port, and 127.0.0.1 and localhost with it when that is
    /// a loopback address.
    authorities: Vec<String>,
    /// Its own pages' origins, one for each authority.
    origins: Vec<String>,
    rings: broadcast::Sender<Ring>,
    writer: canvas_changes::Writer,
    /// Held while a design's links are worked out, so one is worked out at a time.
    link_builds: tokio::sync::Mutex<()>,
    /// Where the links are read and written, as `insight_service`.
    link_store: design_links::LinkStore,
    /// Where the connections' writes and every read run.
    thread: store_thread::StoreThread,
    /// Every read this server has run.
    reads: read_routes::Reads,
}

impl Server {
    /// A server over a cortex and the engines it holds, answering the pages served at `host:port`.
    #[must_use]
    pub fn new(cortex: Cortex, registry: Registry, host: &str, port: u16) -> Arc<Server> {
        let mut authorities = vec![format!("{host}:{port}")];
        if host == "127.0.0.1" || host == "localhost" {
            authorities.push(format!("127.0.0.1:{port}"));
            authorities.push(format!("localhost:{port}"));
        }
        authorities.dedup();
        let origins = authorities.iter().map(|a| format!("http://{a}")).collect();
        let (rings, _) = broadcast::channel(1024);
        let (endpoint, accounts) = (cortex.store().endpoint().clone(), cortex.store().accounts().clone());
        let writer = canvas_changes::Writer::start(endpoint.clone(), accounts.clone());
        let link_store = design_links::LinkStore::start(endpoint.clone(), accounts.clone());
        let thread = store_thread::StoreThread::start(endpoint, accounts, cortex.lease());
        Arc::new(Server {
            cortex,
            registry,
            designs: held_designs::HeldDesigns::default(),
            authorities,
            origins,
            rings,
            writer,
            link_builds: tokio::sync::Mutex::new(()),
            link_store,
            thread,
            reads: read_routes::Reads::default(),
        })
    }

    /// Every route, behind the guard, and the canvas's files.
    pub fn router(self: &Arc<Server>) -> Router {
        Router::new()
            .route("/api/designs", get(api_routes::designs))
            .route("/api/designs/{design}", get(api_routes::design))
            .route("/api/designs/{design}/changes", get(api_routes::changes))
            .route("/api/designs/{design}/shape", get(api_routes::shape))
            .route(
                "/api/designs/{design}/objects/{object}/sql",
                get(api_routes::object_sql),
            )
            .route("/api/designs/{design}/links", get(api_routes::links))
            .route("/api/designs/{design}/impact/{object}", get(api_routes::impact))
            .route("/api/designs/{design}/canvas", post(api_routes::canvas_change))
            .route("/api/engines", get(connection_routes::engines))
            .route(
                "/api/connections",
                get(connection_routes::connections).post(connection_routes::add_connection),
            )
            .route(
                "/api/connections/{connection}",
                put(connection_routes::change_connection).delete(connection_routes::remove_connection),
            )
            .route(
                "/api/connections/{connection}/secrets/{secret}",
                put(connection_routes::keep_secret),
            )
            .route(
                "/api/connections/{connection}/test",
                post(connection_routes::test_connection),
            )
            .route(
                "/api/connections/{connection}/inventory",
                get(connection_routes::inventory),
            )
            .route("/api/reads", post(read_routes::start_read))
            .route("/api/reads/{read}", get(read_routes::read_view))
            .route("/api/bell", get(api_routes::bell))
            .route("/api/openapi.json", get(api_routes::openapi))
            .fallback(canvas_files::serve)
            .layer(axum::middleware::from_fn_with_state(self.clone(), request_guard::guard))
            .with_state(self.clone())
    }

    /// The bell's rings, which every open websocket is sent.
    #[must_use]
    pub fn rings(&self) -> broadcast::Receiver<Ring> {
        self.rings.subscribe()
    }

    /// Whether a design is held in memory.
    pub async fn holds_design(&self, design: uuid::Uuid) -> bool {
        self.designs.holds(design).await
    }

    /// Ends every read whose process died (crates/core source_read.rs), as serve does before it answers; how many.
    pub async fn end_dead_reads(self: &Arc<Server>) -> Result<usize, String> {
        self.thread
            .run(|cortex, answer| {
                Box::pin(async move {
                    let _ = answer.send(
                        cortex
                            .end_dead_reads("schema-forge serve")
                            .await
                            .map_err(|e| e.to_string()),
                    );
                })
            })
            .await?
    }

    /// Follows the bell for as long as the server runs: each committed turn brings its held design current, then is
    /// passed to every websocket; a design deleted is let go and every websocket told; the bell coming back after a
    /// break reads every held design again. A bell that will not connect is tried again, a little later each time.
    pub async fn follow_bell(self: Arc<Server>) {
        let store = self.cortex.store();
        let mut pause = Duration::from_millis(200);
        loop {
            match Bell::listen(
                store.endpoint(),
                store.accounts(),
                &Account::Service,
                BellOptions::default(),
            )
            .await
            {
                Ok(mut bell) => {
                    pause = Duration::from_millis(200);
                    while let Some(ring) = bell.next().await {
                        match ring {
                            BellRing::Committed { design, seq } => {
                                if let Err(e) = self.designs.rang(store, design, seq).await {
                                    tracing::warn!(%design, seq, error = %e, "a held design could not follow a turn");
                                }
                                let _ = self.rings.send(Ring::Committed { design, seq });
                            }
                            BellRing::Deleted { design } => {
                                self.designs.let_go(design).await;
                                let _ = self.rings.send(Ring::Deleted { design });
                            }
                            BellRing::Reconnected => {
                                if let Err(e) = self.designs.reload_all(store).await {
                                    tracing::warn!(error = %e, "the held designs could not be read again");
                                }
                            }
                        }
                    }
                }
                Err(e) => tracing::warn!(error = %e, "the bell would not connect; trying again"),
            }
            tokio::time::sleep(pause).await;
            pause = (pause * 2).min(Duration::from_secs(5));
        }
    }
}

/// Opens the address in the browser by the operating system's opener; a failure is said, never fatal.
fn open_in_browser(address: &str) {
    let opener = if cfg!(target_os = "macos") {
        ("open", vec![address])
    } else if cfg!(target_os = "windows") {
        ("explorer", vec![address])
    } else {
        ("xdg-open", vec![address])
    };
    if let Err(e) = std::process::Command::new(opener.0).args(&opener.1).spawn() {
        println!("note  the browser could not be opened ({e}): open {address} yourself");
    }
}

/// Serves until the process ends: binds `host:port`, sets up the keychain, ends the reads whose process died, prints the
/// address and opens it in the browser (unless `open` is false), follows the bell, and answers.
pub async fn serve(cortex: Cortex, registry: Registry, host: &str, port: u16, open: bool) -> std::io::Result<()> {
    let listener = TcpListener::bind((host, port)).await?;
    let port = listener.local_addr()?.port();
    // the platform's keychain as keyring-core's store, set up once (keyring's v1); without one, a secret kept in an
    // environment variable still works, and the Connections page says what the keychain said
    if let Err(e) = keyring::v1::Entry::store_status() {
        println!("note  the keychain cannot be used here ({e}): a secret kept in an environment variable still works");
    }
    let server = Server::new(cortex, registry, host, port);
    match server.end_dead_reads().await {
        Ok(0) => {}
        Ok(n) => println!("note  {n} reads whose process had stopped were ended"),
        Err(e) => println!("note  the reads whose process stopped could not be ended: {e}"),
    }
    let address = format!("http://{host}:{port}/");
    println!("schema-forge serve: open {address}");
    if open {
        open_in_browser(&address);
    }
    tokio::spawn(server.clone().follow_bell());
    axum::serve(listener, server.router()).await
}
