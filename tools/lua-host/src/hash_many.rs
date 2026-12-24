//! SHA-256 of many files in one call, in the order given. One helper process per file took minutes for a few
//! thousand files.
use serde_json::{Value, json};
use sha2::{Digest, Sha256};
use std::sync::{Mutex, atomic::{AtomicUsize, Ordering}};

const THREADS: usize = 8;

fn one(file: &str) -> Result<String, String> {
    let failed = |e: std::io::Error| format!("cannot read {file}: {e}");
    let mut hash = Sha256::new();
    std::io::copy(&mut std::fs::File::open(file).map_err(failed)?, &mut hash).map_err(failed)?;
    Ok(format!("{:x}", hash.finalize()))
}

/// Any file that cannot be read fails the whole call, naming the first such file.
pub fn run(params: &Value) -> Result<Value, String> {
    let paths = params.get("paths").and_then(Value::as_array).ok_or("missing paths array")?;
    let paths: Vec<&str> = paths.iter().map(|path| path.as_str().ok_or("paths must be strings")).collect::<Result<_, _>>()?;
    let (next, done) = (AtomicUsize::new(0), Mutex::new(vec![Err(String::new()); paths.len()]));
    std::thread::scope(|scope| {
        for _ in 0..THREADS.min(paths.len()) {
            scope.spawn(|| {
                loop {
                    let index = next.fetch_add(1, Ordering::Relaxed);
                    let Some(path) = paths.get(index) else { break };
                    let result = one(path);
                    done.lock().unwrap()[index] = result;
                }
            });
        }
    });
    let files = done.into_inner().unwrap().into_iter().collect::<Result<Vec<_>, _>>()?;
    Ok(json!({"sha256": files}))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn digests_come_back_in_order_and_a_missing_file_is_named() {
        let folder = std::env::temp_dir().join(format!("lua-host-hash-many-{}", std::process::id()));
        std::fs::create_dir_all(&folder).unwrap();
        let files: Vec<String> = (0..40).map(|index| {
            let file = folder.join(format!("{index}.bin"));
            std::fs::write(&file, vec![index as u8; index * 1000]).unwrap();
            file.to_string_lossy().into_owned()
        }).collect();
        let answer = run(&json!({"paths": files})).unwrap();
        for index in 0..40 {
            assert_eq!(answer["sha256"][index], format!("{:x}", Sha256::digest(vec![index as u8; index * 1000])));
        }
        assert!(run(&json!({"paths": [files[0], "Z:/no/such/file"]})).unwrap_err().contains("Z:/no/such/file"));
        assert_eq!(run(&json!({"paths": []})).unwrap()["sha256"], json!([]));
        std::fs::remove_dir_all(folder).unwrap();
    }
}
