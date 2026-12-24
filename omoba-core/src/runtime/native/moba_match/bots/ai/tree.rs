//! The behaviour tree. Its shape is Rust: a few node kinds and one template per way of fighting; what
//! differs between heroes is data. A tree is walked from the root at every think, so a branch higher
//! up (getting out of a tower) interrupts whatever a lower one was doing; what has to outlast one
//! think (a retreat does not end the moment the enemy is a step out of reach) is a [`Node::Latch`].
use super::*;
use super::lane::Lane;
use super::mind::{f,gap,Mind};
use super::outlet::{Key,Wish};

pub(super) enum Node {
    /// The first child that wants something.
    Select(&'static [Node]),
    /// The child, while the test holds.
    When(fn(&Mind)->bool,&'static Node),
    /// A long action: begins with `enter`, goes on for at least `least_ms` and then while `stay`.
    Latch {name:&'static str,enter:fn(&mut Mind)->bool,stay:fn(&mut Mind)->bool,least_ms:u64,child:&'static Node},
    Do(fn(&mut Mind)->Option<Wish>),
}

fn walk(node:&Node,mind:&mut Mind)->Option<Wish> {
    match node {
        Node::Select(children)=>children.iter().find_map(|child|walk(child,mind)),
        Node::When(test,child)=>if test(mind) {walk(child,mind)} else {None},
        Node::Latch {name,enter,stay,least_ms,child}=>{
            let on=match mind.brain.latched.get(name).copied() {
                Some(since)=>mind.s.tick<since+mind.s.settings.ticks(*least_ms) || stay(mind),
                None=>enter(mind),
            };
            if !on {mind.brain.latched.remove(name);return None;}
            let tick=mind.s.tick;
            mind.brain.latched.entry(name).or_insert(tick);
            walk(child,mind)
        },
        Node::Do(act)=>act(mind),
    }
}

pub(super) fn decide(mind:&mut Mind)->Wish {
    walk(if mind.part.role==BotRole::Jungle {&JUNGLER} else {&LANER},mind).unwrap_or(Wish::Stay)
}

use Node::{Do,Latch,Select,When};

/// Whatever the role: hands first, then life, then the errands a quiet moment allows.
static CHORES:Node=Select(&[
    Do(cleanse),
    When(|m|m.s.stunned,&Do(|_|Some(Wish::Stay))),
    Do(buy),
    Do(rest_at_home),
]);
static SURVIVE:Node=Select(&[
    Latch {name:"leave_tower",enter:tower_turns_on_us,stay:under_a_tower,least_ms:900,child:&Do(leave_tower)},
    When(can_finish,&Do(finish)),
    Latch {name:"step_back",enter:swarm_turns_on_us,stay:|m|m.swarmed(m.own.position),least_ms:900,child:&Do(step_back)},
    Latch {name:"retreat",enter:should_retreat,stay:still_pressed,least_ms:1300,child:&Select(&[Do(use_item),Do(cast_to_live),Do(retreat)])},
    When(wants_home,&Select(&[Do(use_item),Do(cast_to_live),Do(go_home)])),
]);
static PRACTICE:Node=Select(&[Do(use_item),Do(learn),Do(cast),Do(walk_to_a_tree)]);

static LANER:Node=Select(&[
    Do(cleanse_and_chores),Do(survive),Do(last_hit_now),Do(practice),
    When(|m|m.odds>=1100,&Do(fight)),
    When(|m|m.part.role==BotRole::Support,&Do(guard)),
    Do(last_hit),Do(poke),Do(siege),
    When(|m|m.part.role==BotRole::Support && carry(m).is_some(),&Do(escort)),
    Do(push),Do(hold_the_line),
]);
static JUNGLER:Node=Select(&[Do(cleanse_and_chores),Do(survive),Do(practice),When(|m|m.odds>=1100,&Do(fight)),Do(roam)]);

// A static cannot hold another by value: these three name the shared parts.
fn cleanse_and_chores(mind:&mut Mind)->Option<Wish> {walk(&CHORES,mind)}
fn survive(mind:&mut Mind)->Option<Wish> {walk(&SURVIVE,mind)}
fn practice(mind:&mut Mind)->Option<Wish> {walk(&PRACTICE,mind)}

// --- hands

/// An item or a spell the authority refused stays put away for a while; it says nothing about why.
const REFUSED_MS:u64=2500;

fn cleanse(mind:&mut Mind)->Option<Wish> {
    if !mind.s.has_control {return None;}
    let s=&mind.s;
    if let Some(slot)=s.registry.and_then(|registry|items::choose_control_cleanse(s.assignment.role,&s.config.item_builds,registry,s.inventory,s.health,true)) {
        return items::active_input(slot).action.map(|input|Mind::order(input,Key::Cleanse,100));
    }
    let slot=choose_summoner_control_cleanse(s.slot.player_id,&s.slot.summoners,s.state.summoner_catalog.as_ref(),true)?;
    Some(Mind::order(PlayerInputEnum::SummonerCast(crate::game_proto::SummonerCast {slot:u32::from(slot),x_raw:None,y_raw:None}),Key::Cleanse,100))
}

fn purchase(mind:&Mind)->Option<String> {
    items::choose_purchase(mind.s.assignment.role,&mind.s.config.item_builds,mind.s.registry?,mind.s.inventory,mind.s.gold)
}

fn buy(mind:&mut Mind)->Option<Wish> {
    if gap(mind.own.position,mind.home)>crate::runtime::native::shop::shop_radius(mind.s.state) {return None;}
    let item_id=purchase(mind)?;
    Some(Mind::order(PlayerInputEnum::ItemBuy(crate::game_proto::ItemBuy {item_id}),Key::Buy,150))
}

fn learn(mind:&mut Mind)->Option<Wish> {
    let upgrade=abilities::choose_upgrade(mind.s.hero,&mind.s.config.ability_learning)?;
    Some(Mind::order(PlayerInputEnum::UpgradeAbility(upgrade),Key::Learn,180))
}

fn use_item(mind:&mut Mind)->Option<Wish> {
    let s=&mind.s;
    let (role,builds,registry)=(s.assignment.role,&s.config.item_builds,s.registry?);
    builds.iter().find(|build|build.role==role).and_then(|build|build.active_use)?;
    use crate::runtime::ability_runtime::ItemTimedModifier;
    let observation=items::ActiveItemObservation {
        health:s.health,mana:s.hero.mana_pool.as_ref(),
        shield_raw:s.buffs.shield_remaining(s.entity).raw(),
        next_attack_bonus_raw:s.buffs.next_attack_bonus(s.entity).raw(),
        reduction_active:s.buffs.has_item_timed_modifier(s.entity,ItemTimedModifier::DamageReduction),
        sprint_active:s.buffs.has_item_timed_modifier(s.entity,ItemTimedModifier::Sprint),
        immobilized:mind.immobilized,silenced:s.buffs.is_silenced(s.entity),
        attack_windup:s.attack.attack_phase==crate::runtime::AttackSequencePhase::Windup,
        attack_range:mind.range,own_radius:mind.own.radius,hero:Some(s.hero),
    };
    if let Some(slot)=items::choose_active(role,builds,registry,s.inventory,mind.own.position,mind.team,&mind.seen,&observation) {
        let key=Key::Item(slot as u32);
        if mind.just_ordered(key,REFUSED_MS) {return None;}
        return items::active_input(slot).action.map(|input|Mind::order(input,key,90));
    }
    let (slot,target)=items::choose_targeted_active(role,builds,registry,s.inventory,mind.own.position,mind.team,&mind.seen,&observation)?;
    let key=Key::Item(slot as u32);
    if mind.just_ordered(key,REFUSED_MS) {return None;}
    items::targeted_input(slot,target)?.action.map(|input|Mind::order(input,key,100))
}

fn cast_with(mind:&Mind,policies:&[BotAbilityPolicy],defer_offense:bool)->Option<Wish> {
    let s=&mind.s;
    let policies=s.scene.policies(policies,s.entity,s.slot.player_id,&mind.own,&mind.seen);
    let focus=mind.brain.quarry.map(|(id,_)|id).or_else(||role_combat_focus(&mind.part,mind.team,mind.own.position,&mind.seen));
    let cast=s.scene.cast(s.hero,s.entity,s.assignment.role,mind.team,&mind.own,&mind.seen,&policies,focus,defer_offense,mind.immobilized)?;
    let slot=cast.ability_index;
    if mind.just_ordered(Key::Cast(slot),900) {return None;}
    Some(Mind::order(PlayerInputEnum::CastAbility(cast),Key::Cast(slot),90))
}

fn cast(mind:&mut Mind)->Option<Wish> {
    let config=mind.s.config;
    // Jumping in is for a fight it means to take, and never under a tower.
    let bold=mind.odds>=900 && !mind.foes.first().is_some_and(|foe|mind.guarded(foe.position));
    if bold {return cast_with(mind,&config.ability_policies,false);}
    let policies:Vec<_>=config.ability_policies.iter().filter(|policy|!matches!(policy.intent,
        BotAbilityIntent::LeapEnemyPoint {..}|BotAbilityIntent::ApproachEnemyPoint {..})).cloned().collect();
    cast_with(mind,&policies,false)
}

/// Heals and shields only: the hero is on its way out.
fn cast_to_live(mind:&mut Mind)->Option<Wish> {
    let config=mind.s.config;
    cast_with(mind,&config.ability_policies,true)
}

fn walk_to_a_tree(mind:&mut Mind)->Option<Wish> {
    let s=&mind.s;
    if mind.immobilized || s.scene.silenced(s.entity) || !mind.foes.is_empty() {return None;}
    let policies=s.scene.policies(&s.config.ability_policies,s.entity,s.slot.player_id,&mind.own,&mind.seen);
    s.scene.tree_approach(s.hero,s.entity,mind.team,&mind.own,&mind.seen,&policies,s.radius).map(|face|mind.walk(face,100))
}

// --- life

fn rest_at_home(mind:&mut Mind)->Option<Wish> {
    if gap(mind.own.position,mind.home)<=crate::runtime::native::shop::shop_radius(mind.s.state) {mind.brain.home_at=mind.s.tick;}
    let policy=mind.s.config.sustain.as_ref()?;
    match sustain::decide_with_mana(policy,mind.s.health,mind.s.hero.mana_pool.as_ref(),mind.own.position,mind.home,mind.team,&mind.seen)? {
        sustain::Recovery::Hold=>Some(mind.hold()),
        _=>None,
    }
}

/// Under a tower with nobody of ours to take its shots, or already taking them.
fn tower_turns_on_us(mind:&mut Mind)->bool {
    let Some(tower)=mind.tower_over(mind.own.position,40) else {return false;};
    let shot=i64::from(omoba_template_ids::moba_map_structure_stats(mind.s.state.config.map_id.as_deref().unwrap_or("")).tower_damage)*1024;
    // A tower shot is a big single loss; creeps nibble.
    let struck=mind.brain.health.iter().zip(mind.brain.health.iter().skip(1)).any(|((_,before),(at,after))|
        mind.busy_for(1,*at) && before-after>=shot*4/10);
    if mind.wave_at(&tower)<2 {return !can_finish(mind) || struck;}
    struck
}
fn under_a_tower(mind:&mut Mind)->bool {
    mind.tower_over(mind.own.position,120).is_some_and(|tower|mind.wave_at(&tower)<2)
}
fn leave_tower(mind:&mut Mind)->Option<Wish> {
    let tower=mind.tower_over(mind.own.position,400)?;
    let clear=tower.threat+tower.radius+mind.own.radius+f(260);
    let (along,off)=mind.lane.locate(tower.position);
    // Back down the lane when the tower stands on it, else straight away from the tower.
    let mut to=if off<=f(700) {mind.lane.point(along-clear-off)} else {tower.position+(mind.own.position-tower.position).normalized()*clear};
    if gap(to,tower.position)<clear-f(80) || !mind.reachable(to) {to=mind.refuge();}
    Some(mind.walk(to,90))
}

/// A wave with none of ours before it, already on us.
fn swarm_turns_on_us(mind:&mut Mind)->bool {mind.hurt_1s>=30 && mind.swarmed(mind.own.position)}
fn step_back(mind:&mut Mind)->Option<Wish> {
    let (along,off)=mind.lane.locate(mind.own.position);
    let to=if off<=f(800) {mind.lane.point(along-f(800))} else {mind.refuge()};
    Some(mind.walk(to,85))
}

/// An enemy hero two of our attacks from death, in reach, and nothing here that kills us first.
fn quarry_to_finish(mind:&Mind)->Option<SeenUnit> {
    if mind.hp_per_mille()<200 {return None;}
    mind.foes.iter().filter(|foe|gap(foe.position,mind.own.position)<=mind.range+f(200)
        && foe.hp_raw<=mind.hit(foe).raw()*2 && mind.odds>=250)
        .find(|foe|!mind.guarded(mind.stand_for(foe)) || mind.tower_shots_left()>=4).copied()
}
fn can_finish(mind:&Mind)->bool {quarry_to_finish(mind).is_some()}
fn finish(mind:&mut Mind)->Option<Wish> {let foe=quarry_to_finish(mind)?;mind.attack(&foe,90)}

fn low(mind:&Mind)->bool {
    mind.s.config.sustain.as_ref().is_some_and(|policy|mind.hp_per_mille()<i64::from(policy.recall_below_hp_per_mille))
}

fn should_retreat(mind:&mut Mind)->bool {
    if mind.foes.is_empty() {return false;}
    // Outmatched and close enough to be caught; or nearly dead; or melting.
    // Two of them close the way out from further off than one does.
    let outmanned=mind.outmanned();
    let caught=mind.foe_within(if outmanned {1400} else {900});
    let leave=(caught && mind.odds<if outmanned {800} else {600}) || low(mind) || (mind.hurt_1s>=220 && mind.odds<1400) || (mind.hurt_2s>=300 && mind.odds<1000);
    if leave {mind.brain.retreat_to=None;}
    leave
}
fn still_pressed(mind:&mut Mind)->bool {
    if mind.foes.is_empty() {return false;}
    mind.odds<900 || low(mind)
}
fn retreat(mind:&mut Mind)->Option<Wish> {
    let keep=mind.brain.retreat_to.filter(|to|gap(*to,mind.own.position)>f(200));
    let to=keep.unwrap_or_else(||mind.refuge());
    mind.brain.retreat_to=Some(to);
    mind.brain.quarry=None;
    // Nowhere further to run: fight back.
    if gap(to,mind.own.position)<=f(200) || mind.immobilized {
        return mind.foes.iter().find(|foe|mind.in_range(foe)).copied().and_then(|foe|mind.attack(&foe,100));
    }
    Some(mind.walk(to,85))
}

fn wants_home(mind:&Mind)->bool {
    if gap(mind.own.position,mind.home)<=crate::runtime::native::shop::shop_radius(mind.s.state) {return false;}
    low(mind) || shopping(mind)
}
/// A trip for items alone: when the purse is worth the walk and the lane asks for nothing just now.
fn shopping(mind:&Mind)->bool {
    let s=&mind.s;
    if !mind.foes.is_empty() || purchase(mind).is_none()
        || !items::may_recall(s.assignment.role,&s.config.item_builds,s.gold,mind.own.position,mind.home,mind.team,&mind.seen) {return false;}
    let away=|seconds:u64|!mind.busy_for(seconds,mind.brain.home_at);
    let farming=enemy_creeps(mind).next().is_some();
    if mind.hp_per_mille()<550 {return away(45);}
    away(170) && !farming || s.gold.0>=2600 && away(80)
}
/// Recall from a safe place: out of sight, unhurt, not beside a creep wave; else walk to one first.
fn go_home(mind:&mut Mind)->Option<Wish> {
    let own=mind.own.position;
    let creeps=mind.seen.iter().any(|u|u.kind==2 && u.team!=mind.team && u.team!=0 && u.hp_raw>0 && gap(u.position,own)<=f(800));
    let safe=mind.foes.is_empty() && !creeps && mind.hurt_2s==0 && mind.tower_over(own,300).is_none();
    let blocked=super::super::super::recall_control_blocked(mind.s.buffs,mind.s.entity);
    if safe && !blocked {return Some(Mind::order(PlayerInputEnum::Recall(crate::game_proto::Recall {}),Key::Recall,160));}
    if mind.immobilized {return None;}
    let to=mind.brain.retreat_to.filter(|to|gap(*to,own)>f(200)).unwrap_or_else(||mind.refuge());
    mind.brain.retreat_to=Some(to);
    Some(mind.walk(to,120))
}

// --- fighting

/// Take a fight it expects to win: the weakest hero it can get at, until the chase has gone on too long.
fn fight(mind:&mut Mind)->Option<Wish> {
    let reach=mind.range+f(if mind.ranged() {200} else {450});
    let (current,tick)=(mind.brain.quarry,mind.s.tick);
    // Two and a half seconds out of range is a chase that leads nowhere.
    if current.is_some_and(|(_,since)|!mind.busy_for(3,since)) {
        mind.brain.quarry=None;
        mind.brain.chase_after=tick+mind.s.settings.ticks(4000);
    }
    let resting=tick<mind.brain.chase_after;
    let current=mind.brain.quarry;
    let target=mind.foes.iter().filter(|foe|gap(foe.position,mind.own.position)<=reach+f(150) && !mind.guarded(mind.stand_for(foe)) && !mind.swarmed(mind.stand_for(foe)))
        .filter(|foe|!resting || mind.in_range(foe))
        .min_by_key(|foe| {
            let kept=if current.is_some_and(|(id,_)|id==foe.canonical_id) {f(300).raw()} else {0};
            (foe.hp_raw/4+gap(foe.position,mind.own.position).raw()*2-kept,foe.canonical_id)
        }).copied();
    let Some(target)=target.filter(|target|mind.attackable(target)) else {mind.brain.quarry=None;return None;};
    if mind.in_range(&target) || current.is_none_or(|(id,_)|id!=target.canonical_id) {
        // Changing prey in full run does not start the chase over.
        let since=if mind.in_range(&target) {tick} else {current.map_or(tick,|(_,since)|since)};
        mind.brain.quarry=Some((target.canonical_id,since));
    }
    mind.attack(&target,100)
}

/// A hit in passing on a hero in range, when it costs nothing: even odds and few creeps to turn on us.
fn poke(mind:&mut Mind)->Option<Wish> {
    if mind.odds<800 {return None;}
    let foe=mind.foes.iter().find(|foe|mind.in_range(foe)).copied()?;
    let creeps=mind.seen.iter().filter(|u|u.kind==2 && u.team!=mind.team && u.team!=0 && u.hp_raw>0 && gap(u.position,mind.own.position)<=f(500)).count();
    if creeps>if mind.ranged() {3} else {2} || mind.guarded(mind.own.position) {return None;}
    mind.attack(&foe,100)
}

/// A support answers whoever comes at its carry.
fn guard(mind:&mut Mind)->Option<Wish> {
    if mind.odds<800 {return None;}
    let id=support_guard_target(&mind.part,mind.team,mind.own.position,&mind.seen)?;
    let foe=mind.foes.iter().find(|foe|foe.canonical_id==id).copied()?;
    if mind.guarded(mind.stand_for(&foe)) || !mind.attackable(&foe) {return None;}
    mind.attack(&foe,100)
}

// --- the lane

fn enemy_creeps<'m>(mind:&'m Mind)->impl Iterator<Item=&'m SeenUnit> {
    let reach=mind.range+f(260);
    mind.seen.iter().filter(move|u|u.kind==2 && u.team!=mind.team && u.team!=0 && u.hp_raw>0
        && gap(u.position,mind.own.position)<=reach+u.radius+mind.own.radius)
}

/// The carry this support is with, when it is there to take the gold.
fn carry<'m>(mind:&'m Mind)->Option<&'m SeenUnit> {
    let player=mind.part.escort_player_id?;
    mind.seen.iter().find(|u|u.kind==1 && u.team==mind.team && u.owner_player_id==player && u.hp_raw>0)
}
fn leaves_the_gold(mind:&Mind)->bool {
    mind.part.role==BotRole::Support && carry(mind).is_some_and(|carry|gap(carry.position,mind.own.position)<=f(900))
}

/// A creep the next attack kills: (it, health left when the attack lands).
fn ripe(mind:&Mind)->Option<SeenUnit> {
    if leaves_the_gold(mind) {return None;}
    enemy_creeps(mind).filter(|creep| {
        let left=mind.health_at_impact(creep);
        left>-mind.damage.raw()/3 && left<=mind.hit(creep).raw()
    }).filter(|creep|{let stand=mind.stand_for(creep);!mind.exposed(stand) && !mind.swarmed(stand)})
        .min_by_key(|creep|(!mind.in_range(creep),mind.health_at_impact(creep),creep.canonical_id)).copied()
}
/// The kill that cannot wait for a spell first.
fn last_hit_now(mind:&mut Mind)->Option<Wish> {
    if mind.foe_within(700) && mind.odds<900 {return None;}
    last_hit(mind)
}
fn last_hit(mind:&mut Mind)->Option<Wish> {
    let creep=ripe(mind)?;
    if !mind.attackable(&creep) {return None;}
    mind.attack(&creep,60)
}

/// Towers and what stands behind them, once our creeps take the shots.
fn siege(mind:&mut Mind)->Option<Wish> {
    if mind.odds<700 {return None;}
    let target=mind.seen.iter().filter(|u|matches!(u.kind,4|5) && u.owner_player_id==0 && u.team!=mind.team && u.team!=0 && u.hp_raw>0
        && gap(u.position,mind.own.position)<=mind.range+u.radius+f(700))
        .filter(|u|u.kind==5 || mind.wave_at(u)>=3 && mind.tower_shots_left()>=3 || (mind.wave_at(u)>=1 && u.hp_raw<=mind.damage.raw()*4))
        .filter(|u|!mind.exposed(mind.stand_for(u)))
        .min_by_key(|u|(gap(u.position,mind.own.position).raw(),u.canonical_id)).copied()?;
    if !mind.attackable(&target) {return None;}
    mind.attack(&target,120)
}

/// No kill to be had: wear the wave down, but not a creep that is about to be one.
fn push(mind:&mut Mind)->Option<Wish> {
    if leaves_the_gold(mind) {return None;}
    let hit=mind.damage.raw();
    let soon=enemy_creeps(mind).filter(|creep|mind.in_range(creep) && creep.hp_raw<=hit*2 && mind.health_at_impact(creep)>0).count()>0;
    if soon && !mind.foes.is_empty() {return None;}
    let creep=enemy_creeps(mind).filter(|creep|{let stand=mind.stand_for(creep);!mind.exposed(stand) && !mind.swarmed(stand)})
        .min_by_key(|creep|(!mind.in_range(creep),creep.hp_raw<=hit*2,creep.hp_raw,creep.canonical_id)).copied()?;
    if !mind.attackable(&creep) {return None;}
    mind.attack(&creep,120)
}

fn escort(mind:&mut Mind)->Option<Wish> {
    let carry=*carry(mind)?;
    if gap(carry.position,mind.own.position)>f(4500) {return None;}
    // Beside and a little behind, not on top of it.
    let (along,_)=mind.lane.locate(carry.position);
    let to=if gap(mind.lane.point(along),carry.position)<=f(700) {
        let back=mind.lane.point(along-f(260));
        carry.position+(back-mind.lane.point(along))
    } else {carry.position+(mind.home-carry.position).normalized()*f(260)};
    if gap(to,mind.own.position)<=f(240) {return Some(fidget(mind));}
    let to=if mind.reachable(to) {to} else {carry.position};
    Some(mind.walk(to,110))
}

/// Where the lane is held: with our front creeps, a little behind them when there is someone to
/// face, never ahead of them into a tower; without creeps, at our foremost tower.
fn hold_the_line(mind:&mut Mind)->Option<Wish> {
    let on_lane=|lane:&Lane,u:&SeenUnit,width:i32|{let (along,off)=lane.locate(u.position);(off<=f(width)).then_some(along)};
    let front=mind.seen.iter().filter(|u|u.kind==2 && u.team==mind.team && u.hp_raw>0).filter_map(|u|on_lane(&mind.lane,u,500)).max();
    let tower=mind.seen.iter().filter(|u|matches!(u.kind,4..=6) && u.owner_player_id==0 && u.team==mind.team && u.hp_raw>0)
        .filter_map(|u|on_lane(&mind.lane,u,900)).max().unwrap_or(Fixed64::ZERO);
    let contact=mind.seen.iter().any(|u|u.hp_raw>0 && u.team!=mind.team && u.team!=0 && matches!(u.kind,1|2)
        && gap(u.position,mind.own.position)<=f(1300));
    let back=if !contact {f(0)} else if mind.ranged() {f(320)} else {f(130)};
    // Facing more than it can handle, it stays well behind them.
    let back=if !mind.foes.is_empty() && mind.odds<900 {back+f(500)} else {back};
    let mut to=front.map_or(tower-f(150),|front|(front-back).max(tower-f(150)));
    // One against two holds nothing out there: it waits under its tower.
    if mind.outmanned() {to=to.min(tower-f(150)).max(Fixed64::ZERO);}
    for guard in mind.danger.iter().filter(|guard|mind.wave_at(guard)<2) {
        if let Some(along)=on_lane(&mind.lane,guard,900) {
            let stop=along-guard.threat-f(320);
            if to>stop && stop>Fixed64::ZERO {to=stop;}
        }
    }
    let point=mind.lane.point(to);
    let distance=gap(point,mind.own.position);
    if distance<=f(if contact {170} else {260}) {return Some(fidget(mind));}
    // A long way through quiet country it strides with its guard up; near the front it only steps.
    Some(if distance>f(1500) && !contact {mind.advance(point,110)} else {mind.walk(point,110)})
}

/// Nobody stands like a post: now and then a small step, not far from where it means to be.
fn fidget(mind:&mut Mind)->Wish {
    let tick=mind.s.tick;
    if tick<mind.brain.next_fidget {return Wish::Stay;}
    let pause=mind.s.settings.ticks(700+mind.roll(1900));
    mind.brain.next_fidget=tick+pause;
    let mut side=||f(mind.brain.dice.between(-150,150) as i32);
    let to=mind.own.position+Vec2::new(side(),side());
    if gap(to,mind.own.position)<f(70) || mind.exposed(to) || !mind.reachable(to) {return Wish::Stay;}
    mind.walk(to,60)
}

// --- the jungle

/// The original jungler's choices (camps, help, siege), less the fights it would lose.
fn roam(mind:&mut Mind)->Option<Wish> {
    let own=mind.own.position;
    let active=mind.s.commands.and_then(|queue|match queue.active {Some(HeroCommand::AttackMove {pos})=>Some(pos),_=>None});
    let destination=patrol_destination(&mind.camps,own,active)?;
    let focus=role_combat_focus(&mind.part,mind.team,own,&mind.seen)
        .filter(|id|mind.odds>=800 || !mind.foes.iter().any(|foe|foe.canonical_id==*id));
    match navigable_combat_decision(&mind.part,mind.team,own,destination,&mind.seen,focus,mind.range,mind.own.radius,|point|mind.reachable(point)) {
        Decision::Attack(id)=>{
            let target=*mind.seen.iter().find(|u|u.canonical_id==id)?;
            if mind.exposed(mind.stand_for(&target)) {return Some(fidget(mind));}
            mind.attack(&target,110)
        },
        Decision::Advance(to)=>{
            let to=reachable_patrol_destination(&mind.camps,own,to,|point|mind.reachable(point))?;
            Some(mind.advance(to,110))
        },
        Decision::Escort(to)|Decision::ApproachStructure(to)|Decision::YieldBehind(to)=>{
            if gap(to,own)<=f(150) || mind.odds_at(to)<700 {return Some(fidget(mind));}
            Some(mind.walk(to,110))
        },
        Decision::Hold=>Some(fidget(mind)),
    }
}
