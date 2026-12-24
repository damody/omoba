use super::*;
use crate::runtime::SimulationTickProfile;
use specs::Builder;

const MAP:&str="three_lane_quick_training";

fn plan(seats:&[(u32,u32,&str,BotRole)])->RoleBotMatchPlan {
    let players:Vec<_>=seats.iter().map(|(player_id,team_id,hero,role)|serde_json::json!({
        "player_id":player_id,"team_id":team_id,"hero":hero,"role":role,"lane":"mid","bot":true})).collect();
    serde_json::from_value(serde_json::json!({"schema_version":1,"map_id":MAP,"think_hz":5,"players":players,
        "sustain":{"recall_below_hp_per_mille":350,"leave_base_at_hp_per_mille":850,"threat_radius":1000},
        "bot_ai":{"version":"v2"}})).unwrap()
}
fn duel()->RoleBotMatchPlan {
    plan(&[(1,1,"date_masamune",BotRole::Mid),(2,1,"saika_magoichi",BotRole::Carry),(6,2,"murakami_yoshikiyo",BotRole::Mid),(7,2,"omatsu",BotRole::Top)])
}
struct Stage { world:World, bots:RoleBotConfig, tick:u64 }
impl Stage {
    fn new(plan:&RoleBotMatchPlan,seed:u64)->Self {
        let (config,bots)=plan.compile(seed,SimulationTickProfile::Production120Hz).unwrap();
        let pool=crate::runtime::StateInitializer::create_thread_pool();
        let mut world=crate::runtime::StateInitializer::setup_campaign_ecs_world(&pool);
        setup_single_lane_match(&mut world,config).unwrap();
        world.write_resource::<MobaMatch>().phase=MobaMatchPhase::Playing;
        Self {world,bots,tick:0}
    }
    fn hero(&self,player:u32)->Entity {
        self.world.read_resource::<MobaMatch>().heroes.iter().find(|slot|slot.player_id==player).unwrap().entity.unwrap()
    }
    fn place(&mut self,player:u32,at:Vec2) {let hero=self.hero(player);self.world.write_storage::<Pos>().get_mut(hero).unwrap().0=at;}
    fn health(&mut self,player:u32,per_mille:i32) {
        let hero=self.hero(player);let mut all=self.world.write_storage::<CProperty>();let health=all.get_mut(hero).unwrap();
        health.hp=health.mhp*Fixed64::from_i32(per_mille)/Fixed64::from_i32(1000);
    }
    /// The bots' inputs of the next `ticks` ticks of a world where nothing else moves.
    fn listen(&mut self,ticks:u64)->Vec<(u64,u32,PlayerInputEnum)> {
        let mut out=Vec::new();
        for _ in 0..ticks {
            self.tick+=1;
            self.world.write_resource::<Tick>().0=self.tick;
            crate::runtime::run_committed_visibility_wave_b(&mut self.world,self.tick,0);
            out.extend(role_bot_inputs(&self.world,&self.bots).unwrap().into_iter().filter_map(|(player,input)|Some((self.tick,player,input.action?))));
        }
        out
    }
}
fn at(x:i32,y:i32)->Vec2 {Vec2::new(Fixed64::from_i32(x),Fixed64::from_i32(y))}
/// Half way down the middle lane of side 0, and a point `ahead` of it.
fn middle(stage:&Stage,ahead:i32)->Vec2 {
    let state=stage.world.read_resource::<MobaMatch>();
    let lane=lane::Lane::new(&state.routes[1][0]);
    lane.point(lane.length()/Fixed64::from_i32(2)+Fixed64::from_i32(ahead))
}

#[test]
fn the_switch_is_optional_bounded_and_refuses_held_seats() {
    let on=duel();
    let (config,_)=on.compile(1,SimulationTickProfile::Production120Hz).unwrap();
    assert_eq!(config.bot_ai.as_ref().unwrap().ticks_per_second,120);
    let mut off=on.clone();off.bot_ai=None;
    assert!(off.compile(1,SimulationTickProfile::Production120Hz).unwrap().0.bot_ai.is_none());
    assert!(serde_json::to_value(&off).unwrap().get("bot_ai").is_none(),"an old recipe stays byte for byte what it was");
    for (apm,reaction_ms) in [(0,260),(700,260),(130,0),(130,5000)] {
        let mut bad=on.clone();bad.bot_ai=Some(BotAiPlan {apm,reaction_ms,..on.bot_ai.clone().unwrap()});
        assert!(bad.compile(1,SimulationTickProfile::Production120Hz).is_err());
    }
    let mut held=serde_json::to_value(&on).unwrap();
    held["showcase"]=serde_json::json!({"start_level":6,"minion_waves":false,"placements":{"6":[2750,2400]},"hold_players":[6],"hold_hp_permille":5000});
    if let Ok(held)=serde_json::from_value::<RoleBotMatchPlan>(held) {
        assert!(held.compile(1,SimulationTickProfile::Production120Hz).unwrap_err().contains("held seats"));
    } else {panic!("the showcase fixture must parse");}
}

#[test]
fn one_seed_gives_one_sequence_and_no_common_beat() {
    let run=|seed|Stage::new(&duel(),seed).listen(1200);
    let first=run(5);
    assert_eq!(format!("{first:?}"),format!("{:?}",run(5)));
    assert_ne!(format!("{first:?}"),format!("{:?}",run(6)));
    assert!(first.len()>=8,"{} inputs",first.len());
    let mut ticks:Vec<_>=first.iter().map(|(tick,_,_)|*tick).collect();
    let all=ticks.len();ticks.dedup();
    assert!(all-ticks.len()<=all/8,"{} of {all} inputs share a tick",all-ticks.len());
    assert!(first[0].0>=15,"nobody answers the first frame: {}",first[0].0);
}

#[test]
fn a_hero_caught_by_two_walks_away_and_one_that_has_help_fights() {
    let outcome=|help:bool| {
        let mut stage=Stage::new(&duel(),3);
        let (here,near)=(middle(&stage,-300),middle(&stage,-60));
        let far=middle(&stage,-2500);
        stage.place(1,here);stage.place(2,if help {here} else {far});stage.place(6,near);
        stage.place(7,if help {middle(&stage,2500)} else {near+at(60,60)});
        (stage.listen(240).into_iter().filter(|(_,player,_)|*player==1).map(|(_,_,input)|input).collect::<Vec<_>>(),here,near,stage.hero(6).id())
    };
    let (alone,here,near,_)=outcome(false);
    let Some(PlayerInputEnum::MoveTo(MoveTo {target:Some(to),..}))=alone.first() else {panic!("walks: {alone:?}");};
    let to=Vec2::new(Fixed64::from_raw(i64::from(to.x)),Fixed64::from_raw(i64::from(to.y)));
    assert!((to-near).length()>(here-near).length(),"away from them");
    assert!(!alone.iter().any(|input|matches!(input,PlayerInputEnum::AttackTarget(_))),"{alone:?}");
    let (helped,_,_,foe)=outcome(true);
    assert!(helped.iter().any(|input|matches!(input,PlayerInputEnum::AttackTarget(attack) if attack.target_id==foe)),"{helped:?}");
}

#[test]
fn a_hero_under_a_tower_without_a_wave_gets_out() {
    let mut stage=Stage::new(&duel(),4);
    let tower={
        let state=stage.world.read_resource::<MobaMatch>();
        let tower=state.lane_towers[1][1].unwrap();
        stage.world.read_storage::<Pos>().get(tower).unwrap().0
    };
    let step=(middle(&stage,0)-tower).normalized();
    stage.place(1,tower+step*Fixed64::from_i32(400));
    let mine:Vec<_>=stage.listen(180).into_iter().filter(|(_,player,_)|*player==1).collect();
    let (tick,_,PlayerInputEnum::MoveTo(MoveTo {target:Some(to),..}))=&mine[0] else {panic!("{mine:?}");};
    assert!((15..=120).contains(tick),"a reaction, neither instant nor lost: {tick}");
    let to=Vec2::new(Fixed64::from_raw(i64::from(to.x)),Fixed64::from_raw(i64::from(to.y)));
    assert!((to-tower).length()>Fixed64::from_i32(800),"out of its reach: {to:?} from {tower:?}");
}

#[test]
fn a_nearly_dead_hero_with_nobody_about_recalls_and_a_seen_one_does_not() {
    let kinds=|seen:bool| {
        let mut stage=Stage::new(&duel(),8);
        let here=middle(&stage,-600);
        stage.place(1,here);stage.health(1,200);
        if seen {let near=middle(&stage,-100);stage.place(6,near);}
        stage.listen(200).into_iter().filter(|(_,player,_)|*player==1).map(|(_,_,input)|input).collect::<Vec<_>>()
    };
    assert!(kinds(false).iter().any(|input|matches!(input,PlayerInputEnum::Recall(_))),"{:?}",kinds(false));
    let seen=kinds(true);
    assert!(!seen.iter().any(|input|matches!(input,PlayerInputEnum::Recall(_))) && seen.iter().any(|input|matches!(input,PlayerInputEnum::MoveTo(_))),"{seen:?}");
}

#[test]
fn a_new_script_clears_only_its_heros_blackboard() {
    let mut stage=Stage::new(&duel(),9);
    stage.listen(60);
    for brain in stage.world.write_resource::<BotDirector>().brains.values_mut() {brain.quarry=Some((1,1));brain.latched.insert("retreat",1);}
    let kit=stage.world.read_resource::<MobaMatch>().heroes.iter().find(|slot|slot.player_id==6).unwrap().hero.abilities.clone();
    let code=kit[0].split('_').next().unwrap().to_owned();
    stage.world.insert(crate::scripting::loader::ScriptSwapsThisTick(vec![crate::game_proto::ScriptModuleSwap {
        module:format!("hero_{code}"),..Default::default()}]));
    let draws=stage.world.read_resource::<BotDirector>().brains[&6].dice.clone();
    stage.listen(1);
    let director=stage.world.read_resource::<BotDirector>();
    assert!(director.brains[&6].quarry.is_none() && director.brains[&6].latched.is_empty());
    assert!(director.brains[&1].quarry.is_some(),"the others remember");
    assert!(format!("{:?}",director.brains[&6].dice)>=format!("{draws:?}"),"its chance goes on, it does not start over");
    assert!(swapped_kit("hero_b35_old",&["b35_x".into()]) && !swapped_kit("hero_b35",&["a02_y".into()]) && swapped_kit("items",&[]));
}

#[test]
fn a_creep_one_attack_from_death_is_taken_before_a_fresh_one() {
    let mut stage=Stage::new(&duel(),10);
    let here=middle(&stage,-300);
    stage.place(1,here);
    let state=stage.world.remove::<MobaMatch>().unwrap();
    let creep=|world:&mut World,hp:i32,at:Vec2| {
        let mut unit=Unit::new("lane_melee".into(),"creep".into(),UnitType::Creep);unit.max_hp=800;unit.current_hp=hp;
        world.create_entity().with(unit).with(Pos(at)).with(faction(1,state.config.teams[1]))
            .with(ReplicationScope {kind:ReplicationScopeKind::OwnerTeam,owner_team:Some(state.config.teams[1])})
            .with(CProperty {hp:Fixed64::from_i32(hp),mhp:Fixed64::from_i32(800),msd:Fixed64::from_i32(300),def_physic:Fixed64::ZERO,def_magic:Fixed64::ZERO}).build()
    };
    let (fresh,dying)=(creep(&mut stage.world,800,here+at(60,0)),creep(&mut stage.world,20,here+at(0,90)));
    stage.world.insert(state);
    stage.world.maintain();
    let mine:Vec<_>=stage.listen(150).into_iter().filter(|(_,player,_)|*player==1).collect();
    assert!(matches!(&mine.first().expect("acts").2,PlayerInputEnum::AttackTarget(attack) if attack.target_id==dying.id()),"{mine:?}, fresh {}",fresh.id());
}
