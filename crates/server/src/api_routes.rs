//! The routes the canvas draws from, each described in `GET /api/openapi.json` (rule no-untyped), and its one write.
//! Every answer about a design comes from memory (crates/server/src/held_designs.rs); the store is read only to load
//! a design the first time, to follow the log, and to write a design's SQL once per turn.

use std::sync::Arc;

use axum::Json;
use axum::extract::ws::{Message, WebSocket, WebSocketUpgrade};
use axum::extract::{Path, Query, State};
use axum::http::StatusCode;
use axum::response::{IntoResponse, Response};
use schema_forge_core::{Direction, Impact, Shape, WalkLink, WalkObject, walk};
use serde::{Deserialize, Serialize};
use tokio::sync::broadcast;
use utoipa::{IntoParams, OpenApi, ToSchema};
use uuid::Uuid;

use crate::Server;
use crate::canvas_changes::CanvasChange;
use crate::design_links::Links;
use crate::design_rows::{Change, DesignSummary, DesignView};
use crate::held_designs::Since;
use crate::read_routes::ReadStepView;

/// What the bell's websocket tells every open page.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize, ToSchema)]
#[serde(tag = "ring", rename_all = "snake_case")]
pub enum Ring {
    /// A turn committed: the design and the turn's number in its commit order.
    Committed {
        /// The design.
        design: Uuid,
        /// The turn's number.
        seq: i32,
    },
    /// A design deleted, by this server or another session: whatever shows it shows it no more.
    Deleted {
        /// The design.
        design: Uuid,
    },
    /// A step of a read, as it is now: rung when it starts, ends or fails, and as its statements are sent, at most ten
    /// times a second per read.
    Read {
        /// The read.
        read: Uuid,
        /// The engine's id for the step.
        step: String,
        /// The step now.
        state: Box<ReadStepView>,
    },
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
    /// What went wrong, as the store, the cortex or the engine said it; never a secret.
    pub error: String,
    /// The field of a connection's form it is about, when it is about one.
    pub field: Option<String>,
}

/// The number the canvas holds.
#[derive(Debug, Deserialize, IntoParams)]
pub struct After {
    /// The newest turn's number the canvas holds.
    pub after: i32,
}

/// A refusal with its status.
pub(crate) struct ApiError {
    status: StatusCode,
    error: String,
    field: Option<String>,
}

impl ApiError {
    /// A refusal in words.
    pub(crate) fn new(status: StatusCode, error: String) -> ApiError {
        ApiError {
            status,
            error,
            field: None,
        }
    }

    /// A refusal of one field of a connection's form.
    pub(crate) fn field(status: StatusCode, field: String, why: String) -> ApiError {
        ApiError {
            status,
            error: format!("{field}: {why}"),
            field: Some(field),
        }
    }
}

impl IntoResponse for ApiError {
    fn into_response(self) -> Response {
        (
            self.status,
            Json(Refusal {
                error: self.error,
                field: self.field,
            }),
        )
            .into_response()
    }
}

impl<E: std::fmt::Display> From<E> for ApiError {
    fn from(e: E) -> ApiError {
        ApiError::new(StatusCode::INTERNAL_SERVER_ERROR, e.to_string())
    }
}

fn no_design(design: Uuid) -> ApiError {
    ApiError::new(StatusCode::NOT_FOUND, format!("no design {design}"))
}

/// The OpenAPI description of every route.
#[derive(OpenApi)]
#[openapi(
    info(
        title = "SchemaForge",
        description = "schema-forge serve: the app's server (tasks SF-158, step 5, and SF-88, step 5)"
    ),
    paths(
        designs,
        design,
        changes,
        shape,
        object_sql,
        links,
        impact,
        canvas_change,
        bell,
        crate::connection_routes::engines,
        crate::connection_routes::connections,
        crate::connection_routes::add_connection,
        crate::connection_routes::change_connection,
        crate::connection_routes::remove_connection,
        crate::connection_routes::keep_secret,
        crate::connection_routes::test_connection,
        crate::connection_routes::inventory,
        crate::read_routes::start_read,
        crate::read_routes::read_view
    ),
    // what only a query or the websocket names (the walk's direction, the bell's rings) is described here: a route's
    // own types are found from it
    components(schemas(Ring, Direction))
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
                ApiError::new(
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
        ApiError::new(
            StatusCode::NOT_FOUND,
            format!("no SQL for object {object} of design {design}"),
        )
    })?;
    Ok(Json(ObjectSql { sql }))
}

/// The links of a held design that are current: from memory; else as last written, when no turn since changed
/// anything but `ui`'s rows; else worked out again from the engine's reading of its bodies and the model, and written
/// as `insight_service`. One design's links are worked out at a time.
async fn current_links(
    s: &Arc<Server>,
    held: &Arc<tokio::sync::RwLock<crate::held_designs::Held>>,
    design: Uuid,
) -> Result<Arc<Links>, ApiError> {
    let _one_at_a_time = s.link_builds.lock().await;
    let (seq, model_at, engine) = {
        let h = held.read().await;
        if let Some(links) = h.links.as_ref().filter(|l| l.seq >= h.model_at) {
            return Ok(links.clone());
        }
        (h.view.summary.seq, h.model_at, h.view.summary.engine.clone())
    };
    // the links as written, unless a turn after them changed the model: those before the design was read are judged
    // by the store, those followed since by model_at
    let links = match s.link_store.read(design).await? {
        Some(stored) if stored.seq >= model_at => Arc::new(stored),
        _ => {
            let reader = s.registry.get(&engine).ok_or_else(|| {
                ApiError::new(
                    StatusCode::NOT_IMPLEMENTED,
                    format!("this binary holds no engine {engine}"),
                )
            })?;
            let body = reader.read_links(s.cortex.store(), design).await?;
            let mut rows = crate::design_links::merged(&held.read().await.view, body);
            rows.sort_by_key(|r| (r.object, r.position));
            s.link_store.write(design, seq, rows.clone()).await?;
            Arc::new(Links { seq, links: rows })
        }
    };
    held.write().await.links = Some(links.clone());
    Ok(links)
}

/// Every link of a design: what each object calls, reads, writes, makes, changes or drops, is on, references or uses,
/// with the evidence of each fact read from a body (task SF-158, step 10).
#[utoipa::path(get, path = "/api/designs/{design}/links", params(("design" = Uuid, Path, description = "the design")),
    responses((status = 200, body = Links), (status = 404, body = Refusal)))]
pub(crate) async fn links(State(s): State<Arc<Server>>, Path(design): Path<Uuid>) -> Result<Json<Links>, ApiError> {
    let held = s
        .designs
        .get(s.cortex.store(), design)
        .await?
        .ok_or_else(|| no_design(design))?;
    let links = current_links(&s, &held, design).await?;
    Ok(Json((*links).clone()))
}

/// Which way and how far to walk.
#[derive(Debug, Deserialize, IntoParams)]
pub struct ImpactQuery {
    /// `in` (what reaches the object), `out` (what it reaches) or `both`; both when not given.
    pub direction: Option<Direction>,
    /// How many links away, 1 to 6; 2 when not given.
    pub depth: Option<u8>,
}

/// The impact walk from one object: what it reaches, what reaches it, or both, step by step (task SF-158, step 10).
#[utoipa::path(get, path = "/api/designs/{design}/impact/{object}",
    params(("design" = Uuid, Path, description = "the design"), ("object" = Uuid, Path, description = "the object walked from"), ImpactQuery),
    responses((status = 200, body = Impact), (status = 404, body = Refusal)))]
pub(crate) async fn impact(
    State(s): State<Arc<Server>>,
    Path((design, object)): Path<(Uuid, Uuid)>,
    Query(q): Query<ImpactQuery>,
) -> Result<Json<Impact>, ApiError> {
    let held = s
        .designs
        .get(s.cortex.store(), design)
        .await?
        .ok_or_else(|| no_design(design))?;
    let links = current_links(&s, &held, design).await?;
    let h = held.read().await;
    if !h.view.objects.iter().any(|o| o.id == object) {
        return Err(ApiError::new(
            StatusCode::NOT_FOUND,
            format!("no object {object} in design {design}"),
        ));
    }
    let namespaces: std::collections::HashMap<Uuid, &str> =
        h.view.namespaces.iter().map(|n| (n.id, n.name.as_str())).collect();
    let objects: Vec<WalkObject> = h
        .view
        .objects
        .iter()
        .map(|o| WalkObject {
            id: o.id,
            namespace: namespaces
                .get(&o.namespace)
                .map_or_else(String::new, |n| (*n).to_owned()),
            name: o.name.clone(),
            kind: o.kind.clone(),
        })
        .collect();
    let walk_links: Vec<WalkLink> = links
        .links
        .iter()
        .map(|l| WalkLink {
            id: l.id,
            object: l.object,
            verb: l.verb.clone(),
            target: l.target,
            target_namespace: l.target_namespace.clone(),
            target_name: l.target_name.clone(),
            pattern: l.pattern.clone(),
        })
        .collect();
    Ok(Json(walk(
        &objects,
        &walk_links,
        object,
        q.direction.unwrap_or(Direction::Both),
        q.depth.unwrap_or(2),
    )))
}

/// The canvas's one write: a change a person made, as one turn of kind edit; answers the turn's number.
#[utoipa::path(post, path = "/api/designs/{design}/canvas", params(("design" = Uuid, Path, description = "the design")),
    request_body = CanvasChange,
    responses((status = 200, body = Committed), (status = 404, body = Refusal), (status = 409, body = Refusal)))]
pub(crate) async fn canvas_change(
    State(s): State<Arc<Server>>,
    Path(design): Path<Uuid>,
    crate::json_body::JsonBody(change): crate::json_body::JsonBody<CanvasChange>,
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
        .map_err(|e| ApiError::new(StatusCode::CONFLICT, e))?;
    Ok(Json(Committed { seq }))
}

/// Every ring of the bell as Ring messages: each committed turn, each design deleted, each step of a read.
#[utoipa::path(get, path = "/api/bell", responses((status = 101, description = "a websocket of Ring messages")))]
pub(crate) async fn bell(State(s): State<Arc<Server>>, ws: WebSocketUpgrade) -> Response {
    let rings = s.rings.subscribe();
    ws.on_upgrade(move |socket| relay(socket, rings))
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
