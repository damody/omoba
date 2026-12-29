use super::*;
use omoba_sim::Vec2;

use crate::runtime::StateInitializer;

fn b(x: i32, y: i32, r: i32) -> Blocker { Blocker { x, y, r } }
fn terrain() -> BlockedRegions {
    BlockedRegions::new(vec![BlockedRegion { name: "wall".into(), points: vec![vek::Vec2::new(900.0, 900.0), vek::Vec2::new(901.0, 900.0),
        vek::Vec2::new(901.0, 901.0), vek::Vec2::new(900.0, 901.0)] }])
}
fn hud(metric: u64, value: i64) -> Vec<u8> {
    [0_u32.to_le_bytes().as_slice(), metric.to_le_bytes().as_slice(), value.to_le_bytes().as_slice()].concat()
}

#[test]
fn a_blocker_packs_into_one_fact_value_and_back() {
    for blocker in [b(0, 0, 1), b(-1234, 5678, 96), b(-MAX_COORD, MAX_COORD, MAX_RADIUS)] {
        assert_eq!(Blocker::unpack(blocker.pack()), Some(blocker));
        assert_eq!(Blocker::parse(&blocker.name()), Some(blocker));
    }
    assert_eq!(Blocker::unpack(b(0, 0, 0).pack()), None, "no empty square");
    assert_eq!(Blocker::unpack(b(0, 0, MAX_RADIUS + 1).pack()), None);
    assert_eq!(Blocker::parse("blocker_1_2"), None);
}

#[test]
fn blocker_squares_follow_the_terrain_in_canonical_order_and_read_back() {
    let set = BTreeMap::from([(b(10, 0, 5), 2), (b(-10, 0, 5), 1)]);
    let regions = compose(terrain(), &set);
    let names: Vec<_> = regions.0.iter().map(|region| region.name.as_str()).collect();
    assert_eq!(names, vec!["wall", "blocker_-10_0_5", "blocker_10_0_5", "blocker_10_0_5"]);
    assert_eq!(current(&regions), Some(set.clone()));
    assert_eq!(without(&regions).0.len(), 1);
    assert_eq!(compose(regions.clone(), &set).0.len(), regions.0.len(), "composing again changes nothing");
    let mut bent = regions.clone(); bent.0[1].points[0].x = 99.0;
    assert_eq!(current(&bent), None, "a blocker region is exactly its square");
    let path = |from: (i32, i32), to: (i32, i32), regions: &BlockedRegions| crate::tick::hero_move_tick::path_hits_regions(
        Vec2::new(Fixed64::from_i32(from.0), Fixed64::from_i32(from.1)), Vec2::new(Fixed64::from_i32(to.0), Fixed64::from_i32(to.1)),
        Fixed64::from_i32(10), regions);
    assert!(path((-50, 0), (50, 0), &regions) && !path((-50, 0), (50, 0), &terrain()), "a blocker stops a walk through it");
}

#[test]
fn the_authority_discloses_each_change_and_a_replica_walks_the_same_terrain() {
    let pool = StateInitializer::create_thread_pool();
    let mut authority = StateInitializer::setup_campaign_ecs_world(&pool);
    let mut replica = StateInitializer::setup_campaign_ecs_world(&pool);
    authority.insert(crate::runtime::ObservableFactBuffer::default());
    // Two blockers whose summons are gone (a mid-match start carried them): the authority removes both.
    let stale = compose(terrain(), &BTreeMap::from([(b(30, 40, 96), 1), (b(-30, 40, 80), 1)]));
    *authority.write_resource::<BlockedRegions>() = stale.clone();
    *replica.write_resource::<BlockedRegions>() = stale;
    tick(&authority);
    assert_eq!(current(&authority.read_resource::<BlockedRegions>()), Some(BTreeMap::new()));
    let facts: Vec<Vec<u8>> = authority.read_resource::<crate::runtime::ObservableFactBuffer>().drain_ordered().unwrap().into_iter()
        .filter_map(|fact| match fact.fact {
            crate::runtime::ObservableFact::Hud { team: 0, metric_id, value } => {
                assert_eq!((fact.audience, fact.key.phase), (crate::runtime::FactAudience::AllPlayers, crate::runtime::FactPhase::PreStep));
                Some(hud(metric_id, value))
            }
            _ => None,
        }).collect();
    assert_eq!(facts.len(), 2);
    apply_disclosed(&replica, &facts.iter().map(Vec::as_slice).collect::<Vec<_>>()).unwrap();
    assert_eq!(crate::runtime::encode_public_blocked_regions(&replica.read_resource::<BlockedRegions>()),
        crate::runtime::encode_public_blocked_regions(&authority.read_resource::<BlockedRegions>()));
    // A replica adds what it is told, and refuses to remove what it does not hold.
    apply_disclosed(&replica, &[hud(ADD_METRIC_ID, b(1, 2, 3).pack()).as_slice()]).unwrap();
    assert_eq!(current(&replica.read_resource::<BlockedRegions>()), Some(BTreeMap::from([(b(1, 2, 3), 1)])));
    assert!(apply_disclosed(&replica, &[hud(REMOVE_METRIC_ID, b(9, 9, 9).pack()).as_slice()]).is_err());
    replica.maintain();
}

/// Creeps and summons caught by a blocker walk out of it too, and only out of it.
#[test]
fn creeps_and_summons_walk_out_of_a_blocker_raised_on_them() {
    let at = |x: i32, y: i32| Vec2::new(Fixed64::from_i32(x), Fixed64::from_i32(y));
    let (radius, step) = (Fixed64::from_i32(20), Fixed64::from_i32(5));
    let regions = compose(terrain(), &BTreeMap::from([(b(0, 0, 80), 1), (b(300, 0, 80), 1)]));
    let target = at(600, 0);
    let mut routed = (at(0, 0), 0);
    let (mut stepped, mut summoned) = (at(0, 0), at(0, 0));
    let mut nav = crate::runtime::comp::SummonNavigation::default();
    let held = |p: Vec2| crate::tick::hero_move_tick::path_hits_regions(p, p, radius, &compose(terrain(), &BTreeMap::from([(b(300, 0, 80), 1)])));
    for _ in 0..400 {
        routed.0 = crate::tick::hero_command_tick::static_advance_route(&[target], &mut routed.1, routed.0, step, radius, &regions);
        stepped = crate::tick::hero_command_tick::static_step_toward(stepped, target, step, radius, &regions);
        summoned = super::super::summon_navigation::advance(&mut nav, summoned, target, step, Fixed64::from_raw(17), radius, &regions);
        assert!(!held(routed.0) && !held(stepped) && !held(summoned), "the other blocker still stands");
    }
    for (who, at) in [("route", routed.0), ("step", stepped), ("summon", summoned)] {
        assert!((at - target).length() < Fixed64::from_i32(5), "{who} stopped at {at:?}");
    }
}

#[test]
fn trees_are_read_without_the_blocker_squares() {
    let map = omoba_template_ids::moba_map_by_name("nobu").unwrap();
    let with = compose(super::super::tree_cut::regions(map, &Default::default()), &BTreeMap::from([(b(0, 0, 50), 1)]));
    assert_eq!(super::super::tree_cut::cut_set_of(map, &with), Some(Default::default()));
}

/// A terrain with some squares open answers as one that never had them, in every search and test.
#[test]
fn an_open_square_is_as_good_as_none() {
    use crate::tick::hero_command_tick::{static_next_waypoint, static_travel_reachable, TerrainIndex};
    use omoba_sim::Vec2;
    let mut rows: Vec<BlockedRegion> = (0..60).map(|at| Blocker { x: at % 10 * 300 - 1500, y: at / 10 * 420 - 1200, r: 60 }.region())
        .map(|mut region| { region.name = "tree".into(); region }).collect();
    rows.extend((0..14).map(|at| Blocker { x: at * 110 - 700, y: at % 3 * 40, r: 70 }.region()));
    let regions = BlockedRegions::new(rows);
    let whole = TerrainIndex::cached(&regions);
    let mut state = 7u64;
    let mut roll = |most: i64| { state = state.wrapping_mul(6364136223846793005).wrapping_add(1442695040888963407); (state >> 33) as i64 % most };
    let (mut opened, mut differ) = (0, 0);
    for _ in 0..600 {
        let mut point = |x: i64, y: i64| Vec2::new(Fixed64::from_raw((roll(x * 2) - x) * 1024 + roll(1024)), Fixed64::from_raw((roll(y * 2) - y) * 1024 + roll(1024)));
        let (at, to) = (point(800, 120), point(1600, 1300));
        let radius = Fixed64::from_i32(20);
        let open = open_around(&regions, at, radius);
        let slow = BlockedRegions::new(regions.0.iter().enumerate().filter(|(row, _)| !open.open().contains(&(*row as u32))).map(|(_, region)| region.clone()).collect());
        opened += usize::from(!open.open().is_empty());
        assert!(matches!(open_around(&slow, at, radius), std::borrow::Cow::Borrowed(_)), "every square around it is open");
        assert_eq!(TerrainIndex::cached(&open).hits(at, to, radius), TerrainIndex::new(&slow).hits(at, to, radius));
        assert_eq!(super::super::tick::hero_move_tick::path_hits_regions(at, to, radius, &open), super::super::tick::hero_move_tick::path_hits_regions(at, to, radius, &slow));
        let way = static_next_waypoint(at, to, radius, &regions);
        assert_eq!(way, static_next_waypoint(at, to, radius, &slow));
        assert_eq!(static_travel_reachable(at, to, radius, &regions), static_travel_reachable(at, to, radius, &slow));
        differ += usize::from(whole.hits(at, at, radius) && way.is_some());
    }
    assert!(opened > 150 && differ > 50, "{opened} {differ}");
}
