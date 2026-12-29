//! Which processors heavy work may use. Cores under one L3 cache (a die) exchange data fastest, so a
//! die is never divided: heavy work shares the first dies, and every other die is kept for one match or
//! timing process (`omb/src/state/core_cluster.rs` and `omfre/crates/om-ecs/src/die.rs` choose from
//! the last die).

/// Logical processors of one processor group.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Processors { pub group: u16, pub mask: usize }

/// The first three eighths of the dies, rounded down, at least one; one entry per processor group.
/// None: fewer than two dies, nothing to divide by.
pub fn heavy_part(dies: &[Processors]) -> Option<Vec<Processors>> {
    let mut dies: Vec<Processors> = dies.iter().copied().filter(|die| die.mask != 0).collect();
    dies.sort_by_key(|die| (die.group, die.mask.trailing_zeros()));
    dies.dedup();
    dies.truncate(match dies.len() { 0 | 1 => 0, count => (count * 3 / 8).max(1) });
    let mut part: Vec<Processors> = Vec::new();
    for die in dies {
        match part.last_mut() {
            Some(last) if last.group == die.group => last.mask |= die.mask,
            _ => part.push(die),
        }
    }
    (!part.is_empty()).then_some(part)
}

/// The L3 caches in what `GetLogicalProcessorInformationEx(RelationCache)` wrote. A cache that spans
/// processor groups gives one entry per group. Offsets from winnt.h: relationship 0, size 4, level 8,
/// GroupCount 38 (0 before Windows 11, meaning 1), then 16 bytes per GROUP_AFFINITY.
fn l3_caches(records: &[u8]) -> Option<Vec<Processors>> {
    let mut caches = Vec::new();
    let mut rest = records;
    while !rest.is_empty() {
        let size = u32::from_ne_bytes(rest.get(4..8)?.try_into().ok()?) as usize;
        let record = rest.get(..size).filter(|_| size >= 8)?;
        rest = &rest[size..];
        if *record.get(8)? != 3 { continue; }
        let groups = u16::from_ne_bytes(record.get(38..40)?.try_into().ok()?).max(1) as usize;
        for at in (0..groups).map(|index| 40 + index * 16) {
            let mask = u64::from_ne_bytes(record.get(at..at + 8)?.try_into().ok()?) as usize;
            caches.push(Processors { group: u16::from_ne_bytes(record.get(at + 8..at + 10)?.try_into().ok()?), mask });
        }
    }
    Some(caches)
}

/// The part of this machine for heavy work.
#[cfg(all(windows, target_pointer_width = "64"))]
pub fn of_this_machine() -> Option<Vec<Processors>> {
    use windows_sys::Win32::System::SystemInformation::{GetLogicalProcessorInformationEx, RelationCache};
    let mut size = 0u32;
    // SAFETY: the first call only asks for the size, the second writes at most that much into an
    // aligned buffer of at least that size.
    let buffer = unsafe {
        GetLogicalProcessorInformationEx(RelationCache, std::ptr::null_mut(), &mut size);
        let mut buffer = vec![0u64; (size as usize).div_ceil(8)];
        if size == 0 || GetLogicalProcessorInformationEx(RelationCache, buffer.as_mut_ptr().cast(), &mut size) == 0 { return None; }
        buffer
    };
    let bytes: Vec<u8> = buffer.iter().flat_map(|word| word.to_ne_bytes()).take(size as usize).collect();
    heavy_part(&l3_caches(&bytes)?)
}
#[cfg(not(all(windows, target_pointer_width = "64")))]
pub fn of_this_machine() -> Option<Vec<Processors>> { None }

#[cfg(test)]
mod tests {
    use super::*;

    fn at(group: u16, mask: usize) -> Processors { Processors { group, mask } }
    /// `count` dies of 16 processors, four per group.
    fn dies(count: usize) -> Vec<Processors> { (0..count).map(|die| at((die / 4) as u16, 0xffff << (die % 4 * 16))).collect() }

    #[test]
    fn heavy_work_gets_the_first_three_eighths_of_the_dies() {
        assert_eq!(heavy_part(&dies(8)), Some(vec![at(0, 0xffff_ffff_ffff)]), "the build machine: dies 0 to 2");
        assert_eq!(heavy_part(&dies(4)), Some(vec![at(0, 0xffff)]));
        assert_eq!(heavy_part(&dies(6)), Some(vec![at(0, 0xffff_ffff)]));
    }

    #[test]
    fn two_or_three_dies_give_the_first() {
        assert_eq!((heavy_part(&dies(2)), heavy_part(&dies(3))), (Some(vec![at(0, 0xffff)]), Some(vec![at(0, 0xffff)])));
    }

    #[test]
    fn an_odd_number_is_rounded_down() {
        assert_eq!((heavy_part(&dies(5)), heavy_part(&dies(7))), (Some(vec![at(0, 0xffff)]), Some(vec![at(0, 0xffff_ffff)])));
    }

    #[test]
    fn the_part_may_span_groups() {
        assert_eq!(heavy_part(&dies(16)), Some(vec![at(0, usize::MAX), at(1, 0xffff_ffff)]));
    }

    #[test]
    fn one_die_or_none_is_not_divided() {
        assert_eq!((heavy_part(&dies(1)), heavy_part(&[]), heavy_part(&[at(0, 0), at(0, 0xff)])), (None, None, None));
    }

    #[test]
    fn the_order_of_the_report_does_not_matter() {
        let mut reversed = dies(8);
        reversed.reverse();
        assert_eq!(heavy_part(&reversed), heavy_part(&dies(8)));
    }

    #[test]
    fn only_l3_records_are_read_with_every_group_they_name() {
        let record = |level: u8, count: u16, masks: &[(u64, u16)]| {
            let mut bytes = vec![0u8; 40];
            bytes[4..8].copy_from_slice(&(40 + masks.len() as u32 * 16).to_ne_bytes());
            bytes[8] = level;
            bytes[38..40].copy_from_slice(&count.to_ne_bytes());
            for (mask, group) in masks {
                bytes.extend(mask.to_ne_bytes());
                bytes.extend(group.to_ne_bytes());
                bytes.extend([0; 6]);
            }
            bytes
        };
        let all = [record(2, 1, &[(3, 0)]), record(3, 0, &[(0xff, 0)]), record(3, 2, &[(0xf0, 0), (0xf, 1)])].concat();
        assert_eq!(l3_caches(&all), Some(vec![at(0, 0xff), at(0, 0xf0), at(1, 0xf)]));
        assert_eq!(l3_caches(&all[..all.len() - 1]), None, "a cut record is not guessed at");
    }
}
