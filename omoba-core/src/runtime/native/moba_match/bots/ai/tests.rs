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
fn duel()->RoleBotMatchPlan {duel_of("date_masamune")}
fn duel_of(first:&str)->RoleBotMatchPlan {
    plan(&[(1,1,first,BotRole::Mid),(2,1,"saika_magoichi",BotRole::Carry),(6,2,"murakami_yoshikiyo",BotRole::Mid),(7,2,"omatsu",BotRole::Top)])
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
    let kinds=|seen:bool,behind:bool| {
        let mut stage=Stage::new(&duel(),8);
        let here=if behind {
            let state=stage.world.read_resource::<MobaMatch>();
            let lane=lane::Lane::new(&state.routes[1][0]);
            let tower=stage.world.read_storage::<Pos>().get(state.lane_towers[1][0].unwrap()).unwrap().0;
            lane.point(lane.locate(tower).0-Fixed64::from_i32(200))
        } else {middle(&stage,-600)};
        stage.place(1,here);stage.health(1,200);
        if seen {let near=middle(&stage,-100);stage.place(6,near);}
        stage.listen(200).into_iter().filter(|(_,player,_)|*player==1).map(|(_,_,input)|input).collect::<Vec<_>>()
    };
    let recalls=|inputs:&[PlayerInputEnum]|inputs.iter().any(|input|matches!(input,PlayerInputEnum::Recall(_)));
    assert!(recalls(&kinds(false,true)),"{:?}",kinds(false,true));
    assert!(!recalls(&kinds(false,false)),"not in the middle of the lane: behind the tower first");
    let seen=kinds(true,false);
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

#[test]
fn an_enemy_out_of_sight_is_remembered_fades_and_is_never_a_target() {
    let mut stage=Stage::new(&duel(),11);
    let here=middle(&stage,-300);
    let (near,away)=(middle(&stage,-60),middle(&stage,6000));
    stage.place(1,here);stage.place(2,middle(&stage,-4500));stage.place(6,near);stage.place(7,near+at(60,60));
    stage.listen(90);
    let known=|stage:&Stage|stage.world.read_resource::<BotDirector>().views[0].known.iter().map(|(player,last)|(*player,last.at,last.unit.position)).collect::<Vec<_>>();
    let before=known(&stage);
    assert_eq!(before.iter().map(|row|row.0).collect::<Vec<_>>(),[6,7]);
    let bodies=[stage.hero(6).id(),stage.hero(7).id()];
    stage.place(6,away);stage.place(7,away+at(60,60));
    let after=stage.listen(300).into_iter().filter(|(_,player,_)|*player==1).collect::<Vec<_>>();
    assert_eq!(known(&stage).iter().map(|row|row.2).collect::<Vec<_>>(),before.iter().map(|row|row.2).collect::<Vec<_>>(),"where they were seen, not where they are");
    // The first moments may still carry an order given in sight; none is given after.
    assert!(!after.iter().any(|(tick,_,input)|*tick>150 && matches!(input,PlayerInputEnum::AttackTarget(attack) if bodies.contains(&attack.target_id))),"{after:?}");
    assert!(!after.iter().any(|(_,_,input)|matches!(input,PlayerInputEnum::Recall(_))),"no recall where they just stood: {after:?}");
    for (_,_,input) in &after {
        if let PlayerInputEnum::MoveTo(MoveTo {target:Some(to),..})=input {
            let to=Vec2::new(Fixed64::from_raw(i64::from(to.x)),Fixed64::from_raw(i64::from(to.y)));
            assert!((to-near).length()>=(here-near).length(),"not back towards them: {to:?}");
        }
    }
    stage.world.write_resource::<MobaMatch>().heroes.iter_mut().find(|slot|slot.player_id==6).unwrap().deaths+=1;
    stage.listen(60);
    assert_eq!(known(&stage).iter().map(|row|row.0).collect::<Vec<_>>(),[7],"the scoreboard says he died");
}

#[test]
fn a_hero_shut_in_by_rocks_hits_back_instead_of_asking_to_walk() {
    let outcome=|rocks:bool| {
        let mut stage=Stage::new(&duel(),12);
        let here=middle(&stage,-300);
        stage.place(1,here);stage.place(2,middle(&stage,-4500));
        stage.place(6,here+at(90,0));stage.place(7,here+at(0,90));
        if rocks {
            let square=|x:i32,y:i32,w:i32,h:i32|crate::runtime::native::comp::BlockedRegion {name:"rock".into(),points:[(-w,-h),(w,-h),(w,h),(-w,h)]
                .into_iter().map(|(dx,dy)|here+at(x+dx,y+dy)).map(|p|(p.x.to_f32_for_render(),p.y.to_f32_for_render()).into()).collect()};
            let mut regions=stage.world.write_resource::<BlockedRegions>();
            for (x,y,w,h) in [(200,0,20,220),(-200,0,20,220),(0,200,220,20),(0,-200,220,20)] {regions.0.push(square(x,y,w,h));}
        }
        let foes=[stage.hero(6).id(),stage.hero(7).id()];
        let mine=stage.listen(240).into_iter().filter(|(_,player,_)|*player==1).map(|(_,_,input)|input).collect::<Vec<_>>();
        let hits=mine.iter().any(|input|matches!(input,PlayerInputEnum::AttackTarget(attack) if foes.contains(&attack.target_id)));
        let walks=mine.iter().any(|input|matches!(input,PlayerInputEnum::MoveTo(_)));
        (hits,walks,mine)
    };
    let (_,walks,open)=outcome(false);
    assert!(walks,"in the open it walks away from two: {open:?}");
    let (hits,walks,shut)=outcome(true);
    assert!(hits && !walks,"{shut:?}");
}

#[test]
fn a_fight_has_one_focus_that_sticks_and_only_a_bleeding_one_counts() {
    let (config,_)=duel().compile(1,SimulationTickProfile::Production120Hz).unwrap();
    let settings=config.bot_ai.unwrap();
    let hero=|id:u64,x:i32,team:u32,hp:i64|SeenUnit {canonical_id:id,position:at(x,0),team,kind:1,owner_player_id:id as u32,hp_raw:hp*1024,max_hp_raw:1000*1024,
        threat:Fixed64::ZERO,radius:Fixed64::ZERO};
    let seen=[hero(1,0,1,900),hero(2,200,1,900),hero(6,500,2,900),hero(7,600,2,400),hero(8,9000,2,100)];
    assert!(skirmishes(&seen,&BTreeMap::new(),&[],1,100,&settings).is_empty(),"nobody bleeds: they only face each other");
    let wounded=BTreeMap::from([(1,90)]);
    let first=skirmishes(&seen,&wounded,&[],1,100,&settings);
    assert_eq!(first.iter().map(|fight|fight.focus).collect::<Vec<_>>(),[7],"the weak one in reach, not the weaker one far away");
    // The other falls a little behind him: the team stays where it is, for a while.
    let mut later=seen;later[2].hp_raw=300*1024;
    assert_eq!(skirmishes(&later,&wounded,&first,1,160,&settings)[0].focus,7);
    assert_eq!(skirmishes(&later,&wounded,&first,1,100+settings.ticks(3000),&settings)[0].focus,6);
}

#[test]
fn a_hero_goes_to_a_comrades_fight_it_can_turn_and_not_to_a_lost_one() {
    let goes=|weak:bool| {
        let mut stage=Stage::new(&duel(),13);
        let fight=middle(&stage,-200);
        stage.place(1,middle(&stage,-2400));
        stage.place(2,fight);stage.place(6,middle(&stage,100));stage.place(7,if weak {fight+at(80,80)} else {middle(&stage,6000)});
        if weak {stage.health(2,150);}
        let mut mine=Vec::new();
        for round in 0..6 {
            stage.health(2,if weak {150-round*12} else {900-round*20});
            mine.extend(stage.listen(60).into_iter().filter(|(_,player,_)|*player==1).map(|(_,_,input)|input));
        }
        let doing=stage.world.read_resource::<BotDirector>().doing(1).unwrap().0;
        (doing,mine)
    };
    assert_eq!(goes(false).0,"help","{:?}",goes(false).1);
    assert_ne!(goes(true).0,"help","{:?}",goes(true).1);
}

#[test]
fn the_skill_table_knows_every_playable_kit_and_reads_ranks_and_ratios() {
    let table=skills::skills();
    assert!(table.len()>350,"{}",table.len());
    let blast=&table["b04_fire_blast"];
    let power=skills::Power {strength:100,agility:0,intelligence:0,attack:0};
    assert!(!blast.ultimate && blast.hurts());
    assert_eq!((blast.hits_for(1,power,1000),blast.hits_for(4,power,1000),blast.hits_for(9,power,1000)),(105,315,315));
    assert_eq!(table["b14_iai_slash"].hits_for(1,power,1000),140,"70 and seven tenths of the strength");
    assert!(table["b04_tanegashima"].ultimate && table["b04_tanegashima"].lends_attack());
    // The rest are kits that only move, heal, summon or strengthen.
    let armed=omoba_template_ids::HERO_PLAYABLE_IDS.iter().filter(|id|omoba_template_ids::hero_by_name(id.as_str())
        .is_some_and(|hero|omoba_template_ids::active_hero_abilities(hero).iter().any(|ability|table.contains_key(ability.as_str())))).count();
    assert!(armed*10>=omoba_template_ids::HERO_PLAYABLE_IDS.len()*9,"{armed}");
}

/// Two mid heroes face to face on the line, six levels and their skills up.
fn face_off(seed:u64,mine:i32,his:i32)->(Stage,u32) {face_off_as("date_masamune",seed,mine,his)}
fn face_off_as(first:&str,seed:u64,mine:i32,his:i32)->(Stage,u32) {
    let mut stage=Stage::new(&duel_of(first),seed);
    let here=middle(&stage,-300);
    stage.place(1,here);stage.place(6,middle(&stage,-60));
    stage.place(2,middle(&stage,-6000));stage.place(7,middle(&stage,6000));
    let hero=stage.hero(1);
    {
        let mut heroes=stage.world.write_storage::<Hero>();let hero=heroes.get_mut(hero).unwrap();
        hero.level=6;
        for id in hero.abilities.clone() {hero.ability_levels.insert(id,2);}
    }
    // The catalogue a server loads from the scripts: what a cast costs.
    let mut catalogue=crate::runtime::ability_runtime::AbilityRegistry::new();
    for id in stage.world.read_storage::<Hero>().get(hero).unwrap().abilities.iter() {
        catalogue.register(serde_json::from_value(serde_json::json!({"id":id,"name":id,"ability_type":"active","target_type":"none","max_level":4,
            "levels":{"2":{"cooldown":10,"mana_cost":0,"range":700}}})).unwrap());
    }
    stage.world.insert(catalogue);
    if stage.world.try_fetch::<crate::runtime::ability_runtime::BuffStore>().is_none() {
        stage.world.insert(crate::runtime::ability_runtime::BuffStore::new());
    }
    // The health of the sixth level: the stage seats first-level heroes.
    for player in [1,6] {
        let hero=stage.hero(player);
        stage.world.write_storage::<CProperty>().get_mut(hero).unwrap().mhp=Fixed64::from_i32(1200);
    }
    stage.health(1,mine);stage.health(6,his);
    let foe=stage.hero(6).id();
    (stage,foe)
}
fn doing_of(stage:&mut Stage,ticks:u64)->Vec<&'static str> {
    let mut seen=Vec::new();
    for _ in 0..ticks {
        stage.listen(1);
        let name=stage.world.read_resource::<BotDirector>().doing(1).map_or("",|doing|doing.0);
        if seen.last()!=Some(&name) {seen.push(name);}
    }
    seen
}

#[test]
fn a_hero_kills_what_it_can_kill_and_trades_with_what_it_cannot() {
    let (mut stage,_)=face_off(21,900,120);
    let kill=doing_of(&mut stage,120);
    assert!(kill.iter().any(|name|name.starts_with("kill")),"one combo from death: {kill:?}");
    let (mut stage,_)=face_off(21,1000,900);
    let fresh=doing_of(&mut stage,120);
    assert!(!fresh.iter().any(|name|name.starts_with("kill")),"a fresh one is not all in: {fresh:?}");
    assert!(fresh.iter().any(|name|name.starts_with("trade")),"but worth a round: {fresh:?}");
}

#[test]
fn a_hero_with_nothing_up_does_not_stand_and_swing() {
    let (mut stage,_)=face_off(22,1000,1000);
    let hero=stage.hero(1);
    {
        let mut heroes=stage.world.write_storage::<Hero>();let hero=heroes.get_mut(hero).unwrap();
        for id in hero.abilities.clone() {hero.ability_cooldowns.insert(id,Fixed64::from_i32(20));}
    }
    let names=doing_of(&mut stage,240);
    assert!(!names.iter().any(|name|matches!(*name,"trade"|"trade_cast"|"kill"|"fight")),"{names:?}");
}

#[test]
fn a_hero_one_round_from_death_leaves_before_it_comes() {
    let (mut stage,_)=face_off(23,130,1000);
    let names=doing_of(&mut stage,120);
    assert!(names.iter().any(|name|matches!(*name,"retreat"|"cast_to_live"|"go_home"|"use_item")) && !names.iter().any(|name|name.starts_with("trade")),"{names:?}");
}

#[test]
fn a_round_of_blows_ends_with_steps_back() {
    let (mut stage,_)=face_off(21,1000,900);
    let hero=stage.hero(1);
    for _ in 0..240 {
        stage.listen(1);
        if stage.world.read_resource::<BotDirector>().doing(1).is_some_and(|doing|doing.0=="trade") {break;}
    }
    // What it had is spent.
    {
        let mut heroes=stage.world.write_storage::<Hero>();let hero=heroes.get_mut(hero).unwrap();
        for id in hero.abilities.clone() {hero.ability_cooldowns.insert(id,Fixed64::from_i32(20));}
    }
    let names=doing_of(&mut stage,240);
    assert_eq!(names[..2],["trade","back_off"],"{names:?}");
    // And no second round, nor blows alone, until something is up again.
    let names=doing_of(&mut stage,600);
    assert!(!names.iter().any(|name|name.starts_with("trade") || *name=="poke"),"{names:?}");
}
/// Hurt and out of everyone's sight it goes on walking home once it could shop from there: health
/// comes back at the fountain only.
#[test]
fn who_goes_home_for_health_goes_all_the_way() {
    let mut plan=duel();
    plan.map_id="nobu".into();
    let mut stage=Stage::new(&plan,5);
    let home=stage.world.read_resource::<MobaMatch>().bot_home(1,0);
    let lane=middle(&stage,0);
    let reach=crate::runtime::native::shop::shop_radius(&stage.world.read_resource::<MobaMatch>());
    assert!(reach>Fixed64::from_i32(omoba_template_ids::MOBA_BASE_RECOVERY_RADIUS as i32+100),"the case it is about");
    let hero=stage.hero(1);
    stage.place(1,home+(lane-home).normalized()*(reach-Fixed64::from_i32(60)));
    let most=stage.world.read_storage::<CProperty>().get(hero).unwrap().mhp;
    stage.health(1,(most.raw()/1024/6) as i32);
    let names=doing_of(&mut stage,60);
    assert!(names.contains(&"go_home"),"{names:?}");
}

/// Skills he is out of reach of kill nobody: it does not call the kill from afar.
#[test]
fn a_kill_is_called_where_the_skills_reach() {
    let (mut stage,_)=face_off(21,900,330);
    let close=doing_of(&mut stage,60);
    assert!(close.iter().any(|name|name.starts_with("kill")),"in reach: {close:?}");
    let (mut stage,_)=face_off(21,900,330);
    let away=middle(&stage,760);
    stage.place(6,away);
    let far=doing_of(&mut stage,30);
    assert!(!far.iter().any(|name|name.starts_with("kill")),"1060 away: {far:?}");
}
/// A creep that ripens in the middle of a round does not end it.
#[test]
fn a_round_is_seen_through_past_a_ripe_creep() {
    let (mut stage,_)=face_off(21,1000,900);
    let there=middle(&stage,-220);
    let theirs=stage.world.read_resource::<MobaMatch>().config.teams[1];
    let mut unit=Unit::new("lane_melee".into(),"creep".into(),UnitType::Creep);unit.max_hp=800;unit.current_hp=500;
    let creep=stage.world.create_entity().with(unit).with(Pos(there)).with(faction(1,theirs))
        .with(ReplicationScope {kind:ReplicationScopeKind::OwnerTeam,owner_team:Some(theirs)})
        .with(CProperty {hp:Fixed64::from_i32(500),mhp:Fixed64::from_i32(800),msd:Fixed64::from_i32(300),def_physic:Fixed64::ZERO,def_magic:Fixed64::ZERO}).build();
    stage.world.maintain();
    let mut begun=0;
    for _ in 0..240 {
        stage.listen(1);
        let name=stage.world.read_resource::<BotDirector>().doing(1).map_or("",|doing|doing.0);
        if name.starts_with("trade") {
            begun+=1;
            if begun==1 {stage.world.write_storage::<CProperty>().get_mut(creep).unwrap().hp=Fixed64::from_i32(20);}
        } else if begun>0 {break;}
    }
    assert!(begun>=30,"half a second of it at least: {begun}");
}
/// A kill once begun is carried through, though what is left in hand would not do it alone.
#[test]
fn a_kill_begun_is_seen_through() {
    let (mut stage,_)=face_off(21,900,330);
    let foe=stage.hero(6);
    let mut after=0;
    for _ in 0..180 {
        stage.listen(1);
        let name=stage.world.read_resource::<BotDirector>().doing(1).map_or("",|doing|doing.0);
        if name.starts_with("kill") {
            after+=1;
            if after==1 {stage.world.write_storage::<CProperty>().get_mut(foe).unwrap().hp=Fixed64::from_i32(1100);}
        } else if after>0 {break;}
    }
    assert!(after>=45,"it does not give up at once: {after}");
}
/// With its last skill gone a round is over at the next thought (a fifth of a second): it does not
/// stay to swing.
#[test]
fn a_round_ends_with_its_last_skill() {
    let (mut stage,_)=face_off(21,1000,900);
    let hero=stage.hero(1);
    let (mut begun,mut bare)=(false,0);
    for _ in 0..240 {
        stage.listen(1);
        let name=stage.world.read_resource::<BotDirector>().doing(1).map_or("",|doing|doing.0);
        if !name.starts_with("trade") {if begun {break;} continue;}
        if begun {bare+=1;}
        begun=true;
        let mut heroes=stage.world.write_storage::<Hero>();let hero=heroes.get_mut(hero).unwrap();
        for id in hero.abilities.clone() {hero.ability_cooldowns.insert(id,Fixed64::from_i32(20));}
    }
    assert!(begun && bare<=30,"{bare} ticks with nothing up");
}
/// Beside a comrade who is at it, and with the better of it, it fights on instead of trading a round
/// and stepping back; alone against the same enemy it is a round.
#[test]
fn two_on_one_is_a_fight_and_not_a_round() {
    let names=|help:bool| {
        let (mut stage,_)=face_off(21,1000,900);
        if help {let beside=middle(&stage,-300)+at(90,90);stage.place(2,beside);}
        let mut names=Vec::new();
        for tick in 0..360 {
            // The comrade is being struck.
            if help {stage.health(2,1000-tick/4);}
            names.extend(doing_of(&mut stage,1));
        }
        names
    };
    let helped=names(true);
    assert!(helped.iter().filter(|name|**name=="fight").count()>=120,"{helped:?}");
    // The blow by which it learns of the fight is a third of a second old at most.
    let late=&helped[120..];
    assert!(!late.iter().any(|name|name.starts_with("trade") || *name=="back_off"),"{late:?}");
    assert!(names(false).iter().any(|name|name.starts_with("trade")));
}
/// An ultimate that only makes it stronger (A07 戰國最強, 100 s) is not spent on an exchange, nor on
/// somebody at the edge of its sight; for a kill it goes.
#[test]
fn a_stance_ultimate_waits_for_a_fight() {
    let ults=|his:i32,apart:Option<i32>| {
        let (mut stage,_)=face_off_as("honda_tadakatsu",21,1000,his);
        if let Some(apart)=apart {let there=middle(&stage,-300+apart);stage.place(6,there);}
        stage.bots.ability_policies=["a07_strongest"].map(|id|serde_json::from_value(serde_json::json!({"ability":id,"intent":{"kind":"self_engage","threat_radius":900}})).unwrap()).into();
        let inputs=stage.listen(360);
        inputs.iter().filter(|(_,player,input)|*player==1 && matches!(input,PlayerInputEnum::CastAbility(_))).count()
    };
    assert_eq!(ults(1000,None),0,"an even exchange");
    assert_eq!(ults(1000,Some(800)),0,"somebody passing by");
    assert!(ults(200,None)>0,"a kill");
}
/// A skill just pressed does not hold back the next: a kill presses more than one within a second.
#[test]
fn a_kill_presses_one_skill_after_another() {
    let (mut stage,_)=face_off_as("honda_tadakatsu",21,1000,330);
    stage.bots.ability_policies=["a07_unscathed","a07_strongest"].map(|id|serde_json::from_value(serde_json::json!({"ability":id,"intent":{"kind":"self_engage","threat_radius":900}})).unwrap()).into();
    let mut pressed=std::collections::BTreeSet::new();
    let mut first=None;
    for (tick,player,input) in stage.listen(360) {
        if let (1,PlayerInputEnum::CastAbility(cast))=(player,&input) {
            let first=*first.get_or_insert(tick);
            if tick<=first+100 {pressed.insert(cast.ability_index);}
        }
    }
    assert!(pressed.len()>=2,"{pressed:?}");
}
