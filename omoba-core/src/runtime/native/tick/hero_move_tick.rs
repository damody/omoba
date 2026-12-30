use omoba_sim::trig::{angle_rotate_toward, atan2 as sim_atan2, fixed_rad_to_ticks, TAU_TICKS};
use omoba_sim::{Angle, Fixed64, Vec2 as SimVec2};
use specs::prelude::ParallelIterator;
use specs::{shred, Entities, ParJoin, Read, ReadStorage, SystemData, WriteStorage};

use crate::comp::*;
use std::sync::atomic::{AtomicU64, Ordering};

static TICK_COUNTER: AtomicU64 = AtomicU64::new(0);

#[derive(SystemData)]
pub struct HeroMoveRead<'a> {
    entities: Entities<'a>,
    dt: Read<'a, DeltaTime>,
    tick: Read<'a, Tick>,
    directional_steps: Option<Read<'a, crate::runtime::input_scheme::DirectionalStepPlan>>,
    facts: Read<'a, crate::runtime::ObservableFactBuffer>,
    heroes: ReadStorage<'a, Hero>,
    propertys: ReadStorage<'a, CProperty>,
    turn_speeds: ReadStorage<'a, TurnSpeed>,
    radii: ReadStorage<'a, CollisionRadius>,
    searcher: Read<'a, Searcher>,
    /// Debug only：驗證 hero 是否進入 polygon 但未被 blocker 擋
    regions: Read<'a, BlockedRegions>,
    buff_store: Read<'a, omoba_core::runtime::ability_runtime::BuffStore>,
    is_buildings: ReadStorage<'a, IsBuilding>,
}

#[derive(SystemData)]
pub struct HeroMoveWrite<'a> {
    pos: WriteStorage<'a, Pos>,
    move_targets: WriteStorage<'a, MoveTarget>,
    facings: WriteStorage<'a, Facing>,
    /// Present only after an authoritative purchase. Setup does not insert a ledger.
    shop_undo: ShopUndoMove<'a>,
}

/// Exclusive ledger fetch that stays absent until the shop kernel inserts it.
struct ShopUndoMove<'a>(Option<shred::FetchMut<'a, super::super::shop::ShopUndoLedger>>);

impl<'a> SystemData<'a> for ShopUndoMove<'a> {
    fn setup(_world: &mut shred::World) {}

    fn fetch(world: &'a shred::World) -> Self {
        Self(world.try_fetch_mut::<super::super::shop::ShopUndoLedger>())
    }

    fn reads() -> Vec<shred::ResourceId> {
        Vec::new()
    }

    fn writes() -> Vec<shred::ResourceId> {
        vec![shred::ResourceId::new::<super::super::shop::ShopUndoLedger>()]
    }
}

#[derive(Default)]
pub struct Sys;

/// Check a stationary circle against public terrain, never hidden dynamic units.
pub(crate) fn hits_any(
    new_center: SimVec2,
    radius: Fixed64,
    _searcher: &Searcher,
    _radii: &ReadStorage<CollisionRadius>,
    _self_entity: specs::Entity,
    regions: &BlockedRegions,
) -> bool {
    path_hits_regions(new_center, new_center, radius, regions)
}

/// Public geometry only; hidden dynamic entities must not alter prediction.
/// Up to this many regions a direct scan is cheaper than the shared index lookup.
const TERRAIN_SCAN_LIMIT: usize = 32;

pub(crate) fn path_hits_regions(
    from: SimVec2, to: SimVec2, radius: Fixed64, regions: &BlockedRegions,
) -> bool {
    // Hidden dynamic units cannot participate in player-view lockstep path
    // prediction. MOBA hero navigation therefore collides with public static
    // map geometry only; combat/targeting still uses the disclosed Searcher.
    // Large terrains (E187 §5.6: the original nobu map's 305 rectangles) answer through the
    // shared bucketed index; its exact test is the one below.
    if regions.0.len() > TERRAIN_SCAN_LIMIT {
        return crate::tick::hero_command_tick::TerrainIndex::cached(regions).hits(from, to, radius);
    }
    for (at, region) in regions.0.iter().enumerate() {
        if regions.open().contains(&(at as u32)) { continue; }
        if region.points.iter().any(|p| !p.x.is_finite() || !p.y.is_finite()) { return true; }
        // Legacy map/metadata floats are quantized at the static data boundary.
        // All subsequent geometry and radius comparisons use shared integer math.
        let quantize = |p: &vek::Vec2<f32>| SimVec2::new(
            Fixed64::from_raw((f64::from(p.x) * 1024.0).round() as i64),
            Fixed64::from_raw((f64::from(p.y) * 1024.0).round() as i64),
        );
        // Generated rectangles (and legacy quads) need no per-edge heap allocation.
        if let [a,b,c,d] = region.points.as_slice() {
            if omoba_sim::terrain::swept_circle_hits_polygon(from,to,radius,
                &[quantize(a),quantize(b),quantize(c),quantize(d)]) { return true; }
            continue;
        }
        let polygon: Vec<_> = region.points.iter().map(quantize).collect();
        if omoba_sim::terrain::swept_circle_hits_polygon(from,to,radius,&polygon) { return true; }
    }
    false
}

/// Sweep public terrain: try direct movement, X, Y, then stop.
/// 回傳 (新位置, 是否抵達目標範圍)。
pub fn advance_with_collision(
    pos: SimVec2,
    target: SimVec2,
    step: Fixed64,
    radius: Fixed64,
    _searcher: &Searcher,
    _radii: &ReadStorage<CollisionRadius>,
    _self_entity: specs::Entity,
    regions: &BlockedRegions,
) -> (SimVec2, bool) {
    if step <= Fixed64::ZERO { return (pos, false); }
    let diff = target - pos;
    advance_measured(pos, target, diff, diff.length(), step, radius, regions)
}

fn advance_measured(pos: SimVec2, target: SimVec2, diff: SimVec2, distance: Fixed64,
    step: Fixed64, radius: Fixed64, regions: &BlockedRegions) -> (SimVec2, bool) {
    if step <= Fixed64::ZERO { return (pos, false); }
    let regions = &*super::super::unit_blockers::open_around(regions, pos, radius);
    // step.max(1.0) → 如果step < 1，則將閾值視為1.0
    let one = Fixed64::ONE;
    let snap_threshold = if step > one { step } else { one };
    if distance <= snap_threshold {
        if !path_hits_regions(pos, target, radius, regions) {
            return (target, true);
        }
        return (pos, false);
    }
    // Above the snap threshold distance is positive. Reuse the same fixed-point
    // length and divide each axis before multiplying, as Vec2::normalized does.
    let direction = SimVec2::new(diff.x / distance, diff.y / distance);
    let full = pos + direction * step;
    if !path_hits_regions(pos, full, radius, regions) {
        return (full, false);
    }
    let only_x = SimVec2::new(full.x, pos.y);
    if only_x != pos && !path_hits_regions(pos, only_x, radius, regions) {
        return (only_x, false);
    }
    let only_y = SimVec2::new(pos.x, full.y);
    if only_y != pos && !path_hits_regions(pos, only_y, radius, regions) {
        return (only_y, false);
    }
    (pos, false)
}

/// Preserve the admitted bounded direction instead of renormalizing a quantized waypoint.
/// The exact raw step never exceeds the same movement-speed budget as point commands.
fn advance_direction_with_collision(pos: SimVec2, direction: SimVec2, step: Fixed64,
    radius: Fixed64, regions: &BlockedRegions) -> SimVec2 {
    if step<=Fixed64::ZERO {return pos;}
    let regions=&*super::super::unit_blockers::open_around(regions,pos,radius);
    let mul=|axis:Fixed64|Fixed64::from_raw((i128::from(axis.raw())*i128::from(step.raw())/1024) as i64);
    let delta=SimVec2::new(mul(direction.x),mul(direction.y));
    let full=pos+delta;
    if !path_hits_regions(pos,full,radius,regions) {return full;}
    let x=SimVec2::new(full.x,pos.y);
    if x!=pos && !path_hits_regions(pos,x,radius,regions) {return x;}
    let y=SimVec2::new(pos.x,full.y);
    if y!=pos && !path_hits_regions(pos,y,radius,regions) {return y;}
    pos
}

impl<'a> System<'a> for Sys {
    type SystemData = (HeroMoveRead<'a>, HeroMoveWrite<'a>);

    const NAME: &'static str = "hero_move";

    fn run(_job: &mut Job<Self>, (tr, mut tw): Self::SystemData) {
        let dt = tr.dt.0;
        if dt <= Fixed64::ZERO {
            return;
        }
        // dt_f 僅保留用於舊版 f32 廣播有線格式 + CProperty.msd
        // （仍然是 f32；階段 1c 將遷移）。角度數學現在完全是固定64/角度。
        let dt_f = dt.to_f32_for_render();

        // 每 120 tick (~2s) log 一次 searcher 各 index 大小，確認 region 已載入
        let t = TICK_COUNTER.fetch_add(1, Ordering::Relaxed);
        if t % 120 == 0 {
            log::debug!(
                "🔍 searcher sizes: hero={}, creep={}, tower={}, region={}",
                tr.searcher.hero.count(),
                tr.searcher.creep.count(),
                tr.searcher.tower.count(),
                tr.searcher.region.count()
            );
        }

        // par_join 並行處理所有 hero — 各 hero 的 collision query 是 Searcher 的 read-only
        // 操作，可安全並行；&mut tw.pos / &mut tw.facings 由 specs 保證同 entity 只被一個
        // thread 寫入。collect 結果後再一次性 remove move_targets。
        // 注意：ParJoin 在這裡是確定性安全的——每個英雄只寫入自己的 pos/face 儲存槽
        // （規範強制每個實體隔離），且每個實體的固定64/角度數學是與順序無關的。
        // 收集到的「結果」Vec 排序僅是有線格式（廣播順序）；鎖步狀態不受影響。
        let results: Vec<(Option<specs::Entity>, Option<specs::Entity>, (u32, f32, f32, f32))> = (
            &tr.entities,
            &tr.heroes,
            &tr.propertys,
            &mut tw.pos,
            &tw.move_targets,
            &mut tw.facings,
        )
            .par_join()
            .map_init(
                || {
                    prof_span!(guard, "hero_move rayon job");
                    guard
                },
                |_guard, (entity, _hero, property, pos, move_target, facing)| {
                    let position_before = pos.0;
                    let claim = tr.directional_steps.as_ref().filter(|p|p.tick==tr.tick.0)
                        .and_then(|p| {
                            let &(issued,pid,input,_,Some(waypoint))=p.w16_moves.get(&entity)? else {return None};
                            (issued.checked_add(1)==Some(tr.tick.0) && waypoint==move_target.0
                                && !p.directions.contains_key(&entity)).then_some((issued,pid,input))
                        });
                    // Root / stun 狀態：完全凍結（不轉向、不位移、不消耗 MoveTarget）
                    if tr.buff_store.is_rooted(entity) {
                        if let Some((issued,pid,input))=claim {
                            eprintln!("W14M|rooted|{}|{pid}|{input}|{issued}",tr.tick.0);
                        }
                        return (None, None, (entity.id(), pos.0.x.to_f32_for_render(),
                            pos.0.y.to_f32_for_render(), angle_to_rad_f32(facing.0)));
                    }

                    let target = move_target.0;
                    let diff = target - pos.0;
                    let distance = diff.length();
                    // 用 UnitStats 聚合移速（對應 Dota MOVESPEED_BONUS_* / MOVESPEED_ABSOLUTE /
                    // MOVESPEED_MAX/MIN/LIMIT）；建築物會被 is_buildings 跳過（hero 不會）。
                    // CProperty.msd 仍然是 f32（第 1c 階段遷移）；保留 f32 路徑。
                    let stats = omoba_core::runtime::ability_runtime::UnitStats::from_refs(
                        &*tr.buff_store,
                        tr.is_buildings.get(entity).is_some(),
                    );
                    // 階段 1c.4：CProperty.msd / Final_move_speed 為 Fix64（階段 1c.2 / 1c.3）。
                    // dt 是固定64。 step = effective_msd * dt — 總是保持固定64。
                    let effective_msd: Fixed64 = stats.final_move_speed(property.msd, entity);
                    let step: Fixed64 = effective_msd * dt;

                    let mut arrived_entity: Option<specs::Entity> = None;
                    let mut attempted_positive_step = false;

                    // 距離 > 0.5 — 固定 64 from_raw(512) = 0.5
                    if distance > Fixed64::from_raw(512) {
                        // 使用確定性的 Fix64 atan2 計算所需的朝向。
                        let desired_angle: Angle = sim_atan2(diff.y, diff.x);
                        let turn_rate = tr
                            .turn_speeds
                            .get(entity)
                            .map(|t| t.0)
                            .unwrap_or(Fixed64::from_raw(1608)); // π/2 rad/s default
                                                                 // 透過確定性助手轉換（rad/s × s）Fixed64 → 角度刻度。
                        let max_step_ticks = fixed_rad_to_ticks(turn_rate * dt);
                        facing.0 = angle_rotate_toward(facing.0, desired_angle, max_step_ticks);

                        // 面向夾角 < 30° 才能前進 — compare in Angle ticks.
                        let diff_ticks =
                            (desired_angle.ticks() - facing.0.ticks()).rem_euclid(TAU_TICKS);
                        let signed_diff_ticks = if diff_ticks > TAU_TICKS / 2 {
                            diff_ticks - TAU_TICKS
                        } else {
                            diff_ticks
                        };
                        if signed_diff_ticks.abs() < MOVE_ANGLE_THRESHOLD_TICKS {
                            let radius = tr
                                .radii
                                .get(entity)
                                .map(|r| r.0)
                                .unwrap_or(Fixed64::from_i32(30));
                            let regions=omoba_core::runtime::native::rules::world::movement_regions(&tr.buff_store,entity,&tr.regions);
                            let planned_direction=tr.directional_steps.as_ref()
                                .filter(|plan|plan.tick==tr.tick.0).and_then(|plan|plan.directions.get(&entity)).copied();
                            let (new_pos, reached) = if let Some(direction)=planned_direction {
                                (advance_direction_with_collision(pos.0,direction,step,radius,regions),false)
                            } else {
                                advance_measured(pos.0, target, diff, distance, step, radius, regions)
                            };
                            attempted_positive_step = step > Fixed64::from_raw(0);
                            pos.0 = new_pos;
                            if reached {
                                arrived_entity = Some(entity);
                            }
                        }
                        // 角度太大 → 只轉向、不位移（本 tick 不動）
                    } else {
                        arrived_entity = Some(entity);
                    }

                    if let Some((issued,pid,input))=claim {
                        let outcome=if pos.0!=position_before {"first_write"}
                            else if attempted_positive_step {"step_no_displacement"}
                            else if arrived_entity.is_some() {"already_at_target"}
                            else {"no_step"};
                        let (mut qpc,mut hz)=(0_i64,0_i64);
                        #[cfg(windows)]
                        if outcome=="first_write" {
                            #[link(name="Kernel32")]
                            unsafe extern "system" {
                                fn QueryPerformanceCounter(value:*mut i64)->i32;
                                fn QueryPerformanceFrequency(value:*mut i64)->i32;
                            }
                            // Both Win32 functions write a LARGE_INTEGER.
                            if unsafe {QueryPerformanceCounter(&mut qpc)==0
                                || QueryPerformanceFrequency(&mut hz)==0} {
                                qpc=0;hz=0;
                            }
                        }
                        eprintln!("W14M|{outcome}|{}|{pid}|{input}|{issued}|{}:{}|{qpc}|{hz}",
                            tr.tick.0,entity.id(),entity.gen().id());
                    }

                    // 廣播值使用後步位置+後旋轉面向。
                    let out_x = pos.0.x.to_f32_for_render();
                    let out_y = pos.0.y.to_f32_for_render();
                    let out_facing = angle_to_rad_f32(facing.0);
                    if pos.0 != position_before {
                        let source = crate::runtime::canonical_entity_id(entity);
                        let _ = tr.facts.emit(crate::runtime::OrderedFact {
                            key: crate::runtime::FactOrderingKey {
                                tick: tr.tick.0,
                                phase: crate::runtime::FactPhase::Step,
                                canonical_source_order: source,
                                local_ordinal: 0,
                                fact_kind: crate::runtime::FactKind::Movement,
                            },
                            audience: crate::runtime::FactAudience::VisibilityPolicy(
                                omb_script_abi::types::projection_policy_ids::MOVEMENT.into(),
                            ),
                            fact: crate::runtime::ObservableFact::Movement {
                                source,
                                x_mm: pos.0.x.raw(),
                                y_mm: pos.0.y.raw(),
                                facing_ticks: Some(facing.0.ticks()),
                            },
                        });
                    }
                    let moved = (pos.0 != position_before).then_some(entity);
                    (arrived_entity, moved, (entity.id(), out_x, out_y, out_facing))
                },
            )
            .collect();

        // 移除已到達的 MoveTarget（par_join 結束後序列 mutation 才安全）
        for (arrived, _, _) in &results {
            if let Some(entity) = arrived {
                tw.move_targets.remove(*entity);
            }
        }
        if let Some(mut ledger) = tw.shop_undo.0 {
            for (_, moved, _) in &results {
                if let Some(entity) = moved {
                    ledger.note_movement(*entity);
                }
            }
        }
    }
}

/// 角度 → f32 弧度用於舊版 Hero.M 線格式。有損邊界；
/// 內部模擬數學現在保留在角度中。
#[inline]
fn angle_to_rad_f32(a: omoba_sim::Angle) -> f32 {
    (a.ticks() as f32 / TAU_TICKS as f32) * std::f32::consts::TAU
}

#[cfg(test)]
mod tests {
    use super::*;
    use omoba_core::runtime::ability_runtime::BuffStore;
    use specs::{Builder, Join, World, WorldExt};

    fn movement_world() -> (World, specs::Entity) {
        let mut world = World::new();
        world.register::<Faction>();
        world.register::<HeroCommandQueue>();
        world.register::<Hero>();
        world.register::<CProperty>();
        world.register::<CollisionRadius>();
        world.register::<Facing>();
        world.register::<IsBuilding>();
        world.register::<MoveTarget>();
        world.register::<PlayerOwner>();
        world.register::<Pos>();
        world.register::<TAttack>();
        world.register::<TurnSpeed>();
        world.register::<crate::runtime::ReplicaIdentity>();
        world.register::<crate::runtime::DisclosedWardBody>();
        world.insert(DeltaTime(Fixed64::from_raw(1024 / 30)));
        world.insert(Tick(0));
        world.insert(crate::runtime::ObservableFactBuffer::default());
        world.insert(Time::default());
        world.insert(GamePause::default());
        world.insert(GameSpeed::default());
        world.insert(CurrentCreepWave::default());
        world.insert(PendingMoveQueue::default());
        world.insert(PendingTowerSpawnQueue::default());
        world.insert(PendingTowerSellQueue::default());
        world.insert(PendingTowerUpgradeQueue::default());
        world.insert(PendingAbilityUpgradeQueue::default());
        world.insert(PendingAbilityCastQueue::default());
        world.insert(PendingSummonerCastQueue::default());
        world.insert(PendingWardPlacementQueue::default());
        world.insert(WardSettledInputIds::default());
        world.insert(AdmittedCommandIdentities::default());
        world.insert(WardAdmissionEpoch::default());
        world.insert(OwnerWardOutcomeJournal::default());
        world.insert(PendingItemUseQueue::default());
        world.insert(PendingHeroCommandClearQueue::default());
        world.insert(PendingTowerTargetPriorityQueue::default());
        world.insert(PendingDebugCreepSpawnQueue::default());
        world.insert(crate::comp::PendingTowerAbilityCastQueue::default());
        world.insert(Searcher::default());
        world.insert(BlockedRegions::default());
        world.insert(BuffStore::default());
        world.insert(crate::comp::SysMetrics::default());
        world.insert(crate::comp::TickProfile::default());

        let hero = world
            .create_entity()
            .with(Hero::default())
            .with(Faction::new(FactionType::Player, 0))
            .with(PlayerOwner::new(1))
            .with(CProperty {
                hp: Fixed64::from_i32(100),
                mhp: Fixed64::from_i32(100),
                msd: Fixed64::from_i32(120),
                def_physic: Fixed64::ZERO,
                def_magic: Fixed64::ZERO,
            })
            .with(CollisionRadius(Fixed64::from_i32(10)))
            .with(Facing(Angle::ZERO))
            .with(TurnSpeed(Fixed64::from_raw(1608)))
            .with(Pos(SimVec2::new(Fixed64::ZERO, Fixed64::ZERO)))
            .build();

        (world, hero)
    }

    fn thin_wall(world: &mut World) {
        world.write_resource::<BlockedRegions>().0.push(BlockedRegion {
            name: "thin-wall".into(),
            points: vec![vek::Vec2::new(50.0,-30.0),vek::Vec2::new(51.0,-30.0),
                vek::Vec2::new(51.0,30.0),vek::Vec2::new(50.0,30.0)],
        });
    }

    #[test]
    fn collision_sweeps_large_steps_and_never_moves_on_zero_budget() {
        let (mut world, hero)=movement_world();
        thin_wall(&mut world);
        let searcher=world.read_resource::<Searcher>();
        let radii=world.read_storage::<CollisionRadius>();
        let regions=world.read_resource::<BlockedRegions>();
        let target=SimVec2::new(Fixed64::from_i32(100),Fixed64::ZERO);
        for step in [Fixed64::from_i32(100),Fixed64::ZERO,-Fixed64::ONE] {
            assert_eq!(advance_with_collision(SimVec2::ZERO,target,step,Fixed64::from_i32(10),
                &searcher,&radii,hero,&regions),(SimVec2::ZERO,false));
        }
        let near=SimVec2::new(Fixed64::from_i32(1),Fixed64::ZERO);
        assert_eq!(advance_with_collision(SimVec2::ZERO,near,Fixed64::ZERO,Fixed64::ONE,
            &searcher,&radii,hero,&regions),(SimVec2::ZERO,false));
    }

    #[test]
    fn unreachable_goal_walks_to_nearest_reachable_point_and_preserves_next_queued_command_at_60hz() {
        for attack_move in [false,true] {
            for queue_next in [false,true] {
                let (mut world,hero)=movement_world();
                world.write_storage::<CollisionRadius>().insert(hero,CollisionRadius(Fixed64::ONE)).unwrap();
                for (x0,y0,x1,y1) in [(100,-41,101,41),(160,-41,161,41),
                    (100,-41,161,-40),(100,40,161,41)] {
                    world.write_resource::<BlockedRegions>().0.push(BlockedRegion {
                        name:"enclosed-goal".into(),points:vec![
                            vek::Vec2::new(x0 as f32,y0 as f32),vek::Vec2::new(x1 as f32,y0 as f32),
                            vek::Vec2::new(x1 as f32,y1 as f32),vek::Vec2::new(x0 as f32,y1 as f32)],
                    });
                }
                world.write_resource::<DeltaTime>().0=Fixed64::from_raw(1024/60);
                let target=SimVec2::new(Fixed64::from_i32(128),Fixed64::ZERO);
                let next=SimVec2::new(Fixed64::ZERO,Fixed64::from_i32(64));
                world.write_resource::<PendingMoveQueue>().requests.push(PendingHeroCommand { admitted_correlation: 0,
                    owner_pid:1,queued:false,kind:if attack_move {
                        PendingHeroCommandKind::AttackMove {pos:target}
                    } else {PendingHeroCommandKind::MoveTo {pos:target}},
                });
                if queue_next {
                    world.write_resource::<PendingMoveQueue>().requests.push(PendingHeroCommand { admitted_correlation: 0,
                        owner_pid:1,queued:true,kind:PendingHeroCommandKind::MoveTo {pos:next},
                    });
                }
                // E073: an enclosed goal is replaced by the closest reachable point
                // (outside the enclosure); the hero never crosses terrain to get there.
                let nearest={
                    let regions=world.read_resource::<BlockedRegions>();
                    crate::tick::hero_command_tick::static_nearest_reachable(SimVec2::ZERO,target,Fixed64::ONE,
                        &crate::tick::hero_command_tick::TerrainIndex::new(&regions),&mut crate::tick::hero_command_tick::NavMemo::default())
                        .expect("a reachable point closer to the enclosed goal")
                };
                assert!((nearest-target).length()<target.length() && nearest!=target);
                crate::runtime::drain_pending_moves(&mut world);
                let mut previous=SimVec2::ZERO;
                for tick in 1..=300 {
                    world.write_resource::<Tick>().0=tick;
                    crate::comp::run_now::<crate::tick::hero_command_tick::Sys>(&world);
                    crate::comp::run_now::<Sys>(&world);
                    world.maintain();
                    let pos=world.read_storage::<Pos>().get(hero).unwrap().0;
                    assert!(!path_hits_regions(previous,pos,Fixed64::ONE,&world.read_resource::<BlockedRegions>()));
                    assert!(!path_hits_regions(pos,pos,Fixed64::ONE,&world.read_resource::<BlockedRegions>()),"never inside terrain");
                    previous=pos;
                }
                assert!((previous-if queue_next {next} else {nearest}).length()<Fixed64::ONE,
                    "ends at the nearest reachable point (or the next queued order): {previous:?}");
                let queues=world.read_storage::<HeroCommandQueue>();
                let queue=queues.get(hero).unwrap();
                assert!(queue.active.is_none() && queue.queued.is_empty());
                assert!(world.read_storage::<MoveTarget>().get(hero).is_none());
            }
        }
    }

    /// A blocker raised on top of a hero (the earth wall book) holds nobody: the hero walks out,
    /// and the wall then stops it like any other terrain.
    #[test]
    fn a_hero_walks_out_of_a_wall_raised_on_it_and_not_back_through_it() {
        use crate::runtime::native::unit_blockers::{compose, Blocker};
        // The three sections of the earth wall book, over the permanent wall at x 300.
        let wall=[-100,0,100].map(|y|(Blocker {x:0,y,r:80},1)).into_iter().collect();
        for (x,y) in [(200,0),(-200,0),(0,400),(-150,-150),(900,40)] {
            let (mut world,hero)=movement_world();
            let radius=Fixed64::from_i32(30);
            world.write_storage::<CollisionRadius>().insert(hero,CollisionRadius(radius)).unwrap();
            let terrain=BlockedRegions::new(vec![BlockedRegion { name:"map-wall".into(),
                points:vec![vek::Vec2::new(300.0,-30.0),vek::Vec2::new(310.0,-30.0),
                    vek::Vec2::new(310.0,30.0),vek::Vec2::new(300.0,30.0)] }]);
            *world.write_resource::<BlockedRegions>()=compose(terrain.clone(),&wall);
            world.write_resource::<DeltaTime>().0=Fixed64::from_raw(1024/60);
            let target=SimVec2::new(Fixed64::from_i32(x),Fixed64::from_i32(y));
            let order=|world: &mut World,pos| {
                world.write_resource::<PendingMoveQueue>().requests.push(PendingHeroCommand { admitted_correlation: 0,
                    owner_pid:1,queued:false,kind:PendingHeroCommandKind::MoveTo {pos} });
                crate::runtime::drain_pending_moves(world);
            };
            let walk=|world: &mut World,ticks,first: u64| {
                let mut out=false;
                for tick in first..first+ticks {
                    let previous=world.read_storage::<Pos>().get(hero).unwrap().0;
                    world.write_resource::<Tick>().0=tick as _;
                    crate::comp::run_now::<crate::tick::hero_command_tick::Sys>(world);
                    crate::comp::run_now::<Sys>(world);
                    world.maintain();
                    let pos=world.read_storage::<Pos>().get(hero).unwrap().0;
                    let regions=world.read_resource::<BlockedRegions>();
                    assert!(!path_hits_regions(previous,pos,radius,&terrain),"never through permanent terrain");
                    if out { assert!(!path_hits_regions(previous,pos,radius,&regions),"the wall is solid again once left"); }
                    out|=!path_hits_regions(pos,pos,radius,&regions);
                }
                world.read_storage::<Pos>().get(hero).unwrap().0
            };
            order(&mut world,target);
            assert!((walk(&mut world,900,1)-target).length()<Fixed64::ONE,"reaches {x},{y}");
            // The far side again: around the wall now.
            order(&mut world,SimVec2::new(-target.x,-target.y));
            assert!((walk(&mut world,1500,901)+target).length()<Fixed64::ONE,"walks around from {x},{y}");
        }
    }

    #[test]
    fn same_cell_public_terrain_commands_detour_and_arrive_at_60hz() {
        let run=|attack_move| {
            let (mut world,hero)=movement_world();
            world.write_storage::<CollisionRadius>().insert(hero,CollisionRadius(Fixed64::ONE)).unwrap();
            world.write_resource::<BlockedRegions>().0.push(BlockedRegion {
                name:"same-cell-thin-wall".into(),
                points:vec![vek::Vec2::new(20.0,-5.0),vek::Vec2::new(21.0,-5.0),
                    vek::Vec2::new(21.0,5.0),vek::Vec2::new(20.0,5.0)],
            });
            world.write_resource::<DeltaTime>().0=Fixed64::from_raw(1024/60);
            let target=SimVec2::new(Fixed64::from_i32(30),Fixed64::ZERO);
            world.write_resource::<PendingMoveQueue>().requests.push(PendingHeroCommand { admitted_correlation: 0,
                owner_pid:1,queued:false,kind:if attack_move {
                    PendingHeroCommandKind::AttackMove {pos:target}
                } else {PendingHeroCommandKind::MoveTo {pos:target}},
            });
            crate::runtime::drain_pending_moves(&mut world);
            let mut trace=Vec::new();let mut previous=SimVec2::ZERO;
            for tick in 1..=240 {
                world.write_resource::<Tick>().0=tick;
                crate::comp::run_now::<crate::tick::hero_command_tick::Sys>(&world);
                crate::comp::run_now::<Sys>(&world);
                world.maintain();
                let pos=world.read_storage::<Pos>().get(hero).unwrap().0;
                assert!(!path_hits_regions(previous,pos,Fixed64::ONE,&world.read_resource::<BlockedRegions>()));
                trace.push(pos);previous=pos;
            }
            assert!((previous-target).length()<Fixed64::ONE,"same-cell route failed: {previous:?}");
            assert!(trace.iter().any(|p|p.y!=Fixed64::ZERO),"must actually detour");
            trace
        };
        for attack_move in [false,true] {assert_eq!(run(attack_move),run(attack_move));}
    }

    #[test]
    fn public_terrain_move_routes_around_thin_wall_at_60hz() {
        let run=|| {
            let (mut world,hero)=movement_world();
            thin_wall(&mut world);
            world.write_resource::<DeltaTime>().0=Fixed64::from_raw(1024/60);
            let target=SimVec2::new(Fixed64::from_i32(128),Fixed64::ZERO);
            world.write_resource::<PendingMoveQueue>().requests.push(PendingHeroCommand { admitted_correlation: 0,
                owner_pid:1,queued:false,kind:PendingHeroCommandKind::MoveTo { pos:target },
            });
            crate::runtime::drain_pending_moves(&mut world);
            let mut trace=Vec::new();
            for tick in 1..=600 {
                world.write_resource::<Tick>().0=tick;
                crate::comp::run_now::<crate::tick::hero_command_tick::Sys>(&world);
                crate::comp::run_now::<Sys>(&world);
                world.maintain();
                let pos=world.read_storage::<Pos>().get(hero).unwrap().0;
                assert!(!path_hits_regions(pos,pos,Fixed64::from_i32(10),&world.read_resource::<BlockedRegions>()));
                trace.push(pos);
            }
            assert!((trace.last().unwrap().to_owned()-target).length()<Fixed64::ONE,"route did not finish: {:?}",trace.last());
            trace
        };
        assert_eq!(run(),run(),"every-tick movement replay");
    }

    fn buy_boots(world: &mut World, hero: specs::Entity) {
        use crate::runtime::moba_match::{shop_fixture_slot, stop_command_match, MobaMatchPhase};
        use crate::runtime::shop::{transact_moba_shop, ShopCommand};
        use crate::item::{ItemBonus, ItemConfig, ItemRegistry};
        world.register::<Inventory>();
        world.register::<Gold>();
        world.register::<ItemEffects>();
        world.write_storage::<Inventory>().insert(hero, Inventory::default()).unwrap();
        world.write_storage::<Gold>().insert(hero, Gold(400)).unwrap();
        world.write_storage::<ItemEffects>().insert(hero, ItemEffects::default()).unwrap();
        world.insert(ItemRegistry::from_configs(vec![ItemConfig { purchase_group: None,
            id: "moba_boots".into(),
            name: "Boots".into(),
            cost: 300,
            bonus: ItemBonus { ms: 25.0, ..ItemBonus::default() },
            active: None,
            cooldown: 0.0,
            recipe: Vec::new(),
        }]));
        let base = world.create_entity().with(Pos(SimVec2::new(Fixed64::ZERO, Fixed64::ZERO))).build();
        let mut state = stop_command_match(hero, MobaMatchPhase::Playing);
        state.heroes = vec![shop_fixture_slot(1, 0, Some(hero))];
        state.bases = [Some(base), None];
        world.insert(state);
        transact_moba_shop(world, 1, ShopCommand::Buy("moba_boots".into())).unwrap();
    }

    #[test]
    fn shop_undo_hero_move_system_invalidates_only_real_displacement() {
        use crate::runtime::shop::{undo_moba_shop, ShopError, ShopUndoLedger, ShopUndoRequest};
        let moved = |world: &World, hero| world.read_storage::<Pos>().get(hero).unwrap().0;
        let (mut world, hero) = movement_world();
        assert!(world.try_fetch::<ShopUndoLedger>().is_none());
        let _ = world.write_storage::<MoveTarget>().insert(
            hero, MoveTarget(SimVec2::new(Fixed64::from_i32(100), Fixed64::ZERO)));
        crate::comp::run_now::<Sys>(&world);
        world.maintain();
        assert!(moved(&world, hero).x > Fixed64::ZERO);
        assert!(world.try_fetch::<ShopUndoLedger>().is_none(), "system setup must not insert a ledger");

        let (mut world, hero) = movement_world();
        buy_boots(&mut world, hero);
        let start = moved(&world, hero);
        let _ = world.write_storage::<MoveTarget>().insert(
            hero, MoveTarget(SimVec2::new(Fixed64::from_i32(100), Fixed64::ZERO)));
        crate::comp::run_now::<Sys>(&world);
        world.maintain();
        assert!(moved(&world, hero).x > start.x);
        assert_eq!(undo_moba_shop(&mut world, 1, ShopUndoRequest::Newest), Err(ShopError::UndoUnavailable));
        assert_eq!(world.read_storage::<Gold>().get(hero).unwrap().0, 100);
        assert_eq!(world.read_storage::<Inventory>().get(hero).unwrap().slots[0].as_ref().unwrap().item_id, "moba_boots");

        let (mut world, hero) = movement_world();
        buy_boots(&mut world, hero);
        let start = moved(&world, hero);
        let _ = world.write_storage::<MoveTarget>().insert(
            hero, MoveTarget(SimVec2::new(Fixed64::ZERO, Fixed64::from_i32(100))));
        crate::comp::run_now::<Sys>(&world);
        world.maintain();
        assert_eq!(moved(&world, hero), start);
        assert_eq!(undo_moba_shop(&mut world, 1, ShopUndoRequest::Newest).unwrap(), 1);
        assert_eq!(world.read_storage::<Gold>().get(hero).unwrap().0, 400);

        let (mut world, hero) = movement_world();
        buy_boots(&mut world, hero);
        world.write_resource::<BuffStore>().add(
            hero, omb_script_abi::buff_ids::BuffId::Root.as_str(), Fixed64::from_i32(5), serde_json::json!({}));
        let start = moved(&world, hero);
        let _ = world.write_storage::<MoveTarget>().insert(
            hero, MoveTarget(SimVec2::new(Fixed64::from_i32(100), Fixed64::ZERO)));
        crate::comp::run_now::<Sys>(&world);
        world.maintain();
        assert_eq!(moved(&world, hero), start);
        assert_eq!(undo_moba_shop(&mut world, 1, ShopUndoRequest::Newest).unwrap(), 1);

        let (mut world, hero) = movement_world();
        buy_boots(&mut world, hero);
        world.write_resource::<BlockedRegions>().0.push(BlockedRegion {
            name: "shop-undo-block".into(),
            points: vec![vek::Vec2::new(1.0, -40.0), vek::Vec2::new(30.0, -40.0),
                vek::Vec2::new(30.0, 40.0), vek::Vec2::new(1.0, 40.0)],
        });
        let start = moved(&world, hero);
        let _ = world.write_storage::<MoveTarget>().insert(
            hero, MoveTarget(SimVec2::new(Fixed64::from_i32(100), Fixed64::ZERO)));
        crate::comp::run_now::<Sys>(&world);
        world.maintain();
        assert_eq!(moved(&world, hero), start);
        assert_eq!(undo_moba_shop(&mut world, 1, ShopUndoRequest::Newest).unwrap(), 1);
        assert_eq!(world.read_storage::<Gold>().get(hero).unwrap().0, 400);
    }

    #[test]
    fn hero_with_move_target_advances_position() {
        let (mut world, hero) = movement_world();
        let _ = world.write_storage::<MoveTarget>().insert(
            hero,
            MoveTarget(SimVec2::new(Fixed64::from_i32(100), Fixed64::ZERO)),
        );
        let start = world.read_storage::<Pos>().get(hero).unwrap().0;

        crate::comp::run_now::<Sys>(&world);
        world.maintain();

        let end = world.read_storage::<Pos>().get(hero).unwrap().0;
        assert!(
            end.x > start.x,
            "expected hero x to advance, start={:?} end={:?}",
            start,
            end
        );
    }

    #[test]
    fn pending_move_command_advances_hero_after_command_tick() {
        let (mut world, hero) = movement_world();
        let start = world.read_storage::<Pos>().get(hero).unwrap().0;
        {
            let mut q = world.write_resource::<PendingMoveQueue>();
            q.requests.push(PendingHeroCommand { admitted_correlation: 0,
                owner_pid: 1,
                queued: false,
                kind: PendingHeroCommandKind::MoveTo {
                    pos: SimVec2::new(Fixed64::from_i32(100), Fixed64::ZERO),
                },
            });
        }

        crate::runtime::drain_pending_moves(&mut world);
        world.maintain();
        crate::comp::run_now::<crate::tick::hero_command_tick::Sys>(&world);
        world.maintain();
        crate::comp::run_now::<Sys>(&world);
        world.maintain();

        let end = world.read_storage::<Pos>().get(hero).unwrap().0;
        assert!(
            end.x > start.x,
            "expected pending MoveTo to advance hero, start={:?} end={:?}",
            start,
            end
        );
    }

    #[test]
    fn lockstep_move_input_advances_on_following_tick() {
        let (mut world, hero) = movement_world();
        world.insert(crate::comp::SandboxMode(false));
        world.insert(PendingPlayerInputs {
            tick: 1,
            inputs: vec![(
                1,
                crate::runtime::PlayerInput {
                    action: Some(crate::runtime::PlayerInputEnum::MoveTo(
                        crate::runtime::MoveTo {
                            target: Some(crate::runtime::Vec2I {
                                x: 100 * 1024,
                                y: 0,
                            }),
                            queued: false,
                        },
                    )),
                },
            )],
        });
        let start = world.read_storage::<Pos>().get(hero).unwrap().0;

        world.write_resource::<Tick>().0 = 1;
        crate::comp::run_now::<crate::tick::player_input_tick::Sys>(&world);
        world.maintain();
        crate::runtime::drain_pending_moves(&mut world);
        world.maintain();

        world.write_resource::<PendingPlayerInputs>().inputs.clear();
        world.write_resource::<Tick>().0 = 2;
        crate::comp::run_now::<crate::tick::hero_command_tick::Sys>(&world);
        world.maintain();
        crate::comp::run_now::<Sys>(&world);
        world.maintain();

        let end = world.read_storage::<Pos>().get(hero).unwrap().0;
        assert!(
            end.x > start.x,
            "expected lockstep MoveTo to advance next tick, start={:?} end={:?}",
            start,
            end
        );
    }

    #[test]
    fn td1_initialized_hero_moves_after_pending_move() {
        let scene = std::path::PathBuf::from(env!("CARGO_MANIFEST_DIR"))
            .parent()
            .expect("repo root")
            .join("scripts/lua_data/TD_1");
        assert!(scene.exists(), "{} missing", scene.display());

        let mut world =
            crate::runtime::create_world_for_scene(&scene).expect("TD_1 world should initialize");
        let hero = {
            let entities = world.entities();
            let heroes = world.read_storage::<Hero>();
            let owners = world.read_storage::<PlayerOwner>();
            (&entities, &heroes, &owners)
                .join()
                .find_map(|(entity, _hero, owner)| (owner.player_id == 1).then_some(entity))
                .expect("player 1 hero")
        };
        let start = world.read_storage::<Pos>().get(hero).unwrap().0;
        {
            let mut q = world.write_resource::<PendingMoveQueue>();
            q.requests.push(PendingHeroCommand { admitted_correlation: 0,
                owner_pid: 1,
                queued: false,
                kind: PendingHeroCommandKind::MoveTo {
                    pos: start + SimVec2::new(Fixed64::from_i32(120), Fixed64::ZERO),
                },
            });
        }

        crate::runtime::drain_pending_moves(&mut world);
        world.maintain();
        let mut dispatcher = crate::runtime::build_phase3_dispatcher().expect("dispatcher");
        for tick in 1..=20u64 {
            world.write_resource::<Tick>().0 = tick;
            world.write_resource::<DeltaTime>().0 = Fixed64::from_raw(1024 / 30);
            dispatcher.dispatch(&world);
            world.maintain();
        }

        let end = world.read_storage::<Pos>().get(hero).unwrap().0;
        assert!(
            (end - start).length() > Fixed64::from_i32(50),
            "expected TD_1 hero to move at gameplay speed, start={:?} end={:?}",
            start,
            end
        );
    }
}
