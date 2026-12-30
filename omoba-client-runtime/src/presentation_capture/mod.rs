use std::{
    fs::{self, File, OpenOptions},
    io::{self, Write},
    path::{Path, PathBuf},
};

mod codec;
use codec::{verify_to, CaptureWriter};

const RAW: &str = "presentation.capture";
const STORED: &str = "presentation.capture.pcl1";
const RECEIPT: &str = "presentation.capture.pcl1.receipt";
const PENDING: &str = "presentation.capture.pcl1.receipt.pending";

pub(super) enum PresentationCapture {
    Raw(File),
    Packed { path: PathBuf, writer: CaptureWriter<File> },
}

impl PresentationCapture {
    pub(super) fn open(root: &Path, packed: bool) -> io::Result<Self> {
        if !packed {
            return OpenOptions::new().create(true).append(true).open(root.join(RAW))
                .map(Self::Raw);
        }
        for name in [RAW, RECEIPT, PENDING] {
            if root.join(name).try_exists()? {
                return Err(io::Error::new(io::ErrorKind::AlreadyExists, "presentation capture path is in use"));
            }
        }
        let path = root.join(STORED);
        let file = OpenOptions::new().write(true).create_new(true).open(&path)?;
        Ok(Self::Packed { path, writer: CaptureWriter::new(file) })
    }

    pub(super) fn record(&mut self, bytes: &[u8]) -> io::Result<()> {
        match self {
            Self::Raw(file) => {
                file.write_all(&(bytes.len() as u32).to_be_bytes())?;
                file.write_all(bytes)
            }
            Self::Packed { writer, .. } => writer.record(bytes),
        }
    }

    pub(super) fn finish(self, seal: bool) -> io::Result<()> {
        let (path, writer) = match self {
            Self::Raw(mut file) => return file.flush(),
            Self::Packed { path, writer } => (path, writer),
        };
        let (file, receipt) = writer.finish()?;
        file.sync_all()?;
        drop(file);
        // Preserve the readable tail on a controlled stop, without a success receipt.
        if !seal { return Ok(()); }
        verify_to(File::open(&path)?, io::sink(), &receipt)?;
        let pending = path.with_file_name(PENDING);
        let mut file = OpenOptions::new().write(true).create_new(true).open(&pending)?;
        let hex = |bytes: &[u8]| bytes.iter().map(|b| format!("{b:02x}")).collect::<String>();
        writeln!(
            file,
            "format=PCL1\nfile={STORED}\nraw_bytes={}\nstored_bytes={}\nblocks={}\nrecords={}\nraw_sha256={}\nstored_sha256={}",
            receipt.raw_bytes, receipt.stored_bytes, receipt.blocks, receipt.records,
            hex(&receipt.raw_sha256), hex(&receipt.stored_sha256)
        )?;
        file.sync_all()?;
        drop(file);
        fs::rename(pending, path.with_file_name(RECEIPT))
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::{sync::mpsc, time::{SystemTime, UNIX_EPOCH}};

    fn directory(label: &str) -> PathBuf {
        let time = SystemTime::now().duration_since(UNIX_EPOCH).unwrap().as_nanos();
        let root = std::env::temp_dir().join(format!("pcl1-{}-{time}-{label}", std::process::id()));
        fs::create_dir(&root).unwrap();
        root
    }

    #[test]
    fn existing_raw_append_is_unchanged() {
        let root = directory("raw");
        let mut capture = PresentationCapture::open(&root, false).unwrap();
        capture.record(b"abc").unwrap();
        capture.finish(true).unwrap();
        let mut capture = PresentationCapture::open(&root, false).unwrap();
        capture.record(b"de").unwrap();
        capture.finish(true).unwrap();
        assert_eq!(fs::read(root.join(RAW)).unwrap(), b"\0\0\0\x03abc\0\0\0\x02de");
        assert!(!root.join(RECEIPT).exists());
        assert!(PresentationCapture::open(&root, true).is_err());
    }

    #[test]
    fn drained_records_seal_and_interrupted_capture_does_not() {
        let root = directory("drain");
        let mut capture = PresentationCapture::open(&root, true).unwrap();
        let (tx, rx) = mpsc::channel::<Vec<u8>>();
        let worker = std::thread::spawn(move || {
            for record in rx { capture.record(&record)?; }
            capture.finish(true)
        });
        tx.send(b"one".to_vec()).unwrap();
        tx.send(vec![9; codec::BLOCK + 4]).unwrap();
        assert!(!root.join(RECEIPT).exists());
        drop(tx);
        worker.join().unwrap().unwrap();
        let receipt = fs::read_to_string(root.join(RECEIPT)).unwrap();
        assert!(receipt.contains("\nblocks=2\nrecords=2\n"));
        assert!(PresentationCapture::open(&root, true).is_err());

        let root = directory("interrupted");
        let mut capture = PresentationCapture::open(&root, true).unwrap();
        capture.record(b"before interruption").unwrap();
        capture.finish(false).unwrap();
        assert!(!root.join(RECEIPT).exists());
        assert!(PresentationCapture::open(&root, true).is_err());
    }

    #[test]
    fn receipt_stage_failure_does_not_publish() {
        let root = directory("receipt-failure");
        let mut capture = PresentationCapture::open(&root, true).unwrap();
        capture.record(b"payload").unwrap();
        fs::create_dir(root.join(PENDING)).unwrap();
        assert!(capture.finish(true).is_err());
        assert!(!root.join(RECEIPT).exists());
    }
}
