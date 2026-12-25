//! Size and last write of many folders in one call, read only. Asking for each file from Lua took over a minute per
//! large folder; a Windows directory listing already carries both numbers.
//!
//! Links are not followed. Files from `LINK_BYTES` up are also asked for their hard links: a file counts once per
//! folder, and the part that is also linked from elsewhere is `shared`, because deleting the folder frees none of it.
use serde_json::{Value, json};
use std::collections::{HashMap, HashSet};
use std::path::{Path, PathBuf};
use std::sync::{Condvar, Mutex};
use std::time::{SystemTime, UNIX_EPOCH};

const THREADS: usize = 12;
const LINK_BYTES: u64 = 1024 * 1024;

#[derive(Clone, Copy, Default)]
struct Sum {
    bytes: u64,
    shared: u64,
    files: u64,
    latest: u64,
    /// Bytes of the files made or written since the asked time.
    recent: u64,
}

impl Sum {
    fn add(&mut self, other: Sum) {
        self.bytes += other.bytes;
        self.shared += other.shared;
        self.files += other.files;
        self.latest = self.latest.max(other.latest);
        self.recent += other.recent;
    }
    fn json(&self) -> Value {
        json!({"bytes": self.bytes, "shared": self.shared, "files": self.files, "latest": self.latest, "recent": self.recent})
    }
}

/// A file with more than one name.
struct Linked {
    id: (u32, u64),
    names: u32,
    bytes: u64,
    recent: bool,
    folder: PathBuf,
}

/// What one folder holds itself, without its subfolders.
struct Own {
    folder: PathBuf,
    sum: Sum,
    linked: Vec<Linked>,
    marked: bool,
    found: Vec<Value>,
    unreadable: bool,
}

/// Volume, file number and number of names, without asking for read access and without getting in anyone's way.
#[cfg(windows)]
fn links(file: &Path) -> Option<((u32, u64), u32)> {
    use std::os::windows::{fs::OpenOptionsExt, io::AsRawHandle};
    use windows_sys::Win32::Storage::FileSystem::{BY_HANDLE_FILE_INFORMATION, GetFileInformationByHandle};
    let file = std::fs::OpenOptions::new().access_mode(0).share_mode(7).open(file).ok()?;
    // SAFETY: the handle stays open during the call; the structure is plain data the call fills.
    unsafe {
        let mut info: BY_HANDLE_FILE_INFORMATION = std::mem::zeroed();
        (GetFileInformationByHandle(file.as_raw_handle(), &mut info) != 0).then(|| {
            ((info.dwVolumeSerialNumber, u64::from(info.nFileIndexHigh) << 32 | u64::from(info.nFileIndexLow)), info.nNumberOfLinks)
        })
    }
}
#[cfg(not(windows))]
fn links(_: &Path) -> Option<((u32, u64), u32)> { None }

fn seconds(time: std::io::Result<SystemTime>) -> u64 {
    time.ok().and_then(|time| time.duration_since(UNIX_EPOCH).ok()).map_or(0, |time| time.as_secs())
}

fn read(folder: PathBuf, marker: &str, find: &[&str], since: u64) -> (Own, Vec<PathBuf>) {
    let mut own = Own { sum: Sum::default(), linked: vec![], marked: false, found: vec![], unreadable: false, folder };
    let mut inside = vec![];
    let Ok(entries) = std::fs::read_dir(&own.folder) else { own.unreadable = true; return (own, inside) };
    for entry in entries {
        let Ok(entry) = entry else { own.unreadable = true; continue };
        let (Ok(kind), Ok(data)) = (entry.file_type(), entry.metadata()) else { own.unreadable = true; continue };
        if kind.is_symlink() { continue }
        if kind.is_dir() { inside.push(entry.path()); continue }
        let latest = seconds(data.modified());
        // A copy keeps the old write time, so its own creation counts too.
        let recent = latest.max(seconds(data.created())) >= since;
        let name = entry.file_name();
        let name = name.to_string_lossy();
        own.marked |= name == marker;
        if find.contains(&&*name) { own.found.push(json!({"path": entry.path().to_string_lossy(), "latest": latest})) }
        let linked = (data.len() >= LINK_BYTES).then(|| links(&entry.path())).flatten().filter(|(_, names)| *names > 1);
        let alone = if linked.is_some() { 0 } else { data.len() };
        own.sum.add(Sum { bytes: alone, shared: 0, files: 1, latest, recent: if recent { alone } else { 0 } });
        if let Some((id, names)) = linked { own.linked.push(Linked { id, names, bytes: data.len(), recent, folder: own.folder.clone() }) }
    }
    (own, inside)
}

fn walk(roots: &[PathBuf], marker: &str, find: &[&str], since: u64) -> Vec<Own> {
    // Folders to read, and how many are waiting or being read.
    let (queue, more) = (Mutex::new((roots.to_vec(), roots.len())), Condvar::new());
    std::thread::scope(|scope| {
        let workers: Vec<_> = (0..THREADS).map(|_| scope.spawn(|| {
            let mut done = vec![];
            loop {
                let mut state = queue.lock().unwrap();
                let folder = loop {
                    if let Some(folder) = state.0.pop() { break folder }
                    if state.1 == 0 { return done }
                    state = more.wait(state).unwrap();
                };
                drop(state);
                let (own, inside) = read(folder, marker, find, since);
                done.push(own);
                let mut state = queue.lock().unwrap();
                state.1 = state.1 + inside.len() - 1;
                state.0.extend(inside);
                drop(state);
                more.notify_all();
            }
        })).collect();
        workers.into_iter().flat_map(|worker| worker.join().unwrap()).collect()
    })
}

/// Adds every folder's own numbers to itself and each folder above it, up to and including `root`.
fn totals(root: &Path, own: &[&Own]) -> HashMap<PathBuf, Sum> {
    let mut out: HashMap<PathBuf, Sum> = HashMap::new();
    let mut add = |folder: &Path, sum: Sum| {
        for above in folder.ancestors() {
            out.entry(above.to_path_buf()).or_default().add(sum);
            if above == root { break }
        }
    };
    let mut names: HashMap<(u32, u64), u32> = HashMap::new();
    let mut linked: Vec<&Linked> = own.iter().flat_map(|one| &one.linked).collect();
    linked.iter().for_each(|one| *names.entry(one.id).or_default() += 1);
    own.iter().for_each(|one| add(&one.folder, one.sum));
    // The same file goes to the same folder every time.
    linked.sort_by(|a, b| a.folder.cmp(&b.folder));
    let mut seen = HashSet::new();
    for one in linked {
        if seen.insert(one.id) {
            let shared = if names[&one.id] < one.names { one.bytes } else { 0 };
            add(&one.folder, Sum { bytes: one.bytes, shared, recent: if one.recent { one.bytes } else { 0 }, ..Sum::default() });
        }
    }
    out
}

#[cfg(windows)]
fn step_aside() {
    use windows_sys::Win32::System::Threading::{BELOW_NORMAL_PRIORITY_CLASS, GetCurrentProcess, SetPriorityClass};
    // SAFETY: the pseudo handle of this process is always valid.
    unsafe { SetPriorityClass(GetCurrentProcess(), BELOW_NORMAL_PRIORITY_CLASS) };
}
#[cfg(not(windows))]
fn step_aside() {}

/// `paths`: the folders. `marker`: folders holding a file of this name are measured too. `find`: file names to report.
/// `since`: Unix seconds; `recent` counts what was made or written from then on.
/// `part_bytes`: direct subfolders from this size up are listed.
pub fn run(params: &Value) -> Result<Value, String> {
    let strings = |key: &str| -> Result<Vec<&str>, String> {
        params.get(key).and_then(Value::as_array).into_iter().flatten().map(|v| v.as_str().ok_or(format!("{key} must be strings"))).collect()
    };
    let roots: Vec<PathBuf> = strings("paths")?.into_iter().map(PathBuf::from).collect();
    let (find, marker) = (strings("find")?, params["marker"].as_str().unwrap_or(""));
    let least = params["part_bytes"].as_u64().unwrap_or(0);
    step_aside();
    let own = walk(&roots, marker, &find, params["since"].as_u64().unwrap_or(u64::MAX));
    let mut by_root: HashMap<&Path, Vec<&Own>> = HashMap::new();
    let known: HashSet<&Path> = roots.iter().map(PathBuf::as_path).collect();
    for one in &own {
        if let Some(root) = one.folder.ancestors().find(|above| known.contains(above)) { by_root.entry(root).or_default().push(one) }
    }
    let folders: Vec<Value> = roots.iter().map(|root| {
        let own = by_root.get(root.as_path()).map_or(&[][..], |v| v);
        let totals = totals(root, own);
        let row = |folder: &Path| {
            let mut row = totals.get(folder).copied().unwrap_or_default().json();
            row["path"] = json!(folder.to_string_lossy());
            row
        };
        let mut parts: Vec<&PathBuf> = totals.iter().filter(|(folder, sum)| folder.parent() == Some(root) && sum.bytes >= least).map(|(folder, _)| folder).collect();
        parts.sort();
        let mut marked: Vec<&PathBuf> = own.iter().filter(|one| one.marked).map(|one| &one.folder).collect();
        marked.sort();
        let mut out = row(root);
        out["parts"] = json!(parts.into_iter().map(|p| row(p)).collect::<Vec<_>>());
        out["marked"] = json!(marked.into_iter().map(|p| row(p)).collect::<Vec<_>>());
        out["found"] = json!(own.iter().flat_map(|one| &one.found).collect::<Vec<_>>());
        out["unreadable"] = json!(own.iter().filter(|one| one.unreadable).count());
        out
    }).collect();
    Ok(json!({"folders": folders}))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn sizes_roll_up_and_hard_links_count_once() {
        let base = std::env::temp_dir().join(format!("lua-host-folder-sizes-{}", std::process::id()));
        let (a, b) = (base.join("a"), base.join("b"));
        std::fs::create_dir_all(a.join("build/deps/deep")).unwrap();
        std::fs::create_dir_all(a.join("small")).unwrap();
        std::fs::create_dir_all(&b).unwrap();
        std::fs::write(a.join("top.txt"), [0; 10]).unwrap();
        std::fs::write(a.join("small/s.txt"), [0; 5]).unwrap();
        std::fs::write(a.join("build/mark.json"), [0; 100]).unwrap();
        std::fs::write(a.join("build/deps/deep/game.exe"), [0; 1000]).unwrap();
        let big = LINK_BYTES as usize;
        // Twice inside a: once. Also in b: shared.
        std::fs::write(a.join("build/inside.bin"), vec![0; big]).unwrap();
        std::fs::hard_link(a.join("build/inside.bin"), a.join("build/deps/inside.bin")).unwrap();
        std::fs::write(a.join("build/outside.bin"), vec![0; 2 * big]).unwrap();
        std::fs::hard_link(a.join("build/outside.bin"), b.join("outside.bin")).unwrap();
        let answer = run(&json!({"paths": [a, b, base.join("missing")], "marker": "mark.json", "find": ["game.exe"], "part_bytes": 100, "since": 1})).unwrap();
        let later = run(&json!({"paths": [a], "since": 4_000_000_000_u64})).unwrap();
        assert_eq!((&answer["folders"][0]["recent"], &later["folders"][0]["recent"]), (&answer["folders"][0]["bytes"], &json!(0)));
        let [a, b, missing] = answer["folders"].as_array().unwrap().as_slice() else { panic!() };
        assert_eq!((a["bytes"].as_u64(), a["shared"].as_u64(), a["files"].as_u64()), (Some(1115 + 3 * LINK_BYTES), Some(2 * LINK_BYTES), Some(7)));
        assert_eq!((a["parts"].as_array().unwrap().len(), &a["parts"][0]["bytes"]), (1, &json!(1100 + 3 * LINK_BYTES)));
        assert_eq!((a["marked"].as_array().unwrap().len(), &a["marked"][0]["bytes"]), (1, &json!(1100 + 3 * LINK_BYTES)));
        assert!(a["found"][0]["path"].as_str().unwrap().ends_with("game.exe") && a["latest"].as_u64().unwrap() > 1_700_000_000);
        assert_eq!((b["bytes"].as_u64(), b["shared"].as_u64()), (Some(2 * LINK_BYTES), Some(2 * LINK_BYTES)));
        assert_eq!((missing["bytes"].as_u64(), missing["unreadable"].as_u64()), (Some(0), Some(1)));
        std::fs::remove_dir_all(base).unwrap();
    }
}
