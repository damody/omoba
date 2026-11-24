use omoba_sim::Fixed64;

pub const DEFAULT_ATTACK_WINDUP_WEIGHT: u16 = 350;
pub const DEFAULT_ATTACK_BACKSWING_WEIGHT: u16 = 650;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum AttackPhaseStep {
    Charging,
    Ready,
    Impact,
}

pub fn attack_phase_durations(interval: Fixed64) -> (Fixed64, Fixed64) {
    let windup =
        interval * Fixed64::from_i32(DEFAULT_ATTACK_WINDUP_WEIGHT as i32) / Fixed64::from_i32(1000);
    let backswing = interval - windup;
    (windup, backswing)
}

pub fn advance_attack_phase(
    asd_count: &mut Fixed64,
    dt: Fixed64,
    interval: Fixed64,
) -> AttackPhaseStep {
    let (windup, _) = attack_phase_durations(interval);
    if *asd_count < Fixed64::ZERO {
        *asd_count += dt;
        if *asd_count < Fixed64::ZERO {
            return AttackPhaseStep::Charging;
        }
        *asd_count = windup + *asd_count;
        return AttackPhaseStep::Impact;
    }

    // Already ready on entry (a cancel / match start / set_range set the base interval, or the interval shrank while
    // the unit waited): clamp to the interval, so the next windup starts from its beginning with no carry. Only the
    // part of this tick past a natural crossing (< dt) is carried (openspec lock-windup-attack-speed, 使用者 2026-11-24
    // 「這下普攻的前搖沒結束前不改變攻速」).
    if *asd_count >= interval {
        *asd_count = interval;
        return AttackPhaseStep::Ready;
    }
    *asd_count += dt;
    if *asd_count >= interval {
        AttackPhaseStep::Ready
    } else {
        AttackPhaseStep::Charging
    }
}

pub fn start_attack_windup(asd_count: &mut Fixed64, interval: Fixed64) -> (Fixed64, Fixed64) {
    let (windup, backswing) = attack_phase_durations(interval);
    let over = {
        let count = *asd_count - interval;
        if count > Fixed64::ZERO {
            count
        } else {
            Fixed64::ZERO
        }
    };
    // Never a whole windup: the clock starts before the impact, so advance_attack_phase crosses 0 and strikes
    // (the first attack after a cancel struck nothing when the carry exceeded the windup, B-first-attack-freeze).
    let over = over.min((windup - Fixed64::from_raw(1)).max(Fixed64::ZERO));
    *asd_count = over - windup;
    (windup, backswing)
}

/// The backswing's clock moved to a new attack speed, its done share kept (openspec lock-windup-attack-speed,
/// 巡檢 2026-11-24 依剩餘比例縮放): `asd_count` is `old_windup + done` and becomes `new_windup + done × new/old`.
/// Unchanged when the durations are.
pub fn rescale_backswing(asd_count: &mut Fixed64, old: (Fixed64, Fixed64), new: (Fixed64, Fixed64)) {
    if old == new || old.1 <= Fixed64::ZERO {
        return;
    }
    let done = (*asd_count - old.0).max(Fixed64::ZERO).min(old.1);
    let scaled = (i128::from(done.raw()) * i128::from(new.1.raw())) / i128::from(old.1.raw());
    *asd_count = new.0 + Fixed64::from_raw(scaled as i64);
}

pub fn fixed_secs_to_ms(value: Fixed64) -> u32 {
    (value.to_f32_for_render() * 1000.0).clamp(0.0, u32::MAX as f32) as u32
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::runtime::SimulationTickProfile;

    fn attack_order_for_profile(profile: SimulationTickProfile) -> Vec<AttackPhaseStep> {
        let interval = Fixed64::from_raw(819);
        let mut asd_count = interval;
        let mut events = Vec::new();
        for tick in 1..=u64::from(profile.ticks_per_game_second()) * 10 {
            match advance_attack_phase(
                &mut asd_count,
                Fixed64::from_raw(profile.fixed_raw_for_tick(tick)),
                interval,
            ) {
                AttackPhaseStep::Ready => {
                    events.push(AttackPhaseStep::Ready);
                    start_attack_windup(&mut asd_count, interval);
                }
                AttackPhaseStep::Impact => events.push(AttackPhaseStep::Impact),
                AttackPhaseStep::Charging => {}
            }
        }
        events
    }

    #[test]
    fn windup_and_backswing_sum_to_interval() {
        let interval = Fixed64::from_i32(1);
        let (windup, backswing) = attack_phase_durations(interval);
        assert_eq!(windup + backswing, interval);
    }

    #[test]
    fn negative_asd_count_charges_until_impact() {
        let interval = Fixed64::from_i32(1);
        let mut asd_count = interval;
        let (windup, _) = start_attack_windup(&mut asd_count, interval);
        assert_eq!(asd_count, -windup);
        assert_eq!(
            advance_attack_phase(&mut asd_count, windup - Fixed64::from_raw(1), interval),
            AttackPhaseStep::Charging
        );
        assert_eq!(
            advance_attack_phase(&mut asd_count, Fixed64::from_raw(1), interval),
            AttackPhaseStep::Impact
        );
        assert_eq!(asd_count, windup);
    }

    // openspec lock-windup-attack-speed: the first attack after a cancel with attack speed strikes.
    fn ticks_to_impact(asd_count: &mut Fixed64, interval: Fixed64, dt: Fixed64) -> Option<u32> {
        let mut started = false;
        for tick in 1..=400u32 {
            match advance_attack_phase(asd_count, dt, interval) {
                AttackPhaseStep::Ready if !started => {
                    started = true;
                    start_attack_windup(asd_count, interval);
                    assert!(*asd_count < Fixed64::ZERO, "a windup starts before its impact");
                }
                AttackPhaseStep::Impact => return Some(tick),
                _ => {}
            }
        }
        None
    }

    #[test]
    fn ready_on_entry_clamps_and_the_windup_starts_whole() {
        let interval = Fixed64::from_i32(1);
        let mut asd_count = interval * Fixed64::from_i32(3);
        assert_eq!(advance_attack_phase(&mut asd_count, Fixed64::from_raw(68), interval), AttackPhaseStep::Ready);
        assert_eq!(asd_count, interval);
        let (windup, _) = start_attack_windup(&mut asd_count, interval);
        assert_eq!(asd_count, -windup);
    }

    #[test]
    fn the_carry_never_exceeds_the_windup() {
        let interval = Fixed64::from_i32(1);
        let (windup, _) = attack_phase_durations(interval);
        let mut asd_count = interval + windup * Fixed64::from_i32(10);
        start_attack_windup(&mut asd_count, interval);
        assert_eq!(asd_count, -Fixed64::from_raw(1));
        assert_eq!(advance_attack_phase(&mut asd_count, Fixed64::from_raw(1), interval), AttackPhaseStep::Impact);
    }

    #[test]
    fn the_first_attack_after_a_cancel_with_attack_speed_strikes_after_a_whole_windup() {
        // 阿市-like: base 1.7 s, effective 0.5 s with attack speed; a cancel set the clock to the base interval.
        for profile in [SimulationTickProfile::Coarse15Hz, SimulationTickProfile::Production120Hz] {
            let dt = Fixed64::from_raw(profile.fixed_raw_for_tick(1));
            let base = Fixed64::from_raw(1741);
            let effective = Fixed64::from_raw(512);
            let mut asd_count = base;
            let ticks = ticks_to_impact(&mut asd_count, effective, dt).expect("the first attack strikes");
            let (windup, _) = attack_phase_durations(effective);
            let elapsed = dt * Fixed64::from_i32(ticks as i32 - 1);
            assert!(elapsed >= windup - dt && elapsed <= windup + dt, "{profile:?}: impact after {elapsed:?}, windup {windup:?}");
        }
    }

    #[test]
    fn an_interval_change_in_the_windup_keeps_its_impact_tick() {
        let dt = Fixed64::from_raw(8);
        let interval = Fixed64::from_i32(1);
        let mut plain = interval;
        let mut buffed = interval;
        start_attack_windup(&mut plain, interval);
        start_attack_windup(&mut buffed, interval);
        let half = interval / Fixed64::from_i32(2);
        let impact = |asd: &mut Fixed64, after: Fixed64| (1..=1000).find(|_| advance_attack_phase(asd, dt, after) == AttackPhaseStep::Impact);
        assert_eq!(impact(&mut plain, interval), impact(&mut buffed, half));
    }

    #[test]
    fn a_backswing_rescale_keeps_its_done_share() {
        let old = attack_phase_durations(Fixed64::from_i32(1));
        let new = attack_phase_durations(Fixed64::from_i32(1) / Fixed64::from_i32(2));
        let mut asd_count = old.0 + old.1 * Fixed64::from_raw(410) / Fixed64::from_i32(1); // ~40% of the backswing
        let share = |asd: Fixed64, d: (Fixed64, Fixed64)| (asd - d.0).raw() as f64 / d.1.raw() as f64;
        let before = share(asd_count, old);
        rescale_backswing(&mut asd_count, old, new);
        assert!((share(asd_count, new) - before).abs() < 0.01, "{before} -> {}", share(asd_count, new));
        let mut same = asd_count;
        rescale_backswing(&mut same, new, new);
        assert_eq!(same, asd_count, "no change when the durations are the same");
    }

    #[test]
    fn repeated_attack_order_matches_at_fifteen_and_one_twenty_hz() {
        let coarse = attack_order_for_profile(SimulationTickProfile::Coarse15Hz);
        let fine = attack_order_for_profile(SimulationTickProfile::Production120Hz);

        assert_eq!(coarse, fine);
        assert!(!coarse.is_empty());
        assert!(coarse
            .chunks_exact(2)
            .all(|pair| pair == [AttackPhaseStep::Ready, AttackPhaseStep::Impact]));
    }
}
