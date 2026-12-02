//! `schema-forge serve` against a real `schema_forge` (task SF-158, step 5): the store `python3 tools/app/app_proofs.py`
//! installs and names in `SF_TEST_*`. Requests go to the router without a network; the websocket's test runs the
//! server on a free port and connects to it. Each test works in a design of its own.

use std::collections::BTreeMap;
use std::path::Path;
use std::sync::Arc;
use std::time::Duration;

use async_trait::async_trait;
use axum::body::Body;
use axum::http::{Request, StatusCode};
use futures_util::StreamExt;
use http_body_util::BodyExt;
use schema_forge_core::{Cortex, Design, DesignId, NewDesign, Turn, TurnKind};
use schema_forge_engine::{
    BodyLink, Engine, EngineError, Evidence, Fidelity, ImportReport, LinkVerb, Mapped, Probe, Registry, Source,
};
use schema_forge_server::{Ring, Server, TOKEN_HEADER};
use schema_forge_store::{Account, Accounts, Endpoint, Store};
use serde_json::Value;
use tokio::sync::broadcast;
use tower::ServiceExt;
use uuid::Uuid;

const TOKEN: &str = "a-test-token-0123456789abcdef";
const ORIGIN: &str = "http://127.0.0.1:7410";

fn env(name: &str) -> String {
    std::env::var(name).unwrap_or_else(|_| panic!("{name} is not set: run python3 tools/app/app_proofs.py"))
}

fn cortex() -> Cortex {
    let accounts = Accounts::read(Path::new(&env("SF_TEST_ACCOUNTS"))).expect("the accounts file");
    let endpoint = Endpoint::new(env("SF_TEST_HOST"), env("SF_TEST_PORT").parse().expect("SF_TEST_PORT"));
    Cortex::new(Store::new(endpoint, accounts))
}

/// An engine of the test's own: its SQL for an object is the object's id, so the route is tried without naming one.
struct Writer;

#[async_trait]
impl Engine for Writer {
    fn id(&self) -> &'static str {
        "mysql"
    }
    fn namespace(&self) -> &'static str {
        "engine_mysql"
    }
    async fn probe(&self, _: &Store, _: &Source) -> Result<Probe, EngineError> {
        Err(EngineError::Unsupported("the test's engine reads nothing".into()))
    }
    async fn import(
        &self,
        _: &Store,
        _: &Source,
        _: &schema_forge_engine::ReadScope,
        _: &dyn schema_forge_engine::ReadProgress,
        _: Uuid,
        _: Uuid,
    ) -> Result<ImportReport, EngineError> {
        Err(EngineError::Unsupported("the test's engine reads nothing".into()))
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
}

fn server() -> Arc<Server> {
    Server::new(
        cortex(),
        Registry::new().with(Box::new(Writer)),
        "127.0.0.1",
        7410,
        TOKEN.into(),
    )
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

async fn get(s: &Arc<Server>, path: &str) -> (StatusCode, Value) {
    get_from(s, path, ORIGIN).await
}

/// A request from the server's own page at `origin`.
async fn get_from(s: &Arc<Server>, path: &str, origin: &str) -> (StatusCode, Value) {
    let request = Request::get(path)
        .header(TOKEN_HEADER, TOKEN)
        .header("origin", origin)
        .body(Body::empty())
        .expect("a request");
    answer(s, request).await
}

async fn answer(s: &Arc<Server>, request: Request<Body>) -> (StatusCode, Value) {
    let response = s.router().oneshot(request).await.expect("an answer");
    let status = response.status();
    let bytes = response.into_body().collect().await.expect("a body").to_bytes();
    let body = serde_json::from_slice(&bytes).unwrap_or_else(|_| Value::String(String::from_utf8_lossy(&bytes).into()));
    (status, body)
}

/// Waits for the bell to ring a design's turn through the server, which then holds it.
async fn rung(rings: &mut broadcast::Receiver<Ring>, design: DesignId, seq: i32) {
    tokio::time::timeout(Duration::from_secs(10), async {
        loop {
            if let Ok(ring) = rings.recv().await
                && ring.design == design.0
                && ring.seq >= seq
            {
                return;
            }
        }
    })
    .await
    .unwrap_or_else(|_| panic!("no ring of turn {seq} of design {design}"));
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
    let s = Server::new(cortex(), Registry::new(), "127.0.0.1", port, TOKEN.into());
    tokio::spawn(s.clone().follow_bell());
    let router = s.router();
    tokio::spawn(async move { axum::serve(listener, router).await });
    let origin = format!("http://127.0.0.1:{port}");
    // the design held before the turn lands
    assert_eq!(
        get_from(&s, &format!("/api/designs/{}", d.id), &origin).await.1["summary"]["seq"],
        1
    );
    tokio::time::sleep(Duration::from_millis(500)).await;
    let mut request = tokio_tungstenite::tungstenite::client::IntoClientRequest::into_client_request(format!(
        "ws://127.0.0.1:{port}/api/bell"
    ))
    .expect("a request");
    request.headers_mut().insert(
        "sec-websocket-protocol",
        format!("schema-forge.{TOKEN}").parse().expect("a header"),
    );
    request
        .headers_mut()
        .insert("origin", format!("http://127.0.0.1:{port}").parse().expect("a header"));
    let (mut socket, _) = tokio_tungstenite::connect_async(request).await.expect("the websocket");
    let turn = add(&c, &d, "billing", 2).await;
    // the bell rings every design's turns, the other tests' too: this design's ring is waited for
    let ring = tokio::time::timeout(Duration::from_secs(10), async {
        loop {
            let message = socket.next().await.expect("a message").expect("no error");
            let ring: Ring = serde_json::from_str(message.to_text().expect("text")).expect("a Ring");
            if ring.design == d.id.0 {
                return ring;
            }
        }
    })
    .await
    .expect("this design's ring within ten seconds");
    assert_eq!(Some(ring.seq), turn.seq);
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
    let request = Request::get("/").body(Body::empty()).expect("a request");
    let (status, page) = answer(&s, request).await;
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
async fn a_request_without_the_token_is_refused_before_any_read() {
    let s = server();
    for token in [None, Some("not-this-launch-s"), Some("")] {
        let mut request = Request::get("/api/designs").header("origin", ORIGIN);
        if let Some(token) = token {
            request = request.header(TOKEN_HEADER, token);
        }
        let (status, body) = answer(&s, request.body(Body::empty()).expect("a request")).await;
        assert_eq!(status, StatusCode::UNAUTHORIZED, "{token:?}: {body}");
    }
    // the websocket without its subprotocol token
    let request = Request::get("/api/bell")
        .header("origin", ORIGIN)
        .body(Body::empty())
        .expect("a request");
    assert_eq!(answer(&s, request).await.0, StatusCode::UNAUTHORIZED);
}

#[tokio::test]
#[ignore = "needs a store in a container: python3 tools/app/app_proofs.py runs it"]
async fn a_request_from_another_origin_is_refused_before_any_read() {
    let s = server();
    let other = Request::get("/api/designs")
        .header(TOKEN_HEADER, TOKEN)
        .header("origin", "http://elsewhere.example")
        .body(Body::empty())
        .expect("a request");
    assert_eq!(answer(&s, other).await.0, StatusCode::FORBIDDEN);
    // a browser that sends no Origin still says where the request came from
    let cross_site = Request::get("/api/designs")
        .header(TOKEN_HEADER, TOKEN)
        .header("sec-fetch-site", "cross-site")
        .body(Body::empty())
        .expect("a request");
    assert_eq!(answer(&s, cross_site).await.0, StatusCode::FORBIDDEN);
    // a websocket always carries its Origin
    let no_origin = Request::get("/api/bell")
        .header("sec-websocket-protocol", format!("schema-forge.{TOKEN}"))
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
    let note = serde_json::json!({"change": "note", "object": orders, "namespace": null, "body": "check the totals"});
    let request = Request::post(format!("/api/designs/{}/canvas", d.id))
        .header(TOKEN_HEADER, TOKEN)
        .header("origin", ORIGIN)
        .header("content-type", "application/json")
        .body(Body::from(note.to_string()))
        .expect("a request");
    let (status, committed) = answer(&s, request).await;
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
        let pin = serde_json::json!({"change": "pin", "object": orders, "drawing": "family", "family": "shop", "centre": null, "x": x, "y": y});
        let request = Request::post(format!("/api/designs/{}/canvas", d.id))
            .header(TOKEN_HEADER, TOKEN)
            .header("origin", ORIGIN)
            .header("content-type", "application/json")
            .body(Body::from(pin.to_string()))
            .expect("a request");
        let (status, committed) = answer(&s, request).await;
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
    let note = serde_json::json!({"change": "note", "object": orders, "namespace": null, "body": "a note"});
    let request = Request::post(format!("/api/designs/{}/canvas", d.id))
        .header(TOKEN_HEADER, TOKEN)
        .header("origin", ORIGIN)
        .header("content-type", "application/json")
        .body(Body::from(note.to_string()))
        .expect("a request");
    let (status, committed) = answer(&s, request).await;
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
