//! Copies a set of files in one call and reports each copy's SHA-256 and content marker. A match
//! stages its 194 script DLLs this way; one helper process per digest took most of the 17 seconds
//! between hero selection and the match.
use serde_json::{Value, json};
use sha2::{Digest, Sha256};
use std::sync::{Mutex, atomic::{AtomicUsize, Ordering}};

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

fn one(from: &str, to: &str, marker: &str) -> Result<Value, String> {
    let bytes = std::fs::read(from).map_err(|e| format!("cannot read {from}: {e}"))?;
    std::fs::write(to, &bytes).map_err(|e| format!("cannot write {to}: {e}"))?;
    // The digest is of the copy, not of what was meant to be written.
    let copy = std::fs::read(to).map_err(|e| format!("cannot read back {to}: {e}"))?;
    Ok(json!({"sha256": format!("{:x}", Sha256::digest(&copy)), "marker": marked(&copy, marker.as_bytes())}))
}

pub fn run(params: &Value) -> Result<Value, String> {
    let marker = super::required_str(params, "marker")?;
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
                    let result = one(from, to, marker);
                    done.lock().unwrap()[index] = Some(result);
                }
            });
        }
    });
    let files = done.into_inner().unwrap().into_iter().map(|it| it.unwrap_or_else(|| Err("not copied".into())))
        .collect::<Result<Vec<_>, _>>()?;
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
}
