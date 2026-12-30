use super::*;
use std::{
    os::windows::{io::AsRawHandle, process::CommandExt},
    process::{Child, Command, Stdio},
    time::{Duration, Instant},
};
#[derive(Serialize, Deserialize, Clone)]
#[serde(deny_unknown_fields)]
struct Task {
    exe: String,
    #[serde(default)]
    args: Vec<String>,
    select: String,
    #[serde(default)]
    cwd: Option<PathBuf>,
    #[serde(default)]
    timeout_ms: Option<u64>,
    #[serde(default = "one")]
    repeat: usize,
}
fn one() -> usize {
    1
}
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Batch {
    jobs: Vec<Task>,
    max_parallel: Option<usize>,
}
use std::sync::Arc;
struct Work {
    task: Arc<Task>,
    cpus: Arc<Topo>,
    id: usize,
    iteration: usize,
}
struct Live {
    job: Handle,
    child: Child,
    start: Instant,
    timeout: bool,
    work: Work,
}

fn job_for(cpus: &Topo) -> R<Handle> {
    unsafe {
        let job = Handle::new(CreateJobObjectW(null(), null()), "CreateJobObject")?;
        let mut limit = JOBOBJECT_EXTENDED_LIMIT_INFORMATION::default();
        limit.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
        check(
            SetInformationJobObject(
                job.0,
                JobObjectExtendedLimitInformation,
                (&limit as *const JOBOBJECT_EXTENDED_LIMIT_INFORMATION).cast(),
                size_of_val(&limit) as _,
            ),
            "kill on close",
        )?;
        let groups: Vec<_> = masks(cpus)
            .into_iter()
            .map(|(group, mask)| GROUP_AFFINITY {
                Mask: mask,
                Group: group,
                Reserved: [0; 3],
            })
            .collect();
        let size = size_of_val(&groups[..]) as u32;
        check(
            SetInformationJobObject(
                job.0,
                JobObjectGroupInformationEx,
                groups.as_ptr().cast(),
                size,
            ),
            "job hard affinity",
        )?;
        let mut actual = vec![GROUP_AFFINITY::default(); groups.len()];
        let mut bytes = 0;
        check(
            QueryInformationJobObject(
                job.0,
                JobObjectGroupInformationEx,
                actual.as_mut_ptr().cast(),
                size,
                &mut bytes,
            ),
            "job readback",
        )?;
        if bytes != size
            || actual
                .iter()
                .map(|g| (g.Group, g.Mask))
                .collect::<BTreeMap<_, _>>()
                != masks(cpus)
        {
            return Err("job mask mismatch".into());
        }
        Ok(job)
    }
}
// std::process keeps the process handle but closes the primary thread handle.
// Find the sole thread while CREATE_SUSPENDED still holds it.
fn resume(pid: u32) -> R<()> {
    unsafe {
        let snap = Handle::new(
            CreateToolhelp32Snapshot(TH32CS_SNAPTHREAD, 0),
            "thread snapshot",
        )?;
        let mut e = THREADENTRY32::default();
        e.dwSize = size_of_val(&e) as _;
        check(Thread32First(snap.0, &mut e), "Thread32First")?;
        let mut ids = vec![];
        loop {
            if e.th32OwnerProcessID == pid {
                ids.push(e.th32ThreadID)
            }
            if Thread32Next(snap.0, &mut e) == 0 {
                if GetLastError() != ERROR_NO_MORE_FILES {
                    return Err(io::Error::last_os_error().into());
                }
                break;
            }
        }
        if ids.len() != 1 {
            return Err("ambiguous suspended thread".into());
        }
        let thread = Handle::new(
            OpenThread(
                THREAD_SUSPEND_RESUME | THREAD_QUERY_LIMITED_INFORMATION,
                0,
                ids[0],
            ),
            "OpenThread",
        )?;
        if GetProcessIdOfThread(thread.0) != pid || ResumeThread(thread.0) != 1 {
            return Err("cannot resume primary thread".into());
        }
        Ok(())
    }
}
fn launch(w: &Work, out: &Path) -> R<(Handle, Child)> {
    let job = job_for(&w.cpus)?;
    let mut cmd = Command::new(&w.task.exe);
    if let Some(dir) = &w.task.cwd {
        cmd.current_dir(dir);
    }
    let log = |suffix: &str| fs::File::create_new(out.join(format!("{}.{suffix}", w.id)));
    let mut child = cmd
        .args(&w.task.args)
        .stdin(Stdio::null())
        .stdout(log("stdout")?)
        .stderr(log("stderr")?)
        .creation_flags(CREATE_SUSPENDED)
        .spawn()?;
    let started = check(
        unsafe { AssignProcessToJobObject(job.0, child.as_raw_handle()) },
        "job assignment (parent job may restrict nesting)",
    )
    .and_then(|_| resume(child.id()));
    if let Err(e) = started {
        child.kill()?;
        child.wait()?;
        return Err(e);
    }
    Ok((job, child))
}
impl Live {
    fn poll(&mut self) -> R<Option<i32>> {
        let mut info = JOBOBJECT_BASIC_ACCOUNTING_INFORMATION::default();
        check(
            unsafe {
                QueryInformationJobObject(
                    self.job.0,
                    JobObjectBasicAccountingInformation,
                    (&mut info as *mut JOBOBJECT_BASIC_ACCOUNTING_INFORMATION).cast(),
                    size_of_val(&info) as _,
                    null_mut(),
                )
            },
            "job accounting",
        )?;
        if info.ActiveProcesses == 0 {
            let status = self.child.wait()?;
            return Ok(Some(if self.timeout {
                124
            } else {
                status.code().unwrap_or(1)
            }));
        }
        if !self.timeout
            && self
                .work
                .task
                .timeout_ms
                .is_some_and(|n| self.start.elapsed() >= Duration::from_millis(n))
        {
            check(
                unsafe { TerminateJobObject(self.job.0, 124) },
                "timeout termination",
            )?;
            self.timeout = true;
        }
        Ok(None)
    }
}
fn report(
    w: &Work,
    out: &Path,
    start: Instant,
    code: Option<i32>,
    timeout: bool,
    error: Option<String>,
) -> R<Value> {
    let id = w.id;
    let elapsed = start.elapsed().as_millis() as u64;
    let now = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)?
        .as_millis() as u64;
    let row = json!({
        "id":id, "started_unix_ms":now.saturating_sub(elapsed),
        "iteration":w.iteration, "command":*w.task, "assigned":*w.cpus,
        "elapsed_ms":elapsed, "exit_code":code, "timed_out":timeout, "error":error,
        "stdout":format!("{id}.stdout"), "stderr":format!("{id}.stderr")
    });
    save(&out.join(format!("{id}.json")), &row)?;
    Ok(row)
}
fn parse(a: &[String]) -> R<(Batch, PathBuf)> {
    if a[0] == "batch" && a.len() == 3 {
        return Ok((
            serde_json::from_slice(&fs::read(&a[1])?)?,
            a[2].clone().into(),
        ));
    }
    if a[0] != "run" || a.len() < 5 {
        return Err("see --help".into());
    }
    let mut i = 3;
    let mut cwd = None;
    let mut timeout_ms = None;
    while a.get(i).is_some_and(|x| x != "--") {
        let val = a.get(i + 1).ok_or("missing option value")?;
        match a[i].as_str() {
            "--cwd" if cwd.is_none() => cwd = Some(val.into()),
            "--timeout-ms" if timeout_ms.is_none() => timeout_ms = Some(val.parse()?),
            _ => return Err("invalid or duplicate option".into()),
        }
        i += 2;
    }
    let exe = a.get(i + 1).ok_or("missing -- EXE")?.clone();
    Ok((
        Batch {
            jobs: vec![Task {
                exe,
                args: a[i + 2..].to_vec(),
                select: a[1].clone(),
                cwd,
                timeout_ms,
                repeat: 1,
            }],
            max_parallel: Some(1),
        },
        a[2].clone().into(),
    ))
}
pub fn run(a: &[String], all: &Topo) -> R<i32> {
    let (batch, out) = parse(a)?;
    let max = batch.max_parallel.unwrap_or(usize::MAX);
    if max == 0 || batch.jobs.is_empty() {
        return Err("empty batch or zero parallelism".into());
    }
    let mut queue = vec![];
    for task in batch.jobs {
        if task.exe.is_empty() || task.repeat == 0 || task.timeout_ms == Some(0) {
            return Err("empty exe or zero repeat/timeout".into());
        }
        let cpus = Arc::new(select(all, &task.select)?);
        let task = Arc::new(task);
        if task.repeat > 100000 - queue.len() {
            return Err("batch exceeds 100000 runs".into());
        }
        for iteration in 1..=task.repeat {
            queue.push(Work {
                task: task.clone(),
                cpus: cpus.clone(),
                id: queue.len() + 1,
                iteration,
            })
        }
    }
    fs::create_dir(&out)?;
    let mut live: Vec<Live> = vec![];
    let mut rows = vec![];
    let mut exit = 0;
    while !live.is_empty() || !queue.is_empty() {
        let mut i = 0;
        while i < live.len() {
            if let Some(code) = live[i].poll()? {
                let l = live.swap_remove(i);
                rows.push(report(&l.work, &out, l.start, Some(code), l.timeout, None)?);
                if code != 0 {
                    exit = if a[0] == "run" { code } else { exit.max(1) }
                }
            } else {
                i += 1
            }
        }
        let mut busy: BTreeSet<_> = live
            .iter()
            .flat_map(|l| l.work.cpus.iter().map(|c| c.core))
            .collect();
        while live.len() < max {
            let Some(idx) = queue
                .iter()
                .position(|w| w.cpus.iter().all(|c| !busy.contains(&c.core)))
            else {
                break;
            };
            let work = queue.remove(idx);
            let start = Instant::now();
            match launch(&work, &out) {
                Ok((job, child)) => {
                    busy.extend(work.cpus.iter().map(|c| c.core));
                    live.push(Live {
                        work,
                        job,
                        child,
                        start,
                        timeout: false,
                    })
                }
                Err(e) => {
                    eprintln!("job {}: {e}", work.id);
                    rows.push(report(
                        &work,
                        &out,
                        start,
                        None,
                        false,
                        Some(e.to_string()),
                    )?);
                    exit = 2;
                }
            }
        }
        if !live.is_empty() {
            std::thread::sleep(Duration::from_millis(10))
        }
    }
    rows.sort_by_key(|r| r["id"].as_u64());
    save(&out.join("results.json"), &rows)?;
    Ok(exit)
}
