//! The API's routes, every one a read of the store as the service account. The Host check runs first, on every
//! request (decision local-origin): the Host must be the server's own, 127.0.0.1:<port> or localhost:<port>, which a
//! page reached through a rebound name cannot send; anything else is refused before the store is read. No CORS header
//! is ever sent.

use axum::{
    Json, Router,
    extract::{Path, Request, State},
    http::{StatusCode, header},
    middleware::{self, Next},
    response::{IntoResponse, Response},
    routing::get,
};
use serde::Serialize;
use serde_json::{Value, json};

use crate::AppState;

pub fn router(state: AppState, port: u16) -> Router {
    Router::new()
        .route("/api/health", get(health))
        .route("/api/engines", get(engines))
        .route("/api/designs", get(designs))
        .route("/api/designs/{id}/objects", get(design_objects))
        .with_state(state)
        .layer(middleware::from_fn(move |req: Request, next: Next| host_check(req, next, port)))
}

/// The server's own authorities alone; a request naming any other host is refused, read nothing.
async fn host_check(req: Request, next: Next, port: u16) -> Response {
    let host = req.headers().get(header::HOST).and_then(|h| h.to_str().ok()).unwrap_or("");
    let own = [format!("127.0.0.1:{port}"), format!("localhost:{port}")];
    if own.iter().any(|o| o == host) {
        next.run(req).await
    } else {
        (StatusCode::FORBIDDEN, Json(json!({"error": format!("refused: the Host {host:?} is not this server's own")}))).into_response()
    }
}

/// A failed read, said with the store's own words.
struct ApiError(String);

impl IntoResponse for ApiError {
    fn into_response(self) -> Response {
        (StatusCode::INTERNAL_SERVER_ERROR, Json(json!({"error": self.0}))).into_response()
    }
}

impl<E: std::fmt::Display> From<E> for ApiError {
    fn from(e: E) -> Self {
        ApiError(e.to_string())
    }
}

async fn health(State(s): State<AppState>) -> Result<Json<Value>, ApiError> {
    let row = s.pool.get().await?.query_one("SELECT current_user::text, version()", &[]).await?;
    Ok(Json(json!({"store": s.store, "signed_in_as": row.get::<_, String>(0), "server": row.get::<_, String>(1)})))
}

#[derive(Serialize)]
struct Named {
    id: String,
    name: String,
}

#[derive(Serialize)]
struct Engine {
    id: String,
    name: String,
    versions: Vec<Named>,
    flavors: Vec<Named>,
    kinds: Vec<Named>,
}

/// Every engine the store declares, with its versions (oldest first), its flavours and its kinds (in the engine's own
/// order, which gives each kind its colour): the UI names none itself.
async fn engines(State(s): State<AppState>) -> Result<Json<Vec<Engine>>, ApiError> {
    let db = s.pool.get().await?;
    let mut out: Vec<Engine> = db
        .query("SELECT id, name FROM cortex.engines ORDER BY name", &[])
        .await?
        .iter()
        .map(|r| Engine { id: r.get(0), name: r.get(1), versions: vec![], flavors: vec![], kinds: vec![] })
        .collect();
    for e in &mut out {
        e.versions = db
            .query("SELECT version, name FROM cortex.engine_versions WHERE engine = $1 ORDER BY position", &[&e.id])
            .await?
            .iter()
            .map(|r| Named { id: r.get(0), name: r.get(1) })
            .collect();
        e.flavors = db
            .query("SELECT flavor, name FROM cortex.engine_flavors WHERE engine = $1 ORDER BY name", &[&e.id])
            .await?
            .iter()
            .map(|r| Named { id: r.get(0), name: r.get(1) })
            .collect();
        e.kinds = db
            .query("SELECT kind, name FROM cortex.object_kinds WHERE engine = $1 ORDER BY position", &[&e.id])
            .await?
            .iter()
            .map(|r| Named { id: r.get(0), name: r.get(1) })
            .collect();
    }
    Ok(Json(out))
}

#[derive(Serialize)]
struct KindCount {
    kind: String,
    name: String,
    count: i64,
}

#[derive(Serialize)]
struct Design {
    id: String,
    name: String,
    engine: Named,
    version: Named,
    flavor: Named,
    comment: Option<String>,
    created_at: String,
    objects: i64,
    kinds: Vec<KindCount>,
    namespaces: i64,
    foreign_keys: i64,
    /// how the design began: the kind of its first turn (turns_kind_check: import, edit, agent...), none before one
    first_turn: Option<String>,
}

/// Every design: its engine, version and flavour by their declared names, what it holds by kind, its namespaces
/// (an engine's databases or schemas) and its declared foreign keys, counted.
async fn designs(State(s): State<AppState>) -> Result<Json<Vec<Design>>, ApiError> {
    let db = s.pool.get().await?;
    let rows = db
        .query(
            "SELECT d.id::text, d.name, d.engine, e.name, d.engine_version, v.name, d.flavor, f.name, d.comment,
                    to_char(d.created_at AT TIME ZONE 'UTC', 'YYYY-MM-DD\"T\"HH24:MI:SS\"Z\"'),
                    (SELECT count(*) FROM cortex.namespaces n WHERE n.design = d.id),
                    (SELECT count(*) FROM cortex.constraints k WHERE k.design = d.id AND k.kind = 'foreign'),
                    (SELECT t.kind FROM cortex.turns t WHERE t.design = d.id ORDER BY t.id LIMIT 1)
             FROM cortex.designs d
             JOIN cortex.engines e ON e.id = d.engine
             JOIN cortex.engine_versions v ON v.engine = d.engine AND v.version = d.engine_version
             JOIN cortex.engine_flavors f ON f.engine = d.engine AND f.flavor = d.flavor
             ORDER BY d.name",
            &[],
        )
        .await?;
    let mut out = Vec::with_capacity(rows.len());
    for r in &rows {
        let id: String = r.get(0);
        let engine: String = r.get(2);
        let kinds: Vec<KindCount> = db
            .query(
                "SELECT o.kind, k.name, count(*) FROM cortex.objects o
                 JOIN cortex.object_kinds k ON k.engine = o.engine AND k.kind = o.kind
                 WHERE o.design = $1::text::uuid GROUP BY o.kind, k.name, k.position ORDER BY k.position",
                &[&id],
            )
            .await?
            .iter()
            .map(|k| KindCount { kind: k.get(0), name: k.get(1), count: k.get(2) })
            .collect();
        out.push(Design {
            objects: kinds.iter().map(|k| k.count).sum(),
            kinds,
            id,
            name: r.get(1),
            engine: Named { id: engine, name: r.get(3) },
            version: Named { id: r.get(4), name: r.get(5) },
            flavor: Named { id: r.get(6), name: r.get(7) },
            comment: r.get(8),
            created_at: r.get(9),
            namespaces: r.get(10),
            foreign_keys: r.get(11),
            first_turn: r.get(12),
        });
    }
    Ok(Json(out))
}

#[derive(Serialize)]
struct ObjectRow {
    namespace: String,
    kind: String,
    kind_name: String,
    name: String,
    columns: i64,
}

/// A design opened: every object it holds, by namespace (in the design's order), then kind (in the engine's order),
/// then name, each with its columns counted. An id not written as a UUID answers 400 before the store is read; a
/// design that does not exist, 404; a failed read, 500 with the store's words.
async fn design_objects(State(s): State<AppState>, Path(id): Path<String>) -> Result<Response, ApiError> {
    if !is_uuid(&id) {
        return Ok((StatusCode::BAD_REQUEST, Json(json!({"error": "not a design's id: a UUID is 36 characters, hex and four dashes"}))).into_response());
    }
    let db = s.pool.get().await?;
    let row = db.query_one("SELECT count(*) FROM cortex.designs WHERE id = $1::text::uuid", &[&id]).await?;
    if row.get::<_, i64>(0) == 0 {
        return Ok((StatusCode::NOT_FOUND, Json(json!({"error": format!("no design {id}")}))).into_response());
    }
    let rows: Vec<ObjectRow> = db
        .query(
            "SELECT n.name, o.kind, k.name, o.name, (SELECT count(*) FROM cortex.columns c WHERE c.object = o.id)
             FROM cortex.objects o
             JOIN cortex.namespaces n ON n.id = o.namespace
             JOIN cortex.object_kinds k ON k.engine = o.engine AND k.kind = o.kind
             WHERE o.design = $1::text::uuid
             ORDER BY n.position, k.position, o.name",
            &[&id],
        )
        .await?
        .iter()
        .map(|r| ObjectRow { namespace: r.get(0), kind: r.get(1), kind_name: r.get(2), name: r.get(3), columns: r.get(4) })
        .collect();
    Ok(Json(rows).into_response())
}

/// The UUID's written form: 8-4-4-4-12 hex digits.
fn is_uuid(s: &str) -> bool {
    s.len() == 36
        && s.char_indices().all(|(i, c)| if matches!(i, 8 | 13 | 18 | 23) { c == '-' } else { c.is_ascii_hexdigit() })
}

#[cfg(test)]
mod tests {
    use super::is_uuid;

    #[test]
    fn uuid_written_form() {
        assert!(is_uuid("019ae5a1-0c3d-7b2e-8f00-0123456789ab"));
        assert!(!is_uuid("nope"));
        assert!(!is_uuid("019ae5a1-0c3d-7b2e-8f00-0123456789aZ"));
        assert!(!is_uuid("019ae5a10c3d-7b2e-8f00-0123456789abc"));
        assert!(!is_uuid("019ae5a1-0c3d-7b2e-8f00-0123456789ab' OR '1'='1"));
    }
}
