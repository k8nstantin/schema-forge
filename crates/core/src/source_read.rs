//! One import path (task SF-88, step 4; rule no-second-path): the CLI's harness and the server read a source into a
//! design through these functions alone.
//!
//! The order, so that a refusal leaves nothing behind: reads whose process died are ended first ([`Cortex::end_dead_reads`]);
//! the probe, holding nothing, so a source the cortex cannot read makes no design and no read; then one transaction as
//! the app that makes the design and its main branch (or takes a design that holds nothing, its row locked and checked
//! again), writes the choice, and claims the connection with the read's row, running, its turn NULL: the database's
//! index refuses a second read of the connection there, and the design goes with the refused transaction
//! ([`Cortex::claim_read`]). Then the import turn opens and the read's row takes its id; the engine reads and stores
//! within the turn, its lease held by the heartbeat; the commit is tried three times ([`Cortex::run_read`]).
//!
//! A read that fails leaves its turn rejected, its design holding nothing, and its read failed saying where and why, so
//! Home shows it and it can be read again. A read stored whose commit never lands removes its design, and its read with
//! it. The read's own rows (`cortex.source_reads`, its steps and counts) are written as the app in transactions of their
//! own, never in the import's turn, as the read goes.

use std::collections::HashMap;
use std::sync::{Mutex, PoisonError};
use std::time::Duration;

use schema_forge_engine::{Engine, ImportReport, Probe, ReadEvent, ReadProgress, ReadScope, Source, StepState};
use schema_forge_store::{Account, StoreError, Transaction};
use tokio::sync::Notify;
use uuid::Uuid;

use crate::{BranchId, CoreError, Cortex, Design, DesignId, Turn, TurnKind, end_stale};

/// What a read reads into.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum ReadInto {
    /// A new design of this name; of the flavor given, else the one the source says it is.
    New {
        /// Its name, unique in the workspace.
        name: String,
        /// Its flavor, when the caller gives one.
        flavor: Option<String>,
    },
    /// A design that holds nothing (no turn but rejected ones: a failed read's), of the same engine and version.
    Empty(DesignId),
}

/// A read to make.
#[derive(Clone, Debug)]
pub struct ReadRequest {
    /// Where it reads into.
    pub into: ReadInto,
    /// The workspace's connection it reads, recorded with the read and its choice; None for the proofs' harness, whose
    /// source is an address of its own.
    pub connection: Option<Uuid>,
    /// The source, as the engine takes it.
    pub source: Source,
    /// What it reads.
    pub scope: ReadScope,
    /// Who reads, as the import turn names its author.
    pub author: String,
    /// How long to wait before a commit that failed is tried again.
    pub pause: Duration,
}

/// A read claimed: its row, running, and the design it reads into.
#[derive(Clone, Debug)]
pub struct ClaimedRead {
    /// The read, `cortex.source_reads.id`.
    pub read: Uuid,
    /// The design, made or taken.
    pub design: Design,
    /// What the source said it is.
    pub probe: Probe,
}

/// A read stored.
#[derive(Clone, Debug)]
pub struct StoredRead {
    /// The read.
    pub read: Uuid,
    /// The design it stored.
    pub design: Design,
    /// The import turn's number in the design's commit order.
    pub seq: i32,
    /// What the engine's import did.
    pub report: ImportReport,
    /// How many statements the read sent the source.
    pub statements: u32,
}

/// What a read says when its process died.
pub const DIED: &str = "the app stopped while it read";

impl Cortex {
    /// Reads a source into a design: [`Cortex::claim_read`], then [`Cortex::run_read`]. Every event of the read is
    /// told to `watcher` as it happens.
    pub async fn read_source(
        &self,
        engine: &dyn Engine,
        request: &ReadRequest,
        watcher: &dyn ReadProgress,
    ) -> Result<StoredRead, CoreError> {
        let claimed = self.claim_read(engine, request).await?;
        self.run_read(engine, request, claimed, watcher).await
    }

    /// The probe, then the design made or taken with the read's row claiming its connection, in one transaction: a
    /// refusal leaves nothing behind. Refused, naming why, for an engine that cannot connect, a probe the cortex
    /// refuses, a design name taken, a design that holds something or is of another engine or version, and a
    /// connection already being read.
    pub async fn claim_read(&self, engine: &dyn Engine, request: &ReadRequest) -> Result<ClaimedRead, CoreError> {
        if engine.live().is_none() {
            return Err(CoreError::ReadRefused(format!(
                "the engine {} cannot connect to a source",
                engine.id()
            )));
        }
        self.end_dead_reads(&request.author).await?;
        let probe = engine.probe(self.store(), &request.source).await?;
        let engine_id = engine.id();
        let claimed = self
            .store()
            .write(&Account::Service, async |tx| {
                claim(tx, engine_id, request, &probe).await
            })
            .await;
        match claimed {
            Ok((read, design)) => Ok(ClaimedRead { read, design, probe }),
            Err(e) => Err(refusal(e, request)),
        }
    }

    /// Runs a claimed read: the import turn opened as the app, the engine's import held by the turn's lease, the read's
    /// steps and counts written as they go, the commit tried three times. Every event is told to `watcher`.
    pub async fn run_read(
        &self,
        engine: &dyn Engine,
        request: &ReadRequest,
        claimed: ClaimedRead,
        watcher: &dyn ReadProgress,
    ) -> Result<StoredRead, CoreError> {
        let ClaimedRead { read, design, probe } = claimed;
        let steps = engine
            .live()
            .map(|live| live.read_steps(&probe.version))
            .unwrap_or_default();
        let recorder = Recorder::new(watcher, steps.iter().map(|s| (s.id.clone(), s.name.clone())));
        let turn = match self
            .open_turn(
                &Account::Service,
                design.id,
                design.main,
                TurnKind::Import,
                &request.author,
                None,
            )
            .await
        {
            Ok(turn) => turn,
            Err(e) => {
                // held by another process, or refused: the read ends at once, so the connection is never held by a
                // read that has no turn
                let why = format!("its turn could not open: {e}");
                self.end_read_failed(read, &why).await;
                return Err(CoreError::ReadFailed {
                    read,
                    design: design.id,
                    why,
                });
            }
        };
        let (read_id, turn_id) = (read, turn.id);
        let named = self
            .store()
            .write(&Account::Service, async |tx| {
                tx.execute(
                    "UPDATE cortex.source_reads SET turn = $2 WHERE id = $1",
                    &[&read_id, &turn_id],
                )
                .await?;
                Ok(())
            })
            .await;
        if let Err(e) = named {
            return Err(self
                .failed(read, design.id, &turn, format!("its turn could not be recorded: {e}"))
                .await);
        }
        let imported = self
            .holding(&turn, async {
                let import = async {
                    let report = engine
                        .import(
                            self.store(),
                            &request.source,
                            &request.scope,
                            &recorder,
                            design.id.0,
                            turn.id.0,
                        )
                        .await;
                    recorder.close();
                    report
                };
                let (report, ()) = tokio::join!(import, self.record(read, design.id, &recorder));
                report
            })
            .await;
        let report = match imported {
            Ok(report) => report,
            Err(e) => {
                let why = format!("{}: {e}", recorder.where_failed());
                return Err(self.failed(read, design.id, &turn, why).await);
            }
        };
        let summary = format!("imported {} from {}", report.version, engine.id());
        match self.commit_thrice(&turn, &summary, request.pause).await {
            Ok(seq) => {
                let statements = recorder.statements();
                self.end_read_stored(read, &report, statements).await;
                Ok(StoredRead {
                    read,
                    design,
                    seq,
                    report,
                    statements,
                })
            }
            Err(e) => Err(match self.delete_design(design.id).await {
                Ok(()) => CoreError::ReadRemoved {
                    design: design.id,
                    why: format!(
                        "the read of design {} was stored but its turn would not commit ({e}); the design is removed",
                        design.name
                    ),
                },
                Err(d) => CoreError::ReadFailed {
                    read,
                    design: design.id,
                    why: format!(
                        "the read was stored but its turn would not commit ({e}); and design {} could not be removed: {d}",
                        design.name
                    ),
                },
            }),
        }
    }

    /// Ends every read whose process died: its import turn no longer open, or open with its lease passed (decision
    /// turn-lease: a read another process runs keeps its lease fresh by its heartbeat and is never touched); or its
    /// turn never opened, more than one lease after it began. Each in one transaction as the app: a stale open turn is
    /// ended as the next opener ends one, then the read's outcome follows its turn: stored when it committed, failed
    /// otherwise. Returns how many it ended.
    pub async fn end_dead_reads(&self, author: &str) -> Result<usize, CoreError> {
        let lease = self.lease_seconds();
        let candidates: Vec<Uuid> = self
            .store()
            .read(&Account::Service, async |tx| {
                Ok(tx
                    .query(
                        "SELECT r.id FROM cortex.source_reads r LEFT JOIN cortex.turns t ON t.id = r.turn \
                         WHERE r.outcome = 'running' AND ( \
                           (r.turn IS NOT NULL AND (t.state <> 'open' OR t.lease_until < now())) \
                           OR (r.turn IS NULL AND r.started_at < now() - make_interval(secs => $1)))",
                        &[&lease],
                    )
                    .await?
                    .iter()
                    .map(|r| r.get(0))
                    .collect())
            })
            .await?;
        let mut ended = 0;
        for read in candidates {
            let done = self
                .store()
                .write(&Account::Service, async |tx| end_dead(tx, read, author, lease).await)
                .await?;
            if done {
                ended += 1;
            }
        }
        Ok(ended)
    }

    /// The read failed, saying why, then its turn rejected (it holds no operation: the import is one transaction). In
    /// that order: once its turn is no longer open, another process's end_dead_reads would take a read still running
    /// for one whose process died, and end it saying so, its own where and why lost.
    async fn failed(&self, read: Uuid, design: DesignId, turn: &Turn, why: String) -> CoreError {
        self.end_read_failed(read, &why).await;
        let why = match self.reject(&Account::Service, turn).await {
            Ok(()) => why,
            Err(r) => {
                let said = format!("{why}; and its turn {} could not be rejected: {r}", turn.id);
                self.amend_read_error(read, &said).await;
                said
            }
        };
        CoreError::ReadFailed { read, design, why }
    }

    /// A failed read's words, replaced by fuller ones.
    async fn amend_read_error(&self, read: Uuid, why: &str) {
        let amended = self
            .store()
            .write(&Account::Service, async |tx| {
                tx.execute(
                    "UPDATE cortex.source_reads SET error = $2 WHERE id = $1 AND outcome = 'failed'",
                    &[&read, &why],
                )
                .await?;
                Ok(())
            })
            .await;
        if let Err(e) = amended {
            tracing::warn!(%read, error = %e, "a failed read's words could not be amended");
        }
    }

    /// Commits the import turn, trying again twice after a pause.
    async fn commit_thrice(&self, turn: &Turn, summary: &str, pause: Duration) -> Result<i32, CoreError> {
        let mut attempt = 0;
        loop {
            match self.commit(&Account::Service, turn, Some(summary)).await {
                Ok(seq) => return Ok(seq),
                Err(e) if attempt < 2 => {
                    attempt += 1;
                    tracing::warn!(turn = %turn.id, attempt, error = %e, "an import's commit failed; trying again");
                    tokio::time::sleep(pause).await;
                }
                Err(e) => return Err(e),
            }
        }
    }

    /// The read ended failed, its steps still running failed with it. A store that cannot be written leaves it running
    /// for [`Cortex::end_dead_reads`], said in the log.
    async fn end_read_failed(&self, read: Uuid, why: &str) {
        let ended = self
            .store()
            .write(&Account::Service, async |tx| {
                tx.execute(
                    "UPDATE cortex.source_reads SET outcome = 'failed', ended_at = now(), error = $2 \
                     WHERE id = $1 AND outcome = 'running'",
                    &[&read, &why],
                )
                .await?;
                tx.execute(
                    "UPDATE cortex.source_read_steps SET state = 'failed', why = $2, ended_at = now() \
                     WHERE read = $1 AND state = 'running'",
                    &[&read, &why],
                )
                .await?;
                Ok(())
            })
            .await;
        if let Err(e) = ended {
            tracing::warn!(%read, error = %e, "a failed read could not be recorded as failed");
        }
    }

    /// The read ended stored, with what the source gave and what it stored.
    async fn end_read_stored(&self, read: Uuid, report: &ImportReport, statements: u32) {
        let objects = i32::try_from(report.objects).unwrap_or(i32::MAX);
        let statements = i32::try_from(statements).unwrap_or(i32::MAX);
        let ended = self
            .store()
            .write(&Account::Service, async |tx| {
                tx.execute(
                    "UPDATE cortex.source_reads SET outcome = 'stored', ended_at = coalesce(ended_at, now()), error = NULL, \
                     source_version = $2, flavor = $3, objects = $4, statements = $5 WHERE id = $1",
                    &[&read, &report.version, &report.flavor, &objects, &statements],
                )
                .await?;
                Ok(())
            })
            .await;
        if let Err(e) = ended {
            tracing::warn!(%read, error = %e, "a stored read could not be recorded as stored");
        }
    }

    /// Writes the read's steps and counts as the recorder takes them, at most ten times a second, each batch in a
    /// transaction of its own as the app, until the recorder is closed and empty.
    async fn record(&self, read: Uuid, design: DesignId, recorder: &Recorder<'_>) {
        loop {
            let (events, closed) = recorder.take();
            if !events.is_empty() {
                let rows = coalesce(events);
                let written = self
                    .store()
                    .write(&Account::Service, async |tx| {
                        for event in &rows {
                            write_step(tx, read, design, recorder, event).await?;
                        }
                        Ok(())
                    })
                    .await;
                if let Err(e) = written {
                    tracing::warn!(%read, error = %e, "a read's steps could not be written");
                }
            }
            if closed {
                return;
            }
            tokio::time::sleep(Duration::from_millis(100)).await;
            recorder.wake.notified().await;
        }
    }
}

/// The design made or taken, the choice written and the read's row inserted, running: the claim's one transaction.
async fn claim(
    tx: &Transaction<'_>,
    engine: &str,
    request: &ReadRequest,
    probe: &Probe,
) -> Result<(Uuid, Design), StoreError> {
    let design = match &request.into {
        ReadInto::New { name, flavor } => {
            let flavor = flavor.clone().unwrap_or_else(|| probe.flavor.clone());
            let id: DesignId = tx
                .query_one(
                    "INSERT INTO cortex.designs (name, engine, engine_version, flavor) VALUES ($1, $2, $3, $4) RETURNING id",
                    &[name, &engine, &probe.version, &flavor],
                )
                .await?
                .get(0);
            let main: BranchId = tx
                .query_one(
                    "INSERT INTO cortex.branches (design, name) VALUES ($1, 'main') RETURNING id",
                    &[&id],
                )
                .await?
                .get(0);
            Design {
                id,
                name: name.clone(),
                engine: engine.to_string(),
                version: probe.version.clone(),
                flavor,
                main,
            }
        }
        ReadInto::Empty(id) => {
            let row = tx
                .query_opt(
                    "SELECT d.name, d.engine, d.engine_version, d.flavor, \
                     (SELECT b.id FROM cortex.branches b WHERE b.design = d.id AND b.name = 'main'), \
                     EXISTS (SELECT 1 FROM cortex.turns t WHERE t.design = d.id AND t.state <> 'rejected') \
                     FROM cortex.designs d WHERE d.id = $1 FOR UPDATE OF d",
                    &[id],
                )
                .await?
                .ok_or_else(|| StoreError::Invalid(format!("no design {id}")))?;
            let (name, of, version, flavor, main, holds): (String, String, String, String, Option<BranchId>, bool) =
                (row.get(0), row.get(1), row.get(2), row.get(3), row.get(4), row.get(5));
            if of != engine {
                return Err(StoreError::Invalid(format!(
                    "the design {name} is of the engine {of}, the source of the engine {engine}"
                )));
            }
            if version != probe.version {
                return Err(StoreError::Invalid(format!(
                    "the design {name} is of version {version}, the source of version {}",
                    probe.version
                )));
            }
            if holds {
                return Err(StoreError::Invalid(format!(
                    "the design {name} holds something: a read into it would compare it, which comes later"
                )));
            }
            let main = main.ok_or_else(|| StoreError::Invalid(format!("the design {name} has no main branch")))?;
            Design {
                id: *id,
                name,
                engine: of,
                version,
                flavor,
                main,
            }
        }
    };
    let scope = match request.connection {
        Some(connection) => Some(write_scope(tx, connection, &request.scope).await?),
        None => None,
    };
    let connections = i32::try_from(request.source.connections.max(1)).unwrap_or(i32::MAX);
    let read: Uuid = tx
        .query_one(
            "INSERT INTO cortex.source_reads (design, connection, scope, source_version, flavor, source_identity, account, connections) \
             VALUES ($1, $2, $3, $4, $5, $6, $7, $8) RETURNING id",
            &[
                &design.id,
                &request.connection,
                &scope,
                &probe.version,
                &design.flavor,
                &probe.identity,
                &probe.account,
                &connections,
            ],
        )
        .await?
        .get(0);
    if let (Some(connection), Some(scope)) = (request.connection, scope) {
        tx.execute(
            "INSERT INTO cortex.workspace_design_connections (design, connection, scope) VALUES ($1, $2, $3) \
             ON CONFLICT (design) DO UPDATE SET connection = EXCLUDED.connection, scope = EXCLUDED.scope, updated_at = now()",
            &[&design.id, &connection, &scope],
        )
        .await?;
    }
    Ok((read, design))
}

/// The choice, as typed rows: a new `read_scopes` row and its kinds and objects.
async fn write_scope(tx: &Transaction<'_>, connection: Uuid, scope: &ReadScope) -> Result<Uuid, StoreError> {
    let id: Uuid = tx
        .query_one(
            "INSERT INTO cortex.read_scopes (connection, everything) VALUES ($1, $2) RETURNING id",
            &[&connection, &scope.everything],
        )
        .await?
        .get(0);
    for kind in &scope.kinds {
        tx.execute(
            "INSERT INTO cortex.read_scope_kinds (scope, kind) VALUES ($1, $2)",
            &[&id, kind],
        )
        .await?;
    }
    for object in &scope.objects {
        tx.execute(
            "INSERT INTO cortex.read_scope_objects (scope, kind, namespace, name, pattern) VALUES ($1, $2, $3, $4, $5)",
            &[&id, &object.kind, &object.namespace, &object.name, &object.pattern],
        )
        .await?;
    }
    Ok(id)
}

/// A claim the database or a check refused, said as why.
fn refusal(error: StoreError, request: &ReadRequest) -> CoreError {
    let unique = match &error {
        StoreError::Invalid(why) => return CoreError::ReadRefused(why.clone()),
        StoreError::Refused { code, constraint, .. } if code == "23505" => constraint.clone(),
        _ => None,
    };
    match unique.as_deref() {
        Some("source_reads_one_running") => {
            CoreError::ReadRefused("the connection is already being read: one read runs per connection".into())
        }
        Some("designs_name_key") => CoreError::ReadRefused(match &request.into {
            ReadInto::New { name, .. } => format!("a design named {name} exists"),
            ReadInto::Empty(_) => "a design of that name exists".into(),
        }),
        _ => CoreError::Store(error),
    }
}

/// Ends one read if its process died, in the transaction given: false when it is still alive or already ended.
async fn end_dead(tx: &Transaction<'_>, read: Uuid, author: &str, lease: f64) -> Result<bool, StoreError> {
    let Some(row) = tx
        .query_opt(
            "SELECT r.design, r.turn, t.state, t.lease_until < now(), r.started_at < now() - make_interval(secs => $2) \
             FROM cortex.source_reads r LEFT JOIN cortex.turns t ON t.id = r.turn \
             WHERE r.id = $1 AND r.outcome = 'running' FOR UPDATE OF r",
            &[&read, &lease],
        )
        .await?
    else {
        return Ok(false);
    };
    let (design, turn, state, stale, old): (DesignId, Option<Uuid>, Option<String>, Option<bool>, bool) =
        (row.get(0), row.get(1), row.get(2), row.get(3), row.get(4));
    let state = match (turn, state) {
        // its turn never opened: dead once a lease has passed since it began, its design holding nothing
        (None, _) if !old => return Ok(false),
        (None, _) => None,
        (Some(_), Some(state)) if state == "open" && stale != Some(true) => return Ok(false),
        (Some(turn), Some(state)) if state == "open" => {
            end_stale(tx, design, author, lease).await?;
            Some(
                tx.query_one("SELECT state FROM cortex.turns WHERE id = $1", &[&turn])
                    .await?
                    .get::<_, String>(0),
            )
        }
        (Some(_), state) => state,
    };
    let stored = state.as_deref() == Some("committed");
    let (outcome, step_state, why) = if stored {
        ("stored", "done", None)
    } else {
        ("failed", "failed", Some(DIED))
    };
    tx.execute(
        "UPDATE cortex.source_reads SET outcome = $2, ended_at = now(), error = $3 WHERE id = $1",
        &[&read, &outcome, &why],
    )
    .await?;
    tx.execute(
        "UPDATE cortex.source_read_steps SET state = $2, why = $3, ended_at = now() WHERE read = $1 AND state = 'running'",
        &[&read, &step_state, &why],
    )
    .await?;
    Ok(true)
}

/// The events to write, a run of statements of one step told as its newest alone.
fn coalesce(events: Vec<ReadEvent>) -> Vec<ReadEvent> {
    let mut rows: Vec<ReadEvent> = Vec::with_capacity(events.len());
    for event in events {
        if event.state == StepState::Sent
            && let Some(last) = rows.last_mut()
            && last.state == StepState::Sent
            && last.step == event.step
        {
            *last = event;
            continue;
        }
        rows.push(event);
    }
    rows
}

/// One event of a step as its row: inserted running when it starts, its statements and newest statement as they are
/// sent, its state when it ends (a row made then if it never started: a step left out), and what it counted.
async fn write_step(
    tx: &Transaction<'_>,
    read: Uuid,
    design: DesignId,
    recorder: &Recorder<'_>,
    event: &ReadEvent,
) -> Result<(), StoreError> {
    let (position, name) = recorder.place(&event.step);
    let statements = i32::try_from(event.statements).unwrap_or(i32::MAX);
    match event.state {
        StepState::Started => {
            tx.execute(
                "INSERT INTO cortex.source_read_steps (design, read, position, step, name) VALUES ($1, $2, $3, $4, $5) \
                 ON CONFLICT (read, position) DO NOTHING",
                &[&design, &read, &position, &event.step, &name],
            )
            .await?;
        }
        StepState::Sent => {
            tx.execute(
                "UPDATE cortex.source_read_steps SET statements = $3, last_statement = $4 WHERE read = $1 AND position = $2",
                &[&read, &position, &statements, &event.statement],
            )
            .await?;
        }
        StepState::Done | StepState::Skipped | StepState::Failed => {
            tx.execute(
                "INSERT INTO cortex.source_read_steps (design, read, position, step, name, state, why, statements, ended_at) \
                 VALUES ($1, $2, $3, $4, $5, $6, $7, $8, now()) ON CONFLICT (read, position) DO UPDATE SET \
                 state = EXCLUDED.state, why = EXCLUDED.why, statements = EXCLUDED.statements, ended_at = EXCLUDED.ended_at",
                &[
                    &design,
                    &read,
                    &position,
                    &event.step,
                    &name,
                    &event.state.as_str(),
                    &event.why,
                    &statements,
                ],
            )
            .await?;
            for (i, (label, value)) in event.counts.iter().enumerate() {
                let at = i32::try_from(i + 1).unwrap_or(i32::MAX);
                let value = i32::try_from(*value).unwrap_or(i32::MAX);
                tx.execute(
                    "INSERT INTO cortex.source_read_counts (design, step, position, label, value) \
                     SELECT $1, s.id, $4, $5, $6 FROM cortex.source_read_steps s WHERE s.read = $2 AND s.position = $3 \
                     ON CONFLICT (step, position) DO NOTHING",
                    &[&design, &read, &position, &at, label, &value],
                )
                .await?;
            }
        }
    }
    Ok(())
}

/// What the read has told so far and not yet written.
#[derive(Default)]
struct Pending {
    events: Vec<ReadEvent>,
    closed: bool,
    /// The newest step that started and has not ended, by its name.
    running: Option<String>,
    /// The step that failed, by its name.
    failed: Option<String>,
    /// Each step's statements so far.
    sent: HashMap<String, u32>,
    /// Steps the engine told that it never declared, each given the next place.
    extra: Vec<String>,
}

/// The read's own watcher: every event recorded for the writer and passed on to the caller's watcher at once. It never
/// blocks: a `std::sync::Mutex` held for the moment it records, and a wake that never waits.
struct Recorder<'a> {
    watcher: &'a dyn ReadProgress,
    /// The engine's steps, in their order, each with its name.
    declared: Vec<(String, String)>,
    pending: Mutex<Pending>,
    wake: Notify,
}

impl<'a> Recorder<'a> {
    fn new(watcher: &'a dyn ReadProgress, declared: impl Iterator<Item = (String, String)>) -> Recorder<'a> {
        Recorder {
            watcher,
            declared: declared.collect(),
            pending: Mutex::new(Pending::default()),
            wake: Notify::new(),
        }
    }

    fn lock(&self) -> std::sync::MutexGuard<'_, Pending> {
        self.pending.lock().unwrap_or_else(PoisonError::into_inner)
    }

    /// The events recorded since the last take, and whether the read has ended.
    fn take(&self) -> (Vec<ReadEvent>, bool) {
        let mut pending = self.lock();
        (std::mem::take(&mut pending.events), pending.closed)
    }

    /// The read has ended: the writer writes what is left and stops.
    fn close(&self) {
        self.lock().closed = true;
        self.wake.notify_one();
    }

    /// A step's place in the read and its name, as the engine declares them; a step it did not declare comes after
    /// them, named by its id.
    fn place(&self, step: &str) -> (i32, String) {
        if let Some(i) = self.declared.iter().position(|(id, _)| id == step) {
            return (i32::try_from(i + 1).unwrap_or(i32::MAX), self.declared[i].1.clone());
        }
        let mut pending = self.lock();
        let i = match pending.extra.iter().position(|id| id == step) {
            Some(i) => i,
            None => {
                pending.extra.push(step.to_string());
                pending.extra.len() - 1
            }
        };
        (
            i32::try_from(self.declared.len() + i + 1).unwrap_or(i32::MAX),
            step.to_string(),
        )
    }

    fn name(&self, step: &str) -> String {
        self.declared
            .iter()
            .find(|(id, _)| id == step)
            .map_or_else(|| step.to_string(), |(_, name)| name.clone())
    }

    /// Where the read failed: the step that said it failed, else the step that was running, else before its first.
    fn where_failed(&self) -> String {
        let pending = self.lock();
        pending
            .failed
            .clone()
            .or_else(|| pending.running.clone())
            .unwrap_or_else(|| "before its first step".into())
    }

    /// How many statements the read sent the source.
    fn statements(&self) -> u32 {
        self.lock().sent.values().sum()
    }
}

impl ReadProgress for Recorder<'_> {
    fn event(&self, event: ReadEvent) {
        {
            let name = self.name(&event.step);
            let mut pending = self.lock();
            match event.state {
                StepState::Started => pending.running = Some(name),
                StepState::Failed => pending.failed = Some(name),
                StepState::Done | StepState::Skipped if pending.running.as_deref() == Some(name.as_str()) => {
                    pending.running = None;
                }
                StepState::Sent | StepState::Done | StepState::Skipped => {}
            }
            let sent = pending.sent.entry(event.step.clone()).or_default();
            *sent = (*sent).max(event.statements);
            pending.events.push(event.clone());
        }
        self.wake.notify_one();
        self.watcher.event(event);
    }
}
