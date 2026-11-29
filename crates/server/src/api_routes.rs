//! The routes the canvas draws from, each described in `GET /api/openapi.json` (rule no-untyped), and its one write.
//! Every answer about a design comes from memory (crates/server/src/held_designs.rs); the store is read only to load
//! a design the first time, to follow the log, and to write a design's SQL once per turn.

use std::sync::Arc;

use axum::Json;
use axum::extract::ws::{Message, WebSocket, WebSocketUpgrade};
use axum::extract::{Path, Query, State};
use axum::http::StatusCode;
use axum::response::{IntoResponse, Response};
use schema_forge_core::Shape;
use serde::{Deserialize, Serialize};
use tokio::sync::broadcast;
use utoipa::{IntoParams, OpenApi, ToSchema};
use uuid::Uuid;

use crate::Server;
use crate::canvas_changes::CanvasChange;
use crate::design_rows::{Change, DesignSummary, DesignView};
use crate::held_designs::Since;
use crate::request_guard::PROTOCOL_PREFIX;

/// A committed turn, as the bell rings it.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize, ToSchema)]
pub struct Ring {
    /// The design.
    pub design: Uuid,
    /// The turn's number in the design's commit order.
    pub seq: i32,
}

/// The changes after a number, or a gap.
#[derive(Clone, Debug, PartialEq, Serialize, ToSchema)]
#[serde(tag = "answer", rename_all = "snake_case")]
pub enum Changes {
    /// Every row changed after the number asked, in commit order, and the number they reach.
    Changes {
        /// The newest turn's number.
        seq: i32,
        /// The rows changed.
        changes: Vec<Change>,
    },
    /// The number asked is older than the server holds: read the design again.
    Gap {
        /// The newest turn's number.
        seq: i32,
    },
}

/// One object's SQL.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, ToSchema)]
pub struct ObjectSql {
    /// Its statements, as the whole design's SQL gives them.
    pub sql: String,
}

/// A canvas change made: the turn's number.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, ToSchema)]
pub struct Committed {
    /// The turn's number.
    pub seq: i32,
}

/// Why a request was refused.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, ToSchema)]
pub struct Refusal {
    /// What went wrong, as the store or the cortex said it.
    pub error: String,
}

/// The number the canvas holds.
#[derive(Debug, Deserialize, IntoParams)]
pub struct After {
    /// The newest turn's number the canvas holds.
    pub after: i32,
}

/// A refusal with its status.
pub(crate) struct ApiError(StatusCode, String);

impl IntoResponse for ApiError {
    fn into_response(self) -> Response {
        (self.0, Json(Refusal { error: self.1 })).into_response()
    }
}

impl<E: std::fmt::Display> From<E> for ApiError {
    fn from(e: E) -> ApiError {
        ApiError(StatusCode::INTERNAL_SERVER_ERROR, e.to_string())
    }
}

fn no_design(design: Uuid) -> ApiError {
    ApiError(StatusCode::NOT_FOUND, format!("no design {design}"))
}

/// The OpenAPI description of every route.
#[derive(OpenApi)]
#[openapi(
    info(
        title = "SchemaForge",
        description = "schema-forge serve: the canvas's server (task SF-158, step 5)"
    ),
    paths(designs, design, changes, shape, object_sql, canvas_change, bell),
    components(schemas(Ring))
)]
pub struct ApiDoc;

/// Every design.
#[utoipa::path(get, path = "/api/designs", responses((status = 200, body = Vec<DesignSummary>)))]
pub(crate) async fn designs(State(s): State<Arc<Server>>) -> Result<Json<Vec<DesignSummary>>, ApiError> {
    Ok(Json(crate::held_designs::list(s.cortex.store()).await?))
}

/// A design whole: its summary and every row the canvas draws.
#[utoipa::path(get, path = "/api/designs/{design}", params(("design" = Uuid, Path, description = "the design")),
    responses((status = 200, body = DesignView), (status = 404, body = Refusal)))]
pub(crate) async fn design(
    State(s): State<Arc<Server>>,
    Path(design): Path<Uuid>,
) -> Result<Json<DesignView>, ApiError> {
    let held = s
        .designs
        .get(s.cortex.store(), design)
        .await?
        .ok_or_else(|| no_design(design))?;
    let view = held.read().await.view.clone();
    Ok(Json(view))
}

/// Every row changed by the committed turns after a number, in commit order, or a gap.
#[utoipa::path(get, path = "/api/designs/{design}/changes", params(("design" = Uuid, Path, description = "the design"), After),
    responses((status = 200, body = Changes), (status = 404, body = Refusal)))]
pub(crate) async fn changes(
    State(s): State<Arc<Server>>,
    Path(design): Path<Uuid>,
    Query(after): Query<After>,
) -> Result<Json<Changes>, ApiError> {
    let held = s
        .designs
        .get(s.cortex.store(), design)
        .await?
        .ok_or_else(|| no_design(design))?;
    let answer = match held.read().await.since(after.after) {
        Since::Changes(seq, changes) => Changes::Changes { seq, changes },
        Since::Gap(seq) => Changes::Gap { seq },
    };
    Ok(Json(answer))
}

/// What the perspectives group and draw (task SF-158, step 3).
#[utoipa::path(get, path = "/api/designs/{design}/shape", params(("design" = Uuid, Path, description = "the design")),
    responses((status = 200, body = Shape), (status = 404, body = Refusal)))]
pub(crate) async fn shape(State(s): State<Arc<Server>>, Path(design): Path<Uuid>) -> Result<Json<Shape>, ApiError> {
    let held = s
        .designs
        .get(s.cortex.store(), design)
        .await?
        .ok_or_else(|| no_design(design))?;
    let shape = held.write().await.shape();
    Ok(Json((*shape).clone()))
}

/// One object's SQL, as the whole design's SQL gives it (task SF-158, step 4); written once per turn and kept.
#[utoipa::path(get, path = "/api/designs/{design}/objects/{object}/sql",
    params(("design" = Uuid, Path, description = "the design"), ("object" = Uuid, Path, description = "the object")),
    responses((status = 200, body = ObjectSql), (status = 404, body = Refusal)))]
pub(crate) async fn object_sql(
    State(s): State<Arc<Server>>,
    Path((design, object)): Path<(Uuid, Uuid)>,
) -> Result<Json<ObjectSql>, ApiError> {
    let held = s
        .designs
        .get(s.cortex.store(), design)
        .await?
        .ok_or_else(|| no_design(design))?;
    let (seq, engine, cached) = {
        let h = held.read().await;
        let seq = h.view.summary.seq;
        let cached = h.sql.as_ref().filter(|(at, _)| *at == seq).map(|(_, sql)| sql.clone());
        (seq, h.view.summary.engine.clone(), cached)
    };
    let all = match cached {
        Some(all) => all,
        None => {
            let writer = s.registry.get(&engine).ok_or_else(|| {
                ApiError(
                    StatusCode::NOT_IMPLEMENTED,
                    format!("this binary holds no engine {engine}"),
                )
            })?;
            let all = Arc::new(writer.write_objects(s.cortex.store(), design).await?);
            let mut h = held.write().await;
            if h.view.summary.seq == seq {
                h.sql = Some((seq, all.clone()));
            }
            all
        }
    };
    let sql = all.get(&object).cloned().ok_or_else(|| {
        ApiError(
            StatusCode::NOT_FOUND,
            format!("no SQL for object {object} of design {design}"),
        )
    })?;
    Ok(Json(ObjectSql { sql }))
}

/// The canvas's one write: a change a person made, as one turn of kind edit; answers the turn's number.
#[utoipa::path(post, path = "/api/designs/{design}/canvas", params(("design" = Uuid, Path, description = "the design")),
    request_body = CanvasChange,
    responses((status = 200, body = Committed), (status = 404, body = Refusal), (status = 409, body = Refusal)))]
pub(crate) async fn canvas_change(
    State(s): State<Arc<Server>>,
    Path(design): Path<Uuid>,
    Json(change): Json<CanvasChange>,
) -> Result<Json<Committed>, ApiError> {
    let held = s
        .designs
        .get(s.cortex.store(), design)
        .await?
        .ok_or_else(|| no_design(design))?;
    let main = held.read().await.main;
    let seq = s
        .writer
        .make(design, main, change)
        .await
        .map_err(|e| ApiError(StatusCode::CONFLICT, e))?;
    Ok(Json(Committed { seq }))
}

/// Every committed turn as the bell rings it, as Ring messages; the token goes in the subprotocol
/// `schema-forge.<token>`.
#[utoipa::path(get, path = "/api/bell", responses((status = 101, description = "a websocket of Ring messages")))]
pub(crate) async fn bell(State(s): State<Arc<Server>>, ws: WebSocketUpgrade) -> Response {
    let protocol = format!("{PROTOCOL_PREFIX}{}", s.token);
    let rings = s.rings.subscribe();
    ws.protocols([protocol]).on_upgrade(move |socket| relay(socket, rings))
}

async fn relay(mut socket: WebSocket, mut rings: broadcast::Receiver<Ring>) {
    loop {
        match rings.recv().await {
            Ok(ring) => {
                let Ok(text) = serde_json::to_string(&ring) else {
                    continue;
                };
                if socket.send(Message::Text(text.into())).await.is_err() {
                    return;
                }
            }
            // a slow socket missed rings: the canvas asks for the changes after the number it holds anyway
            Err(broadcast::error::RecvError::Lagged(_)) => {}
            Err(broadcast::error::RecvError::Closed) => return,
        }
    }
}

/// The OpenAPI description.
pub(crate) async fn openapi() -> Response {
    match ApiDoc::openapi().to_pretty_json() {
        Ok(json) => ([(axum::http::header::CONTENT_TYPE, "application/json")], json).into_response(),
        Err(e) => ApiError::from(e).into_response(),
    }
}
