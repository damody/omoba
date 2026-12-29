//! One process on the cores of one L3 cache. A match's tick is many short parallel sections over the
//! same units; on a processor made of several dies, workers spread over them spend more time fetching
//! each other's cache lines than computing (2,100 units: 7.0 ms a tick spread, 4.3 ms together,
//! measured 2026-12-29). Scheduling only: which core runs what is never part of the simulation.
//!
//! Every thread of the process stays on the die, a limit the system keeps ([`of_process`]); the
//! threads that compute take one logical processor of every core ([`CoreDie::join`]), and there are
//! at most [`MAX_CORES`] of them. All others (network, encoding, records, validation) take the second
//! logical processors, where the cores have one: on the first they would push a computing thread aside
//! in the middle of a tick.
//!
//! A die belongs to one process at a time, second logical processors included; the frontend claims its
//! own under the same name. `OMOBA_CORE_DIE=<n>` names the die (from 0, by processor group, then
//! place): one in use is waited for, then refused, never shared. Without a word the process takes the
//! last free die of the back half (builds and tests keep to the front) and, with none free, runs where
//! the system puts it. So does every process of a machine with one L3 cache, or with
//! `OMOBA_CORE_CLUSTER=0`.
use std::sync::OnceLock;
use std::time::{Duration, Instant};

/// The most cores, and computing threads, of one process.
pub const MAX_CORES: usize = 8;

/// How long a named die in use is waited for: the match before may be leaving.
const PATIENCE: Duration = Duration::from_secs(20);

/// The cores this process runs on, held until it ends.
#[derive(Debug)]
pub struct CoreDie { die: usize, place: Place, whole: Place, _claim: sys::Claim }

/// Logical processors of one processor group.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
struct Place { group: u16, mask: usize }

/// A die: its number, the first logical processor of all its cores (its name to other processes); of
/// the cores a process may use, the first logical processor and all of them.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
struct Die { number: usize, name: Place, place: Place, whole: Place }

static DIE: OnceLock<Result<Option<CoreDie>, String>> = OnceLock::new();

/// Keeps this process on one die from the first call on, if there is one for `workers` computing
/// threads. An error is a die that was named and cannot be had: the process should not start.
pub fn of_process(workers: usize) -> Result<Option<&'static CoreDie>, String> {
    DIE.get_or_init(|| {
        // Work given to no pool in particular must not wake a thread for every processor of the machine.
        let _ = rayon::ThreadPoolBuilder::new().num_threads(MAX_CORES.min(num_cpus::get())).build_global();
        CoreDie::claim(workers.min(MAX_CORES))
    }).as_ref().map(Option::as_ref).map_err(Clone::clone)
}

/// The die of a process that asked for one ([`of_process`]).
pub fn kept() -> Option<&'static CoreDie> { DIE.get()?.as_ref().ok()?.as_ref() }

impl CoreDie {
    fn claim(workers: usize) -> Result<Option<Self>, String> {
        if std::env::var("OMOBA_CORE_CLUSTER").is_ok_and(|value| value == "0") { return Ok(None); }
        let Some((caches, cores)) = sys::topology() else { return Ok(None) };
        let dies = dies(&caches, &cores);
        if dies.is_empty() { return Ok(None); }
        let named = std::env::var("OMOBA_CORE_DIE").ok().filter(|name| !name.is_empty());
        let (die, claim) = match &named {
            Some(name) => {
                let die = *name.parse().ok().and_then(|number: usize| dies.get(number)).filter(|die| die.cores() >= workers)
                    .ok_or_else(|| format!("OMOBA_CORE_DIE={name}: this machine has {} dies, and {workers} threads need as many cores", dies.len()))?;
                let since = Instant::now();
                loop {
                    if let Some(claim) = sys::Claim::take(die.name) { break (die, claim); }
                    if since.elapsed() > PATIENCE { return Err(format!("OMOBA_CORE_DIE={name}: another process has this die")); }
                    std::thread::sleep(Duration::from_millis(100));
                }
            }
            None => match free_order(&dies, workers).into_iter().find_map(|die| Some((die, sys::Claim::take(die.name)?))) {
                Some(taken) => taken,
                None => return Ok(None),
            },
        };
        if !sys::confine(die.whole) {
            if named.is_some() { return Err(format!("core die {}: the system does not let this process be kept on it", die.number)); }
            log::warn!("core die {}: the process could not be kept on it, only its computing threads", die.number);
        }
        let spare = Place { group: die.whole.group, mask: die.whole.mask & !die.place.mask };
        if spare.mask != 0 && !sys::prefer(spare) { log::warn!("core die {}: the other threads share the computing threads' processors", die.number); }
        log::info!("core die {}: processor group {} mask {:#x}, computing threads on {:#x}", die.number, die.whole.group, die.whole.mask, die.place.mask);
        Ok(Some(Self { die: die.number, place: die.place, whole: die.whole, _claim: claim }))
    }

    /// The calling thread computes: it keeps to one logical processor of every core of the die. A
    /// refusal leaves it on the die.
    pub fn join(&self) {
        thread_local! { static JOINED: std::cell::Cell<bool> = const { std::cell::Cell::new(false) }; }
        if JOINED.replace(true) { return; }
        if !sys::bind(self.place) { log::warn!("core die {}: this thread could not be placed on {:?}", self.die, self.place); }
    }

    /// What others ran on this die since `since`, as a share of all its logical processors' time, and a
    /// new starting point: a measurement says with it that nobody else was there.
    pub fn others(&self, since: Option<&Usage>) -> (Option<f64>, Option<Usage>) {
        let now = sys::busy(self.whole.group).zip(sys::own_time()).map(|(busy, own)| Usage { at: Instant::now(), own,
            busy: busy.iter().enumerate().filter(|(at, _)| self.whole.mask >> at & 1 == 1).map(|(_, busy)| busy).sum() });
        let share = since.zip(now.as_ref()).map(|(was, now)| ((now.busy - was.busy) - (now.own - was.own)) as f64
            / (now.at.duration_since(was.at).as_nanos() as f64 / 100.0 * f64::from(self.whole.mask.count_ones())));
        (share, now)
    }

    /// (die, processor group, logical processors of the process, those of the computing threads).
    pub fn report(&self) -> (usize, u16, usize, usize) { (self.die, self.whole.group, self.whole.mask, self.place.mask) }
}

/// Processor time so far ([`CoreDie::others`]), in 100 ns.
#[derive(Debug)]
pub struct Usage { at: Instant, busy: i64, own: i64 }

/// Where the system lets the calling thread run: (processor group, logical processors).
pub fn thread_place() -> Option<(u16, usize)> { sys::placed().map(|place| (place.group, place.mask)) }

/// The logical processor the calling thread is on at this moment: (processor group, its bit).
pub fn running_on() -> Option<(u16, usize)> { sys::running_on().map(|place| (place.group, place.mask)) }

impl Die {
    fn cores(&self) -> usize { self.place.mask.count_ones() as usize }
}

/// The dies in order. `caches` are the L3 caches, `cores` the logical processors of each core. One
/// cache leaves nothing to choose.
fn dies(caches: &[Place], cores: &[Place]) -> Vec<Die> {
    if caches.len() < 2 { return Vec::new(); }
    let mut caches = caches.to_vec();
    caches.sort_by_key(|cache| (cache.group, cache.mask));
    caches.into_iter().enumerate().map(|(number, cache)| {
        // A die of more cores than a process may use gives its first ones.
        let (mut all, mut first, mut whole) = (0, 0, 0);
        for (at, core) in cores.iter().filter(|core| core.group == cache.group && core.mask & cache.mask != 0).enumerate() {
            let one = core.mask & core.mask.wrapping_neg();
            all |= one;
            if at < MAX_CORES { first |= one; whole |= core.mask; }
        }
        let place = |mask| Place { group: cache.group, mask };
        Die { number, name: place(all), place: place(first), whole: place(whole) }
    }).collect()
}

/// The dies a process may take by itself, the last one first: the back half of them.
fn free_order(dies: &[Die], workers: usize) -> Vec<Die> {
    dies[dies.len().div_ceil(2)..].iter().rev().filter(|die| die.cores() >= workers).copied().collect()
}

#[cfg(windows)]
mod sys {
    use super::Place;
    use std::ffi::c_void;

    #[repr(C)]
    #[derive(Clone, Copy, Default)]
    struct GroupAffinity { mask: usize, group: u16, reserved: [u16; 3] }

    const ERROR_ALREADY_EXISTS: u32 = 183;
    /// winnt.h: LOGICAL_PROCESSOR_RELATIONSHIP and JOBOBJECTINFOCLASS.
    const RELATION_PROCESSOR_CORE: i32 = 0;
    const RELATION_CACHE: i32 = 2;
    const JOB_OBJECT_GROUP_INFORMATION_EX: i32 = 14;

    #[link(name = "kernel32")]
    unsafe extern "system" {
        fn CloseHandle(handle: *mut c_void) -> i32;
        fn GetLastError() -> u32;
        fn CreateMutexW(attributes: *const c_void, owner: i32, name: *const u16) -> *mut c_void;
        fn GetCurrentThread() -> *mut c_void;
        fn GetCurrentProcess() -> *mut c_void;
        fn GetThreadGroupAffinity(thread: *mut c_void, affinity: *mut GroupAffinity) -> i32;
        fn SetThreadGroupAffinity(thread: *mut c_void, affinity: *const GroupAffinity, previous: *mut GroupAffinity) -> i32;
        fn GetLogicalProcessorInformationEx(relation: i32, buffer: *mut c_void, bytes: *mut u32) -> i32;
        fn GetSystemCpuSetInformation(rows: *mut c_void, bytes: u32, needed: *mut u32, process: *mut c_void, flags: u32) -> i32;
        fn SetProcessDefaultCpuSets(process: *mut c_void, ids: *const u32, count: u32) -> i32;
        fn GetProcessTimes(process: *mut c_void, created: *mut i64, ended: *mut i64, kernel: *mut i64, user: *mut i64) -> i32;
        fn GetCurrentProcessorNumberEx(processor: *mut [u16; 2]);
        fn CreateJobObjectW(attributes: *const c_void, name: *const u16) -> *mut c_void;
        fn SetInformationJobObject(job: *mut c_void, class: i32, information: *const c_void, bytes: u32) -> i32;
        fn AssignProcessToJobObject(job: *mut c_void, process: *mut c_void) -> i32;
    }

    #[link(name = "ntdll")]
    unsafe extern "system" {
        fn NtQuerySystemInformationEx(class: i32, input: *const c_void, input_bytes: u32, rows: *mut c_void, bytes: u32, needed: *mut u32) -> i32;
    }

    /// Busy time of every logical processor of a group since the machine started, in 100 ns.
    pub fn busy(group: u16) -> Option<Vec<i64>> {
        // ntexapi.h: SYSTEM_PROCESSOR_PERFORMANCE_INFORMATION, kernel time with the idle time in it.
        #[repr(C)]
        #[derive(Clone, Copy, Default)]
        struct Row { idle: i64, kernel: i64, user: i64, dpc: i64, interrupt: i64, interrupts: u32 }
        let mut rows = [Row::default(); 64];
        let mut bytes = 0u32;
        // SAFETY: both buffers live through the call and it is told their sizes.
        let status = unsafe { NtQuerySystemInformationEx(8, (&raw const group).cast(), 2, rows.as_mut_ptr().cast(), size_of_val(&rows) as u32, &mut bytes) };
        (status >= 0).then(|| rows[..bytes as usize / size_of::<Row>()].iter().map(|row| row.kernel + row.user - row.idle).collect())
    }

    /// Processor time of this process, in 100 ns.
    pub fn own_time() -> Option<i64> {
        let mut times = [0i64; 4];
        let [created, ended, kernel, user] = &mut times;
        // SAFETY: a FILETIME is 64 bits, low half first; all four live through the call.
        (unsafe { GetProcessTimes(GetCurrentProcess(), created, ended, kernel, user) } != 0).then(|| times[2] + times[3])
    }

    /// A named object that lives as long as somebody holds it: a process that dies gives its die back.
    #[derive(Debug)]
    pub struct Claim(*mut c_void);
    // SAFETY: a kernel handle belongs to the process, not to a thread.
    unsafe impl Send for Claim {}
    unsafe impl Sync for Claim {}
    impl Claim {
        pub fn take(place: Place) -> Option<Self> {
            let name: Vec<u16> = format!("Local\\omoba-match-cores-{}-{:x}\0", place.group, place.mask).encode_utf16().collect();
            // SAFETY: the name is zero terminated and outlives the call.
            let (handle, taken) = unsafe { let handle = CreateMutexW(std::ptr::null(), 0, name.as_ptr()); (handle, GetLastError() == ERROR_ALREADY_EXISTS) };
            if handle.is_null() { return None; }
            let claim = Self(handle);
            (!taken).then_some(claim)
        }
    }
    impl Drop for Claim { fn drop(&mut self) { unsafe { CloseHandle(self.0); } } }

    pub fn bind(place: Place) -> bool {
        let affinity = GroupAffinity { mask: place.mask, group: place.group, reserved: [0; 3] };
        // SAFETY: the handle is the calling thread's own, the struct lives through the call.
        unsafe { SetThreadGroupAffinity(GetCurrentThread(), &affinity, std::ptr::null_mut()) != 0 }
    }

    pub fn placed() -> Option<Place> {
        let mut affinity = GroupAffinity::default();
        // SAFETY: the handle is the calling thread's own, the struct lives through the call.
        (unsafe { GetThreadGroupAffinity(GetCurrentThread(), &mut affinity) } != 0).then_some(Place { group: affinity.group, mask: affinity.mask })
    }

    pub fn running_on() -> Option<Place> {
        // PROCESSOR_NUMBER: the group, then the processor in it (one byte) and a reserved byte.
        let mut processor = [0u16; 2];
        // SAFETY: the struct lives through the call that fills it.
        unsafe { GetCurrentProcessorNumberEx(&mut processor); }
        Some(Place { group: processor[0], mask: 1 << (processor[1].to_ne_bytes()[0]) })
    }

    /// No thread of this process, nor of the programs it starts, leaves `place` again: a job is the one
    /// limit that reaches another processor group. It lasts as long as the process does.
    pub fn confine(place: Place) -> bool {
        let affinity = GroupAffinity { mask: place.mask, group: place.group, reserved: [0; 3] };
        // SAFETY: an unnamed job of our own; the struct lives through the call that reads it.
        unsafe {
            let job = CreateJobObjectW(std::ptr::null(), std::ptr::null());
            if job.is_null() { return false; }
            let kept = SetInformationJobObject(job, JOB_OBJECT_GROUP_INFORMATION_EX, (&raw const affinity).cast(), size_of::<GroupAffinity>() as u32) != 0
                && AssignProcessToJobObject(job, GetCurrentProcess()) != 0;
            CloseHandle(job);
            kept
        }
    }

    /// The threads of this process that name no processors of their own run on `place`.
    pub fn prefer(place: Place) -> bool {
        // SYSTEM_CPU_SET_INFORMATION: size at 0, id at 8, group at 12, processor of the group at 14.
        let mut bytes = 0u32;
        // SAFETY: the first call only asks for the size; the second writes at most that much into an
        // aligned buffer of it; the ids live through the last call.
        unsafe {
            GetSystemCpuSetInformation(std::ptr::null_mut(), 0, &mut bytes, GetCurrentProcess(), 0);
            let mut buffer = vec![0u64; (bytes as usize).div_ceil(8)];
            if bytes == 0 || GetSystemCpuSetInformation(buffer.as_mut_ptr().cast(), bytes, &mut bytes, GetCurrentProcess(), 0) == 0 { return false; }
            let all: Vec<u8> = buffer.iter().flat_map(|word| word.to_ne_bytes()).take(bytes as usize).collect();
            let (mut ids, mut rest) = (Vec::new(), all.as_slice());
            while let Some(row) = rest.get(..16) {
                let word = |at: usize| u32::from_ne_bytes([row[at], row[at + 1], row[at + 2], row[at + 3]]);
                if u16::from_ne_bytes([row[12], row[13]]) == place.group && place.mask >> row[14] & 1 == 1 { ids.push(word(8)); }
                let Some(next) = rest.get(word(0).max(16) as usize..) else { break };
                rest = next;
            }
            ids.len() == place.mask.count_ones() as usize && SetProcessDefaultCpuSets(GetCurrentProcess(), ids.as_ptr(), ids.len() as u32) != 0
        }
    }

    /// (L3 caches, cores) of the machine.
    pub fn topology() -> Option<(Vec<Place>, Vec<Place>)> {
        // Offsets in the variable-sized records, after the relationship and the size (winnt.h).
        const HEAD: usize = 8;
        let caches = records(RELATION_CACHE)?.into_iter().filter(|record| record[HEAD] == 3).filter_map(|record| affinity(&record, HEAD + 32)).collect();
        let cores = records(RELATION_PROCESSOR_CORE)?.into_iter().filter_map(|record| affinity(&record, HEAD + 24)).collect();
        Some((caches, cores))
    }

    fn affinity(record: &[u8], at: usize) -> Option<Place> {
        const WORD: usize = size_of::<usize>();
        let mask = usize::from_le_bytes(record.get(at..at + WORD)?.try_into().ok()?);
        let group = u16::from_le_bytes(record.get(at + WORD..at + WORD + 2)?.try_into().ok()?);
        Some(Place { group, mask })
    }

    fn records(relation: i32) -> Option<Vec<Vec<u8>>> {
        let mut bytes = 0u32;
        // SAFETY: the first call only asks for the size; the second writes at most that much into an
        // aligned buffer of it.
        let buffer = unsafe {
            GetLogicalProcessorInformationEx(relation, std::ptr::null_mut(), &mut bytes);
            let mut buffer = vec![0u64; (bytes as usize).div_ceil(8)];
            if bytes == 0 || GetLogicalProcessorInformationEx(relation, buffer.as_mut_ptr().cast(), &mut bytes) == 0 { return None; }
            buffer
        };
        let all: Vec<u8> = buffer.iter().flat_map(|word| word.to_ne_bytes()).take(bytes as usize).collect();
        let mut rows = Vec::new();
        let mut rest = all.as_slice();
        while let Some(size) = rest.get(4..8) {
            let size = u32::from_ne_bytes(size.try_into().ok()?) as usize;
            if size < 8 { break; }
            rows.push(rest.get(..size)?.to_vec());
            rest = &rest[size..];
        }
        Some(rows)
    }
}

#[cfg(not(windows))]
mod sys {
    use super::Place;
    #[derive(Debug)]
    pub struct Claim;
    impl Claim { pub fn take(_: Place) -> Option<Self> { None } }
    pub fn bind(_: Place) -> bool { false }
    pub fn placed() -> Option<Place> { None }
    pub fn running_on() -> Option<Place> { None }
    pub fn busy(_: u16) -> Option<Vec<i64>> { None }
    pub fn own_time() -> Option<i64> { None }
    pub fn prefer(_: Place) -> bool { false }
    pub fn confine(_: Place) -> bool { false }
    pub fn topology() -> Option<(Vec<Place>, Vec<Place>)> { None }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn machine() -> Vec<Die> {
        let cores: Vec<Place> = (0..2).flat_map(|group| (0..8).map(move |core| Place { group, mask: 0b11 << (core * 2) })).collect();
        // Listed out of order: the numbers go by group, then place.
        let caches = [Place { group: 1, mask: 0xf000 }, Place { group: 0, mask: 0xff }, Place { group: 1, mask: 0xfff }, Place { group: 0, mask: 0xff00 }];
        dies(&caches, &cores)
    }

    #[test]
    fn dies_are_numbered_by_group_and_place_and_give_one_processor_of_every_core() {
        let rows: Vec<_> = machine().iter().map(|die| (die.number, die.place.group, die.place.mask, die.whole.mask)).collect();
        assert_eq!(rows, [(0, 0, 0x55, 0xff), (1, 0, 0x5500, 0xff00), (2, 1, 0x555, 0xfff), (3, 1, 0x5000, 0xf000)]);
        assert!(dies(&[Place { group: 0, mask: 0xff }], &[Place { group: 0, mask: 0b11 }]).is_empty(), "one cache: nothing to choose");
    }

    #[test]
    fn a_process_takes_the_last_die_of_the_back_half_that_fits() {
        let numbers = |workers| free_order(&machine(), workers).iter().map(|die| die.number).collect::<Vec<_>>();
        assert_eq!(numbers(2), [3, 2]);
        assert_eq!(numbers(4), [2]);
        assert!(numbers(7).is_empty());
        assert!(free_order(&[], 1).is_empty());
    }

    #[test]
    fn a_process_gets_no_more_than_eight_cores_of_a_die() {
        let cores: Vec<Place> = (0..12).map(|core| Place { group: 0, mask: 0b11 << (core * 2) }).collect();
        let die = dies(&[Place { group: 0, mask: 0xffffff }, Place { group: 1, mask: 0xff }], &cores)[0];
        assert_eq!((die.cores(), die.whole.mask, die.name.mask), (MAX_CORES, 0xffff, 0x555555));
    }

    #[cfg(windows)]
    #[test]
    fn a_die_is_held_by_one_match_and_given_back() {
        // No machine has this one.
        let place = Place { group: 60000, mask: 1 };
        let held = sys::Claim::take(place).unwrap();
        assert!(sys::Claim::take(place).is_none());
        drop(held);
        assert!(sys::Claim::take(place).is_some());
        let (_, cores) = sys::topology().unwrap();
        // `num_cpus` counts one processor group only.
        assert!(cores.iter().map(|core| core.mask.count_ones() as usize).sum::<usize>() >= num_cpus::get());
    }
}
