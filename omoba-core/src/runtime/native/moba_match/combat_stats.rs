//! 結算畫面的傷害統計：每位玩家對英雄造成的傷害、承受的傷害、自己回復的生命。
//!
//! 只供顯示：獨立的資源，不進比賽 digest，規則、腳本與副本都不讀它，所以不影響模擬。拿掉這個
//! 資源就不記也不送。對局結束後才用公開指標送出，對局中不公開。
//!
//! 數字的意思：
//! - 傷害是扣掉護甲與魔抗之後，實際少掉的生命。被護盾擋掉的、超過剩餘生命的都不算，造成與承受一樣。
//! - 造成的傷害只算敵方英雄本人（分身不算）；召喚物打的算主人的。召喚物或英雄消失後才結算的
//!   傷害（例如燃燒）仍算原主人的；這點和擊殺歸屬不同，擊殺只認還在場上的單位。
//! - 承受的傷害不管來源：英雄、塔、小兵、野怪，或沒有來源的。
//! - 回復是吸血、技能、道具、隊友補給自己，實際增加的生命。英雄的自然回血不走治療，不算；這裡也
//!   不知道是誰治療的，所以不是「替別人補了多少」。
use super::*;

/// 低 32 位元是玩家編號，值是四捨五入後的整數。
pub const COMBAT_DAMAGE_TO_HEROES_METRIC_ID: u64 = 0x4d444d4700000000;
pub const COMBAT_DAMAGE_TAKEN_METRIC_ID: u64 = 0x4d44544b00000000;
pub const COMBAT_HEALED_METRIC_ID: u64 = 0x4d48454c00000000;
/// 同一格指標的序號從這裡起，每位玩家三個。
const ORDINAL: u32 = 300;

/// 一位玩家的累計值，Q10。
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
struct Totals { to_heroes: i64, taken: i64, healed: i64 }

#[derive(Clone, Debug, Default)]
pub(super) struct CombatStats {
    /// 玩家編號 -> 累計值；沒有列的人是 0。
    totals: BTreeMap<u32, Totals>,
    /// 出現過的英雄與召喚物 -> 哪一邊的哪位玩家。單位消失後還查得到。
    owners: BTreeMap<Entity, jungle_credit::JungleCredit>,
}

fn add(total: &mut i64, amount: Fixed64) { *total = total.saturating_add(amount.raw()); }

/// 已經消失的英雄或召喚物是誰的。
pub(super) fn owner_of(world: &World, source: Entity) -> Option<jungle_credit::JungleCredit> {
    world.try_fetch::<CombatStats>()?.owners.get(&source).copied()
}

/// `target` 是哪位玩家的英雄本人；不在對戰中就不記。
fn player_of(state: &MobaMatch, target: Entity) -> Option<&MobaHeroSlot> {
    if state.phase != MobaMatchPhase::Playing { return None; }
    state.heroes.iter().find(|slot| slot.entity == Some(target))
}

/// `target` 實際少掉 `removed` 的生命。
pub(crate) fn record_moba_damage_total(world: &World, source: Option<Entity>, target: Entity, removed: Fixed64) {
    if removed <= Fixed64::ZERO { return; }
    let (Some(mut stats), Some(state)) = (world.try_fetch_mut::<CombatStats>(), world.try_fetch::<MobaMatch>()) else { return };
    let Some(victim) = player_of(&state, target) else { return };
    add(&mut stats.totals.entry(victim.player_id).or_default().taken, removed);
    let credit = jungle_credit::resolve(world, &state, source).or_else(|| stats.owners.get(&source?).copied());
    if let Some(player) = credit.filter(|credit| credit.side != victim.side).and_then(|credit| credit.player) {
        add(&mut stats.totals.entry(player).or_default().to_heroes, removed);
    }
}

/// `target` 經治療實際增加 `gained` 的生命。
pub(crate) fn record_moba_heal_total(world: &World, target: Entity, gained: Fixed64) {
    if gained <= Fixed64::ZERO { return; }
    let (Some(mut stats), Some(state)) = (world.try_fetch_mut::<CombatStats>(), world.try_fetch::<MobaMatch>()) else { return };
    if let Some(slot) = player_of(&state, target) { add(&mut stats.totals.entry(slot.player_id).or_default().healed, gained); }
}

/// 每格記住場上的英雄與召喚物是誰的。
fn remember_owners(world: &World, state: &MobaMatch) {
    use specs::Join;
    let Some(mut stats) = world.try_fetch_mut::<CombatStats>() else { return };
    let summons: Vec<_> = (&world.entities(), &world.read_storage::<SummonedUnit>()).join().map(|(entity, _)| entity).collect();
    for entity in state.heroes.iter().filter_map(|slot| slot.entity).chain(summons) {
        if stats.owners.contains_key(&entity) { continue; }
        if let Some(credit) = jungle_credit::resolve(world, state, Some(entity)) { stats.owners.insert(entity, credit); }
    }
}

/// 對局結束後每格都送：連線程式只看當下那一格，少送一格結算的傷害統計就會消失一下。
pub(super) fn emit(world: &World, state: &MobaMatch, phase: crate::runtime::FactPhase) {
    if state.phase == MobaMatchPhase::Playing { remember_owners(world, state); }
    if !matches!(state.phase, MobaMatchPhase::Finished { .. }) { return; }
    let Some(stats) = world.try_fetch::<CombatStats>() else { return };
    for (index, slot) in state.heroes.iter().enumerate() {
        let totals = stats.totals.get(&slot.player_id).copied().unwrap_or_default();
        for (ordinal, (namespace, raw)) in [(COMBAT_DAMAGE_TO_HEROES_METRIC_ID, totals.to_heroes), (COMBAT_DAMAGE_TAKEN_METRIC_ID, totals.taken),
            (COMBAT_HEALED_METRIC_ID, totals.healed)].into_iter().enumerate() {
            world.read_resource::<crate::runtime::ObservableFactBuffer>().emit(crate::runtime::OrderedFact {
                key: crate::runtime::FactOrderingKey { tick: world.read_resource::<Tick>().0, phase, canonical_source_order: 0,
                    local_ordinal: ORDINAL + index as u32 * 3 + ordinal as u32, fact_kind: crate::runtime::FactKind::Hud },
                audience: crate::runtime::FactAudience::AllPlayers,
                fact: crate::runtime::ObservableFact::Hud { team: 0, metric_id: single_lane_player_metric(namespace, slot.player_id),
                    value: raw.saturating_add(512) / 1024 },
            }).expect("valid public combat totals");
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::runtime::{process_outcomes, BuffStore, RuntimeEventVecSink, TowerTemplateRegistry};

    /// 1 號、3 號一隊；2 號一隊。每位英雄 1000 生命、沒有防禦。
    fn fixture() -> World {
        let pool = crate::runtime::StateInitializer::create_thread_pool();
        let mut w = crate::runtime::StateInitializer::setup_campaign_ecs_world(&pool);
        w.insert(TowerTemplateRegistry::default());
        setup_single_lane_match(&mut w, SingleLaneConfig {
            additional_players: vec![SingleLanePlayerConfig { player_id: 3, team_id: 1, hero: "training_luminary".into() }], ..Default::default() }).unwrap();
        w.write_resource::<MobaMatch>().phase = MobaMatchPhase::Playing;
        for index in 0..3 { body(&w, index, 1000, 1000); }
        w
    }
    fn hero(w: &World, index: usize) -> Entity { w.read_resource::<MobaMatch>().heroes[index].entity.unwrap() }
    fn body(w: &World, index: usize, hp: i32, max: i32) {
        *w.write_storage::<CProperty>().get_mut(hero(w, index)).unwrap() = CProperty { hp: Fixed64::from_i32(hp), mhp: Fixed64::from_i32(max),
            msd: Fixed64::ZERO, def_physic: Fixed64::ZERO, def_magic: Fixed64::ZERO };
    }
    fn damage(source: Entity, target: Entity, amount: i32) -> Outcome {
        Outcome::Damage { source, target, pos: Vec2::ZERO, phys: Fixed64::ZERO, magi: Fixed64::ZERO, real: Fixed64::from_i32(amount),
            damage_profile: 0, predeclared: false }
    }
    fn settle(w: &mut World, outcomes: Vec<Outcome>) {
        w.write_resource::<Vec<Outcome>>().extend(outcomes);
        for _ in 0..2 { process_outcomes(w, &mut RuntimeEventVecSink::default()).unwrap(); }
        w.maintain();
    }
    /// 玩家的（造成、承受、回復）。
    fn totals(w: &World, player: u32) -> (i64, i64, i64) {
        let row = w.read_resource::<CombatStats>().totals.get(&player).copied().unwrap_or_default();
        (row.to_heroes / 1024, row.taken / 1024, row.healed / 1024)
    }
    fn metrics(w: &World) -> BTreeMap<u64, i64> {
        w.read_resource::<crate::runtime::ObservableFactBuffer>().drain_ordered().unwrap();
        { let s = w.read_resource::<MobaMatch>(); emit(w, &s, crate::runtime::FactPhase::PostStep); }
        w.read_resource::<crate::runtime::ObservableFactBuffer>().drain_ordered().unwrap().into_iter().map(|row| {
            assert_eq!(row.audience, crate::runtime::FactAudience::AllPlayers);
            match row.fact { crate::runtime::ObservableFact::Hud { metric_id, value, .. } => (metric_id, value), other => panic!("{other:?}") }
        }).collect()
    }

    #[test]
    fn damage_is_the_health_really_lost() {
        let mut w = fixture();
        let (first, second, third) = (hero(&w, 0), hero(&w, 1), hero(&w, 2));
        settle(&mut w, vec![damage(first, second, 100), damage(second, third, 30)]);
        assert_eq!((totals(&w, 1), totals(&w, 2), totals(&w, 3)), ((100, 0, 0), (30, 100, 0), (0, 30, 0)));
        // 護盾擋掉 50，只少 20。
        assert!(w.write_resource::<BuffStore>().grant_damage_shield(second, Fixed64::from_i32(50), Fixed64::from_i32(5)));
        settle(&mut w, vec![damage(first, second, 70)]);
        assert_eq!((totals(&w, 1).0, totals(&w, 2).1), (120, 120));
        // 剩 880，打 5000 也只算 880。
        settle(&mut w, vec![damage(first, second, 5000)]);
        assert_eq!((totals(&w, 1).0, totals(&w, 2).1), (1000, 1000));
        assert!(w.read_resource::<MobaMatch>().heroes[1].entity.is_none(), "已經陣亡");
    }

    #[test]
    fn damage_without_an_enemy_player_only_counts_as_taken() {
        let mut w = fixture();
        let (first, second) = (hero(&w, 0), hero(&w, 1));
        let creep = |w: &mut World, team| w.create_entity().with(Faction::new(FactionType::Enemy, team)).with(Pos(Vec2::ZERO))
            .with(CProperty { hp: Fixed64::from_i32(100), mhp: Fixed64::from_i32(100), msd: Fixed64::ZERO, def_physic: Fixed64::ZERO, def_magic: Fixed64::ZERO }).build();
        let wild = creep(&mut w, 2);
        settle(&mut w, vec![damage(wild, first, 40), Outcome::ScriptDirectDamage { target: first, amount: Fixed64::from_i32(5) }]);
        assert_eq!(totals(&w, 1), (0, 45, 0));
        // 打小兵、打自己都不算造成的傷害。
        settle(&mut w, vec![damage(first, wild, 10)]);
        record_moba_damage_total(&w, Some(second), second, Fixed64::from_i32(7));
        assert_eq!((totals(&w, 1).0, totals(&w, 2)), (0, (0, 7, 0)));
    }

    #[test]
    fn a_summon_fights_for_its_owner() {
        let mut w = fixture();
        let (first, second) = (hero(&w, 0), hero(&w, 1));
        let beast = w.create_entity().with(Faction::new(FactionType::Ally, 1)).with(Pos(Vec2::ZERO))
            .with(SummonedUnit::new(first, None, 0.0)).build();
        settle(&mut w, vec![damage(beast, second, 60)]);
        assert_eq!((totals(&w, 1), totals(&w, 2)), ((60, 0, 0), (0, 60, 0)));
        // 打召喚物不是打英雄。
        w.write_storage::<CProperty>().insert(beast, CProperty { hp: Fixed64::from_i32(100), mhp: Fixed64::from_i32(100), msd: Fixed64::ZERO,
            def_physic: Fixed64::ZERO, def_magic: Fixed64::ZERO }).unwrap();
        settle(&mut w, vec![damage(second, beast, 10)]);
        assert_eq!((totals(&w, 1), totals(&w, 2)), ((60, 0, 0), (0, 60, 0)));
    }

    /// 玉子的召喚物消失後，留在目標身上的燃燒還是她的傷害（十人局對帳時少算過）。
    #[test]
    fn a_burn_outlives_the_summon_or_hero_that_lit_it() {
        let mut w = fixture();
        let (first, second, third) = (hero(&w, 0), hero(&w, 1), hero(&w, 2));
        let beast = w.create_entity().with(Faction::new(FactionType::Ally, 1)).with(Pos(Vec2::ZERO))
            .with(SummonedUnit::new(first, None, 0.0)).build();
        w.maintain();
        assert!(metrics(&w).is_empty());
        w.delete_entity(beast).unwrap();
        record_moba_death(&mut w, third);
        w.delete_entity(third).unwrap();
        w.maintain();
        settle(&mut w, vec![damage(beast, second, 17), damage(third, second, 5)]);
        assert_eq!((totals(&w, 1).0, totals(&w, 3).0, totals(&w, 2).1), (17, 5, 22));
    }

    #[test]
    fn a_projectile_in_flight_still_counts_after_its_owner_died() {
        let mut w = fixture();
        let (first, second) = (hero(&w, 0), hero(&w, 1));
        let origin = capture_projectile_origin(&w, first).unwrap();
        record_moba_death(&mut w, first);
        w.delete_entity(first).unwrap();
        w.maintain();
        w.insert(ProjectileImpactOrigin(origin));
        record_moba_damage_total(&w, Some(first), second, Fixed64::from_i32(25));
        w.remove::<ProjectileImpactOrigin>();
        assert_eq!((totals(&w, 1).0, totals(&w, 2).1), (25, 25));
    }

    #[test]
    fn only_health_really_gained_from_a_heal_counts() {
        let mut w = fixture();
        body(&w, 0, 900, 1000);
        let first = hero(&w, 0);
        let heal = |amount| Outcome::Heal { target: first, pos: Vec2::ZERO, amount: Fixed64::from_i32(amount) };
        settle(&mut w, vec![heal(30), Outcome::ScriptHeal { target: first, amount: Fixed64::from_i32(20) }]);
        assert_eq!(totals(&w, 1), (0, 0, 50));
        settle(&mut w, vec![heal(500)]);
        assert_eq!(totals(&w, 1).2, 100, "補滿後多的不算");
        // 自然回血不走治療。
        body(&w, 0, 500, 1000);
        w.write_resource::<BuffStore>().add(first, "combat_stats_regen", Fixed64::from_i32(60), serde_json::json!({"health_regen_constant": 50 * 1024}));
        let mut builder = specs::DispatcherBuilder::new();
        crate::comp::dispatch::<crate::runtime::native::tick::regen_tick::Sys>(&mut builder, &[]);
        let mut dispatcher = builder.build();
        dispatcher.setup(&mut w);
        w.write_resource::<DeltaTime>().0 = Fixed64::ONE;
        dispatcher.dispatch(&w);
        settle(&mut w, vec![]);
        assert!(w.read_storage::<CProperty>().get(first).unwrap().hp > Fixed64::from_i32(500), "真的有回血");
        assert_eq!(totals(&w, 1).2, 100);
    }

    #[test]
    fn totals_are_public_only_after_the_match_and_name_every_player() {
        let mut w = fixture();
        let (first, second) = (hero(&w, 0), hero(&w, 1));
        settle(&mut w, vec![damage(first, second, 100)]);
        record_moba_damage_total(&w, Some(first), second, Fixed64::from_raw(512));
        assert!(metrics(&w).is_empty(), "對局中不公開");
        w.write_resource::<MobaMatch>().phase = MobaMatchPhase::Finished { winner: None, tick: 1 };
        let seen = metrics(&w);
        for _ in 0..roster_info::SECOND_TICKS {
            w.write_resource::<Tick>().0 += 1;
            assert_eq!(seen, metrics(&w), "每格都要完整");
        }
        assert_eq!(seen.len(), 9, "沒做事的人也有 0");
        let value = |namespace, player| seen[&single_lane_player_metric(namespace, player)];
        assert_eq!((value(COMBAT_DAMAGE_TO_HEROES_METRIC_ID, 1), value(COMBAT_DAMAGE_TAKEN_METRIC_ID, 2), value(COMBAT_HEALED_METRIC_ID, 3)), (101, 101, 0));
        // 結束後不再累計。
        settle(&mut w, vec![damage(first, second, 100)]);
        assert_eq!(seen, metrics(&w));
        w.remove::<CombatStats>();
        assert!(metrics(&w).is_empty());
    }

    /// 開不開統計，整場模擬都一樣：每格的 digest、生命與送出的事實。
    #[test]
    fn stats_on_and_off_simulate_the_same_match() {
        let run = |on: bool| {
            let mut w = fixture();
            w.insert(crate::runtime::ScriptRegistry::new());
            if !on { w.remove::<CombatStats>(); }
            let mut driver = crate::runtime::SimulationDriver::from_world(&mut w, crate::runtime::SimulationTickProfile::Production60Hz).unwrap();
            let mut seen = Vec::new();
            for tick in 0..240 {
                let alive: Vec<_> = w.read_resource::<MobaMatch>().heroes.iter().map(|slot| slot.entity).collect();
                if let (0, [Some(first), Some(second), Some(third)]) = (tick % 20, &alive[..]) {
                    w.write_resource::<Vec<Outcome>>().extend([damage(*first, *second, 150), damage(*second, *third, 90),
                        Outcome::Heal { target: *second, pos: Vec2::ZERO, amount: Fixed64::from_i32(40) },
                        Outcome::ScriptHeal { target: *third, amount: Fixed64::from_i32(15) }]);
                }
                if tick == 200 { w.write_resource::<MobaMatch>().bases[1] = None; }
                driver.step(&mut w, []).unwrap();
                let hp: Vec<_> = alive.iter().map(|unit| unit.and_then(|unit| w.read_storage::<CProperty>().get(unit).map(|body| body.hp.raw()))).collect();
                let facts: Vec<_> = w.read_resource::<crate::runtime::ObservableFactBuffer>().drain_ordered().unwrap().into_iter()
                    .filter(|row| !is_total(&row.fact)).map(|row| (row.key, row.fact)).collect();
                seen.push((single_lane_replay_digest(&w), hp, facts));
            }
            assert!(matches!(w.read_resource::<MobaMatch>().phase, MobaMatchPhase::Finished { .. }), "有打到結束");
            (seen, on.then(|| totals(&w, 1).0))
        };
        let (on, dealt) = run(true);
        assert!(dealt.unwrap() > 0, "開著時真的有記");
        assert_eq!(on, run(false).0);
    }
    fn is_total(fact: &crate::runtime::ObservableFact) -> bool {
        matches!(fact, crate::runtime::ObservableFact::Hud { metric_id, .. } if [COMBAT_DAMAGE_TO_HEROES_METRIC_ID, COMBAT_DAMAGE_TAKEN_METRIC_ID,
            COMBAT_HEALED_METRIC_ID].contains(&(metric_id & 0xffff_ffff_0000_0000)))
    }
}
