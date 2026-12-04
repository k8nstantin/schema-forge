//! A panic inside axon is said, never swallowed and never fatal: a request's handler that panics answers 500 saying
//! so (the connection is not dropped unanswered), and a read's task that panics is marked failed with why
//! (source_reads.rs), so nothing is left running that is not. What panicked is written to axon's output; it holds no
//! secret (a secret is never in a value axon formats).

use std::any::Any;

use axum::{
    Json,
    extract::Request,
    http::StatusCode,
    middleware::Next,
    response::{IntoResponse, Response},
};
use serde_json::json;
use tokio::task::JoinHandle;

/// What a panic said, as text.
pub fn message(p: Box<dyn Any + Send>) -> String {
    match p.downcast::<String>() {
        Ok(s) => *s,
        Err(p) => match p.downcast::<&'static str>() {
            Ok(s) => s.to_string(),
            Err(_) => "a panic that said nothing".into(),
        },
    }
}

/// Waits for a task: its result, or what it panicked with; None when it was aborted (a cancel, which says itself).
pub async fn joined<T>(task: JoinHandle<T>) -> Option<Result<T, String>> {
    match task.await {
        Ok(t) => Some(Ok(t)),
        Err(e) if e.is_panic() => Some(Err(message(e.into_panic()))),
        Err(_) => None,
    }
}

/// Every request run as a task of its own: a handler that panics answers 500, said, and axon goes on.
pub async fn catch(req: Request, next: Next) -> Response {
    let path = req.uri().path().to_string();
    match joined(tokio::spawn(next.run(req))).await {
        Some(Ok(r)) => r,
        Some(Err(why)) => {
            eprintln!("schema-forge serve: {path} failed inside axon: {why}");
            (StatusCode::INTERNAL_SERVER_ERROR, Json(json!({"error": format!("axon failed answering {path}; it goes on serving, and its output says why")})))
                .into_response()
        }
        None => (StatusCode::INTERNAL_SERVER_ERROR, Json(json!({"error": "the request was stopped"}))).into_response(),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use axum::{Router, middleware, routing::get};
    use tokio::io::{AsyncReadExt, AsyncWriteExt};

    #[tokio::test]
    async fn a_task_that_panics_is_said() {
        let r = joined(tokio::spawn(async { panic!("the column was not a number") })).await;
        assert_eq!(r.map(|x: Result<(), String>| x.unwrap_err()), Some("the column was not a number".to_string()));
        let ok = joined(tokio::spawn(async { 7 })).await;
        assert_eq!(ok, Some(Ok(7)));
        let stopped = tokio::spawn(std::future::pending::<()>());
        stopped.abort();
        assert_eq!(joined(stopped).await, None);
    }

    async fn ask(port: u16, path: &str) -> String {
        let mut c = tokio::net::TcpStream::connect(("127.0.0.1", port)).await.unwrap();
        c.write_all(format!("GET {path} HTTP/1.1\r\nHost: 127.0.0.1:{port}\r\nConnection: close\r\n\r\n").as_bytes()).await.unwrap();
        let mut out = String::new();
        c.read_to_string(&mut out).await.unwrap();
        out
    }

    async fn boom() -> &'static str {
        panic!("error retrieving column 11")
    }

    #[tokio::test]
    async fn without_the_layer_a_panic_drops_the_connection_unanswered() {
        // what tools/app/extract_proof.py saw (RemoteDisconnected) before this layer existed
        let app: Router = Router::new().route("/boom", get(boom));
        let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
        let port = listener.local_addr().unwrap().port();
        tokio::spawn(async move { axum::serve(listener, app).await.unwrap() });
        assert_eq!(ask(port, "/boom").await, "");
    }

    #[tokio::test]
    async fn a_handler_that_panics_answers_500_and_the_server_goes_on() {
        let app: Router = Router::new().route("/boom", get(boom)).route("/fine", get(|| async { "fine" })).layer(middleware::from_fn(catch));
        let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
        let port = listener.local_addr().unwrap().port();
        tokio::spawn(async move { axum::serve(listener, app).await.unwrap() });
        let boom = ask(port, "/boom").await;
        assert!(boom.starts_with("HTTP/1.1 500"), "{boom}");
        assert!(boom.contains("axon failed answering /boom"), "{boom}");
        let fine = ask(port, "/fine").await;
        assert!(fine.starts_with("HTTP/1.1 200") && fine.ends_with("fine"), "{fine}");
    }
}
