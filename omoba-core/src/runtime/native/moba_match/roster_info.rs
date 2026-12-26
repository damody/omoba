//! 計分板上每位玩家的英雄、補刀、等級與道具。
//!
//! 只供顯示：獨立的資源，不進比賽 digest，規則、腳本與副本都不讀它，所以不影響模擬。
//!
//! - 英雄與補刀是公開的，重新開遊戲、從沒看過的敵人也查得到。
//! - 等級與道具只給隊友，敵人則是「這一隊最後一次看到的樣子」與看到的時間；沒看過就不送。
//!   分出勝負之後兩隊都給最後真正的樣子，結算才對得上。
//!
//! 每位玩家每秒送一次，彼此錯開；連線程式記住最後的值。結束後主機很快就關，改成每 [`FINAL_TICKS`] 格送全部。
use super::*;

/// 低 32 位元是玩家編號。值：低 16 位元是英雄編號，往上是補刀數。
pub const ROSTER_HERO_METRIC_ID: u64 = 0x4d52484500000000;
/// 只給一隊。值：低 8 位元是等級，往上是最後看到的對局時間（Q10）。
pub const ROSTER_LEVEL_METRIC_ID: u64 = 0x4d524c5600000000;
/// 只給一隊，跟著等級一起送。值：六格道具的目錄編號，每格 10 位元，空格是 0。
pub const ROSTER_ITEMS_METRIC_ID: u64 = 0x4d52495400000000;
const ITEM_BITS: u32 = 10;
/// 同一格指標的序號從這裡起，每位玩家五個。
const ORDINAL: u32 = 400;

/// 某一隊看到的某位玩家。
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct RosterSight { pub level: u8, pub items: [u32; INVENTORY_SLOTS], pub seen: Fixed64 }

impl RosterSight {
    pub fn encode(&self) -> (i64, i64) {
        let items = self.items.iter().rev().fold(0, |packed, item| packed << ITEM_BITS | i64::from(*item));
        (self.seen.raw() << 8 | i64::from(self.level), items)
    }

    /// 等級是 0、時間是負的、道具編號不在目錄裡都不收。
    pub fn decode(level: i64, items: i64) -> Option<Self> {
        if level < 0 || level & 255 == 0 || items < 0 || items >> (ITEM_BITS * INVENTORY_SLOTS as u32) != 0 { return None; }
        let items: [u32; INVENTORY_SLOTS] = std::array::from_fn(|slot| (items >> (ITEM_BITS * slot as u32)) as u32 & ((1 << ITEM_BITS) - 1));
        let known = |id: &u32| *id == 0 || omoba_template_ids::MOBA_ITEM_CATALOG.iter().any(|item| u32::from(item.catalog_id) == *id);
        items.iter().all(known).then_some(Self { level: level as u8, items, seen: Fixed64::from_raw(level >> 8) })
    }
}

#[derive(Clone, Debug, Default)]
pub(super) struct RosterInfo {
    /// 玩家編號 -> 補刀（小兵與野怪）。
    last_hits: BTreeMap<u32, u32>,
    /// (看的那一邊, 被看的玩家) -> 最後的樣子。
    sights: BTreeMap<(usize, u32), RosterSight>,
}

/// 小兵或野怪記功給這位玩家時呼叫。
pub(super) fn last_hit(world: &World, player: u32) {
    if let Some(mut info) = world.try_fetch_mut::<RosterInfo>() { *info.last_hits.entry(player).or_default() += 1; }
}

fn items_of(inventory: &Inventory) -> [u32; INVENTORY_SLOTS] {
    let id = |item: &ItemInstance| omoba_template_ids::MOBA_ITEM_CATALOG.iter().find(|entry| entry.id == item.item_id)
        .map_or(0, |entry| u32::from(entry.catalog_id)).min((1 << ITEM_BITS) - 1);
    std::array::from_fn(|slot| inventory.slots[slot].as_ref().map_or(0, id))
}

/// 現在的樣子：活著看本體，陣亡時看保留的那一份。
fn look(world: &World, state: &MobaMatch, slot: &MobaHeroSlot) -> RosterSight {
    let body = slot.entity.filter(|entity| world.entities().is_alive(*entity));
    let level = body.and_then(|body| world.read_storage::<Hero>().get(body).map(|hero| hero.level)).unwrap_or(slot.hero.level);
    let items = body.and_then(|body| world.read_storage::<Inventory>().get(body).map(items_of)).unwrap_or_else(|| items_of(&slot.inventory));
    RosterSight { level: level.clamp(1, 255) as u8, items, seen: state.elapsed }
}

/// 一秒的格數（正式對局每秒 60 格）。不能用每格的時間換算：1024 除不盡 60，每 15 格有一格比較長，
/// 算出來的間隔會跳動，變成好幾秒才送一次。
pub(super) const SECOND_TICKS: u64 = 60;
/// 分出勝負後幾格送一次（每秒 10 次）：落後的人只收到其中幾次也看得到，手機的流量也不會太大。
pub(super) const FINAL_TICKS: u64 = 6;

pub(super) fn emit(world: &World, state: &MobaMatch, phase: crate::runtime::FactPhase) {
    let Some(mut info) = world.try_fetch_mut::<RosterInfo>() else { return };
    let tick = world.read_resource::<Tick>().0;
    let (second, quarter) = (SECOND_TICKS, SECOND_TICKS / 4);
    let over = matches!(state.phase, MobaMatchPhase::Finished { .. });
    if over && tick % FINAL_TICKS != 0 { return; }
    let emit = |ordinal: u32, team: Option<u32>, metric_id, value| {
        world.read_resource::<crate::runtime::ObservableFactBuffer>().emit(crate::runtime::OrderedFact {
            key: crate::runtime::FactOrderingKey { tick, phase, canonical_source_order: 0, local_ordinal: ORDINAL + ordinal,
                fact_kind: crate::runtime::FactKind::Hud },
            audience: team.map_or(crate::runtime::FactAudience::AllPlayers, crate::runtime::FactAudience::Team),
            fact: crate::runtime::ObservableFact::Hud { team: team.unwrap_or(0), metric_id, value },
        }).expect("valid roster info");
    };
    for (index, slot) in state.heroes.iter().enumerate() {
        let turn = tick + index as u64 * second / state.heroes.len() as u64;
        if over || turn % quarter == 0 {
            let now = look(world, state, slot);
            for (side, team) in state.config.teams.iter().enumerate() {
                let seen = over || side == slot.side || slot.entity.is_some_and(|body| world.entities().is_alive(body)
                    && super::super::game_processor::entity_visible_to_team_in(world, Some(state), body, *team));
                if seen { info.sights.insert((side, slot.player_id), now); }
            }
        }
        if !over && turn % second != 0 { continue; }
        let at = index as u32 * 5;
        let hero = omoba_template_ids::hero_by_name(&slot.hero.id).map_or(0, |id| i64::from(id.raw()));
        let last_hits = i64::from(info.last_hits.get(&slot.player_id).copied().unwrap_or(0));
        emit(at, None, single_lane_player_metric(ROSTER_HERO_METRIC_ID, slot.player_id), last_hits << 16 | hero);
        for (side, team) in state.config.teams.iter().enumerate() {
            let Some(sight) = info.sights.get(&(side, slot.player_id)) else { continue };
            let (level, items) = sight.encode();
            emit(at + 1 + side as u32 * 2, Some(*team), single_lane_player_metric(ROSTER_LEVEL_METRIC_ID, slot.player_id), level);
            emit(at + 2 + side as u32 * 2, Some(*team), single_lane_player_metric(ROSTER_ITEMS_METRIC_ID, slot.player_id), items);
        }
    }
}

/// 和正式對局一樣的每格時間：平常 17，每 15 格一次 18。
#[cfg(test)]
pub(super) fn real_step(world: &World) {
    let tick = world.read_resource::<Tick>().0;
    world.write_resource::<DeltaTime>().0 = Fixed64::from_raw(if tick % 15 == 0 { 18 } else { 17 });
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::runtime::{FactAudience, ObservableFact, ObservableFactBuffer, TowerTemplateRegistry};

    fn world() -> World {
        let pool = crate::runtime::StateInitializer::create_thread_pool();
        let mut w = crate::runtime::StateInitializer::setup_campaign_ecs_world(&pool);
        w.insert(TowerTemplateRegistry::default());
        setup_single_lane_match(&mut w, SingleLaneConfig::default()).unwrap();
        w.write_resource::<MobaMatch>().phase = MobaMatchPhase::Playing;
        w.write_resource::<DeltaTime>().0 = Fixed64::from_raw(17);
        w
    }
    fn hero(w: &World, index: usize) -> Entity { w.read_resource::<MobaMatch>().heroes[index].entity.unwrap() }
    fn show(w: &World, index: usize, kind: VisibilityOverrideKind) {
        w.write_storage::<VisibilityOverride>().insert(hero(w, index), VisibilityOverride { team: None, kind, priority: 0, stable_rule_id: 0 }).unwrap();
    }
    /// 跑滿一秒，回傳送出的（收件的隊伍，0 是全部；玩家；指標；值）。
    fn second(w: &World) -> Vec<(u32, u32, u64, i64)> {
        let mut sent = Vec::new();
        for _ in 0..60 {
            w.write_resource::<Tick>().0 += 1;
            real_step(w);
            // 和對局每格結束時一樣，比賽資源是可變借用。
            emit(w, &w.write_resource::<MobaMatch>(), crate::runtime::FactPhase::PostStep);
            let facts = w.read_resource::<ObservableFactBuffer>().drain_ordered().unwrap();
            for team in w.read_resource::<MobaMatch>().config.teams {
                let allowed = facts.iter().filter(|fact| match fact.audience { FactAudience::Team(to) => to == team, _ => true }).count();
                assert_eq!(fight_info::delivered(&facts, team).len(), allowed, "別隊看到的樣子不會送過來");
            }
            for fact in facts {
                let ObservableFact::Hud { metric_id, value, .. } = fact.fact else { continue };
                let team = match fact.audience { FactAudience::Team(team) => team, FactAudience::AllPlayers => 0, _ => panic!("收件對象") };
                sent.push((team, metric_id as u32, metric_id & 0xffff_ffff_0000_0000, value));
            }
        }
        sent
    }

    #[test]
    fn a_sight_round_trips_and_nonsense_is_refused() {
        let ids: Vec<_> = omoba_template_ids::MOBA_ITEM_CATALOG.iter().map(|item| u32::from(item.catalog_id)).collect();
        assert!(ids.iter().all(|id| (1..1 << ITEM_BITS).contains(id)), "每格 10 位元要放得下整個目錄");
        let sight = RosterSight { level: 18, items: [ids[0], 0, *ids.last().unwrap(), 0, 0, ids[1]], seen: Fixed64::from_i32(3_599) };
        let (level, items) = sight.encode();
        assert_eq!(RosterSight::decode(level, items), Some(sight));
        for (level, items) in [(-1, items), (level & !255, items), (level, -1), (level, 1 << 60), (level, 1023)] {
            assert_eq!(RosterSight::decode(level, items), None, "{level:#x} {items:#x}");
        }
    }

    #[test]
    fn enemies_are_known_as_last_seen_and_heroes_and_last_hits_by_everyone() {
        let w = world();
        let (own, enemy) = { let s = w.read_resource::<MobaMatch>(); ((s.config.teams[s.heroes[0].side], s.heroes[0].player_id), (s.config.teams[s.heroes[1].side], s.heroes[1].player_id)) };
        assert_ne!(own.0, enemy.0);
        show(&w, 1, VisibilityOverrideKind::ForceHide);
        last_hit(&w, enemy.1);
        let sent = second(&w);
        let public: Vec<_> = sent.iter().filter(|row| row.0 == 0).collect();
        assert_eq!(public.len(), 2, "每人每秒一次");
        for _ in 0..30 { assert_eq!(second(&w).iter().filter(|row| row.0 == 0).count(), 2, "每格時間會跳，也是每秒一次"); }
        let row = public.iter().find(|row| row.1 == enemy.1).unwrap();
        assert!(row.2 == ROSTER_HERO_METRIC_ID && row.3 >> 16 == 1 && row.3 & 0xffff != 0);
        let level = |sent: &[(u32, u32, u64, i64)]| sent.iter().find(|row| (row.0, row.1, row.2) == (own.0, enemy.1, ROSTER_LEVEL_METRIC_ID)).map(|row| row.3 & 255);
        assert_eq!(level(&sent), None, "沒看過就不說");
        assert!(sent.iter().any(|row| (row.0, row.1, row.2) == (enemy.0, enemy.1, ROSTER_LEVEL_METRIC_ID)), "自己隊一直知道");
        show(&w, 1, VisibilityOverrideKind::ForceShow);
        assert_eq!(level(&second(&w)), Some(1));
        show(&w, 1, VisibilityOverrideKind::ForceHide);
        w.write_storage::<Hero>().get_mut(hero(&w, 1)).unwrap().level = 6;
        assert_eq!(level(&second(&w)), Some(1), "看不見時停在最後看到的");
        show(&w, 1, VisibilityOverrideKind::ForceShow);
        assert_eq!(level(&second(&w)), Some(6));
    }

    #[test]
    fn the_real_level_and_items_are_shared_only_once_the_match_is_over() {
        let w = world();
        let (own, enemy) = { let s = w.read_resource::<MobaMatch>(); (s.config.teams[s.heroes[0].side], s.heroes[1].player_id) };
        let seen = |sent: &[(u32, u32, u64, i64)]| {
            let value = |metric| sent.iter().rev().find(|row| (row.0, row.1, row.2) == (own, enemy, metric)).map(|row| row.3);
            Some(RosterSight::decode(value(ROSTER_LEVEL_METRIC_ID)?, value(ROSTER_ITEMS_METRIC_ID)?).unwrap())
        };
        show(&w, 1, VisibilityOverrideKind::ForceHide);
        w.write_storage::<Hero>().get_mut(hero(&w, 1)).unwrap().level = 9;
        for phase in [MobaMatchPhase::Playing, MobaMatchPhase::Warmup] {
            w.write_resource::<MobaMatch>().phase = phase;
            assert_eq!(seen(&second(&w)), None, "還沒分出勝負就不說");
        }
        w.write_resource::<MobaMatch>().elapsed = Fixed64::from_i32(900);
        w.write_resource::<MobaMatch>().phase = MobaMatchPhase::Finished { winner: None, tick: 1 };
        let last = seen(&second(&w)).unwrap();
        assert_eq!((last.level, last.seen), (9, Fixed64::from_i32(900)));
        assert_eq!(last.items, items_of(w.read_storage::<Inventory>().get(hero(&w, 1)).unwrap()));
    }
}
