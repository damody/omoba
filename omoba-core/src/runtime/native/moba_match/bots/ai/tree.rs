//! The behaviour tree. Its shape is Rust: a few node kinds and one template per way of fighting; what
//! differs between heroes is data. A tree is walked from the root at every think, so a branch higher
//! up (getting out of a tower) interrupts whatever a lower one was doing; what has to outlast one
//! think (a retreat does not end the moment the enemy is a step out of reach) is a [`Node::Latch`].
use super::*;
use super::lane::Lane;
use super::mind::{f,gap,near,Mind};
use super::outlet::{Key,Wish};

pub(super) enum Node {
    /// The first child that wants something.
    Select(&'static [Node]),
    /// The child, while the test holds.
    When(fn(&Mind)->bool,&'static Node),
    /// A long action: begins with `enter`, goes on for at least `least_ms` and then while `stay`.
    Latch {name:&'static str,enter:fn(&mut Mind)->bool,stay:fn(&mut Mind)->bool,least_ms:u64,child:&'static Node},
    /// An action, by name (what the bot is doing, for traces).
    Do(&'static str,fn(&mut Mind)->Option<Wish>),
}

fn walk(node:&Node,mind:&mut Mind)->Option<Wish> {
    match node {
        Node::Select(children)=>children.iter().find_map(|child|walk(child,mind)),
        Node::When(test,child)=>{
            let lap=crate::runtime::span_probe::span("bot.when");
            let on=test(mind);
            drop(lap);
            if on {walk(child,mind)} else {None}
        },
        Node::Latch {name,enter,stay,least_ms,child}=>{
            let lap=crate::runtime::span_probe::span(name);
            let on=match mind.brain.latched.get(name).copied() {
                Some(since)=>mind.s.tick<since+mind.s.settings.ticks(*least_ms) || stay(mind),
                None=>enter(mind),
            };
            drop(lap);
            if !on {mind.brain.latched.remove(name);return None;}
            let tick=mind.s.tick;
            mind.brain.latched.entry(name).or_insert(tick);
            walk(child,mind)
        },
        Node::Do(name,act)=>{
            let lap=crate::runtime::span_probe::span(if name.is_empty() {"bot.part"} else {name});
            let wish=act(mind)?;
            drop(lap);
            // An action that only walks another part of the tree leaves that part's name.
            if !name.is_empty() {mind.brain.doing=(name,mind.odds.min(9999));}
            Some(wish)
        },
    }
}

pub(super) fn decide(mind:&mut Mind)->Wish {
    mind.brain.doing=("nothing",mind.odds.min(9999));
    walk(if mind.part.role==BotRole::Jungle {&JUNGLER} else {&LANER},mind).unwrap_or(Wish::Stay)
}

use Node::{Do,Latch,Select,When};

/// Whatever the role: hands first, then life, then the errands a quiet moment allows.
static CHORES:Node=Select(&[
    Do("cleanse",cleanse),
    When(|m|m.s.stunned,&Do("stunned",|_|Some(Wish::Stay))),
    Do("buy",buy),
    Do("to_the_shop",to_the_shop),
    Do("rest_at_home",rest_at_home),
]);
static SURVIVE:Node=Select(&[
    Latch {name:"leave_tower",enter:tower_turns_on_us,stay:under_a_tower,least_ms:900,child:&Do("leave_tower",leave_tower)},
    Latch {name:"kill",enter:sees_a_kill,stay:still_a_kill,least_ms:0,child:&Select(&[Do("kill_cast",kill_cast),Do("kill",kill)])},
    When(can_finish,&Do("finish",finish)),
    Latch {name:"retreat",enter:should_retreat,stay:still_pressed,least_ms:1300,child:&Select(&[Do("use_item",use_item),Do("leap_away",leap_away),Do("cast_to_live",cast_to_live),Do("retreat",retreat)])},
    Latch {name:"step_back",enter:swarm_turns_on_us,stay:|m|m.swarmed(m.own.position),least_ms:900,child:&Do("step_back",step_back)},
    When(wants_home,&Select(&[Do("use_item",use_item),Do("cast_to_live",cast_to_live),Do("go_home",go_home)])),
]);
static PRACTICE:Node=Select(&[Do("use_item",use_item),Do("learn",learn),Do("cast",cast),Do("walk_to_a_tree",walk_to_a_tree)]);

static HELP:Node=Latch {name:"help",enter:answers_a_call,stay:|m|m.hp_per_mille()>=450 && m.call_for_help(4600).is_some(),least_ms:0,child:&Do("help",help)};

/// Blows for blows: in while it pays, out when what paid is used up.
static TRADE:Node=Select(&[
    Latch {name:"trade",enter:worth_trading,stay:still_trading,least_ms:0,child:&Select(&[Do("trade_cast",trade_cast),Do("trade",trade)])},
    When(just_traded,&Do("back_off",back_off)),
]);

static LANER:Node=Select(&[
    // A round over, it is out of there first: spells and creeps out of reach wait.
    Do("",cleanse_and_chores),Do("",survive),When(trading,&Do("",trades)),When(just_traded,&Do("back_off",back_off)),Do("last_hit_now",last_hit_now),Do("",practice),
    When(worth_fighting,&Do("fight",fight)),Do("pursue",pursue),Do("",trades),Do("",go_and_help),
    When(|m|m.part.role==BotRole::Support,&Do("guard",guard)),
    Do("last_hit",last_hit),Do("poke",poke),Do("siege",siege),
    When(|m|m.part.role==BotRole::Support && carry(m).is_some(),&Do("escort",escort)),
    Do("push",push),Do("hold_the_line",hold_the_line),
]);
static JUNGLER:Node=Select(&[Do("",cleanse_and_chores),Do("",survive),When(trading,&Do("",trades)),When(just_traded,&Do("back_off",back_off)),Do("",practice),When(worth_fighting,&Do("fight",fight)),Do("pursue",pursue),Do("",trades),Do("",go_and_help),Do("roam",roam)]);

// A static cannot hold another by value: these three name the shared parts.
fn cleanse_and_chores(mind:&mut Mind)->Option<Wish> {walk(&CHORES,mind)}
fn survive(mind:&mut Mind)->Option<Wish> {walk(&SURVIVE,mind)}
fn practice(mind:&mut Mind)->Option<Wish> {walk(&PRACTICE,mind)}
fn trades(mind:&mut Mind)->Option<Wish> {walk(&TRADE,mind)}
fn go_and_help(mind:&mut Mind)->Option<Wish> {walk(&HELP,mind)}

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
    Some(Mind::order(PlayerInputEnum::ItemBuy(crate::game_proto::ItemBuy {item_id:affordable(mind)?}),Key::Buy,150))
}
/// What it would buy now. Nobody walks out with a full purse: when what is next on the list is too
/// dear, a part of something later on it.
fn affordable(mind:&Mind)->Option<String> {
    purchase(mind).or_else(|| {
        let role=mind.s.assignment.role;
        let build=mind.s.config.item_builds.iter().find(|build|build.role==role)?;
        (1..build.items.len()).find_map(|first| {
            let mut later=build.clone();
            later.items.rotate_left(first);
            items::choose_purchase(role,&[later],mind.s.registry?,mind.s.inventory,mind.s.gold)
        })
    })
}
/// Some seats of a base stand outside the shop's reach: a few steps to it before setting out.
fn to_the_shop(mind:&mut Mind)->Option<Wish> {
    let reach=crate::runtime::native::shop::shop_radius(mind.s.state);
    let way=mind.own.position-mind.home;
    if way.length()<=reach || way.length()>reach+f(600) || mind.s.gold.0<900 || !mind.foes.is_empty() || mind.immobilized {return None;}
    affordable(mind)?;
    let to=mind.home+way.normalized()*(reach-f(120)).max(f(0));
    Some(mind.walk(to,80))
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
    let worth=worth_fighting(mind);
    let brawl=worth && mind.foes.len()>1 && mind.ally_engaged();
    let fight=worth && mind.foe_within(900);
    // Jumping in is for a fight it means to take, and never under a tower.
    let bold=fight && mind.hp_per_mille()>=600 && !mind.foes.first().is_some_and(|foe|mind.guarded(foe.position));
    let mana=mind.s.hero.mana_pool.as_ref().map_or(1000,|pool|pool.current().raw()*1000/pool.maximum().raw().max(1));
    // What hurts is kept for an exchange or a kill; on creeps only out of plenty, with nobody about.
    let spare=!mind.foe_within(1100) && mana>=if mind.part.role==BotRole::Jungle {350} else {500};
    // From where it stands anyway, a skill at a hero in reach costs nothing but mana.
    // An ultimate that makes it stronger for a while (no damage of its own: the table has none of it)
    // is for blows about to fall, not for somebody passing by or a camp.
    let close=mind.foe_within(550) || mind.nearest_foe().is_some_and(|foe|mind.in_range(foe));
    let stance=close && (brawl || fight || mind.hp_per_mille()<450);
    let harass=!just_traded(mind) && mana>=450 && mind.odds>=700 && !mind.outmanned() && mind.foe_within(900) && !mind.guarded(mind.own.position);
    cast_where(mind,None,|policy| {
        if is_jump(policy) {return bold;}
        match super::skills::skills().get(&policy.ability) {
            Some(skill) if skill.ultimate && (skill.hurts() || skill.lends_attack())=>brawl,
            Some(skill) if skill.hurts()=>fight || spare || harass,
            None if is_ultimate(policy) && matches!(policy.intent,BotAbilityIntent::SelfEngage {..})=>stance,
            _=>true,
        }
    })
}
fn is_ultimate(policy:&BotAbilityPolicy)->bool {
    super::skills::skills().get(&policy.ability).is_some_and(|skill|skill.ultimate)
        || omoba_template_ids::ability_by_name(&policy.ability).and_then(omoba_template_ids::active_ability_const).is_some_and(|def|def.ability_type==omoba_template_ids::AbilityTypeC::Ultimate)
}
fn is_jump(policy:&BotAbilityPolicy)->bool {matches!(policy.intent,BotAbilityIntent::LeapEnemyPoint {..}|BotAbilityIntent::ApproachEnemyPoint {..})}

/// The first cast of its list that `allow` lets through, aimed at `foe` where it takes one target.
fn cast_where(mind:&mut Mind,foe:Option<u64>,allow:impl Fn(&BotAbilityPolicy)->bool)->Option<Wish> {
    // One it has just pressed does not stand in the way of the next.
    let pressed=|policy:&BotAbilityPolicy|mind.s.hero.abilities.iter().position(|id|*id==policy.ability).is_some_and(|slot|mind.just_ordered(Key::Cast(slot as u32),900));
    // Borrow a contiguous run. Clone only when exclusions split the surviving list.
    let source = mind.s.config.ability_policies.as_slice();
    let mut accepted = source.iter().enumerate().filter(|(_, p)| allow(p) && !pressed(p));
    let mut policies = std::borrow::Cow::Borrowed(&source[..0]);
    if let Some((start, _)) = accepted.next() {
        let mut end = start + 1;
        for (index, policy) in accepted {
            if index == end {
                end += 1;
            } else {
                if policies.is_empty() { policies = std::borrow::Cow::Borrowed(&source[start..end]); }
                policies.to_mut().push(policy.clone());
            }
        }
        if policies.is_empty() { policies = std::borrow::Cow::Borrowed(&source[start..end]); }
    }
    let quarry=mind.brain.quarry;
    if let Some(foe)=foe {mind.brain.quarry=Some((foe,mind.s.tick));}
    let wish=cast_with(mind,&policies,false);
    if foe.is_some() {mind.brain.quarry=quarry;}
    wish
}

// --- the kill

/// An enemy it can kill in one go, near enough to do it, not under his tower, with nobody there who
/// would kill it first.
fn kill_target(mind:&Mind)->Option<SeenUnit> {
    if mind.hp_per_mille()<150 || mind.immobilized && !mind.foes.iter().any(|foe|mind.in_range(foe)) {return None;}
    let reach=mind.range+f(if mind.ranged() {250} else {500});
    let kept=mind.brain.mark;
    mind.foes.iter().filter(|foe|gap(foe.position,mind.own.position)<=reach.max(f(650))+if kept==Some(foe.canonical_id) {f(250)} else {f(0)})
        .filter(|foe|!mind.guarded(mind.stand_for(foe)) || mind.tower_shots_left()>=4 && foe.hp_raw/1024<=mind.my_burst(foe,1500,true).total*3/5)
        .filter(|foe|!mind.cut_off(mind.stand_for(foe))).filter(|foe|mind.kills(foe)).filter(|foe| {
            // The others about get their blows in meanwhile: he has to be dead well before we are.
            let theirs:i64=mind.foes.iter().filter(|other|other.canonical_id!=foe.canonical_id && near(other.position,foe.position,f(900)))
                .map(|other|mind.his_burst(other,2200,true)).sum();
            theirs+mind.his_burst(foe,1300,true)<mind.own.hp_raw/1024 || foe.hp_raw/1024<=mind.my_burst(foe,900,true).total/2
        }).min_by_key(|foe|(kept!=Some(foe.canonical_id),foe.hp_raw,foe.canonical_id)).copied()
}
fn sees_a_kill(mind:&mut Mind)->bool {
    mind.brain.mark=None;
    let Some(foe)=kill_target(mind) else {return false;};
    mind.brain.mark=Some(foe.canonical_id);
    mind.brain.prey=Some((foe.owner_player_id,mind.s.tick));
    mind.brain.trade=None;
    true
}
fn still_a_kill(mind:&mut Mind)->bool {
    let since=mind.brain.latched.get("kill").copied().unwrap_or(0);
    let on=mind.busy_for(6,since) && kill_target(mind).is_some_and(|foe|mind.brain.mark==Some(foe.canonical_id)) || sees_it_through(mind,since);
    if !on {mind.brain.mark=None;}
    on
}
/// Once begun, all of it goes: what is still in the air has not come off his health yet, and what it
/// has left would not kill him alone. Until he is gone, or it is about to die itself.
fn sees_it_through(mind:&Mind,since:u64)->bool {
    let Some(foe)=marked(mind) else {return false;};
    let stand=mind.stand_for(&foe);
    let theirs:i64=mind.foes.iter().filter(|other|near(other.position,mind.own.position,f(900))).map(|other|mind.his_burst(other,1000,true)).sum();
    mind.busy_for(4,since) && mind.hp_per_mille()>=200 && theirs<mind.own.hp_raw/1024 && mind.my_burst(&foe,500,true).ready>0
        && gap(foe.position,mind.own.position)<=mind.range.max(f(600))+f(300) && !mind.guarded(stand) && !mind.cut_off(stand)
}
fn marked(mind:&Mind)->Option<SeenUnit> {mind.foes.iter().find(|foe|mind.brain.mark==Some(foe.canonical_id)).copied()}
/// Everything goes: ultimate, jumps, items.
fn kill_cast(mind:&mut Mind)->Option<Wish> {
    let foe=marked(mind)?;
    use_item(mind).or_else(||combo(mind,&foe,true,|_|true))
}
fn kill(mind:&mut Mind)->Option<Wish> {
    let foe=marked(mind)?;
    // A weapon that strikes further than its skills: a few steps in, and they land too.
    if let Some(reach)=mind.short_skill(&foe) {
        let away=mind.own.position-foe.position;
        let to=foe.position+away.normalized()*(reach-f(40)).max(f(60));
        if away.length()<=reach+f(300) && mind.reachable(to) && !mind.guarded(to) {return Some(mind.walk(to,80));}
    }
    if !mind.attackable(&foe) {return None;}
    mind.attack(&foe,80)
}

// --- the exchange

/// Someone to trade blows with: one it need not cross a wave or a tower to reach, when what it has
/// up takes more of him than he of us.
fn trade_target(mind:&Mind)->Option<(SeenUnit,i64)> {
    if mind.outmanned() || mind.odds<600 || mind.hp_per_mille()<400 || mind.immobilized || since_trade(mind)<2000 {return None;}
    let reach=mind.range.max(f(500))+f(350);
    mind.foes.iter().filter(|foe|gap(foe.position,mind.own.position)<=reach).filter(|foe| {
        let stand=mind.stand_for(foe);
        !mind.spent(foe) && !mind.cut_off(stand) && !mind.too_risky(foe) && !mind.guarded(stand) && !mind.swarmed(stand) && mind.loose_creeps(stand)<if mind.ranged() {2600} else {2000}
    }).map(|foe|(*foe,mind.exchange(foe))).max_by_key(|(foe,worth)|(*worth,foe.canonical_id))
}
fn worth_trading(mind:&mut Mind)->bool {
    if joint(mind) {return false;}
    let Some((foe,worth))=trade_target(mind) else {return false;};
    // A little better than even; dearer when hurt.
    if worth<if mind.hp_per_mille()>=700 {950} else {1200} {return false;}
    mind.brain.trade=Some(Trade {foe:foe.canonical_id,since:mind.s.tick,own_hp:mind.own.hp_raw,foe_hp:foe.hp_raw});
    true
}
fn still_trading(mind:&mut Mind)->bool {
    let on=mind.brain.trade.is_some_and(|trade| {
        let Some(foe)=mind.foes.iter().find(|foe|foe.canonical_id==trade.foe).copied() else {return false;};
        let lost=(trade.own_hp-mind.own.hp_raw)*1000/mind.own.max_hp_raw.max(1);
        let taken=(trade.foe_hp-foe.hp_raw)*1000/foe.max_hp_raw.max(1);
        let up=mind.my_burst(&foe,500,false).ready>0;
        // Out with the last skill, whose hit is still on its way, and at once when it goes badly.
        up && !joint(mind) && mind.s.tick<trade.since+mind.s.settings.ticks(3200) && lost<=taken+120 && !mind.outmanned() && !mind.guarded(mind.stand_for(&foe)) && !mind.too_risky(&foe)
    });
    if !on {mind.brain.trade=None;mind.brain.traded=Some(mind.s.tick);}
    on
}
/// A round once begun is seen through: no creep and no other errand in the middle of it.
fn trading(mind:&Mind)->bool {mind.brain.trade.is_some()}
fn trading_with(mind:&Mind)->Option<SeenUnit> {
    let trade=mind.brain.trade?;
    mind.foes.iter().find(|foe|foe.canonical_id==trade.foe).copied()
}
/// Everything but the ultimate and the jumps.
fn trade_cast(mind:&mut Mind)->Option<Wish> {
    let foe=trading_with(mind)?;
    combo(mind,&foe,false,|policy|!is_jump(policy) && !is_ultimate(policy))
}
/// What holds him first, so that the rest lands. For a kill all of it goes; in an exchange the next
/// hold waits until the first is over.
fn combo(mind:&mut Mind,foe:&SeenUnit,all:bool,allow:impl Fn(&BotAbilityPolicy)->bool)->Option<Wish> {
    let holds=|policy:&BotAbilityPolicy|super::skills::skills().get(&policy.ability).is_some_and(|skill|skill.holds());
    let held=mind.s.scene.held(mind.team,foe.canonical_id);
    if held && !all {return cast_where(mind,Some(foe.canonical_id),|policy|allow(policy) && !holds(policy));}
    cast_where(mind,Some(foe.canonical_id),|policy|!held && allow(policy) && holds(policy))
        .or_else(||cast_where(mind,Some(foe.canonical_id),|policy|allow(policy)))
}
/// A jump gets it out as well as in: homeward, over the ground they would have to run.
fn leap_away(mind:&mut Mind)->Option<Wish> {
    if mind.immobilized || !mind.foe_within(750) || mind.hp_per_mille()>=600 && !mind.in_kill_line() {return None;}
    let s=&mind.s;
    if s.scene.silenced(s.entity) {return None;}
    let home=mind.refuge()-mind.own.position;
    if home.length()<f(400) {return None;}
    let (slot,to)=s.config.ability_policies.iter().filter(|policy|is_jump(policy)).find_map(|policy| {
        let slot=s.hero.abilities.iter().position(|id|*id==policy.ability).filter(|slot|*slot<crate::runtime::HERO_ABILITY_SLOTS)?;
        let rank=s.hero.get_ability_level(&policy.ability);
        if rank<=0 || !s.hero.can_use_ability(&policy.ability) || !s.hero.cast_ready(&policy.ability) || mind.just_ordered(Key::Cast(slot as u32),900) {return None;}
        if let Some(pool)=&s.hero.mana_pool {if pool.current()<s.scene.cost(s.entity,&policy.ability,rank as u8)? {return None;}}
        let def=omoba_template_ids::ability_by_name(&policy.ability).and_then(omoba_template_ids::active_ability_const)?;
        let key=match &policy.intent {BotAbilityIntent::LeapEnemyPoint {reach_key,..}=>Some(reach_key),BotAbilityIntent::ApproachEnemyPoint {reach_key,..}=>reach_key.as_ref(),_=>None};
        let at=rank as usize-1;
        let reach=match key {
            Some(key)=>*def.extras.iter().find(|(name,_)|name==key)?.1.get(at)?,
            None=>def.levels.get(at)?.range,
        };
        let to=mind.own.position+home.normalized()*(reach-f(20)).min(home.length());
        (reach>=f(250) && mind.reachable(to)).then_some((slot as u32,to))
    })?;
    let target_pos=Some(crate::runtime::Vec2I {x:to.x.raw() as i32,y:to.y.raw() as i32});
    Some(Mind::order(PlayerInputEnum::CastAbility(crate::game_proto::CastAbility {ability_index:slot,target_entity:None,target_pos,..Default::default()}),Key::Cast(slot),120))
}
fn trade(mind:&mut Mind)->Option<Wish> {
    let foe=trading_with(mind)?;
    if !mind.attackable(&foe) {return None;}
    mind.attack(&foe,80)
}
/// The exchange is over and he is still close: out of his reach until something is up again.
fn just_traded(mind:&Mind)->bool {
    keeps_off(mind).is_some_and(|(foe,reach)|gap(foe.position,mind.own.position)<=reach+f(120))
}
/// After a round, whom it stays out of reach of, and how far that is: at once and whatever is up,
/// then until something is worth a new round. Not while its side is in a fight it takes.
fn keeps_off(mind:&Mind)->Option<(SeenUnit,Fixed64)> {
    let since=since_trade(mind);
    if since>=9000 || joint(mind) {return None;}
    let foe=*mind.nearest_foe()?;
    (since<2000 || mind.spent(&foe) || since<4000 && mind.exchange(&foe)<950).then(||(foe,mind.his_reach(&foe)))
}
/// Standing at `at` would put it back where it has just come out of.
fn back_in(mind:&Mind,at:Vec2)->bool {
    keeps_off(mind).is_some_and(|(foe,reach)|gap(foe.position,at)<=reach)
}
/// Milliseconds since its last exchange ended.
fn since_trade(mind:&Mind)->u64 {
    mind.brain.traded.map_or(u64::MAX,|at|(mind.s.tick-at.min(mind.s.tick))*1000/u64::from(mind.s.settings.ticks_per_second))
}
fn back_off(mind:&mut Mind)->Option<Wish> {
    if since_trade(mind)>=2500 && ripe(mind).is_some_and(|creep|mind.in_range(&creep)) {return None;}
    if mind.boxed_in() {return stand_and_fight(mind);}
    // Away from him first, and home only as far as that leads away from him.
    let foe=mind.nearest_foe()?.position;
    let own=mind.own.position;
    let away=(own-foe).normalized();
    let (along,off)=mind.lane.locate(own);
    let back=if off<=f(800) {mind.lane.point(along-f(800))} else {mind.refuge()};
    let home=(back-own).normalized();
    if home.dot(away)>=Fixed64::from_raw(512) {return Some(mind.walk(back,85));}
    let to=own+(away+home).normalized()*f(600);
    let to=if (to-own).dot(away)>Fixed64::ZERO && mind.reachable(to) {to} else {own+away*f(500)};
    Some(mind.walk(if mind.reachable(to) && !mind.guarded(to) {to} else {back},85))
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
/// No way out: hit back at the nearest it can reach.
fn stand_and_fight(mind:&mut Mind)->Option<Wish> {
    mind.foes.iter().find(|foe|mind.in_range(foe)).copied().and_then(|foe|mind.attack(&foe,100))
}
fn leave_tower(mind:&mut Mind)->Option<Wish> {
    if mind.boxed_in() {return stand_and_fight(mind);}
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
    if mind.boxed_in() {return stand_and_fight(mind);}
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
    // One more round from them and it is dead, and not they: gone before it comes.
    let doomed=mind.in_kill_line() && mind.hp_per_mille()<650;
    let leave=doomed || (caught && mind.odds<if outmanned {950} else if mind.foes.len()==1 {400} else {600}) || low(mind) || (mind.hurt_1s>=220 && mind.odds<1400) || (mind.hurt_2s>=300 && mind.odds<1000);
    if leave {mind.brain.retreat_to=None;}
    leave
}
fn still_pressed(mind:&mut Mind)->bool {
    // Out of its sight they still come on: the way out is walked to its end.
    if mind.foes.is_empty() {return mind.lurking()>0 && mind.odds<900;}
    // One against one it only gives ground until he lets it be.
    mind.odds<if mind.foes.len()==1 && !mind.outmanned() {600} else {900} || low(mind) || mind.in_kill_line() && mind.foe_within(1100)
}
fn retreat(mind:&mut Mind)->Option<Wish> {
    let keep=mind.brain.retreat_to.filter(|to|gap(*to,mind.own.position)>f(200));
    let to=keep.unwrap_or_else(||mind.refuge());
    mind.brain.retreat_to=Some(to);
    mind.brain.quarry=None;
    // Nowhere further to run: fight back.
    if near(to,mind.own.position,f(200)) || mind.immobilized || mind.boxed_in() {return stand_and_fight(mind);}
    Some(mind.walk(to,85))
}

fn wants_home(mind:&Mind)->bool {
    let away=gap(mind.own.position,mind.home);
    // To the shop's reach for items, all the way to the fountain's for health.
    away>f(omoba_template_ids::MOBA_BASE_RECOVERY_RADIUS as i32) && low(mind)
        || away>crate::runtime::native::shop::shop_radius(mind.s.state) && shopping(mind)
}
/// A trip for items alone: when the purse is worth the walk and the lane asks for nothing just now.
fn shopping(mind:&Mind)->bool {
    let s=&mind.s;
    if !mind.foes.is_empty() || purchase(mind).is_none()
        || !items::may_recall(s.assignment.role,&s.config.item_builds,s.gold,mind.own.position,mind.home,mind.team,&mind.seen) {return false;}
    let away=|seconds:u64|!mind.busy_for(seconds,mind.brain.home_at);
    let farming=enemy_creeps(mind).next().is_some();
    // The way there and back is well over a minute off the lane.
    if mind.hp_per_mille()<550 {return away(100);}
    away(270) && !farming || s.gold.0>=3000 && away(200)
}
/// Recall from a safe place: out of sight, unhurt, not beside a creep wave; else walk to one first.
fn go_home(mind:&mut Mind)->Option<Wish> {
    let own=mind.own.position;
    let creeps=mind.seen.iter().any(|u|u.kind==2 && u.team!=mind.team && u.team!=0 && u.hp_raw>0 && near(u.position,own,f(800)));
    let safe=mind.foes.is_empty() && mind.lurking()==0 && !creeps && mind.hurt_2s==0 && mind.tower_over(own,300).is_none();
    let blocked=super::super::super::recall_control_blocked(mind.s.buffs,mind.s.entity);
    // Behind our tower, or off the lane: nobody recalls in the middle of it.
    let (along,off)=mind.lane.locate(own);
    let safe=safe && (off>f(1200) || along<=mind.front_tower()+f(150));
    if safe && !blocked {return Some(Mind::order(PlayerInputEnum::Recall(crate::game_proto::Recall {}),Key::Recall,160));}
    if mind.immobilized {return None;}
    let to=mind.brain.retreat_to.filter(|to|gap(*to,own)>f(200)).unwrap_or_else(||mind.refuge());
    mind.brain.retreat_to=Some(to);
    Some(mind.walk(to,120))
}

// --- fighting

/// Fewer than them, it wants a clear edge, not a coin's toss.
fn worth_fighting(mind:&Mind)->bool {
    // A comrade already in it is not left alone in an even one. Alone against one it does not stand
    // and swing for ever on equal terms: that is what trading and killing are for.
    let alone=!mind.hero_candidates().iter().any(|u|u.kind==1 && u.team==mind.team && u.hp_raw>0 && u.canonical_id!=mind.own.canonical_id && near(u.position,mind.own.position,f(900)));
    mind.odds>=if mind.outmanned() {1600} else if mind.ally_engaged() {850} else if alone {1900} else {1100}
}

/// One of ours is at it beside us and the odds are good: no round of blows and out again, as against
/// one alone. It stays in while that lasts, be there one of them or more.
fn joint(mind:&Mind)->bool {mind.ally_engaged() && worth_fighting(mind)}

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
    let focus=mind.focus();
    let current=mind.brain.quarry;
    let target=mind.foes.iter().filter(|foe|gap(foe.position,mind.own.position)<=reach+f(150) && !mind.cut_off(mind.stand_for(foe)) && !mind.guarded(mind.stand_for(foe)) && !mind.swarmed(mind.stand_for(foe)))
        .filter(|foe|!resting || mind.in_range(foe))
        .min_by_key(|foe| {
            let kept=if current.is_some_and(|(id,_)|id==foe.canonical_id) {f(300).raw()} else {0};
            let called=if focus==Some(foe.canonical_id) {f(600).raw()} else {0};
            (foe.hp_raw/4+gap(foe.position,mind.own.position).raw()*2-kept-called,foe.canonical_id)
        }).copied();
    let Some(target)=target.filter(|target|mind.attackable(target)) else {mind.brain.quarry=None;return None;};
    if mind.in_range(&target) || current.is_none_or(|(id,_)|id!=target.canonical_id) {
        // Changing prey in full run does not start the chase over.
        let since=if mind.in_range(&target) {tick} else {current.map_or(tick,|(_,since)|since)};
        mind.brain.quarry=Some((target.canonical_id,since));
    }
    mind.brain.prey=Some((target.owner_player_id,tick));
    mind.attack(&target,100)
}

/// A fight near by that it can turn: it leaves the creeps and goes.
fn answers_a_call(mind:&mut Mind)->bool {
    if mind.hp_per_mille()<550 || !mind.foes.is_empty() && mind.odds<1100 {return false;}
    let reach=match mind.part.role {BotRole::Support|BotRole::Jungle=>4200,BotRole::Mid=>3400,_=>2600};
    mind.call_for_help(reach).is_some()
}
fn help(mind:&mut Mind)->Option<Wish> {
    let to=mind.call_for_help(4600)?;
    Some(mind.walk(to,120))
}

/// The hero it was beating stepped out of sight: a few paces after him, never an attack order (there
/// is nobody to see), never into a tower or a crowd.
fn pursue(mind:&mut Mind)->Option<Wish> {
    let (player,at)=mind.brain.prey?;
    if !mind.busy_for(3,at) || mind.hp_per_mille()<400 || mind.odds<1400 || mind.outmanned() {return None;}
    let gone=mind.gone.iter().find(|gone|gone.unit.owner_player_id==player && gone.age_ms<=1800)?;
    let to=gone.guess;
    if gap(to,mind.own.position)>f(900) || gap(to,mind.own.position)<f(120) || mind.guarded(to) || mind.cut_off(to) || !mind.reachable(to) {return None;}
    Some(mind.walk(to,90))
}

/// A hit in passing on a hero in range, when it costs nothing: even odds and few creeps to turn on us.
fn poke(mind:&mut Mind)->Option<Wish> {
    // Blows alone buy little while its skills are gone and his may not be.
    if back_in(mind,mind.own.position) || mind.nearest_foe().is_some_and(|foe|mind.spent(foe) && mind.exchange(foe)<1300) {return None;}
    if mind.odds<800 || mind.nearest_foe().is_some_and(|foe|mind.exchange(foe)<700 && mind.odds<1400) {return None;}
    let focus=mind.focus();
    let foe=mind.foes.iter().filter(|foe|mind.in_range(foe)).min_by_key(|foe|(focus!=Some(foe.canonical_id),gap(foe.position,mind.own.position).raw(),foe.canonical_id)).copied()?;
    let creeps=mind.seen.iter().filter(|u|u.kind==2 && u.team!=mind.team && u.team!=0 && u.hp_raw>0 && near(u.position,mind.own.position,f(500))).count();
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
    mind.hero_candidates().iter().find(|u|u.kind==1 && u.team==mind.team && u.owner_player_id==player && u.hp_raw>0)
}
fn leaves_the_gold(mind:&Mind)->bool {
    mind.part.role==BotRole::Support && carry(mind).is_some_and(|carry|near(carry.position,mind.own.position,f(900)))
}

/// A creep the next attack kills: (it, health left when the attack lands).
fn ripe(mind:&Mind)->Option<SeenUnit> {
    if leaves_the_gold(mind) {return None;}
    enemy_creeps(mind).filter(|creep| {
        let left=mind.health_at_impact(creep);
        left>-mind.damage.raw()/3 && left<=mind.hit(creep).raw()
    }).filter(|creep|{let stand=mind.stand_for(creep);!mind.exposed(stand) && !mind.swarmed(stand) && (mind.in_range(creep) || !back_in(mind,stand))})
        .min_by_key(|creep|(!mind.in_range(creep),mind.health_at_impact(creep),creep.canonical_id)).copied()
}
/// The kill that cannot wait for a spell first.
fn last_hit_now(mind:&mut Mind)->Option<Wish> {
    if mind.foe_within(700) && mind.odds<900 {
        // Not a step towards him for it, but what is in reach is taken.
        return ripe(mind).filter(|creep|mind.odds>=400 && mind.in_range(creep)).and_then(|_|last_hit(mind));
    }
    last_hit(mind)
}
fn last_hit(mind:&mut Mind)->Option<Wish> {
    let creep=ripe(mind)?;
    if !mind.attackable(&creep) {return None;}
    mind.attack(&creep,60)
}

/// Towers and what stands behind them, once our creeps take the shots.
fn siege(mind:&mut Mind)->Option<Wish> {
    if mind.odds<700 || mind.too_far(mind.own.position) {return None;}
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
    if mind.too_far(mind.own.position) {return None;}
    let hit=mind.damage.raw();
    let soon=enemy_creeps(mind).filter(|creep|mind.in_range(creep) && creep.hp_raw<=hit*2 && mind.health_at_impact(creep)>0).count()>0;
    if soon && !mind.foes.is_empty() {return None;}
    let creep=enemy_creeps(mind).filter(|creep|{let stand=mind.stand_for(creep);!mind.exposed(stand) && !mind.swarmed(stand) && !back_in(mind,stand)})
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
    if near(to,mind.own.position,f(240)) {return Some(fidget(mind));}
    let to=if mind.reachable(to) {to} else {carry.position};
    Some(mind.walk(to,110))
}

/// Where the lane is held: with our front creeps, a little behind them when there is someone to
/// face, never ahead of them into a tower; without creeps, at our foremost tower.
fn hold_the_line(mind:&mut Mind)->Option<Wish> {
    let on_lane=|lane:&Lane<'_>,u:&SeenUnit,width:i32|{let (along,off)=lane.locate(u.position);(off<=f(width)).then_some(along)};
    let front=mind.front();
    let tower=mind.seen.iter().filter(|u|matches!(u.kind,4..=6) && u.owner_player_id==0 && u.team==mind.team && u.hp_raw>0)
        .filter_map(|u|on_lane(&mind.lane,u,900)).max().unwrap_or(Fixed64::ZERO);
    let contact=mind.seen.iter().any(|u|u.hp_raw>0 && u.team!=mind.team && u.team!=0 && matches!(u.kind,1|2)
        && near(u.position,mind.own.position,f(1300)));
    let back=if !contact {f(0)} else if mind.ranged() {f(320)} else {f(130)};
    // Facing more than it can handle, it stays well behind them.
    let back=if !mind.foes.is_empty() && mind.odds<if mind.foes.len()==1 {650} else {900} {back+f(500)} else {back};
    // Someone who should be in this lane is not: he may be on his way round.
    let back=back+f(match mind.missing_here() {0=>0,1=>350,_=>700});
    // Between waves it does not run back to its tower for the next one: with nothing after it, it
    // keeps the ground it has, up to the middle.
    let quiet=mind.hp_per_mille()>=500 && mind.odds>=900 && mind.missing_here()==0 && mind.lurking()==0 && mind.loose_creeps(mind.own.position)<900;
    let ground=mind.lane.locate(mind.own.position).0.min(mind.lane.length()/f(2)+f(150));
    let base=if quiet {ground.max(tower-f(150))} else {tower-f(150)};
    let mut to=front.map_or(base,|front|(front-back).max(base));
    if let Some(limit)=mind.tether() {to=to.min(limit);}
    // One against two holds nothing out there: it waits under its tower.
    if mind.outmanned() {to=to.min(tower-f(150)).max(Fixed64::ZERO);}
    for guard in mind.danger.iter().filter(|guard|mind.wave_at(guard)<2) {
        if let Some(along)=on_lane(&mind.lane,guard,900) {
            let stop=along-guard.threat-f(320);
            if to>stop && stop>Fixed64::ZERO {to=stop;}
        }
    }
    // With its skills gone it waits for them out of his reach, near enough for the creeps to count.
    if let Some((foe,reach))=keeps_off(mind) {
        let (along,off)=mind.lane.locate(foe.position);
        if off<=reach {to=to.min(along-reach-f(80)).max(Fixed64::ZERO);}
    }
    let point=mind.lane.point(to);
    let distance=gap(point,mind.own.position);
    if distance<=f(if back_in(mind,mind.own.position) {60} else if contact {170} else {260}) {return Some(fidget(mind));}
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
            let target=mind.seen[mind.seen.binary_search_by_key(&id, |u| u.canonical_id).ok()?];
            if mind.exposed(mind.stand_for(&target)) {return Some(fidget(mind));}
            mind.attack(&target,110)
        },
        Decision::Advance(to)=>{
            let to=reachable_patrol_destination(&mind.camps,own,to,|point|mind.reachable(point))?;
            Some(mind.advance(to,110))
        },
        Decision::Escort(to)|Decision::ApproachStructure(to)|Decision::YieldBehind(to)=>{
            if near(to,own,f(150)) || mind.odds_at(to)<700 {return Some(fidget(mind));}
            Some(mind.walk(to,110))
        },
        Decision::Hold=>Some(fidget(mind)),
    }
}
