//! W17: Git Bash's `kill` and `timeout` end a Windows process together with every process whose
//! parent ID is the same number, without comparing creation times. The helper ends right after a
//! spawn, so its ID must stay taken while the process it started runs, and nothing else may stay.
#![cfg(windows)]

use std::os::windows::process::CommandExt;
use std::process::{Command, Stdio};
use std::time::Duration;
use windows_sys::Win32::Foundation::{CloseHandle, WAIT_OBJECT_0};
use windows_sys::Win32::System::Threading::{
    OpenProcess, WaitForSingleObject, PROCESS_QUERY_LIMITED_INFORMATION, PROCESS_SYNCHRONIZE,
};

/// None: the ID belongs to nobody, so Windows may hand it out. Some(true): its process has ended.
fn ended(pid: u32) -> Option<bool> {
    unsafe {
        let handle = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION | PROCESS_SYNCHRONIZE, 0, pid);
        if handle.is_null() {
            return None;
        }
        let signalled = WaitForSingleObject(handle, 0) == WAIT_OBJECT_0;
        CloseHandle(handle);
        Some(signalled)
    }
}

fn listed(pid: u32) -> bool {
    let output = Command::new("tasklist").args(["/FI", &format!("PID eq {pid}"), "/NH", "/FO", "CSV"])
        .creation_flags(0x0800_0000).output().unwrap();
    String::from_utf8_lossy(&output.stdout).contains(&format!("\"{pid}\""))
}

#[test]
fn a_spawn_keeps_only_the_id_of_the_ended_helper() {
    let root = std::env::temp_dir().join(format!("lua-host-spawn-{}", std::process::id()));
    let (home, logs) = (root.join("home"), root.join("logs"));
    std::fs::create_dir_all(&home).unwrap();
    std::fs::create_dir_all(&logs).unwrap();
    let exe = home.join("omoba-lua-host.exe");
    std::fs::copy(env!("CARGO_BIN_EXE_omoba-lua-host"), &exe).unwrap();
    let (request, response) = (home.join("request.json"), home.join("response.json"));
    std::fs::write(&request, serde_json::json!({"version": 1, "operation": "spawn", "params": {
        "exe": "C:\\Windows\\System32\\PING.EXE", "args": ["-n", "60", "127.0.0.1"], "cwd": logs,
        "stdout": logs.join("out.log"), "stderr": logs.join("err.log"), "owned_identity": true}}).to_string()).unwrap();
    let mut helper = Command::new(&exe).args([&request, &response]).current_dir(&home)
        .stdin(Stdio::null()).creation_flags(0x0800_0000).spawn().unwrap();
    let pid = helper.id();
    assert!(helper.wait().unwrap().success());
    drop(helper);
    let answer: serde_json::Value = serde_json::from_slice(&std::fs::read(&response).unwrap()).unwrap();
    let child = answer["result"]["pid"].as_u64().unwrap() as u32;
    std::thread::sleep(Duration::from_secs(1));

    let (parent, running, shown, removed) = (ended(pid), ended(child), listed(pid), std::fs::remove_dir_all(&home));
    let stopped = Command::new("taskkill").args(["/F", "/PID", &child.to_string()])
        .creation_flags(0x0800_0000).output().unwrap();
    assert_eq!(parent, Some(true), "the helper has ended and its ID must stay taken");
    assert_eq!(running, Some(false), "the started process runs on");
    assert!(!shown, "the ended helper is still listed as a process");
    removed.expect("the folder of the helper, its program and its working directory can be removed");
    assert!(stopped.status.success());
    // Another holder, such as a virus scanner, may keep the ID a little longer.
    assert!((0..100).any(|_| { std::thread::sleep(Duration::from_millis(100)); ended(pid).is_none() }));
    let _ = std::fs::remove_dir_all(root);
}
