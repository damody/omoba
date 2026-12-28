//! Work a tick leaves behind: nothing of the tick waits for it. It has a thread of its own, because a
//! worker of the match's pool that waits for a section to end takes up whatever else is queued there,
//! and the section then ends when that does.
use std::sync::mpsc::{channel, Sender};
use std::sync::{LazyLock, Mutex};

type Job = Box<dyn FnOnce() + Send>;

static JOBS: LazyLock<Mutex<Option<Sender<Job>>>> = LazyLock::new(|| {
    let (jobs, queue) = channel::<Job>();
    let started = std::thread::Builder::new().name("tick-behind".into()).spawn(move || for job in queue { job(); });
    Mutex::new(started.is_ok().then_some(jobs))
});

/// Does `job` some time later, in order; here and now when there is no thread for it.
pub(crate) fn later(job: impl FnOnce() + Send + 'static) {
    let job: Job = Box::new(job);
    let left = match JOBS.lock() {
        Ok(jobs) => match jobs.as_ref() { Some(jobs) => jobs.send(job).err().map(|refused| refused.0), None => Some(job) },
        Err(_) => Some(job),
    };
    if let Some(job) = left { job(); }
}

#[cfg(test)]
mod tests {
    #[test]
    fn jobs_are_done_in_order_on_another_thread() {
        let (tx, rx) = std::sync::mpsc::channel();
        for n in 0..3 { let tx = tx.clone(); super::later(move || tx.send((n, std::thread::current().id())).unwrap()); }
        let done: Vec<_> = (0..3).map(|_| rx.recv_timeout(std::time::Duration::from_secs(10)).unwrap()).collect();
        assert_eq!(done.iter().map(|row| row.0).collect::<Vec<_>>(), [0, 1, 2]);
        assert!(done.iter().all(|row| row.1 != std::thread::current().id()));
    }
}
