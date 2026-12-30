use super::*;
use std::sync::atomic::{AtomicBool, Ordering};
static STOP: AtomicBool = AtomicBool::new(false);
unsafe extern "system" fn stop(event: u32) -> i32 {
    if event > 1 {
        return 0;
    }
    STOP.store(true, Ordering::Relaxed);
    1
}
#[derive(Serialize, Deserialize)]
struct Entry {
    before: State,
    after: State,
    hard: bool,
}
fn recover(dir: &Path) -> R<i32> {
    let live: BTreeSet<_> = processes()?.into_iter().map(|(pid, _)| pid).collect();
    let mut errors = 0;
    for f in fs::read_dir(dir)? {
        let file = f?.path();
        if file.extension().is_none_or(|x| x != "json") {
            continue;
        }
        let result = (|| -> R<()> {
            let e: Entry = serde_json::from_slice(&fs::read(&file)?)?;
            if !live.contains(&e.before.pid) {
                return Ok(());
            }
            let (h, s) = match open(&e.before.pid.to_string(), true) {
                Ok(v) => v,
                Err(err) => {
                    if io::Error::last_os_error().raw_os_error() == Some(87) {
                        return Ok(());
                    }
                    return Err(err);
                }
            };
            if s.created != e.before.created || s == e.before {
                return Ok(());
            }
            if s != e.after || e.before.image != s.image || e.before.pid != s.pid {
                return Err("settings changed; skipped".into());
            }
            write_state(h.0, &e.before, e.hard)?;
            eprintln!("restored {}", s.pid);
            Ok(())
        })();
        if let Err(err) = result {
            errors += 1;
            eprintln!("{}: {err}", file.display())
        }
    }
    Ok(if errors == 0 { 0 } else { 1 })
}
fn processes() -> R<Vec<(u32, String)>> {
    unsafe {
        let snap = Handle::new(CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0), "snapshot")?;
        let mut e = PROCESSENTRY32W::default();
        e.dwSize = size_of_val(&e) as _;
        check(Process32FirstW(snap.0, &mut e), "first")?;
        let mut out = vec![];
        loop {
            let n = e
                .szExeFile
                .iter()
                .position(|&x| x == 0)
                .unwrap_or(e.szExeFile.len());
            out.push((e.th32ProcessID, String::from_utf16_lossy(&e.szExeFile[..n])));
            if Process32NextW(snap.0, &mut e) == 0 {
                if GetLastError() != ERROR_NO_MORE_FILES {
                    return Err(io::Error::last_os_error().into());
                }
                break;
            }
        }
        Ok(out)
    }
}
struct Policy<'a> {
    reserved: Topo,
    all: &'a Topo,
    hybrid: bool,
    dir: &'a Path,
    apply: bool,
}
impl Policy<'_> {
    fn change(&self, h: HANDLE, s: State, owner: bool) -> R<()> {
        let mut critical = 0;
        check(
            unsafe { IsProcessCritical(h, &mut critical) },
            "critical check",
        )?;
        if critical != 0 {
            return Err("critical process".into());
        }
        let mut want = s.clone();
        let mask = usize::from_str_radix(&s.primary_mask_hex, 16)?;
        let hard = s.groups.len() == 1
            && mask != 0
            && (unsafe { GetActiveProcessorGroupCount() } == 1
                || Some(&mask) != masks(self.all).get(&s.groups[0]));
        if hard {
            let reserved = masks(&self.reserved)
                .get(&s.groups[0])
                .copied()
                .unwrap_or(0);
            let next = if owner {
                if masks(&self.reserved).len() != 1 {
                    return Err("owner group mismatch".into());
                }
                reserved
            } else {
                mask & !reserved
            };
            if next == 0 {
                return Err("no eligible CPUs remain in group".into());
            }
            want.primary_mask_hex = format!("{next:x}");
        } else {
            if !self.hybrid {
                return Err(
                    "cannot restore multi-group hard mask; hybrid allows CPU Sets preference"
                        .into(),
                );
            }
            want.sets = self
                .all
                .iter()
                .filter(|c| {
                    self.reserved.contains(c) == owner
                        && (owner || s.sets.is_empty() || s.sets.contains(&c.set))
                })
                .map(|c| c.set)
                .collect();
            if want.sets.is_empty() {
                return Err("no eligible CPU Sets remain".into());
            }
            want.sets.sort();
        }
        if want == s {
            return Ok(());
        }
        let file = self.dir.join(format!("{}-{}.json", s.pid, s.created));
        let entry = Entry {
            before: s,
            after: want,
            hard,
        };
        if self.apply {
            if !file.exists() {
                save(&file, &entry)?
            } else {
                let saved: Entry = serde_json::from_slice(&fs::read(&file)?)?;
                if saved.after != entry.after {
                    return Err("external change conflicts with journal".into());
                }
            }
            if state(h, entry.before.pid)? != entry.before {
                return Err("state changed".into());
            }
            write_state(h, &entry.after, hard)?;
        }
        eprintln!(
            "{} {} {} {} {}",
            if self.apply { "verified" } else { "preview" },
            if owner { "owner" } else { "exclude" },
            entry.before.pid,
            if hard { "hard" } else { "sets preference" },
            entry.before.image
        );
        Ok(())
    }
}
pub fn watch(a: &[String], all: &Topo) -> R<i32> {
    if a[0] == "recover" {
        if a.len() != 3 || a[2] != "--apply" {
            return Err("recover DIR --apply".into());
        }
        return recover(Path::new(&a[1]));
    }
    if a.len() < 5 || !matches!(a[3].as_str(), "hard" | "hybrid") {
        return Err("see --help".into());
    }
    if a[4].starts_with("--") {
        return Err("missing journal directory".into());
    }
    let apply = a.last().unwrap() == "--apply";
    let only = match &a[5..a.len() - usize::from(apply)] {
        [] => None,
        [flag, x] if flag == "--only" => Some(x),
        _ => return Err("invalid watch options".into()),
    };
    let (owner, id) = open(&a[1], apply)?;
    let cores: BTreeSet<_> = select(all, &a[2])?.iter().map(|c| c.core).collect();
    let reserved: Topo = all
        .iter()
        .filter(|c| cores.contains(&c.core))
        .cloned()
        .collect();
    if reserved.len() == all.len() {
        return Err("leave at least one core".into());
    }
    let dir = Path::new(&a[4]);
    let policy = Policy {
        reserved,
        all,
        hybrid: a[3] == "hybrid",
        dir,
        apply,
    };
    if apply {
        fs::create_dir(dir)?;
        check(
            unsafe { windows_sys::Win32::System::Console::SetConsoleCtrlHandler(Some(stop), 1) },
            "Ctrl+C",
        )?;
    }
    let result = (|| -> R<()> {
        let mut warned = BTreeSet::new();
        loop {
            if STOP.load(Ordering::Relaxed)
                || dir.join("STOP").exists()
                || unsafe { WaitForSingleObject(owner.0, 0) } != WAIT_TIMEOUT
            {
                break;
            }
            policy.change(owner.0, state(owner.0, id.pid)?, true)?;
            for (pid, name) in processes()? {
                if pid <= 4
                    || pid == id.pid
                    || only.is_some_and(|x| x != &pid.to_string() && !x.eq_ignore_ascii_case(&name))
                {
                    continue;
                }
                let r = (|| -> R<()> {
                    let (h, s) = open(&pid.to_string(), apply)?;
                    if !Path::new(&s.image)
                        .file_name()
                        .unwrap_or_default()
                        .to_string_lossy()
                        .eq_ignore_ascii_case(&name)
                    {
                        return Err("image changed".into());
                    }
                    policy.change(h.0, s, false)
                })();
                if let Err(e) = r {
                    if warned.insert(pid) {
                        eprintln!("skip {pid} {name}: {e}")
                    }
                }
            }
            if !apply {
                break;
            }
            std::thread::sleep(std::time::Duration::from_millis(500));
        }
        Ok(())
    })();
    let status = if apply { recover(dir)? } else { 0 };
    result?;
    Ok(status)
}
