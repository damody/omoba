//! Heavy programs run below normal priority on part of the processors; others as before.
#![cfg(windows)]

use std::os::windows::process::CommandExt;
use std::process::{Command, Stdio};
use windows_sys::Win32::Foundation::CloseHandle;
use windows_sys::Win32::System::Threading::{GetPriorityClass, GetProcessAffinityMask, OpenProcess, PROCESS_QUERY_LIMITED_INFORMATION,
    BELOW_NORMAL_PRIORITY_CLASS};

/// Spawns `ping` under the name `name` and reads (priority, processors, processors of the group).
fn started_as(name: &str, off: bool) -> (u32, u32, u32) {
    let folder = std::env::temp_dir().join(format!("lua-host-heavy-{}-{name}-{off}", std::process::id()));
    std::fs::create_dir_all(&folder).unwrap();
    let exe = folder.join(format!("{name}.exe"));
    std::fs::copy("C:\\Windows\\System32\\PING.EXE", &exe).unwrap();
    let (request, response) = (folder.join("request.json"), folder.join("response.json"));
    let env = if off { serde_json::json!({"OMOBA_CPU_CAP": "0"}) } else { serde_json::json!({}) };
    std::fs::write(&request, serde_json::json!({"version": 1, "operation": "spawn", "params": {"exe": exe, "env": env,
        "args": ["-n", "30", "127.0.0.1"], "stdout": folder.join("out.log"), "stderr": folder.join("err.log")}}).to_string()).unwrap();
    assert!(Command::new(env!("CARGO_BIN_EXE_omoba-lua-host")).args([&request, &response]).env_remove("OMOBA_CPU_CAP")
        .stdin(Stdio::null()).creation_flags(0x0800_0000).status().unwrap().success());
    let answer: serde_json::Value = serde_json::from_slice(&std::fs::read(&response).unwrap()).unwrap();
    let pid = answer["result"]["pid"].as_u64().unwrap() as u32;
    let seen = unsafe {
        let handle = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, 0, pid);
        assert!(!handle.is_null());
        let (mut own, mut group) = (0usize, 0usize);
        assert_ne!(GetProcessAffinityMask(handle, &mut own, &mut group), 0);
        let priority = GetPriorityClass(handle);
        CloseHandle(handle);
        (priority, own.count_ones(), group.count_ones())
    };
    Command::new("taskkill").args(["/F", "/PID", &pid.to_string()]).creation_flags(0x0800_0000).output().unwrap();
    std::thread::sleep(std::time::Duration::from_millis(300));
    let _ = std::fs::remove_dir_all(folder);
    seen
}

#[test]
fn a_heavy_program_leaves_part_of_the_machine_free() {
    let (priority, own, group) = started_as("ffmpeg", false);
    assert_eq!(priority, BELOW_NORMAL_PRIORITY_CLASS);
    assert!(own <= (group * 70).div_ceil(100), "{own} of {group}");
    // Compared with each other: the test itself may already run under a limit.
    let plain = started_as("om-client", false);
    assert_eq!(started_as("ffmpeg", true), plain);
    assert!(plain.1 >= own);
}
