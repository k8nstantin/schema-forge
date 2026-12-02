//! `schema-forge serve` against a real `schema_forge` (tasks SF-158 and SF-88, step 5): the store
//! `python3 tools/app/app_proofs.py` installs and names in `SF_TEST_*`. Requests go to the router without a network; the
//! websocket's tests run the server on a free port and connect to it. Each test works in a design and a connection of
//! its own. The keychain is keyring-core's mock store, and the engine the test's own (the server's tests have no MySQL
//! server; the browser proofs have).

use std::collections::{BTreeMap, HashMap};
use std::path::Path;
use std::sync::{Arc, Mutex, Once};
use std::time::{Duration, Instant};

use async_trait::async_trait;
use axum::body::Body;
use axum::http::{Method, Request, StatusCode};
use futures_util::StreamExt;
use http_body_util::BodyExt;
use schema_forge_core::{Cortex, DIED, Design, DesignId, NewDesign, ReadInto, ReadRequest, Turn, TurnKind};
use schema_forge_engine::{
    BodyLink, Choice, ConnectionField, Engine, EngineError, Evidence, Fidelity, FieldKind, FieldValue, ImportReport,
    Inventory, InventoryObject, Kept, LinkVerb, Live, Location, Mapped, Need, NoProgress, Outcome, Probe, ReadEvent,
    ReadProgress, ReadScope, ReadStepDecl, Registry, SavedConnection, Source, StepState, TestStep, TestStepKind, Value,
    completed,
};
use schema_forge_server::{KEYCHAIN_SERVICE, Ring, Server, keychain_account};
use schema_forge_store::{Account, Accounts, Endpoint, Store};
use serde_json::{Value as Json, json};
use tokio::sync::{Notify, broadcast};
use tower::ServiceExt;
use uuid::Uuid;

const HOST: &str = "127.0.0.1:7410";
const ORIGIN: &str = "http://127.0.0.1:7410";

fn env(name: &str) -> String {
    std::env::var(name).unwrap_or_else(|_| panic!("{name} is not set: run python3 tools/app/app_proofs.py"))
}

fn store() -> Store {
    let accounts = Accounts::read(Path::new(&env("SF_TEST_ACCOUNTS"))).expect("the accounts file");
    Store::new(
        Endpoint::new(env("SF_TEST_HOST"), env("SF_TEST_PORT").parse().expect("SF_TEST_PORT")),
        accounts,
    )
}

fn cortex() -> Cortex {
    Cortex::new(store())
}

/// keyring-core's mock store as the keychain, once for the whole run.
fn mock_keychain() {
    static ONCE: Once = Once::new();
    ONCE.call_once(|| keyring_core::set_default_store(keyring_core::mock::Store::new().expect("the mock keychain")));
}

/// What the test engine's import does.
#[derive(Clone, Copy, PartialEq, Eq)]
enum Imports {
    /// Tells its two steps, the first sending sixty statements over a second, and stores nothing.
    Tells,
    /// Starts its first step, then waits for the test's word before it ends.
    Waits,
    /// Starts its first step, waits for the test's word, then ends its own turn, so the read's commit never lands.
    WaitsThenEndsTheTurn,
}

/// An engine of the test's own, its id one the cortex declares: its SQL for an object is the object's id, its one body
/// fact orders reads customers, and its live part keeps its connections' values in memory, signs in with the secret
/// `right`, and reads as `imports` says.
struct Writer {
    imports: Imports,
    gate: Arc<Notify>,
    right: String,
    saved: Mutex<HashMap<Uuid, Vec<FieldValue>>>,
}

impl Writer {
    fn new(imports: Imports, gate: Arc<Notify>, right: &str) -> Writer {
        Writer {
            imports,
            gate,
            right: right.into(),
            saved: Mutex::new(HashMap::new()),
        }
    }
}

fn event(step: &str, state: StepState, statement: Option<String>, statements: u32) -> ReadEvent {
    ReadEvent {
        step: step.into(),
        state,
        statement,
        statements,
        counts: Vec::new(),
        why: None,
    }
}

fn engine_account() -> Account {
    Account::Plugin("engine_mysql".into())
}

#[async_trait]
impl Engine for Writer {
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
            account: "test@%".into(),
        })
    }
    async fn import(
        &self,
        store: &Store,
        _: &Source,
        _: &ReadScope,
        progress: &dyn ReadProgress,
        _: Uuid,
        turn: Uuid,
    ) -> Result<ImportReport, EngineError> {
        progress.event(event("version", StepState::Started, None, 0));
        match self.imports {
            Imports::Tells => {
                for i in 1..=60 {
                    progress.event(event("version", StepState::Sent, Some(format!("SELECT {i}")), i));
                    tokio::time::sleep(Duration::from_millis(17)).await;
                }
                let mut done = event("version", StepState::Done, None, 60);
                done.counts = vec![("tables".into(), 2)];
                progress.event(done);
                progress.event(event("definitions", StepState::Started, None, 0));
                progress.event(event(
                    "definitions",
                    StepState::Sent,
                    Some("SHOW CREATE TABLE orders".into()),
                    1,
                ));
                progress.event(event("definitions", StepState::Done, None, 1));
            }
            Imports::Waits => {
                self.gate.notified().await;
                progress.event(event("version", StepState::Done, None, 0));
            }
            Imports::WaitsThenEndsTheTurn => {
                self.gate.notified().await;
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
            }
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
    async fn write_object(&self, _: &Store, _: Uuid, object: Uuid) -> Result<String, EngineError> {
        Ok(format!("-- {object}\n"))
    }
    async fn write_objects(&self, store: &Store, design: Uuid) -> Result<BTreeMap<Uuid, String>, EngineError> {
        let ids: Vec<Uuid> = store
            .read(&Account::Reader, async |tx| {
                Ok(tx
                    .query("SELECT id FROM cortex.objects WHERE design = $1", &[&design])
                    .await?
                    .iter()
                    .map(|r| r.get(0))
                    .collect())
            })
            .await
            .map_err(|e| EngineError::Source(e.to_string()))?;
        Ok(ids.into_iter().map(|id| (id, format!("-- {id}\n"))).collect())
    }
    /// One fact per design: orders reads customers, read from a body of one line.
    async fn read_links(&self, store: &Store, design: Uuid) -> Result<Vec<BodyLink>, EngineError> {
        let named: Vec<(String, Uuid)> = store
            .read(&Account::Reader, async |tx| {
                Ok(tx
                    .query("SELECT name, id FROM cortex.objects WHERE design = $1", &[&design])
                    .await?
                    .iter()
                    .map(|r| (r.get(0), r.get(1)))
                    .collect())
            })
            .await
            .map_err(|e| EngineError::Source(e.to_string()))?;
        let id = |name: &str| named.iter().find(|(n, _)| n == name).map(|(_, id)| *id);
        Ok(match (id("orders"), id("customers")) {
            (Some(orders), customers) => vec![BodyLink {
                object: orders,
                verb: LinkVerb::Reads,
                target: customers,
                target_namespace: Some("shop".into()),
                target_name: Some("customers".into()),
                pattern: None,
                evidence: Some(Evidence {
                    line: 1,
                    statement: "SELECT * FROM customers".into(),
                }),
            }],
            _ => Vec::new(),
        })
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

fn text(values: &[FieldValue], key: &str) -> Option<String> {
    values.iter().find(|v| v.key == key).map(|v| match &v.value {
        Value::Text(t) | Value::Choice(t) => t.clone(),
        Value::Number(n) => n.to_string(),
    })
}

#[async_trait]
impl Live for Writer {
    fn connection_fields(&self) -> Vec<ConnectionField> {
        let field = |key: &str, kind: FieldKind| ConnectionField {
            key: key.into(),
            label: key.into(),
            kind,
            default: None,
            help: String::new(),
            required: false,
            shown_when: None,
        };
        let mut env = field("password_env", FieldKind::Text);
        env.shown_when = Some(("password_kept".into(), "env".into()));
        vec![
            field("host", FieldKind::Text),
            field(
                "password_kept",
                FieldKind::OneOf(vec![
                    Choice {
                        value: "keychain".into(),
                        label: "the keychain".into(),
                    },
                    Choice {
                        value: "env".into(),
                        label: "an environment variable".into(),
                    },
                ]),
            ),
            env,
            field("password", FieldKind::Secret),
        ]
    }
    async fn save(
        &self,
        store: &Store,
        connection: Option<Uuid>,
        name: &str,
        comment: Option<&str>,
        values: &[FieldValue],
    ) -> Result<Uuid, EngineError> {
        if text(values, "host").is_none_or(|h| h.is_empty()) {
            return Err(EngineError::Refused {
                field: "host".into(),
                why: "a host is needed".into(),
            });
        }
        let (name, comment) = (name.to_string(), comment.map(str::to_string));
        let id = store
            .write(&engine_account(), async move |tx| {
                Ok(match connection {
                    None => tx
                        .query_one(
                            "INSERT INTO cortex.workspace_connections (name, engine, comment) VALUES ($1, 'mysql', $2) RETURNING id",
                            &[&name, &comment],
                        )
                        .await?
                        .get::<_, Uuid>(0),
                    Some(id) => {
                        tx.execute(
                            "UPDATE cortex.workspace_connections SET name = $2, comment = $3 WHERE id = $1",
                            &[&id, &name, &comment],
                        )
                        .await?;
                        id
                    }
                })
            })
            .await?;
        self.saved.lock().expect("the lock").insert(id, values.to_vec());
        Ok(id)
    }
    async fn saved(&self, _: &Store, connections: &[Uuid]) -> Result<Vec<SavedConnection>, EngineError> {
        let saved = self.saved.lock().expect("the lock");
        Ok(connections
            .iter()
            .filter_map(|id| saved.get(id).map(|values| (id, values)))
            .map(|(id, values)| SavedConnection {
                connection: *id,
                points_to: format!("test@{}", text(values, "host").unwrap_or_default()),
                values: values.clone(),
                secrets: vec![(
                    "password".into(),
                    if text(values, "password_kept").as_deref() == Some("env") {
                        Kept::Env {
                            name: text(values, "password_env").unwrap_or_default(),
                        }
                    } else {
                        Kept::Keychain {
                            secret: "password".into(),
                        }
                    },
                )],
            })
            .collect())
    }
    async fn remove(&self, store: &Store, connection: Uuid) -> Result<Vec<String>, EngineError> {
        store
            .write(&engine_account(), async move |tx| {
                tx.execute("DELETE FROM cortex.workspace_connections WHERE id = $1", &[&connection])
                    .await?;
                Ok(())
            })
            .await?;
        self.saved.lock().expect("the lock").remove(&connection);
        Ok(vec!["password".into()])
    }
    async fn test(&self, _: &Store, source: &Source) -> Vec<TestStep> {
        let step = |step, outcome, said: &str| TestStep {
            step,
            outcome,
            said: said.into(),
        };
        let Location::Saved(id) = source.location else {
            return completed(vec![step(TestStepKind::Reach, Outcome::Failed, "no saved connection")]);
        };
        let given = source
            .secrets
            .secret(
                Some(id),
                &Kept::Keychain {
                    secret: "password".into(),
                },
            )
            .await;
        let signed_in = given.is_ok_and(|g| {
            use schema_forge_engine::ExposeSecret;
            g.expose_secret() == self.right
        });
        let mut ran = vec![
            step(TestStepKind::Reach, Outcome::Passed, "the source answered"),
            step(TestStepKind::Secure, Outcome::Warned, "the connection is not encrypted"),
        ];
        if !signed_in {
            ran.push(step(
                TestStepKind::SignIn,
                Outcome::Failed,
                "the source refused the password",
            ));
            return completed(ran);
        }
        ran.push(step(TestStepKind::SignIn, Outcome::Passed, "signed in as test@%"));
        ran.push(step(TestStepKind::Version, Outcome::Passed, "8.0.46, declared as 8.0"));
        ran.push(step(TestStepKind::Rights, Outcome::Passed, "every kind can be read"));
        completed(ran)
    }
    async fn inventory(&self, _: &Store, _: &Source) -> Result<Inventory, EngineError> {
        Ok(Inventory {
            version: "8.0".into(),
            flavor: "mysql".into(),
            kinds: vec!["mysql/table".into()],
            namespaces: vec!["shop".into()],
            objects: vec![InventoryObject {
                namespace: Some("shop".into()),
                name: "orders".into(),
                kind: "mysql/table".into(),
                needs: vec![Need {
                    namespace: Some("shop".into()),
                    name: "customers".into(),
                    kind: "mysql/table".into(),
                    why: "its foreign key fk_orders_customers refers to customers".into(),
                    keeps_by_name: true,
                }],
                parent: None,
            }],
        })
    }
    fn read_steps(&self, _: &str) -> Vec<ReadStepDecl> {
        ["version", "definitions"]
            .iter()
            .map(|id| ReadStepDecl {
                id: (*id).into(),
                name: format!("the {id}"),
                gathers: format!("what the {id} gathers"),
                why: format!("why the {id}"),
            })
            .collect()
    }
    fn limits(&self, connections: usize) -> Vec<String> {
        vec![format!("at most {connections} connections at once")]
    }
}

/// A server over the test's own engine, its pages at 127.0.0.1:7410.
fn server_with(imports: Imports, gate: Arc<Notify>, right: &str, cortex: Cortex) -> Arc<Server> {
    mock_keychain();
    Server::new(
        cortex,
        Registry::new().with(Box::new(Writer::new(imports, gate, right))),
        "127.0.0.1",
        7410,
    )
}

fn server() -> Arc<Server> {
    server_with(Imports::Tells, Arc::new(Notify::new()), "right", cortex())
}

/// A design with a namespace, two tables and their columns, written as an import turn and committed.
async fn design(c: &Cortex) -> (Design, Uuid) {
    let d = c
        .create_design(&NewDesign {
            name: format!("s_{}", Uuid::now_v7().simple()),
            engine: "mysql".into(),
            version: "8.0".into(),
            flavor: "mysql".into(),
            comment: None,
        })
        .await
        .expect("a design");
    let t = c
        .open_turn(&Account::Service, d.id, d.main, TurnKind::Import, "test", None)
        .await
        .expect("a turn");
    let id = d.id;
    let (_, orders) = c
        .operate(&Account::Service, &t, "import", "the shop", async |tx, _| {
            let ns: Uuid = tx
                .query_one(
                    "INSERT INTO cortex.namespaces (design, name, position) VALUES ($1, 'shop', 1) RETURNING id",
                    &[&id],
                )
                .await?
                .get(0);
            let mut orders = Uuid::nil();
            for (i, name) in ["orders", "customers"].iter().enumerate() {
                let position = i32::try_from(i + 1).unwrap_or(1);
                let object: Uuid = tx
                    .query_one(
                        "INSERT INTO cortex.objects (design, engine, namespace, kind, name, position) \
                         VALUES ($1, 'mysql', $2, 'table', $3, $4::int4) RETURNING id",
                        &[&id, &ns, name, &position],
                    )
                    .await?
                    .get(0);
                tx.execute(
                    "INSERT INTO cortex.columns (design, object, position, name, type, nullable) VALUES ($1, $2, 1, 'id', 'int', false)",
                    &[&id, &object],
                )
                .await?;
                if *name == "orders" {
                    orders = object;
                }
            }
            Ok(orders)
        })
        .await
        .expect("the import");
    c.commit(&Account::Service, &t, Some("imported"))
        .await
        .expect("committed");
    (d, orders)
}

/// A committed turn adding a namespace.
async fn add(c: &Cortex, d: &Design, name: &str, position: i32) -> Turn {
    let t = c
        .open_turn(&Account::Service, d.id, d.main, TurnKind::Edit, "another session", None)
        .await
        .expect("a turn");
    let id = d.id;
    c.operate(&Account::Service, &t, "add_namespace", name, async |tx, _| {
        tx.execute(
            "INSERT INTO cortex.namespaces (design, name, position) VALUES ($1, $2, $3::int4)",
            &[&id, &name, &position],
        )
        .await?;
        Ok(())
    })
    .await
    .expect("an operation");
    c.commit(&Account::Service, &t, None).await.expect("committed");
    c.turn(t.id).await.expect("the turn")
}

/// A request from the server's own page: its Host and Origin, and a JSON body when one is given.
fn request(method: Method, path: &str, body: Option<&Json>) -> Request<Body> {
    let builder = Request::builder()
        .method(method)
        .uri(path)
        .header("host", HOST)
        .header("origin", ORIGIN);
    match body {
        Some(body) => builder
            .header("content-type", "application/json")
            .body(Body::from(body.to_string())),
        None => builder.body(Body::empty()),
    }
    .expect("a request")
}

async fn answer(s: &Arc<Server>, request: Request<Body>) -> (StatusCode, Json) {
    let response = s.router().oneshot(request).await.expect("an answer");
    let status = response.status();
    let bytes = response.into_body().collect().await.expect("a body").to_bytes();
    let body = serde_json::from_slice(&bytes).unwrap_or_else(|_| Json::String(String::from_utf8_lossy(&bytes).into()));
    (status, body)
}

async fn call(s: &Arc<Server>, method: Method, path: &str, body: Option<&Json>) -> (StatusCode, Json) {
    answer(s, request(method, path, body)).await
}

async fn get(s: &Arc<Server>, path: &str) -> (StatusCode, Json) {
    call(s, Method::GET, path, None).await
}

/// A GET from the server's own page at `origin` (a server on another port).
async fn get_from(s: &Arc<Server>, path: &str, origin: &str) -> (StatusCode, Json) {
    let host = origin.trim_start_matches("http://");
    let request = Request::get(path)
        .header("host", host)
        .header("origin", origin)
        .body(Body::empty())
        .expect("a request");
    answer(s, request).await
}

/// Waits for the bell to ring a design's turn through the server, which then holds it.
async fn rung(rings: &mut broadcast::Receiver<Ring>, design: DesignId, seq: i32) {
    tokio::time::timeout(Duration::from_secs(10), async {
        loop {
            if let Ok(Ring::Committed { design: d, seq: s }) = rings.recv().await
                && d == design.0
                && s >= seq
            {
                return;
            }
        }
    })
    .await
    .unwrap_or_else(|_| panic!("no ring of turn {seq} of design {design}"));
}

/// A connection saved through the API, its password kept in the keychain.
async fn connection(s: &Arc<Server>) -> Uuid {
    let name = format!("c_{}", Uuid::now_v7().simple());
    let (status, saved) = call(
        s,
        Method::POST,
        "/api/connections",
        Some(&json!({"name": name, "engine": "mysql", "comment": "the test's",
            "values": [{"key": "host", "value": {"type": "text", "value": "db.example"}},
                       {"key": "password_kept", "value": {"type": "choice", "value": "keychain"}}]})),
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{saved}");
    saved["id"].as_str().expect("its id").parse().expect("a uuid")
}

/// A read of everything from a connection into a new design, started through the API.
async fn start_read(s: &Arc<Server>, connection: Uuid) -> (StatusCode, Json) {
    call(
        s,
        Method::POST,
        "/api/reads",
        Some(
            &json!({"design_name": format!("r_{}", Uuid::now_v7().simple()), "design": null, "connection": connection,
            "everything": true, "kinds": [], "objects": [], "connections": 2}),
        ),
    )
    .await
}

/// Asks for a read's view until it has ended.
async fn ended(s: &Arc<Server>, read: &str) -> Json {
    tokio::time::timeout(Duration::from_secs(20), async {
        loop {
            let (_, view) = get(s, &format!("/api/reads/{read}")).await;
            if view["outcome"] != "running" {
                return view;
            }
            tokio::time::sleep(Duration::from_millis(50)).await;
        }
    })
    .await
    .expect("the read ended")
}

/// The server on a free port of its own, answering; its address.
async fn listening(s: &Arc<Server>, listener: tokio::net::TcpListener) {
    let router = s.router();
    tokio::spawn(async move { axum::serve(listener, router).await });
}

/// A websocket to the bell of a server on `port`, from its own page.
async fn bell(
    port: u16,
) -> tokio_tungstenite::WebSocketStream<tokio_tungstenite::MaybeTlsStream<tokio::net::TcpStream>> {
    let mut request = tokio_tungstenite::tungstenite::client::IntoClientRequest::into_client_request(format!(
        "ws://127.0.0.1:{port}/api/bell"
    ))
    .expect("a request");
    request
        .headers_mut()
        .insert("origin", format!("http://127.0.0.1:{port}").parse().expect("a header"));
    tokio_tungstenite::connect_async(request)
        .await
        .expect("the websocket")
        .0
}

#[tokio::test]
#[ignore = "needs a store in a container: python3 tools/app/app_proofs.py runs it"]
async fn every_route_answers_for_a_design_written_as_an_import_turn_as_its_openapi_describes_it() {
    let s = server();
    let (d, orders) = design(&cortex()).await;
    let id = d.id.0;
    let (status, doc) = get(&s, "/api/openapi.json").await;
    assert_eq!(status, StatusCode::OK);
    for path in [
        "/api/designs",
        "/api/designs/{design}",
        "/api/designs/{design}/changes",
        "/api/designs/{design}/shape",
        "/api/designs/{design}/objects/{object}/sql",
        "/api/designs/{design}/links",
        "/api/designs/{design}/impact/{object}",
        "/api/designs/{design}/canvas",
        "/api/bell",
    ] {
        assert!(doc["paths"].get(path).is_some(), "the OpenAPI describes {path}");
    }
    for schema in [
        "DesignSummary",
        "DesignView",
        "Changes",
        "Shape",
        "ObjectSql",
        "CanvasChange",
        "Committed",
        "Ring",
        "Links",
        "LinkRow",
        "Impact",
    ] {
        assert!(
            doc["components"]["schemas"].get(schema).is_some(),
            "the OpenAPI describes {schema}"
        );
    }
    let (status, list) = get(&s, "/api/designs").await;
    assert_eq!(status, StatusCode::OK);
    let mine = list
        .as_array()
        .expect("a list")
        .iter()
        .find(|x| x["id"] == id.to_string())
        .expect("the design listed");
    assert_eq!(mine["seq"], 1);
    let (status, view) = get(&s, &format!("/api/designs/{id}")).await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(view["summary"]["seq"], 1);
    assert_eq!(view["namespaces"].as_array().map(Vec::len), Some(1));
    assert_eq!(view["objects"].as_array().map(Vec::len), Some(2));
    assert_eq!(view["columns"].as_array().map(Vec::len), Some(2));
    // every table the OpenAPI names for the view is in the answer
    for field in doc["components"]["schemas"]["DesignView"]["properties"]
        .as_object()
        .expect("its fields")
        .keys()
    {
        assert!(view.get(field).is_some(), "the view has {field}");
    }
    let (status, changes) = get(&s, &format!("/api/designs/{id}/changes?after=1")).await;
    assert_eq!(
        (status, changes["answer"].as_str(), changes["seq"].as_i64()),
        (StatusCode::OK, Some("changes"), Some(1))
    );
    let (status, shape) = get(&s, &format!("/api/designs/{id}/shape")).await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(
        shape["families"][0]["name"], "shop",
        "a namespace of twelve tables or fewer is one family"
    );
    let (status, sql) = get(&s, &format!("/api/designs/{id}/objects/{orders}/sql")).await;
    assert_eq!(
        (status, sql["sql"].as_str()),
        (StatusCode::OK, Some(format!("-- {orders}\n").as_str()))
    );
    let (status, _) = get(&s, &format!("/api/designs/{}", Uuid::now_v7())).await;
    assert_eq!(status, StatusCode::NOT_FOUND);
}

#[tokio::test]
#[ignore = "needs a store in a container: python3 tools/app/app_proofs.py runs it"]
async fn a_turn_committed_by_another_session_reaches_the_websocket_and_the_next_answer() {
    let c = cortex();
    let (d, _) = design(&c).await;
    let listener = tokio::net::TcpListener::bind(("127.0.0.1", 0)).await.expect("a port");
    let port = listener.local_addr().expect("its address").port();
    mock_keychain();
    let s = Server::new(cortex(), Registry::new(), "127.0.0.1", port);
    tokio::spawn(s.clone().follow_bell());
    listening(&s, listener).await;
    let origin = format!("http://127.0.0.1:{port}");
    // the design held before the turn lands
    assert_eq!(
        get_from(&s, &format!("/api/designs/{}", d.id), &origin).await.1["summary"]["seq"],
        1
    );
    tokio::time::sleep(Duration::from_millis(500)).await;
    let mut socket = bell(port).await;
    let turn = add(&c, &d, "billing", 2).await;
    // the bell rings every design's turns, the other tests' too: this design's ring is waited for
    let seq = tokio::time::timeout(Duration::from_secs(10), async {
        loop {
            let message = socket.next().await.expect("a message").expect("no error");
            let ring: Ring = serde_json::from_str(message.to_text().expect("text")).expect("a Ring");
            if let Ring::Committed { design, seq } = ring
                && design == d.id.0
            {
                return seq;
            }
        }
    })
    .await
    .expect("this design's ring within ten seconds");
    assert_eq!(Some(seq), turn.seq);
    let view = get_from(&s, &format!("/api/designs/{}", d.id), &origin).await.1;
    assert_eq!(view["summary"]["seq"], 2);
    assert!(
        view["namespaces"]
            .as_array()
            .expect("namespaces")
            .iter()
            .any(|n| n["name"] == "billing")
    );
}

#[tokio::test]
#[ignore = "needs a store in a container: python3 tools/app/app_proofs.py runs it"]
async fn the_changes_after_a_number_are_exactly_the_rows_the_turns_after_it_changed_in_commit_order() {
    let c = cortex();
    let (d, _) = design(&c).await;
    let s = server();
    let mut rings = s.rings();
    tokio::spawn(s.clone().follow_bell());
    get(&s, &format!("/api/designs/{}", d.id)).await;
    tokio::time::sleep(Duration::from_millis(500)).await;
    add(&c, &d, "first", 2).await;
    add(&c, &d, "second", 3).await;
    rung(&mut rings, d.id, 3).await;
    let changes = get(&s, &format!("/api/designs/{}/changes?after=1", d.id)).await.1;
    assert_eq!(changes["answer"], "changes");
    assert_eq!(changes["seq"], 3);
    let got: Vec<(i64, String, String)> = changes["changes"]
        .as_array()
        .expect("changes")
        .iter()
        .map(|c| {
            (
                c["turn_seq"].as_i64().unwrap_or(0),
                c["action"].as_str().unwrap_or("").to_string(),
                c["row"]["row"]["name"].as_str().unwrap_or("").to_string(),
            )
        })
        .collect();
    assert_eq!(
        got,
        vec![
            (2, "insert".into(), "first".into()),
            (3, "insert".into(), "second".into())
        ]
    );
    let later = get(&s, &format!("/api/designs/{}/changes?after=2", d.id)).await.1;
    assert_eq!(
        later["changes"].as_array().map(Vec::len),
        Some(1),
        "only the turns after the number"
    );
}

#[tokio::test]
#[ignore = "needs a store in a container: python3 tools/app/app_proofs.py runs it"]
async fn changes_asked_after_a_number_older_than_memory_holds_answer_gap() {
    let c = cortex();
    let (d, _) = design(&c).await;
    add(&c, &d, "billing", 2).await;
    let s = server();
    // read at turn 2: the changes of turn 2 itself were never held
    get(&s, &format!("/api/designs/{}", d.id)).await;
    let gap = get(&s, &format!("/api/designs/{}/changes?after=1", d.id)).await.1;
    assert_eq!((gap["answer"].as_str(), gap["seq"].as_i64()), (Some("gap"), Some(2)));
    let none = get(&s, &format!("/api/designs/{}/changes?after=2", d.id)).await.1;
    assert_eq!(
        (none["answer"].as_str(), none["changes"].as_array().map(Vec::len)),
        (Some("changes"), Some(0))
    );
}

#[tokio::test]
#[ignore = "needs a store in a container: python3 tools/app/app_proofs.py runs it"]
async fn the_server_compiles_and_answers_without_the_canvas_built() {
    let s = server();
    let (status, page) = get(&s, "/").await;
    assert_eq!(status, StatusCode::OK);
    let built = Path::new(env!("CARGO_MANIFEST_DIR"))
        .join("../../canvas/dist/index.html")
        .exists();
    if !built {
        assert_eq!(page.as_str(), Some(schema_forge_server::NOT_BUILT));
    }
    // the API answers whether the canvas is built or not
    assert_eq!(get(&s, "/api/designs").await.0, StatusCode::OK);
}

#[tokio::test]
#[ignore = "needs a store in a container: python3 tools/app/app_proofs.py runs it"]
async fn a_request_from_another_origin_is_refused_before_any_read() {
    let s = server();
    let other = Request::get("/api/designs")
        .header("host", HOST)
        .header("origin", "http://elsewhere.example")
        .body(Body::empty())
        .expect("a request");
    assert_eq!(answer(&s, other).await.0, StatusCode::FORBIDDEN);
    // a browser that sends no Origin still says where the request came from
    let cross_site = Request::get("/api/designs")
        .header("host", HOST)
        .header("sec-fetch-site", "cross-site")
        .body(Body::empty())
        .expect("a request");
    assert_eq!(answer(&s, cross_site).await.0, StatusCode::FORBIDDEN);
    // a websocket always carries its Origin
    let no_origin = Request::get("/api/bell")
        .header("host", HOST)
        .body(Body::empty())
        .expect("a request");
    assert_eq!(answer(&s, no_origin).await.0, StatusCode::FORBIDDEN);
}

#[tokio::test]
#[ignore = "needs a store in a container: python3 tools/app/app_proofs.py runs it"]
async fn a_canvas_change_is_one_turn_of_kind_edit_and_undoing_it_removes_it_from_the_next_answer() {
    let c = cortex();
    let (d, orders) = design(&c).await;
    let s = server();
    let mut rings = s.rings();
    tokio::spawn(s.clone().follow_bell());
    get(&s, &format!("/api/designs/{}", d.id)).await;
    tokio::time::sleep(Duration::from_millis(500)).await;
    let note = json!({"change": "note", "object": orders, "namespace": null, "body": "check the totals"});
    let (status, committed) = call(&s, Method::POST, &format!("/api/designs/{}/canvas", d.id), Some(&note)).await;
    assert_eq!(status, StatusCode::OK, "{committed}");
    let seq = i32::try_from(committed["seq"].as_i64().expect("its number")).expect("an i32");
    rung(&mut rings, d.id, seq).await;
    let view = get(&s, &format!("/api/designs/{}", d.id)).await.1;
    let notes = view["pinned_notes"].as_array().expect("notes");
    assert_eq!(notes.len(), 1);
    assert_eq!(
        (notes[0]["body"].as_str(), notes[0]["author"].as_str()),
        (Some("check the totals"), Some("canvas"))
    );
    // one turn, of kind edit, by the canvas
    let turn = c
        .store()
        .read(&Account::Reader, async |tx| {
            Ok(tx
                .query_one(
                    "SELECT id, kind, author, (SELECT count(*) FROM cortex.operations o WHERE o.turn = t.id) \
                     FROM cortex.turns t WHERE design = $1 AND seq = $2",
                    &[&d.id, &seq],
                )
                .await?)
        })
        .await
        .expect("the turn");
    let (turn_id, kind, author, operations): (Uuid, String, String, i64) =
        (turn.get(0), turn.get(1), turn.get(2), turn.get(3));
    assert_eq!((kind.as_str(), author.as_str(), operations), ("edit", "canvas", 1));
    let made = c.turn(schema_forge_core::TurnId(turn_id)).await.expect("the turn");
    let undo = c.undo(&Account::Service, d.main, &made, "test").await.expect("undone");
    rung(&mut rings, d.id, undo.seq.expect("its number")).await;
    let view = get(&s, &format!("/api/designs/{}", d.id)).await.1;
    assert_eq!(
        view["pinned_notes"].as_array().map(Vec::len),
        Some(0),
        "the undone note is gone from the next answer"
    );
    // a pin, then the same table pinned again in the same drawing: one row, at the second place (the drawing's unique key
    // is deferrable, so the change cannot lean on ON CONFLICT; found by the canvas's browser proofs)
    let mut last = 0;
    for (x, y) in [(10.0, 20.0), (300.0, 400.0)] {
        let pin = json!({"change": "pin", "object": orders, "drawing": "family", "family": "shop", "centre": null, "x": x, "y": y});
        let (status, committed) = call(&s, Method::POST, &format!("/api/designs/{}/canvas", d.id), Some(&pin)).await;
        assert_eq!(status, StatusCode::OK, "{committed}");
        last = i32::try_from(committed["seq"].as_i64().expect("its number")).expect("an i32");
    }
    rung(&mut rings, d.id, last).await;
    let view = get(&s, &format!("/api/designs/{}", d.id)).await.1;
    let pins = view["layout_pins"].as_array().expect("pins");
    assert_eq!(pins.len(), 1, "one pin per table and drawing");
    assert_eq!(
        (pins[0]["x"].as_f64(), pins[0]["y"].as_f64()),
        (Some(300.0), Some(400.0))
    );
}

/// The turn a design's links were last written at, and when, as the store holds them (`insight.link_builds`).
async fn built(c: &Cortex, design: DesignId) -> Option<(i32, String)> {
    c.store()
        .read(&Account::Reader, async |tx| {
            Ok(tx
                .query_opt(
                    "SELECT seq, built_at::text FROM insight.link_builds WHERE design = $1",
                    &[&design.0],
                )
                .await?
                .map(|r| (r.get(0), r.get(1))))
        })
        .await
        .expect("the build")
}

/// The design's other table.
async fn customers(c: &Cortex, design: DesignId) -> Uuid {
    c.store()
        .read(&Account::Reader, async |tx| {
            Ok(tx
                .query_one(
                    "SELECT id FROM cortex.objects WHERE design = $1 AND name = 'customers'",
                    &[&design.0],
                )
                .await?
                .get(0))
        })
        .await
        .expect("customers")
}

/// A committed turn giving orders a foreign key to customers, and a dependency on it the engine declares as a read.
async fn key_and_dependency(c: &Cortex, d: &Design, orders: Uuid, customers: Uuid) -> i32 {
    let t = c
        .open_turn(&Account::Service, d.id, d.main, TurnKind::Edit, "another session", None)
        .await
        .expect("a turn");
    let id = d.id;
    c.operate(&Account::Service, &t, "edit", "a key and a dependency", async |tx, _| {
        tx.execute(
            "INSERT INTO cortex.constraints (design, object, position, kind, to_object) VALUES ($1, $2, 1, 'foreign', $3)",
            &[&id, &orders, &customers],
        )
        .await?;
        tx.execute(
            "INSERT INTO cortex.dependencies (design, object, uses, \"as\") VALUES ($1, $2, $3, 'reads')",
            &[&id, &orders, &customers],
        )
        .await?;
        Ok(())
    })
    .await
    .expect("an operation");
    c.commit(&Account::Service, &t, None).await.expect("committed");
    c.turn(t.id).await.expect("the turn").seq.expect("its number")
}

#[tokio::test]
#[ignore = "needs a store in a container: python3 tools/app/app_proofs.py runs it"]
async fn serve_writes_a_design_s_links_when_it_holds_it_and_again_after_a_turn_changes_its_model() {
    let c = cortex();
    let (d, orders) = design(&c).await;
    let s = server();
    let mut rings = s.rings();
    tokio::spawn(s.clone().follow_bell());
    assert_eq!(built(&c, d.id).await, None, "no links before they are asked for");
    let (status, links) = get(&s, &format!("/api/designs/{}/links", d.id)).await;
    assert_eq!(status, StatusCode::OK, "{links}");
    assert_eq!(links["seq"], 1);
    let rows = links["links"].as_array().expect("links");
    assert_eq!(rows.len(), 1, "the engine's one fact: {links}");
    assert_eq!(
        (
            rows[0]["object"].as_str(),
            rows[0]["verb"].as_str(),
            rows[0]["source"].as_str(),
            rows[0]["line"].as_i64(),
            rows[0]["statement"].as_str()
        ),
        (
            Some(orders.to_string().as_str()),
            Some("reads"),
            Some("body"),
            Some(1),
            Some("SELECT * FROM customers")
        )
    );
    assert_eq!(
        built(&c, d.id).await.map(|b| b.0),
        Some(1),
        "written at the turn they are current for"
    );
    // a turn that changes the model: the links are worked out again when next asked for
    tokio::time::sleep(Duration::from_millis(300)).await;
    let seq = add(&c, &d, "more", 2).await.seq.expect("its number");
    rung(&mut rings, d.id, seq).await;
    let (_, links) = get(&s, &format!("/api/designs/{}/links", d.id)).await;
    assert_eq!(links["seq"], seq);
    assert_eq!(built(&c, d.id).await.map(|b| b.0), Some(seq));
    // a turn that changes the model while no server follows the design: a server started after it works them out again
    let later = add(&c, &d, "later", 3).await.seq.expect("its number");
    let fresh = server();
    let (_, links) = get(&fresh, &format!("/api/designs/{}/links", d.id)).await;
    assert_eq!(links["seq"], later);
    assert_eq!(built(&c, d.id).await.map(|b| b.0), Some(later));
}

#[tokio::test]
#[ignore = "needs a store in a container: python3 tools/app/app_proofs.py runs it"]
async fn a_turn_changing_only_ui_s_rows_leaves_the_links_as_built() {
    let c = cortex();
    let (d, orders) = design(&c).await;
    let s = server();
    let mut rings = s.rings();
    tokio::spawn(s.clone().follow_bell());
    get(&s, &format!("/api/designs/{}/links", d.id)).await;
    let before = built(&c, d.id).await.expect("built");
    tokio::time::sleep(Duration::from_millis(300)).await;
    let note = json!({"change": "note", "object": orders, "namespace": null, "body": "a note"});
    let (status, committed) = call(&s, Method::POST, &format!("/api/designs/{}/canvas", d.id), Some(&note)).await;
    assert_eq!(status, StatusCode::OK, "{committed}");
    let seq = i32::try_from(committed["seq"].as_i64().expect("its number")).expect("an i32");
    rung(&mut rings, d.id, seq).await;
    let (_, links) = get(&s, &format!("/api/designs/{}/links", d.id)).await;
    assert_eq!(links["links"].as_array().map(Vec::len), Some(1));
    assert_eq!(
        built(&c, d.id).await,
        Some(before.clone()),
        "the links as built, not written again"
    );
    // and a server started afresh takes the links as written, since no turn since changed the model
    let fresh = server();
    get(&fresh, &format!("/api/designs/{}/links", d.id)).await;
    assert_eq!(built(&c, d.id).await, Some(before));
}

#[tokio::test]
#[ignore = "needs a store in a container: python3 tools/app/app_proofs.py runs it"]
async fn the_model_s_dependencies_and_foreign_keys_are_links_a_body_s_fact_winning_over_the_same_from_the_model() {
    let c = cortex();
    let (d, orders) = design(&c).await;
    let customers = customers(&c, d.id).await;
    key_and_dependency(&c, &d, orders, customers).await;
    let s = server();
    let (status, links) = get(&s, &format!("/api/designs/{}/links", d.id)).await;
    assert_eq!(status, StatusCode::OK, "{links}");
    let got: Vec<(String, String, String)> = links["links"]
        .as_array()
        .expect("links")
        .iter()
        .map(|l| {
            (
                l["verb"].as_str().unwrap_or_default().to_owned(),
                l["source"].as_str().unwrap_or_default().to_owned(),
                l["target_name"].as_str().unwrap_or_default().to_owned(),
            )
        })
        .collect();
    // the engine's read of customers wins over the dependency the model declares as the same read; the foreign key is
    // a link of its own
    assert_eq!(
        got,
        vec![
            ("reads".to_owned(), "body".to_owned(), "customers".to_owned()),
            ("references".to_owned(), "model".to_owned(), "customers".to_owned()),
        ]
    );
    // the impact walk, from the route: out of orders reaches customers; into customers comes orders
    let (status, out) = get(
        &s,
        &format!("/api/designs/{}/impact/{orders}?direction=out&depth=1", d.id),
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{out}");
    let nodes: Vec<(String, i64)> = out["nodes"]
        .as_array()
        .expect("nodes")
        .iter()
        .map(|n| {
            (
                n["object"].as_str().unwrap_or_default().to_owned(),
                n["step"].as_i64().unwrap_or(99),
            )
        })
        .collect();
    assert_eq!(nodes, vec![(orders.to_string(), 0), (customers.to_string(), 1)]);
    assert_eq!(
        out["edges"].as_array().map(Vec::len),
        Some(2),
        "both links followed: {out}"
    );
    let (_, into) = get(&s, &format!("/api/designs/{}/impact/{customers}?direction=in", d.id)).await;
    assert_eq!(into["nodes"][1]["step"], -1);
    let (status, _) = get(&s, &format!("/api/designs/{}/impact/{}", d.id, Uuid::now_v7())).await;
    assert_eq!(status, StatusCode::NOT_FOUND);
}

#[tokio::test]
#[ignore = "needs a store in a container: python3 tools/app/app_proofs.py runs it"]
async fn every_new_route_answers_as_its_openapi_describes_it() {
    let s = server_with(Imports::Tells, Arc::new(Notify::new()), "right", cortex());
    let (_, doc) = get(&s, "/api/openapi.json").await;
    for path in [
        "/api/engines",
        "/api/connections",
        "/api/connections/{connection}",
        "/api/connections/{connection}/secrets/{secret}",
        "/api/connections/{connection}/test",
        "/api/connections/{connection}/inventory",
        "/api/reads",
        "/api/reads/{read}",
    ] {
        assert!(doc["paths"].get(path).is_some(), "the OpenAPI describes {path}");
    }
    for schema in [
        "EngineSummary",
        "ConnectionSummary",
        "SecretKept",
        "ConnectionLastTest",
        "NewConnection",
        "ConnectionSaved",
        "Secret",
        "ConnectionTest",
        "InventoryView",
        "NewRead",
        "ReadStarted",
        "ReadView",
        "ReadStepView",
        "DesignConnection",
        "DesignLastRead",
        "Refusal",
    ] {
        assert!(
            doc["components"]["schemas"].get(schema).is_some(),
            "the OpenAPI describes {schema}"
        );
    }
    // the engines, each with its form and kinds
    let (status, engines) = get(&s, "/api/engines").await;
    assert_eq!(status, StatusCode::OK, "{engines}");
    let mine = engines
        .as_array()
        .expect("engines")
        .iter()
        .find(|e| e["id"] == "mysql")
        .expect("the test's engine");
    assert_eq!(mine["fields"][0]["key"], "host");
    assert_eq!(mine["fields"][1]["kind"]["kind"], "one_of");
    assert_eq!(mine["fields"][2]["shown_when"]["value"], "env");
    assert!(
        mine["versions"]
            .as_array()
            .is_some_and(|v| v.iter().any(|v| v == "8.0"))
    );
    assert!(
        mine["kinds"]
            .as_array()
            .is_some_and(|k| k.iter().any(|k| k["id"] == "mysql/table"))
    );
    // a connection saved, then listed; a value its engine refuses named by its field
    let id = connection(&s).await;
    let (status, refused) = call(
        &s,
        Method::POST,
        "/api/connections",
        Some(&json!({"name": "no host", "engine": "mysql", "comment": null, "values": []})),
    )
    .await;
    assert_eq!(
        (status, refused["field"].as_str()),
        (StatusCode::UNPROCESSABLE_ENTITY, Some("host"))
    );
    let listed = |all: &Json| {
        all.as_array()
            .expect("connections")
            .iter()
            .find(|c| c["id"] == id.to_string())
            .cloned()
            .expect("listed")
    };
    let one = listed(&get(&s, "/api/connections").await.1);
    assert_eq!(one["points_to"], "test@db.example");
    assert_eq!(one["values"][0]["value"]["value"], "db.example");
    assert_eq!(
        (
            one["secrets"][0]["kept"].as_str(),
            one["secrets"][0]["has_value"].as_bool()
        ),
        (Some("keychain"), Some(false))
    );
    // its secret given, its test passing, its inventory
    let (status, _) = call(
        &s,
        Method::PUT,
        &format!("/api/connections/{id}/secrets/password"),
        Some(&json!({"value": "right"})),
    )
    .await;
    assert_eq!(status, StatusCode::NO_CONTENT);
    assert_eq!(
        listed(&get(&s, "/api/connections").await.1)["secrets"][0]["has_value"],
        true
    );
    let (status, test) = call(&s, Method::POST, &format!("/api/connections/{id}/test"), None).await;
    assert_eq!(
        (status, test["passed"].as_bool()),
        (StatusCode::OK, Some(true)),
        "{test}"
    );
    assert_eq!(test["steps"].as_array().map(Vec::len), Some(5));
    assert_eq!(test["source_version"], "8.0");
    assert_eq!(
        listed(&get(&s, "/api/connections").await.1)["last_test"]["passed"],
        true
    );
    let (status, inventory) = get(&s, &format!("/api/connections/{id}/inventory")).await;
    assert_eq!(status, StatusCode::OK, "{inventory}");
    assert_eq!(inventory["objects"][0]["needs"][0]["name"], "customers");
    assert_eq!(inventory["kinds"][0]["id"], "mysql/table");
    // a read started, followed to its end; the design lists its connection and its read
    let (status, started) = start_read(&s, id).await;
    assert_eq!(status, StatusCode::OK, "{started}");
    let view = ended(&s, started["read"].as_str().expect("its read")).await;
    assert_eq!(view["outcome"], "stored", "{view}");
    assert_eq!(view["limits"][0], "at most 2 connections at once");
    assert_eq!(
        (
            view["steps"][0]["state"].as_str(),
            view["steps"][0]["counts"][0]["value"].as_u64()
        ),
        (Some("done"), Some(2))
    );
    let design = started["design"].as_str().expect("its design").to_string();
    let summary = get(&s, "/api/designs")
        .await
        .1
        .as_array()
        .expect("designs")
        .iter()
        .find(|d| d["id"] == design)
        .cloned()
        .expect("the design listed");
    assert_eq!(summary["connection"]["id"], id.to_string());
    assert_eq!(summary["last_read"]["outcome"], "stored");
    assert!(summary["touched_at"].is_string());
    // changed, then removed
    let (status, _) = call(
        &s,
        Method::PUT,
        &format!("/api/connections/{id}"),
        Some(
            &json!({"name": format!("renamed_{}", Uuid::now_v7().simple()), "engine": "mysql", "comment": null,
            "values": [{"key": "host", "value": {"type": "text", "value": "db2.example"}}]}),
        ),
    )
    .await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(
        listed(&get(&s, "/api/connections").await.1)["points_to"],
        "test@db2.example"
    );
    assert_eq!(
        call(&s, Method::DELETE, &format!("/api/connections/{id}"), None)
            .await
            .0,
        StatusCode::NO_CONTENT
    );
}

#[tokio::test]
#[ignore = "needs a store in a container: python3 tools/app/app_proofs.py runs it"]
async fn a_foreign_host_is_refused_on_the_api_and_on_the_canvas_s_files() {
    let s = server();
    for path in ["/api/designs", "/", "/index.html"] {
        let rebound = Request::get(path)
            .header("host", "rebound.example:7410")
            .header("origin", "http://rebound.example:7410")
            .body(Body::empty())
            .expect("a request");
        assert_eq!(answer(&s, rebound).await.0, StatusCode::FORBIDDEN, "{path}");
        let no_host = Request::get(path).body(Body::empty()).expect("a request");
        assert_eq!(
            answer(&s, no_host).await.0,
            StatusCode::FORBIDDEN,
            "{path} without a Host"
        );
    }
    // the server's own authorities answer
    for host in ["127.0.0.1:7410", "localhost:7410"] {
        let own = Request::get("/api/designs")
            .header("host", host)
            .header("origin", format!("http://{host}"))
            .body(Body::empty())
            .expect("a request");
        assert_eq!(answer(&s, own).await.0, StatusCode::OK, "{host}");
    }
}

#[tokio::test]
#[ignore = "needs a store in a container: python3 tools/app/app_proofs.py runs it"]
async fn a_foreign_origin_is_refused_before_any_read() {
    let s = server();
    let id = connection(&s).await;
    for (method, path) in [
        (Method::GET, "/api/connections".to_string()),
        (Method::POST, format!("/api/connections/{id}/test")),
        (Method::DELETE, format!("/api/connections/{id}")),
        (Method::GET, "/api/bell".to_string()),
    ] {
        let foreign = Request::builder()
            .method(method.clone())
            .uri(&path)
            .header("host", HOST)
            .header("origin", "http://elsewhere.example")
            .body(Body::empty())
            .expect("a request");
        assert_eq!(answer(&s, foreign).await.0, StatusCode::FORBIDDEN, "{method} {path}");
    }
    // nothing was done: the connection is still there, untested
    let one = get(&s, "/api/connections").await.1;
    let listed = one
        .as_array()
        .expect("connections")
        .iter()
        .find(|c| c["id"] == id.to_string())
        .cloned()
        .expect("still there");
    assert!(listed["last_test"].is_null());
}

#[tokio::test]
#[ignore = "needs a store in a container: python3 tools/app/app_proofs.py runs it"]
async fn a_write_with_no_origin_or_a_body_not_json_is_refused_and_a_delete_without_a_body_is_answered() {
    let s = server();
    let body = json!({"name": format!("n_{}", Uuid::now_v7().simple()), "engine": "mysql", "comment": null,
        "values": [{"key": "host", "value": {"type": "text", "value": "db.example"}}]});
    // no Origin on a write
    let no_origin = Request::post("/api/connections")
        .header("host", HOST)
        .header("content-type", "application/json")
        .body(Body::from(body.to_string()))
        .expect("a request");
    assert_eq!(answer(&s, no_origin).await.0, StatusCode::FORBIDDEN);
    // a body that is not JSON, as a form would send it
    for content_type in [
        "text/plain",
        "application/x-www-form-urlencoded",
        "multipart/form-data; boundary=x",
    ] {
        let form = Request::post("/api/connections")
            .header("host", HOST)
            .header("origin", ORIGIN)
            .header("content-type", content_type)
            .body(Body::from(body.to_string()))
            .expect("a request");
        assert_eq!(
            answer(&s, form).await.0,
            StatusCode::UNSUPPORTED_MEDIA_TYPE,
            "{content_type}"
        );
    }
    // JSON with its parameters is taken
    let with_charset = Request::post("/api/connections")
        .header("host", HOST)
        .header("origin", ORIGIN)
        .header("content-type", "application/json; charset=utf-8")
        .body(Body::from(body.to_string()))
        .expect("a request");
    let (status, saved) = answer(&s, with_charset).await;
    assert_eq!(status, StatusCode::OK, "{saved}");
    // a DELETE with no body is not asked for one
    let id = saved["id"].as_str().expect("its id");
    let delete = Request::delete(format!("/api/connections/{id}"))
        .header("host", HOST)
        .header("origin", ORIGIN)
        .body(Body::empty())
        .expect("a request");
    assert_eq!(answer(&s, delete).await.0, StatusCode::NO_CONTENT);
}

#[tokio::test]
#[ignore = "needs a store in a container: python3 tools/app/app_proofs.py runs it"]
async fn a_secret_sent_with_bad_json_is_never_echoed() {
    let s = server();
    let id = connection(&s).await;
    let secret = format!("s3cret-{}", Uuid::now_v7().simple());
    for body in [
        format!("{{\"value\": \"{secret}\",}}"),
        format!("{{\"value\": \"{secret}\""),
        format!("{{\"valeu\": \"{secret}\"}}"),
        format!("{{\"value\": [\"{secret}\"]}}"),
    ] {
        let request = Request::put(format!("/api/connections/{id}/secrets/password"))
            .header("host", HOST)
            .header("origin", ORIGIN)
            .header("content-type", "application/json")
            .body(Body::from(body.clone()))
            .expect("a request");
        let (status, answered) = answer(&s, request).await;
        assert_eq!(status, StatusCode::BAD_REQUEST, "{body}");
        assert!(!answered.to_string().contains(&secret), "{body}: {answered}");
        assert!(answered["error"].is_string());
    }
}

#[tokio::test]
#[ignore = "needs a store in a container: python3 tools/app/app_proofs.py runs it"]
async fn no_route_no_table_and_no_line_the_server_prints_holds_a_secret() {
    let secret = format!("s3cret-{}", Uuid::now_v7().simple());
    let s = server_with(Imports::Tells, Arc::new(Notify::new()), &secret, cortex());
    let id = connection(&s).await;
    let mut answers = Vec::new();
    answers.push(
        call(
            &s,
            Method::PUT,
            &format!("/api/connections/{id}/secrets/password"),
            Some(&json!({"value": secret})),
        )
        .await,
    );
    answers.push(call(&s, Method::POST, &format!("/api/connections/{id}/test"), None).await);
    let (status, started) = start_read(&s, id).await;
    assert_eq!(status, StatusCode::OK, "{started}");
    let read = started["read"].as_str().expect("its read").to_string();
    answers.push((StatusCode::OK, ended(&s, &read).await));
    for path in [
        "/api/engines".to_string(),
        "/api/connections".to_string(),
        "/api/designs".to_string(),
        format!("/api/connections/{id}/inventory"),
        format!("/api/reads/{read}"),
        format!("/api/designs/{}", started["design"].as_str().expect("its design")),
    ] {
        answers.push(get(&s, &path).await);
    }
    // a wrong secret's test: its refusal says nothing of what was given
    let wrong = format!("wr0ng-{}", Uuid::now_v7().simple());
    call(
        &s,
        Method::PUT,
        &format!("/api/connections/{id}/secrets/password"),
        Some(&json!({"value": wrong})),
    )
    .await;
    answers.push(call(&s, Method::POST, &format!("/api/connections/{id}/test"), None).await);
    for (status, body) in &answers {
        let text = body.to_string();
        assert!(
            !text.contains(&secret) && !text.contains(&wrong),
            "an answer ({status}) holds a secret: {text}"
        );
    }
    // every table of every namespace, every row as text
    let c = cortex();
    let tables: Vec<String> = c
        .store()
        .read(&Account::Reader, async |tx| {
            Ok(tx
                .query(
                    "SELECT format('%I.%I', table_schema, table_name) FROM information_schema.tables \
                     WHERE table_type = 'BASE TABLE' AND table_schema NOT IN ('pg_catalog', 'information_schema')",
                    &[],
                )
                .await?
                .iter()
                .map(|r| r.get(0))
                .collect())
        })
        .await
        .expect("the tables");
    assert!(tables.len() > 30, "every namespace's tables: {}", tables.len());
    for table in tables {
        let (secret, wrong) = (secret.clone(), wrong.clone());
        let hits: i64 = c
            .store()
            .read(&Account::Reader, async |tx| {
                Ok(tx
                    .query_one(
                        &format!(
                            "SELECT count(*) FROM {table} t WHERE strpos(to_jsonb(t)::text, $1) > 0 OR strpos(to_jsonb(t)::text, $2) > 0"
                        ),
                        &[&secret, &wrong],
                    )
                    .await?
                    .get(0))
            })
            .await
            .expect("a table read");
        assert_eq!(hits, 0, "{table} holds a secret");
    }
}

#[tokio::test]
#[ignore = "needs a store in a container: python3 tools/app/app_proofs.py runs it"]
async fn a_removed_connection_takes_its_keychain_entry_with_it() {
    let s = server();
    let id = connection(&s).await;
    let (status, _) = call(
        &s,
        Method::PUT,
        &format!("/api/connections/{id}/secrets/password"),
        Some(&json!({"value": "kept"})),
    )
    .await;
    assert_eq!(status, StatusCode::NO_CONTENT);
    let entry = || keyring_core::Entry::new(KEYCHAIN_SERVICE, &keychain_account(id, "password")).expect("an entry");
    assert_eq!(entry().get_password().expect("kept"), "kept");
    assert_eq!(
        call(&s, Method::DELETE, &format!("/api/connections/{id}"), None)
            .await
            .0,
        StatusCode::NO_CONTENT
    );
    assert!(
        matches!(entry().get_password(), Err(keyring_core::Error::NoEntry)),
        "the keychain's entry went with the connection"
    );
}

#[tokio::test]
#[ignore = "needs a store in a container: python3 tools/app/app_proofs.py runs it"]
async fn a_read_s_rings_reach_the_websocket_in_order_at_most_ten_a_second_with_every_step_s_start_and_end() {
    let listener = tokio::net::TcpListener::bind(("127.0.0.1", 0)).await.expect("a port");
    let port = listener.local_addr().expect("its address").port();
    mock_keychain();
    let s = Server::new(
        cortex(),
        Registry::new().with(Box::new(Writer::new(Imports::Tells, Arc::new(Notify::new()), "right"))),
        "127.0.0.1",
        port,
    );
    listening(&s, listener).await;
    let origin = format!("http://127.0.0.1:{port}");
    let mut socket = bell(port).await;
    let name = format!("c_{}", Uuid::now_v7().simple());
    let save = Request::post("/api/connections")
        .header("host", format!("127.0.0.1:{port}"))
        .header("origin", &origin)
        .header("content-type", "application/json")
        .body(Body::from(
            json!({"name": name, "engine": "mysql", "comment": null,
                "values": [{"key": "host", "value": {"type": "text", "value": "db.example"}}]})
            .to_string(),
        ))
        .expect("a request");
    let (_, saved) = answer(&s, save).await;
    let read_request = Request::post("/api/reads")
        .header("host", format!("127.0.0.1:{port}"))
        .header("origin", &origin)
        .header("content-type", "application/json")
        .body(Body::from(
            json!({"design_name": format!("r_{}", Uuid::now_v7().simple()), "design": null, "connection": saved["id"],
                "everything": true, "kinds": [], "objects": [], "connections": 1})
            .to_string(),
        ))
        .expect("a request");
    let began = Instant::now();
    let (status, started) = answer(&s, read_request).await;
    assert_eq!(status, StatusCode::OK, "{started}");
    let read: Uuid = started["read"].as_str().expect("its read").parse().expect("a uuid");
    // every ring of this read, until its last step ends
    let mut seen: Vec<(String, String, u64)> = Vec::new();
    tokio::time::timeout(Duration::from_secs(20), async {
        loop {
            let message = socket.next().await.expect("a message").expect("no error");
            let Ok(Ring::Read { read: r, step, state }) = serde_json::from_str(message.to_text().expect("text")) else {
                continue;
            };
            if r != read {
                continue;
            }
            let last = step == "definitions" && state.state == "done";
            seen.push((step, state.state, u64::from(state.statements)));
            if last {
                return;
            }
        }
    })
    .await
    .expect("the read's rings");
    let took = began.elapsed().as_secs_f64();
    // every step's start and end, in order
    let marks: Vec<(String, String)> = seen
        .iter()
        .filter(|(_, state, statements)| state != "running" || *statements == 0)
        .map(|(step, state, _)| (step.clone(), state.clone()))
        .collect();
    assert_eq!(
        marks,
        vec![
            ("version".into(), "running".into()),
            ("version".into(), "done".into()),
            ("definitions".into(), "running".into()),
            ("definitions".into(), "done".into()),
        ],
        "{seen:?}"
    );
    // the statements in order, never going back
    let counts: Vec<u64> = seen
        .iter()
        .filter(|(s, _, _)| s == "version")
        .map(|(_, _, n)| *n)
        .collect();
    assert!(counts.windows(2).all(|w| w[0] <= w[1]), "{counts:?}");
    // sixty statements over a second, rung at most ten times a second, besides each start and end
    let statement_rings = seen.iter().filter(|(_, state, n)| state == "running" && *n > 0).count();
    let allowed = (took * 10.0).ceil() as usize + 1;
    assert!(
        statement_rings <= allowed && statement_rings >= 3,
        "{statement_rings} rings of statements in {took:.2} s"
    );
}

#[tokio::test]
#[ignore = "needs a store in a container: python3 tools/app/app_proofs.py runs it"]
async fn a_second_read_of_a_connection_while_one_runs_is_refused() {
    let gate = Arc::new(Notify::new());
    let s = server_with(Imports::Waits, gate.clone(), "right", cortex());
    let id = connection(&s).await;
    let (status, first) = start_read(&s, id).await;
    assert_eq!(status, StatusCode::OK, "{first}");
    let (status, second) = start_read(&s, id).await;
    assert_eq!(status, StatusCode::CONFLICT, "{second}");
    assert!(
        second["error"]
            .as_str()
            .is_some_and(|e| e.contains("already being read")),
        "{second}"
    );
    gate.notify_one();
    let view = ended(&s, first["read"].as_str().expect("its read")).await;
    assert_eq!(view["outcome"], "stored");
    // once it ended, the connection is read again
    let (status, third) = start_read(&s, id).await;
    assert_eq!(status, StatusCode::OK, "{third}");
    gate.notify_one();
    ended(&s, third["read"].as_str().expect("its read")).await;
}

#[tokio::test]
#[ignore = "needs a store in a container: python3 tools/app/app_proofs.py runs it"]
async fn serve_ends_a_read_whose_holder_died() {
    // two reads whose holder died: one whose turn never opened, one whose turn was left open; with a lease of a second
    let leased = || Cortex::new(store()).with_lease(Duration::from_secs(1));
    let c = leased();
    let s = server_with(Imports::Waits, Arc::new(Notify::new()), "right", leased());
    let engine = Writer::new(Imports::Waits, Arc::new(Notify::new()), "right");
    let request = |connection: Uuid| ReadRequest {
        into: ReadInto::New {
            name: format!("dead_{}", Uuid::now_v7().simple()),
            flavor: None,
        },
        connection: Some(connection),
        source: Source {
            location: Location::Saved(connection),
            secrets: Arc::new(schema_forge_engine::EnvironmentSecrets),
            connections: 1,
        },
        scope: ReadScope::everything(),
        author: "a process that died".into(),
        pause: Duration::from_millis(10),
    };
    let never = c
        .claim_read(&engine, &request(connection(&s).await))
        .await
        .expect("claimed");
    let left_request = request(connection(&s).await);
    let left = c.claim_read(&engine, &left_request).await.expect("claimed");
    let left_read = left.read;
    let dropped = tokio::time::timeout(
        Duration::from_millis(500),
        c.run_read(&engine, &left_request, left, &NoProgress),
    )
    .await;
    assert!(dropped.is_err(), "the holder died mid-read");
    tokio::time::sleep(Duration::from_millis(1500)).await;
    s.end_dead_reads().await.expect("serve ended them");
    for read in [never.read, left_read] {
        let view = get(&s, &format!("/api/reads/{read}")).await.1;
        assert_eq!(
            (view["outcome"].as_str(), view["error"].as_str()),
            (Some("failed"), Some(DIED)),
            "{view}"
        );
    }
}

#[tokio::test]
#[ignore = "needs a store in a container: python3 tools/app/app_proofs.py runs it"]
async fn a_design_deleted_by_another_session_is_let_go_and_its_websocket_told() {
    let c = cortex();
    let (d, _) = design(&c).await;
    let listener = tokio::net::TcpListener::bind(("127.0.0.1", 0)).await.expect("a port");
    let port = listener.local_addr().expect("its address").port();
    mock_keychain();
    let s = Server::new(cortex(), Registry::new(), "127.0.0.1", port);
    tokio::spawn(s.clone().follow_bell());
    listening(&s, listener).await;
    get_from(
        &s,
        &format!("/api/designs/{}", d.id),
        &format!("http://127.0.0.1:{port}"),
    )
    .await;
    assert!(s.holds_design(d.id.0).await);
    tokio::time::sleep(Duration::from_millis(500)).await;
    let mut socket = bell(port).await;
    c.delete_design(d.id).await.expect("deleted by another session");
    tokio::time::timeout(Duration::from_secs(10), async {
        loop {
            let message = socket.next().await.expect("a message").expect("no error");
            if let Ok(Ring::Deleted { design }) = serde_json::from_str(message.to_text().expect("text"))
                && design == d.id.0
            {
                return;
            }
        }
    })
    .await
    .expect("the websocket told within ten seconds");
    assert!(!s.holds_design(d.id.0).await, "let go");
}

#[tokio::test]
#[ignore = "needs a store in a container: python3 tools/app/app_proofs.py runs it"]
async fn a_design_the_server_deletes_is_let_go_from_its_memory_at_once() {
    // no bell followed: only the server's own letting go can take the design out of memory
    let gate = Arc::new(Notify::new());
    let s = server_with(Imports::WaitsThenEndsTheTurn, gate.clone(), "right", cortex());
    let id = connection(&s).await;
    let (status, started) = start_read(&s, id).await;
    assert_eq!(status, StatusCode::OK, "{started}");
    let design: Uuid = started["design"].as_str().expect("its design").parse().expect("a uuid");
    // the canvas opens the design while it is read, holding nothing yet
    assert_eq!(get(&s, &format!("/api/designs/{design}")).await.0, StatusCode::OK);
    assert!(s.holds_design(design).await);
    gate.notify_one();
    let view = ended(&s, started["read"].as_str().expect("its read")).await;
    assert!(
        view["error"]
            .as_str()
            .is_some_and(|e| e.contains("the design is removed")),
        "{view}"
    );
    assert!(!s.holds_design(design).await, "let go as the server deleted it");
}
