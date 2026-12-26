//! 兩種只供顯示的資訊：陣亡前的受傷紀錄，以及野怪營地多久後重生。
//!
//! 都是獨立的資源，不進比賽 digest，規則、腳本與副本都不讀它，所以不影響模擬。
//!
//! - 受傷紀錄：陣亡前 [`WINDOW`] 秒內，每個來源各造成多少物理、魔法、真實傷害（實際少掉的生命）。只在等復活時
//!   送給陣亡者那一隊，連線程式再只留自己的。分不出是哪一招：傷害結算時沒有這個資訊。
//! - 營地重生：只送給看到營地被清空的那一隊；沒看到的隊伍不知道，也不會因此知道營地已經空了。
use super::*;
use std::collections::VecDeque;

/// 低 32 位元是玩家編號左移 8 位，加上第幾列；值是 [`RecapRow`] 壓成的整數。
pub const RECAP_METRIC_ID: u64 = 0x4d52435000000000;
/// 低 32 位元是第幾個營地（從 1 起），值是重生的對局時間（Q10）。
pub const CAMP_RESPAWN_METRIC_ID: u64 = 0x4d43525300000000;
/// 同上，值是營地位置：低 32 位元 x、高 32 位元 y（整數）。
pub const CAMP_PLACE_METRIC_ID: u64 = 0x4d43504c00000000;

const WINDOW: Fixed64 = Fixed64::from_raw(10 * 1024);
/// 一份紀錄最多幾個來源，多的（最小的）不送。
const ROWS: usize = 8;
const AMOUNT_BITS: u32 = 18;
const RECAP_ORDINAL: u32 = 500;
const CAMP_ORDINAL: u32 = 700;

/// 傷害從哪來。
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum RecapSource {
    /// 沒有來源，或說不出是什麼。
    Unknown,
    Building,
    Minion,
    Monster,
    /// 玩家的英雄、分身或召喚物；值是公開計分板的第幾列。
    Player(u8),
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct RecapRow {
    pub source: RecapSource,
    /// 物理、魔法、真實；分不出種類的算真實。四捨五入後的整數。
    pub amounts: [u32; 3],
}

impl RecapRow {
    pub fn encode(self) -> i64 {
        let source = match self.source {
            RecapSource::Unknown => 0, RecapSource::Building => 1, RecapSource::Minion => 2, RecapSource::Monster => 3,
            RecapSource::Player(row) => 4 + i64::from(row),
        };
        self.amounts.iter().fold(source, |packed, amount| packed << AMOUNT_BITS | i64::from((*amount).min((1 << AMOUNT_BITS) - 1)))
    }

    /// `rows` 是計分板的人數。
    pub fn decode(value: i64, rows: usize) -> Option<Self> {
        let source = match u64::try_from(value).ok()? >> (AMOUNT_BITS * 3) {
            0 => RecapSource::Unknown, 1 => RecapSource::Building, 2 => RecapSource::Minion, 3 => RecapSource::Monster,
            player if player < 4 + rows.min(10) as u64 => RecapSource::Player((player - 4) as u8),
            _ => return None,
        };
        let part = |at: u32| (value >> (AMOUNT_BITS * at)) as u32 & ((1 << AMOUNT_BITS) - 1);
        Some(Self { source, amounts: [part(2), part(1), part(0)] })
    }
}

#[derive(Clone, Debug, Default)]
pub(super) struct FightInfo {
    /// 玩家 -> 最近受到的傷害（時間、來源、三種各多少）。
    recent: BTreeMap<u32, VecDeque<(Fixed64, RecapSource, [Fixed64; 3])>>,
    /// 正在等復活的玩家 -> 紀錄。
    fallen: BTreeMap<u32, Vec<RecapRow>>,
    /// 被清空的營地 -> 哪幾邊看到。
    cleared: BTreeMap<usize, [bool; 2]>,
}

/// 公開計分板的第幾列：先比隊伍再比玩家編號。
fn board_row(state: &MobaMatch, player: u32) -> Option<u8> {
    let key = |slot: &MobaHeroSlot| (state.config.teams[slot.side], slot.player_id);
    let own = key(state.heroes.iter().find(|slot| slot.player_id == player)?);
    u8::try_from(state.heroes.iter().filter(|slot| key(slot) < own).count()).ok().filter(|row| *row < 10)
}

fn source_of(world: &World, state: &MobaMatch, source: Option<Entity>) -> RecapSource {
    let owner = || jungle_credit::resolve(world, state, source).or_else(|| combat_stats::owner_of(world, source?)).and_then(|credit| credit.player);
    if let Some(row) = owner().and_then(|player| board_row(state, player)) { return RecapSource::Player(row); }
    let Some(entity) = source else { return RecapSource::Unknown };
    if state.jungle_camps.iter().any(|camp| camp.contains(entity)) { return RecapSource::Monster; }
    match state.units.get(&entity_key(entity)).map(|unit| unit.role) {
        Some(LaneRole::Creep) => RecapSource::Minion,
        Some(LaneRole::Tower | LaneRole::Inhibitor | LaneRole::NexusTower | LaneRole::Base) => RecapSource::Building,
        _ => RecapSource::Unknown,
    }
}

/// `target` 少掉 `removed` 的生命；`by_type` 是物理、魔法、真實的比例，不知道就是 `None`。
pub(crate) fn record_moba_recap(world: &World, source: Option<Entity>, target: Entity, removed: Fixed64, by_type: Option<[Fixed64; 3]>) {
    if removed <= Fixed64::ZERO { return; }
    let (Some(mut info), Some(state)) = (world.try_fetch_mut::<FightInfo>(), world.try_fetch::<MobaMatch>()) else { return };
    if state.phase != MobaMatchPhase::Playing { return; }
    let Some(victim) = state.heroes.iter().find(|slot| slot.entity == Some(target)).map(|slot| slot.player_id) else { return };
    let total: i128 = by_type.iter().flatten().map(|part| i128::from(part.raw())).sum();
    let amounts = match by_type.filter(|_| total > 0) {
        Some(parts) => parts.map(|part| Fixed64::from_raw((i128::from(removed.raw()) * i128::from(part.raw()) / total) as i64)),
        None => [Fixed64::ZERO, Fixed64::ZERO, removed],
    };
    let rows = info.recent.entry(victim).or_default();
    while rows.front().is_some_and(|row| state.elapsed - row.0 > WINDOW) { rows.pop_front(); }
    rows.push_back((state.elapsed, source_of(world, &state, source), amounts));
}

/// 英雄陣亡時呼叫：結算這一條命的紀錄。
pub(super) fn death(world: &World, state: &MobaMatch, victim: u32) {
    let Some(mut info) = world.try_fetch_mut::<FightInfo>() else { return };
    let mut sums = BTreeMap::<RecapSource, [i64; 3]>::new();
    for (at, source, amounts) in info.recent.remove(&victim).unwrap_or_default() {
        if state.elapsed - at > WINDOW { continue; }
        let sum = sums.entry(source).or_default();
        for (sum, amount) in sum.iter_mut().zip(amounts) { *sum += amount.raw(); }
    }
    let mut rows: Vec<_> = sums.into_iter().map(|(source, sum)| RecapRow { source, amounts: sum.map(|raw| u32::try_from((raw + 512) / 1024).unwrap_or(0)) }).collect();
    rows.sort_by_key(|row| (std::cmp::Reverse(row.amounts.iter().map(|amount| u64::from(*amount)).sum::<u64>()), row.source));
    rows.truncate(ROWS);
    info.fallen.insert(victim, rows);
}

/// 營地被清空時呼叫；`seen` 是兩邊各看不看得到。
pub(super) fn camp_cleared(world: &World, camp: usize, seen: [bool; 2]) {
    if let Some(mut info) = world.try_fetch_mut::<FightInfo>() { info.cleared.insert(camp, seen); }
}

pub(super) fn emit(world: &World, state: &MobaMatch, phase: crate::runtime::FactPhase) {
    if state.phase != MobaMatchPhase::Playing { return; }
    let Some(mut info) = world.try_fetch_mut::<FightInfo>() else { return };
    let tick = world.read_resource::<Tick>().0;
    // 每半秒一次，重新連線或漏掉幾格也收得到。
    let info = &mut *info;
    info.fallen.retain(|player, _| state.heroes.iter().any(|slot| slot.player_id == *player && slot.entity.is_none()));
    info.cleared.retain(|camp, _| state.jungle_camps.get(*camp).is_some_and(|camp| camp.entities().next().is_none()));
    if tick % (roster_info::SECOND_TICKS / 2) != 0 { return; }
    let emit = |ordinal: u32, team: u32, metric_id, value| {
        world.read_resource::<crate::runtime::ObservableFactBuffer>().emit(crate::runtime::OrderedFact {
            key: crate::runtime::FactOrderingKey { tick, phase, canonical_source_order: 0, local_ordinal: ordinal, fact_kind: crate::runtime::FactKind::Hud },
            audience: crate::runtime::FactAudience::Team(team),
            fact: crate::runtime::ObservableFact::Hud { team, metric_id, value },
        }).expect("valid fight info");
    };
    for (index, slot) in state.heroes.iter().enumerate().take(10) {
        for (at, row) in info.fallen.get(&slot.player_id).into_iter().flatten().enumerate() {
            emit(RECAP_ORDINAL + (index * ROWS + at) as u32, state.config.teams[slot.side], RECAP_METRIC_ID | u64::from(slot.player_id << 8 | at as u32), row.encode());
        }
    }
    for (camp, seen) in &info.cleared {
        let body = &state.jungle_camps[*camp];
        let Some(at) = body.next_respawn() else { continue };
        let (x, y) = body.definition.position;
        let place = i64::from(y) << 32 | i64::from(x as u32);
        for (side, team) in state.config.teams.iter().enumerate().filter(|(side, _)| seen[*side]) {
            let ordinal = CAMP_ORDINAL + (*camp * 4 + side * 2) as u32;
            emit(ordinal, *team, CAMP_RESPAWN_METRIC_ID | (*camp as u64 + 1), at.raw());
            emit(ordinal + 1, *team, CAMP_PLACE_METRIC_ID | (*camp as u64 + 1), place);
        }
    }
}

/// 這些事實走完正式的隊伍投影後，`team` 的用戶端實際收到的（指標, 值）。
#[cfg(test)]
pub(super) fn delivered(facts: &[crate::runtime::OrderedFact], team: u32) -> Vec<(u64, i64)> {
    use crate::runtime::{FactKind, ProjectionDependencyGraph, TeamProjectorConfig, TeamViewProjector};
    let frame = TeamViewProjector::new(team, TeamProjectorConfig::default())
        .build_frame(1, 1, &Default::default(), vec![], facts, &ProjectionDependencyGraph::default()).unwrap();
    frame.frame.step.unwrap().public_events.iter().filter(|event| event.event_kind == FactKind::Hud as u32).map(|event| {
        let p = &event.sanitized_payload;
        (u64::from_le_bytes(p[4..12].try_into().unwrap()), i64::from_le_bytes(p[12..20].try_into().unwrap()))
    }).collect()
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::runtime::{process_outcomes, ObservableFact, ObservableFactBuffer, RuntimeEventVecSink, TowerTemplateRegistry};

    fn world() -> World {
        let pool = crate::runtime::StateInitializer::create_thread_pool();
        let mut w = crate::runtime::StateInitializer::setup_campaign_ecs_world(&pool);
        w.insert(TowerTemplateRegistry::default());
        // 計分板順序：1 號、3 號一隊，2 號一隊 -> 第 0、1、2 列。
        setup_single_lane_match(&mut w, SingleLaneConfig {
            additional_players: vec![SingleLanePlayerConfig { player_id: 3, team_id: 1, hero: "training_luminary".into() }], ..Default::default() }).unwrap();
        w.write_resource::<MobaMatch>().phase = MobaMatchPhase::Playing;
        w.write_resource::<DeltaTime>().0 = Fixed64::from_raw(17);
        for index in 0..3 {
            let zero = Fixed64::ZERO;
            *w.write_storage::<CProperty>().get_mut(hero(&w, index)).unwrap() = CProperty { hp: Fixed64::from_i32(1000), mhp: Fixed64::from_i32(1000), msd: zero, def_physic: zero, def_magic: zero };
        }
        w
    }
    fn hero(w: &World, index: usize) -> Entity { w.read_resource::<MobaMatch>().heroes[index].entity.unwrap() }
    fn hit(w: &mut World, source: Entity, target: Entity, [phys, magi, real]: [i32; 3]) {
        w.write_resource::<Vec<Outcome>>().push(Outcome::Damage { source, target, pos: Vec2::ZERO, phys: Fixed64::from_i32(phys), magi: Fixed64::from_i32(magi),
            real: Fixed64::from_i32(real), damage_profile: 0, predeclared: false });
        for _ in 0..2 { process_outcomes(w, &mut RuntimeEventVecSink::default()).unwrap(); }
        w.maintain();
    }
    fn pass(w: &World, seconds: i32) { w.write_resource::<MobaMatch>().elapsed += Fixed64::from_i32(seconds); }
    /// 跑半秒，回傳（隊伍、指標、值）。
    fn sent(w: &World) -> Vec<(u32, u64, i64)> {
        w.read_resource::<ObservableFactBuffer>().drain_ordered().unwrap();
        for _ in 0..30 {
            w.write_resource::<Tick>().0 += 1;
            roster_info::real_step(w);
            emit(w, &w.write_resource::<MobaMatch>(), crate::runtime::FactPhase::PostStep);
        }
        let facts = w.read_resource::<ObservableFactBuffer>().drain_ordered().unwrap();
        let team = { let s = w.read_resource::<MobaMatch>(); s.config.teams[s.heroes[1].side] };
        let rows: Vec<_> = facts.iter().map(|fact| match fact.fact { ObservableFact::Hud { metric_id, value, .. } => (metric_id, value), _ => panic!("只有指標") }).collect();
        assert_eq!(delivered(&facts, team), rows, "自己那一隊真的收得到");
        assert_eq!(delivered(&facts, 3 - team), [], "對手什麼都收不到");
        facts.into_iter().map(|fact| {
            let (ObservableFact::Hud { metric_id, value, .. }, crate::runtime::FactAudience::Team(team)) = (fact.fact, fact.audience) else { panic!("只送給一隊") };
            (team, metric_id, value)
        }).collect()
    }

    #[test]
    fn a_row_round_trips_and_nonsense_is_refused() {
        for source in [RecapSource::Unknown, RecapSource::Building, RecapSource::Minion, RecapSource::Monster, RecapSource::Player(0), RecapSource::Player(9)] {
            let row = RecapRow { source, amounts: [262_143, 0, 1] };
            assert_eq!(RecapRow::decode(row.encode(), 10), Some(row));
        }
        assert_eq!(RecapRow::decode(RecapRow { source: RecapSource::Player(4), amounts: [1; 3] }.encode(), 4), None);
        assert_eq!((RecapRow::decode(-1, 10), RecapRow::decode(i64::MAX, 10)), (None, None));
    }

    #[test]
    fn a_death_lists_the_last_ten_seconds_by_source_for_the_own_team_only() {
        let mut w = world();
        let (first, second, third) = (hero(&w, 0), hero(&w, 1), hero(&w, 2));
        hit(&mut w, third, second, [0, 0, 100]);
        pass(&w, 11);
        hit(&mut w, first, second, [200, 100, 0]);
        pass(&w, 5);
        hit(&mut w, third, second, [0, 50, 0]);
        assert_eq!(sent(&w), [], "活著的時候不說");
        hit(&mut w, first, second, [100_000, 0, 0]);
        assert!(w.read_resource::<MobaMatch>().heroes[1].entity.is_none());
        let rows = [RecapRow { source: RecapSource::Player(0), amounts: [750, 100, 0] }, RecapRow { source: RecapSource::Player(1), amounts: [0, 50, 0] }];
        let team = { let s = w.read_resource::<MobaMatch>(); s.config.teams[s.heroes[1].side] };
        let expected: Vec<_> = rows.iter().enumerate().map(|(at, row)| (team, RECAP_METRIC_ID | 2 << 8 | at as u64, row.encode())).collect();
        assert_eq!(sent(&w), expected, "十秒前的不算，致命一擊只算剩下的生命");
        for _ in 0..30 { assert_eq!(sent(&w), expected, "等復活時每半秒都送，不管每格時間怎麼跳"); }
    }
}
