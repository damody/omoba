//! How much one hero does to another in one go: what trading blows and killing in one combo are
//! decided by. Its own side is exact about readiness (its cooldowns, mana and ranks are on its
//! screen); the enemy's is a guess from what everyone knows (who he is, how long ago he last hit us)
//! and never reads his cooldowns, mana, ranks or level.
use super::*;
use super::mind::{f,gap,Mind};
use super::skills::{combine,through_armour,usual_rank,Burst,Power};

impl Mind<'_> {
    fn power(&self)->Power {
        let hero=self.s.hero;
        Power {strength:hero.strength.into(),agility:hero.agility.into(),intelligence:hero.intelligence.into(),attack:self.damage.raw()/1024}
    }
    /// What it can do to `foe` from now for `window_ms`, by the skills that are up and paid for.
    pub(super) fn my_burst(&self,foe:&SeenUnit,window_ms:i64,with_ultimate:bool)->Burst {
        let hero=self.s.hero;
        let mut mana=hero.mana_pool.as_ref().map(|pool|pool.current());
        let silenced=self.s.scene.silenced(self.s.entity);
        let blow=self.hit(foe).raw()/1024;
        combine(hero.abilities.iter(),with_ultimate,self.power(),foe.max_hp_raw/1024,window_ms,self.interval.raw()*1000/1024,
            |lent|through_armour(blow+lent),|id,_| {
                let rank=hero.get_ability_level(id);
                if silenced || rank<=0 || !hero.cast_ready(id) {return 0;}
                let Some(cost)=self.s.scene.cost(self.s.entity,id,rank as u8) else {return 0;};
                if let Some(mana)=&mut mana {if *mana<cost {return 0;} *mana-=cost;}
                rank
            })
    }
    /// What `foe` could do to it: everyone's guess. His skills count as up, less so just after he
    /// has hit us with them.
    pub(super) fn his_burst(&self,foe:&SeenUnit,window_ms:i64,with_ultimate:bool)->i64 {
        let Some(slot)=self.s.state.heroes.iter().find(|slot|slot.player_id==foe.owner_player_id) else {return 0;};
        let level=self.s.hero.level;
        let share=i64::from(22+level*2);
        let power=Power {strength:share,agility:share,intelligence:share,attack:i64::from(50+level*6)};
        let burst=combine(slot.hero.abilities.iter(),with_ultimate,power,self.own.max_hp_raw/1024,window_ms,1300,
            |lent|through_armour(power.attack+lent),|_,skill|usual_rank(skill.ultimate,level));
        burst.total-burst.skills+burst.skills*self.readiness(foe.owner_player_id)/1000
    }
    /// How far `foe` strikes: his weapon and his ordinary skills, as anyone can read them up.
    pub(super) fn his_reach(&self,foe:&SeenUnit)->Fixed64 {
        let Some(slot)=self.s.state.heroes.iter().find(|slot|slot.player_id==foe.owner_player_id) else {return f(600);};
        let level=self.s.hero.level;
        let arm=omoba_template_ids::hero_by_name(&slot.hero.id).and_then(omoba_template_ids::active_hero_stats).map_or(f(150),|stats|stats.attack_range);
        let cast=slot.hero.abilities.iter().filter(|id|super::skills::skills().get(id.as_str()).is_some_and(|skill|!skill.ultimate && skill.hurts()))
            .filter_map(|id|omoba_template_ids::ability_by_name(id).and_then(omoba_template_ids::active_ability_const)?.levels.get((usual_rank(false,level).max(1)-1) as usize))
            .map(|level|level.range).max().unwrap_or(Fixed64::ZERO);
        arm.max(cast.min(f(1000)))+foe.radius+self.own.radius
    }
    /// Its skills that hurt are all gone for now. Someone without any never waits for one.
    pub(super) fn spent(&self,foe:&SeenUnit)->bool {
        let armed=self.s.hero.abilities.iter().any(|id|self.s.hero.get_ability_level(id)>0
            && super::skills::skills().get(id).is_some_and(|skill|!skill.ultimate && skill.hurts()));
        armed && self.my_burst(foe,500,false).ready==0
    }
    /// How much of his kit an enemy probably has back, per mille.
    fn readiness(&self,player:u32)->i64 {
        let Some(at)=self.brain.spent.get(&player) else {return 1000;};
        let age=((self.s.tick-at.min(&self.s.tick))*1000/u64::from(self.s.settings.ticks_per_second)) as i64;
        (250+age*750/8000).min(1000)
    }

    /// Would everything it has, ultimate included, kill `foe` now? With a tenth to spare, and what
    /// he regains meanwhile.
    pub(super) fn kills(&self,foe:&SeenUnit)->bool {
        let left=foe.hp_raw/1024+foe.max_hp_raw/1024/100;
        self.my_burst(foe,3200,true).total*9/10>=left
    }
    /// Could the enemies this near kill it in one go?
    pub(super) fn in_kill_line(&self)->bool {
        let near=self.foes.iter().filter(|foe|gap(foe.position,self.own.position)<=f(1000));
        near.map(|foe|self.his_burst(foe,2600,true)).sum::<i64>()>=self.own.hp_raw/1024
    }
    /// Could it die of a round with `foe`? He with everything; of the others about, what gets past
    /// our own comrades, who keep them as busy as he keeps us.
    pub(super) fn too_risky(&self,foe:&SeenUnit)->bool {
        let near=|u:&&SeenUnit|gap(u.position,self.own.position)<=f(1000);
        let others:Vec<_>=self.foes.iter().filter(|other|other.canonical_id!=foe.canonical_id).filter(near).collect();
        let ours=self.seen.iter().filter(|u|u.kind==1 && u.team==self.team && u.hp_raw>0 && u.canonical_id!=self.own.canonical_id).filter(near).count();
        let rest:i64=others.iter().map(|other|self.his_burst(other,2200,false)).sum();
        self.his_burst(foe,2600,true)+rest/(1+ours as i64)>=self.own.hp_raw/1024
    }
    /// Is an exchange of blows with `foe` worth it: what we take from him against what he takes
    /// from us, each as a share of the health that is left? Per mille; 1000 is even.
    pub(super) fn exchange(&self,foe:&SeenUnit)->i64 {
        let mine=self.my_burst(foe,2200,false);
        if mine.ready==0 {return 0;}
        // Neither side's ultimate: nobody spends it on a round.
        let his=self.his_burst(foe,2200,false).max(1);
        let ours=mine.total*1000/(foe.hp_raw/1024).max(1);
        let theirs=his*1000/(self.own.hp_raw/1024).max(1);
        ours*1000/theirs.max(1)
    }
}
