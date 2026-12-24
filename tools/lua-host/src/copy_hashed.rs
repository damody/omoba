//! Copies a set of files in one call and reports each copy's SHA-256 and content marker. A match
//! stages its 194 script DLLs this way; one helper process per digest took most of the 17 seconds
//! between hero selection and the match.
//!
//! With `store`, equal content is kept once: `<store>/<sha256>.<ext>`, and every match gets a hard link to it, so a
//! match costs no disk (it was about 350 MB each). A match folder can be deleted like before, also while another match
//! has the same DLL loaded. Never write into a staged DLL: it is the same file in every match.
use serde_json::{Value, json};
use sha2::{Digest, Sha256};
use std::path::{Path, PathBuf};
use std::sync::{Mutex, atomic::{AtomicUsize, Ordering}};
use std::time::Duration;

const THREADS: usize = 16;

/// The hex digits between `marker` and the next `;`, lower case, as run_artifacts.lua reads them.
fn marked(bytes: &[u8], marker: &[u8]) -> Option<String> {
    let first = *marker.first()?;
    let mut at = 0;
    while let Some(found) = bytes[at..].iter().position(|&byte| byte == first) {
        at += found;
        if let Some(rest) = bytes[at..].strip_prefix(marker) {
            let digits = rest.iter().take_while(|byte| byte.is_ascii_hexdigit()).count();
            if digits > 0 && rest.get(digits) == Some(&b';') {
                return Some(String::from_utf8_lossy(&rest[..digits]).to_ascii_lowercase());
            }
        }
        at += 1;
    }
    None
}

static SERIAL: AtomicUsize = AtomicUsize::new(0);
/// A stored file no match links to is removed this long after it was made.
const KEEP: Duration = Duration::from_secs(12 * 3600);

fn digest(bytes: &[u8]) -> String {
    format!("{:x}", Sha256::digest(bytes))
}

/// The stored file with this content, written when missing or damaged.
fn stored(store: &Path, from: &str, sha: &str, bytes: &[u8]) -> std::io::Result<PathBuf> {
    let extension = Path::new(from).extension().and_then(|it| it.to_str()).unwrap_or("bin");
    let file = store.join(format!("{sha}.{extension}"));
    if std::fs::read(&file).is_ok_and(|kept| digest(&kept) == sha) {
        return Ok(file);
    }
    // Under its own name first: another match may be storing the same content.
    let partial = store.join(format!("{sha}.{}-{}.partial", std::process::id(), SERIAL.fetch_add(1, Ordering::Relaxed)));
    let written = std::fs::write(&partial, bytes).and_then(|()| std::fs::rename(&partial, &file));
    if written.is_err() {
        let _ = std::fs::remove_file(&partial);
    }
    // Somebody else's copy that is already in use cannot be replaced; it will do if it is whole.
    if std::fs::read(&file).is_ok_and(|kept| digest(&kept) == sha) { Ok(file) } else { Err(written.err().unwrap_or_else(|| std::io::Error::other("stored file differs"))) }
}

fn one(from: &str, to: &str, marker: &str, store: Option<&Path>) -> Result<Value, String> {
    let bytes = std::fs::read(from).map_err(|e| format!("cannot read {from}: {e}"))?;
    // An older file may be a link to a stored one; writing into it would change every match that has it.
    if let Err(e) = std::fs::remove_file(to) {
        if e.kind() != std::io::ErrorKind::NotFound {
            return Err(format!("cannot replace {to}: {e}"));
        }
    }
    let sha = digest(&bytes);
    // Any trouble with the store (another volume, too many links) only costs the disk space.
    let linked = store.is_some_and(|store| stored(store, from, &sha, &bytes).and_then(|file| std::fs::hard_link(file, to)).is_ok());
    if !linked {
        std::fs::write(to, &bytes).map_err(|e| format!("cannot write {to}: {e}"))?;
        // The digest is of the copy, not of what was meant to be written.
        let copy = std::fs::read(to).map_err(|e| format!("cannot read back {to}: {e}"))?;
        return Ok(json!({"sha256": digest(&copy), "marker": marked(&copy, marker.as_bytes()), "linked": false}));
    }
    Ok(json!({"sha256": sha, "marker": marked(&bytes, marker.as_bytes()), "linked": true}))
}

#[cfg(windows)]
fn links(file: &Path) -> Option<u32> {
    use std::os::windows::io::AsRawHandle;
    use windows_sys::Win32::Storage::FileSystem::{BY_HANDLE_FILE_INFORMATION, GetFileInformationByHandle};
    let open = std::fs::File::open(file).ok()?;
    let mut info: BY_HANDLE_FILE_INFORMATION = unsafe { std::mem::zeroed() };
    (unsafe { GetFileInformationByHandle(open.as_raw_handle(), &mut info) } != 0).then_some(info.nNumberOfLinks)
}

#[cfg(not(windows))]
fn links(_: &Path) -> Option<u32> {
    None
}

/// Removes stored files (and abandoned partial ones) that no match links to any more.
fn prune(store: &Path, keep: Duration) {
    for entry in std::fs::read_dir(store).into_iter().flatten().flatten() {
        let old = entry.metadata().and_then(|it| it.modified()).is_ok_and(|at| at.elapsed().is_ok_and(|age| age >= keep));
        if old && links(&entry.path()) == Some(1) {
            let _ = std::fs::remove_file(entry.path());
        }
    }
}

pub fn run(params: &Value) -> Result<Value, String> {
    let marker = super::required_str(params, "marker")?;
    let store = params.get("store").and_then(Value::as_str).map(Path::new).filter(|store| std::fs::create_dir_all(store).is_ok());
    let files = params.get("files").and_then(Value::as_array).ok_or("missing files array")?;
    let files: Vec<(&str, &str)> = files.iter()
        .map(|file| Ok((super::required_str(file, "from")?, super::required_str(file, "to")?)))
        .collect::<Result<_, String>>()?;
    let (next, done) = (AtomicUsize::new(0), Mutex::new(vec![None; files.len()]));
    std::thread::scope(|scope| {
        for _ in 0..THREADS.min(files.len()) {
            scope.spawn(|| {
                loop {
                    let index = next.fetch_add(1, Ordering::Relaxed);
                    let Some((from, to)) = files.get(index) else { break };
                    let result = one(from, to, marker, store);
                    done.lock().unwrap()[index] = Some(result);
                }
            });
        }
    });
    let files = done.into_inner().unwrap().into_iter().map(|it| it.unwrap_or_else(|| Err("not copied".into())))
        .collect::<Result<Vec<_>, _>>()?;
    if let Some(store) = store {
        prune(store, KEEP);
    }
    Ok(json!({"files": files}))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn copies_keep_their_order_digest_and_marker() {
        let folder = std::env::temp_dir().join(format!("lua-host-copy-{}", std::process::id()));
        std::fs::create_dir_all(&folder).unwrap();
        let path = |name: String| folder.join(name).to_str().unwrap().to_owned();
        let files: Vec<Value> = (0..40).map(|index| {
            std::fs::write(path(format!("a{index}")), format!("MMARK=;MARK={index}AbZ MARK={index}aB;tail")).unwrap();
            json!({"from": path(format!("a{index}")), "to": path(format!("b{index}"))})
        }).collect();
        let answer = run(&json!({"files": files, "marker": "MARK="})).unwrap();
        for index in 0..40 {
            let text = std::fs::read(path(format!("b{index}"))).unwrap();
            assert_eq!(answer["files"][index]["sha256"], format!("{:x}", Sha256::digest(&text)));
            assert_eq!(answer["files"][index]["marker"], format!("{index}ab"));
        }
        assert!(run(&json!({"files": [{"from": path("none".into()), "to": path("x".into())}], "marker": "M"})).unwrap_err().contains("none"));
        assert_eq!(marked(b"nothing", b"MARK="), None);
        let _ = std::fs::remove_dir_all(folder);
    }

    #[cfg(windows)]
    #[test]
    fn equal_content_is_stored_once_and_stays_whole() {
        let folder = std::env::temp_dir().join(format!("lua-host-store-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&folder);
        std::fs::create_dir_all(&folder).unwrap();
        let (store, path) = (folder.join("store"), |name: &str| folder.join(name).to_str().unwrap().to_owned());
        std::fs::write(path("a.dll"), "MARK=1a;same").unwrap();
        std::fs::write(path("b.dll"), "MARK=2b;other").unwrap();
        let copy = |from: &str, to: &str| {
            let files = json!([{"from": path(from), "to": path(to)}]);
            run(&json!({"files": files, "marker": "MARK=", "store": store.to_str().unwrap()})).unwrap()["files"][0].clone()
        };
        let first = copy("a.dll", "m1.dll");
        assert_eq!((first["linked"].clone(), first["marker"].clone()), (json!(true), json!("1a")));
        assert_eq!(first["sha256"], digest(b"MARK=1a;same"));
        // Many at once share it too.
        std::thread::scope(|scope| for index in 2..10 { let copy = &copy; scope.spawn(move || copy("a.dll", &format!("m{index}.dll"))); });
        let kept = store.join(format!("{}.dll", digest(b"MARK=1a;same")));
        assert_eq!(links(&kept), Some(10));
        // Staging something else over a link leaves the others alone.
        copy("b.dll", "m1.dll");
        assert_eq!(std::fs::read(path("m1.dll")).unwrap(), b"MARK=2b;other");
        assert_eq!(std::fs::read(path("m2.dll")).unwrap(), b"MARK=1a;same");
        // A new build overwriting its own output does not reach the matches.
        std::fs::write(path("a.dll"), "MARK=3c;newer").unwrap();
        assert_eq!(std::fs::read(path("m2.dll")).unwrap(), b"MARK=1a;same");
        // A damaged stored file is made again.
        std::fs::write(&kept, "broken").unwrap();
        std::fs::write(path("a.dll"), "MARK=1a;same").unwrap();
        assert_eq!(copy("a.dll", "n.dll")["linked"], true);
        assert_eq!(std::fs::read(path("n.dll")).unwrap(), b"MARK=1a;same");
        // Only files without a match go.
        std::fs::remove_file(path("m1.dll")).unwrap();
        prune(&store, KEEP);
        assert_eq!(std::fs::read_dir(&store).unwrap().count(), 2);
        prune(&store, Duration::ZERO);
        assert_eq!(std::fs::read_dir(&store).unwrap().count(), 1);
        assert!(kept.is_file());
        let _ = std::fs::remove_dir_all(folder);
    }
}
