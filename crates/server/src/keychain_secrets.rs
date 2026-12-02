//! The app's keeping of a connection's secrets (task SF-88, step 5; decision connection-profiles): the operating
//! system's keychain, its entry `schema-forge/<connection id>/<secret>` (the service `schema-forge`, the account
//! `<connection id>/<secret>`), written by the one route that takes a secret and read only when the engine asks for it
//! to open a connection; or an environment variable by name, the one `schema-forge serve` started with, so one set later
//! is not seen until serve starts again. Every keychain call runs in tokio's `spawn_blocking`, since they block.
//!
//! The keychain is keyring-core's default store: `schema-forge serve` installs the platform's own (macOS' keychain,
//! Windows' credential manager, the secret service on Linux) through keyring's v1 at startup; the tests install
//! keyring-core's mock store.

use async_trait::async_trait;
use schema_forge_engine::{EngineError, Kept, SecretString, Secrets};
use secrecy::ExposeSecret;
use uuid::Uuid;

/// The keychain's service for every entry the app makes.
pub const SERVICE: &str = "schema-forge";

/// The keychain's account of a connection's secret.
#[must_use]
pub fn account(connection: Uuid, secret: &str) -> String {
    format!("{connection}/{secret}")
}

/// The server's secrets: the keychain, and the environment serve started with.
#[derive(Clone, Copy, Debug, Default)]
pub(crate) struct KeychainSecrets;

#[async_trait]
impl Secrets for KeychainSecrets {
    async fn secret(&self, connection: Option<Uuid>, kept: &Kept) -> Result<SecretString, EngineError> {
        match kept {
            Kept::Env { name } => std::env::var(name).map(SecretString::from).map_err(|_| {
                EngineError::Source(format!(
                    "the environment variable {name} is not set in the environment schema-forge serve started with"
                ))
            }),
            Kept::Keychain { secret } => {
                let Some(connection) = connection else {
                    return Err(EngineError::Unsupported(
                        "a secret in the keychain belongs to a saved connection".into(),
                    ));
                };
                match read(connection, secret).await {
                    Ok(Some(value)) => Ok(value),
                    Ok(None) => Err(EngineError::Source(format!(
                        "the keychain holds no {secret} for this connection: give it on the Connections page"
                    ))),
                    Err(why) => Err(EngineError::Source(why)),
                }
            }
        }
    }
}

/// A keychain call, off the async threads; its error said in words, never with the secret.
async fn blocking<T: Send + 'static>(
    work: impl FnOnce() -> Result<T, keyring_core::Error> + Send + 'static,
) -> Result<T, String> {
    match tokio::task::spawn_blocking(work).await {
        Ok(Ok(value)) => Ok(value),
        Ok(Err(e)) => Err(format!("the keychain: {}", said(&e))),
        Err(_) => Err("the keychain's call stopped".into()),
    }
}

/// A keychain error in words: its kind, never the data some variants carry.
fn said(e: &keyring_core::Error) -> &'static str {
    match e {
        keyring_core::Error::NoEntry => "no entry",
        keyring_core::Error::NoStorageAccess(_) => "it could not be reached (is it locked?)",
        keyring_core::Error::NoDefaultStore => "no keychain is set up for this app",
        keyring_core::Error::PlatformFailure(_) => "the system's keychain failed",
        _ => "it refused the entry",
    }
}

/// The secret kept for a connection, if the keychain holds one.
pub(crate) async fn read(connection: Uuid, secret: &str) -> Result<Option<SecretString>, String> {
    let account = account(connection, secret);
    blocking(move || {
        let entry = keyring_core::Entry::new(SERVICE, &account)?;
        match entry.get_password() {
            Ok(value) => Ok(Some(SecretString::from(value))),
            Err(keyring_core::Error::NoEntry) => Ok(None),
            Err(e) => Err(e),
        }
    })
    .await
}

/// Whether the keychain holds a secret for a connection.
pub(crate) async fn holds(connection: Uuid, secret: &str) -> bool {
    matches!(read(connection, secret).await, Ok(Some(_)))
}

/// Keeps a connection's secret in the keychain.
pub(crate) async fn write(connection: Uuid, secret: &str, value: SecretString) -> Result<(), String> {
    let account = account(connection, secret);
    blocking(move || keyring_core::Entry::new(SERVICE, &account)?.set_password(value.expose_secret())).await
}

/// Takes a connection's secret out of the keychain; none there is no error.
pub(crate) async fn remove(connection: Uuid, secret: &str) -> Result<(), String> {
    let account = account(connection, secret);
    blocking(
        move || match keyring_core::Entry::new(SERVICE, &account)?.delete_credential() {
            Ok(()) | Err(keyring_core::Error::NoEntry) => Ok(()),
            Err(e) => Err(e),
        },
    )
    .await
}
