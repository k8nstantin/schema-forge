//! `schema-forge serve`: the canvas's server (task SF-158, step 5). It reads as `cortex_service`, whose read is broad
//! (every design, the cortex, every plugin's tables, the log), holds each open design in memory and answers every
//! screen from it (decision work-from-memory), and follows the bell to keep them current. Its one write is a change a
//! person makes on the canvas, as a turn: opened and committed as `cortex_service`, written as `ui_service`, whose
//! write is `ui`'s rows alone. It never names an engine: an engine's SQL comes through the `Engine` trait.

mod api_routes;
mod canvas_changes;
mod canvas_files;
mod design_links;
mod design_rows;
mod held_designs;
mod request_guard;

use std::sync::Arc;
use std::time::Duration;

use axum::Router;
use axum::routing::{get, post};
use schema_forge_core::Cortex;
use schema_forge_engine::Registry;
use schema_forge_store::{Account, Bell, BellOptions, Ring as BellRing};
use tokio::net::TcpListener;
use tokio::sync::broadcast;

pub use api_routes::{ApiDoc, Changes, Committed, ObjectSql, Refusal, Ring};
pub use canvas_changes::CanvasChange;
pub use canvas_files::NOT_BUILT;
pub use design_links::{LinkRow, Links};
pub use design_rows::{Change, ChangeAction, DesignRow, DesignSummary, DesignView};
pub use request_guard::{PROTOCOL_PREFIX, TOKEN_HEADER};
/// The OpenAPI crate the description is made with, for `schema-forge openapi`.
pub use utoipa;

/// The server: the cortex it reads and writes through, the engines it holds, the designs in memory, this launch's
/// token, the origins it answers, and the rings it passes to every open websocket.
pub struct Server {
    cortex: Cortex,
    registry: Registry,
    designs: held_designs::HeldDesigns,
    token: String,
    origins: Vec<String>,
    rings: broadcast::Sender<Ring>,
    writer: canvas_changes::Writer,
    /// Held while a design's links are worked out, so one is worked out at a time.
    link_builds: tokio::sync::Mutex<()>,
    /// Where the links are read and written, as `insight_service`.
    link_store: design_links::LinkStore,
}

/// A token for one launch: 244 random bits, from the system's secure source.
#[must_use]
pub fn new_token() -> String {
    format!("{}{}", uuid::Uuid::new_v4().simple(), uuid::Uuid::new_v4().simple())
}

impl Server {
    /// A server over a cortex and the engines it holds, answering the pages served at `host:port`, with this
    /// launch's token.
    #[must_use]
    pub fn new(cortex: Cortex, registry: Registry, host: &str, port: u16, token: String) -> Arc<Server> {
        let mut origins = vec![format!("http://{host}:{port}")];
        if host == "127.0.0.1" || host == "localhost" {
            origins.push(format!("http://127.0.0.1:{port}"));
            origins.push(format!("http://localhost:{port}"));
        }
        origins.dedup();
        let (rings, _) = broadcast::channel(1024);
        let writer =
            canvas_changes::Writer::start(cortex.store().endpoint().clone(), cortex.store().accounts().clone());
        let link_store =
            design_links::LinkStore::start(cortex.store().endpoint().clone(), cortex.store().accounts().clone());
        Arc::new(Server {
            cortex,
            registry,
            designs: held_designs::HeldDesigns::default(),
            token,
            origins,
            rings,
            writer,
            link_builds: tokio::sync::Mutex::new(()),
            link_store,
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
            .route("/api/bell", get(api_routes::bell))
            .route("/api/openapi.json", get(api_routes::openapi))
            .fallback(canvas_files::serve)
            .layer(axum::middleware::from_fn_with_state(self.clone(), request_guard::guard))
            .with_state(self.clone())
    }

    /// The bell's rings, which every open websocket is sent once the design they name is current in memory.
    #[must_use]
    pub fn rings(&self) -> broadcast::Receiver<Ring> {
        self.rings.subscribe()
    }

    /// Follows the bell for as long as the server runs: each committed turn brings its held design current, then is
    /// passed to every websocket; the bell coming back after a break reads every held design again. A bell that will
    /// not connect is tried again, a little later each time.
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
                                let _ = self.rings.send(Ring { design, seq });
                            }
                            BellRing::Deleted { design } => {
                                // let go at once; the websockets are told when their ring becomes a tagged enum
                                // (task SF-88, step 5)
                                self.designs.let_go(design).await;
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

/// Serves until the process ends: binds `host:port`, prints the canvas's address with this launch's token in its
/// fragment, follows the bell, and answers.
pub async fn serve(cortex: Cortex, registry: Registry, host: &str, port: u16) -> std::io::Result<()> {
    let listener = TcpListener::bind((host, port)).await?;
    let port = listener.local_addr()?.port();
    let token = new_token();
    let server = Server::new(cortex, registry, host, port, token.clone());
    println!("schema-forge serve: open http://{host}:{port}/#token={token}");
    tokio::spawn(server.clone().follow_bell());
    axum::serve(listener, server.router()).await
}
