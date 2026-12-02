//! The engine's live part (docs/live_database_connections.xml: "a new optional part of the engine interface"): its
//! connection form, saving and removing a connection, the five steps of its test, the inventory of what a source holds,
//! and the steps and limits of its read, so the shared code draws every screen without naming a database. An engine
//! gives it through [`crate::Engine::live`]; one that reads only files has none to fake.

use async_trait::async_trait;
use schema_forge_store::Store;
use uuid::Uuid;

use crate::{EngineError, Kept, Source};

/// A choice of a field of kind [`FieldKind::OneOf`].
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Choice {
    /// Its value, the engine's own word.
    pub value: String,
    /// What a person reads.
    pub label: String,
}

/// What a field holds.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum FieldKind {
    /// Text.
    Text,
    /// A whole number.
    Number,
    /// One of the choices given.
    OneOf(Vec<Choice>),
    /// A path to a file.
    File,
    /// A secret: never among a connection's values, kept by the app (step 5) where the connection says.
    Secret,
}

/// A value of a field, as saved or as sent.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Value {
    /// Text, or a path.
    Text(String),
    /// A whole number.
    Number(i64),
    /// A choice's value.
    Choice(String),
}

/// One field of an engine's connection form, every key the engine's own: shared code draws it and never reads one.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct ConnectionField {
    /// Its key, the engine's own (`host`).
    pub key: String,
    /// What a person reads.
    pub label: String,
    /// What it holds.
    pub kind: FieldKind,
    /// Its value until changed.
    pub default: Option<Value>,
    /// A line of help.
    pub help: String,
    /// Whether it must be given.
    pub required: bool,
    /// Shown only when another field holds a value: (its key, the value).
    pub shown_when: Option<(String, String)>,
}

/// A field's value, by its key.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct FieldValue {
    /// The field's key.
    pub key: String,
    /// Its value.
    pub value: Value,
}

/// A connection as its engine saved it.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct SavedConnection {
    /// The connection's id.
    pub connection: Uuid,
    /// The engine's one line for the list (MySQL: `user@host:port`).
    pub points_to: String,
    /// The fields as saved, to edit; never a secret.
    pub values: Vec<FieldValue>,
    /// Where each secret its form names is kept, by the secret's key.
    pub secrets: Vec<(String, Kept)>,
}

/// The five steps of a connection's test, every engine's, in their order.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum TestStepKind {
    /// The source answers where the connection says.
    Reach,
    /// TLS as the connection asks.
    Secure,
    /// The account and its secret are accepted.
    SignIn,
    /// The source's version, and the version a design of it is made for.
    Version,
    /// What the source will not let the account read.
    Rights,
}

impl TestStepKind {
    /// The five, in order.
    pub const ALL: [TestStepKind; 5] = [
        TestStepKind::Reach,
        TestStepKind::Secure,
        TestStepKind::SignIn,
        TestStepKind::Version,
        TestStepKind::Rights,
    ];

    /// Its word in `cortex.connection_test_steps.step`.
    #[must_use]
    pub fn as_str(self) -> &'static str {
        match self {
            TestStepKind::Reach => "reach",
            TestStepKind::Secure => "secure",
            TestStepKind::SignIn => "sign_in",
            TestStepKind::Version => "version",
            TestStepKind::Rights => "rights",
        }
    }

    /// Its name for a person.
    #[must_use]
    pub fn name(self) -> &'static str {
        match self {
            TestStepKind::Reach => "reach",
            TestStepKind::Secure => "secure",
            TestStepKind::SignIn => "sign in",
            TestStepKind::Version => "version",
            TestStepKind::Rights => "rights",
        }
    }
}

/// How a step of a test went.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Outcome {
    /// It passed.
    Passed,
    /// It passed with something to say (TLS off, a kind the account cannot read).
    Warned,
    /// It failed.
    Failed,
    /// It was not tried, a step before it having failed.
    Skipped,
}

impl Outcome {
    /// Its word in `cortex.connection_test_steps.outcome`.
    #[must_use]
    pub fn as_str(self) -> &'static str {
        match self {
            Outcome::Passed => "passed",
            Outcome::Warned => "warned",
            Outcome::Failed => "failed",
            Outcome::Skipped => "skipped",
        }
    }
}

/// One step of a test, as it went.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct TestStep {
    /// Which.
    pub step: TestStepKind,
    /// How it went.
    pub outcome: Outcome,
    /// What it said, in words.
    pub said: String,
}

/// The five steps of a test from the steps an engine ran, in order until one failed: each step after the one that
/// failed, given or not, is skipped, saying which failed.
#[must_use]
pub fn completed(ran: Vec<TestStep>) -> Vec<TestStep> {
    let mut steps = Vec::with_capacity(TestStepKind::ALL.len());
    let mut failed: Option<TestStepKind> = None;
    for kind in TestStepKind::ALL {
        let given = ran.iter().find(|s| s.step == kind).cloned();
        steps.push(match (failed, given) {
            (None, Some(step)) => {
                if step.outcome == Outcome::Failed {
                    failed = Some(kind);
                }
                step
            }
            (Some(before), _) => skipped(kind, &format!("not tried: {} failed", before.name())),
            (None, None) => {
                failed = Some(kind);
                TestStep {
                    step: kind,
                    outcome: Outcome::Failed,
                    said: "the engine did not run this step".into(),
                }
            }
        });
    }
    steps
}

fn skipped(step: TestStepKind, said: &str) -> TestStep {
    TestStep {
        step,
        outcome: Outcome::Skipped,
        said: said.into(),
    }
}

/// Something an object needs, offered with it (the owner, 2026-11-30: "always offer it as an option").
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Need {
    /// The namespace of what it needs; None for an object of the server itself.
    pub namespace: Option<String>,
    /// Its name.
    pub name: String,
    /// Its kind (`cortex.object_kinds.id`).
    pub kind: String,
    /// Why, in words (`its foreign key fk_orders_customers refers to customers`).
    pub why: String,
    /// True where the model keeps a reference to it by its name when it is left out; false where only a body names it.
    pub keeps_by_name: bool,
}

/// One object a source holds.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct InventoryObject {
    /// Its namespace; None for an object of the server itself.
    pub namespace: Option<String>,
    /// Its name.
    pub name: String,
    /// Its kind (`cortex.object_kinds.id`).
    pub kind: String,
    /// What it needs.
    pub needs: Vec<Need>,
    /// The object of the same namespace that owns it, by its name: a trigger's table, read with it and never a need of
    /// it (a trigger is chosen with its table); None for an object no other owns.
    pub parent: Option<String>,
}

/// What a source holds, from its catalog, for the choice of what to read.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Inventory {
    /// The version a design of it is made for, as the cortex declares it.
    pub version: String,
    /// Its flavor.
    pub flavor: String,
    /// The kinds the source's version has (`cortex.object_kinds.id`).
    pub kinds: Vec<String>,
    /// Its namespaces, the empty ones among them.
    pub namespaces: Vec<String>,
    /// Every object it holds that a read can take.
    pub objects: Vec<InventoryObject>,
}

/// One step of a read, as the engine declares it for a version.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct ReadStepDecl {
    /// The engine's id for it.
    pub id: String,
    /// Its name.
    pub name: String,
    /// What it gathers, in words.
    pub gathers: String,
    /// Why, in words.
    pub why: String,
}

/// The live part of an engine.
#[async_trait]
pub trait Live: Send + Sync {
    /// The connection form, in its order.
    fn connection_fields(&self) -> Vec<ConnectionField>;

    /// Checks the values against the form and writes the connection as the engine's own account, the cortex's row and
    /// its own in one transaction: a new connection, or the one given. A value refused is named by its field
    /// ([`EngineError::Refused`]). A secret is never among the values.
    async fn save(
        &self,
        store: &Store,
        connection: Option<Uuid>,
        name: &str,
        comment: Option<&str>,
        values: &[FieldValue],
    ) -> Result<Uuid, EngineError>;

    /// The connections asked for, read as the engine's account in one query.
    async fn saved(&self, store: &Store, connections: &[Uuid]) -> Result<Vec<SavedConnection>, EngineError>;

    /// Deletes a connection as the engine's account, both rows together, and answers the secrets its form names, so
    /// the app can take their keychain entries. A running read's refusal comes back as it is.
    async fn remove(&self, store: &Store, connection: Uuid) -> Result<Vec<String>, EngineError>;

    /// The five steps, in order, each after a failed one skipped, saying why.
    async fn test(&self, store: &Store, source: &Source) -> Vec<TestStep>;

    /// What the source holds, and what each object needs.
    async fn inventory(&self, store: &Store, source: &Source) -> Result<Inventory, EngineError>;

    /// The read's steps at a version.
    fn read_steps(&self, version: &str) -> Vec<ReadStepDecl>;

    /// The gentle read's limits in force with this many connections, in words people understand.
    fn limits(&self, connections: usize) -> Vec<String>;
}

#[cfg(test)]
mod tests {
    use super::*;

    fn step(step: TestStepKind, outcome: Outcome, said: &str) -> TestStep {
        TestStep {
            step,
            outcome,
            said: said.into(),
        }
    }

    #[test]
    fn a_failed_test_step_skips_every_step_after_it_and_says_why() {
        // secure fails: sign in, version and rights are skipped, each saying secure failed, even one the engine gave
        let steps = completed(vec![
            step(TestStepKind::Reach, Outcome::Passed, "answered in 3 ms"),
            step(TestStepKind::Secure, Outcome::Failed, "the certificate is self-signed"),
            step(TestStepKind::SignIn, Outcome::Passed, "never to be shown"),
        ]);
        let kinds: Vec<TestStepKind> = steps.iter().map(|s| s.step).collect();
        assert_eq!(kinds, TestStepKind::ALL);
        assert_eq!(steps[0].outcome, Outcome::Passed);
        assert_eq!(steps[1].outcome, Outcome::Failed);
        assert_eq!(steps[1].said, "the certificate is self-signed");
        for s in &steps[2..] {
            assert_eq!(s.outcome, Outcome::Skipped, "{s:?}");
            assert_eq!(s.said, "not tried: secure failed");
        }
        // a warned step does not stop the test
        let warned = completed(vec![
            step(TestStepKind::Reach, Outcome::Passed, ""),
            step(TestStepKind::Secure, Outcome::Warned, "not encrypted"),
            step(TestStepKind::SignIn, Outcome::Passed, ""),
            step(TestStepKind::Version, Outcome::Passed, ""),
            step(TestStepKind::Rights, Outcome::Warned, "routines"),
        ]);
        assert!(warned.iter().all(|s| s.outcome != Outcome::Skipped));
        // a step the engine did not run fails, and the steps after it are skipped
        let short = completed(vec![step(TestStepKind::Reach, Outcome::Passed, "")]);
        assert_eq!(short[1].outcome, Outcome::Failed);
        assert_eq!(short[4].said, "not tried: secure failed");
    }
}
