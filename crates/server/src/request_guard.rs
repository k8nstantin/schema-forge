//! Who may ask the server anything (decision local-origin, as revised on 2026-11-30: no token). Listening on 127.0.0.1
//! is no boundary on its own: a web page can reach a local port through the browser, and a page reached through a
//! rebound name (DNS rebinding) has its requests sent as same-origin. So, first and on every request, the canvas's files
//! among them, the Host must be one of the server's own authorities (the address it listens on with its port, and
//! 127.0.0.1:<port> and localhost:<port> when that is a loopback address), which a rebound name cannot send. Then, on
//! the API: the websocket and every request that changes anything carry an Origin, the server's own, a missing one
//! refused (a browser always sends one there; a client outside a browser sends the server's own); a GET with no Origin
//! passes only as a same-origin or non-browser request (Sec-Fetch-Site same-origin, none, or absent), and no CORS header
//! is ever sent, so another origin cannot read an answer; a request that carries a body carries Content-Type
//! application/json, so another site's form cannot send one without a preflight the server never answers. A request
//! without a body (a DELETE, a test's POST) is not asked for one.
//!
//! The risk kept: any process of the machine's user may drive the API, a read with the keychain's secret among it, as
//! it may already read that user's files.

use std::sync::Arc;

use axum::extract::{Request, State};
use axum::http::{HeaderMap, Method, StatusCode, header};
use axum::middleware::Next;
use axum::response::{IntoResponse, Response};

use crate::Server;

/// A header's value, as text.
fn value(headers: &HeaderMap, name: header::HeaderName) -> Option<&str> {
    headers.get(name).and_then(|v| v.to_str().ok())
}

/// Whether the request names one of the server's own authorities as its Host.
fn own_host(server: &Server, headers: &HeaderMap) -> bool {
    value(headers, header::HOST).is_some_and(|host| server.authorities.iter().any(|a| a == host))
}

/// Whether the request carries a body.
fn has_body(request: &Request) -> bool {
    let headers = request.headers();
    headers.contains_key(header::TRANSFER_ENCODING)
        || value(headers, header::CONTENT_LENGTH).is_some_and(|n| n.trim() != "0")
        // a body known without its headers (one made in memory, or sent before its length was told)
        || !axum::body::HttpBody::is_end_stream(request.body())
}

/// Whether the body is JSON, its parameters allowed (`application/json; charset=utf-8`).
fn json(headers: &HeaderMap) -> bool {
    value(headers, header::CONTENT_TYPE).is_some_and(|t| {
        t.split(';')
            .next()
            .is_some_and(|media| media.trim().eq_ignore_ascii_case("application/json"))
    })
}

fn refused(status: StatusCode, why: &'static str) -> Response {
    (status, why).into_response()
}

/// Refuses, before any handler reads anything: a foreign Host, anywhere; then, on the API, a foreign or missing Origin
/// where one is required, a cross-site GET, and a body that is not JSON.
pub(crate) async fn guard(State(server): State<Arc<Server>>, request: Request, next: Next) -> Response {
    let headers = request.headers();
    if !own_host(&server, headers) {
        return refused(StatusCode::FORBIDDEN, "refused: not this server's own address");
    }
    let path = request.uri().path();
    if !path.starts_with("/api/") {
        return next.run(request).await;
    }
    let changes = matches!(
        *request.method(),
        Method::POST | Method::PUT | Method::DELETE | Method::PATCH
    );
    let websocket = path == "/api/bell";
    match value(headers, header::ORIGIN) {
        Some(origin) if !server.origins.iter().any(|o| o == origin) => {
            return refused(StatusCode::FORBIDDEN, "refused: not this server's own origin");
        }
        Some(_) => {}
        None if changes || websocket => {
            return refused(
                StatusCode::FORBIDDEN,
                "refused: no Origin, which this request must carry",
            );
        }
        None => {
            let site = headers.get("sec-fetch-site").and_then(|v| v.to_str().ok());
            if !site.is_none_or(|site| site == "same-origin" || site == "none") {
                return refused(StatusCode::FORBIDDEN, "refused: not this server's own origin");
            }
        }
    }
    if has_body(&request) && !json(request.headers()) {
        return refused(
            StatusCode::UNSUPPORTED_MEDIA_TYPE,
            "refused: a body must be application/json",
        );
    }
    next.run(request).await
}
