//! Reads from a connection (task SF-88, step 5): started by a person's choice, run on the reads' thread through the one
//! import path (crates/core/src/source_read.rs), followed in memory and rung to every websocket.
//!
//! The engine tells the server every statement; the server keeps each read's state in memory, each statement counted,
//! and rings at once when a step starts, ends or fails, and otherwise at most ten times a second per read, with the
//! newest state of each step that changed. A page that misses rings loses nothing: GET /api/reads/{read} has every
//! count, from memory while the read runs and from `cortex.source_reads` once it ended (from memory still, for a read
//! whose design was removed with its row).

use std::collections::{BTreeSet, HashMap};
use std::sync::{Arc, Mutex, PoisonError};
use std::time::{Duration, Instant};

use axum::Json;
use axum::extract::{Path, State};
use axum::http::StatusCode;
use schema_forge_core::{CoreError, Cortex, DesignId, ReadInto, ReadRequest};
use schema_forge_engine::{ReadEvent, ReadProgress, ReadScope, ReadStepDecl, ScopeObject, StepState};
use schema_forge_store::Account;
use serde::{Deserialize, Serialize};
use tokio::sync::broadcast;
use utoipa::ToSchema;
use uuid::Uuid;

use crate::Server;
use crate::api_routes::{ApiError, Ring};
use crate::connection_routes::{engine_of, live_of, on_thread, saved_source};
use crate::json_body::JsonBody;

/// How often, at most, a read's statements are rung.
const RING_EVERY: Duration = Duration::from_millis(100);

/// One object of a choice: by its name (with its kind) or by a LIKE pattern; a whole namespace is the pattern `%`.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize, ToSchema)]
pub struct ReadObject {
    /// Its kind (`cortex.object_kinds.id`), with a name; none with a pattern.
    pub kind: Option<String>,
    /// The namespace that holds it; none for an object of the source itself.
    pub namespace: Option<String>,
    /// Its name; exactly one of name and pattern.
    pub name: Option<String>,
    /// A LIKE pattern of names; exactly one of name and pattern.
    pub pattern: Option<String>,
}

/// A read to start: into a new design by its name, or into a design that holds nothing; from a connection; everything,
/// or the kinds and objects chosen (each all when none), the needs ticked among the objects.
#[derive(Clone, Debug, PartialEq, Eq, Deserialize, ToSchema)]
pub struct NewRead {
    /// A new design's name; exactly one of this and `design`.
    pub design_name: Option<String>,
    /// A design that holds nothing (a failed read's), read again; exactly one of this and `design_name`.
    pub design: Option<Uuid>,
    /// The connection read.
    pub connection: Uuid,
    /// Every object the engine reads at the source's version.
    pub everything: bool,
    /// The kinds chosen; none: every kind.
    pub kinds: Vec<String>,
    /// The objects chosen; none: every object of the kinds chosen.
    pub objects: Vec<ReadObject>,
    /// How many connections to the source at once (the gentle read: four by default, one the gentlest).
    pub connections: u32,
}

/// A read started: claimed, its design made or taken, running on.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, ToSchema)]
pub struct ReadStarted {
    /// The read.
    pub read: Uuid,
    /// The design it reads into.
    pub design: Uuid,
}

/// What a step counted.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize, ToSchema)]
pub struct ReadCount {
    /// What is counted, in words (tables).
    pub label: String,
    /// How many.
    pub value: u32,
}

/// A step of a read, as the engine declares it and as it went.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize, ToSchema)]
pub struct ReadStepView {
    /// The engine's id for it.
    pub id: String,
    /// The step, in words.
    pub name: String,
    /// What it gathers, in words.
    pub gathers: String,
    /// Why it was skipped or failed, once it was; else why it is gathered, as the engine declares it.
    pub why: String,
    /// waiting, running, done, skipped or failed.
    pub state: String,
    /// How many statements it sent the source.
    pub statements: u32,
    /// The newest statement it sent, as sent.
    pub last_statement: Option<String>,
    /// What came back, counted.
    pub counts: Vec<ReadCount>,
    /// How long it has run, or ran.
    pub elapsed_ms: u64,
}

/// A read, as it runs and once it ended.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, ToSchema)]
pub struct ReadView {
    /// The read.
    pub read: Uuid,
    /// The design it reads into.
    pub design: Uuid,
    /// The design's name.
    pub design_name: String,
    /// The connection it reads; none once the connection is removed.
    pub connection: Option<Uuid>,
    /// Every step the engine declares, in order.
    pub steps: Vec<ReadStepView>,
    /// How many statements it sent the source.
    pub sent: u32,
    /// How long it has run, or ran.
    pub elapsed_ms: u64,
    /// The gentle read's limits in force, in the engine's words.
    pub limits: Vec<String>,
    /// running, stored or failed.
    pub outcome: String,
    /// Where and why it failed; none unless it failed.
    pub error: Option<String>,
}

/// A read in memory.
struct Followed {
    view: ReadView,
    declared: Vec<ReadStepDecl>,
    began: Instant,
    /// When each step began, and when it ended.
    times: HashMap<String, (Instant, Option<Instant>)>,
    /// Steps whose statements changed since the last ring.
    changed: BTreeSet<String>,
    last_ring: Instant,
    ended: Option<Instant>,
}

impl Followed {
    fn step_mut(&mut self, id: &str) -> Option<&mut ReadStepView> {
        self.view.steps.iter_mut().find(|s| s.id == id)
    }

    /// The view now, every elapsed time as of now.
    fn now(&self) -> ReadView {
        let mut view = self.view.clone();
        let now = Instant::now();
        view.elapsed_ms = millis(self.ended.unwrap_or(now) - self.began);
        for step in &mut view.steps {
            if let Some((began, ended)) = self.times.get(&step.id) {
                step.elapsed_ms = millis(ended.unwrap_or(now) - *began);
            }
        }
        view
    }

    fn ring_of(&self, step: &str) -> Option<Ring> {
        self.now()
            .steps
            .into_iter()
            .find(|s| s.id == step)
            .map(|state| Ring::Read {
                read: self.view.read,
                step: step.to_string(),
                state: Box::new(state),
            })
    }
}

fn millis(d: Duration) -> u64 {
    u64::try_from(d.as_millis()).unwrap_or(u64::MAX)
}

/// Every read this server has run, by its id.
#[derive(Default)]
pub(crate) struct Reads {
    reads: Mutex<HashMap<Uuid, Followed>>,
}

impl Reads {
    fn lock(&self) -> std::sync::MutexGuard<'_, HashMap<Uuid, Followed>> {
        self.reads.lock().unwrap_or_else(PoisonError::into_inner)
    }

    fn begin(&self, view: ReadView, declared: Vec<ReadStepDecl>) {
        let now = Instant::now();
        self.lock().insert(
            view.read,
            Followed {
                view,
                declared,
                began: now,
                times: HashMap::new(),
                changed: BTreeSet::new(),
                last_ring: now,
                ended: None,
            },
        );
    }

    /// A read's view, if this server has it.
    pub(crate) fn view(&self, read: Uuid) -> Option<ReadView> {
        self.lock().get(&read).map(Followed::now)
    }

    /// One event of a read: recorded, and rung at once when a step starts or ends, else at most every tenth of a
    /// second.
    fn record(&self, read: Uuid, event: &ReadEvent, rings: &broadcast::Sender<Ring>) {
        let mut reads = self.lock();
        let Some(f) = reads.get_mut(&read) else { return };
        let now = Instant::now();
        if f.step_mut(&event.step).is_none() {
            // a step the engine did not declare, shown after those it did
            f.view.steps.push(blank_step(&ReadStepDecl {
                id: event.step.clone(),
                name: event.step.clone(),
                gathers: String::new(),
                why: String::new(),
            }));
        }
        let why_declared = f
            .declared
            .iter()
            .find(|d| d.id == event.step)
            .map(|d| d.why.clone())
            .unwrap_or_default();
        if let Some(step) = f.step_mut(&event.step) {
            step.statements = step.statements.max(event.statements);
            match event.state {
                StepState::Started => step.state = "running".into(),
                StepState::Sent => step.last_statement.clone_from(&event.statement),
                StepState::Done | StepState::Skipped | StepState::Failed => {
                    step.state = event.state.as_str().into();
                    if !event.counts.is_empty() {
                        step.counts = event
                            .counts
                            .iter()
                            .map(|(label, value)| ReadCount {
                                label: label.clone(),
                                value: *value,
                            })
                            .collect();
                    }
                    step.why = event.why.clone().unwrap_or(why_declared);
                }
            }
        }
        match event.state {
            StepState::Started => {
                f.times.insert(event.step.clone(), (now, None));
            }
            StepState::Done | StepState::Skipped | StepState::Failed => {
                let began = f.times.get(&event.step).map_or(now, |(b, _)| *b);
                f.times.insert(event.step.clone(), (began, Some(now)));
            }
            StepState::Sent => {}
        }
        f.view.sent = f.view.steps.iter().map(|s| s.statements).sum();
        let at_once = event.state != StepState::Sent || now - f.last_ring >= RING_EVERY;
        if at_once {
            f.changed.remove(&event.step);
            f.last_ring = now;
            if let Some(ring) = f.ring_of(&event.step) {
                let _ = rings.send(ring);
            }
        } else {
            f.changed.insert(event.step.clone());
        }
    }

    /// Rings the newest state of each step whose statements changed since its last ring, if a tenth of a second has
    /// passed since the read's last ring.
    fn ring_changed(&self, read: Uuid, rings: &broadcast::Sender<Ring>) {
        let mut reads = self.lock();
        let Some(f) = reads.get_mut(&read) else { return };
        let now = Instant::now();
        if f.changed.is_empty() || now - f.last_ring < RING_EVERY {
            return;
        }
        f.last_ring = now;
        for step in std::mem::take(&mut f.changed) {
            if let Some(ring) = f.ring_of(&step) {
                let _ = rings.send(ring);
            }
        }
    }

    /// The read ended, as stored or failed; a step still running at its end fails with it.
    fn end(&self, read: Uuid, outcome: &str, error: Option<String>) {
        let mut reads = self.lock();
        let Some(f) = reads.get_mut(&read) else { return };
        let now = Instant::now();
        f.ended = Some(now);
        f.view.outcome = outcome.into();
        if outcome == "failed" {
            for step in &mut f.view.steps {
                if step.state == "running" {
                    step.state = "failed".into();
                    if let Some(why) = &error {
                        step.why.clone_from(why);
                    }
                }
            }
            for time in f.times.values_mut() {
                time.1.get_or_insert(now);
            }
        }
        f.view.error = error;
    }
}

/// A step not yet begun.
fn blank_step(d: &ReadStepDecl) -> ReadStepView {
    ReadStepView {
        id: d.id.clone(),
        name: d.name.clone(),
        gathers: d.gathers.clone(),
        why: d.why.clone(),
        state: "waiting".into(),
        statements: 0,
        last_statement: None,
        counts: Vec::new(),
        elapsed_ms: 0,
    }
}

/// The server's watcher of one read.
struct Following<'a> {
    read: Uuid,
    reads: &'a Reads,
    rings: &'a broadcast::Sender<Ring>,
}

impl ReadProgress for Following<'_> {
    fn event(&self, event: ReadEvent) {
        self.reads.record(self.read, &event, self.rings);
    }
}

/// A core refusal of a read as the API answers it.
fn read_refusal(e: CoreError) -> ApiError {
    match e {
        CoreError::ReadRefused(why) => ApiError::new(StatusCode::CONFLICT, why),
        CoreError::Engine(e) => crate::connection_routes::engine_refusal(e),
        other => ApiError::new(StatusCode::INTERNAL_SERVER_ERROR, other.to_string()),
    }
}

/// Starts a read: answered once the probe has passed and the design is made or taken, the read then running on the
/// reads' thread. Refused, naming why, for a probe the cortex refuses, a design name taken, a design that holds
/// something or is of another version, or a connection already being read.
#[utoipa::path(post, path = "/api/reads", request_body = NewRead,
    responses((status = 200, body = ReadStarted), (status = 400, body = crate::Refusal), (status = 404, body = crate::Refusal), (status = 409, body = crate::Refusal)))]
pub(crate) async fn start_read(
    State(s): State<Arc<Server>>,
    JsonBody(new): JsonBody<NewRead>,
) -> Result<Json<ReadStarted>, ApiError> {
    let into = match (new.design_name.clone(), new.design) {
        (Some(name), None) => ReadInto::New { name, flavor: None },
        (None, Some(design)) => ReadInto::Empty(DesignId(design)),
        _ => {
            return Err(ApiError::new(
                StatusCode::BAD_REQUEST,
                "exactly one of design_name and design".into(),
            ));
        }
    };
    let server = s.clone();
    s.thread
        .run(move |cortex, answer| {
            Box::pin(async move {
                let s = server;
                let engine = match engine_of(&cortex, new.connection).await {
                    Ok(engine) => engine,
                    Err(e) => {
                        let _ = answer.send(Err(e));
                        return;
                    }
                };
                let (Some(engine), Ok(live)) = (s.registry.get(&engine), live_of(&s, &engine)) else {
                    let _ = answer.send(Err(ApiError::new(
                        StatusCode::CONFLICT,
                        format!("the engine {engine} cannot connect to a source"),
                    )));
                    return;
                };
                let connections = usize::try_from(new.connections.max(1)).unwrap_or(1);
                let request = ReadRequest {
                    into,
                    connection: Some(new.connection),
                    source: saved_source(new.connection, connections),
                    scope: ReadScope {
                        everything: new.everything,
                        kinds: if new.everything { Vec::new() } else { new.kinds },
                        objects: if new.everything {
                            Vec::new()
                        } else {
                            new.objects
                                .into_iter()
                                .map(|o| ScopeObject {
                                    kind: o.kind,
                                    namespace: o.namespace,
                                    name: o.name,
                                    pattern: o.pattern,
                                })
                                .collect()
                        },
                    },
                    author: "schema-forge serve".into(),
                    pause: Duration::from_millis(500),
                };
                let claimed = match cortex.claim_read(engine, &request).await {
                    Ok(claimed) => claimed,
                    Err(e) => {
                        let _ = answer.send(Err(read_refusal(e)));
                        return;
                    }
                };
                let (read, design) = (claimed.read, claimed.design.id.0);
                let declared = live.read_steps(&claimed.probe.version);
                s.reads.begin(
                    ReadView {
                        read,
                        design,
                        design_name: claimed.design.name.clone(),
                        connection: Some(new.connection),
                        steps: declared.iter().map(blank_step).collect(),
                        sent: 0,
                        elapsed_ms: 0,
                        limits: live.limits(connections),
                        outcome: "running".into(),
                        error: None,
                    },
                    declared,
                );
                let _ = answer.send(Ok(ReadStarted { read, design }));
                run(&s, &cortex, engine, &request, claimed).await;
            })
        })
        .await
        .map_err(|e| ApiError::new(StatusCode::SERVICE_UNAVAILABLE, e))?
        .map(Json)
}

/// Runs a claimed read to its end, ringing its steps, and lets go of a design it removed at once.
async fn run(
    s: &Arc<Server>,
    cortex: &Cortex,
    engine: &dyn schema_forge_engine::Engine,
    request: &ReadRequest,
    claimed: schema_forge_core::ClaimedRead,
) {
    let read = claimed.read;
    let watcher = Following {
        read,
        reads: &s.reads,
        rings: &s.rings,
    };
    let ran = tokio::select! {
        ran = cortex.run_read(engine, request, claimed, &watcher) => ran,
        () = async {
            loop {
                tokio::time::sleep(RING_EVERY).await;
                s.reads.ring_changed(read, &s.rings);
            }
        } => unreachable!("the ringer never ends"),
    };
    let removed = match ran {
        Ok(_) => {
            s.reads.end(read, "stored", None);
            false
        }
        Err(CoreError::ReadRemoved { design, why }) => {
            // the design it made is gone: let go of it here, before the bell's ring for it comes
            s.designs.let_go(design.0).await;
            s.reads.end(read, "failed", Some(why));
            true
        }
        Err(e) => {
            s.reads.end(read, "failed", Some(e.to_string()));
            false
        }
    };
    // the last of its statements, and a ring of its last step so a page that follows it reads its end
    let last = s.reads.view(read).and_then(|v| {
        v.steps
            .iter()
            .rev()
            .find(|st| st.state != "waiting")
            .map(|st| st.id.clone())
    });
    s.reads.ring_changed(read, &s.rings);
    if let Some(step) = last
        && let Some(ring) = s.reads.lock().get(&read).and_then(|f| f.ring_of(&step))
    {
        let _ = s.rings.send(ring);
    }
    // an ended read is answered from cortex.source_reads, which the core has written; one whose design was removed
    // took its row with it, so only memory has it, and it stays
    if !removed {
        s.reads.lock().remove(&read);
    }
}

/// A read: its steps with every count, the statements it sent, the time taken, the engine's limits, how it ended.
#[utoipa::path(get, path = "/api/reads/{read}", params(("read" = Uuid, Path, description = "the read")),
    responses((status = 200, body = ReadView), (status = 404, body = crate::Refusal)))]
pub(crate) async fn read_view(
    State(s): State<Arc<Server>>,
    Path(read): Path<Uuid>,
) -> Result<Json<ReadView>, ApiError> {
    if let Some(view) = s.reads.view(read) {
        return Ok(Json(view));
    }
    on_thread(&s, move |s, cortex| {
        Box::pin(async move { Ok(Json(stored_view(&s, &cortex, read).await?)) })
    })
    .await
}

/// A read as `cortex.source_reads`, its steps and counts keep it, the steps its engine declares for the design's
/// version among them.
async fn stored_view(s: &Server, cortex: &Cortex, read: Uuid) -> Result<ReadView, ApiError> {
    type Row = (
        Uuid,
        String,
        String,
        String,
        Option<Uuid>,
        i32,
        i64,
        String,
        Option<String>,
    );
    /// A step's row: its id for the step, state, why, statements, newest statement, time taken and counts.
    type StepRow = (
        String,
        String,
        Option<String>,
        i32,
        Option<String>,
        i64,
        Vec<(String, i32)>,
    );
    let found: Option<(Row, Vec<StepRow>)> = cortex
        .store()
        .read(&Account::Service, async |tx| {
            let Some(r) = tx
                .query_opt(
                    "SELECT r.design, d.name, d.engine, d.engine_version, r.connection, r.connections, \
                     (extract(epoch FROM coalesce(r.ended_at, now()) - r.started_at) * 1000)::int8, r.outcome, r.error \
                     FROM cortex.source_reads r JOIN cortex.designs d ON d.id = r.design WHERE r.id = $1",
                    &[&read],
                )
                .await?
            else {
                return Ok(None);
            };
            let row: Row = (
                r.get(0),
                r.get(1),
                r.get(2),
                r.get(3),
                r.get(4),
                r.get(5),
                r.get(6),
                r.get(7),
                r.get(8),
            );
            let mut steps = Vec::new();
            for s in tx
                .query(
                    "SELECT s.id, s.step, s.state, s.why, s.statements, s.last_statement, \
                     (extract(epoch FROM coalesce(s.ended_at, now()) - s.started_at) * 1000)::int8 \
                     FROM cortex.source_read_steps s WHERE s.read = $1 ORDER BY s.position",
                    &[&read],
                )
                .await?
            {
                let id: Uuid = s.get(0);
                let counts = tx
                    .query(
                        "SELECT label, value FROM cortex.source_read_counts WHERE step = $1 ORDER BY position",
                        &[&id],
                    )
                    .await?
                    .iter()
                    .map(|c| (c.get(0), c.get(1)))
                    .collect();
                steps.push((s.get(1), s.get(2), s.get(3), s.get(4), s.get(5), s.get(6), counts));
            }
            Ok(Some((row, steps)))
        })
        .await?;
    let Some(((design, design_name, engine, version, connection, connections, elapsed, outcome, error), rows)) = found
    else {
        return Err(ApiError::new(StatusCode::NOT_FOUND, format!("no read {read}")));
    };
    let live = live_of(s, &engine).ok();
    let declared = live.map(|l| l.read_steps(&version)).unwrap_or_default();
    let mut steps: Vec<ReadStepView> = declared.iter().map(blank_step).collect();
    for (id, state, why, statements, last_statement, elapsed_ms, counts) in rows {
        let view = ReadStepView {
            name: declared
                .iter()
                .find(|d| d.id == id)
                .map_or_else(|| id.clone(), |d| d.name.clone()),
            gathers: declared
                .iter()
                .find(|d| d.id == id)
                .map(|d| d.gathers.clone())
                .unwrap_or_default(),
            why: why.unwrap_or_else(|| {
                declared
                    .iter()
                    .find(|d| d.id == id)
                    .map(|d| d.why.clone())
                    .unwrap_or_default()
            }),
            state,
            statements: u32::try_from(statements).unwrap_or(0),
            last_statement,
            counts: counts
                .into_iter()
                .map(|(label, value)| ReadCount {
                    label,
                    value: u32::try_from(value).unwrap_or(0),
                })
                .collect(),
            elapsed_ms: u64::try_from(elapsed_ms).unwrap_or(0),
            id,
        };
        match steps.iter_mut().find(|st| st.id == view.id) {
            Some(slot) => *slot = view,
            None => steps.push(view),
        }
    }
    let connections = usize::try_from(connections.max(1)).unwrap_or(1);
    Ok(ReadView {
        read,
        design,
        design_name,
        connection,
        sent: steps.iter().map(|st| st.statements).sum(),
        steps,
        elapsed_ms: u64::try_from(elapsed).unwrap_or(0),
        limits: live.map(|l| l.limits(connections)).unwrap_or_default(),
        outcome,
        error,
    })
}
