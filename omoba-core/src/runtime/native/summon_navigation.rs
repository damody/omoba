//! Shared deterministic summon placement and cached public-terrain navigation.
use omoba_sim::{Fixed64,Vec2};
use super::comp::{BlockedRegions,SummonNavigation};
use super::tick::{hero_move_tick::path_hits_regions,hero_command_tick::static_next_waypoint};

/// Pending allocations belong to the World, across event and on_tick caches.
/// Only canonical serial allocation writes this ledger; hidden enemy occupancy
/// never influences another team's placement. Entries transfer to outcomes.
#[derive(Clone, Default)]
pub(crate) struct PlacementReservations(pub std::sync::Arc<std::sync::Mutex<
    std::collections::BTreeMap<specs::Entity,(i32,Vec2,Fixed64)>>>);
impl PlacementReservations {
    pub(crate) fn release(&self,entity:specs::Entity) {
        self.0.lock().unwrap_or_else(|poisoned|poisoned.into_inner()).remove(&entity);
    }
}

/// Fixed candidate order and bounded displacement. Friendly occupancy only;
/// undisclosed enemies must never affect a player's placement prediction.
pub(crate) fn placement(requested:Vec2,anchor:Option<Vec2>,radius:Fixed64,
    regions:&BlockedRegions,occupied:&[(Vec2,Fixed64)])->Option<Vec2> {
    let _lap=crate::runtime::span_probe::tally("sp.place");
    // Only those that a candidate, at most 16 rings off, could touch.
    let reach=Fixed64::from_i32(16*32)+radius;
    let occupied:Vec<_>=occupied.iter().filter(|(pos,other)|{let (away,room)=(*pos-requested,reach+*other);away.x.raw().abs()<=room.raw() && away.y.raw().abs()<=room.raw()}).collect();
    let legal=|candidate:Vec2| {
        !path_hits_regions(candidate,candidate,radius,regions)
            && occupied.iter().all(|(pos,other)| {
                let sum=radius+*other;
                (candidate-*pos).length_squared()>=sum*sum
            })
            && anchor.is_none_or(|anchor|!path_hits_regions(anchor,candidate,radius,regions)
                || static_next_waypoint(anchor,candidate,radius,regions).is_some())
    };
    if legal(requested) {return Some(requested);}
    for ring in 1..=16 {
        let step=Fixed64::from_i32(ring*32);
        for (x,y) in [(1,0),(0,1),(-1,0),(0,-1),(1,1),(-1,1),(-1,-1),(1,-1)] {
            let candidate=requested+Vec2::new(step*Fixed64::from_i32(x),step*Fixed64::from_i32(y));
            if legal(candidate) {return Some(candidate);}
        }
    }
    None
}

/// How wide a summon that walks and fights takes itself to be among its owner's, whatever its template
/// authors (most author none).
pub(crate) const SUMMON_ROOM:Fixed64=Fixed64::from_raw(24*1024);
/// And standing: twice this is a health bar's width on the screen.
pub(crate) const SUMMON_BERTH:Fixed64=Fixed64::from_raw(36*1024);

/// How far apart two bodies look to the players: the match camera looks along X, so that one behind
/// another has to be half as far again before his body and bar are clear of him.
fn seen_apart(away:Vec2)->Fixed64 {Vec2::new(away.x*Fixed64::from_i32(2)/Fixed64::from_i32(3),away.y).length()}

/// An enemy near a place, whom the team may or may not see: that is asked only of one in the way.
struct Foe<'a> {at:Vec2,entity:specs::Entity,sight:Option<&'a super::game_processor::TeamSight<'a>>,seen:std::cell::OnceCell<bool>}
impl Foe<'_> {
    fn seen(&self)->bool {*self.seen.get_or_init(||self.sight.is_none_or(|sight|sight.sees_now(self.entity)))}
}

/// `slot`, or where it would be in the body of one of `foes`, the nearest place beside that one which is
/// clear of everybody (an enemy may be mounted: he takes half as much room again).
fn beside_a_foe(slot:Vec2,host:Vec2,others:&[Vec2],foes:&[Foe<'_>],regions:&BlockedRegions)->Vec2 {
    let n=Fixed64::from_i32;
    let room=SUMMON_BERTH+SUMMON_BERTH;
    let clear=|at:Vec2|foes.iter().all(|foe|seen_apart(at-foe.at)>=n(104) || !foe.seen()) && seen_apart(at-host)>=room && others.iter().all(|other|seen_apart(at-*other)>=room);
    let Some(foe)=foes.iter().filter(|foe|seen_apart(slot-foe.at)<n(104) && foe.seen()).map(|foe|foe.at).min_by_key(|foe|(seen_apart(slot-*foe),foe.x,foe.y)) else {return slot;};
    [(0,108),(0,-108),(162,0),(-162,0),(110,82),(110,-82),(-110,82),(-110,-82)].into_iter()
        .map(|(x,y)|foe+Vec2::new(n(x),n(y))).filter(|at|clear(*at) && !super::tick::hero_move_tick::path_hits_regions(*at,*at,SUMMON_ROOM,regions))
        .min_by_key(|at|((*at-slot).length(),at.x,at.y)).unwrap_or(slot)
}

/// The places of `count` summons raised together before a master at `from` who looks along `facing`:
/// up to three in a row, more along an arc about him, a step apart. A row that would run into the
/// screen (he looks along Y) is longer and bent: the middle one ahead, or one of two.
fn fan(from:Vec2,facing:omoba_sim::Angle,count:usize,ahead:Fixed64)->Vec<Vec2> {
    let toward=|ticks:i32| {let angle=omoba_sim::Angle::from_ticks(facing.ticks()+ticks);Vec2::new(omoba_sim::trig::cos(angle),omoba_sim::trig::sin(angle))};
    let step=120;
    let middle=count as i32-1;
    if count<=3 {
        let (front,side)=(toward(0),toward(omoba_sim::trig::TAU_TICKS/4));
        let deep=Fixed64::from_raw(side.x.raw().abs());
        let step=Fixed64::from_i32(100)+deep*Fixed64::from_i32(30);
        let bend=|i:i32|deep*Fixed64::from_i32(match count {2=>if i==0 {30} else {-30},3=>if i==1 {30} else {-30},_=>0});
        return (0..count as i32).map(|i|from+front*(ahead+bend(i))+side*(step*Fixed64::from_i32(2*i-middle)/Fixed64::from_i32(2))).collect();
    }
    // As wide a turn as a step takes at `ahead`; past 160 degrees in all they stand further out.
    let most=omoba_sim::trig::TAU_TICKS*160/360;
    let turn=((i64::from(omoba_sim::trig::TAU_TICKS)*i64::from(step)*1024*100/(628*ahead.raw().max(1))) as i32).min(most/middle);
    let radius=ahead.max(Fixed64::from_raw(i64::from(omoba_sim::trig::TAU_TICKS)*i64::from(step)*1024*100/(628*i64::from(turn.max(1)))));
    (0..count as i32).map(|i|from+toward((2*i-middle)*turn/2)*radius).collect()
}

/// Summons one cast raised on top of each other or of their owner take their places before him, the
/// way he looks: whoever reads the field sees each of them. One raised clear of the others stays
/// where the skill put it, and nobody is moved again when the owner turns (summon_tick parts those
/// that meet later). Authority only, on the tick of the spawn: every replica takes the pose.
pub(crate) fn fan_out(world:&mut specs::World,latest:specs::Entity,owner:specs::Entity) {
    let _lap=crate::runtime::span_probe::tally("sp.fan");
    use specs::{Join,WorldExt};
    use super::comp::{CProperty,Facing,Faction,Pos,SummonedUnit,TAttack};
    let places:Vec<(specs::Entity,Vec2)>={
        let (entities,positions,summons)=(world.entities(),world.read_storage::<Pos>(),world.read_storage::<SummonedUnit>());
        let (attacks,properties,factions)=(world.read_storage::<TAttack>(),world.read_storage::<CProperty>(),world.read_storage::<Faction>());
        let flying=|entity|world.try_fetch::<crate::runtime::BuffStore>().is_some_and(|buffs|buffs.has(entity,super::rules::vocab::state::FLYING));
        let Some(born)=summons.get(latest).map(|summon|summon.spawn_tick) else {return;};
        let Some(host)=positions.get(owner).map(|pos|pos.0) else {return;};
        let mut group:Vec<_>=(&entities,&summons,&positions,&attacks,&properties).join()
            .filter(|(entity,summon,_,_,body)|summon.summoner==owner && summon.spawn_tick==born && !summon.immobile && !summon.no_attack
                && body.msd>Fixed64::ZERO && !flying(*entity)).map(|(entity,_,pos,..)|(crate::runtime::canonical_entity_id(entity),entity,pos.0)).collect();
        if !group.iter().any(|(_,entity,_)|*entity==latest) {return;}
        group.sort_by_key(|(id,..)|*id);
        let on=|a:Vec2,b:Vec2|seen_apart(a-b)<SUMMON_BERTH+SUMMON_BERTH;
        let crowded=group.iter().enumerate().any(|(i,(_,_,at))|on(*at,host) || group[i+1..].iter().any(|(_,_,other)|on(*at,*other)));
        let facing=world.read_storage::<Facing>().get(owner).map_or(omoba_sim::Angle::ZERO,|facing|facing.0);
        let regions=world.read_resource::<BlockedRegions>();
        let team=factions.get(owner).map(|faction|faction.team_id);
        // Of whom the team sees: a place taken for the sake of a hidden one would tell of him.
        let sight=team.and_then(|team|u32::try_from(team).ok()).map(|team|super::game_processor::TeamSight::new(world,team));
        let foes:Vec<Foe>=(&entities,&positions,&properties,&factions).join().filter(|(_,pos,body,faction)|Some(faction.team_id)!=team && body.hp>Fixed64::ZERO
                && (pos.0-host).length_squared()<=Fixed64::from_i32(2000)*Fixed64::from_i32(2000))
            .map(|(entity,pos,..)|Foe {at:pos.0,entity,sight:sight.as_ref(),seen:Default::default()}).collect();
        if !crowded && !group.iter().any(|(_,_,at)|foes.iter().any(|foe|on(*at,foe.at) && foe.seen())) {return;}
        let sum=group.iter().fold(Vec2::ZERO,|sum,(_,_,at)|sum+(*at-host));
        let share=Fixed64::from_i32(group.len() as i32);
        let off=Vec2::new(sum.x/share,sum.y/share);
        // Strewn over a field by the skill, as Kashin Koji's stones are: that is where they belong.
        if group.iter().any(|(_,_,at)|(*at-host-off).length()>Fixed64::from_i32(300)) {return;}
        // Nearer or further where an enemy is in the way.
        let clear=|slots:&Vec<Vec2>|!slots.iter().any(|slot|foes.iter().any(|foe|on(*slot,foe.at) && foe.seen()));
        let rows=if off.length()<=Fixed64::from_i32(300) {
            [130,190,250].map(|ahead|fan(host,facing,group.len(),Fixed64::from_i32(ahead)))
        } else {
            // Raised at a place of its own: the middle of the row stands there, across the way to it, or
            // on this side of whom it was raised beside.
            let way=off.normalized();
            [0,-100,100].map(|shift|fan(host+off+way*Fixed64::from_i32(shift-130),omoba_sim::trig::atan2(off.y,off.x),group.len(),Fixed64::from_i32(130)))
        };
        let mut slots=rows.iter().find(|slots|clear(slots)).unwrap_or(&rows[0]).clone();
        // No room for the whole row: whoever would stand in an enemy's body stands beside him instead.
        for i in 0..slots.len() {slots[i]=beside_a_foe(slots[i],host,&slots.iter().enumerate().filter(|(j,_)|*j!=i).map(|(_,slot)|*slot).collect::<Vec<_>>(),&foes,&regions);}
        let mut taken:Vec<(Vec2,Fixed64)>=vec![(host,SUMMON_ROOM)];
        group.iter().zip(slots).filter_map(|((_,entity,at),slot)| {
            let to=placement(slot,Some(host),SUMMON_ROOM,&regions,&taken).unwrap_or(*at);
            taken.push((to,SUMMON_ROOM));
            (to!=*at).then_some((*entity,to))
        }).collect()
    };
    let mut positions=world.write_storage::<Pos>();
    for (entity,to) in places {if let Some(pos)=positions.get_mut(entity) {pos.0=to;}}
}

/// A body among others of its side: where it stands, how wide it is, and its canonical order.
#[derive(Clone, Copy)]
pub(crate) struct Body {pub at:Vec2,pub radius:Fixed64,pub order:u64}

/// Walking from `me.at` to `next`, a body whose way overlaps `others` slips to the side of them; the
/// step keeps its length. It never slows a file that walks clear of itself, and nobody is pushed.
/// Only the authority steps creeps, so the others it reads are no secret kept from a prediction.
pub(crate) fn slip_past(me:Body,next:Vec2,others:impl Iterator<Item=Body>,regions:&BlockedRegions)->Vec2 {
    let step=next-me.at;
    let budget=step.length();
    if budget<=Fixed64::ZERO {return next;}
    let ahead=step.normalized();
    let side=Vec2::new(-ahead.y,ahead.x);
    let mut lean=Fixed64::ZERO;
    for other in others.filter(|other|other.order!=me.order) {
        let (away,reach)=(me.at-other.at,me.radius+other.radius);
        if away.length_squared()>=reach*reach {continue;}
        let off=away.dot(side);
        // In file: every second one takes the other side.
        let left=if off.raw().abs()>16 {off>Fixed64::ZERO} else if other.order%2!=me.order%2 {me.order%2==0} else {me.order>other.order};
        let by=reach-away.length();
        lean+=if left {by} else {Fixed64::ZERO-by};
    }
    // As much aside as they overlap, eased: a body at the edge of another hardly bends, and does not
    // turn one way and back on every step.
    let lean=lean/Fixed64::from_i32(10);
    if lean==Fixed64::ZERO {return next;}
    // Aside at half its pace ahead: a walk that bends, not a crab's.
    let most=budget/Fixed64::from_i32(2);
    let lean=lean.min(most).max(Fixed64::ZERO-most);
    let slipped=me.at+(step+side*lean).normalized()*budget;
    let regions=&*super::unit_blockers::open_around(regions,me.at,me.radius);
    if path_hits_regions(me.at,slipped,me.radius,regions) {next} else {slipped}
}

/// Where a body standing in others of its owner's drifts to, at most `budget` away; its place when
/// it is clear of them or terrain is in the way. They part along Y, side by side to the players: the
/// match camera looks along X (`seen_apart`).
pub(crate) fn drift_apart(me:Body,others:impl Iterator<Item=Body>,budget:Fixed64,regions:&BlockedRegions)->Vec2 {
    let two=Fixed64::from_i32(2);
    let mut push=Fixed64::ZERO;
    for other in others.filter(|other|other.order!=me.order) {
        let (away,reach)=(me.at-other.at,me.radius+other.radius);
        let seen=seen_apart(away);
        if seen>=reach {continue;}
        let up=if away.y.raw().abs()>16 {away.y>Fixed64::ZERO} else {me.order>other.order};
        let by=(reach-seen)/two;
        push+=if up {by} else {Fixed64::ZERO-by};
    }
    if push.raw().abs()<=8 || budget<=Fixed64::ZERO {return me.at;}
    let to=me.at+Vec2::new(Fixed64::ZERO,push.min(budget).max(Fixed64::ZERO-budget));
    let regions=&*super::unit_blockers::open_around(regions,me.at,me.radius);
    if path_hits_regions(me.at,to,me.radius,regions) {me.at} else {to}
}

/// One that has come as near its owner as it follows him does not leave that ring to make room.
pub(crate) fn keep_to_ring(from:Vec2,to:Vec2,owner:Vec2,ring:Fixed64,radius:Fixed64,regions:&BlockedRegions)->Vec2 {
    let slack=Fixed64::from_raw(2);
    if ring<=Fixed64::ZERO || (to-owner).length()<=ring || (from-owner).length()>ring+slack {return to;}
    let held=owner+(to-owner).normalized()*ring;
    if path_hits_regions(from,held,radius,&super::unit_blockers::open_around(regions,from,radius)) {from} else {held}
}

/// Cache blocked-route searches for 250ms, replan on changed goals or arrival.
/// Every actual step still sweeps terrain, so stale cache cannot cross a wall.
pub(crate) fn advance(nav:&mut SummonNavigation,from:Vec2,target:Vec2,budget:Fixed64,
    dt:Fixed64,radius:Fixed64,regions:&BlockedRegions)->Vec2 {
    if budget<=Fixed64::ZERO {return from;}
    let regions=&*super::unit_blockers::open_around(regions,from,radius);
    nav.replan_in=(nav.replan_in-dt).max(Fixed64::ZERO);
    if !path_hits_regions(from,target,radius,regions) {
        nav.destination=Some(target);nav.waypoint=Some(target);
    } else {
        let changed=nav.destination.is_none_or(|old|(old-target).length()>Fixed64::from_i32(32));
        let arrived=nav.waypoint.is_some_and(|point|(point-from).length()<=Fixed64::ONE);
        if changed || arrived || nav.replan_in<=Fixed64::ZERO {
            nav.destination=Some(target);nav.waypoint=static_next_waypoint(from,target,radius,regions);
            nav.replan_in=Fixed64::from_raw(256);
        }
    }
    let Some(waypoint)=nav.waypoint else {return from;};
    let next=omoba_sim::navigation::step_toward(from,waypoint,budget);
    if path_hits_regions(from,next,radius,regions) {from} else {next}
}

#[cfg(test)]
mod tests {
    use super::*;
    use super::super::comp::BlockedRegion;
    fn wall()->BlockedRegions {BlockedRegions::new(vec![BlockedRegion {name:"summon-wall".into(),
        points:vec![vek::Vec2::new(80.0,-30.0),vek::Vec2::new(81.0,-30.0),
            vek::Vec2::new(81.0,30.0),vek::Vec2::new(80.0,30.0)]}])}
    #[test]
    fn bounded_placement_avoids_terrain_and_friendly_volume_and_rejects_enclosure() {
        let wall=wall();let radius=Fixed64::from_i32(20);
        let requested=Vec2::new(Fixed64::from_i32(80),Fixed64::ZERO);
        let first=placement(requested,Some(Vec2::ZERO),radius,&wall,&[]).unwrap();
        assert!(!path_hits_regions(first,first,radius,&wall));assert_ne!(first,requested);
        assert_eq!(placement(requested,Some(Vec2::ZERO),radius,&wall,&[]),Some(first));
        let second=placement(first,Some(Vec2::ZERO),radius,&wall,&[(first,radius)]).unwrap();
        assert!((second-first).length()>=radius+radius);
        let closed=BlockedRegions::new(vec![BlockedRegion {name:"no-room".into(),points:vec![
            vek::Vec2::new(-1000.0,-1000.0),vek::Vec2::new(1000.0,-1000.0),
            vek::Vec2::new(1000.0,1000.0),vek::Vec2::new(-1000.0,1000.0)]}]);
        assert_eq!(placement(Vec2::ZERO,None,radius,&closed,&[]),None);
    }
    #[test]
    fn a_file_walks_side_by_side_and_a_pile_comes_apart() {
        let open=BlockedRegions::new(Vec::new());let n=Fixed64::from_i32;
        let run=|wall:&BlockedRegions| {
            // Six in file, 35 apart, 24 wide, walking to one point.
            let mut file:Vec<Body>=(0..6).map(|i|Body {at:Vec2::new(n(35*i),Fixed64::ZERO),radius:n(24),order:i as u64+7}).collect();
            for _ in 0..120 {
                let now=file.clone();
                for me in &mut file {
                    let next=omoba_sim::navigation::step_toward(me.at,Vec2::new(n(3000),Fixed64::ZERO),n(5));
                    let to=slip_past(*me,next,now.iter().copied(),wall);
                    assert!((to-me.at).length()<=n(5)+Fixed64::from_raw(8));
                    me.at=to;
                }
            }
            file
        };
        let file=run(&open);
        // Its front does not swing from side to side while it walks with the others.
        let mut row:Vec<Body>=file.clone();
        let mut swings=0;let mut turned=vec![0i64;row.len()];
        for _ in 0..240 {
            let now=row.clone();
            for (index,me) in row.iter_mut().enumerate() {
                let next=omoba_sim::navigation::step_toward(me.at,Vec2::new(n(9000),Fixed64::ZERO),n(5));
                let to=slip_past(*me,next,now.iter().copied(),&open);
                let aside=(to-me.at).y.raw()-(next-me.at).y.raw();
                if aside.abs()>300 && turned[index].abs()>300 && (aside>0)!=(turned[index]>0) {swings+=1;}
                turned[index]=aside;
                me.at=to;
            }
        }
        assert!(swings<=2,"{swings} swings");
        for (i,a) in file.iter().enumerate() {for b in &file[i+1..] {assert!((a.at-b.at).length()>=n(40),"{:?} {:?}",a.at,b.at);}}
        assert!(file.iter().all(|body|body.at.x>=n(500)),"the file keeps its pace");
        assert_eq!(run(&open).iter().map(|b|b.at).collect::<Vec<_>>(),file.iter().map(|b|b.at).collect::<Vec<_>>());
        // Three on one spot part, and one that stands clear stays.
        let mut pile:Vec<Body>=(0..3).map(|i|Body {at:Vec2::ZERO,radius:n(20),order:i}).collect();
        for _ in 0..240 {let now=pile.clone();for me in &mut pile {me.at=drift_apart(*me,now.iter().copied(),n(2),&open);}}
        for (i,a) in pile.iter().enumerate() {for b in &pile[i+1..] {assert!((a.at-b.at).length()>=n(38));}}
        // And those one behind another come out side by side.
        let mut file:Vec<Body>=(0..3).map(|i|Body {at:Vec2::new(n(30*i),Fixed64::ZERO),radius:n(20),order:i as u64}).collect();
        for _ in 0..240 {let now=file.clone();for me in &mut file {me.at=drift_apart(*me,now.iter().copied(),n(2),&open);}}
        for (i,a) in file.iter().enumerate() {for b in &file[i+1..] {assert!((a.at.y-b.at.y).raw().abs()>=n(24).raw(),"{:?} {:?}",a.at,b.at);}}
        let clear=Body {at:Vec2::new(n(300),Fixed64::ZERO),radius:n(20),order:9};
        assert_eq!(drift_apart(clear,pile.iter().copied(),n(2),&open),clear.at);
        // Never into a wall.
        let wall=wall();
        let by=Body {at:Vec2::new(n(59),Fixed64::ZERO),radius:n(20),order:2};
        let pusher=Body {at:Vec2::new(n(50),Fixed64::ZERO),radius:n(20),order:1};
        let to=drift_apart(by,[pusher].into_iter(),n(4),&wall);
        assert!(!path_hits_regions(by.at,to,by.radius,&wall));
    }
    /// The places before a master: a row for a few, an arc for more, each clear of the next and of him.
    #[test]
    fn a_fan_stands_before_its_master_and_clear_of_him() {
        let n=Fixed64::from_i32;
        for facing in [0,700,1024,2048,3333] {
            let facing=omoba_sim::Angle::from_ticks(facing);
            let front=Vec2::new(omoba_sim::trig::cos(facing),omoba_sim::trig::sin(facing));
            for count in 1..=8usize {
                let places=fan(Vec2::ZERO,facing,count,n(130));
                assert_eq!(places.len(),count);
                for (i,at) in places.iter().enumerate() {
                    assert!(at.length()>=n(100),"{count}: {at:?}");
                    assert!(at.dot(front)>Fixed64::ZERO,"before him, {count}: {at:?}");
                    for other in &places[i+1..] {assert!(seen_apart(*at-*other)>=n(72),"{count}: {at:?} {other:?}");}
                }
                let sum=places.iter().fold(Vec2::ZERO,|sum,at|sum+*at).normalized();
                assert!(sum.dot(front)>=Fixed64::from_raw(1000),"evenly to both sides, {count}");
            }
        }
    }
    #[test]
    fn room_is_made_along_the_ring_it_follows_to() {
        let (owner,ring,open)=(Vec2::ZERO,Fixed64::from_i32(350),BlockedRegions::new(Vec::new()));
        let at=Vec2::new(Fixed64::from_i32(-350),Fixed64::ZERO);
        let to=at+Vec2::new(Fixed64::ZERO,Fixed64::from_i32(40));
        let held=keep_to_ring(at,to,owner,ring,Fixed64::ZERO,&open);
        assert!((held-owner).length()<=ring+Fixed64::from_raw(8) && held.y>Fixed64::from_i32(35),"{held:?}");
        let inside=Vec2::new(Fixed64::from_i32(-200),Fixed64::ZERO);
        assert_eq!(keep_to_ring(inside,inside+to-at,owner,ring,Fixed64::ZERO,&open),inside+to-at,"free inside it");
        let far=Vec2::new(Fixed64::from_i32(-600),Fixed64::ZERO);
        assert_eq!(keep_to_ring(far,far+to-at,owner,ring,Fixed64::ZERO,&open),far+to-at,"one further out is not pulled in");
    }
    #[test]
    fn a_summon_takes_no_place_inside_an_enemy() {
        let n=Fixed64::from_i32;let open=BlockedRegions::new(Vec::new());
        let (host,foe)=(Vec2::ZERO,Vec2::new(n(20),n(-260)));
        let others=[Vec2::new(n(100),n(-130)),Vec2::new(n(-100),n(-130))];
        let mut world=<specs::World as specs::WorldExt>::new();
        let entity=specs::Builder::build(specs::WorldExt::create_entity(&mut world));
        let foes=[Foe {at:foe,entity,sight:None,seen:Default::default()}];
        let hidden=[Foe {at:foe,entity,sight:None,seen:false.into()}];
        assert_eq!(beside_a_foe(foe,host,&others,&hidden,&open),foe,"one the team does not see is no obstacle");
        for slot in [foe,foe+Vec2::new(n(30),n(20)),foe+Vec2::new(n(-10),n(60))] {
            let to=beside_a_foe(slot,host,&others,&foes,&open);
            assert!(seen_apart(to-foe)>=n(104),"{slot:?}: {to:?}");
            assert!(others.iter().chain([&host]).all(|other|seen_apart(to-*other)>=n(72)),"{slot:?}: {to:?}");
            assert!((to-foe).length()<=n(170),"still beside him: {to:?}");
        }
        assert_eq!(beside_a_foe(others[0],host,&others[1..],&foes,&open),others[0],"clear of him it keeps its place");
    }
    #[test]
    fn cached_navigation_detours_at_60hz_and_never_crosses_a_blocked_edge() {
        let trace=|| {
            let mut nav=SummonNavigation::default();let wall=wall();let radius=Fixed64::from_i32(20);
            let mut from=Vec2::ZERO;let mut trace=Vec::new();let target=Vec2::new(Fixed64::from_i32(192),Fixed64::ZERO);
            for tick in 1..=180 {
                let dt=Fixed64::from_raw(tick*1024/60-(tick-1)*1024/60);
                let next=advance(&mut nav,from,target,Fixed64::from_i32(320)*dt,dt,radius,&wall);
                assert!(!path_hits_regions(from,next,radius,&wall));
                assert!((next-from).length()<=Fixed64::from_i32(320)*dt+Fixed64::from_raw(1));
                from=next;trace.push(next);
            }
            assert_eq!(from,target);assert!(trace.iter().any(|p|p.y!=Fixed64::ZERO));trace
        };
        assert_eq!(trace(),trace());
    }
}
