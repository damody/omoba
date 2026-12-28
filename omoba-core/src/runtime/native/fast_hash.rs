//! Hash maps for keys the game itself makes (entities, content names): nobody can choose them to
//! collide, so the keyed hash of the standard map only costs time. Order still means nothing.
use std::hash::{BuildHasherDefault, Hasher};

pub type FastMap<K, V> = std::collections::HashMap<K, V, BuildHasherDefault<FastHasher>>;

#[derive(Clone, Copy, Default)]
pub struct FastHasher(u64);

impl FastHasher {
    fn mix(&mut self, value: u64) {
        let wide = u128::from(self.0 ^ value ^ 0x51_7cc1_b727_220a_95) * u128::from(0x9e37_79b9_7f4a_7c15_u64);
        self.0 = (wide as u64) ^ ((wide >> 64) as u64);
    }
}

impl Hasher for FastHasher {
    fn finish(&self) -> u64 { self.0 }
    fn write(&mut self, bytes: &[u8]) {
        let mut chunks = bytes.chunks_exact(8);
        for chunk in &mut chunks { self.mix(u64::from_le_bytes(chunk.try_into().unwrap())); }
        let rest = chunks.remainder();
        let mut last = [0; 8];
        last[..rest.len()].copy_from_slice(rest);
        self.mix(u64::from_le_bytes(last) ^ ((bytes.len() as u64) << 56));
    }
    fn write_u8(&mut self, value: u8) { self.mix(u64::from(value)); }
    fn write_u32(&mut self, value: u32) { self.mix(u64::from(value)); }
    fn write_i32(&mut self, value: i32) { self.mix(u64::from(value as u32)); }
    fn write_u64(&mut self, value: u64) { self.mix(value); }
    fn write_usize(&mut self, value: usize) { self.mix(value as u64); }
}
