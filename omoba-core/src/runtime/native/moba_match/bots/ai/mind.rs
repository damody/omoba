//! What one bot makes of the situation at one think: its senses, and the few judgements the tree
//! asks about (who is near, who would win, is this ground safe).
use super::*;
use super::lane::Lane;
use super::outlet::{wire,Key,Order,Wish};

/// Heroes this near take part in a fight here.
const LOCAL:i32=1300;
/// Enemy heroes count from further off: the second one is what turns a fair fight into a lost one,
/// and he covers the difference before we have turned round.
const FOE_LOCAL:i32=1600;
/// What a tower or a creep counts for in a fight, in health.
const TOWER_WEIGHT:i64=1600;
const CREEP_WEIGHT:i64=200;
/// Nobody against us.
const UNOPPOSED:i64=1_000_000;

/// Read-only access for one think.
pub(super) struct Senses<'a> {
    pub(super) world:&'a World,
    pub(super) scene:&'a CastScene<'a>,
    pub(super) config:&'a RoleBotConfig,
    pub(super) state:&'a MobaMatch,
    pub(super) settings:&'a BotAiConfig,
    pub(super) assignment:&'a BotAssignment,
    pub(super) slot:&'a MobaHeroSlot,
    pub(super) entity:Entity,
    pub(super) hero:&'a Hero,
    pub(super) health:&'a CProperty,
    pub(super) at:Vec2,
    pub(super) inventory:&'a Inventory,
    pub(super) gold:&'a Gold,
    pub(super) attack:&'a crate::runtime::TAttack,
    pub(super) registry:Option<&'a ItemRegistry>,
    pub(super) buffs:&'a crate::runtime::ability_runtime::BuffStore,
    pub(super) commands:Option<&'a HeroCommandQueue>,
    pub(super) radius:Fixed64,
    pub(super) has_control:bool,
    pub(super) stunned:bool,
    pub(super) tick:u64,
    pub(super) regions:&'a BlockedRegions,
}

pub(super) struct Mind<'a> {
    pub(super) s:Senses<'a>,
    pub(super) brain:&'a mut Brain,
    pub(super) team:u32,
    pub(super) own:SeenUnit,
    pub(super) seen:std::borrow::Cow<'a,[SeenUnit]>,
    /// Shooting structures, theirs and ours, the ones no one can attack yet included.
    pub(super) danger:&'a [SeenUnit],
    pub(super) shelter:&'a [SeenUnit],
    losing:&'a BTreeMap<u64,i64>,
    pub(super) home:Vec2,
    pub(super) lane:Lane,
    /// The role it plays now: a jungler with no camp it beats plays its lane.
    pub(super) part:BotAssignment,
    pub(super) camps:Vec<Vec2>,
    pub(super) immobilized:bool,
    /// Living enemy heroes in sight within [`FOE_LOCAL`], nearest first.
    pub(super) foes:Vec<SeenUnit>,
    /// Strength of our side here over theirs, per mille (Lanchester: health times number).
    pub(super) odds:i64,
    pub(super) range:Fixed64,
    pub(super) damage:Fixed64,
    pub(super) interval:Fixed64,
    /// Health lost in the last second and in the last two, per mille of the maximum.
    pub(super) hurt_1s:i64,
    pub(super) hurt_2s:i64,
}

pub(super) fn gap(a:Vec2,b:Vec2)->Fixed64 {(a-b).length()}
pub(super) fn f(value:i32)->Fixed64 {Fixed64::from_i32(value)}

impl<'a> Mind<'a> {
    pub(super) fn observe(s:Senses<'a>,view:&'a TeamView,brain:&'a mut Brain)->Option<Self> {
        let (state,assignment,slot)=(s.state,s.assignment,s.slot);
        let team=state.config.teams[slot.side];
        // Its own body is felt, not seen: place and health as they are now.
        let id=disclosed_identity(s.entity);
        let own=SeenUnit {position:s.at,hp_raw:s.health.hp.raw(),max_hp_raw:s.health.mhp.raw(),
            ..*view.seen.iter().find(|u|u.canonical_id==id)?};
        let seen:std::borrow::Cow<'a,[SeenUnit]>=if assignment.role==BotRole::Jungle && !view.bosses.is_empty() {
            view.seen.iter().filter(|u|!view.bosses.contains(&u.canonical_id)).copied().collect::<Vec<_>>().into()
        } else {view.seen.as_slice().into()};
        let home=state.bot_home(assignment.lane,slot.side);
        let stats=crate::runtime::ability_runtime::UnitStats::from_refs(s.buffs,false);
        let interval=stats.final_attack_interval(s.attack.asd.v,s.entity).max(Fixed64::from_raw(1));
        let range=stats.final_attack_range(s.attack.range.v,s.entity);
        let damage=stats.normal_attack_physical(s.attack.atk_physic.v,s.entity);
        let mut part=*assignment;
        let mut camps=Vec::new();
        if assignment.role==BotRole::Jungle {
            let dps=stats.final_atk(s.attack.atk_physic.v,s.entity)/interval;
            camps=jungle_patrol_points(&state.jungle_camps,slot.side,home,|camp|beats_camp(&camp.definition,s.health.mhp*f(7)/f(10),dps));
            if camps.is_empty() && state.jungle_camps.iter().any(|camp|camp.definition.side.is_some()) {part.role=BotRole::Mid;}
        }
        let (tick,second)=(s.tick,s.settings.ticks(1000));
        brain.health.push_back((tick,own.hp_raw));
        while brain.health.front().is_some_and(|(at,_)|at+2*second<tick) {brain.health.pop_front();}
        let lost=|window:u64|{
            let mut total=0;let mut before=None;
            for (at,hp) in &brain.health {
                if *at+window>=tick {if let Some(before)=before {total+=i64::max(before-hp,0);}}
                before=Some(*hp);
            }
            total*1000/own.max_hp_raw.max(1)
        };
        let (hurt_1s,hurt_2s)=(lost(second),lost(2*second));
        let mut mind=Self {immobilized:s.buffs.is_rooted(s.entity),team,own,seen,danger:&view.danger,shelter:&view.shelter,losing:&view.losing,home,
            lane:Lane::new(&state.routes[assignment.lane][slot.side]),part,camps,foes:Vec::new(),odds:UNOPPOSED,range,damage,interval,
            hurt_1s,hurt_2s,brain,s};
        let mut foes:Vec<SeenUnit>=mind.seen.iter().filter(|u|u.kind==1 && u.team!=team && u.team!=0 && u.hp_raw>0
            && gap(u.position,own.position)<=f(FOE_LOCAL)).copied().collect();
        foes.sort_by_key(|u|(gap(u.position,own.position).raw(),u.canonical_id));
        mind.brain.facing=foes.iter().map(|foe|foe.owner_player_id).collect();
        mind.foes=foes;
        mind.odds=mind.odds_at(own.position);
        Some(mind)
    }

    /// Would our side win around `at`? 1000 is even.
    pub(super) fn odds_at(&self,at:Vec2)->i64 {
        let mut sides=[(0i64,0i64);2];
        for unit in self.seen.iter().filter(|u|u.hp_raw>0 && u.team!=0) {
            let side=usize::from(unit.team!=self.team);
            let distance=gap(unit.position,at);
            match unit.kind {
                1 if distance<=f(if side==1 {FOE_LOCAL} else {LOCAL})=>{
                    let respect=if side==1 {self.brain.fear.get(&unit.owner_player_id).copied().unwrap_or(0)} else {0};
                    sides[side].0+=unit.hp_raw/1024*(1000+respect)/1000;sides[side].1+=1;
                },
                2 if distance<=f(600)=>sides[side].0+=CREEP_WEIGHT,
                _=>{},
            }
        }
        if sides[1].1==0 {return UNOPPOSED;}
        if self.shelter.iter().any(|tower|gap(tower.position,at)<=tower.threat+tower.radius) {sides[0].0+=TOWER_WEIGHT;sides[0].1+=1;}
        if self.danger.iter().any(|tower|gap(tower.position,at)<=tower.threat+tower.radius) {sides[1].0+=TOWER_WEIGHT;sides[1].1+=1;}
        1000*sides[0].0*sides[0].1.max(1)/(sides[1].0*sides[1].1).max(1)
    }

    pub(super) fn hp_per_mille(&self)->i64 {self.own.hp_raw*1000/self.own.max_hp_raw.max(1)}
    /// Two or more of them in sight, and fewer of us (itself counted).
    pub(super) fn outmanned(&self)->bool {
        self.foes.len()>1 && self.seen.iter().filter(|u|u.kind==1 && u.team==self.team && u.hp_raw>0
            && gap(u.position,self.own.position)<=f(LOCAL)).count()<self.foes.len()
    }
    pub(super) fn nearest_foe(&self)->Option<&SeenUnit> {self.foes.first()}
    pub(super) fn foe_within(&self,distance:i32)->bool {self.nearest_foe().is_some_and(|foe|gap(foe.position,self.own.position)<=f(distance))}
    pub(super) fn ranged(&self)->bool {self.range>=f(350)}
    pub(super) fn roll(&mut self,bound:u64)->u64 {self.brain.dice.below(bound)}

    /// The shooting enemy structure that reaches `at` (with `margin` to spare).
    pub(super) fn tower_over(&self,at:Vec2,margin:i32)->Option<SeenUnit> {
        self.danger.iter().filter(|tower|gap(tower.position,at)<=tower.threat+tower.radius+self.own.radius+f(margin))
            .min_by_key(|tower|(gap(tower.position,at).raw(),tower.canonical_id)).copied()
    }
    /// Allied creeps under `tower`: they, not we, are what it shoots at.
    pub(super) fn wave_at(&self,tower:&SeenUnit)->usize {
        self.seen.iter().filter(|u|u.kind==2 && u.team==self.team && u.hp_raw>0
            && within_attack_reach(tower.position,u.position,tower.threat,tower.radius,u.radius)).count()
    }
    /// Standing at `at` would draw a tower's fire: it reaches there and no wave of ours is under it
    /// (one last creep is not a wave: it is dead before we are out).
    pub(super) fn exposed(&self,at:Vec2)->bool {self.tower_over(at,40).is_some_and(|tower|self.wave_at(&tower)<2)}
    /// Hitting a hero from `at` would: a tower turns on whoever strikes its side's hero, wave or not.
    pub(super) fn guarded(&self,at:Vec2)->bool {self.tower_over(at,40).is_some()}
    /// Enemy creeps around `at` that no creep of ours keeps busy (they strike us), in thousandths of a
    /// fresh creep: a dying one is nearly none.
    pub(super) fn loose_creeps(&self,at:Vec2)->i64 {
        let near=|own:bool|self.seen.iter().filter(|u|u.kind==2 && u.hp_raw>0 && u.team!=0 && (u.team==self.team)==own && gap(u.position,at)<=f(650))
            .map(|u|u.hp_raw*1000/u.max_hp_raw.max(1)).sum::<i64>();
        near(false)-near(true)
    }
    /// Standing at `at`, a loose wave would kill it within twelve seconds (a lane creep strikes for
    /// about 35 a second, public map data).
    pub(super) fn swarmed(&self,at:Vec2)->bool {
        let loose=self.loose_creeps(at);
        loose>=1500 && self.own.hp_raw/1024*1000<loose*35*12
    }
    /// How many shots of a lane tower it can still take.
    pub(super) fn tower_shots_left(&self)->i64 {
        let shot=omoba_template_ids::moba_map_structure_stats(self.s.state.config.map_id.as_deref().unwrap_or("")).tower_damage;
        self.own.hp_raw/(i64::from(shot.max(1))*1024*3/4).max(1)
    }

    /// The next stretch of the way to `to` that does not lead through a tower's fire: round the
    /// first such tower on the straight line.
    fn around_towers(&self,to:Vec2)->Vec2 {
        let own=self.own.position;
        let way=to-own;
        let length=way.length();
        if length<f(200) {return to;}
        let step=way.normalized();
        let blocked=self.danger.iter().filter(|tower|self.wave_at(tower)<2).filter_map(|tower| {
            let clear=tower.threat+tower.radius+self.own.radius+f(60);
            let ahead=(tower.position-own).dot(step);
            // Inside already (leaving is its own business), behind us, or past the goal.
            if gap(own,tower.position)<=clear || ahead<=Fixed64::ZERO || ahead-clear>length {return None;}
            let nearest=own+step*ahead.min(length);
            (gap(nearest,tower.position)<clear).then_some((ahead,clear,nearest,tower))
        }).min_by_key(|(ahead,_,_,tower)|(ahead.raw(),tower.canonical_id));
        let Some((_,clear,nearest,tower))=blocked else {return to;};
        let side=if gap(nearest,tower.position)>f(20) {(nearest-tower.position).normalized()} else {Vec2::new(-step.y,step.x)};
        [side,-side].into_iter().map(|side|tower.position+side*(clear+f(160)))
            .find(|corner|!self.exposed(*corner) && self.reachable(*corner)).unwrap_or(to)
    }

    /// Where it would stand to hit `target`.
    pub(super) fn stand_for(&self,target:&SeenUnit)->Vec2 {
        let reach=self.range+self.own.radius+target.radius;
        let away=self.own.position-target.position;
        if away.length()<=reach {return self.own.position;}
        target.position+away.normalized()*reach
    }
    pub(super) fn in_range(&self,target:&SeenUnit)->bool {
        self.range>Fixed64::ZERO && within_attack_reach(self.own.position,target.position,self.range,self.own.radius,target.radius)
    }
    pub(super) fn reachable(&self,to:Vec2)->bool {
        !self.immobilized && crate::runtime::native::tick::hero_command_tick::static_travel_reachable(self.own.position,to,self.s.radius,self.s.regions)
    }
    pub(super) fn attackable(&self,target:&SeenUnit)->bool {self.range>Fixed64::ZERO && (self.in_range(target) || self.reachable(target.position))}

    /// What one attack takes from a disclosed unit, by its disclosed damage bonus.
    pub(super) fn hit(&self,target:&SeenUnit)->Fixed64 {
        let bonus=self.s.scene.visibility.latest_disclosed_baseline_by_canonical.get(&target.canonical_id)
            .and_then(|bytes|decode_disclosed_components(bytes))
            .and_then(|components|crate::runtime::visibility::decode_disclosed_incoming_damage(
                components.get(&crate::runtime::DISCLOSED_INCOMING_DAMAGE_COMPONENT_SCHEMA_ID)?)).unwrap_or(Fixed64::ZERO);
        crate::runtime::ability_runtime::unit_stats::settle_damage_packet(self.damage,Fixed64::ZERO,Fixed64::ZERO,bonus)
    }
    /// Health a creep will have when an attack ordered now lands: what it has been losing goes on.
    pub(super) fn health_at_impact(&self,creep:&SeenUnit)->i64 {
        let walk=(gap(self.stand_for(creep),self.own.position)/self.s.health.msd.max(f(100))).raw();
        let ready=(self.interval-self.s.attack.asd_count).max(Fixed64::ZERO).raw();
        let flight=if self.ranged() && self.s.attack.bullet_speed>Fixed64::ZERO {(gap(creep.position,self.own.position)/self.s.attack.bullet_speed).raw()} else {0};
        // The hand's own delay and the swing: about 0.45 s.
        let wait=walk.max(ready)+flight+460;
        creep.hp_raw-self.losing.get(&creep.canonical_id).copied().unwrap_or(0)*wait/1024
    }

    /// Whether KEY was ordered less than `ms` ago: an order refused is not given again at once.
    pub(super) fn just_ordered(&self,key:Key,ms:u64)->bool {
        self.brain.outlet.sent(key).is_some_and(|at|self.s.tick<at+self.s.settings.ticks(ms))
    }
    pub(super) fn busy_for(&self,seconds:u64,since:u64)->bool {self.s.tick<since+self.s.settings.ticks(seconds*1000)}

    // --- commands

    pub(super) fn order(input:PlayerInputEnum,key:Key,reaction:u64)->Wish {Wish::Do(Order {input,key,reaction})}
    pub(super) fn attack(&self,target:&SeenUnit,reaction:u64)->Option<Wish> {
        let entity=self.s.world.entities().entity(target.canonical_id as u32);
        // Admission identity only, as the original planner.
        if !self.s.world.entities().is_alive(entity) || disclosed_identity(entity)!=target.canonical_id {return None;}
        Some(Self::order(PlayerInputEnum::AttackTarget(AttackTarget {target_id:entity.id(),queued:false}),Key::Attack(entity.id()),reaction))
    }
    /// A long way along the lane is walked down the lane, a stretch at a time, not across country.
    fn leg(&self,to:Vec2)->Vec2 {
        let ((here,off),(there,wide))=(self.lane.locate(self.own.position),self.lane.locate(to));
        let to=if off<=f(800) && (wide<=f(900) || gap(to,self.home)<=f(900)) && (there-here).max(here-there)>f(1300) {
            // An order to a point no body fits on is dropped without a word: the first stretch that fits.
            [1150,900,650,400].into_iter().map(|step|self.lane.point(here+if there>here {f(step)} else {f(-step)}))
                .find(|point|self.reachable(*point)).unwrap_or(to)
        } else {to};
        self.around_towers(to)
    }
    pub(super) fn walk(&self,to:Vec2,reaction:u64)->Wish {
        if self.immobilized {return Wish::Stay;}
        let to=self.leg(to);
        wire(to).map_or(Wish::Stay,|target|Self::order(PlayerInputEnum::MoveTo(MoveTo {target:Some(target),queued:false}),Key::Move(to),reaction))
    }
    pub(super) fn advance(&self,to:Vec2,reaction:u64)->Wish {
        if self.immobilized {return Wish::Stay;}
        let to=self.leg(to);
        wire(to).map_or(Wish::Stay,|target|Self::order(PlayerInputEnum::AttackMove(AttackMove {target:Some(target),queued:false}),Key::AttackMove(to),reaction))
    }
    pub(super) fn hold(&self)->Wish {
        Self::order(PlayerInputEnum::HoldPosition(crate::game_proto::HoldPosition {queued:false}),Key::Hold,100)
    }

    /// The way out: behind the nearest own tower that is not on the enemy's side of us, else home.
    pub(super) fn refuge(&self)->Vec2 {
        let own=self.own.position;
        let threat=self.foes.iter().fold(Vec2::ZERO,|sum,foe|sum+(foe.position-own));
        let tower=self.seen.iter().filter(|u|matches!(u.kind,4..=6) && u.owner_player_id==0 && u.team==self.team && u.hp_raw>0)
            .filter(|u|(u.position-own).dot(threat)<=Fixed64::ZERO || gap(u.position,own)<f(250))
            .min_by_key(|u| {
                let friends=self.seen.iter().filter(|ally|ally.kind==1 && ally.team==self.team && ally.hp_raw>0
                    && ally.canonical_id!=self.own.canonical_id && gap(ally.position,u.position)<=f(700)).count() as i32;
                ((gap(u.position,own)-f(700*friends)).raw(),u.canonical_id)
            });
        // Past the tower already and still pressed: keep going home.
        let Some(tower)=tower.filter(|tower|gap(tower.position,own)>f(350)) else {return self.home;};
        let behind=tower.position+(self.home-tower.position).normalized()*f(260);
        if gap(self.home,own)<=gap(tower.position,own) {return self.home;}
        if self.reachable(behind) {behind} else {self.home}
    }
}
