//! Deterministic chance: a counter stream per bot. Never the simulation's shared generator, never a
//! clock: the n-th draw of a seat depends on the match seed, the seat and n alone.

#[derive(Clone, Debug)]
pub(super) struct Dice { key: u64, count: u64 }

fn mix(mut value: u64) -> u64 {
    value=(value^(value>>30)).wrapping_mul(0xbf58_476d_1ce4_e5b9);
    value=(value^(value>>27)).wrapping_mul(0x94d0_49bb_1331_11eb);
    value^(value>>31)
}

impl Dice {
    pub(super) fn new(seed: u64, player: u32) -> Self {
        Self {key:mix(seed^mix(u64::from(player).wrapping_mul(0x9e37_79b9_7f4a_7c15))),count:0}
    }
    fn next(&mut self) -> u64 {
        self.count+=1;
        mix(self.key.wrapping_add(self.count.wrapping_mul(0x9e37_79b9_7f4a_7c15)))
    }
    /// Uniform in `0..bound`; 0 for an empty range.
    pub(super) fn below(&mut self, bound: u64) -> u64 {
        if bound==0 {return 0;}
        ((u128::from(self.next())*u128::from(bound))>>64) as u64
    }
    /// Uniform in `low..=high`.
    pub(super) fn between(&mut self, low: i64, high: i64) -> i64 {
        low+self.below((high-low).max(0) as u64+1) as i64
    }
    /// A human delay around `median`: rarely under two thirds of it, with a long tail to about
    /// twice (the smaller of two draws leans low, as reaction times do).
    pub(super) fn delay(&mut self, median: u64) -> u64 {
        let unit=self.below(1024).min(self.below(1024));
        (median*(660+unit*1160/1000)).div_ceil(1000)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn a_stream_depends_on_the_seed_and_the_seat_only() {
        let draw=|seed,player|{let mut dice=Dice::new(seed,player);(0..32).map(|_|dice.below(1000)).collect::<Vec<_>>()};
        assert_eq!(draw(7,3),draw(7,3));
        assert_ne!(draw(7,3),draw(7,4));
        assert_ne!(draw(7,3),draw(8,3));
        assert!(draw(1,1).iter().all(|value|*value<1000));
    }
    #[test]
    fn delays_lean_low_with_a_tail_around_their_median() {
        let mut dice=Dice::new(1,1);
        let mut all:Vec<_>=(0..4001).map(|_|dice.delay(260)).collect();
        all.sort_unstable();
        assert!((240..=290).contains(&all[2000]),"median {}",all[2000]);
        assert!(all[0]>=170 && all[4000]<=480,"{}..{}",all[0],all[4000]);
        assert!(all[3600]-all[2000]>all[2000]-all[400],"the tail is on the slow side");
    }
}
