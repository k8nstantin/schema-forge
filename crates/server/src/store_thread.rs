//! The thread the connection routes' writes and every read run on (task SF-88, step 5): a current-thread runtime and a
//! store of its own, as the canvas's writer and the links' thread have. The store's retrying closures cannot be proven
//! `Send` in a handler or a spawned task (rust-lang/rust#100013); on this thread nothing needs to be. Each job is a task
//! of its own on the thread, so reads of different connections run at once, and a job may answer before it ends (a
//! read answers once it is claimed, then runs on).

use std::rc::Rc;
use std::time::Duration;

use futures_util::future::LocalBoxFuture;
use schema_forge_core::Cortex;
use schema_forge_store::{Accounts, Endpoint, Store};
use tokio::sync::{mpsc, oneshot};

/// One job: given the thread's cortex, it runs as a task of the thread.
type Job = Box<dyn FnOnce(Rc<Cortex>) -> LocalBoxFuture<'static, ()> + Send>;

const STOPPED: &str = "the reads' thread has stopped";

/// The thread, by its queue.
pub(crate) struct StoreThread {
    jobs: mpsc::UnboundedSender<Job>,
}

impl StoreThread {
    /// Starts the thread, signing in as the store's own accounts, its turns held for `lease` from each push.
    pub(crate) fn start(endpoint: Endpoint, accounts: Accounts, lease: Duration) -> StoreThread {
        let (jobs, mut queue) = mpsc::unbounded_channel::<Job>();
        std::thread::spawn(move || {
            let runtime = match tokio::runtime::Builder::new_current_thread().enable_all().build() {
                Ok(runtime) => runtime,
                Err(e) => {
                    tracing::error!(error = %e, "the reads' thread could not start");
                    return;
                }
            };
            let tasks = tokio::task::LocalSet::new();
            tasks.block_on(&runtime, async move {
                let cortex = Rc::new(Cortex::new(Store::new(endpoint, accounts)).with_lease(lease));
                while let Some(job) = queue.recv().await {
                    tokio::task::spawn_local(job(cortex.clone()));
                }
            });
        });
        StoreThread { jobs }
    }

    /// Runs a job on the thread; it answers through the sender it is given, whenever it likes, and may run on after.
    pub(crate) async fn run<T: Send + 'static>(
        &self,
        job: impl FnOnce(Rc<Cortex>, oneshot::Sender<T>) -> LocalBoxFuture<'static, ()> + Send + 'static,
    ) -> Result<T, String> {
        let (answer, answered) = oneshot::channel();
        self.jobs
            .send(Box::new(move |cortex| job(cortex, answer)))
            .map_err(|_| STOPPED.to_string())?;
        answered.await.map_err(|_| STOPPED.to_string())
    }
}
