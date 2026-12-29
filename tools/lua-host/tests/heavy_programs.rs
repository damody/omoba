//! Heavy programs run below normal priority on part of the processors; others as before.
#![cfg(windows)]

#[path = "../src/dies.rs"]
#[allow(dead_code)]
mod dies;

use dies::Processors;
use std::os::windows::process::CommandExt;
use std::process::{Command, Stdio};
use windows_sys::Win32::Foundation::{CloseHandle, INVALID_HANDLE_VALUE};
use windows_sys::Win32::System::Diagnostics::ToolHelp::{CreateToolhelp32Snapshot, PROCESSENTRY32W, Process32FirstW, Process32NextW,
    TH32CS_SNAPPROCESS};
use windows_sys::Win32::System::Threading::{BELOW_NORMAL_PRIORITY_CLASS, GetActiveProcessorGroupCount, GetCurrentProcess, GetCurrentThread,
    GetPriorityClass, GetProcessAffinityMask, GetProcessGroupAffinity, GetThreadGroupAffinity, OpenProcess, PROCESS_QUERY_LIMITED_INFORMATION,
    SetProcessAffinityMask};

const NO_WINDOW: u32 = 0x0800_0000;

#[derive(Debug, PartialEq)]
struct Seen { priority: u32, groups: Vec<u16>, own: usize, group: usize }

fn look(pid: u32) -> Seen {
    unsafe {
        let handle = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, 0, pid);
        assert!(!handle.is_null());
        let (mut own, mut group, mut groups, mut count) = (0usize, 0usize, [0u16; 16], 16u16);
        assert_ne!(GetProcessAffinityMask(handle, &mut own, &mut group), 0);
        assert_ne!(GetProcessGroupAffinity(handle, &mut count, groups.as_mut_ptr()), 0);
        let priority = GetPriorityClass(handle);
        CloseHandle(handle);
        Seen { priority, groups: groups[..count as usize].to_vec(), own, group }
    }
}

/// The program `pid` started, console hosts left out.
fn child_of(pid: u32) -> Option<u32> {
    unsafe {
        let snapshot = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
        assert_ne!(snapshot, INVALID_HANDLE_VALUE);
        let mut entry: PROCESSENTRY32W = std::mem::zeroed();
        entry.dwSize = std::mem::size_of::<PROCESSENTRY32W>() as u32;
        let (mut found, mut more) = (None, Process32FirstW(snapshot, &mut entry));
        while more != 0 {
            let name = String::from_utf16_lossy(&entry.szExeFile).to_ascii_lowercase();
            if entry.th32ParentProcessID == pid && !name.starts_with("conhost") { found = Some(entry.th32ProcessID); }
            more = Process32NextW(snapshot, &mut entry);
        }
        CloseHandle(snapshot);
        found
    }
}

/// Spawns a copy of `system` as `name`, and looks at it and the `below` generations it starts.
fn started_as(name: &str, off: bool, system: &str, args: &[&str], below: usize) -> Vec<Seen> {
    static RUN: std::sync::atomic::AtomicU32 = std::sync::atomic::AtomicU32::new(0);
    let run = RUN.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
    let folder = std::env::temp_dir().join(format!("lua-host-heavy-{}-{run}", std::process::id()));
    std::fs::create_dir_all(&folder).unwrap();
    let exe = folder.join(format!("{name}.exe"));
    std::fs::copy(format!("C:\\Windows\\System32\\{system}"), &exe).unwrap();
    let (request, response) = (folder.join("request.json"), folder.join("response.json"));
    let env = if off { serde_json::json!({"OMOBA_CPU_CAP": "0"}) } else { serde_json::json!({}) };
    std::fs::write(&request, serde_json::json!({"version": 1, "operation": "spawn", "params": {"exe": exe, "env": env,
        "args": args, "stdout": folder.join("out.log"), "stderr": folder.join("err.log")}}).to_string()).unwrap();
    assert!(Command::new(env!("CARGO_BIN_EXE_omoba-lua-host")).args([&request, &response]).env_remove("OMOBA_CPU_CAP")
        .stdin(Stdio::null()).creation_flags(NO_WINDOW).status().unwrap().success());
    let answer: serde_json::Value = serde_json::from_slice(&std::fs::read(&response).unwrap()).unwrap();
    let mut pids = vec![answer["result"]["pid"].as_u64().unwrap() as u32];
    for _ in 0..below {
        let parent = *pids.last().unwrap();
        pids.extend((0..100).find_map(|_| child_of(parent).or_else(|| { std::thread::sleep(std::time::Duration::from_millis(50)); None })));
    }
    let seen = pids.iter().map(|&pid| look(pid)).collect();
    // The last one first: the shells above it then end by themselves.
    for pid in pids.iter().rev() {
        Command::new("taskkill").args(["/F", "/PID", &pid.to_string()]).creation_flags(NO_WINDOW).output().unwrap();
    }
    std::thread::sleep(std::time::Duration::from_millis(300));
    let _ = std::fs::remove_dir_all(folder);
    assert_eq!(pids.len(), below + 1, "a generation did not start");
    seen
}

const PING: [&str; 3] = ["-n", "30", "127.0.0.1"];

#[test]
fn a_heavy_program_leaves_part_of_the_machine_free() {
    let one = |name, off| started_as(name, off, "PING.EXE", &PING, 0).remove(0);
    let heavy = one("ffmpeg", false);
    assert_eq!(heavy.priority, BELOW_NORMAL_PRIORITY_CLASS);
    if dies::of_this_machine().is_none() {
        assert!(heavy.own.count_ones() <= (heavy.group.count_ones() * 70).div_ceil(100), "{heavy:?}");
    }
    // Compared with each other: the test itself may already run under a limit.
    let plain = one("om-client", false);
    assert_eq!(one("ffmpeg", true).priority, plain.priority);
    assert!(plain.own.count_ones() >= heavy.own.count_ones());
}

/// Whichever group the caller is confined to, every generation stays on the dies for heavy work.
#[test]
fn every_generation_stays_on_the_heavy_dies_from_any_group() {
    let Some(part) = dies::of_this_machine() else { return };
    let number = |name| std::env::var(name).ok().and_then(|value| value.parse::<u16>().ok());
    // The caller is a run of this test of its own, which confines itself. Windows gives a new process
    // any group it likes, so this is tried until it is the wanted one; a test confined by its own
    // caller may never get it.
    let again = |group: u16, tries: u16| assert!(Command::new(std::env::current_exe().unwrap())
        .args(["--exact", "every_generation_stays_on_the_heavy_dies_from_any_group", "--nocapture"])
        .env("HEAVY_TEST_GROUP", group.to_string()).env("HEAVY_TEST_TRIES", tries.to_string()).status().unwrap().success());
    let Some(group) = number("HEAVY_TEST_GROUP") else {
        return (0..unsafe { GetActiveProcessorGroupCount() }).for_each(|group| again(group, 20));
    };
    unsafe {
        let mut own = std::mem::zeroed();
        assert_ne!(GetThreadGroupAffinity(GetCurrentThread(), &mut own), 0);
        if own.Group != group {
            match number("HEAVY_TEST_TRIES").unwrap() { 0 => println!("group {group}: not reached"), left => again(group, left - 1) }
            return;
        }
        let (mut mask, mut all) = (0, 0);
        assert_ne!(GetProcessAffinityMask(GetCurrentProcess(), &mut mask, &mut all), 0);
        if mask != all { return println!("a narrower limit of the caller of this test is kept"); }
        assert_ne!(SetProcessAffinityMask(GetCurrentProcess(), all), 0);
    }
    let plain = started_as("om-client", false, "PING.EXE", &PING, 0).remove(0);
    println!("caller in group {group}; not heavy: {plain:x?}");
    assert_eq!(plain.groups, [group]);
    for (depth, seen) in started_as("python", false, "cmd.exe", &["/c", "cmd /c ping -n 30 127.0.0.1 >nul & rem"], 2).iter().enumerate() {
        println!("  generation {depth}: {seen:x?}");
        assert_eq!(seen.priority, BELOW_NORMAL_PRIORITY_CLASS);
        assert!(seen.groups.iter().all(|group| part.iter().any(|part| part.group == *group)), "{seen:x?} outside {part:x?}");
        if let [Processors { mask, .. }] = part[..] { assert_eq!(seen.own, mask); }
    }
}
