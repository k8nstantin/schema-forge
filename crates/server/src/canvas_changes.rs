//! The one thing the canvas writes (task SF-158, step 5): what a person chooses on the canvas (a pin, an area, a place,
//! a note), into the `ui` schema, as one turn of kind edit like any other. The app opens the turn as `cortex_service`;
//! `ui_service`, whose write is `ui`'s rows alone, writes the change as one operation; the app commits it. So nothing
//! the canvas sends can change a design, and every change is logged and undoable with the design.

use schema_forge_core::{CoreError, Cortex, DesignId, Turn, TurnKind};
use schema_forge_store::{Account, Accounts, Endpoint, Store, StoreError, Transaction};
use serde::Deserialize;
use tokio::sync::{mpsc, oneshot};
use utoipa::ToSchema;
use uuid::Uuid;

/// The account that writes the canvas's rows.
pub(crate) fn ui_account() -> Account {
    Account::Plugin("ui".into())
}

/// One change a person makes on the canvas.
#[derive(Clone, Debug, PartialEq, Deserialize, ToSchema)]
#[serde(tag = "change", rename_all = "snake_case")]
pub enum CanvasChange {
    /// Pins a table's place in a drawing: a family's (`family`) or a table's (`centre`, the table in its middle).
    Pin {
        /// The table pinned.
        object: Uuid,
        /// `family` or `table`.
        drawing: String,
        /// The family, for a family's drawing.
        family: Option<String>,
        /// The table in the middle, for a table's drawing.
        centre: Option<Uuid>,
        /// Where it is, across.
        x: f64,
        /// Where it is, down.
        y: f64,
    },
    /// Takes a pin away.
    Unpin {
        /// The pin.
        pin: Uuid,
    },
    /// Makes a subject area in a namespace.
    NewArea {
        /// The namespace.
        namespace: Uuid,
        /// Its name.
        name: String,
        /// Its colour, `#rrggbb`.
        colour: Option<String>,
    },
    /// Puts an object in an area of its own namespace, by hand.
    Place {
        /// The object.
        object: Uuid,
        /// The area.
        subject_area: Uuid,
    },
    /// Takes an object out of the area it was put in.
    Unplace {
        /// The object.
        object: Uuid,
    },
    /// Pins a note to an object or a namespace.
    Note {
        /// The namespace, for a note on one.
        namespace: Option<Uuid>,
        /// The object, for a note on one.
        object: Option<Uuid>,
        /// What it says.
        body: String,
    },
    /// Takes a note away.
    RemoveNote {
        /// The note.
        note: Uuid,
    },
}

impl CanvasChange {
    /// What the operation is called, as the agent and the canvas name operations.
    fn kind(&self) -> &'static str {
        match self {
            CanvasChange::Pin { .. } => "pin",
            CanvasChange::Unpin { .. } => "unpin",
            CanvasChange::NewArea { .. } => "new_area",
            CanvasChange::Place { .. } => "place",
            CanvasChange::Unplace { .. } => "unplace",
            CanvasChange::Note { .. } => "note",
            CanvasChange::RemoveNote { .. } => "remove_note",
        }
    }

    /// Its rows, written in the operation's transaction as `ui_service`.
    async fn write(&self, tx: &Transaction<'_>, design: Uuid) -> Result<(), StoreError> {
        match self {
            CanvasChange::Pin {
                object,
                drawing,
                family,
                centre,
                x,
                y,
            } => {
                // the pin moved if the table already has one in this drawing, else made: ON CONFLICT cannot take the
                // drawing's unique key, which is deferrable (schema/ui/layout_pins.sql), as its arbiter
                tx.execute(
                    "WITH moved AS ( \
                       UPDATE ui.layout_pins SET x = $6::float8, y = $7::float8 \
                       WHERE design = $1 AND object = $2 AND drawing = $3 \
                         AND family IS NOT DISTINCT FROM $4 AND centre IS NOT DISTINCT FROM $5 RETURNING id) \
                     INSERT INTO ui.layout_pins (design, object, drawing, family, centre, x, y) \
                     SELECT $1, $2, $3, $4, $5, $6::float8, $7::float8 WHERE NOT EXISTS (SELECT 1 FROM moved)",
                    &[&design, object, drawing, family, centre, x, y],
                )
                .await?;
            }
            CanvasChange::Unpin { pin } => {
                tx.execute(
                    "DELETE FROM ui.layout_pins WHERE design = $1 AND id = $2",
                    &[&design, pin],
                )
                .await?;
            }
            CanvasChange::NewArea {
                namespace,
                name,
                colour,
            } => {
                tx.execute(
                    "INSERT INTO ui.subject_areas (design, namespace, name, colour, position) VALUES ($1, $2, $3, $4, \
                     (SELECT coalesce(max(position), 0) + 1 FROM ui.subject_areas WHERE design = $1 AND namespace = $2))",
                    &[&design, namespace, name, colour],
                )
                .await?;
            }
            CanvasChange::Place { object, subject_area } => {
                tx.execute(
                    "INSERT INTO ui.object_places (id, design, namespace, subject_area) \
                     SELECT o.id, o.design, o.namespace, $3 FROM cortex.objects o WHERE o.design = $1 AND o.id = $2 \
                     ON CONFLICT (id) DO UPDATE SET subject_area = EXCLUDED.subject_area",
                    &[&design, object, subject_area],
                )
                .await?;
            }
            CanvasChange::Unplace { object } => {
                tx.execute(
                    "DELETE FROM ui.object_places WHERE design = $1 AND id = $2",
                    &[&design, object],
                )
                .await?;
            }
            CanvasChange::Note {
                namespace,
                object,
                body,
            } => {
                tx.execute(
                    "INSERT INTO ui.pinned_notes (design, namespace, object, body, author, position) VALUES ($1, $2, $3, $4, 'canvas', \
                     (SELECT coalesce(max(position), 0) + 1 FROM ui.pinned_notes WHERE design = $1))",
                    &[&design, namespace, object, body],
                )
                .await?;
            }
            CanvasChange::RemoveNote { note } => {
                tx.execute(
                    "DELETE FROM ui.pinned_notes WHERE design = $1 AND id = $2",
                    &[&design, note],
                )
                .await?;
            }
        }
        Ok(())
    }
}

/// One change to make, and where its answer goes.
struct Job {
    design: Uuid,
    main: Uuid,
    change: CanvasChange,
    answer: oneshot::Sender<Result<i32, String>>,
}

/// The canvas's writer: one thread with a runtime of its own and its own connections to the store, making each change
/// in turn. A turn's write runs through the store's retrying closures, whose futures the compiler cannot prove `Send`
/// for every lifetime (rust-lang/rust#100013), which a server's handler needs; on its own thread they need not be.
/// Changes are made one at a time, as a design takes one open turn at a time anyway.
pub(crate) struct Writer {
    jobs: mpsc::UnboundedSender<Job>,
}

impl Writer {
    /// Starts the writer, signing in as the store's own accounts.
    pub(crate) fn start(endpoint: Endpoint, accounts: Accounts) -> Writer {
        let (jobs, mut queue) = mpsc::unbounded_channel::<Job>();
        std::thread::spawn(move || {
            let runtime = match tokio::runtime::Builder::new_current_thread().enable_all().build() {
                Ok(runtime) => runtime,
                Err(e) => {
                    tracing::error!(error = %e, "the canvas's writer could not start");
                    return;
                }
            };
            runtime.block_on(async move {
                let cortex = Cortex::new(Store::new(endpoint, accounts));
                while let Some(job) = queue.recv().await {
                    let made = make_turn(&cortex, job.design, job.main, &job.change).await;
                    let _ = job.answer.send(made.map_err(|e| e.to_string()));
                }
            });
        });
        Writer { jobs }
    }

    /// Makes one change as one turn; answers the turn's number, or why it was refused.
    pub(crate) async fn make(&self, design: Uuid, main: Uuid, change: CanvasChange) -> Result<i32, String> {
        let (answer, answered) = oneshot::channel();
        self.jobs
            .send(Job {
                design,
                main,
                change,
                answer,
            })
            .map_err(|_| "the canvas's writer has stopped".to_string())?;
        answered
            .await
            .map_err(|_| "the canvas's writer has stopped".to_string())?
    }
}

/// Makes one canvas change as one turn of kind edit, on the design's main branch; returns the turn's number. A change
/// the database refuses leaves no turn behind: the turn, which then holds no operation, is rejected.
async fn make_turn(cortex: &Cortex, design: Uuid, main: Uuid, change: &CanvasChange) -> Result<i32, CoreError> {
    let turn: Turn = cortex
        .open_turn(
            &Account::Service,
            DesignId(design),
            schema_forge_core::BranchId(main),
            TurnKind::Edit,
            "canvas",
            None,
        )
        .await?;
    let summary = format!("canvas: {}", change.kind());
    let written = cortex
        .operate(&ui_account(), &turn, change.kind(), &summary, async |tx, _| {
            change.write(tx, design).await
        })
        .await;
    if let Err(e) = written {
        let _ = cortex.reject(&Account::Service, &turn).await;
        return Err(e);
    }
    cortex.commit(&Account::Service, &turn, Some(&summary)).await
}
