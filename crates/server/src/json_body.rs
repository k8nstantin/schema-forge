//! A request's body as JSON (task SF-88, step 5): its refusal is a fixed sentence naming only what was wrong (too large,
//! not JSON, a field missing or of another type), never the parser's own message, which can echo what was sent, a
//! secret among it.

use axum::body::Bytes;
use axum::extract::{FromRequest, Request};
use axum::http::StatusCode;
use serde::de::DeserializeOwned;

use crate::api_routes::ApiError;

/// A body read as JSON into `T`.
pub(crate) struct JsonBody<T>(pub T);

fn refused(why: &str) -> ApiError {
    ApiError::new(StatusCode::BAD_REQUEST, why.to_string())
}

impl<S: Send + Sync, T: DeserializeOwned> FromRequest<S> for JsonBody<T> {
    type Rejection = ApiError;

    async fn from_request(request: Request, state: &S) -> Result<JsonBody<T>, ApiError> {
        let Ok(bytes) = Bytes::from_request(request, state).await else {
            return Err(refused("the body is too large, or could not be read"));
        };
        serde_json::from_slice(&bytes)
            .map(JsonBody)
            .map_err(|e| match e.classify() {
                serde_json::error::Category::Data => refused("a field is missing, or one is not of its type"),
                _ => refused("the body is not JSON"),
            })
    }
}
