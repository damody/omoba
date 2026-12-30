use super::*;
fn resolve(target: &str) -> R<u32> {
    if let Ok(pid) = target.parse() {
        return Ok(pid);
    }
    unsafe {
        let snap = Handle::new(
            CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0),
            "process snapshot",
        )?;
        let mut e = PROCESSENTRY32W::default();
        e.dwSize = size_of_val(&e) as _;
        check(Process32FirstW(snap.0, &mut e), "Process32First")?;
        let mut hits = vec![];
        loop {
            let name = String::from_utf16_lossy(
                &e.szExeFile[..e
                    .szExeFile
                    .iter()
                    .position(|&x| x == 0)
                    .unwrap_or(e.szExeFile.len())],
            );
            if name.to_lowercase() == target.to_lowercase() {
                hits.push(e.th32ProcessID)
            }
            if Process32NextW(snap.0, &mut e) == 0 {
                if GetLastError() != ERROR_NO_MORE_FILES {
                    return Err(io::Error::last_os_error().into());
                }
                break;
            }
        }
        if hits.len() != 1 {
            return Err(format!("expected one {target}, matching PIDs {hits:?}").into());
        }
        Ok(hits[0])
    }
}
#[derive(Clone, Debug, Serialize, Deserialize, PartialEq, Eq)]
struct State {
    pid: u32,
    created: String,
    image: String,
    groups: Vec<u16>,
    primary_mask_hex: String,
    sets: Vec<u32>,
}
fn state(h: HANDLE, pid: u32) -> R<State> {
    unsafe {
        let mut t = [FILETIME::default(); 4];
        let p = t.as_mut_ptr();
        check(
            GetProcessTimes(h, p, p.add(1), p.add(2), p.add(3)),
            "GetProcessTimes",
        )?;
        let created =
            ((u64::from(t[0].dwHighDateTime) << 32) | u64::from(t[0].dwLowDateTime)).to_string();
        let mut buf = vec![0u16; 32768];
        let mut len = buf.len() as u32;
        check(
            QueryFullProcessImageNameW(h, 0, buf.as_mut_ptr(), &mut len),
            "image",
        )?;
        let image = String::from_utf16(&buf[..len as usize])?;
        let mut count = GetActiveProcessorGroupCount();
        let mut groups = vec![0; count as usize];
        check(
            GetProcessGroupAffinity(h, &mut count, groups.as_mut_ptr()),
            "groups",
        )?;
        groups.truncate(count as usize);
        groups.sort();
        let (mut mask, mut system) = (0, 0);
        check(
            GetProcessAffinityMask(h, &mut mask, &mut system),
            "primary affinity",
        )?;
        let mut n = 0;
        if GetProcessDefaultCpuSets(h, null_mut(), 0, &mut n) == 0
            && GetLastError() != ERROR_INSUFFICIENT_BUFFER
        {
            return Err(io::Error::last_os_error().into());
        }
        let mut sets = vec![0; n as usize];
        if n > 0 {
            check(
                GetProcessDefaultCpuSets(h, sets.as_mut_ptr(), n, &mut n),
                "CPU Sets",
            )?;
            sets.truncate(n as usize);
            sets.sort();
        }
        if WaitForSingleObject(h, 0) != WAIT_TIMEOUT {
            return Err("process exited".into());
        }
        Ok(State {
            pid,
            created,
            image,
            groups,
            primary_mask_hex: format!("{mask:x}"),
            sets,
        })
    }
}
#[derive(Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
struct Plan {
    target: String,
    before: State,
    mode: String,
    selector: String,
    selected: Topo,
}
fn open(target: &str, write: bool) -> R<(Handle, State)> {
    let pid = resolve(target)?;
    let access =
        PROCESS_QUERY_INFORMATION | 0x100000 | if write { PROCESS_SET_INFORMATION } else { 0 };
    let h = Handle::new(
        unsafe { OpenProcess(access, 0, pid) },
        "OpenProcess (check permissions)",
    )?;
    let s = state(h.0, pid)?;
    if target.parse::<u32>().is_err()
        && (Path::new(&s.image)
            .file_name()
            .and_then(|x| x.to_str())
            .unwrap_or("")
            .to_lowercase()
            != target.to_lowercase()
            || resolve(target)? != pid)
    {
        return Err("name changed".into());
    }
    Ok((h, s))
}
fn desired(p: &Plan, all: &Topo) -> R<State> {
    let mut s = p.before.clone();
    if select(all, &p.selector)? != p.selected {
        return Err("topology changed".into());
    }
    match p.mode.as_str() {
        "hard" => {
            if unsafe { GetActiveProcessorGroupCount() } != 1
                || s.groups != [0]
                || s.primary_mask_hex == "0"
            {
                return Err("cannot safely restore a multi-group process mask; use sets (preference) or run (hard job limits)".into());
            }
            s.primary_mask_hex = format!("{:x}", masks(&p.selected)[&0]);
        }
        "sets" => {
            s.sets = p.selected.iter().map(|c| c.set).collect();
            s.sets.sort();
        }
        _ => return Err("mode must be hard or sets".into()),
    }
    Ok(s)
}
pub fn run(a: &[String], all: &Topo) -> R<i32> {
    eprintln!(
        "sets = process default CPU Sets preference only. hard = process mask on single-group systems. Multi-group primary_mask_hex is incomplete. No exclusive reservation."
    );
    match (a[0].as_str(), a.len()) {
        ("show", 2) => {
            let (_, s) = open(&a[1], false)?;
            println!("{}", serde_json::to_string_pretty(&s)?);
        }
        ("plan", 5) => {
            let (_, before) = open(&a[1], false)?;
            let p = Plan {
                target: a[1].clone(),
                before,
                mode: a[2].clone(),
                selector: a[3].clone(),
                selected: select(all, &a[3])?,
            };
            let after = desired(&p, all)?;
            println!(
                "preview only\n{}\nrequested {after:?}",
                serde_json::to_string_pretty(&p)?
            );
            save(Path::new(&a[4]), &p)?;
        }
        ("apply", 3) | ("restore", 2..=3) => {
            let restore = a[0] == "restore";
            if restore && a.len() == 3 && a[2] != "--apply" {
                return Err("expected --apply".into());
            }
            let write = a.len() == 3;
            let p: Plan = serde_json::from_slice(&fs::read(&a[1])?)?;
            let after = desired(&p, all)?;
            let (expected, want) = if restore {
                (&after, &p.before)
            } else {
                (&p.before, &after)
            };
            let (h, current) = open(&p.before.pid.to_string(), write)?;
            if current != *expected {
                return Err(format!("identity or settings changed; refusing: {current:?}").into());
            }
            println!("{} {current:?} -> {want:?}", p.mode);
            if !write {
                return Ok(0);
            }
            if !restore {
                save(Path::new(&a[2]), &p)?;
                if resolve(&p.target)? != current.pid {
                    return Err("target changed".into());
                }
            }
            if state(h.0, current.pid)? != current {
                return Err("state changed".into());
            }
            let got = write_state(h.0, want, p.mode == "hard")?;
            println!("verified {got:?}");
        }
        _ => return Err("invalid command; see --help".into()),
    }
    Ok(0)
}

fn write_state(h: HANDLE, want: &State, hard: bool) -> R<State> {
    unsafe {
        if hard {
            check(
                SetProcessAffinityMask(h, usize::from_str_radix(&want.primary_mask_hex, 16)?),
                "SetProcessAffinityMask",
            )?;
        } else {
            check(
                SetProcessDefaultCpuSets(
                    h,
                    if want.sets.is_empty() {
                        null()
                    } else {
                        want.sets.as_ptr()
                    },
                    want.sets.len() as _,
                ),
                "SetProcessDefaultCpuSets",
            )?;
        }
    }
    let got = state(h, want.pid).map_err(|e| format!("write succeeded, readback failed: {e}"))?;
    if got != *want {
        return Err(format!("write issued; unexpected readback {got:?}").into());
    }
    Ok(got)
}
#[path = "watch.rs"]
mod watch;
pub use watch::watch;
