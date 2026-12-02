//! The Engine trait and its registry: what the core, the server and the canvas use to read a live database into a
//! design and to write a design back as SQL, without ever naming a database. An engine is a plugin like any other
//! (decision service-plugins): its crate lives beside its schema, and it is the only writer of its own namespace.
//! Nothing crosses the trait as untyped JSON.

mod live;
mod read_progress;
mod read_scope;
mod source_secrets;

use std::collections::BTreeMap;
use std::fmt;
use std::sync::Arc;
use std::time::Duration;

use arrow_schema::DataType;
use async_trait::async_trait;
use schema_forge_store::{Store, StoreError};
use uuid::Uuid;

pub use live::{
    Choice, ConnectionField, FieldKind, FieldValue, Inventory, InventoryObject, Live, Need, Outcome, ReadStepDecl,
    SavedConnection, TestStep, TestStepKind, Value, completed,
};
pub use read_progress::{NoProgress, ReadEvent, ReadProgress, StepState};
pub use read_scope::{ReadScope, Referred, ScopeObject, like};
pub use source_secrets::{EnvironmentSecrets, ExposeSecret, Kept, SecretString, Secrets};

/// Which source a read or a test is of: never how to reach it, which only its engine knows.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Location {
    /// A connection of the store: the engine reads its own row, as its own account.
    Saved(Uuid),
    /// The proofs' harness's `--source`, as the command line gave it, which only the engine parses (task SF-88,
    /// step 4), with where its password is kept and whether TLS is required, checked against the web's roots.
    Address {
        /// As given, without a password.
        address: String,
        /// Where its password is kept; None for an account with no password (the harness given no --password-env).
        password: Option<Kept>,
        /// Whether TLS is required and verified.
        tls: bool,
    },
}

/// A source to read: which one, the app's keeping of its secrets, and how gently. It holds no secret, so it prints
/// none and its clones print none.
#[derive(Clone)]
pub struct Source {
    /// Which source.
    pub location: Location,
    /// Where the engine asks for each secret its connection names.
    pub secrets: Arc<dyn Secrets>,
    /// How many connections the read may open at once, at least one.
    pub connections: usize,
}

impl fmt::Debug for Source {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("Source")
            .field("location", &self.location)
            .field("connections", &self.connections)
            .finish_non_exhaustive()
    }
}

/// What a server says it is, read before anything else: the version and flavor a design of it is made for, its own
/// identity and the account the engine signed in as, which a read records (`cortex.source_reads`).
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Probe {
    /// The engine's version as the cortex declares it (the server's major and minor: `8.0`).
    pub version: String,
    /// The engine's flavor as the server tells it (`mysql`, `percona`).
    pub flavor: String,
    /// The source's own identity as it gives it (MySQL: `@@server_uuid`); None for a source that gives none.
    pub identity: Option<String>,
    /// The account the engine signed in as, as the source names it (MySQL: `CURRENT_USER()`).
    pub account: String,
}

/// What an import did.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct ImportReport {
    /// The server's full version as it gave it.
    pub version: String,
    /// The flavor the design was imported as.
    pub flavor: String,
    /// How many objects were stored.
    pub objects: usize,
    /// How many rows were stored in all.
    pub rows: usize,
    /// How many statements were sent to the store, `begin_operation`'s among them.
    pub statements: usize,
    /// How long the read of the server took.
    pub read: Duration,
    /// How long storing took.
    pub stored: Duration,
}

/// What can go wrong in an engine.
#[derive(Debug, thiserror::Error)]
pub enum EngineError {
    /// The server could not be read, or said something the engine does not know.
    #[error("{0}")]
    Source(String),
    /// The store refused or failed.
    #[error(transparent)]
    Store(#[from] StoreError),
    /// The engine does not support what was asked.
    #[error("not supported: {0}")]
    Unsupported(String),
    /// A value of a connection's form was refused, named by its field.
    #[error("{field}: {why}")]
    Refused {
        /// The field's key.
        field: String,
        /// Why, in words.
        why: String,
    },
}

/// How faithfully an engine's type is held as an Arrow type.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Fidelity {
    /// Every value and its range are kept.
    Exact,
    /// Every value is kept, but something about the type is not; the reason.
    Approximate(String),
    /// Values do not survive as the type says; the reason.
    Lost(String),
}

/// An engine's column type as an Arrow type, and what that costs.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Mapped {
    /// The Arrow type.
    pub data_type: DataType,
    /// What it keeps.
    pub fidelity: Fidelity,
}

/// What one object does to another, as a body or the model states it (decision insight-layer); its word is
/// `insight.links.verb`.
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub enum LinkVerb {
    /// Calls a routine.
    Calls,
    /// Reads a table or view.
    Reads,
    /// Inserts into, updates, deletes from or empties a table.
    Writes,
    /// Makes a table.
    Creates,
    /// Changes a table: alters, renames, or makes or drops an index on it.
    Alters,
    /// Drops a table.
    Drops,
    /// Is on a table (a trigger).
    On,
    /// References a table by a foreign key.
    References,
    /// Uses an object as the engine declares (a library, a MERGE table's tables).
    Uses,
}

impl LinkVerb {
    /// Its word in `insight.links.verb`.
    #[must_use]
    pub fn as_str(self) -> &'static str {
        match self {
            LinkVerb::Calls => "calls",
            LinkVerb::Reads => "reads",
            LinkVerb::Writes => "writes",
            LinkVerb::Creates => "creates",
            LinkVerb::Alters => "alters",
            LinkVerb::Drops => "drops",
            LinkVerb::On => "on",
            LinkVerb::References => "references",
            LinkVerb::Uses => "uses",
        }
    }
}

/// Where in a body a fact was read: the evidence a person checks it against.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Evidence {
    /// The line of the body it is on, from 1.
    pub line: i32,
    /// The statement it is in, as written, its runs of white space made one space.
    pub statement: String,
}

/// One fact an object's body states about another object, as the engine reads it (task SF-158, step 10).
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct BodyLink {
    /// The object whose body states it.
    pub object: Uuid,
    /// What it does to the other.
    pub verb: LinkVerb,
    /// The object it names, when the name resolves in the design.
    pub target: Option<Uuid>,
    /// The namespace of the name, as written or implied (the object's own); None when the name gives none and none
    /// can be implied (a namespace built while it runs).
    pub target_namespace: Option<String>,
    /// The name as written, unquoted; None for a name built while it runs.
    pub target_name: Option<String>,
    /// For a name built while it runs, a LIKE pattern of its fixed parts (`log\_%`).
    pub pattern: Option<String>,
    /// Where in the body it was read; None for what the engine knows without reading a body (a trigger's table).
    pub evidence: Option<Evidence>,
}

/// A database engine, as a plugin.
#[async_trait]
pub trait Engine: Send + Sync {
    /// Its id in `cortex.engines` (`mysql`).
    fn id(&self) -> &'static str;

    /// Its namespace, and the account that writes it (`engine_mysql`, whose account is `engine_mysql_service`).
    fn namespace(&self) -> &'static str;

    /// Asks the server what it is, before anything is read or stored: the version and flavor a design of it is made
    /// for. A version the cortex does not declare for the engine is refused here, naming the server's version and the
    /// declared ones.
    async fn probe(&self, store: &Store, source: &Source) -> Result<Probe, EngineError>;

    /// Reads the server first, holding no transaction in the store, then writes every row in one operation of the
    /// given open turn, as the plugin's own account, through [`Store::write`] and `begin_operation`. It reads exactly
    /// the objects the scope gives, keeps every reference to an object the server holds and the scope leaves out by
    /// its name, and tells `progress` every step and every statement as it is sent.
    async fn import(
        &self,
        store: &Store,
        source: &Source,
        scope: &ReadScope,
        progress: &dyn ReadProgress,
        design: Uuid,
        turn: Uuid,
    ) -> Result<ImportReport, EngineError>;

    /// Its live part, when it can connect to a source; None by default.
    fn live(&self) -> Option<&dyn Live> {
        None
    }

    /// Loads the design's rows as the plugin's account and returns the SQL that makes it.
    async fn write(&self, store: &Store, design: Uuid) -> Result<String, EngineError>;

    /// One object's statements, word for word as [`Engine::write`] gives them for that object, in their order there,
    /// with the session settings each is written under; taken from the same writer, never a second one. Empty for an
    /// object the write gives nothing.
    async fn write_object(&self, store: &Store, design: Uuid, object: Uuid) -> Result<String, EngineError>;

    /// Every object's statements, as [`Engine::write_object`] gives each, from one write: what the server keeps in
    /// memory so a screen never asks the store for one object's SQL (rule no-query-per-screen). An object the write
    /// gives nothing is absent.
    async fn write_objects(&self, store: &Store, design: Uuid) -> Result<BTreeMap<Uuid, String>, EngineError>;

    /// Every fact the design's bodies state about its objects (what each routine, trigger, event and view calls,
    /// reads, writes, makes, changes or drops, and the table each trigger is on), in the order each body states them,
    /// read as the plugin's account (decision insight-layer). The model's own facts (declared dependencies, foreign
    /// keys) are not the engine's to repeat.
    async fn read_links(&self, store: &Store, design: Uuid) -> Result<Vec<BodyLink>, EngineError>;

    /// An engine column type as an Arrow type.
    fn arrow_type(&self, column_type: &str) -> Mapped;
}

/// The engines a process holds, by id.
#[derive(Default)]
pub struct Registry {
    engines: BTreeMap<&'static str, Box<dyn Engine>>,
}

impl Registry {
    /// A registry with no engine.
    #[must_use]
    pub fn new() -> Registry {
        Registry::default()
    }

    /// Adds an engine. A second engine of an id already held is ignored.
    #[must_use]
    pub fn with(mut self, engine: Box<dyn Engine>) -> Registry {
        self.engines.entry(engine.id()).or_insert(engine);
        self
    }

    /// The engine of an id.
    #[must_use]
    pub fn get(&self, id: &str) -> Option<&dyn Engine> {
        self.engines.get(id).map(Box::as_ref)
    }

    /// Every id held, in order.
    #[must_use]
    pub fn ids(&self) -> Vec<&'static str> {
        self.engines.keys().copied().collect()
    }

    /// The live part of the engine of an id; an engine not held, or one that cannot connect, is refused by name.
    pub fn live(&self, id: &str) -> Result<&dyn Live, EngineError> {
        let engine = self.get(id).ok_or_else(|| {
            EngineError::Unsupported(format!("no engine {id}: this app holds {}", self.ids().join(", ")))
        })?;
        engine
            .live()
            .ok_or_else(|| EngineError::Unsupported(format!("the engine {id} cannot connect to a source")))
    }
}

#[cfg(test)]
mod tests {
    use std::sync::Mutex;

    use super::*;

    /// An engine of the test's own, so shared code is tried on engines it does not name.
    struct Test {
        id: &'static str,
        namespace: &'static str,
    }

    /// An engine of the test's own with a live part: its saved connections are rows in memory, each saying where its
    /// secret is kept, and its probe opens a "connection" by asking the source's secrets for that one.
    struct Connecting {
        rows: Vec<(Uuid, Kept)>,
    }

    impl Connecting {
        /// What signing in to a source does here: the secret asked for where its row (or its address) says.
        async fn sign_in(&self, source: &Source) -> Result<SecretString, EngineError> {
            match &source.location {
                Location::Saved(id) => {
                    let kept = self
                        .rows
                        .iter()
                        .find(|(row, _)| row == id)
                        .map(|(_, kept)| kept)
                        .ok_or_else(|| EngineError::Source(format!("no connection {id}")))?;
                    source.secrets.secret(Some(*id), kept).await
                }
                Location::Address {
                    password: Some(kept), ..
                } => source.secrets.secret(None, kept).await,
                Location::Address { password: None, .. } => Ok(SecretString::from("")),
            }
        }
    }

    #[async_trait]
    impl Engine for Connecting {
        fn id(&self) -> &'static str {
            "connecting"
        }
        fn namespace(&self) -> &'static str {
            "engine_connecting"
        }
        async fn probe(&self, _: &Store, source: &Source) -> Result<Probe, EngineError> {
            let secret = self.sign_in(source).await?;
            Ok(Probe {
                version: "1".into(),
                flavor: "connecting".into(),
                identity: None,
                // what the secret let it sign in as, so the test sees which secret it was given
                account: secret.expose_secret().to_string(),
            })
        }
        async fn import(
            &self,
            _: &Store,
            _: &Source,
            _: &ReadScope,
            _: &dyn ReadProgress,
            _: Uuid,
            _: Uuid,
        ) -> Result<ImportReport, EngineError> {
            Err(EngineError::Unsupported("a test engine reads nothing".into()))
        }
        async fn write(&self, _: &Store, _: Uuid) -> Result<String, EngineError> {
            Err(EngineError::Unsupported("a test engine writes nothing".into()))
        }
        async fn write_object(&self, _: &Store, _: Uuid, _: Uuid) -> Result<String, EngineError> {
            Err(EngineError::Unsupported("a test engine writes nothing".into()))
        }
        async fn write_objects(&self, _: &Store, _: Uuid) -> Result<BTreeMap<Uuid, String>, EngineError> {
            Err(EngineError::Unsupported("a test engine writes nothing".into()))
        }
        async fn read_links(&self, _: &Store, _: Uuid) -> Result<Vec<BodyLink>, EngineError> {
            Err(EngineError::Unsupported("a test engine reads nothing".into()))
        }
        fn arrow_type(&self, _: &str) -> Mapped {
            Mapped {
                data_type: DataType::Utf8,
                fidelity: Fidelity::Exact,
            }
        }
        fn live(&self) -> Option<&dyn Live> {
            Some(self)
        }
    }

    #[async_trait]
    impl Live for Connecting {
        fn connection_fields(&self) -> Vec<ConnectionField> {
            Vec::new()
        }
        async fn save(
            &self,
            _: &Store,
            _: Option<Uuid>,
            _: &str,
            _: Option<&str>,
            _: &[FieldValue],
        ) -> Result<Uuid, EngineError> {
            Err(EngineError::Unsupported("a test engine saves nothing".into()))
        }
        async fn saved(&self, _: &Store, _: &[Uuid]) -> Result<Vec<SavedConnection>, EngineError> {
            Ok(Vec::new())
        }
        async fn remove(&self, _: &Store, _: Uuid) -> Result<Vec<String>, EngineError> {
            Ok(Vec::new())
        }
        async fn test(&self, _: &Store, _: &Source) -> Vec<TestStep> {
            completed(Vec::new())
        }
        async fn inventory(&self, _: &Store, _: &Source) -> Result<Inventory, EngineError> {
            Ok(Inventory::default())
        }
        fn read_steps(&self, _: &str) -> Vec<ReadStepDecl> {
            Vec::new()
        }
        fn limits(&self, _: usize) -> Vec<String> {
            Vec::new()
        }
    }

    /// The app's keeping, for a test: a secret per (connection, place), and every ask recorded.
    #[derive(Default)]
    struct Recorded {
        kept: Vec<(Option<Uuid>, Kept, &'static str)>,
        asked: Mutex<Vec<(Option<Uuid>, Kept)>>,
    }

    #[async_trait]
    impl Secrets for Recorded {
        async fn secret(&self, connection: Option<Uuid>, kept: &Kept) -> Result<SecretString, EngineError> {
            if let Ok(mut asked) = self.asked.lock() {
                asked.push((connection, kept.clone()));
            }
            self.kept
                .iter()
                .find(|(c, k, _)| *c == connection && k == kept)
                .map(|(_, _, s)| SecretString::from(*s))
                .ok_or_else(|| EngineError::Source("no such secret".into()))
        }
    }

    /// A store whose server is never reached: the test engine asks it nothing.
    fn unreached_store() -> Store {
        Store::new(
            schema_forge_store::Endpoint::new("127.0.0.1", 1),
            schema_forge_store::Accounts::default(),
        )
    }

    #[async_trait]
    impl Engine for Test {
        fn id(&self) -> &'static str {
            self.id
        }
        fn namespace(&self) -> &'static str {
            self.namespace
        }
        async fn probe(&self, _: &Store, _: &Source) -> Result<Probe, EngineError> {
            Err(EngineError::Unsupported("a test engine reads nothing".into()))
        }
        async fn import(
            &self,
            _: &Store,
            _: &Source,
            _: &ReadScope,
            _: &dyn ReadProgress,
            _: Uuid,
            _: Uuid,
        ) -> Result<ImportReport, EngineError> {
            Err(EngineError::Unsupported("a test engine reads nothing".into()))
        }
        async fn write(&self, _: &Store, _: Uuid) -> Result<String, EngineError> {
            Err(EngineError::Unsupported("a test engine writes nothing".into()))
        }
        async fn write_object(&self, _: &Store, _: Uuid, _: Uuid) -> Result<String, EngineError> {
            Err(EngineError::Unsupported("a test engine writes nothing".into()))
        }
        async fn write_objects(&self, _: &Store, _: Uuid) -> Result<BTreeMap<Uuid, String>, EngineError> {
            Err(EngineError::Unsupported("a test engine writes nothing".into()))
        }
        async fn read_links(&self, _: &Store, _: Uuid) -> Result<Vec<BodyLink>, EngineError> {
            Err(EngineError::Unsupported("a test engine reads nothing".into()))
        }
        fn arrow_type(&self, _: &str) -> Mapped {
            Mapped {
                data_type: DataType::Utf8,
                fidelity: Fidelity::Exact,
            }
        }
    }

    #[test]
    fn the_registry_finds_each_engine_by_its_id_once() {
        let registry = Registry::new()
            .with(Box::new(Test {
                id: "alpha",
                namespace: "engine_alpha",
            }))
            .with(Box::new(Test {
                id: "beta",
                namespace: "engine_beta",
            }))
            // a second engine of one id is ignored: the first stays
            .with(Box::new(Test {
                id: "alpha",
                namespace: "engine_other",
            }));
        assert_eq!(registry.ids(), vec!["alpha", "beta"]);
        assert_eq!(registry.get("alpha").map(Engine::namespace), Some("engine_alpha"));
        assert_eq!(registry.get("beta").map(Engine::namespace), Some("engine_beta"));
        assert!(registry.get("gamma").is_none());
    }

    #[tokio::test]
    async fn a_source_s_debug_never_shows_its_secret() {
        let id = Uuid::now_v7();
        let kept = Kept::Keychain {
            secret: "password".into(),
        };
        let secrets = Recorded {
            kept: vec![(Some(id), kept.clone(), "hunter2-never-shown")],
            ..Recorded::default()
        };
        let source = Source {
            location: Location::Saved(id),
            secrets: Arc::new(secrets),
            connections: 4,
        };
        let copy = source.clone();
        // the source holds where its secret is kept, never the secret: neither it nor its clone prints one
        for shown in [format!("{source:?}"), format!("{copy:?}"), format!("{source:#?}")] {
            assert!(!shown.contains("hunter2"), "{shown}");
            assert!(shown.contains(&id.to_string()), "{shown}");
        }
        // the secret itself, once asked for, prints redacted
        let secret = source.secrets.secret(Some(id), &kept).await.expect("the secret");
        let shown = format!("{secret:?}");
        assert!(!shown.contains("hunter2") && shown.contains("REDACTED"), "{shown}");
        // an address holds no password either: only where it is kept
        let address = Source {
            location: Location::Address {
                address: "test://user@host:1".into(),
                password: Some(Kept::Env {
                    name: "TEST_PASSWORD".into(),
                }),
                tls: true,
            },
            secrets: Arc::new(EnvironmentSecrets),
            connections: 1,
        };
        let shown = format!("{address:?}");
        assert!(
            shown.contains("test://user@host:1") && shown.contains("TEST_PASSWORD"),
            "{shown}"
        );
    }

    #[test]
    fn an_engine_with_no_live_part_is_refused_by_name() {
        let registry = Registry::new()
            .with(Box::new(Test {
                id: "files",
                namespace: "engine_files",
            }))
            .with(Box::new(Connecting { rows: Vec::new() }));
        let refused = registry
            .live("files")
            .err()
            .expect("an engine with no live part is refused");
        assert_eq!(
            refused.to_string(),
            "not supported: the engine files cannot connect to a source"
        );
        let missing = registry.live("gamma").err().expect("an engine not held is refused");
        assert!(missing.to_string().contains("no engine gamma"), "{missing}");
        assert!(registry.live("connecting").is_ok());
    }

    #[tokio::test]
    async fn a_source_s_secret_comes_from_the_place_its_connection_names_and_from_nowhere_else() {
        let (env_kept, keychain_kept) = (Uuid::now_v7(), Uuid::now_v7());
        let in_env = Kept::Env {
            name: "SF_TEST_SECRET".into(),
        };
        let in_keychain = Kept::Keychain {
            secret: "password".into(),
        };
        let engine = Connecting {
            rows: vec![(env_kept, in_env.clone()), (keychain_kept, in_keychain.clone())],
        };
        // the app keeps a secret in each place for each connection: only the one the row names may be handed over
        let secrets = Arc::new(Recorded {
            kept: vec![
                (Some(env_kept), in_env.clone(), "from-the-environment"),
                (Some(env_kept), in_keychain.clone(), "wrong-place"),
                (Some(keychain_kept), in_keychain.clone(), "from-the-keychain"),
                (Some(keychain_kept), in_env.clone(), "wrong-place"),
                (None, in_env.clone(), "the-harness's"),
            ],
            ..Recorded::default()
        });
        let store = unreached_store();
        let source = |location| Source {
            location,
            secrets: secrets.clone(),
            connections: 1,
        };
        let env_probe = engine
            .probe(&store, &source(Location::Saved(env_kept)))
            .await
            .expect("signed in");
        assert_eq!(env_probe.account, "from-the-environment");
        let keychain_probe = engine
            .probe(&store, &source(Location::Saved(keychain_kept)))
            .await
            .expect("signed in");
        assert_eq!(keychain_probe.account, "from-the-keychain");
        let address = Location::Address {
            address: "test://user@host:1".into(),
            password: Some(in_env.clone()),
            tls: false,
        };
        assert_eq!(
            engine.probe(&store, &source(address)).await.expect("signed in").account,
            "the-harness's"
        );
        let asked = secrets.asked.lock().expect("the asks").clone();
        assert_eq!(
            asked,
            vec![
                (Some(env_kept), in_env),
                (Some(keychain_kept), in_keychain.clone()),
                (
                    None,
                    Kept::Env {
                        name: "SF_TEST_SECRET".into()
                    }
                )
            ],
            "the engine asked only for the place each connection names"
        );
        // the harness's keeping reads the environment variable named, and refuses the keychain, which it does not read
        let path = std::env::var("PATH").expect("PATH is set");
        let read = EnvironmentSecrets
            .secret(None, &Kept::Env { name: "PATH".into() })
            .await
            .expect("PATH");
        assert_eq!(read.expose_secret(), path);
        let refused = EnvironmentSecrets
            .secret(None, &in_keychain)
            .await
            .expect_err("the keychain is refused");
        assert!(refused.to_string().contains("keychain"), "{refused}");
    }
}
