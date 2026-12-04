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
    routing::{get, post},
};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};

use crate::AppState;

pub fn router(state: AppState, port: u16) -> Router {
    Router::new()
        .route("/api/health", get(health))
        .route("/api/engines", get(engines))
        .route("/api/designs", get(designs))
        .route("/api/designs/{id}", axum::routing::delete(delete_design))
        .route("/api/designs/{id}/objects", get(design_objects))
        .route("/api/designs/{id}/workspace", get(workspace))
        .route("/api/find", get(find))
        .route("/api/engines/{engine}/form", get(engine_form))
        .route("/api/connections", get(connections).post(add_connection))
        .route("/api/connections/{id}/test", post(test_connection))
        .route("/api/connections/{id}/namespaces", get(connection_namespaces))
        .route("/api/reads", post(start_read))
        .route("/api/reads/{id}", get(read_state))
        .route("/api/reads/{id}/cancel", post(cancel_read))
        .with_state(state)
        // a handler that panics answers 500, said (caught_panics.rs); the Host check, the outer layer, still runs first
        .layer(middleware::from_fn(crate::caught_panics::catch))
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

#[derive(Serialize)]
struct Group {
    /// the engine's group of kinds, as cortex.object_kinds names the table of their details (tables, routines...)
    id: String,
    count: i64,
}

#[derive(Serialize)]
struct ForeignKey {
    name: String,
    columns: String,
    /// the table it reaches: in this design by its name, or another database's by namespace.name
    to: String,
    to_columns: String,
    outside: bool,
    on_delete: Option<String>,
}

#[derive(Serialize)]
struct WorkspaceRow {
    id: String,
    namespace: String,
    name: String,
    kind: String,
    columns: i64,
    primary: i64,
    unique: i64,
    foreign: i64,
    check: i64,
    indexes: i64,
    triggers: i64,
    foreign_keys: Vec<ForeignKey>,
    referenced_by: Vec<String>,
    /// the others of this design with exactly its columns (names and types in order)
    copies: Vec<String>,
}

#[derive(Deserialize)]
struct WorkspaceQuery {
    group: Option<String>,
}

/// A design's workspace (the first cut's screen 14): the design, its last read, its groups of kinds counted, and one
/// group's objects (the first group by the engine's order when none is asked) with their columns, keys, indexes and
/// triggers counted, their foreign keys, what reaches them, and the objects whose columns are the same.
async fn workspace(State(s): State<AppState>, Path(id): Path<String>, axum::extract::Query(q): axum::extract::Query<WorkspaceQuery>) -> Result<Response, ApiError> {
    if !is_uuid(&id) {
        return Ok(said(StatusCode::BAD_REQUEST, "not a design's id"));
    }
    let db = s.pool.get().await?;
    let Some(d) = db
        .query_opt(
            "SELECT d.name, e.name, v.name, d.engine
             FROM cortex.designs d JOIN cortex.engines e ON e.id = d.engine
             JOIN cortex.engine_versions v ON v.engine = d.engine AND v.version = d.engine_version
             WHERE d.id = $1::text::uuid",
            &[&id],
        )
        .await?
    else {
        return Ok(said(StatusCode::NOT_FOUND, format!("no design {id}")));
    };
    let last_read = db
        .query_opt(
            "SELECT r.id::text, r.outcome, r.source_version, c.id::text, c.name,
                    to_char(coalesce(r.ended_at, r.started_at) AT TIME ZONE 'UTC', 'YYYY-MM-DD\"T\"HH24:MI:SS\"Z\"')
             FROM cortex.source_reads r LEFT JOIN cortex.workspace_connections c ON c.id = r.connection
             WHERE r.design = $1::text::uuid ORDER BY r.started_at DESC LIMIT 1",
            &[&id],
        )
        .await?
        .map(|r| {
            json!({"id": r.get::<_, String>(0), "outcome": r.get::<_, String>(1), "source_version": r.get::<_, Option<String>>(2),
                   "connection": r.get::<_, Option<String>>(3).map(|c| json!({"id": c, "name": r.get::<_, Option<String>>(4)})), "at": r.get::<_, String>(5)})
        });
    let groups: Vec<Group> = db
        .query(
            "SELECT coalesce(k.details, k.kind), count(o.id) FROM cortex.object_kinds k
             LEFT JOIN cortex.objects o ON o.engine = k.engine AND o.kind = k.kind AND o.design = $1::text::uuid
             WHERE k.engine = $2 GROUP BY coalesce(k.details, k.kind) ORDER BY min(k.position)",
            &[&id, &d.get::<_, String>(3)],
        )
        .await?
        .iter()
        .map(|r| Group { id: r.get(0), count: r.get(1) })
        .collect();
    let group = q.group.or_else(|| groups.first().map(|g| g.id.clone())).unwrap_or_default();
    let mut rows: Vec<WorkspaceRow> = db
        .query(
            "SELECT o.id::text, n.name, o.name, o.kind,
                    (SELECT count(*) FROM cortex.columns c WHERE c.object = o.id),
                    (SELECT count(*) FROM cortex.constraints k WHERE k.object = o.id AND k.kind = 'primary'),
                    (SELECT count(*) FROM cortex.constraints k WHERE k.object = o.id AND k.kind = 'unique'),
                    (SELECT count(*) FROM cortex.constraints k WHERE k.object = o.id AND k.kind = 'foreign'),
                    (SELECT count(*) FROM cortex.constraints k WHERE k.object = o.id AND k.kind = 'check'),
                    (SELECT count(*) FROM cortex.indexes i WHERE i.object = o.id),
                    (SELECT count(*) FROM cortex.objects t WHERE t.parent = o.id)
             FROM cortex.objects o JOIN cortex.namespaces n ON n.id = o.namespace
             JOIN cortex.object_kinds k ON k.engine = o.engine AND k.kind = o.kind
             WHERE o.design = $1::text::uuid AND coalesce(k.details, k.kind) = $2
             ORDER BY n.position, o.name",
            &[&id, &group],
        )
        .await?
        .iter()
        .map(|r| WorkspaceRow {
            id: r.get(0),
            namespace: r.get(1),
            name: r.get(2),
            kind: r.get(3),
            columns: r.get(4),
            primary: r.get(5),
            unique: r.get(6),
            foreign: r.get(7),
            check: r.get(8),
            indexes: r.get(9),
            triggers: r.get(10),
            foreign_keys: vec![],
            referenced_by: vec![],
            copies: vec![],
        })
        .collect();
    let at: std::collections::HashMap<String, usize> = rows.iter().enumerate().map(|(i, r)| (r.id.clone(), i)).collect();
    for r in db
        .query(
            "SELECT k.object::text, k.name,
                    (SELECT string_agg(c.name, ', ' ORDER BY cc.position) FROM cortex.constraint_columns cc JOIN cortex.columns c ON c.id = cc.\"column\" WHERE cc.\"constraint\" = k.id),
                    coalesce(t.name, k.to_namespace || '.' || k.to_name, k.to_name), k.to_object::text,
                    (SELECT string_agg(coalesce(tc.name, cc.to_column_name), ', ' ORDER BY cc.position) FROM cortex.constraint_columns cc
                     LEFT JOIN cortex.columns tc ON tc.id = cc.to_column WHERE cc.\"constraint\" = k.id),
                    k.on_delete, src.name
             FROM cortex.constraints k JOIN cortex.objects src ON src.id = k.object
             LEFT JOIN cortex.objects t ON t.id = k.to_object
             WHERE k.design = $1::text::uuid AND k.kind = 'foreign' ORDER BY src.name, k.position",
            &[&id],
        )
        .await?
    {
        let (from, to_object): (String, Option<String>) = (r.get(0), r.get(4));
        if let Some(&i) = at.get(&from) {
            rows[i].foreign_keys.push(ForeignKey {
                name: r.get(1),
                columns: r.get::<_, Option<String>>(2).unwrap_or_default(),
                to: r.get::<_, Option<String>>(3).unwrap_or_default(),
                to_columns: r.get::<_, Option<String>>(5).unwrap_or_default(),
                outside: to_object.is_none(),
                on_delete: r.get(6),
            });
        }
        if let Some(i) = to_object.and_then(|t| at.get(&t).copied()) {
            let src: String = r.get(7);
            if !rows[i].referenced_by.contains(&src) {
                rows[i].referenced_by.push(src);
            }
        }
    }
    // objects whose columns, names and types in order, are the same
    let mut by_shape: std::collections::HashMap<String, Vec<usize>> = std::collections::HashMap::new();
    for r in db
        .query(
            "SELECT o.id::text, string_agg(c.name || ' ' || c.type, ',' ORDER BY c.position) FROM cortex.objects o
             JOIN cortex.columns c ON c.object = o.id WHERE o.design = $1::text::uuid GROUP BY o.id",
            &[&id],
        )
        .await?
    {
        if let Some(&i) = at.get(&r.get::<_, String>(0)) {
            by_shape.entry(r.get(1)).or_default().push(i);
        }
    }
    for same in by_shape.values().filter(|v| v.len() > 1) {
        for &i in same {
            rows[i].copies = same.iter().filter(|&&j| j != i).map(|&j| rows[j].name.clone()).collect();
        }
    }
    Ok(Json(json!({
        "design": {"id": id, "name": d.get::<_, String>(0), "engine": d.get::<_, String>(1), "version": d.get::<_, String>(2)},
        "last_read": last_read, "groups": groups, "group": group, "rows": rows,
    }))
    .into_response())
}

/// Deletes a design from the store as cortex_service, every row of it going with it by its foreign keys; the source
/// it was read from is never touched. 409 while a read into it runs.
async fn delete_design(State(s): State<AppState>, Path(id): Path<String>) -> Result<Response, ApiError> {
    if !is_uuid(&id) {
        return Ok(said(StatusCode::BAD_REQUEST, "not a design's id"));
    }
    let mut db = s.service.get().await?;
    let tx = db.transaction().await?;
    let Some(r) = tx
        .query_opt(
            "SELECT (SELECT count(*) FROM cortex.source_reads r WHERE r.design = d.id AND r.outcome = 'running')
             FROM cortex.designs d WHERE d.id = $1::text::uuid FOR UPDATE",
            &[&id],
        )
        .await?
    else {
        return Ok(said(StatusCode::NOT_FOUND, format!("no design {id}")));
    };
    if r.get::<_, i64>(0) > 0 {
        return Ok(said(StatusCode::CONFLICT, "a read into this schema is running: cancel it first"));
    }
    tx.execute("DELETE FROM cortex.designs WHERE id = $1::text::uuid", &[&id]).await?;
    tx.commit().await?;
    Ok(Json(json!({"deleted": id})).into_response())
}

#[derive(Deserialize)]
struct FindQuery {
    q: String,
}

/// Names across the store (the first cut's command palette): schemas, objects and columns whose name holds the
/// words asked, at most 40, each with where it lives.
async fn find(State(s): State<AppState>, axum::extract::Query(f): axum::extract::Query<FindQuery>) -> Result<Response, ApiError> {
    let q = f.q.trim();
    if q.is_empty() {
        return Ok(Json(json!([])).into_response());
    }
    let pattern = format!("%{}%", q.replace('\\', "\\\\").replace('%', "\\%").replace('_', "\\_"));
    let rows = s
        .pool
        .get()
        .await?
        .query(
            "(SELECT 'schema', 'Schema', d.id::text, d.name, NULL::text, d.name, NULL::text, false FROM cortex.designs d WHERE d.name ILIKE $1 ORDER BY d.name LIMIT 10)
             UNION ALL
             (SELECT o.kind, k.name, d.id::text, d.name, o.id::text, n.name || '.' || o.name, coalesce(k.details, k.kind), k.has_columns FROM cortex.objects o
              JOIN cortex.designs d ON d.id = o.design JOIN cortex.namespaces n ON n.id = o.namespace
              JOIN cortex.object_kinds k ON k.engine = o.engine AND k.kind = o.kind
              WHERE o.name ILIKE $1 ORDER BY length(o.name), o.name LIMIT 20)
             UNION ALL
             (SELECT 'column', 'Column', d.id::text, d.name, o.id::text, n.name || '.' || o.name || '.' || c.name, coalesce(k.details, k.kind), true FROM cortex.columns c
              JOIN cortex.objects o ON o.id = c.object JOIN cortex.designs d ON d.id = c.design JOIN cortex.namespaces n ON n.id = o.namespace
              JOIN cortex.object_kinds k ON k.engine = o.engine AND k.kind = o.kind
              WHERE c.name ILIKE $1 ORDER BY length(c.name), c.name LIMIT 10)",
            &[&pattern],
        )
        .await?;
    Ok(Json(
        rows.iter()
            .map(|r| {
                json!({"kind": r.get::<_, String>(0), "kind_name": r.get::<_, String>(1), "design": {"id": r.get::<_, String>(2), "name": r.get::<_, String>(3)},
                       "object": r.get::<_, Option<String>>(4), "label": r.get::<_, String>(5), "group": r.get::<_, Option<String>>(6),
                       "has_columns": r.get::<_, bool>(7)})
            })
            .collect::<Vec<_>>(),
    )
    .into_response())
}

fn said(status: StatusCode, what: impl Into<String>) -> Response {
    (status, Json(json!({"error": what.into()}))).into_response()
}

/// An installed engine's connection form, as the engine declares it; 404 when no installed engine has that id.
async fn engine_form(Path(engine): Path<String>) -> Response {
    match engines_installed::form(&engine) {
        Some(form) => Json(form).into_response(),
        None => said(StatusCode::NOT_FOUND, format!("no installed engine {engine} can connect")),
    }
}

#[derive(Serialize)]
struct LastTest {
    id: String,
    tested_at: String,
    passed: bool,
    source_version: Option<String>,
    steps: Vec<StepRow>,
}

#[derive(Serialize)]
struct StepRow {
    step: String,
    outcome: String,
    said: String,
}

#[derive(Serialize)]
struct ConnectionRow {
    id: String,
    name: String,
    engine: Named,
    comment: Option<String>,
    points_to: String,
    user: String,
    security: String,
    last_test: Option<LastTest>,
}

/// Every saved connection: its name and engine (cortex.workspace_connections), where it points, its account and its
/// security as its engine says them, and its last test with its steps. Never a secret: no row holds one.
async fn connections(State(s): State<AppState>) -> Result<Json<Vec<ConnectionRow>>, ApiError> {
    let summaries = engines_installed::list(&s.pool).await.map_err(ApiError)?;
    let db = s.pool.get().await?;
    let rows = db
        .query(
            "SELECT c.id::text, c.name, c.engine, e.name, c.comment,
                    t.id::text, to_char(t.tested_at AT TIME ZONE 'UTC', 'YYYY-MM-DD\"T\"HH24:MI:SS\"Z\"'), t.passed, t.source_version
             FROM cortex.workspace_connections c
             JOIN cortex.engines e ON e.id = c.engine
             LEFT JOIN LATERAL (SELECT * FROM cortex.connection_tests x WHERE x.connection = c.id ORDER BY x.tested_at DESC, x.id DESC LIMIT 1) t ON true
             ORDER BY c.name",
            &[],
        )
        .await?;
    let mut out = Vec::with_capacity(rows.len());
    for r in &rows {
        let id: String = r.get(0);
        let summary = summaries.iter().find(|(_, x)| x.id == id).map(|(_, x)| x);
        let test_id: Option<String> = r.get(5);
        let last_test = match test_id {
            Some(t) => {
                let steps = db
                    .query("SELECT step, outcome, said FROM cortex.connection_test_steps WHERE test = $1::text::uuid ORDER BY position", &[&t])
                    .await?
                    .iter()
                    .map(|x| StepRow { step: x.get(0), outcome: x.get(1), said: x.get(2) })
                    .collect();
                Some(LastTest { id: t, tested_at: r.get(6), passed: r.get(7), source_version: r.get(8), steps })
            }
            None => None,
        };
        out.push(ConnectionRow {
            name: r.get(1),
            engine: Named { id: r.get(2), name: r.get(3) },
            comment: r.get(4),
            points_to: summary.map(|x| x.points_to.clone()).unwrap_or_default(),
            user: summary.map(|x| x.user.clone()).unwrap_or_default(),
            security: summary.map(|x| x.security.clone()).unwrap_or_default(),
            last_test,
            id,
        });
    }
    Ok(Json(out))
}

/// A new connection as the page sends it: the engine's form's values, and its secret either typed once (kept in the
/// keychain) or named as an environment variable axon was started with. Not Debug: the secret is never printed.
#[derive(Deserialize)]
struct NewConnection {
    engine: String,
    name: String,
    comment: Option<String>,
    values: serde_json::Map<String, Value>,
    secret: Option<String>,
    secret_env: Option<String>,
}

/// Saves a connection through its engine, as the engine's own account; answers its id, never the secret. JSON alone
/// is taken (axum's Json refuses any other content type), so a page of another site cannot post a form here
/// without the browser first asking, which no CORS header answers.
async fn add_connection(State(s): State<AppState>, Json(c): Json<NewConnection>) -> Response {
    let name = c.name.trim().to_string();
    if name.is_empty() || name.chars().count() > 100 {
        return said(StatusCode::BAD_REQUEST, "a connection's name is 1 to 100 characters");
    }
    let kept = match (c.secret, c.secret_env) {
        (Some(v), None) if !v.is_empty() => engines_installed::SecretKept::Keychain(v),
        // axon's own secrets are never handed to a source a connection points at
        (None, Some(var)) if var.starts_with("SF_STORE") => return said(StatusCode::BAD_REQUEST, "that variable holds axon's own store password: name the variable of the source's"),
        (None, Some(var)) if is_env_name(&var) => engines_installed::SecretKept::Env(var),
        (None, Some(_)) => return said(StatusCode::BAD_REQUEST, "an environment variable's name is upper case letters, digits and _"),
        _ => return said(StatusCode::BAD_REQUEST, "a password to keep in the keychain, or the environment variable that holds it: one of the two"),
    };
    let comment = c.comment.as_deref().map(str::trim).filter(|x| !x.is_empty());
    match engines_installed::save(&c.engine, &s.engines, &name, comment, &c.values, kept).await {
        Ok(id) => (StatusCode::CREATED, Json(json!({"id": id}))).into_response(),
        Err(e) => said(StatusCode::BAD_REQUEST, e),
    }
}

fn is_env_name(s: &str) -> bool {
    let mut chars = s.chars();
    matches!(chars.next(), Some(c) if c.is_ascii_uppercase() || c == '_') && chars.all(|c| c.is_ascii_uppercase() || c.is_ascii_digit() || c == '_')
}

/// Runs the connection's test through its engine and keeps it (cortex.connection_tests, its steps and the account's
/// grants, in one transaction as cortex_service); answers the test as kept.
async fn test_connection(State(s): State<AppState>, Path(id): Path<String>) -> Result<Response, ApiError> {
    if !is_uuid(&id) {
        return Ok(said(StatusCode::BAD_REQUEST, "not a connection's id"));
    }
    let engine: Option<String> = s
        .pool
        .get()
        .await?
        .query_opt("SELECT engine FROM cortex.workspace_connections WHERE id = $1::text::uuid", &[&id])
        .await?
        .map(|r| r.get(0));
    let Some(engine) = engine else {
        return Ok(said(StatusCode::NOT_FOUND, format!("no connection {id}")));
    };
    let result = match engines_installed::test(&engine, &s.pool, &id).await {
        Ok(r) => r,
        Err(e) => return Ok(said(StatusCode::BAD_REQUEST, e)),
    };
    let passed = result.passed();
    let mut db = s.service.get().await?;
    let tx = db.transaction().await?;
    let row = tx
        .query_one(
            "INSERT INTO cortex.connection_tests (connection, passed, source_version) VALUES ($1::text::uuid, $2, $3)
             RETURNING id::text, to_char(tested_at AT TIME ZONE 'UTC', 'YYYY-MM-DD\"T\"HH24:MI:SS\"Z\"')",
            &[&id, &passed, &result.source_version],
        )
        .await?;
    let (test, tested_at): (String, String) = (row.get(0), row.get(1));
    for (i, step) in result.steps.iter().enumerate() {
        tx.execute(
            "INSERT INTO cortex.connection_test_steps (test, position, step, outcome, said) VALUES ($1::text::uuid, $2, $3, $4, $5)",
            &[&test, &(i as i32 + 1), &step.step, &step.outcome.as_str(), &step.said],
        )
        .await?;
    }
    for (i, grant) in result.rights.iter().filter(|g| !g.is_empty()).enumerate() {
        tx.execute("INSERT INTO cortex.connection_test_rights (test, position, \"grant\") VALUES ($1::text::uuid, $2, $3)", &[&test, &(i as i32 + 1), grant])
            .await?;
    }
    tx.commit().await?;
    Ok(Json(json!({
        "id": test, "tested_at": tested_at, "passed": passed, "source_version": result.source_version,
        "steps": result.steps, "rights": result.rights,
    }))
    .into_response())
}

/// The engine of a connection, read as the reader; None when there is no such connection.
async fn engine_of(s: &AppState, connection: &str) -> Result<Option<String>, ApiError> {
    Ok(s.pool
        .get()
        .await?
        .query_opt("SELECT engine FROM cortex.workspace_connections WHERE id = $1::text::uuid", &[&connection])
        .await?
        .map(|r| r.get(0)))
}

/// The namespaces a connection can read, listed live by its engine; the system ones it hides, by name.
async fn connection_namespaces(State(s): State<AppState>, Path(id): Path<String>) -> Result<Response, ApiError> {
    if !is_uuid(&id) {
        return Ok(said(StatusCode::BAD_REQUEST, "not a connection's id"));
    }
    let Some(engine) = engine_of(&s, &id).await? else {
        return Ok(said(StatusCode::NOT_FOUND, format!("no connection {id}")));
    };
    Ok(match engines_installed::namespaces(&engine, &s.pool, &id).await {
        Ok(n) => Json(n).into_response(),
        Err(e) => said(StatusCode::UNPROCESSABLE_ENTITY, e),
    })
}

#[derive(Deserialize)]
struct NewRead {
    connection: String,
    namespace: String,
    /// a design to read again into (one holding no object), instead of a new one named after the namespace
    into: Option<String>,
}

/// Starts a read (source_reads.rs): 202 with the read's id and the design's; 422 when the source cannot be reached or
/// signed in to, 409 when what is asked cannot be done (a name taken, a design holding objects).
async fn start_read(State(s): State<AppState>, Json(r): Json<NewRead>) -> Response {
    if !is_uuid(&r.connection) || r.into.as_deref().is_some_and(|d| !is_uuid(d)) {
        return said(StatusCode::BAD_REQUEST, "not a connection's or a design's id");
    }
    if r.namespace.is_empty() || r.namespace.chars().count() > 100 {
        return said(StatusCode::BAD_REQUEST, "a namespace's name is 1 to 100 characters (a design is named after it)");
    }
    use crate::source_reads::NotStarted;
    match crate::source_reads::start(&s, &r.connection, &r.namespace, r.into.as_deref()).await {
        Ok((read, design)) => (StatusCode::ACCEPTED, Json(json!({"read": read, "design": design}))).into_response(),
        Err(NotStarted::Missing(e)) => said(StatusCode::NOT_FOUND, e),
        Err(NotStarted::Unreachable(e)) => said(StatusCode::UNPROCESSABLE_ENTITY, e),
        Err(NotStarted::Refused(e)) => said(StatusCode::CONFLICT, e),
        Err(NotStarted::Store(e)) => said(StatusCode::INTERNAL_SERVER_ERROR, e),
    }
}

#[derive(Serialize)]
struct ReadCount {
    label: String,
    value: i32,
}

#[derive(Serialize)]
struct ReadStep {
    step: String,
    name: String,
    state: String,
    why: Option<String>,
    statements: i32,
    last_statement: Option<String>,
    counts: Vec<ReadCount>,
}

#[derive(Serialize)]
struct Refusal {
    statement: String,
    errno: i32,
    sqlstate: String,
    message: String,
    /// the grant that would let the account read it, as the engine writes it
    remedy: Option<String>,
}

/// A read as it stands: its steps with their counts and last statements, and, when the source refused a statement,
/// that statement, what the source said and the engine's grant for it.
async fn read_state(State(s): State<AppState>, Path(id): Path<String>) -> Result<Response, ApiError> {
    if !is_uuid(&id) {
        return Ok(said(StatusCode::BAD_REQUEST, "not a read's id"));
    }
    let db = s.pool.get().await?;
    let Some(r) = db
        .query_opt(
            "SELECT r.design::text, d.name, d.engine, r.connection::text, c.name, o.namespace, r.outcome, r.error, r.source_version, r.flavor,
                    r.account, r.statements, r.objects, e.name
             FROM cortex.source_reads r JOIN cortex.designs d ON d.id = r.design JOIN cortex.engines e ON e.id = d.engine
             LEFT JOIN cortex.workspace_connections c ON c.id = r.connection
             LEFT JOIN cortex.read_scope_objects o ON o.scope = r.scope
             WHERE r.id = $1::text::uuid",
            &[&id],
        )
        .await?
    else {
        return Ok(said(StatusCode::NOT_FOUND, format!("no read {id}")));
    };
    let (engine, namespace, account, version): (String, Option<String>, Option<String>, Option<String>) = (r.get(2), r.get(5), r.get(10), r.get(8));
    let mut steps: Vec<ReadStep> = Vec::new();
    let mut ids: Vec<String> = Vec::new();
    for row in db
        .query(
            "SELECT id::text, step, name, state, why, statements, last_statement FROM cortex.source_read_steps WHERE read = $1::text::uuid ORDER BY position",
            &[&id],
        )
        .await?
    {
        ids.push(row.get(0));
        steps.push(ReadStep { step: row.get(1), name: row.get(2), state: row.get(3), why: row.get(4), statements: row.get(5), last_statement: row.get(6), counts: vec![] });
    }
    for row in db
        .query(
            "SELECT step::text, label, value FROM cortex.source_read_counts WHERE step = ANY($1::text[]::uuid[]) ORDER BY step, position",
            &[&ids],
        )
        .await?
    {
        let step: String = row.get(0);
        if let Some(i) = ids.iter().position(|x| *x == step) {
            steps[i].counts.push(ReadCount { label: row.get(1), value: row.get(2) });
        }
    }
    let refused = db
        .query_opt(
            "SELECT statement, errno, sqlstate, message FROM cortex.source_read_statements
             WHERE read = $1::text::uuid AND outcome = 'refused' ORDER BY position DESC LIMIT 1",
            &[&id],
        )
        .await?
        .map(|row| {
            let errno: i32 = row.get(1);
            let remedy = match (&account, &namespace, &version) {
                (Some(a), Some(n), Some(v)) => engines_installed::remedy(&engine, a, n, errno as u16, v),
                _ => None,
            };
            Refusal { statement: row.get(0), errno, sqlstate: row.get(2), message: row.get(3), remedy }
        });
    Ok(Json(json!({
        "id": id,
        "design": {"id": r.get::<_, String>(0), "name": r.get::<_, String>(1)},
        "engine": {"id": engine, "name": r.get::<_, String>(13)},
        "plan": engines_installed::read_steps(&engine).iter().map(|(step, name, short)| json!({"step": step, "name": name, "short": short})).collect::<Vec<_>>(),
        "connection": r.get::<_, Option<String>>(3).map(|c| json!({"id": c, "name": r.get::<_, Option<String>>(4)})),
        "namespace": namespace,
        "outcome": r.get::<_, String>(6),
        "error": r.get::<_, Option<String>>(7),
        "source_version": version,
        "flavor": r.get::<_, Option<String>>(9),
        "account": account,
        "statements": r.get::<_, Option<i32>>(11).unwrap_or(0),
        "objects": r.get::<_, Option<i32>>(12),
        "steps": steps,
        "refused": refused,
    }))
    .into_response())
}

/// Stops a running read of this process; 404 when none of that id runs.
async fn cancel_read(State(s): State<AppState>, Path(id): Path<String>) -> Response {
    if !is_uuid(&id) {
        return said(StatusCode::BAD_REQUEST, "not a read's id");
    }
    match crate::source_reads::cancel(&s, &id).await {
        Ok(true) => Json(json!({"cancelled": id})).into_response(),
        Ok(false) => said(StatusCode::NOT_FOUND, format!("no read {id} is running")),
        Err(e) => said(StatusCode::INTERNAL_SERVER_ERROR, e),
    }
}

/// The UUID's written form: 8-4-4-4-12 hex digits.
fn is_uuid(s: &str) -> bool {
    s.len() == 36
        && s.char_indices().all(|(i, c)| if matches!(i, 8 | 13 | 18 | 23) { c == '-' } else { c.is_ascii_hexdigit() })
}

#[cfg(test)]
mod tests {
    use super::{is_env_name, is_uuid};

    #[test]
    fn environment_variable_names() {
        assert!(is_env_name("SF_MYSQL_PASSWORD"));
        assert!(is_env_name("_X1"));
        assert!(!is_env_name("lower"));
        assert!(!is_env_name("1ST"));
        assert!(!is_env_name(""));
        assert!(!is_env_name("A-B"));
    }

    #[test]
    fn uuid_written_form() {
        assert!(is_uuid("019ae5a1-0c3d-7b2e-8f00-0123456789ab"));
        assert!(!is_uuid("nope"));
        assert!(!is_uuid("019ae5a1-0c3d-7b2e-8f00-0123456789aZ"));
        assert!(!is_uuid("019ae5a10c3d-7b2e-8f00-0123456789abc"));
        assert!(!is_uuid("019ae5a1-0c3d-7b2e-8f00-0123456789ab' OR '1'='1"));
    }
}
