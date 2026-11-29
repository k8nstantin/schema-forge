//! Who may ask the server anything (decision local-origin). It listens on 127.0.0.1 unless told otherwise and makes a
//! token at each launch, given to the canvas in the address's fragment, which a browser never sends to a server. Every
//! API request carries it in the header `X-Schema-Forge-Token`; the websocket, which a browser cannot give a header,
//! in its subprotocol `schema-forge.<token>`. A request from another origin is refused before anything is read:
//! an `Origin` that is not the server's own, or, when a browser sends none, a `Sec-Fetch-Site` that is not
//! `same-origin`. The canvas's own files carry no secret and are served to anyone who can reach the address.

use std::sync::Arc;

use axum::extract::{Request, State};
use axum::http::{HeaderMap, StatusCode};
use axum::middleware::Next;
use axum::response::{IntoResponse, Response};

use crate::Server;

/// The header that carries the token.
pub const TOKEN_HEADER: &str = "x-schema-forge-token";
/// The websocket's subprotocol, before the token.
pub const PROTOCOL_PREFIX: &str = "schema-forge.";

/// Equal, in a time that does not tell how much of the token was right.
pub(crate) fn same(a: &str, b: &str) -> bool {
    a.len() == b.len() && a.bytes().zip(b.bytes()).fold(0u8, |acc, (x, y)| acc | (x ^ y)) == 0
}

/// Whether the request comes from the server's own pages, or from no browser at all.
fn own_origin(server: &Server, headers: &HeaderMap, websocket: bool) -> bool {
    match headers.get("origin").and_then(|v| v.to_str().ok()) {
        Some(origin) => server.origins.iter().any(|o| o == origin),
        // a browser always sends an Origin on a websocket, and Sec-Fetch-Site on every request it makes
        None => {
            !websocket
                && headers
                    .get("sec-fetch-site")
                    .and_then(|v| v.to_str().ok())
                    .is_none_or(|site| site == "same-origin" || site == "none")
        }
    }
}

/// The token offered in a websocket's subprotocols, when it is the server's.
pub(crate) fn offered_token(server: &Server, headers: &HeaderMap) -> bool {
    headers
        .get_all("sec-websocket-protocol")
        .iter()
        .filter_map(|v| v.to_str().ok())
        .flat_map(|v| v.split(','))
        .filter_map(|p| p.trim().strip_prefix(PROTOCOL_PREFIX))
        .any(|token| same(token, &server.token))
}

/// Refuses an API request from another origin or without the token, before any handler reads anything.
pub(crate) async fn guard(State(server): State<Arc<Server>>, request: Request, next: Next) -> Response {
    let path = request.uri().path();
    if !path.starts_with("/api/") {
        return next.run(request).await;
    }
    let websocket = path == "/api/bell";
    let headers = request.headers();
    if !own_origin(&server, headers, websocket) {
        return (StatusCode::FORBIDDEN, "refused: not this server's own origin").into_response();
    }
    let token_ok = if websocket {
        offered_token(&server, headers)
    } else {
        headers
            .get(TOKEN_HEADER)
            .and_then(|v| v.to_str().ok())
            .is_some_and(|t| same(t, &server.token))
    };
    if !token_ok {
        return (StatusCode::UNAUTHORIZED, "refused: no token, or not this launch's").into_response();
    }
    next.run(request).await
}
