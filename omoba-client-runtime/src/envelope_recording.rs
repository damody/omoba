//! 把送給渲染端的 `RendererIpcEnvelope` 錄成檔案（預設關閉）。
//!
//! 錄的是實際寫進渲染端連線的每一則訊息，順序與內容和渲染端收到的相同，可以拿來離線重播。
//! 檔案格式（小端序）：
//!
//! ```text
//! 檔頭   8 bytes  "OMENV001"
//! 每則   u64      開始錄製後經過的微秒
//!        u32      protobuf 位元組數 N
//!        N bytes  RendererIpcEnvelope
//! ```
//!
//! 程序被中止時最後一則可能不完整；讀取端遇到不完整的尾端就當作檔案結束。
//! 路徑裡的 `{player}` 會換成玩家編號：同機多個用戶端共用一個環境變數時各錄各的。
//! 渲染端重新連線時會再收到一份 `RuntimeReady` 與目前狀態，也照錄。

use std::{
    fs::File,
    io::{BufReader, BufWriter, Read, Write},
    path::{Path, PathBuf},
    sync::Mutex,
    time::{Duration, Instant},
};

use omoba_core::game_proto::RendererIpcEnvelope;
use prost::Message;

pub const MAGIC: &[u8; 8] = b"OMENV001";
const FLUSH_EVERY: Duration = Duration::from_secs(1);

pub struct EnvelopeRecorder {
    started: Instant,
    /// `None` 表示寫入失敗後已停止錄製；錄製問題不影響對局。
    out: Mutex<Option<Sink>>,
}

struct Sink {
    file: BufWriter<File>,
    flushed: Instant,
}

/// `{player}` → PLAYER_ID.
pub fn recording_path(path: &Path, player_id: u32) -> PathBuf {
    PathBuf::from(path.to_string_lossy().replace("{player}", &player_id.to_string()))
}

impl EnvelopeRecorder {
    /// 不覆寫既有的錄檔。
    pub fn create(path: &Path) -> std::io::Result<Self> {
        if let Some(parent) = path.parent().filter(|parent| !parent.as_os_str().is_empty()) {
            std::fs::create_dir_all(parent)?;
        }
        let mut file = BufWriter::with_capacity(1 << 20, File::options().write(true).create_new(true).open(path)?);
        file.write_all(MAGIC)?;
        let now = Instant::now();
        Ok(Self { started: now, out: Mutex::new(Some(Sink { file, flushed: now })) })
    }

    pub fn record(&self, envelope: &RendererIpcEnvelope) {
        self.record_bytes(&envelope.encode_to_vec());
    }

    pub(crate) fn record_bytes(&self, bytes: &[u8]) {
        let mut out = self.out.lock().unwrap_or_else(|poisoned| poisoned.into_inner());
        let Some(sink) = out.as_mut() else { return };
        let now = Instant::now();
        if let Err(error) = sink.write(now.duration_since(self.started), bytes, now) {
            log::warn!("envelope recording stopped: {error}");
            *out = None;
        }
    }
}

impl Sink {
    fn write(&mut self, at: Duration, bytes: &[u8], now: Instant) -> std::io::Result<()> {
        self.file.write_all(&(at.as_micros() as u64).to_le_bytes())?;
        self.file.write_all(&(bytes.len() as u32).to_le_bytes())?;
        self.file.write_all(bytes)?;
        if now.duration_since(self.flushed) >= FLUSH_EVERY {
            self.file.flush()?;
            self.flushed = now;
        }
        Ok(())
    }
}

/// 讀完整個錄檔：`(微秒, envelope)`。不完整的尾端視為結束，內容損壞是錯誤。
pub fn read_recording(path: &Path) -> std::io::Result<Vec<(u64, RendererIpcEnvelope)>> {
    let invalid = |message: &str| std::io::Error::new(std::io::ErrorKind::InvalidData, message.to_owned());
    let mut file = BufReader::new(File::open(path)?);
    let mut magic = [0; 8];
    file.read_exact(&mut magic)?;
    if &magic != MAGIC {
        return Err(invalid("not an envelope recording"));
    }
    let mut rows = Vec::new();
    loop {
        let mut head = [0; 12];
        if !read_full(&mut file, &mut head)? {
            return Ok(rows);
        }
        let at = u64::from_le_bytes(head[..8].try_into().expect("8 bytes"));
        let length = u32::from_le_bytes(head[8..].try_into().expect("4 bytes")) as usize;
        if length > crate::presentation_bridge::MAX_PRESENTATION_FRAME_BYTES {
            return Err(invalid("envelope longer than the presentation limit"));
        }
        let mut bytes = vec![0; length];
        if !read_full(&mut file, &mut bytes)? {
            return Ok(rows);
        }
        rows.push((at, RendererIpcEnvelope::decode(bytes.as_slice()).map_err(|_| invalid("invalid envelope protobuf"))?));
    }
}

fn read_full(reader: &mut impl Read, buffer: &mut [u8]) -> std::io::Result<bool> {
    match reader.read_exact(buffer) {
        Ok(()) => Ok(true),
        Err(error) if error.kind() == std::io::ErrorKind::UnexpectedEof => Ok(false),
        Err(error) => Err(error),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn every_player_of_one_machine_gets_its_own_file() {
        assert_eq!(recording_path(Path::new("a/duo-p{player}.omenv"), 2), Path::new("a/duo-p2.omenv"));
        assert_eq!(recording_path(Path::new("a/solo.omenv"), 2), Path::new("a/solo.omenv"));
    }

    #[test]
    fn recording_round_trips_and_tolerates_a_cut_tail() {
        let path = std::env::temp_dir().join(format!("omoba-envelopes-{}.omenv", std::process::id()));
        let _ = std::fs::remove_file(&path);
        let envelope = |sequence| RendererIpcEnvelope { magic: 1, protocol_version: 2, sequence, payload: None };
        {
            let recorder = EnvelopeRecorder::create(&path).unwrap();
            for sequence in 1..=3 {
                recorder.record(&envelope(sequence));
            }
        }
        assert!(EnvelopeRecorder::create(&path).is_err(), "an existing recording is never overwritten");
        let rows = read_recording(&path).unwrap();
        assert_eq!(rows.iter().map(|(_, row)| row.clone()).collect::<Vec<_>>(), (1..=3).map(envelope).collect::<Vec<_>>());
        assert!(rows.windows(2).all(|pair| pair[0].0 <= pair[1].0));
        let bytes = std::fs::read(&path).unwrap();
        std::fs::write(&path, &bytes[..bytes.len() - 1]).unwrap();
        assert_eq!(read_recording(&path).unwrap().len(), 2);
        std::fs::write(&path, b"NOTAFILE").unwrap();
        assert!(read_recording(&path).is_err());
        let _ = std::fs::remove_file(&path);
    }
}
