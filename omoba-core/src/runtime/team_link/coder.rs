//! Adaptive binary arithmetic coding (a range coder in the manner of LZMA's), written once for both
//! directions: a function generic over [`Coder`] hands every value over and gets back the value both
//! ends know from then on. The sender passes what it means; the receiver passes anything.

/// How likely the next bit here is a zero, in 1/65536, as a fast and a slow learner see it.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Bit { fast: u16, slow: u16 }

impl Default for Bit { fn default() -> Self { Self { fast: 1 << 15, slow: 1 << 15 } } }

impl Bit {
    /// Expected to be a zero nearly always.
    pub const RARE: Self = Self { fast: 65_000, slow: 65_000 };

    /// Of 1/4096, never certain.
    fn zero(self) -> u32 { (((u32::from(self.fast) + u32::from(self.slow)) >> 5).max(1)).min(4095) }

    fn learn(&mut self, bit: bool) {
        for (value, rate) in [(&mut self.fast, 4), (&mut self.slow, 7)] {
            if bit { *value -= *value >> rate; } else { *value += (u16::MAX - *value) >> rate; }
        }
    }
}

/// Every [`Bit`] in it, in a fixed order.
pub trait Bits {
    fn bits(&mut self, each: &mut dyn FnMut(&mut Bit));
}

impl Bits for Bit { fn bits(&mut self, each: &mut dyn FnMut(&mut Bit)) { each(self); } }
impl<T: Bits, const N: usize> Bits for [T; N] { fn bits(&mut self, each: &mut dyn FnMut(&mut Bit)) { for part in self { part.bits(each); } } }
impl<T: Bits> Bits for Vec<T> { fn bits(&mut self, each: &mut dyn FnMut(&mut Bit)) { for part in self { part.bits(each); } } }
impl Bits for Count { fn bits(&mut self, each: &mut dyn FnMut(&mut Bit)) { self.size.bits(each); self.high.bits(each); } }
impl Bits for Number { fn bits(&mut self, each: &mut dyn FnMut(&mut Bit)) { self.size.bits(each); self.negative.bits(each); } }
impl Bits for Bytes { fn bits(&mut self, each: &mut dyn FnMut(&mut Bit)) { self.size.bits(each); self.byte.bits(each); } }

pub trait Coder {
    fn bit(&mut self, context: &mut Bit, value: bool) -> bool;
    /// `bits` bits without any expectation.
    fn plain(&mut self, bits: u32, value: u64) -> u64;
    /// Whether this is the receiver, whose arguments mean nothing.
    const READS: bool;
    /// Whether the bytes ended long ago.
    fn over(&self) -> bool { false }

    /// What was learned so far, against what it was at the start.
    fn learned(&mut self, fresh: &mut dyn Bits, now: &mut dyn Bits) {
        let mut start = Vec::new();
        fresh.bits(&mut |bit| start.push(*bit));
        let mut start = start.into_iter();
        let (mut changed, mut last) = ([Bit::default(); 2], 0);
        now.bits(&mut |bit| {
            let from = start.next().expect("as many as at the start");
            let used = self.bit(&mut changed[last], *bit != from);
            last = usize::from(used);
            *bit = if used { Bit { fast: self.plain(16, bit.fast.into()) as u16, slow: self.plain(16, bit.slow.into()) as u16 } } else { from };
        });
    }

    fn tree<const N: usize>(&mut self, contexts: &mut [Bit; N], bits: u32, value: u32) -> u32 {
        debug_assert!(1usize << bits <= N);
        let mut node = 1usize;
        for at in (0..bits).rev() { node = node * 2 + usize::from(self.bit(&mut contexts[node], value >> at & 1 == 1)); }
        (node - (1 << bits)) as u32
    }

    fn count(&mut self, context: &mut Count, value: u64) -> u64 {
        // How many bits it takes, then the bits after the leading one; the first two are learned.
        let size = 64 - value.leading_zeros();
        let size = self.tree(&mut context.size, 7, size);
        if size < 2 { return u64::from(size); }
        let mut out = 1u64;
        for at in (0..size - 1).rev() {
            let bit = value >> at & 1 == 1;
            let deep = size - 1 - at;
            out = out << 1 | if deep <= 3 { u64::from(self.bit(&mut context.high[size as usize & 63][(1usize << (deep - 1)) + (out as usize & ((1 << (deep - 1)) - 1))], bit)) } else { self.plain(1, u64::from(bit)) };
        }
        out
    }

    fn number(&mut self, context: &mut Number, value: i64) -> i64 {
        let size = self.count(&mut context.size, value.unsigned_abs());
        if size == 0 { return 0; }
        if self.bit(&mut context.negative, value < 0) { (size as i64).wrapping_neg() } else { size as i64 }
    }

    fn bytes(&mut self, contexts: &mut Bytes, value: &[u8]) -> Vec<u8> {
        let size = self.count(&mut contexts.size, value.len() as u64) as usize;
        let mut last = 0u8;
        (0..size).map(|at| { last = self.tree(&mut contexts.byte[usize::from(last >> 5)], 8, value.get(at).copied().unwrap_or_default().into()) as u8; last }).collect()
    }
}

#[derive(Clone, Debug)]
pub struct Count { size: [Bit; 128], high: Vec<[Bit; 8]> }
impl Default for Count { fn default() -> Self { Self { size: [Bit::default(); 128], high: vec![[Bit::default(); 8]; 64] } } }

#[derive(Clone, Debug, Default)]
pub struct Number { size: Count, negative: Bit }

#[derive(Clone, Debug)]
pub struct Bytes { size: Count, byte: Vec<[Bit; 256]> }
impl Default for Bytes { fn default() -> Self { Self { size: Count::default(), byte: vec![[Bit::default(); 256]; 8] } } }

pub struct Writer { low: u64, range: u32, cache: u8, held: u64, out: Vec<u8> }

impl Default for Writer { fn default() -> Self { Self { low: 0, range: u32::MAX, cache: 0, held: 0, out: Vec::new() } } }

impl Writer {
    fn shift(&mut self) {
        if self.low < 0xff00_0000 || self.low > 0xffff_ffff {
            let carry = (self.low >> 32) as u8;
            if self.held > 0 {
                self.out.push(self.cache.wrapping_add(carry));
                for _ in 1..self.held { self.out.push(0xffu8.wrapping_add(carry)); }
            }
            self.held = 0;
            self.cache = (self.low >> 24) as u8;
        }
        self.held += 1;
        self.low = (self.low & 0x00ff_ffff) << 8;
    }

    /// About how many bytes it all takes so far.
    pub fn size(&self) -> usize { self.out.len() + self.held as usize + 4 }

    pub fn finish(mut self) -> Vec<u8> {
        for _ in 0..5 { self.shift(); }
        // The first byte is always zero, the reader reads zeros past the end.
        while self.out.last() == Some(&0) { self.out.pop(); }
        self.out
    }
}

impl Coder for Writer {
    const READS: bool = false;

    fn bit(&mut self, context: &mut Bit, value: bool) -> bool {
        let split = (self.range >> 12) * context.zero();
        if value { self.low += u64::from(split); self.range -= split; } else { self.range = split; }
        while self.range < 1 << 24 { self.range <<= 8; self.shift(); }
        context.learn(value);
        value
    }

    fn plain(&mut self, bits: u32, value: u64) -> u64 {
        for at in (0..bits).rev() {
            self.range >>= 1;
            if value >> at & 1 == 1 { self.low += u64::from(self.range); }
            while self.range < 1 << 24 { self.range <<= 8; self.shift(); }
        }
        value
    }
}

/// Both ends say nothing: all goes on as expected, and nothing is learned from it.
pub struct Silent;

impl Coder for Silent {
    const READS: bool = true;
    fn bit(&mut self, _: &mut Bit, _: bool) -> bool { false }
    fn plain(&mut self, _: u32, _: u64) -> u64 { 0 }
}

pub struct Reader<'a> { code: u32, range: u32, rest: &'a [u8], past: u32 }

impl<'a> Reader<'a> {
    pub fn new(bytes: &'a [u8]) -> Self {
        let mut reader = Self { code: 0, range: u32::MAX, rest: bytes, past: 0 };
        for _ in 0..4 { reader.code = reader.code << 8 | u32::from(reader.next()); }
        reader
    }

    fn next(&mut self) -> u8 {
        let Some((first, rest)) = self.rest.split_first() else { self.past += 1; return 0 };
        self.rest = rest;
        *first
    }

    /// Read far past the end: these bytes never came from a [`Writer`].
    pub fn exhausted(&self) -> bool { self.past > 64 }
}

impl Coder for Reader<'_> {
    const READS: bool = true;
    fn over(&self) -> bool { self.exhausted() }

    fn bit(&mut self, context: &mut Bit, _: bool) -> bool {
        let split = (self.range >> 12) * context.zero();
        let value = self.code >= split;
        if value { self.code -= split; self.range -= split; } else { self.range = split; }
        while self.range < 1 << 24 { self.range <<= 8; self.code = self.code << 8 | u32::from(self.next()); }
        context.learn(value);
        value
    }

    fn plain(&mut self, bits: u32, _: u64) -> u64 {
        let mut out = 0;
        for _ in 0..bits {
            self.range >>= 1;
            let value = self.code >= self.range;
            if value { self.code -= self.range; }
            out = out << 1 | u64::from(value);
            while self.range < 1 << 24 { self.range <<= 8; self.code = self.code << 8 | u32::from(self.next()); }
        }
        out
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[derive(Default)]
    struct Contexts { flag: Bit, count: Count, number: Number, bytes: Bytes, tree: [Bit; 16] }

    fn walk<C: Coder>(coder: &mut C, contexts: &mut Contexts, values: &[(bool, u64, i64, Vec<u8>, u32, u64)], many: usize) -> Vec<(bool, u64, i64, Vec<u8>, u32, u64)> {
        (0..many).map(|at| {
            let value = values.get(at).cloned().unwrap_or_default();
            (coder.bit(&mut contexts.flag, value.0), coder.count(&mut contexts.count, value.1), coder.number(&mut contexts.number, value.2),
                coder.bytes(&mut contexts.bytes, &value.3), coder.tree(&mut contexts.tree, 4, value.4), coder.plain(9, value.5))
        }).collect()
    }

    #[test]
    fn the_receiver_gets_what_the_sender_meant() {
        let mut seed = 7u64;
        let mut next = || { seed ^= seed << 13; seed ^= seed >> 7; seed ^= seed << 17; seed };
        for round in 0..200 {
            let mut values: Vec<_> = (0..round).map(|_| {
                let (a, b, c) = (next(), next(), next());
                (a % 17 == 0, b >> (a % 64), (c as i64) >> (b % 64), (0..c % 9).map(|_| next() as u8).collect::<Vec<u8>>(), (a % 16) as u32, b % 512)
            }).collect();
            if round % 3 == 0 { values.push((true, u64::MAX, i64::MIN + 1, vec![255; 40], 15, 511)); values.push((false, 0, i64::MAX, vec![0; 40], 0, 0)); }
            let mut writer = Writer::default();
            walk(&mut writer, &mut Contexts::default(), &values, values.len());
            let bytes = writer.finish();
            let mut reader = Reader::new(&bytes);
            assert_eq!(walk(&mut reader, &mut Contexts::default(), &[], values.len()), values, "round {round}");
            assert!(!reader.exhausted());
        }
    }

    #[test]
    fn what_is_expected_costs_next_to_nothing() {
        let mut writer = Writer::default();
        let mut flag = Bit::default();
        for _ in 0..80_000 { writer.bit(&mut flag, false); }
        assert!(writer.finish().len() < 40);
    }
}
