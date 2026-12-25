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
    if lean==Fixed64::ZERO {return next;}
    // Aside at half its pace ahead: a walk that bends, not a crab's.
    let most=budget/Fixed64::from_i32(2);
    let lean=lean.min(most).max(Fixed64::ZERO-most);
    let slipped=me.at+(step+side*lean).normalized()*budget;
    let regions=&*super::unit_blockers::open_around(regions,me.at,me.radius);
    if path_hits_regions(me.at,slipped,me.radius,regions) {next} else {slipped}
}

/// Where a body standing in others of its owner's drifts to, at most `budget` away; its place when
/// it is clear of them or terrain is in the way.
pub(crate) fn drift_apart(me:Body,others:impl Iterator<Item=Body>,budget:Fixed64,regions:&BlockedRegions)->Vec2 {
    let mut push=Vec2::ZERO;
    for other in others.filter(|other|other.order!=me.order) {
        let (away,reach)=(me.at-other.at,me.radius+other.radius);
        if away.length_squared()>=reach*reach {continue;}
        let distance=away.length();
        // On one spot they part along a line of their own, one each way.
        let along=if distance>Fixed64::from_raw(16) {away.normalized()}
            else if me.order>other.order {Vec2::new(Fixed64::ONE,Fixed64::ZERO)} else {Vec2::new(Fixed64::ZERO-Fixed64::ONE,Fixed64::ZERO)};
        push=push+along*((reach-distance)/Fixed64::from_i32(2));
    }
    let length=push.length();
    if length<=Fixed64::from_raw(8) || budget<=Fixed64::ZERO {return me.at;}
    let to=me.at+push.normalized()*length.min(budget);
    let regions=&*super::unit_blockers::open_around(regions,me.at,me.radius);
    if path_hits_regions(me.at,to,me.radius,regions) {me.at} else {to}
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
    fn wall()->BlockedRegions {BlockedRegions(vec![BlockedRegion {name:"summon-wall".into(),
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
        let closed=BlockedRegions(vec![BlockedRegion {name:"no-room".into(),points:vec![
            vek::Vec2::new(-1000.0,-1000.0),vek::Vec2::new(1000.0,-1000.0),
            vek::Vec2::new(1000.0,1000.0),vek::Vec2::new(-1000.0,1000.0)]}]);
        assert_eq!(placement(Vec2::ZERO,None,radius,&closed,&[]),None);
    }
    #[test]
    fn a_file_walks_side_by_side_and_a_pile_comes_apart() {
        let open=BlockedRegions(Vec::new());let n=Fixed64::from_i32;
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
        for (i,a) in file.iter().enumerate() {for b in &file[i+1..] {assert!((a.at-b.at).length()>=n(40),"{:?} {:?}",a.at,b.at);}}
        assert!(file.iter().all(|body|body.at.x>=n(500)),"the file keeps its pace");
        assert_eq!(run(&open).iter().map(|b|b.at).collect::<Vec<_>>(),file.iter().map(|b|b.at).collect::<Vec<_>>());
        // Three on one spot part, and one that stands clear stays.
        let mut pile:Vec<Body>=(0..3).map(|i|Body {at:Vec2::ZERO,radius:n(20),order:i}).collect();
        for _ in 0..240 {let now=pile.clone();for me in &mut pile {me.at=drift_apart(*me,now.iter().copied(),n(2),&open);}}
        for (i,a) in pile.iter().enumerate() {for b in &pile[i+1..] {assert!((a.at-b.at).length()>=n(38));}}
        let clear=Body {at:Vec2::new(n(300),Fixed64::ZERO),radius:n(20),order:9};
        assert_eq!(drift_apart(clear,pile.iter().copied(),n(2),&open),clear.at);
        // Never into a wall.
        let wall=wall();
        let by=Body {at:Vec2::new(n(59),Fixed64::ZERO),radius:n(20),order:2};
        let pusher=Body {at:Vec2::new(n(50),Fixed64::ZERO),radius:n(20),order:1};
        let to=drift_apart(by,[pusher].into_iter(),n(4),&wall);
        assert!(!path_hits_regions(by.at,to,by.radius,&wall));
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
