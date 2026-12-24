#![cfg(feature = "perfetto")]
//! 啟動腳本會直接停掉後端，來不及收尾：已經寫進檔案的部分要讀得開，少掉的不超過 SDK 的 256 KB 寫檔緩衝。

use rperfetto_sdk::protos::{Trace, TYPE_SLICE_BEGIN};
use rperfetto_sdk::prost::Message;

const SCOPES: usize = 40_000;

#[test]
fn a_file_cut_short_still_reads() {
    let folder = std::env::temp_dir().join(format!("om-trace-killed-{}", std::process::id()));
    std::env::set_var("OM_TRACE_DIR", &folder);
    let session = om_trace::session!("測試");
    for _ in 0..SCOPES {
        om_trace::scope!("範圍");
    }
    std::thread::sleep(std::time::Duration::from_millis(1500));
    let file = std::fs::read_dir(&folder).unwrap().map(|e| e.unwrap().path()).find(|p| p.extension().is_some_and(|e| e == "pftrace")).unwrap();
    let cut = std::fs::read(&file).unwrap();
    let seen = Trace::decode(&*cut).unwrap().packet.iter().filter_map(|p| p.track_event.as_ref()).filter(|e| e.r#type == Some(TYPE_SLICE_BEGIN)).count();
    drop(session);
    let whole = std::fs::read(&file).unwrap().len();
    assert!(seen > 0 && whole - cut.len() <= 256 * 1024 + 1024, "{seen} 個範圍，{} / {whole} 位元組", cut.len());
    std::fs::remove_dir_all(&folder).unwrap();
}
