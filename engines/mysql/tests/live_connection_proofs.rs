//! engine_mysql's live part against real servers (task SF-88, step 3): `python3 tools/app/live_connection_proofs.py`
//! starts MySQL and Percona servers in containers with the samples, and a store, and names them in `SF_LIVE_*` and
//! `SF_TEST_*`. Without `SF_LIVE_PORT` each test does nothing and says so; the tool counts each test's `proved` line, so
//! one that did nothing never passes there. Each proves one item of the task file's step 3, named by its words; the
//! seventh, a partial read written into a server, is the tool's own (it loads SQL through the mysql client), from the
//! manifest the partial reads leave in `SF_LIVE_OUT`.

use std::collections::{BTreeMap, BTreeSet};
use std::path::Path;
use std::sync::{Arc, Mutex};

use schema_forge_core::{Cortex, NewDesign, TurnKind};
use schema_forge_engine::{
    Engine, EnvironmentSecrets, FieldValue, Live, Location, NoProgress, Outcome, ReadEvent, ReadProgress, ReadScope,
    ScopeObject, Source, StepState, TestStep, TestStepKind, Value,
};
use schema_forge_engine_mysql::Mysql;
use schema_forge_store::{Account, Accounts, Endpoint, Store};
use uuid::Uuid;

fn env(name: &str) -> String {
    std::env::var(name).unwrap_or_else(|_| panic!("{name} is not set: run python3 tools/app/live_connection_proofs.py"))
}

/// The live server's port, or None when no tool started one: the test then does nothing, and says so.
fn live() -> Option<String> {
    match std::env::var("SF_LIVE_PORT") {
        Ok(port) => Some(port),
        Err(_) => {
            println!("skipped: no live server (python3 tools/app/live_connection_proofs.py runs it)");
            None
        }
    }
}

fn proved(item: &str) {
    println!("proved {item} on {}", env("SF_LIVE_IMAGE"));
}

fn cortex() -> Cortex {
    let accounts = Accounts::read(Path::new(&env("SF_TEST_ACCOUNTS"))).expect("the accounts file");
    Cortex::new(Store::new(
        Endpoint::new(env("SF_TEST_HOST"), env("SF_TEST_PORT").parse().expect("SF_TEST_PORT")),
        accounts,
    ))
}

/// The harness's address of a server on this machine, as root with no password.
fn address(port: &str) -> Source {
    Source {
        location: Location::Address {
            address: format!("mysql://root@127.0.0.1:{port}"),
            password: None,
            tls: false,
        },
        secrets: Arc::new(EnvironmentSecrets),
        connections: 4,
    }
}

fn text(key: &str, value: &str) -> FieldValue {
    FieldValue {
        key: key.into(),
        value: Value::Text(value.into()),
    }
}

fn choice(key: &str, value: &str) -> FieldValue {
    FieldValue {
        key: key.into(),
        value: Value::Choice(value.into()),
    }
}

/// A saved connection to a server on this machine, its password in the environment variable named.
async fn saved(store: &Store, port: &str, user: &str, password_env: &str, tls: &str) -> Uuid {
    let values = vec![
        text("host", "127.0.0.1"),
        FieldValue {
            key: "port".into(),
            value: Value::Number(port.parse().expect("a port")),
        },
        text("user_name", user),
        choice("password_kept", "env"),
        text("password_env", password_env),
        choice("tls", tls),
    ];
    Mysql
        .save(store, None, &format!("live_{}", Uuid::now_v7().simple()), None, &values)
        .await
        .expect("the connection saved")
}

fn source_of(connection: Uuid) -> Source {
    Source {
        location: Location::Saved(connection),
        secrets: Arc::new(EnvironmentSecrets),
        connections: 4,
    }
}

fn outcomes(steps: &[TestStep]) -> Vec<(TestStepKind, Outcome)> {
    steps.iter().map(|s| (s.step, s.outcome)).collect()
}

/// Words a test that judged the account would use.
const JUDGING: [&str; 7] = [
    "recommend",
    "should",
    "read-only account",
    "too many",
    "dangerous",
    "unsafe",
    "instead",
];

fn judges(steps: &[TestStep]) -> Option<String> {
    steps
        .iter()
        .find(|s| JUDGING.iter().any(|w| s.said.to_lowercase().contains(w)))
        .map(|s| s.said.clone())
}

#[tokio::test]
#[ignore = "needs MySQL servers and a store in containers: python3 tools/app/live_connection_proofs.py runs it"]
async fn the_test_passes_every_step_as_root() {
    let Some(port) = live() else { return };
    let cortex = cortex();
    let store = cortex.store();
    // TLS required too, where the server's TLS is one this build's TLS (rustls: 1.2 and 1.3) speaks: MySQL 5.7's
    // image refuses its handshake (received fatal alert: HandshakeFailure, 2026-12-01), a gap the pull request reports
    let version = Mysql.probe(store, &address(&port)).await.expect("the probe").version;
    let mut ways = vec![("off", Outcome::Warned)];
    if version.starts_with("5.") {
        println!("note  TLS required not tried on {version}: its TLS is not one rustls speaks");
    } else {
        ways.push(("required", Outcome::Warned));
    }
    for (tls, secure) in ways {
        let connection = saved(store, &port, "root", "SF_LIVE_EMPTY_PASSWORD", tls).await;
        let steps = Mysql.test(store, &source_of(connection)).await;
        assert_eq!(
            outcomes(&steps),
            vec![
                (TestStepKind::Reach, Outcome::Passed),
                (TestStepKind::Secure, secure),
                (TestStepKind::SignIn, Outcome::Passed),
                (TestStepKind::Version, Outcome::Passed),
                (TestStepKind::Rights, Outcome::Passed),
            ],
            "{steps:#?}"
        );
        if tls == "required" {
            assert!(steps[1].said.starts_with("encrypted (TLS"), "{}", steps[1].said);
        }
        assert!(steps[2].said.contains("root@"), "{}", steps[2].said);
        assert_eq!(judges(&steps), None);
        Mysql.remove(store, connection).await.expect("removed");
    }
    proved("the test passes every step as root");
}

#[tokio::test]
#[ignore = "needs MySQL servers and a store in containers: python3 tools/app/live_connection_proofs.py runs it"]
async fn the_test_fails_at_reach_secure_sign_in_or_version_each_at_its_own_step() {
    let Some(port) = live() else { return };
    let cortex = cortex();
    let store = cortex.store();
    let failed_at = |steps: &[TestStep]| steps.iter().position(|s| s.outcome == Outcome::Failed);
    let after_skipped = |steps: &[TestStep], at: usize| steps[at + 1..].iter().all(|s| s.outcome == Outcome::Skipped);
    // reach: a port nothing listens on
    let closed = saved(
        store,
        &env("SF_LIVE_CLOSED_PORT"),
        "root",
        "SF_LIVE_EMPTY_PASSWORD",
        "off",
    )
    .await;
    let steps = Mysql.test(store, &source_of(closed)).await;
    assert_eq!(failed_at(&steps), Some(0), "{steps:#?}");
    assert!(after_skipped(&steps, 0), "{steps:#?}");
    // secure: TLS verified against the server's own self-signed certificate
    let verified = saved(store, &port, "root", "SF_LIVE_EMPTY_PASSWORD", "verified").await;
    let steps = Mysql.test(store, &source_of(verified)).await;
    assert_eq!(failed_at(&steps), Some(1), "{steps:#?}");
    assert!(steps[1].said.starts_with("TLS failed"), "{}", steps[1].said);
    assert!(after_skipped(&steps, 1), "{steps:#?}");
    // sign in: a wrong secret
    let wrong = saved(store, &port, "root", "SF_LIVE_WRONG_PASSWORD", "off").await;
    let steps = Mysql.test(store, &source_of(wrong)).await;
    assert_eq!(failed_at(&steps), Some(2), "{steps:#?}");
    assert!(steps[2].said.contains("refused the account"), "{}", steps[2].said);
    assert!(after_skipped(&steps, 2), "{steps:#?}");
    // version: a server of a version the cortex does not declare, where the tool started one
    let mut connections = vec![closed, verified, wrong];
    match std::env::var("SF_LIVE_UNDECLARED_PORT") {
        Ok(undeclared) => {
            let other = saved(store, &undeclared, "root", "SF_LIVE_EMPTY_PASSWORD", "off").await;
            let steps = Mysql.test(store, &source_of(other)).await;
            assert_eq!(failed_at(&steps), Some(3), "{steps:#?}");
            assert!(steps[3].said.contains("does not declare"), "{}", steps[3].said);
            assert!(after_skipped(&steps, 3), "{steps:#?}");
            connections.push(other);
            println!("proved version fails at its own step on {}", env("SF_LIVE_IMAGE"));
        }
        Err(_) => println!(
            "note  no server of an undeclared version beside {}",
            env("SF_LIVE_IMAGE")
        ),
    }
    for c in connections {
        Mysql.remove(store, c).await.expect("removed");
    }
    proved("the test fails at reach secure sign in or version each at its own step");
}

#[tokio::test]
#[ignore = "needs MySQL servers and a store in containers: python3 tools/app/live_connection_proofs.py runs it"]
async fn the_rights_step_names_each_kind_the_account_cannot_read_and_never_judges_the_account() {
    let Some(port) = live() else { return };
    let cortex = cortex();
    let store = cortex.store();
    // an account the tool made that may run the samples' routines but not read their bodies, nor the grant tables
    let limited = saved(store, &port, "limited", "SF_LIVE_LIMITED_PASSWORD", "off").await;
    let steps = Mysql.test(store, &source_of(limited)).await;
    assert_eq!(steps[4].step, TestStepKind::Rights);
    assert_eq!(steps[4].outcome, Outcome::Warned, "{steps:#?}");
    for kind in ["routines' definitions", "accounts and roles"] {
        assert!(
            steps[4].said.contains(kind),
            "the rights step does not name {kind}: {}",
            steps[4].said
        );
    }
    assert_eq!(judges(&steps), None);
    Mysql.remove(store, limited).await.expect("removed");
    proved("the rights step names each kind the account cannot read and never judges the account");
}

/// An object of a design, as a scope names it: its kind's id, its namespace (None for the server's), its name.
type Key = (String, Option<String>, String);

/// A design of everything, or of a scope, read from the live server into a design of its own.
async fn read_into(cortex: &Cortex, source: &Source, scope: &ReadScope, progress: &dyn ReadProgress) -> Uuid {
    let probe = Mysql.probe(cortex.store(), source).await.expect("the probe");
    let design = cortex
        .create_design(&NewDesign {
            name: format!("live_{}", Uuid::now_v7().simple()),
            engine: "mysql".into(),
            version: probe.version,
            flavor: probe.flavor,
            comment: None,
        })
        .await
        .expect("a design");
    let turn = cortex
        .open_turn(
            &Account::Service,
            design.id,
            design.main,
            TurnKind::Import,
            "live",
            None,
        )
        .await
        .expect("its turn");
    Mysql
        .import(cortex.store(), source, scope, progress, design.id.0, turn.id.0)
        .await
        .expect("the import");
    cortex
        .commit(&Account::Service, &turn, Some("live"))
        .await
        .expect("committed");
    design.id.0
}

/// An object's row: its id, kind, namespace's name, name, namespace's parent and own parent.
type ObjectRow = (Uuid, String, String, String, Option<Uuid>, Option<Uuid>);

/// A design's objects by their key, with their ids and their parents' ids.
async fn objects_of(store: &Store, design: Uuid) -> BTreeMap<Key, (Uuid, Option<Uuid>)> {
    let rows: Vec<ObjectRow> = store
        .read(&Account::Reader, async move |tx| {
            Ok(tx
                .query(
                    "SELECT o.id, o.kind, n.name, o.name, n.parent, o.parent FROM cortex.objects o \
                     JOIN cortex.namespaces n ON n.id = o.namespace WHERE o.design = $1",
                    &[&design],
                )
                .await?
                .iter()
                .map(|r| (r.get(0), r.get(1), r.get(2), r.get(3), r.get(4), r.get(5)))
                .collect())
        })
        .await
        .expect("the design's objects");
    rows.into_iter()
        .map(|(id, kind, namespace, name, namespace_parent, parent)| {
            // the server's own namespace has no parent; a database's is the server's
            let namespace = namespace_parent.map(|_| namespace);
            ((format!("mysql/{kind}"), namespace, name), (id, parent))
        })
        .collect()
}

#[tokio::test]
#[ignore = "needs MySQL servers and a store in containers: python3 tools/app/live_connection_proofs.py runs it"]
async fn the_inventory_lists_every_object_of_the_samples_with_what_it_needs() {
    let Some(port) = live() else { return };
    let cortex = cortex();
    let store = cortex.store();
    let source = address(&port);
    let inventory = Mysql.inventory(store, &source).await.expect("the inventory");
    let everything = read_into(&cortex, &source, &ReadScope::everything(), &NoProgress).await;
    let objects = objects_of(store, everything).await;
    let listed: BTreeMap<Key, &schema_forge_engine::InventoryObject> = inventory
        .objects
        .iter()
        .map(|o| ((o.kind.clone(), o.namespace.clone(), o.name.clone()), o))
        .collect();
    let read: BTreeSet<&Key> = objects.keys().collect();
    let held: BTreeSet<&Key> = listed.keys().collect();
    assert_eq!(
        held, read,
        "the inventory and a read of everything list different objects"
    );
    // every reference the model keeps, offered as a need of the object that makes it
    let by_id: BTreeMap<Uuid, &Key> = objects.iter().map(|(k, (id, _))| (*id, k)).collect();
    let references: Vec<(Uuid, Uuid, String)> = store
        .read(&Account::Reader, async move |tx| {
            let mut out = Vec::new();
            for r in tx
                .query(
                    "SELECT object, to_object, 'its foreign key' FROM cortex.constraints \
                     WHERE design = $1 AND kind = 'foreign' AND to_object <> object \
                     UNION ALL SELECT object, uses, \"as\" FROM cortex.dependencies WHERE design = $1 \
                     UNION ALL SELECT g.grantee, g.role, 'role' FROM engine_mysql.role_grants g WHERE g.design = $1",
                    &[&everything],
                )
                .await?
            {
                out.push((r.get(0), r.get(1), r.get(2)));
            }
            Ok(out)
        })
        .await
        .expect("the design's references");
    assert!(!references.is_empty(), "the samples hold no reference to offer");
    for (from, to, what) in &references {
        let (from, to) = (by_id[from], by_id[to]);
        let needs = &listed[from].needs;
        assert!(
            needs
                .iter()
                .any(|n| n.keeps_by_name && n.kind == to.0 && n.namespace == to.1 && n.name == to.2),
            "{from:?} does not offer {to:?} ({what}): {needs:#?}"
        );
    }
    // and every need is something the server holds, never the object itself
    for (key, o) in &listed {
        for n in &o.needs {
            let need: Key = (n.kind.clone(), n.namespace.clone(), n.name.clone());
            assert!(
                listed.contains_key(&need),
                "{key:?} needs {need:?}, which the server does not hold"
            );
            assert_ne!(&need, key);
        }
    }
    cortex
        .delete_design(schema_forge_core::DesignId(everything))
        .await
        .expect("dropped");
    proved("the inventory lists every object of the samples with what it needs");
}

#[tokio::test]
#[ignore = "needs MySQL servers and a store in containers: python3 tools/app/live_connection_proofs.py runs it"]
async fn the_inventory_and_the_read_tell_every_role_from_every_account_alike() {
    let Some(port) = live() else { return };
    let cortex = cortex();
    let store = cortex.store();
    let source = address(&port);
    let inventory = Mysql.inventory(store, &source).await.expect("the inventory");
    let everything = read_into(&cortex, &source, &ReadScope::everything(), &NoProgress).await;
    let objects = objects_of(store, everything).await;
    let accounts = |keys: Vec<Key>| -> BTreeSet<Key> {
        keys.into_iter()
            .filter(|(kind, _, _)| kind == "mysql/account" || kind == "mysql/role")
            .collect()
    };
    let listed = accounts(
        inventory
            .objects
            .iter()
            .map(|o| (o.kind.clone(), o.namespace.clone(), o.name.clone()))
            .collect(),
    );
    let read = accounts(objects.keys().cloned().collect());
    assert!(!read.is_empty(), "the samples hold no account");
    assert_eq!(listed, read);
    cortex
        .delete_design(schema_forge_core::DesignId(everything))
        .await
        .expect("dropped");
    proved("the inventory and the read tell every role from every account alike");
}

/// One case of a partial read: its name, and its scope.
struct Case {
    name: &'static str,
    scope: ReadScope,
}

fn by_name(kind: &str, namespace: Option<&str>, name: &str) -> ScopeObject {
    ScopeObject {
        kind: Some(kind.into()),
        namespace: namespace.map(Into::into),
        name: Some(name.into()),
        pattern: None,
    }
}

fn objects(list: Vec<ScopeObject>) -> ReadScope {
    ReadScope {
        everything: false,
        kinds: Vec::new(),
        objects: list,
    }
}

/// The cases the samples of this server allow, found in its read of everything and its inventory: one table without
/// the tables its foreign keys refer to, one view without the tables it reads, one account without its role, one
/// Percona table without its dictionary, one kind, and one database.
fn cases(inventory: &schema_forge_engine::Inventory) -> Vec<Case> {
    let first = |kind: &str, why: &str| {
        inventory
            .objects
            .iter()
            .find(|o| o.kind == kind && o.needs.iter().any(|n| n.keeps_by_name && n.why.starts_with(why)))
    };
    let mut out = Vec::new();
    for (name, kind, why) in [
        (
            "a table without the tables its foreign keys refer to",
            "mysql/table",
            "its foreign key",
        ),
        ("a view without the tables it reads", "mysql/view", "it reads"),
        ("an account without its role", "mysql/account", "it is granted the role"),
        ("a table without its dictionary", "mysql/table", "its column"),
    ] {
        if let Some(o) = first(kind, why) {
            out.push(Case {
                name,
                scope: objects(vec![by_name(&o.kind, o.namespace.as_deref(), &o.name)]),
            });
        }
    }
    out.push(Case {
        name: "one kind",
        scope: ReadScope {
            everything: false,
            kinds: vec!["mysql/view".into()],
            objects: Vec::new(),
        },
    });
    if let Some(database) = inventory.namespaces.first() {
        out.push(Case {
            name: "one database",
            scope: objects(vec![ScopeObject {
                kind: None,
                namespace: Some(database.clone()),
                name: None,
                pattern: Some("%".into()),
            }]),
        });
    }
    out
}

/// What a scope reads of a design of everything: what it chooses, and the triggers of the tables it chooses.
fn chosen(scope: &ReadScope, everything: &BTreeMap<Key, (Uuid, Option<Uuid>)>) -> BTreeSet<Key> {
    let tables: BTreeSet<Uuid> = everything
        .iter()
        .filter(|((kind, ns, name), _)| kind == "mysql/table" && scope.chooses(kind, ns.as_deref(), name))
        .map(|(_, (id, _))| *id)
        .collect();
    everything
        .iter()
        .filter(|((kind, ns, name), (_, parent))| {
            if kind == "mysql/trigger" {
                parent.is_some_and(|p| tables.contains(&p))
            } else {
                scope.chooses(kind, ns.as_deref(), name)
            }
        })
        .map(|(k, _)| k.clone())
        .collect()
}

#[tokio::test]
#[ignore = "needs MySQL servers and a store in containers: python3 tools/app/live_connection_proofs.py runs it"]
async fn a_partial_read_stores_exactly_the_objects_chosen_each_written_as_in_a_read_of_everything() {
    let Some(port) = live() else { return };
    let cortex = cortex();
    let store = cortex.store();
    let source = address(&port);
    let inventory = Mysql.inventory(store, &source).await.expect("the inventory");
    let everything = read_into(&cortex, &source, &ReadScope::everything(), &NoProgress).await;
    let all = objects_of(store, everything).await;
    let written_whole = Mysql.write_objects(store, everything).await.expect("written whole");
    let mut manifest = Vec::new();
    for case in cases(&inventory) {
        let design = read_into(&cortex, &source, &case.scope, &NoProgress).await;
        let read = objects_of(store, design).await;
        let expected = chosen(&case.scope, &all);
        assert!(!expected.is_empty(), "{}: nothing chosen", case.name);
        assert_eq!(
            read.keys().cloned().collect::<BTreeSet<Key>>(),
            expected,
            "{}",
            case.name
        );
        let written = Mysql.write_objects(store, design).await.expect("written");
        for (key, (id, _)) in &read {
            let whole = all[key].0;
            assert_eq!(
                written.get(id),
                written_whole.get(&whole),
                "{}: {key:?} is written otherwise than in a read of everything",
                case.name
            );
        }
        let name: String = store
            .read(&Account::Reader, async move |tx| {
                Ok(tx
                    .query_one("SELECT name FROM cortex.designs WHERE id = $1", &[&design])
                    .await?
                    .get(0))
            })
            .await
            .expect("its name");
        manifest.push(format!(
            "{}\t{}\t{}",
            case.name,
            name,
            read.keys()
                .map(|(kind, ns, n)| format!("{kind}|{}|{n}", ns.clone().unwrap_or_default()))
                .collect::<Vec<_>>()
                .join("\t")
        ));
        println!("partial read {}: {} objects", case.name, read.len());
    }
    // the tool writes each partial design into a server that holds what it left out (the seventh item)
    if let Ok(out) = std::env::var("SF_LIVE_OUT") {
        std::fs::write(Path::new(&out).join("partial_reads.tsv"), manifest.join("\n") + "\n").expect("the manifest");
    }
    cortex
        .delete_design(schema_forge_core::DesignId(everything))
        .await
        .expect("dropped");
    proved("a partial read stores exactly the objects chosen each written as in a read of everything");
}

/// A watcher that keeps every event, in order.
#[derive(Default)]
struct Watcher {
    events: Mutex<Vec<ReadEvent>>,
}

impl ReadProgress for Watcher {
    fn event(&self, event: ReadEvent) {
        if let Ok(mut events) = self.events.lock() {
            events.push(event);
        }
    }
}

#[tokio::test]
#[ignore = "needs MySQL servers and a store in containers: python3 tools/app/live_connection_proofs.py runs it"]
async fn every_statement_a_read_sends_is_reported_to_its_step_as_it_is_sent() {
    let Some(port) = live() else { return };
    let cortex = cortex();
    let store = cortex.store();
    let source = address(&port);
    let inventory = Mysql.inventory(store, &source).await.expect("the inventory");
    let table = inventory
        .objects
        .iter()
        .find(|o| o.kind == "mysql/table")
        .expect("a table in the samples");
    let scope = objects(vec![by_name(&table.kind, table.namespace.as_deref(), &table.name)]);
    let watcher = Watcher::default();
    let design = read_into(&cortex, &source, &scope, &watcher).await;
    let events = watcher.events.lock().expect("the events").clone();
    let steps: Vec<String> = Mysql.read_steps("").into_iter().map(|s| s.id).collect();
    for step in &steps {
        let mine: Vec<&ReadEvent> = events.iter().filter(|e| &e.step == step).collect();
        assert_eq!(
            mine.first().map(|e| e.state),
            Some(StepState::Started),
            "{step}: {mine:#?}"
        );
        let last = mine.last().map(|e| e.state);
        assert!(
            matches!(last, Some(StepState::Done | StepState::Skipped)),
            "{step} did not end: {last:?}"
        );
        // every statement told before the step ended, each counted in turn
        let sent: Vec<&ReadEvent> = mine.iter().copied().filter(|e| e.state == StepState::Sent).collect();
        assert!(
            !sent.is_empty() || last == Some(StepState::Skipped),
            "{step} told no statement"
        );
        for (n, e) in sent.iter().enumerate() {
            assert!(e.statement.as_deref().is_some_and(|s| !s.is_empty()), "{step}: {e:?}");
            assert_eq!(e.statements as usize, n + 1, "{step}: statements counted out of turn");
        }
    }
    // the definitions step told exactly one SHOW CREATE per table, view, routine and account it read, and nothing else
    let shown: BTreeSet<String> = events
        .iter()
        .filter(|e| e.step == "definitions" && e.state == StepState::Sent)
        .filter_map(|e| e.statement.clone())
        .collect();
    let read = objects_of(store, design).await;
    let showable = read
        .keys()
        .filter(|(kind, _, _)| {
            matches!(
                kind.as_str(),
                "mysql/table" | "mysql/view" | "mysql/procedure" | "mysql/function" | "mysql/account" | "mysql/role"
            )
        })
        .count();
    assert_eq!(shown.len(), showable, "{shown:#?}");
    assert!(shown.iter().all(|s| s.starts_with("SHOW CREATE ")), "{shown:#?}");
    let named = format!("`{}`", table.name.replace('`', "``"));
    assert!(shown.iter().any(|s| s.ends_with(&named)), "{shown:#?}");
    cortex
        .delete_design(schema_forge_core::DesignId(design))
        .await
        .expect("dropped");
    proved("every statement a read sends is reported to its step as it is sent");
}
