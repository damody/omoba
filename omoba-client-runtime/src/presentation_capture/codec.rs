use sha2::{Digest, Sha256};
use std::io::{self, Read, Write};

pub const BLOCK: usize = 1024 * 1024;
const MAGIC: [u8; 4] = *b"PCL1";
const HEADER: usize = 21;

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Receipt {
    pub raw_sha256: [u8; 32],
    pub stored_sha256: [u8; 32],
    pub raw_bytes: u64,
    pub stored_bytes: u64,
    pub blocks: u64,
    pub records: u64,
}

#[derive(Default)]
struct Totals {
    raw: Sha256,
    stored: Sha256,
    raw_bytes: u64,
    stored_bytes: u64,
    blocks: u64,
}

fn invalid(msg: &'static str) -> io::Error {
    io::Error::new(io::ErrorKind::InvalidData, msg)
}

impl Totals {
    fn add(&mut self, raw: &[u8], header: &[u8], stored: &[u8]) -> io::Result<()> {
        self.raw_bytes = self.raw_bytes.checked_add(raw.len() as u64).ok_or(invalid("raw total"))?;
        self.stored_bytes = self.stored_bytes.checked_add((header.len() + stored.len()) as u64)
            .ok_or(invalid("stored total"))?;
        self.blocks = self.blocks.checked_add(1).ok_or(invalid("block total"))?;
        self.raw.update(raw);
        self.stored.update(header);
        self.stored.update(stored);
        Ok(())
    }

    fn finish(self, records: u64) -> Receipt {
        Receipt {
            raw_sha256: self.raw.finalize().into(),
            stored_sha256: self.stored.finalize().into(),
            raw_bytes: self.raw_bytes, stored_bytes: self.stored_bytes,
            blocks: self.blocks, records,
        }
    }
}

fn block_record<'a>(seq: u64, raw: &'a [u8], compressed: &'a [u8]) -> ([u8; HEADER], &'a [u8]) {
    let (mode, stored): (u8, &[u8]) = if compressed.len() < raw.len() {
        (1, compressed)
    } else {
        (0, raw)
    };
    let mut header = [0; HEADER];
    header[..4].copy_from_slice(&MAGIC);
    header[4..12].copy_from_slice(&seq.to_le_bytes());
    header[12] = mode;
    header[13..17].copy_from_slice(&(raw.len() as u32).to_le_bytes());
    header[17..21].copy_from_slice(&(stored.len() as u32).to_le_bytes());
    (header, stored)
}

pub struct CaptureWriter<W> {
    sink: W,
    raw: Vec<u8>,
    totals: Totals,
    records: u64,
    failed: bool,
}

impl<W: Write> CaptureWriter<W> {
    pub fn new(sink: W) -> Self {
        Self { sink, raw: Vec::with_capacity(BLOCK), totals: Totals::default(), records: 0, failed: false }
    }

    pub fn record(&mut self, payload: &[u8]) -> io::Result<()> {
        if self.failed { return Err(invalid("prior capture write failed")); }
        self.failed = true;
        let len = u32::try_from(payload.len()).map_err(|_| invalid("frame size"))?;
        if len == 0 { return Err(invalid("empty capture frame")); }
        let records = self.records.checked_add(1).ok_or(invalid("record total"))?;
        self.append(&len.to_be_bytes())?;
        self.append(payload)?;
        self.records = records;
        self.failed = false;
        Ok(())
    }

    fn append(&mut self, mut bytes: &[u8]) -> io::Result<()> {
        while !bytes.is_empty() {
            let take = bytes.len().min(BLOCK - self.raw.len());
            self.raw.extend_from_slice(&bytes[..take]);
            bytes = &bytes[take..];
            if self.raw.len() == BLOCK { self.block()?; }
        }
        Ok(())
    }

    fn block(&mut self) -> io::Result<()> {
        let compressed = lz4_flex::block::compress(&self.raw);
        let (header, stored) = block_record(self.totals.blocks, &self.raw, &compressed);
        self.sink.write_all(&header)?;
        self.sink.write_all(stored)?;
        self.totals.add(&self.raw, &header, stored)?;
        self.raw.clear();
        Ok(())
    }

    pub fn finish(mut self) -> io::Result<(W, Receipt)> {
        if self.failed { return Err(invalid("prior capture write failed")); }
        if !self.raw.is_empty() { self.block()?; }
        self.sink.flush()?;
        Ok((self.sink, self.totals.finish(self.records)))
    }
}

#[derive(Default)]
struct Framing {
    prefix: [u8; 4],
    filled: usize,
    remaining: usize,
    records: u64,
}

impl Framing {
    fn advance(&mut self, mut bytes: &[u8]) -> io::Result<()> {
        while !bytes.is_empty() {
            if self.remaining == 0 {
                let take = bytes.len().min(4 - self.filled);
                self.prefix[self.filled..self.filled + take].copy_from_slice(&bytes[..take]);
                self.filled += take;
                bytes = &bytes[take..];
                if self.filled != 4 { break; }
                self.filled = 0;
                self.remaining = u32::from_be_bytes(self.prefix) as usize;
                if self.remaining == 0 { return Err(invalid("empty capture frame")); }
            }
            let take = bytes.len().min(self.remaining);
            bytes = &bytes[take..];
            self.remaining -= take;
            if self.remaining == 0 {
                self.records = self.records.checked_add(1).ok_or(invalid("record total"))?;
            }
        }
        Ok(())
    }
}

/// The sink is provisional until success. Use io::sink() for seal validation,
/// or a streaming consumer that publishes its results only after success.
pub fn verify_to(mut source: impl Read, mut sink: impl Write, expected: &Receipt) -> io::Result<()> {
    let mut totals = Totals::default();
    let mut framing = Framing::default();
    let mut stored = Vec::new();
    let mut raw = Vec::new();
    for seq in 0..expected.blocks {
        let mut header = [0; HEADER];
        source.read_exact(&mut header)?;
        if header[..4] != MAGIC || u64::from_le_bytes(header[4..12].try_into().unwrap()) != seq {
            return Err(invalid("capture block version or sequence"));
        }
        let size = u32::from_le_bytes(header[13..17].try_into().unwrap()) as usize;
        let len = u32::from_le_bytes(header[17..21].try_into().unwrap()) as usize;
        let valid_mode = match header[12] { 0 => len == size, 1 => len < size, _ => false };
        if size == 0 || size > BLOCK || len == 0 || !valid_mode {
            return Err(invalid("capture block lengths"));
        }
        stored.resize(len, 0);
        source.read_exact(&mut stored)?;
        let plain = if header[12] == 0 {
            &stored
        } else {
            raw.resize(size, 0);
            let decoded = lz4_flex::block::decompress_into(&stored, &mut raw)
                .map_err(|_| invalid("capture LZ4 block"))?;
            if decoded != size { return Err(invalid("capture decoded length")); }
            &raw
        };
        framing.advance(plain)?;
        totals.add(plain, &header, &stored)?;
        if totals.raw_bytes > expected.raw_bytes || totals.stored_bytes > expected.stored_bytes
            || framing.records > expected.records
        {
            return Err(invalid("capture totals exceed receipt"));
        }
        sink.write_all(plain)?;
    }
    if source.take(1).read(&mut [0; 1])? != 0 || framing.filled != 0 || framing.remaining != 0
        || totals.finish(framing.records) != *expected
    {
        return Err(invalid("capture tail or receipt mismatch"));
    }
    sink.flush()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn split_prefix_and_payload_and_raw_fallback() {
        let mut seed = 0x173628abu32;
        let random: Vec<_> = (0..BLOCK - 6).map(|_| {
            seed ^= seed << 13;
            seed ^= seed >> 17;
            seed ^= seed << 5;
            seed as u8
        }).collect();
        let long = vec![7; BLOCK + 88];
        let mut writer = CaptureWriter::new(Vec::new());
        writer.record(&random).unwrap();
        writer.record(&long).unwrap();
        let (packed, receipt) = writer.finish().unwrap();
        assert_eq!((receipt.blocks, receipt.records), (3, 2));
        assert_eq!(packed[12], 0);
        assert_eq!(packed[HEADER + BLOCK + 12], 1);
        let mut old = Vec::new();
        for row in [&random, &long] {
            old.extend_from_slice(&(row.len() as u32).to_be_bytes());
            old.extend_from_slice(row);
        }
        let mut restored = Vec::new();
        verify_to(packed.as_slice(), &mut restored, &receipt).unwrap();
        assert_eq!(restored, old);
        assert_eq!(receipt.raw_sha256, <[u8; 32]>::from(Sha256::digest(&old)));
        assert_eq!(receipt.stored_sha256, <[u8; 32]>::from(Sha256::digest(&packed)));

        for at in [0, HEADER - 1, HEADER + BLOCK, packed.len() - 1] {
            assert!(verify_to(&packed[..at], io::sink(), &receipt).is_err());
        }
        let mut altered = packed.clone();
        altered[HEADER + BLOCK + 4] = 0; // duplicate sequence
        assert!(verify_to(altered.as_slice(), io::sink(), &receipt).is_err());
        let mut altered = packed.clone();
        altered[HEADER + 4] ^= 1; // valid frame structure, changed payload byte
        assert!(verify_to(altered.as_slice(), io::sink(), &receipt).is_err());
        let mut altered = packed.clone();
        altered[13..17].copy_from_slice(&((BLOCK + 1) as u32).to_le_bytes());
        assert!(verify_to(altered.as_slice(), io::sink(), &receipt).is_err());
        let mut extra = packed.clone();
        extra.push(0);
        assert!(verify_to(extra.as_slice(), io::sink(), &receipt).is_err());
        let mut bad = receipt.clone();
        bad.records += 1;
        assert!(verify_to(packed.as_slice(), io::sink(), &bad).is_err());
    }

    struct Failing { bytes: usize, flush: bool }

    impl Write for Failing {
        fn write(&mut self, bytes: &[u8]) -> io::Result<usize> {
            if self.bytes == 0 { return Err(io::Error::other("injected write")); }
            let n = self.bytes.min(bytes.len());
            self.bytes -= n;
            Ok(n)
        }

        fn flush(&mut self) -> io::Result<()> {
            if self.flush { Err(io::Error::other("injected flush")) } else { Ok(()) }
        }
    }

    #[test]
    fn write_and_flush_errors_never_return_receipt() {
        let mut writer = CaptureWriter::new(Failing { bytes: HEADER + 1, flush: false });
        writer.record(b"tail").unwrap();
        assert!(writer.finish().is_err());
        let mut writer = CaptureWriter::new(Failing { bytes: HEADER + 1, flush: false });
        assert!(writer.record(&vec![1; BLOCK]).is_err());
        assert!(writer.record(b"retry").is_err());
        assert!(writer.finish().is_err());
        let mut writer = CaptureWriter::new(Failing { bytes: 1024, flush: true });
        writer.record(b"flush").unwrap();
        assert!(writer.finish().is_err());
        let mut writer = CaptureWriter::new(Vec::new());
        assert!(writer.record(&[]).is_err());
        assert!(writer.finish().is_err());
    }

    #[test]
    fn empty_capture_is_distinct_from_unfinished_stream() {
        let (packed, receipt) = CaptureWriter::new(Vec::new()).finish().unwrap();
        assert!(packed.is_empty());
        verify_to(packed.as_slice(), io::sink(), &receipt).unwrap();

        // Construct a structurally complete block with incomplete legacy framing.
        let mut writer = CaptureWriter::new(Vec::new());
        writer.append(&[0, 0, 0, 4, 7]).unwrap();
        let (packed, receipt) = writer.finish().unwrap();
        assert!(verify_to(packed.as_slice(), io::sink(), &receipt).is_err());
    }
}
