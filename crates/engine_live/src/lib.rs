//! The contract every engine's live part keeps (docs/live_database_connections.xml): the form it declares, the
//! connection it saves, the five steps of its test; and the app's keeping of secrets, the same for every engine.
//! Nothing here names an engine: an engine's crate fills these types, and the registry of installed engines hands
//! them to axon.

use serde::Serialize;

/// One field of an engine's connection form, as the engine declares it; shared code draws it and never reads it.
#[derive(Serialize, Clone, Debug)]
pub struct Field {
    pub key: &'static str,
    pub label: &'static str,
    pub kind: FieldKind,
    pub required: bool,
    pub default: Option<&'static str>,
    pub hint: Option<&'static str>,
    pub choices: Vec<Choice>,
}

#[derive(Serialize, Clone, Copy, Debug, PartialEq, Eq)]
#[serde(rename_all = "snake_case")]
pub enum FieldKind {
    Text,
    Number,
    Choice,
}

#[derive(Serialize, Clone, Debug)]
pub struct Choice {
    pub id: &'static str,
    pub label: &'static str,
}

/// An engine's connection form: its title and fields. The secret is not a field: every engine's secret is asked for
/// and kept by the app (keychain or an environment variable), never by the form.
#[derive(Serialize, Clone, Debug)]
pub struct Form {
    pub title: &'static str,
    pub fields: Vec<Field>,
}

/// Where a connection's secret is kept: the operating system's keychain (with the value to keep, given once, when the
/// connection is saved), or an environment variable named here that axon was started with.
pub enum SecretKept {
    Keychain(String),
    Env(String),
}

/// A connection as the Connections page lists it, worked out by its engine from its own row: where it points, the
/// account it signs in as, and how it is secured, in the engine's words.
#[derive(Serialize, Clone, Debug)]
pub struct Summary {
    pub id: String,
    pub points_to: String,
    pub user: String,
    pub security: String,
}

/// The five steps of every test, in their order (cortex.connection_test_steps, its step check).
pub const STEPS: [&str; 5] = ["reach", "secure", "sign_in", "version", "rights"];

#[derive(Serialize, Clone, Copy, Debug, PartialEq, Eq)]
#[serde(rename_all = "snake_case")]
pub enum Outcome {
    Passed,
    Warned,
    Failed,
    Skipped,
}

impl Outcome {
    /// As cortex.connection_test_steps keeps it (its outcome check).
    pub fn as_str(self) -> &'static str {
        match self {
            Outcome::Passed => "passed",
            Outcome::Warned => "warned",
            Outcome::Failed => "failed",
            Outcome::Skipped => "skipped",
        }
    }
}

/// One step of a test: which, how it ended, and what the source said (never a secret).
#[derive(Serialize, Clone, Debug)]
pub struct Step {
    pub step: &'static str,
    pub outcome: Outcome,
    pub said: String,
}

/// A test run whole: every step in order, the source's version when it was read, and the account's grants as the
/// source gave them.
#[derive(Serialize, Clone, Debug)]
pub struct TestResult {
    pub steps: Vec<Step>,
    pub source_version: Option<String>,
    pub rights: Vec<String>,
}

impl TestResult {
    /// Passed when no step failed or was skipped (a warning still passes: off and required TLS are warned).
    pub fn passed(&self) -> bool {
        self.steps.iter().all(|s| matches!(s.outcome, Outcome::Passed | Outcome::Warned))
    }
}

/// Fills every step not yet run as skipped, saying which step (`stopped_at`) stopped the test.
pub fn skip_after(steps: &mut Vec<Step>, stopped_at: &'static str) {
    for name in STEPS.iter().skip(steps.len()) {
        steps.push(Step { step: name, outcome: Outcome::Skipped, said: format!("not run: {} failed", stopped_at.replace('_', " ")) });
    }
}

/// The app's keeping of secrets (docs/live_database_connections.xml, Secrets): the keychain entry of a connection's
/// secret is service "schema-forge", account "<connection id>/<secret>".
pub mod secrets {
    use keyring::v1::Entry;

    const SERVICE: &str = "schema-forge";

    fn entry(connection: &str, secret: &str) -> Result<Entry, String> {
        Entry::new(SERVICE, &format!("{connection}/{secret}")).map_err(|e| format!("the keychain: {e}"))
    }

    pub fn keep(connection: &str, secret: &str, value: &str) -> Result<(), String> {
        entry(connection, secret)?.set_password(value).map_err(|e| format!("the keychain did not keep the secret: {e}"))
    }

    pub fn read(connection: &str, secret: &str) -> Result<String, String> {
        entry(connection, secret)?.get_password().map_err(|e| format!("the keychain holds no secret {secret} of this connection: {e}"))
    }

    pub fn forget(connection: &str, secret: &str) -> Result<(), String> {
        entry(connection, secret)?.delete_credential().map_err(|e| format!("the keychain did not remove the secret: {e}"))
    }

    /// An environment variable's value, by name, as axon was started with it.
    pub fn from_env(name: &str) -> Result<String, String> {
        std::env::var(name).map_err(|_| format!("axon was not started with the environment variable {name}"))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn skipped_steps_follow_the_failed_one() {
        let mut steps = vec![Step { step: "reach", outcome: Outcome::Passed, said: "answered".into() },
                             Step { step: "secure", outcome: Outcome::Failed, said: "no TLS".into() }];
        skip_after(&mut steps, "secure");
        assert_eq!(steps.iter().map(|s| s.step).collect::<Vec<_>>(), STEPS);
        assert!(steps[2..].iter().all(|s| s.outcome == Outcome::Skipped && s.said == "not run: secure failed"));
        assert!(!TestResult { steps, source_version: None, rights: vec![] }.passed());
    }

    #[test]
    fn warned_steps_still_pass() {
        let steps = STEPS.iter().map(|s| Step { step: s, outcome: if *s == "secure" { Outcome::Warned } else { Outcome::Passed }, said: "x".into() }).collect();
        assert!(TestResult { steps, source_version: None, rights: vec![] }.passed());
    }
}
