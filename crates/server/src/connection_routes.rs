//! The connections' routes (task SF-88, step 5): the engines a person picks from, the connections, their secret, their
//! test and their inventory. A connection is its engine's (decision connection-profiles): the form, saving, removing,
//! testing and listing are the engine's live part's; the server passes ids and values and never reads one. Each runs on
//! the reads' thread (crates/server/src/store_thread.rs), whose store the engine and the cortex write through.

use std::collections::BTreeMap;
use std::rc::Rc;
use std::sync::Arc;

use axum::Json;
use axum::extract::{Path, State};
use axum::http::StatusCode;
use futures_util::future::LocalBoxFuture;
use schema_forge_core::Cortex;
use schema_forge_engine::{EngineError, FieldKind, FieldValue, Kept, Live, Location, Source, TestStepKind};
use schema_forge_store::Account;
use serde::{Deserialize, Serialize};
use utoipa::ToSchema;
use uuid::Uuid;

use crate::Server;
use crate::api_routes::ApiError;
use crate::json_body::JsonBody;
use crate::keychain_secrets::{self, KeychainSecrets};
use crate::live_types::{ConnectionFieldView, InventoryView, KeyedValue, KindView, TestStepView, passed};

/// An engine a person can connect to: one with a live part.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, ToSchema)]
pub struct EngineSummary {
    /// Its id (`cortex.engines.id`).
    pub id: String,
    /// As people say it.
    pub name: String,
    /// The versions the cortex declares for it, oldest first.
    pub versions: Vec<String>,
    /// Its connection form, in its order.
    pub fields: Vec<ConnectionFieldView>,
    /// The kinds of object it reads, in its order.
    pub kinds: Vec<KindView>,
}

/// Where one of a connection's secrets is kept, and whether a value is there; never the value.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, ToSchema)]
pub struct SecretKept {
    /// The secret's key in the engine's form.
    pub secret: String,
    /// keychain, or env (an environment variable, named among the connection's values).
    pub kept: String,
    /// Whether a value is there: the keychain holds one, or the variable is set in the environment serve started with.
    pub has_value: bool,
}

/// A connection's newest test.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, ToSchema)]
pub struct ConnectionLastTest {
    /// When it ran (ISO 8601).
    pub tested_at: String,
    /// Whether every step passed or warned.
    pub passed: bool,
    /// The version the source gave; none when it was not reached.
    pub source_version: Option<String>,
}

/// A connection, as the Connections page lists it; never a secret.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, ToSchema)]
pub struct ConnectionSummary {
    /// Its id.
    pub id: Uuid,
    /// As people call it.
    pub name: String,
    /// Its engine.
    pub engine: String,
    /// What it is for.
    pub comment: Option<String>,
    /// The engine's one line for where it points; none when this app holds no live part of its engine.
    pub points_to: Option<String>,
    /// The engine's fields as saved, to edit; none of kind secret.
    pub values: Vec<KeyedValue>,
    /// Where each secret its form names is kept.
    pub secrets: Vec<SecretKept>,
    /// Its newest test.
    pub last_test: Option<ConnectionLastTest>,
}

/// A connection to save: its engine's form filled in, never a secret.
#[derive(Clone, Debug, PartialEq, Eq, Deserialize, ToSchema)]
pub struct NewConnection {
    /// As people call it, unique in the workspace.
    pub name: String,
    /// Its engine.
    pub engine: String,
    /// What it is for.
    pub comment: Option<String>,
    /// The form's values.
    pub values: Vec<KeyedValue>,
}

/// A connection saved.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, ToSchema)]
pub struct ConnectionSaved {
    /// Its id.
    pub id: Uuid,
}

/// A secret, given once on its own route; nothing returns it.
#[derive(Deserialize, ToSchema)]
pub struct Secret {
    /// The secret, taken straight into memory that is wiped when dropped.
    #[schema(value_type = String)]
    pub value: schema_forge_engine::SecretString,
}

/// A connection's test, as it ran and as it is kept.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, ToSchema)]
pub struct ConnectionTest {
    /// When it ran (ISO 8601).
    pub tested_at: String,
    /// Whether every step passed or warned.
    pub passed: bool,
    /// The version the source gave; none when it was not reached.
    pub source_version: Option<String>,
    /// The five steps, in order.
    pub steps: Vec<TestStepView>,
}

/// Runs work on the reads' thread and answers its result.
pub(crate) async fn on_thread<T: Send + 'static>(
    s: &Arc<Server>,
    work: impl FnOnce(Arc<Server>, Rc<Cortex>) -> LocalBoxFuture<'static, Result<T, ApiError>> + Send + 'static,
) -> Result<T, ApiError> {
    let server = s.clone();
    s.thread
        .run(move |cortex, answer| {
            Box::pin(async move {
                let _ = answer.send(work(server, cortex).await);
            })
        })
        .await
        .map_err(|e| ApiError::new(StatusCode::SERVICE_UNAVAILABLE, e))?
}

/// An engine's refusal as the API answers it: a value of the form named by its field; a source or store refusal in
/// its words.
pub(crate) fn engine_refusal(e: EngineError) -> ApiError {
    match e {
        EngineError::Refused { field, why } => ApiError::field(StatusCode::UNPROCESSABLE_ENTITY, field, why),
        EngineError::Store(store) => ApiError::new(StatusCode::CONFLICT, store.to_string()),
        other => ApiError::new(StatusCode::CONFLICT, other.to_string()),
    }
}

/// The live part of an engine this app holds; refused by name when it holds none.
pub(crate) fn live_of<'a>(s: &'a Server, engine: &str) -> Result<&'a dyn Live, ApiError> {
    s.registry
        .live(engine)
        .map_err(|e| ApiError::new(StatusCode::CONFLICT, e.to_string()))
}

/// A connection's engine, as the cortex holds it; 404 when there is no such connection.
pub(crate) async fn engine_of(cortex: &Cortex, connection: Uuid) -> Result<String, ApiError> {
    cortex
        .store()
        .read(&Account::Service, async |tx| {
            Ok(tx
                .query_opt(
                    "SELECT engine FROM cortex.workspace_connections WHERE id = $1",
                    &[&connection],
                )
                .await?
                .map(|r| r.get::<_, String>(0)))
        })
        .await?
        .ok_or_else(|| ApiError::new(StatusCode::NOT_FOUND, format!("no connection {connection}")))
}

/// A saved connection as a source, its secrets from the server's keeping.
pub(crate) fn saved_source(connection: Uuid, connections: usize) -> Source {
    Source {
        location: Location::Saved(connection),
        secrets: Arc::new(KeychainSecrets),
        connections: connections.max(1),
    }
}

/// The kinds of an engine, as the cortex names them, in its order.
async fn kinds_of(cortex: &Cortex, engine: &str) -> Result<Vec<KindView>, ApiError> {
    let engine = engine.to_string();
    Ok(cortex
        .store()
        .read(&Account::Service, async |tx| {
            Ok(tx
                .query(
                    "SELECT id, name FROM cortex.object_kinds WHERE engine = $1 ORDER BY position",
                    &[&engine],
                )
                .await?
                .iter()
                .map(|r| KindView {
                    id: r.get(0),
                    name: r.get(1),
                })
                .collect())
        })
        .await?)
}

/// Every engine a person can connect to: those this app holds with a live part, as the cortex declares them.
#[utoipa::path(get, path = "/api/engines", responses((status = 200, body = Vec<EngineSummary>)))]
pub(crate) async fn engines(State(s): State<Arc<Server>>) -> Result<Json<Vec<EngineSummary>>, ApiError> {
    on_thread(&s, |s, cortex| {
        Box::pin(async move {
            let declared: Vec<(String, String, Vec<String>)> = cortex
                .store()
                .read(&Account::Service, async |tx| {
                    Ok(tx
                        .query(
                            "SELECT e.id, e.name, coalesce((SELECT array_agg(v.version ORDER BY v.position) \
                             FROM cortex.engine_versions v WHERE v.engine = e.id), '{}') FROM cortex.engines e ORDER BY e.id",
                            &[],
                        )
                        .await?
                        .iter()
                        .map(|r| (r.get(0), r.get(1), r.get(2)))
                        .collect())
                })
                .await?;
            let mut out = Vec::new();
            for (id, name, versions) in declared {
                let Some(live) = s.registry.get(&id).and_then(|e| e.live()) else {
                    continue;
                };
                out.push(EngineSummary {
                    fields: live.connection_fields().iter().map(Into::into).collect(),
                    kinds: kinds_of(&cortex, &id).await?,
                    id,
                    name,
                    versions,
                });
            }
            Ok(Json(out))
        })
    })
    .await
}

/// Every connection, its engine's line for where it points and its fields as saved, where each secret is kept, and its
/// newest test; never a secret. One read of the cortex, and one call of each engine for all its connections.
#[utoipa::path(get, path = "/api/connections", responses((status = 200, body = Vec<ConnectionSummary>)))]
pub(crate) async fn connections(State(s): State<Arc<Server>>) -> Result<Json<Vec<ConnectionSummary>>, ApiError> {
    on_thread(&s, |s, cortex| {
        Box::pin(async move {
            let rows: Vec<ConnectionSummary> = cortex
                .store()
                .read(&Account::Service, async |tx| {
                    Ok(tx
                        .query(
                            "SELECT c.id, c.name, c.engine, c.comment, to_json(t.tested_at) #>> '{}', t.passed, t.source_version \
                             FROM cortex.workspace_connections c LEFT JOIN LATERAL (SELECT tested_at, passed, source_version \
                             FROM cortex.connection_tests WHERE connection = c.id ORDER BY tested_at DESC, id DESC LIMIT 1) t ON true \
                             ORDER BY c.name",
                            &[],
                        )
                        .await?
                        .iter()
                        .map(|r| ConnectionSummary {
                            id: r.get(0),
                            name: r.get(1),
                            engine: r.get(2),
                            comment: r.get(3),
                            points_to: None,
                            values: Vec::new(),
                            secrets: Vec::new(),
                            last_test: r.get::<_, Option<String>>(4).map(|tested_at| ConnectionLastTest {
                                tested_at,
                                passed: r.get(5),
                                source_version: r.get(6),
                            }),
                        })
                        .collect())
                })
                .await?;
            let mut by_engine: BTreeMap<String, Vec<Uuid>> = BTreeMap::new();
            for c in &rows {
                by_engine.entry(c.engine.clone()).or_default().push(c.id);
            }
            let mut saved = BTreeMap::new();
            for (engine, ids) in by_engine {
                let Some(live) = s.registry.get(&engine).and_then(|e| e.live()) else {
                    continue;
                };
                for one in live.saved(cortex.store(), &ids).await.map_err(engine_refusal)? {
                    saved.insert(one.connection, one);
                }
            }
            let mut out = Vec::with_capacity(rows.len());
            for mut c in rows {
                if let Some(one) = saved.remove(&c.id) {
                    c.points_to = Some(one.points_to);
                    c.values = one.values.iter().map(Into::into).collect();
                    for (secret, kept) in &one.secrets {
                        let has_value = match kept {
                            Kept::Keychain { .. } => keychain_secrets::holds(c.id, secret).await,
                            Kept::Env { name } => std::env::var_os(name).is_some(),
                        };
                        c.secrets.push(SecretKept {
                            secret: secret.clone(),
                            kept: kept.as_str().to_string(),
                            has_value,
                        });
                    }
                }
                out.push(c);
            }
            Ok(Json(out))
        })
    })
    .await
}

/// Saves a connection through its engine: a new one, or the one given (keeping its engine).
async fn save(s: &Arc<Server>, connection: Option<Uuid>, new: NewConnection) -> Result<ConnectionSaved, ApiError> {
    on_thread(s, move |s, cortex| {
        Box::pin(async move {
            if let Some(id) = connection {
                let engine = engine_of(&cortex, id).await?;
                if engine != new.engine {
                    return Err(ApiError::new(
                        StatusCode::CONFLICT,
                        format!("the connection is of the engine {engine}: a connection keeps its engine"),
                    ));
                }
            }
            let live = live_of(&s, &new.engine)?;
            let values: Vec<FieldValue> = new.values.into_iter().map(Into::into).collect();
            let id = live
                .save(cortex.store(), connection, &new.name, new.comment.as_deref(), &values)
                .await
                .map_err(engine_refusal)?;
            Ok(ConnectionSaved { id })
        })
    })
    .await
}

/// Adds a connection: its engine checks the values against its form and writes it; a value refused is named by its
/// field.
#[utoipa::path(post, path = "/api/connections", request_body = NewConnection,
    responses((status = 200, body = ConnectionSaved), (status = 422, body = crate::Refusal), (status = 409, body = crate::Refusal)))]
pub(crate) async fn add_connection(
    State(s): State<Arc<Server>>,
    JsonBody(new): JsonBody<NewConnection>,
) -> Result<Json<ConnectionSaved>, ApiError> {
    Ok(Json(save(&s, None, new).await?))
}

/// Changes a connection, as adding one does.
#[utoipa::path(put, path = "/api/connections/{connection}", request_body = NewConnection,
    params(("connection" = Uuid, Path, description = "the connection")),
    responses((status = 200, body = ConnectionSaved), (status = 404, body = crate::Refusal), (status = 422, body = crate::Refusal), (status = 409, body = crate::Refusal)))]
pub(crate) async fn change_connection(
    State(s): State<Arc<Server>>,
    Path(connection): Path<Uuid>,
    JsonBody(new): JsonBody<NewConnection>,
) -> Result<Json<ConnectionSaved>, ApiError> {
    Ok(Json(save(&s, Some(connection), new).await?))
}

/// Removes a connection through its engine, and then the keychain's entries of every secret its form names. While a
/// read of it runs, the database refuses, naming the read.
#[utoipa::path(delete, path = "/api/connections/{connection}",
    params(("connection" = Uuid, Path, description = "the connection")),
    responses((status = 204), (status = 404, body = crate::Refusal), (status = 409, body = crate::Refusal)))]
pub(crate) async fn remove_connection(
    State(s): State<Arc<Server>>,
    Path(connection): Path<Uuid>,
) -> Result<StatusCode, ApiError> {
    on_thread(&s, move |s, cortex| {
        Box::pin(async move {
            let engine = engine_of(&cortex, connection).await?;
            let live = live_of(&s, &engine)?;
            let secrets = live.remove(cortex.store(), connection).await.map_err(engine_refusal)?;
            for secret in secrets {
                keychain_secrets::remove(connection, &secret)
                    .await
                    .map_err(|e| ApiError::new(StatusCode::INTERNAL_SERVER_ERROR, e))?;
            }
            Ok(StatusCode::NO_CONTENT)
        })
    })
    .await
}

/// Keeps a connection's secret in the keychain: the only route that takes a secret, for a secret its engine's form has
/// and its connection keeps in the keychain; nothing returns one.
#[utoipa::path(put, path = "/api/connections/{connection}/secrets/{secret}", request_body = Secret,
    params(("connection" = Uuid, Path, description = "the connection"), ("secret" = String, Path, description = "the secret's key in the engine's form")),
    responses((status = 204), (status = 404, body = crate::Refusal), (status = 409, body = crate::Refusal)))]
pub(crate) async fn keep_secret(
    State(s): State<Arc<Server>>,
    Path((connection, secret)): Path<(Uuid, String)>,
    JsonBody(given): JsonBody<Secret>,
) -> Result<StatusCode, ApiError> {
    on_thread(&s, move |s, cortex| {
        Box::pin(async move {
            let engine = engine_of(&cortex, connection).await?;
            let live = live_of(&s, &engine)?;
            if !live
                .connection_fields()
                .iter()
                .any(|f| f.key == secret && f.kind == FieldKind::Secret)
            {
                return Err(ApiError::new(
                    StatusCode::NOT_FOUND,
                    format!("the engine {engine}'s form has no secret {secret}"),
                ));
            }
            let saved = live
                .saved(cortex.store(), &[connection])
                .await
                .map_err(engine_refusal)?;
            let kept = saved
                .iter()
                .flat_map(|c| c.secrets.iter())
                .find(|(key, _)| *key == secret)
                .map(|(_, kept)| kept.clone());
            match kept {
                Some(Kept::Keychain { .. }) => {}
                Some(Kept::Env { name }) => {
                    return Err(ApiError::new(
                        StatusCode::CONFLICT,
                        format!(
                            "this connection keeps its {secret} in the environment variable {name}, not the keychain"
                        ),
                    ));
                }
                None => {
                    return Err(ApiError::new(
                        StatusCode::CONFLICT,
                        format!("this connection names no {secret}"),
                    ));
                }
            }
            keychain_secrets::write(connection, &secret, given.value)
                .await
                .map_err(|e| ApiError::new(StatusCode::INTERNAL_SERVER_ERROR, e))?;
            Ok(StatusCode::NO_CONTENT)
        })
    })
    .await
}

/// Tests a connection: its engine's five steps, each after a failed one skipped, kept whole as the app writes it.
#[utoipa::path(post, path = "/api/connections/{connection}/test",
    params(("connection" = Uuid, Path, description = "the connection")),
    responses((status = 200, body = ConnectionTest), (status = 404, body = crate::Refusal), (status = 409, body = crate::Refusal)))]
pub(crate) async fn test_connection(
    State(s): State<Arc<Server>>,
    Path(connection): Path<Uuid>,
) -> Result<Json<ConnectionTest>, ApiError> {
    on_thread(&s, move |s, cortex| {
        Box::pin(async move {
            let engine_id = engine_of(&cortex, connection).await?;
            let live = live_of(&s, &engine_id)?;
            let source = saved_source(connection, 1);
            let steps = live.test(cortex.store(), &source).await;
            let passed = passed(&steps);
            // the version the source gave, asked of it when the test reached it (a test step says it in words)
            let reached = steps
                .iter()
                .any(|t| t.step == TestStepKind::Version && matches!(t.outcome, schema_forge_engine::Outcome::Passed));
            let source_version = match s.registry.get(&engine_id) {
                Some(engine) if reached => engine.probe(cortex.store(), &source).await.ok().map(|p| p.version),
                _ => None,
            };
            let views: Vec<TestStepView> = steps.iter().map(Into::into).collect();
            let tested_at: String = cortex
                .store()
                .write(&Account::Service, async |tx| {
                    let row = tx
                        .query_one(
                            "INSERT INTO cortex.connection_tests (connection, passed, source_version) VALUES ($1, $2, $3) \
                             RETURNING id, to_json(tested_at) #>> '{}'",
                            &[&connection, &passed, &source_version],
                        )
                        .await?;
                    let test: Uuid = row.get(0);
                    for (i, step) in views.iter().enumerate() {
                        let position = i32::try_from(i + 1).unwrap_or(i32::MAX);
                        tx.execute(
                            "INSERT INTO cortex.connection_test_steps (test, position, step, outcome, said) VALUES ($1, $2, $3, $4, $5)",
                            &[&test, &position, &step.step, &step.outcome, &step.said],
                        )
                        .await?;
                    }
                    Ok(row.get(1))
                })
                .await?;
            Ok(Json(ConnectionTest {
                tested_at,
                passed,
                source_version,
                steps: views,
            }))
        })
    })
    .await
}

/// What a connection's source holds, read from its catalog, with what each object needs.
#[utoipa::path(get, path = "/api/connections/{connection}/inventory",
    params(("connection" = Uuid, Path, description = "the connection")),
    responses((status = 200, body = InventoryView), (status = 404, body = crate::Refusal), (status = 409, body = crate::Refusal)))]
pub(crate) async fn inventory(
    State(s): State<Arc<Server>>,
    Path(connection): Path<Uuid>,
) -> Result<Json<InventoryView>, ApiError> {
    on_thread(&s, move |s, cortex| {
        Box::pin(async move {
            let engine = engine_of(&cortex, connection).await?;
            let live = live_of(&s, &engine)?;
            let inventory = live
                .inventory(cortex.store(), &saved_source(connection, 1))
                .await
                .map_err(engine_refusal)?;
            let names = kinds_of(&cortex, &engine).await?;
            Ok(Json(InventoryView::of(&inventory, &names)))
        })
    })
    .await
}
