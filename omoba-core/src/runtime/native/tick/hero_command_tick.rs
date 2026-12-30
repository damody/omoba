use crate::comp::*;
use crate::runtime::combat_controls::AcquisitionIntent;
use crate::runtime::native::combat_acquisition::{
    acquire, assess_direct_target, AcquisitionRequest, CombatAcquisitionView, DirectStatus,
    DisclosureContext,
};
use crate::tick::hero_move_tick::path_hits_regions;
use omoba_core::runtime::ability_runtime::BuffStore;
use omoba_sim::{fixed::SCALE, Fixed64, Vec2 as SimVec2};
use rayon::prelude::*;
use specs::{shred, Entities, Join, Read, ReadStorage, SystemData, Write, WriteStorage};
use std::collections::{BTreeSet, VecDeque};

/// The path memo's and terrain buckets' keys are small integers; std's SipHash was most of the
/// path search's lookups (E521). rustc's FxHash: deterministic, and only lookups depend on it.
#[derive(Default, Clone, Copy)]
struct FxHasher(u64);

impl FxHasher {
    fn add(&mut self, word: u64) { self.0 = (self.0.rotate_left(5) ^ word).wrapping_mul(0x51_7c_c1_b7_27_22_0a_95); }
}

impl std::hash::Hasher for FxHasher {
    fn write(&mut self, bytes: &[u8]) {
        for chunk in bytes.chunks(8) {
            let mut word = [0u8; 8];
            word[..chunk.len()].copy_from_slice(chunk);
            self.add(u64::from_le_bytes(word));
        }
    }
    fn write_u64(&mut self, n: u64) { self.add(n); }
    fn write_i64(&mut self, n: i64) { self.add(n as u64); }
    fn finish(&self) -> u64 { self.0 }
}

type FxMap<K, V> = std::collections::HashMap<K, V, std::hash::BuildHasherDefault<FxHasher>>;

const PATH_GRID_WORLD_UNITS: i64 = 64;
const PATH_GRID_RAW: i64 = PATH_GRID_WORLD_UNITS * SCALE;
/// How far past the box around start and goal a search looks for a way round (1024 units): on nobu
/// a ramp can lie well beside the cliff the click crosses.
const PATH_GRID_MARGIN: i64 = 16;
const MAX_PATH_GRID_SPAN: i64 = 96;
/// Bot travel admission's second, wider search box (E187 §5.5: forest detours on nobu).
const TRAVEL_GRID_MARGIN: i64 = 32;

#[derive(SystemData)]
pub struct HeroCommandData<'a> {
    dt: Read<'a, DeltaTime>,
    tick: Read<'a, Tick>,
    directional_steps: Option<Write<'a, crate::runtime::input_scheme::DirectionalStepPlan>>,
    admitted_directions: Option<Read<'a, crate::runtime::input_scheme::AdmittedDirectionalSteps>>,
    entities: Entities<'a>,
    heroes: ReadStorage<'a, Hero>,
    pos: ReadStorage<'a, Pos>,
    factions: ReadStorage<'a, Faction>,
    attacks: ReadStorage<'a, TAttack>,
    radii: ReadStorage<'a, CollisionRadius>,
    searcher: Read<'a, Searcher>,
    regions: Read<'a, BlockedRegions>,
    /// Static terrain memo kept across ticks (wall clock only, never state).
    nav_memos: Option<Write<'a, HeroNavMemos>>,
    buff_store: Read<'a, omoba_core::runtime::ability_runtime::BuffStore>,
    is_buildings: ReadStorage<'a, IsBuilding>,
    queues: WriteStorage<'a, HeroCommandQueue>,
    move_targets: WriteStorage<'a, MoveTarget>,
    properties: ReadStorage<'a, CProperty>,
    owners: ReadStorage<'a, PlayerOwner>,
    visibility: Option<Read<'a, crate::runtime::TeamVisibilityRuntime>>,
    moba: Option<Read<'a, crate::runtime::MobaMatch>>,
    disclosed_recalls: Option<Read<'a, super::super::cast_windup::DisclosedRecallingOwners>>,
    casts: Option<Read<'a, super::super::cast_windup::AbilityWindups>>,
    disclosed_priority: Option<Read<'a, crate::runtime::DisclosedMovementPriority>>,
    admitted: Option<Read<'a, crate::runtime::native::combat_acquisition::AdmittedCombatPreferences>>,
    attack_gate: Option<Read<'a, crate::runtime::filtered_specs::DisclosedAttackabilityGate>>,
    disclosed_wards: Option<Read<'a, crate::runtime::filtered_specs::DisclosedWardCandidates>>,
    retaliation: Option<Read<'a, super::super::retaliation::HeroRetaliation>>,
    replica_identities: ReadStorage<'a, crate::runtime::ReplicaIdentity>,
    ward_bodies: ReadStorage<'a, crate::runtime::DisclosedWardBody>,
}

#[derive(Clone, Debug)]
pub(crate) struct HeroCommandDecision {
    entity: specs::Entity,
    queue: HeroCommandQueue,
    next_waypoint: Option<SimVec2>,
    direction: Option<SimVec2>,
}

#[derive(Default)]
pub struct Sys;

impl<'a> System<'a> for Sys {
    type SystemData = HeroCommandData<'a>;

    const NAME: &'static str = "hero_command";

    fn run(_job: &mut Job<Self>, mut data: Self::SystemData) {
        let arrive_eps = Fixed64::from_raw(768);
        // Built once per distinct terrain, not every tick (E187 §5.6).
        let terrain = TerrainIndex::cached(&data.regions);
        // Each hero's memo lives across ticks (E521): in the world's resource when it keeps one, else
        // with this thread, like static_next_waypoint. A memo only holds public terrain answers and is
        // cleared when the terrain fingerprint changes, so keeping it changes no path, and heroes that
        // search in the same tick do it side by side.
        thread_local! { static MEMOS: std::cell::RefCell<HeroNavMemos> = std::cell::RefCell::new(HeroNavMemos::default()); }
        let mut memos = match data.nav_memos.as_deref_mut() {
            Some(memos) => std::mem::take(memos),
            None => MEMOS.with(|memos| memos.try_borrow_mut().map(|mut memos| std::mem::take(&mut *memos)).unwrap_or_default()),
        };
        let hero_ids: BTreeSet<specs::Entity> = (&data.entities, &data.heroes)
            .join()
            .map(|(entity, _hero)| entity)
            .collect();
        let mut decisions: Vec<_> = {
            let disclosure = DisclosureContext::resolve(
                data.disclosed_priority.is_some(),
                data.moba.is_some(),
                data.visibility.as_deref(),
            );
            let acquisition = CombatAcquisitionView {
                entities: &data.entities,
                positions: &data.pos,
                radii: &data.radii,
                health: &data.properties,
                factions: &data.factions,
                owners: &data.owners,
                heroes: &hero_ids,
                searcher: &*data.searcher,
                disclosure,
                admitted: data.admitted.as_deref(),
                attack_gate: data.attack_gate.as_deref(),
                match_state: data.moba.as_deref(),
                disclosed_wards: data.disclosed_wards.as_deref(),
                replica_identities: &data.replica_identities,
                ward_bodies: &data.ward_bodies,
                buffs: Some(&*data.buff_store),
            };
            let rows: Vec<(specs::Entity, Pos)> = (&data.entities, &data.heroes, &data.pos).join().map(|(entity, _hero, pos)| (entity, *pos)).collect();
            memos.0.retain(|entity, _| rows.iter().any(|row| row.0 == *entity));
            let jobs: Vec<(specs::Entity, Pos, NavMemo)> = rows.into_iter().map(|(entity, pos)| (entity, pos, memos.0.remove(&entity).unwrap_or_default())).collect();
            let data = &data;
            let (decided, kept): (Vec<_>, Vec<_>) = jobs.into_par_iter().with_max_len(1)
                .map(|(entity, pos, memo)| {
                    let _held = TerrainIndex::hold_as(&data.regions, terrain.clone());
                    let nav = std::cell::RefCell::new(memo);
                    let read = HeroCommandRead {
                        pos: &data.pos,
                        factions: &data.factions,
                        attacks: &data.attacks,
                        radii: &data.radii,
                        searcher: &*data.searcher,
                        regions: &*data.regions,
                        terrain: &terrain,
                        nav: &nav,
                        buff_store: &*data.buff_store,
                        is_buildings: &data.is_buildings,
                    };
                    let decision = (|| {
                    let queue = data.queues.get(entity);
                    let direction = data.owners.get(entity)
                        .and_then(|owner| data.moba.as_ref().map(|state| state.direction_for_source(owner.player_id, entity)))
                        .or_else(|| data.admitted_directions.as_ref().filter(|steps| steps.tick == data.tick.0)
                            .and_then(|steps| steps.rows.get(&entity)).map(|step| step.direction))
                        .unwrap_or(SimVec2::ZERO);
                    if direction==SimVec2::ZERO && data.casts.as_ref().is_some_and(|casts|casts.0.contains_key(&entity)) {
                        return Some(HeroCommandDecision {entity,queue:queue.cloned().unwrap_or_default(),
                            next_waypoint:None,direction:None});
                    }
                    if direction != SimVec2::ZERO && data.properties.get(entity).is_some_and(|p| p.hp > Fixed64::ZERO)
                        && !super::super::cast_windup::hero_recalling(data.moba.as_deref(),data.disclosed_recalls.as_deref(),&data.owners,entity)
                    {
                        let stats = crate::runtime::ability_runtime::UnitStats::from_refs(&*data.buff_store, data.is_buildings.get(entity).is_some());
                        let speed = stats.final_move_speed(data.properties.get(entity).expect("checked hero property").msd, entity);
                        return Some(decide_keyboard_direction(&read, &acquisition, entity, pos.0, queue.cloned().unwrap_or_default(),
                            direction, speed * data.dt.0, data.dt.0, arrive_eps));
                    }
                    queue.map(|queue| decide_hero_command(
                        &read,
                        &acquisition,
                        entity,
                        pos.0,
                        auto_engage(data, &acquisition, entity, pos.0, queue.clone()),
                        arrive_eps,
                    ))
                    })();
                    (decision, (entity, nav.into_inner()))
                })
                .unzip();
            memos.0.extend(kept);
            decided.into_iter().flatten().collect()
        };
        decisions.sort_by_key(|decision| decision.entity.id());
        match data.nav_memos.as_deref_mut() {
            Some(kept) => *kept = memos,
            None => MEMOS.with(|kept| if let Ok(mut kept) = kept.try_borrow_mut() { *kept = memos; }),
        }

        if let Some(plan)=data.directional_steps.as_mut() {
            plan.tick=data.tick.0;plan.directions.clear();
            let now16=plan.tick;
            plan.w16_moves.retain(|_,row|row.0.checked_add(1)==Some(now16));
            for decision in &decisions {
                if let Some(row) = plan.w16_moves.get_mut(&decision.entity) {
                    let expected = Some(HeroCommand::MoveTo { pos:row.3 });
                    if decision.direction.is_none() && decision.queue.active==expected
                        && decision.queue.queued.is_empty()
                        && data.queues.get(decision.entity).is_some_and(|q| q.active==expected && q.queued.is_empty()) {
                        row.4=decision.next_waypoint;
                    }
                }
                if let Some(direction)=decision.direction {plan.directions.insert(decision.entity,direction);}
            }
        }

        for decision in decisions {
            if let Some(queue) = data.queues.get_mut(decision.entity) {
                *queue = decision.queue;
            } else {
                // Keep an empty queue after the first held direction so that
                // neutral/expired leases retire their previous MoveTarget.
                let _ = data.queues.insert(decision.entity, decision.queue);
            }
            match decision.next_waypoint {
                Some(target) => {
                    let _ = data
                        .move_targets
                        .insert(decision.entity, MoveTarget(target));
                }
                None => {
                    data.move_targets.remove(decision.entity);
                }
            }
        }
    }
}

/// A held direction never invokes path finding or invents a remote MoveTo.
/// Explicit attacks retain their legal target; windup/impact pause movement,
/// while cooldown/backswing permit movement. Point-click behavior is unchanged.
fn decide_keyboard_direction(
    data: &HeroCommandRead<'_, '_>, acquisition: &CombatAcquisitionView<'_, '_>,
    entity: specs::Entity, pos: SimVec2, mut queue: HeroCommandQueue,
    direction: SimVec2, step: Fixed64, dt: Fixed64, arrive_eps: Fixed64,
) -> HeroCommandDecision {
    if let Some(HeroCommand::AttackTarget {target,..})=queue.active {
        if !matches!(assess_direct_target(acquisition,entity,target),Some(DirectStatus::Legal{..})) {
            queue.advance();
        }
    }
    // Explicit point commands and Hold keep their existing arbitration. A new
    // directional press retires these through the authenticated input router.
    if queue.active.is_some() && !matches!(queue.active,Some(HeroCommand::AttackTarget{..})) {
        return decide_hero_command(data,acquisition,entity,pos,queue,arrive_eps);
    }
    let mut hold = false;
    if let Some(attack)=data.attacks.get(entity) {
        hold=attack.asd_count < Fixed64::ZERO;
        if let Some(HeroCommand::AttackTarget{target,..})=queue.active {
            let stats=crate::runtime::ability_runtime::UnitStats::from_refs(&*data.buff_store,data.is_buildings.get(entity).is_some());
            let multiplier=stats.final_attack_speed_mult(entity).max(Fixed64::from_raw(10));
            let mut clock=attack.asd_count;
            let ready=crate::tick::attack_phase::advance_attack_phase(&mut clock,dt,attack.asd.v/multiplier)
                == crate::tick::attack_phase::AttackPhaseStep::Ready;
            if ready {
                hold |= acquire(acquisition,AcquisitionRequest{source:entity,intent:AcquisitionIntent::AttackTarget,
                    command_point:None,range:stats.final_attack_range(attack.range.v,entity),explicit_target:Some(target)}).is_some();
            }
        }
    }
    let next_waypoint=(!hold && step>Fixed64::ZERO).then(||pos+direction*(step*Fixed64::from_i32(2)+Fixed64::ONE));
    HeroCommandDecision{entity,queue,direction:next_waypoint.map(|_|direction),next_waypoint}
}

/// The original game's acquisition (Dota AttackAcquisitionRange, templates/game_rules.lua): an
/// idle hero with no order goes after a recent attacker within its acquisition range (a camp
/// included, retaliation.rs), else the nearest enemy within it (camps never pulled). A target
/// already in attack range is left to hero_tick, which attacks without moving. Authority only:
/// the chase is committed to replicas through movement and attack facts.
fn auto_engage(
    data: &HeroCommandData<'_>,
    acquisition: &CombatAcquisitionView<'_, '_>,
    entity: specs::Entity,
    pos: SimVec2,
    mut queue: HeroCommandQueue,
) -> HeroCommandQueue {
    let Some(state) = data.moba.as_deref() else { return queue };
    let Some(rules) = state.config.game_rules else { return queue };
    if queue.active.is_some() || !queue.queued.is_empty()
        || !data.properties.get(entity).is_some_and(|p| p.hp > Fixed64::ZERO)
        || data.casts.as_ref().is_some_and(|casts| casts.0.contains_key(&entity))
        // Moving ends a channel; the engage waits for it, as hero_tick's attack does.
        || data.buff_store.has(entity, super::super::ability_channel::STATUS)
        || data.buff_store.has(entity, super::super::recovery_channel::STATUS)
        || super::super::cast_windup::hero_recalling(data.moba.as_deref(), data.disclosed_recalls.as_deref(), &data.owners, entity) {
        return queue;
    }
    let Some(attack) = data.attacks.get(entity) else { return queue };
    let stats = crate::runtime::ability_runtime::UnitStats::from_refs(&*data.buff_store, data.is_buildings.get(entity).is_some());
    let attack_range = stats.final_attack_range(attack.range.v, entity);
    // The hero's own AttackAcquisitionRange (source unit), else the game rules' hero default.
    let own = data.heroes.get(entity).and_then(|hero| omoba_template_ids::hero_by_name(&hero.id))
        .and_then(omoba_template_ids::active_hero_stats).and_then(|stats| stats.acquisition_range);
    let acquisition_range = own.unwrap_or(Fixed64::from_i32(rules.hero_acquisition_range.min(i32::MAX as u32) as i32))
        .max(attack_range);
    let attacker = data.retaliation.as_deref().filter(|_| !state.showcase_holds_fire(entity))
        .and_then(|hits| super::super::retaliation::attacker(hits, entity, state.elapsed))
        .filter(|attacker| matches!(assess_direct_target(acquisition, entity, *attacker),
            Some(DirectStatus::Legal { position }) if acquisition.reaches(entity, pos, *attacker, position, acquisition_range)));
    let target = attacker.or_else(|| acquire(acquisition, AcquisitionRequest { source: entity, intent: AcquisitionIntent::Idle,
        command_point: None, range: acquisition_range, explicit_target: None }));
    if let Some(target) = target {
        // Edge to edge, the same reach hero_tick attacks with (E555).
        let in_range = data.pos.get(target).is_some_and(|at| acquisition.reaches(entity, pos, target, at.0, attack_range));
        if !in_range { queue.active = Some(HeroCommand::AttackTarget { target, chase_origin: None }); }
    }
    queue
}

fn decide_hero_command(
    data: &HeroCommandRead<'_, '_>,
    acquisition: &CombatAcquisitionView<'_, '_>,
    entity: specs::Entity,
    pos: SimVec2,
    mut queue: HeroCommandQueue,
    arrive_eps: Fixed64,
) -> HeroCommandDecision {
    let mut next_waypoint = None;

    for _ in 0..=HeroCommandQueue::LIMIT {
        let Some(command) = queue.active else {
            break;
        };
        match command {
            HeroCommand::HoldPosition => break,
            HeroCommand::MoveTo { pos: target } => {
                if (target - pos).length() <= arrive_eps {
                    queue.advance();
                    continue;
                }
                next_waypoint = plan_next_waypoint(data, entity, pos, target);
                if next_waypoint.is_none() {
                    log::warn!(
                        "hero_command: rejecting unreachable MoveTo for entity {:?} target=({:.1},{:.1})",
                        entity,
                        target.x.to_f32_for_render(),
                        target.y.to_f32_for_render()
                    );
                    queue.advance();
                    continue;
                }
                break;
            }
            HeroCommand::AttackMove { pos: target } => {
                if (target - pos).length() <= arrive_eps {
                    queue.advance();
                    continue;
                }
                if attack_move_should_hold(acquisition, data, entity, target) {
                    next_waypoint = None;
                    break;
                }
                next_waypoint = plan_next_waypoint(data, entity, pos, target);
                if next_waypoint.is_none() {
                    log::warn!(
                        "hero_command: rejecting unreachable AttackMove for entity {:?} target=({:.1},{:.1})",
                        entity,
                        target.x.to_f32_for_render(),
                        target.y.to_f32_for_render()
                    );
                    queue.advance();
                    continue;
                }
                break;
            }
            HeroCommand::AttackTarget {
                target,
                chase_origin,
            } => {
                let Some(step) = resolve_attack_target_command(
                    acquisition,
                    data,
                    entity,
                    pos,
                    target,
                    chase_origin,
                )
                else {
                    queue.advance();
                    continue;
                };
                match step {
                    AttackTargetStep::Hold => {
                        next_waypoint = None;
                        break;
                    }
                    AttackTargetStep::Chase { target_pos, origin } => {
                        queue.active = Some(HeroCommand::AttackTarget {
                            target,
                            chase_origin: Some(origin),
                        });
                        next_waypoint = plan_next_waypoint(data, entity, pos, target_pos);
                        if next_waypoint.is_none() {
                            log::warn!(
                                "hero_command: rejecting unreachable AttackTarget chase for entity {:?} target {:?}",
                                entity,
                                target
                            );
                            queue.advance();
                            continue;
                        }
                        break;
                    }
                }
            }
        }
    }

    if queue.total_len() > HeroCommandQueue::LIMIT {
        log::warn!("hero_command: queue advance guard tripped for {:?}", entity);
        queue.clear_all();
        next_waypoint = None;
    }

    HeroCommandDecision {
        entity,
        queue,
        next_waypoint,
        direction: None,
    }
}

enum AttackTargetStep {
    Hold,
    Chase {
        target_pos: SimVec2,
        origin: SimVec2,
    },
}

struct HeroCommandRead<'a, 'b> {
    pos: &'b ReadStorage<'a, Pos>,
    factions: &'b ReadStorage<'a, Faction>,
    attacks: &'b ReadStorage<'a, TAttack>,
    radii: &'b ReadStorage<'a, CollisionRadius>,
    searcher: &'b Searcher,
    regions: &'b BlockedRegions,
    terrain: &'b TerrainIndex,
    nav: &'b std::cell::RefCell<NavMemo>,
    buff_store: &'b BuffStore,
    is_buildings: &'b ReadStorage<'a, IsBuilding>,
}

fn attack_phase_locks_animation(data: &HeroCommandRead<'_, '_>, entity: specs::Entity) -> bool {
    matches!(
        data.attacks.get(entity).map(|attack| attack.attack_phase),
        Some(AttackSequencePhase::Windup | AttackSequencePhase::Backswing)
    )
}

fn attack_move_should_hold(
    acquisition: &CombatAcquisitionView<'_, '_>,
    data: &HeroCommandRead<'_, '_>,
    entity: specs::Entity,
    command_point: SimVec2,
) -> bool {
    if attack_phase_locks_animation(data, entity) {
        return true;
    }
    let Some(range) = effective_attack_range(data, entity) else {
        return false;
    };
    acquire(
        acquisition,
        AcquisitionRequest {
            source: entity,
            intent: AcquisitionIntent::AttackMove,
            command_point: Some(command_point),
            range,
            explicit_target: None,
        },
    )
    .is_some()
}

fn resolve_attack_target_command(
    acquisition: &CombatAcquisitionView<'_, '_>,
    data: &HeroCommandRead<'_, '_>,
    entity: specs::Entity,
    pos: SimVec2,
    target: specs::Entity,
    chase_origin: Option<SimVec2>,
) -> Option<AttackTargetStep> {
    let status = assess_direct_target(acquisition, entity, target)?;
    let DirectStatus::Legal { position: target_pos } = status else {
        return None;
    };
    if attack_phase_locks_animation(data, entity) {
        return Some(AttackTargetStep::Hold);
    }
    let attack_range = effective_attack_range(data, entity)?;
    // Approach stops at the same edge-to-edge reach the attack starts at (E555).
    if acquisition.reaches(entity, pos, target, target_pos, attack_range) {
        return Some(AttackTargetStep::Hold);
    }
    let origin = chase_origin.unwrap_or(pos);
    // Half the reach, so a range-0 melee body still chases (E555).
    let reach = crate::runtime::combat_controls::attack_reach(attack_range, acquisition.radius(entity), acquisition.radius(target));
    let leash = reach * Fixed64::from_raw(512);
    if (pos - origin).length() > leash {
        return None;
    }
    Some(AttackTargetStep::Chase { target_pos, origin })
}

fn effective_attack_range(
    data: &HeroCommandRead<'_, '_>,
    entity: specs::Entity,
) -> Option<Fixed64> {
    let atk = data.attacks.get(entity)?;
    let stats = omoba_core::runtime::ability_runtime::UnitStats::from_refs(
        &*data.buff_store,
        data.is_buildings.get(entity).is_some(),
    );
    Some(stats.final_attack_range(atk.range.v, entity))
}

fn plan_next_waypoint(
    data: &HeroCommandRead<'_, '_>,
    entity: specs::Entity,
    from: SimVec2,
    target: SimVec2,
) -> Option<SimVec2> {
    let _lap = crate::runtime::span_probe::span("hc.path");
    // A flyer goes straight over terrain and trees (E397).
    if omoba_core::runtime::native::rules::world::flying_for_pathing(data.buff_store, entity) { return Some(target); }
    let radius = data.radii.get(entity).map(|r| r.0).unwrap_or_else(|| Fixed64::from_i32(20));
    match super::super::unit_blockers::open_around(data.regions, from, radius) {
        std::borrow::Cow::Borrowed(_) => static_next_waypoint_with(from, target, radius, data.terrain, &mut data.nav.borrow_mut()),
        std::borrow::Cow::Owned(open) => static_next_waypoint(from, target, radius, &open),
    }
}

/// Public terrain, quantized once. `hits` returns exactly what
/// `path_hits_regions` returns for the same regions (any non-finite point
/// blocks everything); it only skips the per-call quantization and allocation.
/// Some of its polygons may be open ([`BlockedRegions::opened`]): they stop nobody. Such an index
/// shares everything else with that of the whole terrain and costs nothing to make.
pub(crate) struct TerrainIndex {
    shape: std::sync::Arc<TerrainShape>,
    open: Vec<u32>,
    fingerprint: u64,
}

struct TerrainShape {
    polygons: Vec<Vec<SimVec2>>,
    nonfinite: bool,
    fingerprint: u64,
    /// Broad phase (E187 §5.6: the original nobu map has 305 gridnav rectangles): polygon indices
    /// by the TERRAIN_BUCKET_RAW cells their bounds touch, and each polygon's inclusive raw
    /// bounds. Polygons with a coordinate beyond the geometry bound are in `always`, because the
    /// exact test reports them as hit wherever they are.
    buckets: FxMap<(i64, i64), Vec<u32>>,
    bounds: Vec<[i64; 4]>,
    always: Vec<u32>,
}

/// Broad phase bucket edge: 512 world units.
const TERRAIN_BUCKET_RAW: i64 = 512 * SCALE;
/// A query covering more buckets than this scans every polygon instead.
const TERRAIN_BUCKET_QUERY_LIMIT: i64 = 1024;

impl TerrainShape {
    /// Bounds and buckets of the quantized polygons; the exact test stays
    /// `swept_circle_hits_polygon`, so `hits` answers exactly as a full scan would.
    fn build_broad_phase(&mut self) {
        let max = omoba_sim::terrain::MAX_GEOMETRY_RAW;
        for (index, polygon) in self.polygons.iter().enumerate() {
            let bound = [polygon.iter().map(|p| p.x.raw()).min().unwrap_or(0), polygon.iter().map(|p| p.y.raw()).min().unwrap_or(0),
                polygon.iter().map(|p| p.x.raw()).max().unwrap_or(0), polygon.iter().map(|p| p.y.raw()).max().unwrap_or(0)];
            self.bounds.push(bound);
            // Fewer than three points never hit.
            if polygon.len() < 3 { continue; }
            if polygon.iter().any(|p| p.x.raw().unsigned_abs() > max as u64 || p.y.raw().unsigned_abs() > max as u64) {
                self.always.push(index as u32);
                continue;
            }
            for cx in bound[0].div_euclid(TERRAIN_BUCKET_RAW)..=bound[2].div_euclid(TERRAIN_BUCKET_RAW) {
                for cy in bound[1].div_euclid(TERRAIN_BUCKET_RAW)..=bound[3].div_euclid(TERRAIN_BUCKET_RAW) {
                    self.buckets.entry((cx, cy)).or_default().push(index as u32);
                }
            }
        }
    }

    fn new(regions: &BlockedRegions) -> Self {
        let mut fingerprint: u64 = 0xcbf2_9ce4_8422_2325;
        let mut mix = |value: i64| {
            for byte in value.to_le_bytes() {
                fingerprint = (fingerprint ^ u64::from(byte)).wrapping_mul(0x0000_0100_0000_01b3);
            }
        };
        let mut nonfinite = false;
        let mut polygons = Vec::with_capacity(regions.0.len());
        mix(regions.0.len() as i64);
        for region in &regions.0 {
            if region.points.iter().any(|p| !p.x.is_finite() || !p.y.is_finite()) {
                nonfinite = true;
                mix(-1);
                continue;
            }
            let polygon: Vec<SimVec2> = region.points.iter().map(|p| SimVec2::new(
                Fixed64::from_raw((f64::from(p.x) * 1024.0).round() as i64),
                Fixed64::from_raw((f64::from(p.y) * 1024.0).round() as i64))).collect();
            mix(polygon.len() as i64);
            for point in &polygon { mix(point.x.raw()); mix(point.y.raw()); }
            polygons.push(polygon);
        }
        let mut index = Self { polygons, nonfinite, fingerprint, buckets: Default::default(), bounds: Vec::new(), always: Vec::new() };
        index.build_broad_phase();
        index
    }

    /// Whether one of the polygons not in `open` is hit.
    fn hits(&self, from: SimVec2, to: SimVec2, radius: Fixed64, open: &[u32]) -> bool {
        if self.nonfinite { return true; }
        let max = omoba_sim::terrain::MAX_GEOMETRY_RAW;
        let bounded = |v: SimVec2| v.x.raw().unsigned_abs() <= max as u64 && v.y.raw().unsigned_abs() <= max as u64;
        let full_scan = || self.polygons.iter().enumerate()
            .any(|(index, polygon)| !open.contains(&(index as u32)) && omoba_sim::terrain::swept_circle_hits_polygon(from, to, radius, polygon));
        // Out-of-range inputs: the exact test decides for every polygon.
        if radius.raw() < 0 || radius.raw() > max || !bounded(from) || !bounded(to) { return full_scan(); }
        let r = radius.raw();
        let query = [from.x.raw().min(to.x.raw()) - r, from.y.raw().min(to.y.raw()) - r,
            from.x.raw().max(to.x.raw()) + r, from.y.raw().max(to.y.raw()) + r];
        let cells = [query[0].div_euclid(TERRAIN_BUCKET_RAW), query[1].div_euclid(TERRAIN_BUCKET_RAW),
            query[2].div_euclid(TERRAIN_BUCKET_RAW), query[3].div_euclid(TERRAIN_BUCKET_RAW)];
        if (cells[2] - cells[0] + 1) * (cells[3] - cells[1] + 1) > TERRAIN_BUCKET_QUERY_LIMIT { return full_scan(); }
        let test = |index: u32| !open.contains(&index) && omoba_sim::terrain::swept_circle_hits_polygon(from, to, radius, &self.polygons[index as usize]);
        if self.always.iter().any(|index| test(*index)) { return true; }
        // A polygon outside every bucket the query box touches has bounds disjoint from it, which
        // the exact test's own broad phase rejects; inside, the same inclusive bounds come first.
        for cx in cells[0]..=cells[2] {
            for cy in cells[1]..=cells[3] {
                let Some(bucket) = self.buckets.get(&(cx, cy)) else { continue };
                for &index in bucket {
                    let b = self.bounds[index as usize];
                    if query[2] < b[0] || query[0] > b[2] || query[3] < b[1] || query[1] > b[3] { continue; }
                    if test(index) { return true; }
                }
            }
        }
        false
    }
}

impl TerrainIndex {
    pub(crate) fn new(regions: &BlockedRegions) -> Self { Self::of(std::sync::Arc::new(TerrainShape::new(regions)), regions.open()) }

    fn of(shape: std::sync::Arc<TerrainShape>, open: &[u32]) -> Self {
        let fingerprint = open.iter().fold(shape.fingerprint, |all, index| (all.rotate_left(17) ^ (u64::from(*index) + 1)).wrapping_mul(0x9e37_79b9_7f4a_7c15));
        Self { shape, open: open.to_vec(), fingerprint }
    }

    pub(crate) fn hits(&self, from: SimVec2, to: SimVec2, radius: Fixed64) -> bool { self.shape.hits(from, to, radius, &self.open) }

    /// The match's terrain index, built once per distinct terrain (E187 §5.6): callers that only
    /// hold `BlockedRegions` share it instead of rebuilding it on every query.
    pub(crate) fn cached(regions: &BlockedRegions) -> std::sync::Arc<TerrainIndex> {
        if let Some(held) = HELD_TERRAIN.with(|held| held.borrow().iter().rev()
            .find(|row| row.address == std::ptr::from_ref(regions) as usize).map(|row| row.index.clone())) {
            return held;
        }
        if !regions.open().is_empty() {
            let held = HELD_TERRAIN.with(|held| held.borrow().iter().rev().find(|row| row.regions.same_rows(regions) && row.regions.open().is_empty())
                .map(|row| row.index.shape.clone()));
            let shape = held.unwrap_or_else(|| Self::cached(&regions.closed()).shape.clone());
            return std::sync::Arc::new(Self::of(shape, regions.open()));
        }
        thread_local! {
            /// Oldest first.
            static CACHE: std::cell::RefCell<Vec<(BlockedRegions, std::sync::Arc<TerrainIndex>)>> = const { std::cell::RefCell::new(Vec::new()) };
        }
        // Reused only for bit-identical points (the exact geometry the index was built from): the very
        // same list, or, once for each new list, one that reads the same.
        let equal = |known: &BlockedRegions| known.0.len() == regions.0.len() && known.0.iter().zip(&regions.0).all(|(a, b)|
            a.points.len() == b.points.len() && a.points.iter().zip(&b.points).all(|(a, b)| (a.x.to_bits(), a.y.to_bits()) == (b.x.to_bits(), b.y.to_bits())));
        CACHE.with(|cache| {
            if let Some((_, index)) = cache.borrow().iter().rev().find(|(known, _)| known.same(regions)) { return index.clone(); }
            if let Some((known, index)) = cache.borrow_mut().iter_mut().rev().find(|(known, _)| equal(known)) {
                *known = regions.clone();
                return index.clone();
            }
            // One thread builds it, the others take it.
            static BUILT: std::sync::Mutex<Vec<(BlockedRegions, std::sync::Arc<TerrainIndex>)>> = std::sync::Mutex::new(Vec::new());
            let mut built = BUILT.lock().unwrap_or_else(|poisoned| poisoned.into_inner());
            let known = built.iter().rev().find(|(known, _)| known.same(regions)).or_else(|| built.iter().rev().find(|(known, _)| equal(known))).map(|(_, index)| index.clone());
            let index = known.unwrap_or_else(|| {
                let _lap = crate::runtime::span_probe::tally("nav.index");
                let index = std::sync::Arc::new(TerrainIndex::new(regions));
                if built.len() >= 8 { built.remove(0); }
                built.push((regions.clone(), index.clone()));
                index
            });
            drop(built);
            let mut cache = cache.borrow_mut();
            if cache.len() >= 4 { cache.remove(0); }
            cache.push((regions.clone(), index.clone()));
            index
        })
    }

    /// Answers `cached` for these very `regions` without comparing every point again, until the
    /// guard drops. The guard borrows `regions`, so they cannot change or move while it lives. A
    /// system that asks for many paths in one tick holds it (nobu: 1,869 regions a comparison).
    pub(crate) fn hold(regions: &BlockedRegions) -> HeldTerrain<'_> {
        Self::hold_as(regions, Self::cached(regions))
    }

    /// The same on another thread, with the index somebody already found for these very `regions`:
    /// every worker of a parallel section would compare all the points for itself.
    pub(crate) fn hold_as(regions: &BlockedRegions, index: std::sync::Arc<TerrainIndex>) -> HeldTerrain<'_> {
        HELD_TERRAIN.with(|held| held.borrow_mut().push(HeldRow { address: std::ptr::from_ref(regions) as usize, regions: regions.clone(), index }));
        HeldTerrain { _regions: regions, _thread: std::marker::PhantomData }
    }
}

struct HeldRow { address: usize, regions: BlockedRegions, index: std::sync::Arc<TerrainIndex> }

thread_local! {
    static HELD_TERRAIN: std::cell::RefCell<Vec<HeldRow>> = const { std::cell::RefCell::new(Vec::new()) };
}

/// See [`TerrainIndex::hold`].
#[must_use]
pub(crate) struct HeldTerrain<'a> { _regions: &'a BlockedRegions, _thread: std::marker::PhantomData<*const ()> }

impl Drop for HeldTerrain<'_> {
    fn drop(&mut self) {
        let address = std::ptr::from_ref(self._regions) as usize;
        HELD_TERRAIN.with(|held| {
            let mut held = held.borrow_mut();
            if let Some(at) = held.iter().rposition(|row| row.address == address) { held.remove(at); }
        });
    }
}

/// Memo of the static grid tests (a cell centre blocked, or the edge between
/// two cell centres blocked) per radius. They depend only on public terrain,
/// so a memo hit is the same bool the geometry would return; it is cleared
/// whenever the terrain fingerprint changes and bounded in size.
/// Each living hero's own.
#[derive(Default)]
pub struct HeroNavMemos(std::collections::HashMap<specs::Entity, NavMemo>);

#[derive(Default)]
pub struct NavMemo {
    fingerprint: Option<u64>,
    /// The grids of the radii asked for so far, shared with every other memo of the same terrain.
    grids: Vec<(i64, std::sync::Arc<NavGrid>)>,
    /// Cells and edges outside the grids.
    cells: FxMap<(i64, GridKey), bool>,
    edges: FxMap<(i64, GridKey, GridKey), bool>,
    parent: Vec<u32>,
    /// Finished searches: the first cell of the route, or `None` when there is none.
    routes: FxMap<SearchKey, Option<GridKey>>,
    /// Finished [`static_nearest_reachable`] searches: the reachable cell closest to the goal cell.
    nearest: FxMap<SearchKey, GridKey>,
}

/// Everything a bounded search reads besides the public terrain. The exact start and target only
/// enter it through the edges that touch them, so two searches with the same cells and the same
/// blocked end edges walk the same cells in the same order and give the same answer. A unit that
/// walks inside one cell therefore reuses its search instead of flooding the box every tick.
#[derive(Clone, Copy, PartialEq, Eq, Hash)]
struct SearchKey {
    radius: i64,
    margin: i64,
    start: GridKey,
    goal: GridKey,
    /// Bit i: the edge from the exact start to its i-th neighbour is blocked (or that cell is).
    start_edges: u8,
    /// Bit i: the edge from the goal cell's i-th neighbour to the exact target is blocked.
    goal_edges: u8,
}

/// The static tests of one terrain and radius around the map's origin, one word per cell: bit 0
/// the centre was tested, bit 1 it is blocked, bits 8 + i the edge to its i-th neighbour was
/// tested, bits 16 + i that edge or the neighbour's centre is blocked. Every thread shares it: each bit has one possible
/// value, so it does not matter which thread tests first.
struct NavGrid(Vec<std::sync::atomic::AtomicU32>);

impl NavGrid {
    /// Cells from the origin to each side: +-16,384 world units.
    const HALF: i64 = 256;
    const SIDE: i64 = Self::HALF * 2;
    /// Grids kept for the process (1 MiB each); the oldest goes first.
    const KEPT: usize = 32;

    fn shared(fingerprint: u64, radius: i64) -> std::sync::Arc<Self> {
        static GRIDS: std::sync::Mutex<Vec<(u64, i64, std::sync::Arc<NavGrid>)>> = std::sync::Mutex::new(Vec::new());
        let mut grids = GRIDS.lock().unwrap_or_else(|poisoned| poisoned.into_inner());
        if let Some((_, _, grid)) = grids.iter().find(|row| row.0 == fingerprint && row.1 == radius) { return grid.clone(); }
        if grids.len() >= Self::KEPT { grids.remove(0); }
        let grid = std::sync::Arc::new(Self((0..Self::SIDE * Self::SIDE).map(|_| Default::default()).collect()));
        grids.push((fingerprint, radius, grid.clone()));
        grid
    }

    fn word(&self, key: GridKey) -> Option<&std::sync::atomic::AtomicU32> {
        let (x, y) = (key.x + Self::HALF, key.y + Self::HALF);
        ((0..Self::SIDE).contains(&x) && (0..Self::SIDE).contains(&y)).then(|| &self.0[(y * Self::SIDE + x) as usize])
    }

    /// The sides of `key` known to be closed and those known to be open, one bit a side.
    fn known_sides(&self, key: GridKey) -> (u32, u32) {
        let bits = self.word(key).map_or(0, |word| word.load(std::sync::atomic::Ordering::Relaxed));
        let (tested, blocked) = ((bits >> 8) & 0xff, (bits >> 16) & 0xff);
        (tested & blocked, tested & !blocked)
    }

    fn answer(word: &std::sync::atomic::AtomicU32, tested: u32, blocked: u32, test: impl FnOnce() -> bool) -> bool {
        use std::sync::atomic::Ordering::Relaxed;
        let bits = word.load(Relaxed);
        if bits & tested != 0 { return bits & blocked != 0; }
        let hit = test();
        word.fetch_or(tested | if hit { blocked } else { 0 }, Relaxed);
        hit
    }
}

impl NavMemo {
    const MAX_ENTRIES: usize = 2_000_000;
    const MAX_SEARCHES: usize = 100_000;
    /// Memos a thread keeps: units inside blockers each ask about a terrain with those open.
    const TERRAINS: usize = 24;

    /// The memo of this terrain among `memos`, the one asked last at the end; the one not asked for longest makes room.
    fn of<'a>(memos: &'a mut Vec<Self>, terrain: &TerrainIndex) -> &'a mut Self {
        let memo = match memos.iter().rposition(|memo| memo.fingerprint == Some(terrain.fingerprint)) {
            Some(at) if at + 1 == memos.len() => return memos.last_mut().unwrap(),
            Some(at) => memos.remove(at),
            None if memos.len() >= Self::TERRAINS => memos.remove(0),
            None => Self::default(),
        };
        memos.push(memo);
        memos.last_mut().unwrap()
    }

    fn sync(&mut self, terrain: &TerrainIndex) {
        if self.fingerprint != Some(terrain.fingerprint) || self.grids.len() > NavGrid::KEPT || self.cells.len() + self.edges.len() > Self::MAX_ENTRIES {
            self.grids.clear();
            self.cells.clear();
            self.edges.clear();
            self.routes.clear();
            self.nearest.clear();
            self.fingerprint = Some(terrain.fingerprint);
        }
        if self.routes.len() + self.nearest.len() > Self::MAX_SEARCHES {
            self.routes.clear();
            self.nearest.clear();
        }
    }

    /// The grid of the whole terrain. What it calls clear is clear with some of it open as well; what it
    /// calls blocked then has to be tested.
    fn grid(&mut self, terrain: &TerrainIndex, radius: Fixed64) -> &std::sync::Arc<NavGrid> {
        let at = self.grids.iter().position(|(held, _)| *held == radius.raw()).unwrap_or_else(|| {
            self.grids.push((radius.raw(), NavGrid::shared(terrain.shape.fingerprint, radius.raw())));
            self.grids.len() - 1
        });
        &self.grids[at].1
    }

    fn cell_blocked(&mut self, terrain: &TerrainIndex, radius: Fixed64, key: GridKey) -> bool {
        if let Some(word) = self.grid(terrain, radius).word(key) {
            let blocked = NavGrid::answer(word, 1, 2, || terrain.shape.hits(grid_pos(key), grid_pos(key), radius, &[]));
            if !blocked || terrain.open.is_empty() { return blocked; }
        }
        *self.cells.entry((radius.raw(), key))
            .or_insert_with(|| terrain.hits(grid_pos(key), grid_pos(key), radius))
    }

    /// Whether a unit in cell `from` cannot walk to `to`, which is `neighbors(from)[side]`: the
    /// cell or the edge to it is blocked.
    fn step_blocked(&mut self, terrain: &TerrainIndex, radius: Fixed64, from: GridKey, side: usize, to: GridKey) -> bool {
        if self.cell_blocked(terrain, radius, to) {
            if let Some(word) = self.grid(terrain, radius).word(from) {
                NavGrid::answer(word, 1 << (8 + side), 1 << (16 + side), || true);
            }
            return true;
        }
        if let Some(word) = self.grid(terrain, radius).word(from) {
            let blocked = NavGrid::answer(word, 1 << (8 + side), 1 << (16 + side), || terrain.shape.hits(grid_pos(from), grid_pos(to), radius, &[]));
            if !blocked || terrain.open.is_empty() { return blocked; }
        }
        *self.edges.entry((radius.raw(), from, to))
            .or_insert_with(|| terrain.hits(grid_pos(from), grid_pos(to), radius))
    }

    /// `target` is the exact target of the goal cell, or `None` when the goal cell is an ordinary cell.
    fn search_key(&mut self, terrain: &TerrainIndex, radius: Fixed64, margin: i64, from: SimVec2, start: GridKey,
        goal: GridKey, target: Option<SimVec2>) -> SearchKey {
        let (mut start_edges, mut goal_edges) = (0u8, 0u8);
        for (bit, next) in neighbors(start).into_iter().enumerate() {
            let blocked = match target {
                Some(target) if next == goal => terrain.hits(from, target, radius),
                _ => self.cell_blocked(terrain, radius, next) || terrain.hits(from, grid_pos(next), radius),
            };
            start_edges |= u8::from(blocked) << bit;
        }
        if let Some(target) = target {
            for (bit, last) in neighbors(goal).into_iter().enumerate() {
                // The start's own edge to the goal is in `start_edges`; a blocked cell is never left.
                let blocked = last != start
                    && (self.cell_blocked(terrain, radius, last) || terrain.hits(grid_pos(last), target, radius));
                goal_edges |= u8::from(blocked) << bit;
            }
        }
        SearchKey { radius: radius.raw(), margin, start, goal, start_edges, goal_edges }
    }
}

/// Shared bounded, deterministically ordered search over public terrain only.
/// Heroes preserve their existing grid behavior; NPCs try a clear direct path first.
pub(crate) fn static_next_waypoint(
    from: SimVec2,
    target: SimVec2,
    radius: Fixed64,
    regions: &BlockedRegions,
) -> Option<SimVec2> {
    let regions = &*super::super::unit_blockers::open_around(regions, from, radius);
    // The shared index and memo (E187 §5.6): both only cache public terrain answers.
    thread_local! { static MEMOS: std::cell::RefCell<Vec<NavMemo>> = const { std::cell::RefCell::new(Vec::new()) }; }
    let terrain = TerrainIndex::cached(regions);
    MEMOS.with(|memos| match memos.try_borrow_mut() {
        Ok(mut memos) => static_next_waypoint_with(from, target, radius, &terrain, NavMemo::of(&mut memos, &terrain)),
        Err(_) => static_next_waypoint_with(from, target, radius, &terrain, &mut NavMemo::default()),
    })
}

/// Bot travel admission (E187 §5.5). A destination within the searchable span counts when the
/// bounded search finds a path, as before, or when the same search over a box widened by
/// TRAVEL_GRID_MARGIN cells does (a forest detour on nobu leaves the movement search's box; the
/// move order then walks it leg by leg); a destination inside terrain or enclosed is refused.
/// One beyond the span counts when its straight line is clear, as before, or when the point itself
/// is free: the nobu map's 1,564 trees close almost every long line, and the move order resolves
/// such a trip leg by leg (MoveTo / AttackMove head for the reachable cell nearest the pulled-back
/// point), so it is not refused. No search runs for it, so long trips cost no more than before.
/// The pre-E187 maps keep every bot destination within the span, so their answers are unchanged.
pub(crate) fn static_travel_reachable(
    from: SimVec2,
    target: SimVec2,
    radius: Fixed64,
    regions: &BlockedRegions,
) -> bool {
    let regions = &*super::super::unit_blockers::open_around(regions, from, radius);
    if static_next_waypoint(from, target, radius, regions).is_some() { return true; }
    let (start, goal) = (grid_key(from), grid_key(target));
    let terrain = TerrainIndex::cached(regions);
    if (goal.x - start.x).abs() > MAX_PATH_GRID_SPAN || (goal.y - start.y).abs() > MAX_PATH_GRID_SPAN {
        return !terrain.hits(target, target, radius);
    }
    thread_local! { static MEMOS: std::cell::RefCell<Vec<NavMemo>> = const { std::cell::RefCell::new(Vec::new()) }; }
    MEMOS.with(|memos| match memos.try_borrow_mut() {
        Ok(mut memos) => static_next_waypoint_within(from, target, radius, &terrain, NavMemo::of(&mut memos, &terrain), TRAVEL_GRID_MARGIN),
        Err(_) => static_next_waypoint_within(from, target, radius, &terrain, &mut NavMemo::default(), TRAVEL_GRID_MARGIN),
    }).is_some()
}

/// Same search and tie-breaking as the original (FIFO, fixed neighbour
/// order). Static cell and cell-to-cell edge tests come from `memo`; parents
/// live in a dense array over the bounded search box instead of a tree map.
pub(crate) fn static_next_waypoint_with(
    from: SimVec2,
    target: SimVec2,
    radius: Fixed64,
    terrain: &TerrainIndex,
    memo: &mut NavMemo,
) -> Option<SimVec2> {
    static_next_waypoint_within(from, target, radius, terrain, memo, PATH_GRID_MARGIN)
}

/// [`static_next_waypoint_with`] over a search box of `margin` cells around start and goal.
fn static_next_waypoint_within(
    from: SimVec2,
    target: SimVec2,
    radius: Fixed64,
    terrain: &TerrainIndex,
    memo: &mut NavMemo,
    margin: i64,
) -> Option<SimVec2> {
    let _lap = crate::runtime::span_probe::tally("nav.search");
    memo.sync(terrain);
    let start = grid_key(from);
    let goal = grid_key(target);
    if terrain.hits(target, target, radius) { return None; }
    let same_cell = start == goal;
    if same_cell {
        if !terrain.hits(from, target, radius) { return Some(target); }
        // The actual endpoints can lie on opposite sides of a thin obstacle
        // inside one cell. Search outside the cell instead of rejecting them.
    }

    let dx = (goal.x - start.x).abs();
    let dy = (goal.y - start.y).abs();
    if dx > MAX_PATH_GRID_SPAN || dy > MAX_PATH_GRID_SPAN {
        return (!terrain.hits(from, target, radius)).then_some(target);
    }

    // A same-cell search ends on an edge from any cell to the exact target: it is not keyed.
    let key = (!same_cell).then(|| memo.search_key(terrain, radius, margin, from, start, goal, Some(target)));
    if let Some(first) = key.and_then(|key| memo.routes.get(&key).copied()) {
        return first.map(|cell| if cell == goal { target } else { grid_pos(cell) });
    }

    let min_x = start.x.min(goal.x) - margin;
    let max_x = start.x.max(goal.x) + margin;
    let min_y = start.y.min(goal.y) - margin;
    let max_y = start.y.max(goal.y) + margin;
    let width = (max_x - min_x + 1) as usize;
    let index = |key: GridKey| (key.y - min_y) as usize * width + (key.x - min_x) as usize;
    let key_of = |slot: usize| GridKey { x: min_x + (slot % width) as i64, y: min_y + (slot / width) as i64 };
    let unvisited = u32::MAX;
    let mut parent = std::mem::take(&mut memo.parent);
    parent.clear();
    parent.resize(width * (max_y - min_y + 1) as usize, unvisited);

    let mut open = VecDeque::new();
    let mut reached = None;
    parent[index(start)] = index(start) as u32;
    open.push_back(start);

    let grid = memo.grid(terrain, radius).clone();
    while let Some(cur) = open.pop_front() {
        if !same_cell && cur == goal {
            reached = Some(cur);
            break;
        }
        // A same-cell goal cannot reuse the already-visited start key. Treat
        // the precise target as a terminal edge, checked like every other edge.
        if same_cell && cur != start && !terrain.hits(grid_pos(cur), target, radius) {
            reached = Some(cur);
            break;
        }
        // Edges touching the exact start or target position stay live.
        let (closed, clear) = if cur == start { (0, 0) } else { grid.known_sides(cur) };
        // A side the whole terrain closes may be open here.
        let closed = if terrain.open.is_empty() { closed } else { 0 };
        for (side, next) in neighbors(cur).into_iter().enumerate() {
            if closed >> side & 1 != 0 && next != goal { continue; }
            if next.x < min_x || next.x > max_x || next.y < min_y || next.y > max_y {
                continue;
            }
            if parent[index(next)] != unvisited {
                continue;
            }
            let blocked = if cur == start || next == goal {
                if next != goal && memo.cell_blocked(terrain, radius, next) { continue; }
                let edge_from = if cur == start { from } else { grid_pos(cur) };
                let edge_to = if next == goal { target } else { grid_pos(next) };
                terrain.hits(edge_from, edge_to, radius)
            } else {
                clear >> side & 1 == 0 && memo.step_blocked(terrain, radius, cur, side, next)
            };
            if blocked { continue; }
            parent[index(next)] = index(cur) as u32;
            open.push_back(next);
        }
    }

    // A closest reachable cell is not proof that the requested destination is
    // reachable. Never turn an exhausted bounded search into a partial route.
    let mut first = None;
    if let Some(mut cur) = reached {
        loop {
            let prev_slot = parent[index(cur)];
            if prev_slot == unvisited { break; }
            let prev = key_of(prev_slot as usize);
            if prev == start {
                first = Some(cur);
                break;
            }
            if prev == cur { break; }
            cur = prev;
        }
    }
    memo.parent = parent;
    if let Some(key) = key { memo.routes.insert(key, first); }
    first.map(|cell| if cell == goal { target } else { grid_pos(cell) })
}

/// MOBA move-order rule for a destination the hero cannot reach (inside a
/// wall, enclosed, or beyond the searchable span with a blocked line): head
/// for the reachable grid cell closest to it. A far destination is first
/// pulled back along the line to the searchable span. The search is the same
/// bounded FIFO search with the same neighbour order, run to exhaustion; ties
/// keep the earliest cell in search order, so authority and replicas agree.
/// `Some(target)` when the destination itself is reachable; `None` only when
/// no reachable cell is closer than the hero's own cell (it cannot move closer).
pub(crate) fn static_nearest_reachable(
    from: SimVec2,
    target: SimVec2,
    radius: Fixed64,
    terrain: &TerrainIndex,
    memo: &mut NavMemo,
) -> Option<SimVec2> {
    if static_next_waypoint_with(from, target, radius, terrain, memo).is_some() {
        return Some(target);
    }
    memo.sync(terrain);
    let start = grid_key(from);
    let mut goal = grid_key(target);
    let span = MAX_PATH_GRID_SPAN - 1;
    if (goal.x - start.x).abs() > span || (goal.y - start.y).abs() > span {
        let dx = goal.x - start.x;
        let dy = goal.y - start.y;
        let scale = dx.abs().max(dy.abs());
        goal = GridKey { x: start.x + dx * span / scale, y: start.y + dy * span / scale };
    }
    let search = memo.search_key(terrain, radius, PATH_GRID_MARGIN, from, start, goal, None);
    if let Some(best) = memo.nearest.get(&search) {
        return (*best != start).then(|| grid_pos(*best));
    }
    let aim = grid_pos(goal);
    let min_x = start.x.min(goal.x) - PATH_GRID_MARGIN;
    let max_x = start.x.max(goal.x) + PATH_GRID_MARGIN;
    let min_y = start.y.min(goal.y) - PATH_GRID_MARGIN;
    let max_y = start.y.max(goal.y) + PATH_GRID_MARGIN;
    let width = (max_x - min_x + 1) as usize;
    let index = |key: GridKey| (key.y - min_y) as usize * width + (key.x - min_x) as usize;
    let unvisited = u32::MAX;
    let mut parent = std::mem::take(&mut memo.parent);
    parent.clear();
    parent.resize(width * (max_y - min_y + 1) as usize, unvisited);
    let distance = |key: GridKey| {
        let delta = grid_pos(key) - aim;
        i128::from(delta.x.raw()) * i128::from(delta.x.raw()) + i128::from(delta.y.raw()) * i128::from(delta.y.raw())
    };
    let mut best = (distance(start), start);
    let mut open = VecDeque::new();
    parent[index(start)] = index(start) as u32;
    open.push_back(start);
    let grid = memo.grid(terrain, radius).clone();
    while let Some(cur) = open.pop_front() {
        let here = distance(cur);
        if here < best.0 { best = (here, cur); }
        let (closed, clear) = if cur == start { (0, 0) } else { grid.known_sides(cur) };
        // A side the whole terrain closes may be open here.
        let closed = if terrain.open.is_empty() { closed } else { 0 };
        for (side, next) in neighbors(cur).into_iter().enumerate() {
            if closed >> side & 1 != 0 { continue; }
            if next.x < min_x || next.x > max_x || next.y < min_y || next.y > max_y { continue; }
            if parent[index(next)] != unvisited { continue; }
            let blocked = if cur == start { memo.cell_blocked(terrain, radius, next) || terrain.hits(from, grid_pos(next), radius) }
                else { clear >> side & 1 == 0 && memo.step_blocked(terrain, radius, cur, side, next) };
            if blocked { continue; }
            parent[index(next)] = index(cur) as u32;
            open.push_back(next);
        }
    }
    memo.parent = parent;
    memo.nearest.insert(search, best.1);
    (best.1 != start).then(|| grid_pos(best.1))
}

/// Never teleport through a blocked edge, including a near-target snap.
pub(crate) fn static_step_toward(from: SimVec2, target: SimVec2, budget: Fixed64,
    radius: Fixed64, regions: &BlockedRegions) -> SimVec2 {
    if budget <= Fixed64::ZERO { return from; }
    let regions = &*super::super::unit_blockers::open_around(regions, from, radius);
    let waypoint = if !path_hits_regions(from, target, radius, regions) { Some(target) }
        else { static_next_waypoint(from, target, radius, regions) };
    let Some(waypoint) = waypoint else { return from; };
    let next = omoba_sim::navigation::step_toward(from, waypoint, budget);
    if path_hits_regions(from, next, radius, regions) { from } else { next }
}

pub(crate) fn static_advance_route(route: &[SimVec2], cursor: &mut usize,
    from: SimVec2, budget: Fixed64, radius: Fixed64, regions: &BlockedRegions) -> SimVec2 {
    if budget <= Fixed64::ZERO { return from; }
    let regions = &*super::super::unit_blockers::open_around(regions, from, radius);
    // A unit that left its route (a lane creep chasing past a corner) resumes ahead, never walks
    // back to a waypoint it has passed: it has passed one once it is beyond it along the leg that
    // led there and ahead of it along the next leg (E469). On the route this never cuts a corner.
    while *cursor >= 1 && *cursor + 1 < route.len() && {
        let (corner, back, ahead) = (route[*cursor], route[*cursor - 1], route[*cursor + 1]);
        (from - corner).dot(corner - back) >= Fixed64::ZERO && (from - corner).dot(ahead - corner) > Fixed64::ZERO
    } { *cursor += 1; }
    let Some(&target) = route.get(*cursor).or_else(|| route.last()) else { return from; };
    // Looking only at this tick's tiny proposed step would alternate between
    // detouring and walking back toward the wall. Keep the full waypoint query.
    if path_hits_regions(from, target, radius, regions) {
        let next = static_step_toward(from, target, budget, radius, regions);
        if next == target && *cursor < route.len() { *cursor += 1; }
        return next;
    }
    let mut proposed_cursor = *cursor;
    let proposed = omoba_sim::navigation::advance_route(route, &mut proposed_cursor, from, budget);
    if !path_hits_regions(from, proposed, radius, regions) {
        *cursor = proposed_cursor;
        return proposed;
    }
    let next = static_step_toward(from, target, budget, radius, regions);
    if next == target && *cursor < route.len() { *cursor += 1; }
    next
}

#[derive(Copy, Clone, Debug, Eq, PartialEq, Ord, PartialOrd, Hash)]
struct GridKey {
    x: i64,
    y: i64,
}

fn grid_key(pos: SimVec2) -> GridKey {
    GridKey {
        x: round_fixed_to_grid(pos.x.raw()),
        y: round_fixed_to_grid(pos.y.raw()),
    }
}

fn grid_pos(key: GridKey) -> SimVec2 {
    SimVec2::new(
        Fixed64::from_raw(key.x.saturating_mul(PATH_GRID_RAW)),
        Fixed64::from_raw(key.y.saturating_mul(PATH_GRID_RAW)),
    )
}

fn round_fixed_to_grid(raw: i64) -> i64 {
    let q = raw.div_euclid(PATH_GRID_RAW);
    let r = raw.rem_euclid(PATH_GRID_RAW);
    if r.saturating_mul(2) >= PATH_GRID_RAW {
        q + 1
    } else {
        q
    }
}

fn neighbors(key: GridKey) -> [GridKey; 8] {
    [
        GridKey {
            x: key.x + 1,
            y: key.y,
        },
        GridKey {
            x: key.x,
            y: key.y + 1,
        },
        GridKey {
            x: key.x - 1,
            y: key.y,
        },
        GridKey {
            x: key.x,
            y: key.y - 1,
        },
        GridKey {
            x: key.x + 1,
            y: key.y + 1,
        },
        GridKey {
            x: key.x - 1,
            y: key.y + 1,
        },
        GridKey {
            x: key.x - 1,
            y: key.y - 1,
        },
        GridKey {
            x: key.x + 1,
            y: key.y - 1,
        },
    ]
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::collections::BTreeMap;

    #[test]
    fn nearest_reachable_heads_for_the_closest_cell_outside_a_wall_and_refuses_when_enclosed() {
        let p = |x: i32, y: i32| SimVec2::new(Fixed64::from_i32(x), Fixed64::from_i32(y));
        let rect = |name: &str, x0: f32, y0: f32, x1: f32, y1: f32| BlockedRegion { name: name.into(), points: vec![
            vek::Vec2::new(x0, y0), vek::Vec2::new(x1, y0), vek::Vec2::new(x1, y1), vek::Vec2::new(x0, y1)] };
        let radius = Fixed64::from_i32(20);
        // split38: a lane route point inside a jungle wall.
        let wall = BlockedRegions::new(vec![rect("jungle_wall", 400.0, 3300.0, 1000.0, 3420.0)]);
        let terrain = TerrainIndex::new(&wall);
        let mut memo = NavMemo::default();
        let (from, inside) = (p(760, 2560), p(845, 3351));
        assert_eq!(static_next_waypoint_with(from, inside, radius, &terrain, &mut memo), None, "the click itself is unreachable");
        let nearest = static_nearest_reachable(from, inside, radius, &terrain, &mut memo).expect("a closer reachable point");
        assert!(!terrain.hits(nearest, nearest, radius) && static_next_waypoint_with(from, nearest, radius, &terrain, &mut memo).is_some());
        assert!((nearest - inside).length() < (from - inside).length(), "it moves the hero closer");
        assert!(nearest.y < Fixed64::from_i32(3300), "it stops on the hero's side of the wall: {nearest:?}");
        assert_eq!(static_nearest_reachable(from, inside, radius, &terrain, &mut NavMemo::default()), Some(nearest), "deterministic");
        // A reachable destination is kept exactly.
        assert_eq!(static_nearest_reachable(from, p(900, 3000), radius, &terrain, &mut memo), Some(p(900, 3000)));
        // Far destinations are pulled back along the line before searching.
        let far = static_nearest_reachable(from, p(845, 3351 + 30_000), radius, &terrain, &mut memo).expect("far target");
        assert!(far.y > from.y);
        // A pen too small for any other grid cell: the hero cannot get closer, so no
        // order is produced and the caller rejects it with UNREACHABLE.
        let pen = BlockedRegions::new(vec![rect("n", 0.0, 30.0, 60.0, 70.0), rect("s", 0.0, -70.0, 60.0, -30.0),
            rect("w", -40.0, -70.0, 0.0, 70.0), rect("e", 60.0, -70.0, 100.0, 70.0)]);
        let pen_terrain = TerrainIndex::new(&pen);
        assert_eq!(static_nearest_reachable(p(30, 0), p(30, 1000), radius, &pen_terrain, &mut NavMemo::default()), None);
    }

    /// Deterministic queries over every compiled map: the memoized dense planner
    /// returns exactly the reference planner's waypoint, with one memo reused
    /// across all queries (as in the live system) and with a fresh memo.
    #[test]
    fn memoized_planner_matches_reference_on_every_compiled_map() {
        let mut seed: u64 = 0x5eed_1234_abcd_0001;
        let mut next = |bound: i64| {
            seed = seed.wrapping_mul(6364136223846793005).wrapping_add(1442695040888963407);
            ((seed >> 33) as i64).rem_euclid(bound.max(1))
        };
        let mut compared = 0usize;
        for map in omoba_template_ids::MOBA_MAPS {
            let regions = crate::runtime::moba_map_layout::compiled_blocked_regions(map);
            if regions.0.is_empty() { continue; }
            let (mut lo_x, mut lo_y, mut hi_x, mut hi_y) = (i64::MAX, i64::MAX, i64::MIN, i64::MIN);
            for region in map.terrain.iter() {
                lo_x = lo_x.min(i64::from(region.min.0)); lo_y = lo_y.min(i64::from(region.min.1));
                hi_x = hi_x.max(i64::from(region.max.0)); hi_y = hi_y.max(i64::from(region.max.1));
            }
            let (lo_x, lo_y, hi_x, hi_y) = (lo_x - 600, lo_y - 600, hi_x + 600, hi_y + 600);
            let terrain = TerrainIndex::new(&regions);
            let mut shared = NavMemo::default();
            for query in 0..600 {
                let point = |x: i64, y: i64| SimVec2::new(Fixed64::from_raw(x * 1024 + (x % 7) * 37), Fixed64::from_raw(y * 1024 - (y % 5) * 41));
                let from = point(lo_x + next(hi_x - lo_x), lo_y + next(hi_y - lo_y));
                // Mostly nearby targets (the searched case), some far ones (direct case).
                let reach = if query % 5 == 0 { 9000 } else { 2400 };
                let target = SimVec2::new(from.x + Fixed64::from_raw((next(2 * reach) - reach) * 1024),
                    from.y + Fixed64::from_raw((next(2 * reach) - reach) * 1024));
                for radius in [Fixed64::from_i32(20), Fixed64::from_raw(35 * 1024 + 300), Fixed64::from_i32(64)] {
                    let expected = static_next_waypoint_reference(from, target, radius, &regions);
                    assert_eq!(static_next_waypoint_with(from, target, radius, &terrain, &mut shared), expected,
                        "map {} from {:?} target {:?} radius {:?} (shared memo)", map.id, from, target, radius);
                    assert_eq!(static_next_waypoint(from, target, radius, &regions), expected, "fresh memo");
                    compared += 1;
                }
            }
        }
        assert!(compared > 1000, "too few comparisons: {compared}");
    }

    #[test]
    fn terrain_index_matches_path_hits_regions_and_memo_follows_terrain_changes() {
        let wall = |x: f32| BlockedRegions::new(vec![BlockedRegion { name: "wall".into(), points: vec![
            vek::Vec2::new(x, -500.0), vek::Vec2::new(x + 40.0, -500.0), vek::Vec2::new(x + 40.0, 500.0), vek::Vec2::new(x, 500.0)] }]);
        let radius = Fixed64::from_i32(20);
        let p = |x: i32, y: i32| SimVec2::new(Fixed64::from_i32(x), Fixed64::from_i32(y));
        for regions in [wall(100.0), wall(300.0), BlockedRegions::new(vec![BlockedRegion { name: "nan".into(), points: vec![vek::Vec2::new(f32::NAN, 0.0); 4] }])] {
            let index = TerrainIndex::new(&regions);
            for (a, b) in [(p(0, 0), p(400, 0)), (p(0, 0), p(0, 300)), (p(200, 0), p(200, 0)), (p(-50, 600), p(450, 600))] {
                assert_eq!(index.hits(a, b, radius), path_hits_regions(a, b, radius, &regions));
            }
        }
        // One memo across a terrain change must not reuse the old wall's answers.
        let mut memo = NavMemo::default();
        let (from, target) = (p(0, 0), p(400, 0));
        for regions in [wall(100.0), wall(250.0), wall(100.0)] {
            assert_eq!(static_next_waypoint_with(from, target, radius, &TerrainIndex::new(&regions), &mut memo),
                static_next_waypoint_reference(from, target, radius, &regions));
        }
    }

    /// Units walking and chasing in sub-cell steps, as in a match: a remembered search gives the
    /// reference planner's waypoint, and the nearest reachable cell of a fresh search.
    #[test]
    fn remembered_searches_match_fresh_ones_along_walks() {
        let mut seed: u64 = 0x0dd_ba11_5eed_0007;
        let mut next = |bound: i64| {
            seed = seed.wrapping_mul(6364136223846793005).wrapping_add(1442695040888963407);
            ((seed >> 33) as i64).rem_euclid(bound.max(1))
        };
        let (mut asked, mut searched) = (0usize, 0usize);
        for map in omoba_template_ids::MOBA_MAPS {
            let regions = crate::runtime::moba_map_layout::compiled_blocked_regions(map);
            if regions.0.is_empty() { continue; }
            let (lo_x, hi_x) = (map.terrain.iter().map(|r| r.min.0).min().unwrap(), map.terrain.iter().map(|r| r.max.0).max().unwrap());
            let (lo_y, hi_y) = (map.terrain.iter().map(|r| r.min.1).min().unwrap(), map.terrain.iter().map(|r| r.max.1).max().unwrap());
            let terrain = TerrainIndex::new(&regions);
            let mut shared = NavMemo::default();
            for walk in 0..24 {
                let radius = [Fixed64::from_i32(20), Fixed64::from_i32(35), Fixed64::from_i32(64)][walk % 3];
                let mut from = SimVec2::new(Fixed64::from_i32(lo_x + next(i64::from(hi_x - lo_x)) as i32), Fixed64::from_i32(lo_y + next(i64::from(hi_y - lo_y)) as i32));
                let reach = if walk % 6 == 0 { 12_000 } else { 1500 };
                let mut target = SimVec2::new(from.x + Fixed64::from_i32((next(2 * reach) - reach) as i32), from.y + Fixed64::from_i32((next(2 * reach) - reach) as i32));
                for _ in 0..60 {
                    let before = shared.routes.len() + shared.nearest.len();
                    let answer = static_next_waypoint_with(from, target, radius, &terrain, &mut shared);
                    assert_eq!(answer, static_next_waypoint_reference(from, target, radius, &regions), "map {} {from:?} -> {target:?}", map.id);
                    let near = static_nearest_reachable(from, target, radius, &terrain, &mut shared);
                    assert_eq!(near, static_nearest_reachable(from, target, radius, &terrain, &mut NavMemo::default()), "map {} {from:?} -> {target:?}", map.id);
                    asked += 1;
                    searched += usize::from(shared.routes.len() + shared.nearest.len() > before);
                    // The hero steps toward its answer; every other target moves too (a chase).
                    if let Some(step) = answer.or(near) { from = omoba_sim::navigation::step_toward(from, step, Fixed64::from_i32(6)); }
                    if walk % 2 == 1 { target.x = target.x + Fixed64::from_i32(5); target.y = target.y - Fixed64::from_i32(2); }
                }
            }
        }
        assert!(asked > 1000 && searched * 3 < asked, "asked {asked}, searched {searched}");
    }

    /// Release-only timing comparison (ignored by default):
    /// `cargo test --release -p omoba-core --lib -- planner_speedup --ignored --nocapture`
    #[test]
    #[ignore]
    fn planner_speedup_on_compiled_maps() {
        let map = omoba_template_ids::MOBA_MAPS.iter().find(|map| map.id == "three_lane_quick_training")
            .or_else(|| omoba_template_ids::MOBA_MAPS.first()).unwrap();
        let regions = crate::runtime::moba_map_layout::compiled_blocked_regions(map);
        let radius = Fixed64::from_i32(35);
        let queries: Vec<(SimVec2, SimVec2)> = (0..200).map(|i| {
            let x = (i * 137 % 4000) as i32 - 2000; let y = (i * 251 % 4000) as i32 - 2000;
            (SimVec2::new(Fixed64::from_i32(x), Fixed64::from_i32(y)), SimVec2::new(Fixed64::from_i32(x + 1500), Fixed64::from_i32(y - 900)))
        }).collect();
        let started = std::time::Instant::now();
        let reference: Vec<_> = queries.iter().map(|(a, b)| static_next_waypoint_reference(*a, *b, radius, &regions)).collect();
        let reference_ns = started.elapsed().as_nanos();
        let terrain = TerrainIndex::new(&regions);
        let mut memo = NavMemo::default();
        let _warm: Vec<_> = queries.iter().map(|(a, b)| static_next_waypoint_with(*a, *b, radius, &terrain, &mut memo)).collect();
        let started = std::time::Instant::now();
        let memoized: Vec<_> = queries.iter().map(|(a, b)| static_next_waypoint_with(*a, *b, radius, &terrain, &mut memo)).collect();
        let memo_ns = started.elapsed().as_nanos();
        assert_eq!(reference, memoized);
        println!("planner on {}: reference {:.3} ms/query, memoized (warm) {:.3} ms/query, speedup {:.1}x",
            map.id, reference_ns as f64 / 200.0 / 1e6, memo_ns as f64 / 200.0 / 1e6, reference_ns as f64 / memo_ns.max(1) as f64);
    }

    // The pre-memo planner, kept verbatim as the parity reference.
    /// Shared bounded, deterministically ordered search over public terrain only.
    /// Heroes preserve their existing grid behavior; NPCs try a clear direct path first.
    fn static_next_waypoint_reference(
        from: SimVec2,
        target: SimVec2,
        radius: Fixed64,
        regions: &BlockedRegions,
    ) -> Option<SimVec2> {
        let start = grid_key(from);
        let goal = grid_key(target);
        if path_hits_regions(target, target, radius, regions) { return None; }
        let same_cell = start == goal;
        if same_cell {
            if !path_hits_regions(from, target, radius, regions) { return Some(target); }
            // The actual endpoints can lie on opposite sides of a thin obstacle
            // inside one cell. Search outside the cell instead of rejecting them.
        }
    
        let dx = (goal.x - start.x).abs();
        let dy = (goal.y - start.y).abs();
        if dx > MAX_PATH_GRID_SPAN || dy > MAX_PATH_GRID_SPAN {
            return (!path_hits_regions(from, target, radius, regions)).then_some(target);
        }
    
        let min_x = start.x.min(goal.x) - PATH_GRID_MARGIN;
        let max_x = start.x.max(goal.x) + PATH_GRID_MARGIN;
        let min_y = start.y.min(goal.y) - PATH_GRID_MARGIN;
        let max_y = start.y.max(goal.y) + PATH_GRID_MARGIN;
    
        let mut open = VecDeque::new();
        let mut parent: BTreeMap<GridKey, GridKey> = BTreeMap::new();
        let mut reached = None;
        parent.insert(start, start);
        open.push_back(start);
    
        while let Some(cur) = open.pop_front() {
            if !same_cell && cur == goal {
                reached = Some(cur);
                break;
            }
            // A same-cell goal cannot reuse the already-visited start key. Treat
            // the precise target as a terminal edge, checked like every other edge.
            if same_cell && cur != start
                && !path_hits_regions(grid_pos(cur), target, radius, regions) {
                reached = Some(cur);
                break;
            }
            for next in neighbors(cur) {
                if next.x < min_x || next.x > max_x || next.y < min_y || next.y > max_y {
                    continue;
                }
                if parent.contains_key(&next) {
                    continue;
                }
                if next != goal && path_hits_regions(grid_pos(next), grid_pos(next), radius, regions) {
                    continue;
                }
                let edge_from = if cur == start { from } else { grid_pos(cur) };
                let edge_to = if next == goal { target } else { grid_pos(next) };
                if path_hits_regions(edge_from, edge_to, radius, regions) { continue; }
                parent.insert(next, cur);
                open.push_back(next);
            }
        }
    
        // A closest reachable cell is not proof that the requested destination is
        // reachable. Never turn an exhausted bounded search into a partial route.
        let mut cur = reached?;
        while let Some(prev) = parent.get(&cur).copied() {
            if prev == start {
                return Some(if cur == goal { target } else { grid_pos(cur) });
            }
            if prev == cur {
                break;
            }
            cur = prev;
        }
        None
    }
    
    
    use specs::{Builder, World, WorldExt};

    #[test]
    fn npc_static_navigation_detours_and_returns_at_60hz() {
        let from = SimVec2::new(Fixed64::ZERO, Fixed64::ZERO);
        let target = SimVec2::new(Fixed64::from_i32(192), Fixed64::ZERO);
        let regions = BlockedRegions::new(vec![BlockedRegion { name: "thin-npc-wall".into(),
            points: vec![vek::Vec2::new(80.0,-30.0),vek::Vec2::new(81.0,-30.0),
                vek::Vec2::new(81.0,30.0),vek::Vec2::new(80.0,30.0)] }]);
        let radius = Fixed64::from_i32(20);
        let budget = Fixed64::from_i32(240)*Fixed64::from_raw(17);
        let trace = || {
            let mut current = from;
            let mut trace = Vec::new();
            let mut detoured = false;
            for destination in [target,from] {
                for _ in 0..180 {
                    let next = static_step_toward(current,destination,budget,radius,&regions);
                    assert!(!path_hits_regions(current,next,radius,&regions));
                    detoured |= next.y != Fixed64::ZERO;
                    trace.push(next);
                    current = next;
                }
                assert_eq!(current,destination);
            }
            assert!(detoured);
            trace
        };
        assert_eq!(trace(),trace());
        let mut cursor = 1;
        let mut current = from;
        for _ in 0..180 { current = static_advance_route(&[from,target],&mut cursor,current,budget,radius,&regions); }
        assert_eq!(current,target);
        assert_eq!(cursor,2);
        assert_eq!(static_step_toward(from,target,Fixed64::ZERO,radius,&regions),from);
        assert_eq!(static_step_toward(from,target,-budget,radius,&regions),from);
        // An enclosed/blocked endpoint is never snapped into, even with excess budget.
        let inside = SimVec2::new(Fixed64::from_i32(80),Fixed64::ZERO);
        let next = static_step_toward(from,inside,Fixed64::from_i32(1000),radius,&regions);
        assert!(!path_hits_regions(from,next,radius,&regions));
        assert_ne!(next,inside);
    }

    #[test]
    fn grid_rounding_is_deterministic_for_negative_values() {
        assert_eq!(round_fixed_to_grid(0), 0);
        assert_eq!(round_fixed_to_grid(PATH_GRID_RAW / 2 - 1), 0);
        assert_eq!(round_fixed_to_grid(PATH_GRID_RAW / 2), 1);
        assert_eq!(round_fixed_to_grid(-PATH_GRID_RAW / 2), 0);
        assert_eq!(round_fixed_to_grid(-PATH_GRID_RAW / 2 - 1), -1);
    }

    #[test]
    fn neighbors_have_stable_tie_break_order() {
        let ns = neighbors(GridKey { x: 0, y: 0 });
        assert_eq!(
            ns,
            [
                GridKey { x: 1, y: 0 },
                GridKey { x: 0, y: 1 },
                GridKey { x: -1, y: 0 },
                GridKey { x: 0, y: -1 },
                GridKey { x: 1, y: 1 },
                GridKey { x: -1, y: 1 },
                GridKey { x: -1, y: -1 },
                GridKey { x: 1, y: -1 },
            ]
        );
    }

    fn planner_world() -> (World, specs::Entity) {
        let mut world = World::new();
        world.register::<Pos>();
        world.register::<CollisionRadius>();
        world.register::<Faction>();
        world.register::<TAttack>();
        world.register::<IsBuilding>();
        world.register::<RegionBlocker>();
        world.insert(Searcher::default());
        world.insert(BlockedRegions::default());
        world.insert(BuffStore::default());
        let hero = world
            .create_entity()
            .with(Pos(SimVec2::new(Fixed64::ZERO, Fixed64::ZERO)))
            .with(CollisionRadius(Fixed64::from_i32(20)))
            .with(Faction::new(FactionType::Player, 0))
            .build();
        (world, hero)
    }

    fn add_public_blocked_square(world: &mut World, x: i32, y: i32) {
        let half = 30.0;
        world
            .write_resource::<BlockedRegions>()
            .0
            .push(BlockedRegion {
                name: format!("test-{x}-{y}"),
                points: vec![
                    vek::Vec2::new(x as f32 - half, y as f32 - half),
                    vek::Vec2::new(x as f32 + half, y as f32 - half),
                    vek::Vec2::new(x as f32 + half, y as f32 + half),
                    vek::Vec2::new(x as f32 - half, y as f32 + half),
                ],
            });
    }

    fn plan_in_world(world: &World, hero: specs::Entity, from: SimVec2, target: SimVec2) -> Option<SimVec2> {
        let pos=world.read_storage::<Pos>();
        let factions=world.read_storage::<Faction>();
        let attacks=world.read_storage::<TAttack>();
        let radii=world.read_storage::<CollisionRadius>();
        let searcher=world.read_resource::<Searcher>();
        let regions=world.read_resource::<BlockedRegions>();
        let buff_store=world.read_resource::<BuffStore>();
        let is_buildings=world.read_storage::<IsBuilding>();
        plan_next_waypoint(&HeroCommandRead { pos:&pos,factions:&factions,attacks:&attacks,
            radii:&radii,searcher:&searcher,regions:&regions,terrain:&TerrainIndex::new(&regions),nav:&std::cell::RefCell::new(NavMemo::default()),buff_store:&buff_store,is_buildings:&is_buildings },hero,from,target)
    }

    #[test]
    fn planner_checks_edges_not_only_grid_destinations() {
        let (world,hero)=planner_world();
        world.write_storage::<CollisionRadius>().insert(hero,CollisionRadius(Fixed64::ONE)).unwrap();
        world.write_resource::<BlockedRegions>().0.push(BlockedRegion {
            name:"between-grid-cells".into(),
            points:vec![vek::Vec2::new(20.0,-5.0),vek::Vec2::new(21.0,-5.0),
                vek::Vec2::new(21.0,5.0),vek::Vec2::new(20.0,5.0)],
        });
        let target=SimVec2::new(Fixed64::from_i32(64),Fixed64::ZERO);
        let waypoint=plan_in_world(&world,hero,SimVec2::ZERO,target).expect("detour");
        assert_ne!(waypoint,target);
        assert!(waypoint.y!=Fixed64::ZERO);
        assert!(!path_hits_regions(SimVec2::ZERO,waypoint,Fixed64::ONE,&world.read_resource::<BlockedRegions>()));
        // Same-cell targets may detour, but never bypass the swept terrain.
        let close_target=SimVec2::new(Fixed64::from_i32(30),Fixed64::ZERO);
        let waypoint=plan_in_world(&world,hero,SimVec2::ZERO,close_target).expect("same-cell detour");
        assert_ne!(waypoint,close_target);
        assert!(!path_hits_regions(SimVec2::ZERO,waypoint,Fixed64::ONE,&world.read_resource::<BlockedRegions>()));
        assert!(plan_in_world(&world,hero,SimVec2::ZERO,SimVec2::new(Fixed64::from_i32(20),Fixed64::ZERO)).is_none(),
            "an occupied precise target remains unreachable");
        // Out-of-grid-budget fallback remains fail-closed.
        assert!(plan_in_world(&world,hero,SimVec2::ZERO,SimVec2::new(Fixed64::from_i32(10000),Fixed64::ZERO)).is_none());
    }

    #[test]
    fn path_planner_rejects_partial_route_to_enclosed_or_occupied_target() {
        let (world,hero)=planner_world();
        let target=SimVec2::new(Fixed64::from_i32(128),Fixed64::ZERO);
        world.write_storage::<CollisionRadius>().insert(hero,CollisionRadius(Fixed64::ONE)).unwrap();
        for (x0,y0,x1,y1) in [(100,-41,101,41),(160,-41,161,41),
            (100,-41,161,-40),(100,40,161,41)] {
            world.write_resource::<BlockedRegions>().0.push(BlockedRegion {
                name:"enclosed-target".into(),points:vec![
                    vek::Vec2::new(x0 as f32,y0 as f32),vek::Vec2::new(x1 as f32,y0 as f32),
                    vek::Vec2::new(x1 as f32,y1 as f32),vek::Vec2::new(x0 as f32,y1 as f32)],
            });
        }
        assert!(!path_hits_regions(target,target,Fixed64::ONE,&world.read_resource::<BlockedRegions>()));
        for _ in 0..2 {
            assert_eq!(plan_in_world(&world,hero,SimVec2::ZERO,target),None,
                "the reachable x64 cell cannot stand in for the enclosed goal");
        }
        let occupied=SimVec2::new(Fixed64::from_i32(100),Fixed64::ZERO);
        assert_eq!(plan_in_world(&world,hero,SimVec2::ZERO,occupied),None);
        world.write_resource::<BlockedRegions>().0.clear();
        assert!(plan_in_world(&world,hero,SimVec2::ZERO,target).is_some());
    }

    #[test]
    fn path_planner_routes_around_blocked_grid_cell() {
        let (mut world, hero) = planner_world();
        add_public_blocked_square(&mut world, 64, 0);

        let pos = world.read_storage::<Pos>();
        let factions = world.read_storage::<Faction>();
        let attacks = world.read_storage::<TAttack>();
        let radii = world.read_storage::<CollisionRadius>();
        let searcher = world.read_resource::<Searcher>();
        let regions = world.read_resource::<BlockedRegions>();
        let buff_store = world.read_resource::<BuffStore>();
        let is_buildings = world.read_storage::<IsBuilding>();
        let read = HeroCommandRead {
            pos: &pos,
            factions: &factions,
            attacks: &attacks,
            radii: &radii,
            searcher: &*searcher,
            regions: &*regions,
            terrain: &TerrainIndex::new(&regions),
            nav: &std::cell::RefCell::new(NavMemo::default()),
            buff_store: &*buff_store,
            is_buildings: &is_buildings,
        };

        let waypoint = plan_next_waypoint(
            &read,
            hero,
            SimVec2::new(Fixed64::ZERO, Fixed64::ZERO),
            SimVec2::new(Fixed64::from_i32(128), Fixed64::ZERO),
        )
        .expect("route around blocker");

        assert_ne!(waypoint, SimVec2::new(Fixed64::from_i32(64), Fixed64::ZERO));
        assert!(waypoint.y.raw() != 0);
    }

    #[test]
    fn path_planner_rejects_when_start_is_fully_surrounded() {
        let (mut world, hero) = planner_world();
        for (x, y) in [
            (64, 0),
            (0, 64),
            (-64, 0),
            (0, -64),
            (64, 64),
            (-64, 64),
            (-64, -64),
            (64, -64),
        ] {
            add_public_blocked_square(&mut world, x, y);
        }

        let pos = world.read_storage::<Pos>();
        let factions = world.read_storage::<Faction>();
        let attacks = world.read_storage::<TAttack>();
        let radii = world.read_storage::<CollisionRadius>();
        let searcher = world.read_resource::<Searcher>();
        let regions = world.read_resource::<BlockedRegions>();
        let buff_store = world.read_resource::<BuffStore>();
        let is_buildings = world.read_storage::<IsBuilding>();
        let read = HeroCommandRead {
            pos: &pos,
            factions: &factions,
            attacks: &attacks,
            radii: &radii,
            searcher: &*searcher,
            regions: &*regions,
            terrain: &TerrainIndex::new(&regions),
            nav: &std::cell::RefCell::new(NavMemo::default()),
            buff_store: &*buff_store,
            is_buildings: &is_buildings,
        };

        assert!(plan_next_waypoint(
            &read,
            hero,
            SimVec2::new(Fixed64::ZERO, Fixed64::ZERO),
            SimVec2::new(Fixed64::from_i32(128), Fixed64::ZERO),
        )
        .is_none());
    }
}

#[cfg(test)]
mod acquisition_consumer {
    use crate::comp::HeroCommand;
    use crate::runtime::native::combat_acquisition::test_support::{
        away_from, held, CombatFixture, IndexedBody,
    };

    #[test]
    fn attack_move_hold_reaches_the_enemy_beyond_ten_nearer_allies() {
        let mut fix = CombatFixture::legacy();
        for index in 1..=12 {
            fix.spawn_units(IndexedBody::Creep, index, 1, 100);
        }
        let enemy = fix.spawn_units(IndexedBody::Creep, 24, 2, 100);
        fix.command(HeroCommand::AttackMove { pos: away_from(0) });
        assert_eq!(fix.attack_targets(), vec![enemy]);
        fix.ready();
        let observation = fix.run_command();
        assert!(held(&observation));
        assert!(matches!(
            observation.active,
            Some(HeroCommand::AttackMove { .. })
        ));
    }
}

#[cfg(test)]
mod route_resume_tests {
    use super::*;

    fn p(x: i32, y: i32) -> SimVec2 { SimVec2::new(Fixed64::from_i32(x), Fixed64::from_i32(y)) }

    /// E469：追擊越過轉角的小兵回到路線時往前走，不倒退走回已經過的 waypoint；在路線上不切角。
    #[test]
    fn a_creep_past_a_corner_resumes_ahead_and_never_cuts_one_on_the_route() {
        let regions = BlockedRegions::default();
        let route = [p(0, 0), p(0, 100), p(100, 100)];
        let (budget, radius) = (Fixed64::from_i32(5), Fixed64::from_i32(20));
        let mut cursor = 1;
        let next = static_advance_route(&route, &mut cursor, p(30, 100), budget, radius, &regions);
        assert_eq!((cursor, next), (2, p(35, 100)), "past the corner: on toward the next waypoint");
        let mut cursor = 1;
        let next = static_advance_route(&route, &mut cursor, p(0, 50), budget, radius, &regions);
        assert_eq!((cursor, next), (1, p(0, 55)), "on the route: still to the corner");
        let mut cursor = 1;
        let next = static_advance_route(&route, &mut cursor, p(1, 90), budget, radius, &regions);
        assert_eq!(cursor, 1, "just before the corner: no shortcut");
        assert!(next.y > Fixed64::from_i32(90) && next.x < Fixed64::from_i32(1));
    }
}
