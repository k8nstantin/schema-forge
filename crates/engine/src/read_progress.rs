//! What a read tells whoever watches it, as it goes (decision read-screen): every step's start and end, and every
//! statement as it is sent. The engine never waits on a watcher: [`ReadProgress::event`] is a plain function that
//! returns at once and cannot fail, so a watcher that never reads cannot slow the read.

/// Where a step of a read is.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum StepState {
    /// It began.
    Started,
    /// It sent a statement.
    Sent,
    /// It ended.
    Done,
    /// The scope or the source left it out; `why` says which.
    Skipped,
    /// It failed; `why` says where and how.
    Failed,
}

impl StepState {
    /// Its word in `cortex.source_read_steps.state`, for the states a step ends or runs in.
    #[must_use]
    pub fn as_str(self) -> &'static str {
        match self {
            StepState::Started | StepState::Sent => "running",
            StepState::Done => "done",
            StepState::Skipped => "skipped",
            StepState::Failed => "failed",
        }
    }
}

/// One thing a read tells.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct ReadEvent {
    /// The step, by the engine's id for it ([`crate::ReadStepDecl::id`]).
    pub step: String,
    /// What happened.
    pub state: StepState,
    /// The statement sent, as sent, with [`StepState::Sent`].
    pub statement: Option<String>,
    /// How many statements the step has sent so far.
    pub statements: u32,
    /// What came back so far, each with its label (`tables`, `views`).
    pub counts: Vec<(String, u32)>,
    /// Why it was skipped or failed.
    pub why: Option<String>,
}

/// Whoever watches a read. `Send + Sync`, since `#[async_trait]` makes the import's future `Send` and the reference it
/// holds across an await must be `Sync`. An implementation records the event and returns: at most a
/// `std::sync::Mutex` held for that moment, never an async lock and never a channel that can fill.
pub trait ReadProgress: Send + Sync {
    /// Records one event; never blocks, never fails.
    fn event(&self, event: ReadEvent);
}

/// A watcher that does nothing.
#[derive(Clone, Copy, Debug, Default)]
pub struct NoProgress;

impl ReadProgress for NoProgress {
    fn event(&self, _: ReadEvent) {}
}

#[cfg(test)]
mod tests {
    use std::sync::Mutex;
    use std::time::{Duration, Instant};

    use super::*;

    /// A watcher as a server keeps one: the newest state of each step under a std mutex, every event offered to a
    /// broadcast whose one subscriber never reads.
    struct Watched {
        newest: Mutex<Vec<ReadEvent>>,
        rings: tokio::sync::broadcast::Sender<ReadEvent>,
    }

    impl ReadProgress for Watched {
        fn event(&self, event: ReadEvent) {
            // a full broadcast drops its oldest for the subscriber that lags; send never waits
            let _ = self.rings.send(event.clone());
            if let Ok(mut newest) = self.newest.lock() {
                match newest.iter_mut().find(|e| e.step == event.step) {
                    Some(e) => *e = event,
                    None => newest.push(event),
                }
            }
        }
    }

    #[test]
    fn a_watcher_that_never_reads_does_not_slow_the_read() {
        let (rings, never_read) = tokio::sync::broadcast::channel(16);
        let watched = Watched {
            newest: Mutex::new(Vec::new()),
            rings,
        };
        let progress: &dyn ReadProgress = &watched;
        // a read that sends a hundred thousand statements, every one told
        let started = Instant::now();
        for n in 1..=100_000u32 {
            progress.event(ReadEvent {
                step: "definitions".into(),
                state: StepState::Sent,
                statement: Some(format!("SHOW CREATE TABLE t{n}")),
                statements: n,
                counts: vec![("tables".into(), n)],
                why: None,
            });
        }
        let took = started.elapsed();
        assert!(took < Duration::from_secs(5), "telling 100000 statements took {took:?}");
        // the watcher kept the newest, and the subscriber that never read holds only what the channel keeps
        let newest = watched.newest.lock().expect("the newest");
        assert_eq!(newest.len(), 1);
        assert_eq!(newest[0].statements, 100_000);
        let mut never_read = never_read;
        assert!(
            matches!(
                never_read.try_recv(),
                Err(tokio::sync::broadcast::error::TryRecvError::Lagged(_))
            ),
            "the channel kept every event for a subscriber that never read, rather than letting it lag"
        );
        NoProgress.event(newest[0].clone());
    }
}
