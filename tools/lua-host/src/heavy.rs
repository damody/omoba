//! The user's rule of 2026-12-24: heavy work uses at most 80% of the machine. A heavy program is
//! started below normal priority on the first three eighths of the dies (`dies.rs`), or on a machine
//! with one die on the first 70% of the processors of its group; everything it starts inherits both.
//! The rest is left to matches, the desktop and the sessions themselves.
//! cargo also gets a share of the parallel jobs, by how many builds run now.
//! `OMOBA_CPU_CAP=0`, in the caller's environment or the child's, turns this off.
use serde_json::{Value, json};
use std::path::Path;

const PROGRAMS: [&str; 6] = ["cargo", "build.bat", "unrealbuildtool", "ffmpeg", "python", "blender"];
const PERCENT: u32 = 70;
const MAX_JOBS: usize = 12;
const MIN_JOBS: usize = 4;

fn program(params: &Value) -> Option<String> {
    let name = Path::new(params.get("exe")?.as_str()?).file_name()?.to_str()?.to_ascii_lowercase();
    let name = name.strip_suffix(".exe").unwrap_or(&name).to_owned();
    PROGRAMS.contains(&name.as_str()).then_some(name)
}

/// The variable the child will see: its own environment, else the caller's. Names ignore case.
fn variable(params: &Value, name: &str) -> Option<String> {
    params.get("env").and_then(Value::as_object)
        .and_then(|env| env.iter().find(|(key, _)| key.eq_ignore_ascii_case(name)))
        .map(|(_, value)| value.as_str().unwrap_or_default().to_owned())
        .or_else(|| std::env::var(name).ok())
}

/// Jobs of one build when `builds` run, this one included; never more than the caller asked for.
fn jobs(processors: usize, builds: usize, asked: Option<usize>) -> usize {
    let share = (processors * PERCENT as usize / 100 / builds.max(1)).clamp(MIN_JOBS, MAX_JOBS);
    asked.filter(|&asked| asked > 0).map_or(share, |asked| asked.min(share))
}

/// The lowest 70% of `group`'s processors.
fn part_of(group: usize) -> usize {
    let mut left = (group.count_ones() * PERCENT).div_ceil(100).max(1);
    (0..usize::BITS).map(|bit| 1usize << bit).filter(|bit| group & bit != 0)
        .take_while(|_| { let more = left > 0; left = left.saturating_sub(1); more }).sum()
}

/// Limits this one-shot helper, which its child inherits, and returns the child's parameters.
/// Best effort: a machine that refuses runs the program as before.
pub fn prepare(params: &Value) -> Value {
    let mut params = params.clone();
    let Some(program) = program(&params) else { return params };
    if variable(&params, "OMOBA_CPU_CAP").is_some_and(|value| value == "0") {
        return params;
    }
    #[cfg(windows)]
    limit_this_process();
    if program == "cargo" {
        let processors = std::thread::available_parallelism().map_or(1, |n| n.get());
        let asked = variable(&params, "CARGO_BUILD_JOBS").and_then(|value| value.parse().ok());
        let jobs = jobs(processors, running_builds() + 1, asked).to_string();
        if !params.get("env").is_some_and(Value::is_object) {
            params["env"] = json!({});
        }
        let env = params["env"].as_object_mut().unwrap();
        env.retain(|key, _| !key.eq_ignore_ascii_case("CARGO_BUILD_JOBS"));
        env.insert("CARGO_BUILD_JOBS".into(), json!(jobs));
    }
    params
}

#[cfg(windows)]
fn limit_this_process() {
    use windows_sys::Win32::System::Threading::{BELOW_NORMAL_PRIORITY_CLASS, GetCurrentProcess, GetPriorityClass,
        GetProcessAffinityMask, IDLE_PRIORITY_CLASS, SetPriorityClass, SetProcessAffinityMask};
    unsafe {
        let this = GetCurrentProcess();
        if GetPriorityClass(this) != IDLE_PRIORITY_CLASS {
            SetPriorityClass(this, BELOW_NORMAL_PRIORITY_CLASS);
        }
        let (mut own, mut group) = (0usize, 0usize);
        // A caller that already runs on fewer processors keeps its own limit. Both are 0 in a
        // process of several groups.
        if GetProcessAffinityMask(this, &mut own, &mut group) == 0 || own != group { return; }
        if crate::dies::of_this_machine().is_some_and(|part| join_job_on(&part)) { return; }
        if own != 0 { SetProcessAffinityMask(this, part_of(group)); }
    }
}

/// Puts this process into a new job that runs on `part` only. A process mask cannot name another
/// group, and a process of Windows 11 may use every group whatever its mask says; a job's limit holds
/// for every process started in it, and none of them can widen it. The job lives as long as they do.
#[cfg(windows)]
fn join_job_on(part: &[crate::dies::Processors]) -> bool {
    use windows_sys::Win32::System::{JobObjects::{AssignProcessToJobObject, CreateJobObjectW, JobObjectGroupInformationEx, SetInformationJobObject},
        SystemInformation::GROUP_AFFINITY, Threading::GetCurrentProcess};
    let groups: Vec<GROUP_AFFINITY> = part.iter().map(|part| GROUP_AFFINITY { Mask: part.mask, Group: part.group, Reserved: [0; 3] }).collect();
    // SAFETY: the array outlives the call. The handle stays open until this one-shot helper ends.
    unsafe {
        let job = CreateJobObjectW(std::ptr::null(), std::ptr::null());
        !job.is_null()
            && SetInformationJobObject(job, JobObjectGroupInformationEx, groups.as_ptr().cast(), std::mem::size_of_val(groups.as_slice()) as u32) != 0
            && AssignProcessToJobObject(job, GetCurrentProcess()) != 0
    }
}

/// Builds running now. rustup's `cargo.exe` starts the real `cargo.exe`: the two are one build.
#[cfg(windows)]
fn running_builds() -> usize {
    use windows_sys::Win32::{Foundation::{CloseHandle, INVALID_HANDLE_VALUE},
        System::Diagnostics::ToolHelp::{CreateToolhelp32Snapshot, PROCESSENTRY32W, Process32FirstW, Process32NextW, TH32CS_SNAPPROCESS}};
    let mut found = Vec::new();
    unsafe {
        let snapshot = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
        if snapshot == INVALID_HANDLE_VALUE {
            return 0;
        }
        let mut entry: PROCESSENTRY32W = std::mem::zeroed();
        entry.dwSize = std::mem::size_of::<PROCESSENTRY32W>() as u32;
        let mut more = Process32FirstW(snapshot, &mut entry);
        while more != 0 {
            let end = entry.szExeFile.iter().position(|&c| c == 0).unwrap_or(entry.szExeFile.len());
            if String::from_utf16_lossy(&entry.szExeFile[..end]).eq_ignore_ascii_case("cargo.exe") {
                found.push((entry.th32ProcessID, entry.th32ParentProcessID));
            }
            more = Process32NextW(snapshot, &mut entry);
        }
        CloseHandle(snapshot);
    }
    builds(&found)
}
#[cfg(not(windows))]
fn running_builds() -> usize { 0 }

fn builds(cargos: &[(u32, u32)]) -> usize {
    cargos.iter().filter(|(_, parent)| !cargos.iter().any(|(pid, _)| pid == parent)).count()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn builds_share_the_jobs() {
        assert_eq!((jobs(128, 1, None), jobs(128, 7, None), jobs(128, 10, None), jobs(128, 40, None)), (12, 12, 8, 4));
        assert_eq!((jobs(128, 1, Some(3)), jobs(128, 10, Some(12)), jobs(128, 1, Some(0)), jobs(1, 1, None)), (3, 8, 12, 4));
        assert_eq!(builds(&[(10, 1), (11, 10), (20, 2), (30, 99)]), 3);
    }

    #[test]
    fn a_group_keeps_its_first_seventy_percent() {
        assert_eq!(part_of(usize::MAX), (1 << 45) - 1);
        assert_eq!((part_of(0xff), part_of(0xf0f0), part_of(1)), (0x3f, 0x30f0, 1));
    }

    #[test]
    fn only_heavy_programs_are_limited() {
        for exe in ["cargo", "C:/x/CARGO.EXE", "D:\\UE\\Build.bat", "python.exe"] {
            assert!(program(&json!({"exe": exe})).is_some(), "{exe}");
        }
        for exe in ["C:/x/omobab.exe", "D:/omoba/tools/lua/lua.exe", "git", "om-client.exe", "omoba-client-runtime.exe", "moba_tick_bench.exe"] {
            assert_eq!(prepare(&json!({"exe": exe, "env": {"A": "b"}})), json!({"exe": exe, "env": {"A": "b"}}));
        }
        let off = json!({"exe": "cargo", "env": {"omoba_cpu_cap": "0"}});
        assert_eq!(prepare(&off), off);
    }
}
