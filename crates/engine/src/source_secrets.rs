//! A source's secrets (decision connection-profiles): where each is kept is the app's, the same for every engine; the
//! engine's row says, for each secret its form names, where it is kept, and the engine asks the app for it only to open
//! a connection. It comes back as a [`SecretString`] (the secrecy crate): wiped when dropped, `[REDACTED]` when printed,
//! never serialized, read by `expose_secret()` only where the connection opens.

use async_trait::async_trait;
pub use secrecy::{ExposeSecret, SecretString};
use uuid::Uuid;

use crate::EngineError;

/// Where a secret is kept.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Kept {
    /// The operating system's keychain, the entry `schema-forge/<connection>/<secret>`; `secret` is the key of the
    /// form's field of kind Secret.
    Keychain {
        /// The secret's key in the engine's form (`password`).
        secret: String,
    },
    /// An environment variable, by its name, as the app started with it.
    Env {
        /// The variable's name.
        name: String,
    },
}

impl Kept {
    /// Its word in an engine's row and in the API (`keychain`, `env`).
    #[must_use]
    pub fn as_str(&self) -> &'static str {
        match self {
            Kept::Keychain { .. } => "keychain",
            Kept::Env { .. } => "env",
        }
    }
}

/// The app's keeping of secrets, which an engine asks when it opens a connection.
#[async_trait]
pub trait Secrets: Send + Sync {
    /// The secret kept as `kept` for a saved connection, or for none (the proofs' harness's address, whose password is
    /// never in the keychain).
    async fn secret(&self, connection: Option<Uuid>, kept: &Kept) -> Result<SecretString, EngineError>;
}

/// Secrets from environment variables alone: the proofs' harness's (task SF-88, step 4). A secret kept in the keychain
/// is refused, naming where it is kept.
#[derive(Clone, Copy, Debug, Default)]
pub struct EnvironmentSecrets;

#[async_trait]
impl Secrets for EnvironmentSecrets {
    async fn secret(&self, _: Option<Uuid>, kept: &Kept) -> Result<SecretString, EngineError> {
        match kept {
            Kept::Env { name } => std::env::var(name)
                .map(SecretString::from)
                .map_err(|e| EngineError::Source(format!("the environment variable {name}: {e}"))),
            Kept::Keychain { secret } => Err(EngineError::Unsupported(format!(
                "the secret {secret} is kept in the keychain, which this program does not read"
            ))),
        }
    }
}
