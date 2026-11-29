//! The Engine trait and its registry: what the core, the server and the canvas use to read a live database into a
//! design and to write a design back as SQL, without ever naming a database. An engine is a plugin like any other
//! (decision service-plugins): its crate lives beside its schema, and it is the only writer of its own namespace.
//! Nothing crosses the trait as untyped JSON.

use std::collections::BTreeMap;
use std::fmt;
use std::time::Duration;

use arrow_schema::DataType;
use async_trait::async_trait;
use schema_forge_store::{Store, StoreError};
use uuid::Uuid;

/// A server to read: where it is, as whom, and how gently.
#[derive(Clone)]
pub struct Source {
    /// Where it is and as whom, without the password (`mysql://user@host:port`).
    pub url: String,
    /// The password of that user. Never printed: [`Source`]'s `Debug` leaves it out.
    pub password: String,
    /// Whether TLS is required, the server's certificate checked against the web's trusted roots.
    pub tls: bool,
    /// How many connections the read may open at once, at least one.
    pub connections: usize,
}

impl fmt::Debug for Source {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("Source")
            .field("url", &self.url)
            .field("password", &"***")
            .field("tls", &self.tls)
            .field("connections", &self.connections)
            .finish()
    }
}

/// What a server says it is, read before anything else: the version and flavor a design of it is made for.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Probe {
    /// The engine's version as the cortex declares it (the server's major and minor: `8.0`).
    pub version: String,
    /// The engine's flavor as the server tells it (`mysql`, `percona`).
    pub flavor: String,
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
    /// given open turn, as the plugin's own account, through [`Store::write`] and `begin_operation`.
    async fn import(
        &self,
        store: &Store,
        source: &Source,
        design: Uuid,
        turn: Uuid,
    ) -> Result<ImportReport, EngineError>;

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
}

#[cfg(test)]
mod tests {
    use super::*;

    /// An engine of the test's own, so shared code is tried on engines it does not name.
    struct Test {
        id: &'static str,
        namespace: &'static str,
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
        async fn import(&self, _: &Store, _: &Source, _: Uuid, _: Uuid) -> Result<ImportReport, EngineError> {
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

    #[test]
    fn a_source_s_debug_never_shows_its_password() {
        let source = Source {
            url: "test://user@host:1".into(),
            password: "hunter2-never-shown".into(),
            tls: true,
            connections: 4,
        };
        let shown = format!("{source:?}");
        assert!(!shown.contains("hunter2"), "{shown}");
        assert!(shown.contains("test://user@host:1"), "{shown}");
    }
}
