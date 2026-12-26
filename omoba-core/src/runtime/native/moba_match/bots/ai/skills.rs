//! What every hero's abilities take from one enemy hero, read off their documents, and the sum of a
//! kit over a few seconds. No bot's judgement is in here (burst.rs).
use super::*;
use std::sync::OnceLock;

/// One ability by rank: scripts/bot_ai/skill_table.lua reads it off the hero's own document.
pub(super) struct Skill {
    pub(super) ultimate:bool,
    stun_ms:Vec<i64>,
    root_ms:Vec<i64>,
    /// Attack damage it lends its caster.
    attack:Vec<i64>,
    /// Flat, then per mille of strength, agility, intelligence, attack damage and the target's
    /// maximum health; an average hero's resistances are off already.
    damage:Vec<[i64;6]>,
}

fn parse(text:&str)->BTreeMap<String,Skill> {
    let numbers=|cell:&str|cell.split(',').filter_map(|v|v.parse().ok()).collect::<Vec<i64>>();
    text.lines().filter(|line|!line.starts_with('#') && !line.is_empty()).filter_map(|line| {
        let mut cells=line.split('\t');
        let (id,ultimate)=(cells.next()?.to_owned(),cells.next()?=="1");
        let (stun_ms,root_ms,attack)=(numbers(cells.next()?),numbers(cells.next()?),numbers(cells.next()?));
        let damage=cells.next()?.split(';').map(|row|numbers(row).try_into().ok()).collect::<Option<Vec<[i64;6]>>>()?;
        Some((id,Skill {ultimate,stun_ms,root_ms,attack,damage}))
    }).collect()
}
pub(super) fn skills()->&'static BTreeMap<String,Skill> {
    static TABLE:OnceLock<BTreeMap<String,Skill>>=OnceLock::new();
    TABLE.get_or_init(||parse(include_str!("skills.tsv")))
}

/// What the ratios of a skill work on.
#[derive(Clone,Copy)]
pub(super) struct Power { pub(super) strength:i64, pub(super) agility:i64, pub(super) intelligence:i64, pub(super) attack:i64 }

fn at_rank<T:Copy>(rows:&[T],rank:i32)->Option<T> {rows.get((rank.max(1) as usize-1).min(rows.len().checked_sub(1)?)).copied()}

impl Skill {
    /// Health it takes at `rank` from a target of `target_max` health.
    pub(super) fn hits_for(&self,rank:i32,power:Power,target_max:i64)->i64 {
        let Some(row)=at_rank(&self.damage,rank) else {return 0;};
        // The table takes every part of a skill as landing; no single one is trusted for more than this.
        (row[0]+(row[1]*power.strength+row[2]*power.agility+row[3]*power.intelligence+row[4]*power.attack+row[5]*target_max)/1000).clamp(0,1500)
    }
    fn holds_ms(&self,rank:i32)->i64 {at_rank(&self.stun_ms,rank).unwrap_or(0).max(at_rank(&self.root_ms,rank).unwrap_or(0)/2)}
    /// It keeps its target where it is.
    pub(super) fn holds(&self)->bool {self.stun_ms.iter().chain(&self.root_ms).any(|ms|*ms>=500)}
    pub(super) fn hurts(&self)->bool {self.damage.iter().any(|row|row.iter().any(|v|*v>0))}
    pub(super) fn lends_attack(&self)->bool {self.attack.iter().any(|v|*v>0)}
}

/// What a hero deals in a window: health, and how much of it is its skills'.
#[derive(Clone,Copy,Default)]
pub(super) struct Burst { pub(super) total:i64, pub(super) skills:i64, pub(super) ready:usize,
    /// One of them keeps the target where it is.
    pub(super) holds:bool }

/// The ranks of a kit nobody disclosed, by the level everyone about has: one point a level, the
/// ultimate at 6, 11 and 16.
pub(super) fn usual_rank(ultimate:bool,level:i32)->i32 {if ultimate {(level-1)/5} else {((level+2)/3).min(4)}}

/// Skills of `hero` ready now, in `rank(id, skill)`, and blows for `window_ms`.
pub(super) fn combine<'k>(kit:impl Iterator<Item=&'k String>,with_ultimate:bool,power:Power,target_max:i64,window_ms:i64,interval_ms:i64,
    blow:impl Fn(i64)->i64,mut rank:impl FnMut(&str,&Skill)->i32)->Burst {
    let mut out=Burst::default();
    let (mut held,mut lent)=(0,0);
    for id in kit {
        let Some(skill)=skills().get(id) else {continue;};
        if skill.ultimate && !with_ultimate {continue;}
        let rank=rank(id,skill);
        if rank<=0 {continue;}
        let damage=skill.hits_for(rank,power,target_max);
        out.skills+=damage;
        if damage>0 {out.ready+=1;}
        held=held.max(skill.holds_ms(rank));
        lent=lent.max(at_rank(&skill.attack,rank).unwrap_or(0));
    }
    // Each cast takes the hands off the weapon for a third of a second; a held target stands still.
    out.holds=held>=500;
    let swinging=(window_ms+held.min(1500)-350*out.ready as i64).max(0);
    out.total=out.skills+(1+swinging/interval_ms.max(300))*blow(lent);
    out
}

/// A physical blow after an average hero's armour.
pub(super) fn through_armour(attack:i64)->i64 {attack*4/5}

/// For tools that measure a match, with everything the authority knows: could `attacker`, from what
/// is really ready, kill `victim` in one go? No bot asks this.
pub fn real_kill_line(world:&World,attacker:Entity,victim:Entity)->bool {
    let heroes=world.read_storage::<Hero>();let properties=world.read_storage::<CProperty>();let attacks=world.read_storage::<crate::runtime::TAttack>();
    let (Some(hero),Some(health),Some(attack))=(heroes.get(attacker),properties.get(victim),attacks.get(attacker)) else {return false;};
    let whole=|v:Fixed64|v.raw()/1024;
    let power=Power {strength:hero.strength.into(),agility:hero.agility.into(),intelligence:hero.intelligence.into(),attack:whole(attack.atk_physic.v)};
    let burst=combine(hero.abilities.iter(),true,power,whole(health.mhp),3200,(attack.asd.v.raw()*1000/1024).max(300),
        |lent|through_armour(power.attack+lent),|id,_|if hero.cast_ready(id) {hero.get_ability_level(id)} else {0});
    burst.total*9/10>=whole(health.hp)
}

/// For the same tools: what of its kit takes health, and whether it could be cast now.
pub struct RealSkill { pub id:String, pub ultimate:bool, pub ready:bool, pub range:Fixed64 }
pub fn real_skills(world:&World,entity:Entity)->Vec<RealSkill> {
    let heroes=world.read_storage::<Hero>();
    let Some(hero)=heroes.get(entity) else {return Vec::new();};
    hero.abilities.iter().filter_map(|id| {
        let (skill,rank)=(skills().get(id)?,hero.get_ability_level(id));
        if !skill.hurts() || rank<=0 {return None;}
        let level=omoba_template_ids::ability_by_name(id).and_then(omoba_template_ids::active_ability_const)?.levels.get(rank as usize-1)?;
        let paid=hero.mana_pool.as_ref().is_none_or(|pool|pool.current()>=level.mana_cost);
        Some(RealSkill {id:id.clone(),ultimate:skill.ultimate,ready:hero.cast_ready(id) && paid,range:level.range})
    }).collect()
}
