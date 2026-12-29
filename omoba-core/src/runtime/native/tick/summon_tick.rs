//! Deterministic summon lifetime and player-command movement.
use specs::{shred, Entities, Join, Read, ReadStorage, SystemData, Write, WriteStorage};
use crate::comp::*;
use omoba_sim::Fixed64;

/// Phase-local ownership; never serialized or replicated. Entity includes its generation.
#[derive(Default)]
pub(crate) struct HostMovement {
    tick: Option<u64>,
    moved: std::collections::BTreeSet<specs::Entity>,
}
impl HostMovement {
    fn reset(&mut self,tick:u64) {self.tick=Some(tick);self.moved.clear();}
    pub(crate) fn owns(&self,tick:u64,entity:specs::Entity)->bool {
        self.tick==Some(tick) && self.moved.contains(&entity)
    }
}

#[derive(SystemData)]
pub struct SummonTickData<'a> {
    entities: Entities<'a>,
    dt: Read<'a, DeltaTime>,
    pause: Read<'a, GamePause>,
    tick: Read<'a, Tick>,
    host_movement: Write<'a, HostMovement>,
    summoned: WriteStorage<'a, SummonedUnit>,
    property: ReadStorage<'a, CProperty>,
    pos: WriteStorage<'a, Pos>,
    move_targets: WriteStorage<'a, MoveTarget>,
    ordered: WriteStorage<'a, crate::runtime::native::hero_command::OrderedAttack>,
    following: WriteStorage<'a, crate::runtime::native::hero_command::OrderedFollow>,
    attacks: ReadStorage<'a, TAttack>,
    facings: WriteStorage<'a, Facing>,
    collision: ReadStorage<'a, CollisionRadius>,
    blocked: Read<'a, BlockedRegions>,
    buffs: Read<'a, crate::runtime::BuffStore>,
    outcomes: Write<'a, Vec<Outcome>>,
    channels: Option<Read<'a, crate::runtime::native::ability_channel::AbilityChannels>>,
    casts: Option<Read<'a, super::super::cast_windup::AbilityWindups>>,
    facts: Read<'a, crate::runtime::ObservableFactBuffer>,
}

#[derive(Default)]
pub struct Sys;
impl<'a> System<'a> for Sys {
    type SystemData = SummonTickData<'a>;
    const NAME: &'static str = "summon";
    fn run(_job:&mut Job<Self>,mut data:Self::SystemData) {
        data.host_movement.reset(data.tick.0);
        if data.pause.is_paused || data.dt.0<=Fixed64::ZERO {return;}
        let dt=data.dt.0;
        let mut owners=std::collections::BTreeMap::new();
        let mut check_owner_death=false;
        for (entity,summon) in (&data.entities,&mut data.summoned).join() {
            let was_expired=summon.is_expired();
            if summon.update(dt) && !was_expired {
                data.outcomes.push(Outcome::EntityRemoved {entity});
            }
            // Snapshot before movement. A stationary, persistent banner needs no owner.
            if summon.is_expired() {continue;}
            check_owner_death |= summon.expire_with_owner;
            if summon.immobile && !summon.expire_with_owner {continue;}
            let owner=summon.summoner;
            if let std::collections::btree_map::Entry::Vacant(slot)=owners.entry(owner) {
                if data.entities.is_alive(owner) && data.property.get(owner).is_some_and(|p|p.hp>Fixed64::ZERO) {
                    if let Some(at)=data.pos.get(owner) {slot.insert(at.0);}
                }
            }
        }
        // Lifetime removals precede all owner-death removals.
        if check_owner_death {
            for (entity,summon) in (&data.entities,&mut data.summoned).join() {
                // G-3 owner policy: dead (HP 0) or retired exact owner life ends the summon.
                if summon.expire_with_owner && !owners.contains_key(&summon.summoner) && summon.expire_now() {
                    data.outcomes.push(Outcome::EntityRemoved {entity});
                }
            }
        }
        // An ordered attack (hero_command, E412) chases its living target until it is in attack
        // range, then stands for the AI to attack it; a dead or gone target ends the order.
        let mut ended=Vec::new();
        for (entity,summon,ordered) in (&data.entities,&data.summoned,&data.ordered).join() {
            let target=ordered.0;
            let goal=(data.entities.is_alive(target) && data.property.get(target).is_some_and(|p|p.hp>Fixed64::ZERO))
                .then(||data.pos.get(target).map(|p|p.0)).flatten();
            let (Some(goal),Some(at))=(goal,data.pos.get(entity).map(|p|p.0)) else {ended.push(entity);continue;};
            if summon.is_expired() || summon.immobile {ended.push(entity);continue;}
            let base=data.attacks.get(entity).map_or(Fixed64::ZERO,|attack|attack.range.v);
            let range=crate::runtime::UnitStats::from_refs(&data.buffs,false).final_attack_range(base,entity);
            // Stops at the edge-to-edge attack reach (E555).
            let radius=|e|data.collision.get(e).map_or(Fixed64::ZERO,|r|r.0);
            if !crate::runtime::combat_controls::within_attack_reach(at,goal,range,radius(entity),radius(target)) {let _=data.move_targets.insert(entity,MoveTarget(goal));}
            else {data.move_targets.remove(entity);}
        }
        for entity in ended {data.ordered.remove(entity);data.move_targets.remove(entity);}
        // An ordered follow (E489) walks to its living leader whenever it is out of reach and
        // keeps the order; a dead or gone leader ends it.
        let mut ended=Vec::new();
        let gap=Fixed64::from_i32(crate::runtime::native::hero_command::FOLLOW_GAP);
        for (entity,summon,following) in (&data.entities,&data.summoned,&data.following).join() {
            let leader=following.0;
            let goal=(data.entities.is_alive(leader) && data.property.get(leader).is_some_and(|p|p.hp>Fixed64::ZERO))
                .then(||data.pos.get(leader).map(|p|p.0)).flatten();
            let (Some(goal),Some(at))=(goal,data.pos.get(entity).map(|p|p.0)) else {ended.push(entity);continue;};
            if summon.is_expired() || summon.immobile {ended.push(entity);continue;}
            let radius=|e|data.collision.get(e).map_or(Fixed64::ZERO,|r|r.0);
            if (goal-at).length()>radius(entity)+radius(leader)+gap {let _=data.move_targets.insert(entity,MoveTarget(goal));}
            else {data.move_targets.remove(entity);}
        }
        for entity in ended {data.following.remove(entity);data.move_targets.remove(entity);}
        for (entity,summon) in (&data.entities,&mut data.summoned).join() {
            if summon.is_expired() || data.property.get(entity).is_none_or(|p|p.hp<=Fixed64::ZERO) {continue;}
            // An ordered attack owns its movement; the follow rules wait.
            if data.ordered.get(entity).is_some() || data.following.get(entity).is_some() {summon.navigation.auto_target=None;continue;}
            // Fixed emplacements never acquire follow or autonomous destinations.
            if summon.immobile {summon.navigation.auto_target=None;continue;}
            // A channeling summon holds still: moving ends its channel (ability_channel, E633). So does
            // one winding up a cast (D19: a moved caster's windup ends "moved", as a hero's would).
            if data.channels.as_ref().is_some_and(|channels|channels.holds(entity))
                || data.casts.as_ref().is_some_and(|casts|casts.0.contains_key(&entity)) {
                if summon.navigation.auto_target.take().is_some() {data.move_targets.remove(entity);}
                continue;
            }
            let nav=&mut summon.navigation;
            let current=data.move_targets.get(entity).map(|m|m.0);
            // A command replacing the autonomous destination owns movement until
            // it completes. Never overwrite it with a stale follow destination.
            if current.is_some() && current!=nav.auto_target {nav.auto_target=None;continue;}
            let owner=owners.get(&summon.summoner).copied();
            let position=data.pos.get(entity).map(|p|p.0);
            if let Some((owner,position))=owner.zip(position).filter(|_|nav.follow_start_distance>Fixed64::ZERO) {
                let distance=(owner-position).length();
                let threshold=if nav.auto_target.is_some() {nav.follow_stop_distance}else{nav.follow_start_distance};
                if distance>threshold+Fixed64::from_raw(2) {
                    nav.auto_target=Some(owner);
                    let _=data.move_targets.insert(entity,MoveTarget(owner));
                    continue;
                }
            }
            if nav.auto_target.take().is_some() {data.move_targets.remove(entity);}
        }
        let mut arrived=Vec::new();
        let mut walked=std::collections::BTreeMap::new();
        let mut stepped=std::collections::BTreeSet::new();
        for (entity,summon,property,pos,target,facing) in (&data.entities,&mut data.summoned,
            &data.property,&mut data.pos,&data.move_targets,&mut data.facings).join() {
            if summon.is_expired() || property.hp<=Fixed64::ZERO {continue;}
            if summon.immobile || data.buffs.is_rooted(entity) {continue;}
            if data.channels.as_ref().is_some_and(|channels|channels.holds(entity))
                || data.casts.as_ref().is_some_and(|casts|casts.0.contains_key(&entity)) {continue;}
            let delta=target.0-pos.0;
            let distance=delta.length();
            if distance<=Fixed64::from_raw(1) {arrived.push(entity);continue;}
            let speed=crate::runtime::UnitStats::from_refs(&data.buffs,false).final_move_speed(property.msd,entity);
            let mut step=speed.max(Fixed64::ZERO)*dt;
            if summon.navigation.auto_target.is_some() {
                step=step.min((distance-summon.navigation.follow_stop_distance).max(Fixed64::ZERO));
            }
            if step<=Fixed64::ZERO {continue;}
            let radius=data.collision.get(entity).map(|r|r.0).unwrap_or(Fixed64::ZERO);
            let next=super::super::summon_navigation::advance(&mut summon.navigation,pos.0,target.0,
                step.min(distance),dt,radius,
                crate::runtime::native::rules::world::movement_regions(&data.buffs,entity,&data.blocked));
            let moved=next-pos.0;
            // Compare coordinates directly: squared fixed-point length can erase tiny steps.
            if next!=pos.0 {data.host_movement.moved.insert(entity);walked.insert(entity,pos.0);stepped.insert(entity);}
            if moved.length_squared()>Fixed64::ZERO {facing.0=omoba_sim::trig::atan2(moved.y,moved.x);}
            pos.0=next;
            if (target.0-pos.0).length()<=Fixed64::from_raw(1) {arrived.push(entity);}
        }
        for entity in arrived {data.move_targets.remove(entity);}
        // Summons of one owner that stand in each other come apart: one on its way slips past at its
        // full pace, one that stands gives way at half of it. Whoever walks
        // and fights takes up room, though most templates author no collision radius for it;
        // who flies takes up none (原作: no unit collision in the air).
        use super::super::summon_navigation::{drift_apart,keep_to_ring,slip_past,Body};
        let (room,berth)=(super::super::summon_navigation::SUMMON_ROOM,super::super::summon_navigation::SUMMON_BERTH);
        let bodies:Vec<_>=(&data.entities,&data.summoned,&data.property,&data.pos,&data.attacks).join()
            .filter(|(entity,summon,property,..)|!summon.is_expired() && !summon.immobile && !summon.no_attack && property.hp>Fixed64::ZERO && property.msd>Fixed64::ZERO
                && !data.buffs.has(*entity,crate::runtime::native::rules::vocab::state::FLYING))
            .map(|(entity,summon,property,pos,_)|(entity,summon.summoner,property.msd,Body {at:pos.0,
                radius:data.collision.get(entity).map_or(room,|radius|radius.0.max(room)),order:crate::runtime::canonical_entity_id(entity)})).collect();
        for &(entity,summoner,speed,body) in &bodies {
            if data.buffs.is_rooted(entity)
                || data.channels.as_ref().is_some_and(|channels|channels.holds(entity))
                || data.casts.as_ref().is_some_and(|casts|casts.0.contains_key(&entity)) {continue;}
            // Its owner is given a wider berth: one right behind him is not to be seen. Around him they
            // take either side, by their order.
            let host=owners.get(&summoner).map(|at|Body {at:*at,radius:Fixed64::from_i32(36),order:if body.order%2==0 {0} else {u64::MAX}});
            // A handful can each be told apart; a host of them stays a host.
            let berth=if bodies.iter().filter(|other|other.1==summoner).count()<=5 {berth} else {room};
            let own=bodies.iter().filter(|other|other.1==summoner).map(|other|other.3);
            let regions=crate::runtime::native::rules::world::movement_regions(&data.buffs,entity,&data.blocked);
            // Who has the enemy it was sent at in reach keeps him there.
            let duty=data.ordered.get(entity).and_then(|ordered|Some((data.pos.get(ordered.0)?.0,data.collision.get(ordered.0).map_or(Fixed64::ZERO,|r|r.0)))).map(|(at,radius)| {
                let base=data.attacks.get(entity).map_or(Fixed64::ZERO,|attack|attack.range.v);
                (at,crate::runtime::UnitStats::from_refs(&data.buffs,false).final_attack_range(base,entity),data.collision.get(entity).map_or(Fixed64::ZERO,|r|r.0),radius)
            });
            let reaches=|from|duty.is_none_or(|(at,range,own,his)|crate::runtime::combat_controls::within_attack_reach(from,at,range,own,his));
            let to=match walked.get(&entity) {
                Some(from)=>slip_past(Body {at:*from,..body},body.at,own,regions),
                None=>drift_apart(Body {radius:body.radius.max(berth),..body},own.map(|other|Body {radius:other.radius.max(berth),..other}).chain(host),speed.max(Fixed64::ZERO)*dt/Fixed64::from_i32(2),regions),
            };
            let to=match owners.get(&summoner).filter(|_|!walked.contains_key(&entity)) {
                Some(owner)=>{
                    let ring=data.summoned.get(entity).map_or(Fixed64::ZERO,|summon|if summon.navigation.follow_start_distance>Fixed64::ZERO {summon.navigation.follow_stop_distance} else {Fixed64::ZERO});
                    keep_to_ring(body.at,to,*owner,ring,data.collision.get(entity).map_or(Fixed64::ZERO,|r|r.0),regions)
                }
                None=>to,
            };
            if to!=body.at && (walked.contains_key(&entity) || !reaches(body.at) || reaches(to)) {if let Some(pos)=data.pos.get_mut(entity) {pos.0=to;stepped.insert(entity);}}
        }
        // Where this step left it, as a hero's walk is told: the scripts of this tick read it there on
        // every replica (its pose at the end of the tick follows in the post-step facts).
        for entity in stepped {
            let Some(at)=data.pos.get(entity).map(|pos|pos.0) else {continue;};
            let source=crate::runtime::canonical_entity_id(entity);
            let _=data.facts.emit(crate::runtime::OrderedFact {
                key:crate::runtime::FactOrderingKey {tick:data.tick.0,phase:crate::runtime::FactPhase::Step,
                    canonical_source_order:source,local_ordinal:0,fact_kind:crate::runtime::FactKind::Movement},
                audience:crate::runtime::FactAudience::VisibilityPolicy(omb_script_abi::types::projection_policy_ids::MOVEMENT.into()),
                fact:crate::runtime::ObservableFact::Movement {source,x_mm:at.x.raw(),y_mm:at.y.raw(),
                    facing_ticks:data.facings.get(entity).map(|facing|facing.0.ticks())},
            });
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use specs::{Builder,World,WorldExt};
    #[test]
    fn summon_host_frame_ownership_is_exact_generation_tick_and_reset() {
        let mut world=World::new();let old=world.create_entity().build();
        let mut record=HostMovement::default();assert!(!record.owns(0,old));
        record.reset(42);record.moved.insert(old);assert!(record.owns(42,old));assert!(!record.owns(43,old));
        world.delete_entity(old).unwrap();world.maintain();let fresh=world.create_entity().build();
        assert_eq!(old.id(),fresh.id());assert_ne!(old,fresh);assert!(!record.owns(42,fresh));
        record.reset(42);assert!(!record.owns(42,old));
        record.moved.insert(fresh);record.reset(43);assert!(!record.owns(43,fresh));
    }
    fn fixture()->(World,specs::Entity,specs::Entity,specs::Dispatcher<'static,'static>) {
        let pool=crate::runtime::StateInitializer::create_thread_pool();
        let mut world=crate::runtime::StateInitializer::setup_campaign_ecs_world(&pool);
        let property=CProperty {hp:Fixed64::from_i32(100),mhp:Fixed64::from_i32(100),
            msd:Fixed64::from_i32(320),def_physic:Fixed64::ZERO,def_magic:Fixed64::ZERO};
        let owner=world.create_entity().with(Pos(omoba_sim::Vec2::new(Fixed64::from_i32(200),Fixed64::ZERO)))
            .with(property.clone()).build();
        let mut summoned=SummonedUnit::new_fixed(owner,Some(Fixed64::from_i32(30)));
        summoned.navigation.follow_start_distance=Fixed64::from_i32(100);
        summoned.navigation.follow_stop_distance=Fixed64::from_i32(40);
        let unit=world.create_entity().with(summoned).with(property).with(Pos(omoba_sim::Vec2::ZERO))
            .with(Facing(omoba_sim::Angle::ZERO)).with(CollisionRadius(Fixed64::from_i32(10))).build();
        let mut builder=specs::DispatcherBuilder::new();crate::comp::dispatch::<Sys>(&mut builder,&[]);
        let mut dispatcher=builder.build();dispatcher.setup(&mut world);
        world.write_resource::<DeltaTime>().0=Fixed64::from_raw(17);
        (world,owner,unit,dispatcher)
    }
    #[test]
    fn follow_hysteresis_respects_explicit_commands_root_pause_and_owner_generation() {
        let (mut world,owner,unit,mut dispatcher)=fixture();
        dispatcher.dispatch(&world);
        assert!(world.read_resource::<HostMovement>().owns(world.read_resource::<Tick>().0,unit));
        assert!(world.read_storage::<SummonedUnit>().get(unit).unwrap().navigation.auto_target.is_some());
        let before=world.read_storage::<Pos>().get(unit).unwrap().0;
        world.write_resource::<crate::runtime::BuffStore>().add(unit,"root",Fixed64::from_i32(10),serde_json::json!({}));
        dispatcher.dispatch(&world);assert_eq!(world.read_storage::<Pos>().get(unit).unwrap().0,before);
        assert!(!world.read_resource::<HostMovement>().owns(world.read_resource::<Tick>().0,unit));
        world.write_resource::<crate::runtime::BuffStore>().remove(unit,"root");
        world.write_resource::<GamePause>().is_paused=true;
        let remaining=world.read_storage::<SummonedUnit>().get(unit).unwrap().time_remaining;
        dispatcher.dispatch(&world);assert_eq!(world.read_storage::<SummonedUnit>().get(unit).unwrap().time_remaining,remaining);
        world.write_resource::<GamePause>().is_paused=false;
        let explicit=before+omoba_sim::Vec2::new(Fixed64::ZERO,Fixed64::from_i32(150));
        world.write_storage::<MoveTarget>().insert(unit,MoveTarget(explicit)).unwrap();
        for _ in 0..12 {dispatcher.dispatch(&world);}
        assert_eq!(world.read_storage::<Pos>().get(unit).unwrap().0.x,before.x);
        assert_eq!(world.read_storage::<MoveTarget>().get(unit).unwrap().0,explicit);
        assert!(world.read_storage::<SummonedUnit>().get(unit).unwrap().navigation.auto_target.is_none());
        world.write_storage::<MoveTarget>().remove(unit);
        for _ in 0..90 {dispatcher.dispatch(&world);}
        let owner_pos=world.read_storage::<Pos>().get(owner).unwrap().0;
        assert!((world.read_storage::<Pos>().get(unit).unwrap().0-owner_pos).length()<=Fixed64::from_i32(41));
        assert!(world.read_storage::<MoveTarget>().get(unit).is_none());
        world.write_storage::<Pos>().get_mut(owner).unwrap().0.x=Fixed64::from_i32(500);
        dispatcher.dispatch(&world);assert!(world.read_storage::<MoveTarget>().get(unit).is_some());
        world.delete_entity(owner).unwrap();world.maintain();let replacement=world.create_entity().with(Pos(owner_pos)).build();
        assert_eq!(replacement.id(),owner.id());assert_ne!(replacement.gen(),owner.gen());
        let before=world.read_storage::<Pos>().get(unit).unwrap().0;dispatcher.dispatch(&world);
        assert_eq!(world.read_storage::<Pos>().get(unit).unwrap().0,before);
        assert!(world.read_storage::<MoveTarget>().get(unit).is_none());
    }
    /// Two of one owner on one spot: the one sent off keeps its pace past the other, and two that
    /// stand come apart.
    #[test]
    fn a_summon_on_its_way_is_not_slowed_by_its_own_and_standing_ones_come_apart() {
        let (mut world,owner,unit,mut dispatcher)=fixture();
        let speed=world.read_storage::<CProperty>().get(unit).unwrap().clone();
        let mut twin=SummonedUnit::new_fixed(owner,Some(Fixed64::from_i32(30)));
        twin.navigation.follow_start_distance=Fixed64::ZERO;
        world.write_storage::<SummonedUnit>().get_mut(unit).unwrap().navigation.follow_start_distance=Fixed64::ZERO;
        let twin=world.create_entity().with(twin).with(speed).with(Pos(omoba_sim::Vec2::ZERO)).with(Facing(omoba_sim::Angle::ZERO)).build();
        for entity in [unit,twin] {
            world.write_storage::<TAttack>().insert(entity,TAttack::new(Fixed64::ONE,Fixed64::ONE,Fixed64::from_i32(100),Fixed64::ZERO)).unwrap();
        }
        let at=|world:&World,entity|world.read_storage::<Pos>().get(entity).unwrap().0;
        let far=omoba_sim::Vec2::new(Fixed64::from_i32(5000),Fixed64::ZERO);
        for entity in [unit,twin] {world.write_storage::<MoveTarget>().insert(entity,MoveTarget(far)).unwrap();}
        for _ in 0..60 {dispatcher.dispatch(&world);}
        for entity in [unit,twin] {
            let gone=at(&world,entity).x;
            assert!(gone>=Fixed64::from_i32(300),"320 a second, not {gone:?}");
        }
        assert!((at(&world,unit)-at(&world,twin)).length()>=Fixed64::from_i32(40),"side by side");
        // On one spot with nothing to do.
        for entity in [unit,twin] {
            world.write_storage::<MoveTarget>().remove(entity);
            world.write_storage::<Pos>().get_mut(entity).unwrap().0=omoba_sim::Vec2::ZERO;
        }
        for _ in 0..60 {dispatcher.dispatch(&world);}
        assert!((at(&world,unit)-at(&world,twin)).length()>=Fixed64::from_i32(40));
        // In the air they may be on one spot.
        for entity in [unit,twin] {
            world.write_storage::<Pos>().get_mut(entity).unwrap().0=omoba_sim::Vec2::ZERO;
            world.write_resource::<crate::runtime::BuffStore>().add(entity,crate::runtime::native::rules::vocab::state::FLYING,Fixed64::from_i32(60),serde_json::json!({}));
        }
        for _ in 0..60 {dispatcher.dispatch(&world);}
        assert_eq!(at(&world,unit),at(&world,twin));
    }
    /// E412: `issue_order` reaches a summon: an attack order chases the target into attack range
    /// past the follow rules, a move order moves it, a stop clears both.
    #[test]
    fn a_summon_takes_issued_attack_move_and_stop_orders() {
        use crate::runtime::native::hero_command::{self,Command,OrderKind,OrderedAttack};
        let (mut world,_,unit,mut dispatcher)=fixture();
        world.write_storage::<TAttack>().insert(unit,TAttack::new(Fixed64::ONE,Fixed64::ONE,Fixed64::from_i32(100),Fixed64::ZERO)).unwrap();
        let enemy=world.create_entity().with(Pos(omoba_sim::Vec2::new(Fixed64::ZERO,Fixed64::from_i32(600))))
            .with(CProperty {hp:Fixed64::ONE,mhp:Fixed64::ONE,msd:Fixed64::ZERO,def_physic:Fixed64::ZERO,def_magic:Fixed64::ZERO}).build();
        let issue=|world:&mut World,command:Command|assert!(hero_command::apply(world,unit,hero_command::BUFF,&command.payload()));
        issue(&mut world,Command::OrderAttack {target:(enemy.id(),enemy.gen().id())});
        assert!(world.read_resource::<crate::runtime::BuffStore>().has(unit,omb_script_abi::buff_ids::SUMMON_TARGET_BUFF));
        for _ in 0..200 {dispatcher.dispatch(&world);}
        let at=world.read_storage::<Pos>().get(unit).unwrap().0;
        let gap=(omoba_sim::Vec2::new(Fixed64::ZERO,Fixed64::from_i32(600))-at).length();
        // Range 100 past the summon's 10-unit body; the enemy has none (E555).
        assert!(gap<=Fixed64::from_i32(110) && gap>=Fixed64::from_i32(100),"stands in attack range: {gap:?}");
        assert!(world.read_storage::<SummonedUnit>().get(unit).unwrap().navigation.auto_target.is_none(),"the follow rules wait");
        world.write_storage::<CProperty>().get_mut(enemy).unwrap().hp=Fixed64::ZERO;
        dispatcher.dispatch(&world);
        assert!(world.read_storage::<OrderedAttack>().get(unit).is_none(),"a dead target ends the order");
        let point=omoba_sim::Vec2::new(Fixed64::from_i32(-300),Fixed64::from_i32(600));
        issue(&mut world,Command::Order {kind:OrderKind::Move,at:(point.x.raw() as i32,point.y.raw() as i32)});
        assert_eq!(world.read_storage::<MoveTarget>().get(unit).map(|m|m.0),Some(point));
        assert!(!world.read_resource::<crate::runtime::BuffStore>().has(unit,omb_script_abi::buff_ids::SUMMON_TARGET_BUFF));
        issue(&mut world,Command::Order {kind:OrderKind::Stop,at:(0,0)});
        assert!(world.read_storage::<MoveTarget>().get(unit).is_none());
        // E489: a follow order walks to the leader, keeps following it as it moves, and a stop ends it.
        let leader=world.create_entity().with(Pos(omoba_sim::Vec2::new(Fixed64::from_i32(800),Fixed64::ZERO)))
            .with(CProperty {hp:Fixed64::ONE,mhp:Fixed64::ONE,msd:Fixed64::ZERO,def_physic:Fixed64::ZERO,def_magic:Fixed64::ZERO}).build();
        issue(&mut world,Command::OrderFollow {target:(leader.id(),leader.gen().id())});
        let reach=|world:&World|(world.read_storage::<Pos>().get(leader).unwrap().0-world.read_storage::<Pos>().get(unit).unwrap().0).length();
        for _ in 0..400 {dispatcher.dispatch(&world);}
        assert!(reach(&world)<=Fixed64::from_i32(hero_command::FOLLOW_GAP)+world.read_storage::<CollisionRadius>().get(unit).map_or(Fixed64::ZERO,|r|r.0)
            +Fixed64::from_i32(20),"reached the leader: {:?}",reach(&world));
        assert!(world.read_storage::<hero_command::OrderedFollow>().get(unit).is_some(),"the order stays");
        world.write_storage::<Pos>().get_mut(leader).unwrap().0=omoba_sim::Vec2::new(Fixed64::from_i32(800),Fixed64::from_i32(900));
        dispatcher.dispatch(&world);
        assert_eq!(world.read_storage::<MoveTarget>().get(unit).map(|m|m.0),Some(omoba_sim::Vec2::new(Fixed64::from_i32(800),Fixed64::from_i32(900))),
            "it follows the leader as it moves");
        issue(&mut world,Command::Order {kind:OrderKind::Stop,at:(0,0)});
        assert!(world.read_storage::<hero_command::OrderedFollow>().get(unit).is_none() && world.read_storage::<MoveTarget>().get(unit).is_none());
        // E495: a queued attack is an attack order for an idle summon, and ignored by a busy one.
        let queued=Command::OrderAttackQueued {target:(leader.id(),leader.gen().id())};
        issue(&mut world,queued.clone());
        assert_eq!(world.read_storage::<hero_command::OrderedAttack>().get(unit).map(|o|o.0),Some(leader));
        issue(&mut world,Command::Order {kind:OrderKind::Move,at:(0,0)});
        assert!(!hero_command::apply(&mut world,unit,hero_command::BUFF,&queued.payload()),"a moving summon keeps its move");
        assert!(world.read_storage::<hero_command::OrderedAttack>().get(unit).is_none());
        issue(&mut world,Command::Order {kind:OrderKind::Stop,at:(0,0)});
        // An immobile summon takes no move.
        world.write_storage::<SummonedUnit>().get_mut(unit).unwrap().immobile=true;
        assert!(!hero_command::apply(&mut world,unit,hero_command::BUFF,&Command::Order {kind:OrderKind::Move,at:(0,0)}.payload()));
    }

    #[test]
    fn summon_command_navigation_detours_and_expiry_retires_even_while_returning() {
        let (mut world,_,unit,mut dispatcher)=fixture();
        world.write_resource::<BlockedRegions>().0.push(BlockedRegion {name:"follow-wall".into(),
            points:vec![vek::Vec2::new(80.0,-30.0),vek::Vec2::new(81.0,-30.0),
                vek::Vec2::new(81.0,30.0),vek::Vec2::new(80.0,30.0)]});
        let mut detoured=false;
        for _ in 0..180 {
            let before=world.read_storage::<Pos>().get(unit).unwrap().0;dispatcher.dispatch(&world);
            let next=world.read_storage::<Pos>().get(unit).unwrap().0;
            assert!(!super::super::hero_move_tick::path_hits_regions(before,next,Fixed64::from_i32(10),&world.read_resource::<BlockedRegions>()));
            detoured|=next.y!=Fixed64::ZERO;
        }
        assert!(detoured);assert!(world.read_storage::<MoveTarget>().get(unit).is_none());
        // E397: a flyer goes straight through the wall it walked around.
        world.write_storage::<Pos>().get_mut(unit).unwrap().0=omoba_sim::Vec2::ZERO;
        world.write_resource::<crate::runtime::BuffStore>().add(unit,crate::runtime::native::rules::vocab::state::FLYING,
            Fixed64::from_i32(30),serde_json::Value::Null);
        let mut crossed=false;
        for _ in 0..30 {
            let before=world.read_storage::<Pos>().get(unit).unwrap().0;dispatcher.dispatch(&world);
            let next=world.read_storage::<Pos>().get(unit).unwrap().0;
            assert_eq!(next.y,Fixed64::ZERO,"no detour");
            crossed|=super::super::hero_move_tick::path_hits_regions(before,next,Fixed64::from_i32(10),&world.read_resource::<BlockedRegions>());
        }
        assert!(crossed,"through the wall");
        world.write_storage::<SummonedUnit>().get_mut(unit).unwrap().time_remaining=Some(Fixed64::from_raw(1));
        dispatcher.dispatch(&world);
        assert!(world.read_resource::<Vec<Outcome>>().iter().any(|o|matches!(o,Outcome::EntityRemoved {entity} if *entity==unit)));
    }
}
