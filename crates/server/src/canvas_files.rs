//! The canvas's built files, inside the binary (decision app-stack). The server compiles, and its tests run, without
//! the canvas built (`canvas/dist` absent): every page then says the canvas is not built and how to build it, so the
//! app's proofs never need Node.

use axum::http::{StatusCode, Uri, header};
use axum::response::{IntoResponse, Response};
use rust_embed::Embed;

/// `canvas/dist`, as `tools/ui/canvas_build.py` builds it.
#[derive(Embed)]
#[folder = "../../canvas/dist"]
#[allow_missing = true]
struct CanvasFiles;

/// What the server answers when the canvas is not built.
pub const NOT_BUILT: &str = "<!doctype html><html><head><meta charset=\"utf-8\"><title>SchemaForge</title></head><body>\
<p>The canvas is not built. Build it with <code>python3 tools/ui/canvas_build.py</code>, then build schema-forge again.</p>\
</body></html>";

fn content_type(path: &str) -> &'static str {
    match path.rsplit('.').next() {
        Some("html") => "text/html; charset=utf-8",
        Some("js") => "text/javascript; charset=utf-8",
        Some("css") => "text/css; charset=utf-8",
        Some("svg") => "image/svg+xml",
        Some("json") => "application/json",
        Some("woff2") => "font/woff2",
        Some("png") => "image/png",
        Some("ico") => "image/x-icon",
        _ => "application/octet-stream",
    }
}

/// A file of the canvas, or its page for any address of its own (`/`, `/#/shop/tables`).
pub(crate) async fn serve(uri: Uri) -> Response {
    let path = uri.path().trim_start_matches('/');
    if path.starts_with("api/") {
        return (StatusCode::NOT_FOUND, "no such route").into_response();
    }
    let wanted = if path.is_empty() || !path.rsplit('/').next().unwrap_or("").contains('.') {
        "index.html"
    } else {
        path
    };
    match CanvasFiles::get(wanted) {
        Some(file) => ([(header::CONTENT_TYPE, content_type(wanted))], file.data.into_owned()).into_response(),
        None if CanvasFiles::get("index.html").is_none() => {
            ([(header::CONTENT_TYPE, "text/html; charset=utf-8")], NOT_BUILT).into_response()
        }
        None => (StatusCode::NOT_FOUND, "no such file").into_response(),
    }
}
