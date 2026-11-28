//! The read of a live server: gentle, concurrent over a small pool, typed.

use schema_forge_engine::EngineError;

/// A failure of the server's driver, as the engine's error.
pub(crate) fn source(e: mysql_async::Error) -> EngineError {
    EngineError::Source(e.to_string())
}
