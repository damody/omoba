//! 公開的逐筆擊殺（誰、被誰、助攻）與每位玩家的復活倒數。只多送公開指標：不改金錢、經驗、
//! 勝負，也不在副本端跑，所以不影響模擬。
use super::*;
use std::collections::VecDeque;

/// 低 32 位元是玩家編號，值是剩餘時間（Q10）；活著的人不送。
pub const PUBLIC_RESPAWN_METRIC_ID: u64 = 0x4d52505500000000;
/// 低 32 位元是第幾筆（從 1 開始），值是 [`PublicKill`] 壓成的整數。
pub const KILL_LOG_METRIC_ID: u64 = 0x4d4b4c4700000000;
/// 每一筆連續送這麼久，畫面漏掉幾格也收得到。
const KEEP: Fixed64 = Fixed64::from_raw(3 * 1024);
/// 同時送出的上限，超過就先丟最舊的。
const LIMIT: usize = 10;

/// 一筆擊殺。人用「公開計分板的第幾列」表示（先比隊伍再比玩家編號，從 0 起），最多十人。
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct PublicKill {
    /// 沒有人拿到擊殺時是 `None`。
    pub killer: Option<u8>,
    pub victim: u8,
    /// 第 n 位元是第 n 列的人有助攻。
    pub assists: u16,
}

impl PublicKill {
    pub fn encode(self) -> i64 {
        i64::from(self.victim) | i64::from(self.killer.map_or(0, |row| row + 1)) << 4 | i64::from(self.assists) << 8
    }

    /// `rows` 是計分板的人數；指到不存在的人、自己殺自己都不收。
    pub fn decode(value: i64, rows: usize) -> Option<Self> {
        let raw = u32::try_from(value).ok().filter(|raw| raw >> 18 == 0)?;
        let kill = Self { victim: (raw & 15) as u8, killer: ((raw >> 4 & 15) as u8).checked_sub(1), assists: (raw >> 8) as u16 };
        let known = |row: u8| usize::from(row) < rows;
        let honest = kill.assists >> kill.victim & 1 == 0 && kill.killer.is_none_or(|row| row != kill.victim && kill.assists >> row & 1 == 0);
        (known(kill.victim) && kill.killer.is_none_or(known) && rows <= 10 && kill.assists >> rows == 0 && honest).then_some(kill)
    }
}

#[derive(Clone, Debug, Default)]
pub(super) struct KillLog {
    /// 致命一擊已經算好、死亡還沒處理的人：死者 -> 擊殺者與助攻。
    credit: BTreeMap<u32, (Option<u32>, Vec<u32>)>,
    recent: VecDeque<(u32, Fixed64, PublicKill)>,
    sequence: u32,
}

/// 致命一擊記功時呼叫，和計分板同一份結果。
pub(super) fn credit(state: &mut MobaMatch, victim: u32, killer: Option<u32>, assists: Vec<u32>) {
    state.kill_log.credit.insert(victim, (killer, assists));
}

/// 英雄真的陣亡時呼叫；沒有記功的（例如被塔打倒）擊殺者是空的。
pub(super) fn death(state: &mut MobaMatch, victim: u32) {
    let (killer, assists) = state.kill_log.credit.remove(&victim).unwrap_or_default();
    if state.phase != MobaMatchPhase::Playing { return; }
    let mut rows: Vec<_> = state.heroes.iter().map(|slot| (state.config.teams[slot.side], slot.player_id)).collect();
    rows.sort_unstable();
    let row = |player: u32| rows.iter().position(|row| row.1 == player).and_then(|at| u8::try_from(at).ok()).filter(|at| *at < 10);
    let Some(at) = row(victim) else { return; };
    let kill = PublicKill { killer: killer.and_then(row), victim: at,
        assists: assists.into_iter().filter_map(row).fold(0, |mask, at| mask | 1 << at) };
    let until = state.elapsed + KEEP;
    let log = &mut state.kill_log;
    log.sequence = log.sequence.wrapping_add(1).max(1);
    if log.recent.len() == LIMIT { log.recent.pop_front(); }
    log.recent.push_back((log.sequence, until, kill));
}

pub(super) fn emit(world: &World, state: &MobaMatch, phase: crate::runtime::FactPhase) {
    if state.phase != MobaMatchPhase::Playing { return; }
    let emit = |ordinal: usize, metric_id, value| {
        world.read_resource::<crate::runtime::ObservableFactBuffer>().emit(crate::runtime::OrderedFact {
            key: crate::runtime::FactOrderingKey { tick: world.read_resource::<Tick>().0, phase, canonical_source_order: 0,
                local_ordinal: ordinal as u32, fact_kind: crate::runtime::FactKind::Hud },
            audience: crate::runtime::FactAudience::AllPlayers,
            fact: crate::runtime::ObservableFact::Hud { team: 0, metric_id, value },
        }).expect("valid public kill log");
    };
    for (index, slot) in state.heroes.iter().enumerate().take(10) {
        let left = slot.respawn_at.filter(|_| slot.entity.is_none()).map_or(Fixed64::ZERO, |at| at - state.elapsed);
        if left > Fixed64::ZERO { emit(200 + index, single_lane_player_metric(PUBLIC_RESPAWN_METRIC_ID, slot.player_id), left.raw()); }
    }
    for (index, (sequence, _, kill)) in state.kill_log.recent.iter().filter(|row| state.elapsed < row.1).enumerate() {
        emit(210 + index, KILL_LOG_METRIC_ID | u64::from(*sequence), kill.encode());
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::runtime::{process_outcomes, RuntimeEventVecSink, TowerTemplateRegistry};

    fn fixture() -> World {
        let pool = crate::runtime::StateInitializer::create_thread_pool();
        let mut w = crate::runtime::StateInitializer::setup_campaign_ecs_world(&pool);
        w.insert(TowerTemplateRegistry::default());
        // 名單順序故意和計分板不同：1 號一隊、2 號二隊、3 號一隊、4 號二隊 -> 計分板 1、3、2、4。
        setup_single_lane_match(&mut w, SingleLaneConfig {
            additional_players: vec![SingleLanePlayerConfig { player_id: 3, team_id: 1, hero: "training_luminary".into() },
                SingleLanePlayerConfig { player_id: 4, team_id: 2, hero: "training_luminary".into() }], ..Default::default() }).unwrap();
        w.write_resource::<MobaMatch>().phase = MobaMatchPhase::Playing;
        w
    }
    fn hero(w: &World, index: usize) -> Entity { w.read_resource::<MobaMatch>().heroes[index].entity.unwrap() }
    fn hit(w: &mut World, source: Entity, target: Entity, amount: i32) {
        w.write_resource::<Vec<Outcome>>().push(Outcome::Damage { source, target, pos: Vec2::ZERO, phys: Fixed64::ZERO, magi: Fixed64::ZERO,
            real: Fixed64::from_i32(amount), damage_profile: 0, predeclared: false });
        for _ in 0..2 { process_outcomes(w, &mut RuntimeEventVecSink::default()).unwrap(); }
        w.maintain();
    }
    fn die(w: &mut World, index: usize) { let body = hero(w, index); record_moba_death(w, body); w.delete_entity(body).unwrap(); w.maintain(); }
    fn log(w: &World) -> Vec<(u32, PublicKill)> { w.read_resource::<MobaMatch>().kill_log.recent.iter().map(|row| (row.0, row.2)).collect() }

    #[test]
    fn every_kill_round_trips_and_nonsense_is_refused() {
        for rows in 2..=10usize { for victim in 0..rows as u8 { for killer in (0..rows as u8).map(Some).chain([None]) {
            let kill = PublicKill { killer, victim, assists: (0..rows as u8).filter(|r| *r != victim && Some(*r) != killer).fold(0, |m, r| m | 1 << r) };
            assert_eq!(PublicKill::decode(kill.encode(), rows), (killer != Some(victim)).then_some(kill));
        }}}
        let kill = |killer, victim, assists| PublicKill { killer, victim, assists }.encode();
        for bad in [-1, i64::MAX, 1 << 18, kill(Some(0), 4, 0), kill(Some(4), 0, 0), kill(None, 0, 1 << 4), kill(Some(1), 0, 1), kill(Some(1), 0, 2)] {
            assert_eq!(PublicKill::decode(bad, 4), None, "{bad:#x}");
        }
    }

    #[test]
    fn a_kill_names_the_same_people_the_scoreboard_credits() {
        let mut w = fixture();
        let (first, second, third) = (hero(&w, 0), hero(&w, 1), hero(&w, 2));
        hit(&mut w, third, second, 1);
        hit(&mut w, first, second, 100_000);
        assert!(w.read_resource::<MobaMatch>().heroes[1].entity.is_none(), "致命一擊和陣亡都處理完了");
        assert_eq!(log(&w), [(1, PublicKill { killer: Some(0), victim: 2, assists: 0b10 })]);
        let s = w.read_resource::<MobaMatch>();
        assert_eq!((s.heroes[0].kills, s.heroes[1].deaths, s.heroes[2].assists), (1, 1, 1));
    }

    #[test]
    fn a_death_nobody_is_credited_for_has_no_killer_and_never_reuses_an_old_credit() {
        let mut w = fixture();
        die(&mut w, 0);
        assert_eq!(log(&w), [(1, PublicKill { killer: None, victim: 0, assists: 0 })]);
        let (first, second) = (hero(&w, 2), hero(&w, 1));
        hit(&mut w, first, second, 100_000);
        { let mut s = w.remove::<MobaMatch>().unwrap(); s.spawn_hero(&mut w, 1); w.insert(s); }
        die(&mut w, 1);
        assert_eq!(log(&w).iter().map(|row| (row.0, row.1.killer)).collect::<Vec<_>>(), [(1, None), (2, Some(1)), (3, None)]);
    }

    #[test]
    fn respawn_and_kills_are_public_while_they_matter() {
        let mut w = fixture();
        die(&mut w, 1);
        let metrics = |w: &World| {
            w.read_resource::<crate::runtime::ObservableFactBuffer>().drain_ordered().unwrap();
            { let s = w.read_resource::<MobaMatch>(); emit(w, &s, crate::runtime::FactPhase::PostStep); }
            w.read_resource::<crate::runtime::ObservableFactBuffer>().drain_ordered().unwrap().into_iter().map(|row| {
                assert_eq!(row.audience, crate::runtime::FactAudience::AllPlayers);
                match row.fact { crate::runtime::ObservableFact::Hud { metric_id, value, .. } => (metric_id, value), other => panic!("{other:?}") }
            }).collect::<BTreeMap<_, _>>()
        };
        let respawn = single_lane_player_metric(PUBLIC_RESPAWN_METRIC_ID, 2);
        let total = { let s = w.read_resource::<MobaMatch>(); (s.heroes[1].respawn_at.unwrap() - s.elapsed).raw() };
        let seen = metrics(&w);
        assert_eq!(seen.keys().copied().collect::<Vec<_>>(), [KILL_LOG_METRIC_ID | 1, respawn]);
        assert_eq!(seen[&respawn], total);
        w.write_resource::<MobaMatch>().elapsed += KEEP;
        let seen = metrics(&w);
        assert_eq!(seen.get(&respawn).copied(), (total > KEEP.raw()).then(|| total - KEEP.raw()));
        assert!(!seen.contains_key(&(KILL_LOG_METRIC_ID | 1)), "三秒後不再送");
        w.write_resource::<MobaMatch>().phase = MobaMatchPhase::Finished { winner: None, tick: 1 };
        assert!(metrics(&w).is_empty());
    }
}
