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

/// An enemy hero out of sight: where he may be, and how much he still counts.
pub(super) struct Gone {
    pub(super) unit:SeenUnit,
    /// Where he was last seen going, a second and a half on at most.
    pub(super) guess:Vec2,
    pub(super) age_ms:u64,
    /// Full for three seconds, nothing after ten, per mille.
    pub(super) weight:i64,
}
impl Gone {
    /// How far from the guess he may be by now and still matter.
    fn reach(&self)->Fixed64 {f(FOE_LOCAL+(self.age_ms.min(5000)*150/1000) as i32)}
}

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
    losing:&'a [(u64,i64)],
    fronts:&'a LaneFronts,
    pub(super) home:Vec2,
    pub(super) lane:Lane<'a>,
    heroes:&'a [SeenUnit],
    /// The role it plays now: a jungler with no camp it beats plays its lane.
    pub(super) part:BotAssignment,
    pub(super) camps:Vec<Vec2>,
    pub(super) immobilized:bool,
    /// Ordered to walk and not getting anywhere.
    stuck:bool,
    /// Living enemy heroes in sight within [`FOE_LOCAL`], nearest first.
    pub(super) foes:Vec<SeenUnit>,
    /// Living enemy heroes the team has seen before and does not see now.
    pub(super) gone:Vec<Gone>,
    /// The team's fights.
    skirmishes:&'a [Skirmish],
    wounded:&'a BTreeMap<u64,u64>,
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
/// `gap(a,b)<=reach`, most of them settled by one axis alone.
pub(super) fn near(a:Vec2,b:Vec2,reach:Fixed64)->bool {
    // The rounding of `length` never takes this much off an axis that is this far out.
    let beyond=reach+Fixed64::from_raw(64);
    let (x,y)=((a.x-b.x).raw(),(a.y-b.y).raw());
    x<=beyond.raw() && -x<=beyond.raw() && y<=beyond.raw() && -y<=beyond.raw() && gap(a,b)<=reach
}
pub(super) fn f(value:i32)->Fixed64 {Fixed64::from_i32(value)}

impl<'a> Mind<'a> {
    /// How far along its lane the foremost own creep stands.
    pub(super) fn front(&self)->Option<Fixed64> {
        let find=||self.seen.iter().filter(|u|u.kind==2 && u.team==self.team && u.hp_raw>0)
            .filter_map(|u|self.lane.within(u.position,f(500))).max();
        self.fronts.get(self.part.lane).map_or_else(find,|front|*front.get_or_init(find))
    }
    pub(super) fn hero_candidates(&self) -> &[SeenUnit] {
        match &self.seen {
            std::borrow::Cow::Borrowed(_) => self.heroes,
            std::borrow::Cow::Owned(filtered) => filtered.as_slice(),
        }
    }
    pub(super) fn observe(s:Senses<'a>,view:&'a TeamView,brain:&'a mut Brain)->Option<Self> {
        let (state,assignment,slot)=(s.state,s.assignment,s.slot);
        let team=state.config.teams[slot.side];
        // Its own body is felt, not seen: place and health as they are now.
        let id=disclosed_identity(s.entity);
        let own=SeenUnit {position:s.at,hp_raw:s.health.hp.raw(),max_hp_raw:s.health.mhp.raw(),
            ..view.seen[view.seen.binary_search_by_key(&id, |u| u.canonical_id).ok()?]};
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
        let s_ticks=s.settings.ticks(4000);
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
        let gone=view.known.values().filter(|last|Some(last.at)!=view.at).map(|last| {
            let age_ms=tick.saturating_sub(last.at)*1000/u64::from(s.settings.ticks_per_second);
            let on=Fixed64::from_i32(age_ms.min(1500) as i32)/f(1000);
            Gone {unit:last.unit,guess:last.unit.position+last.step*on,age_ms,weight:(1000-(age_ms as i64-3000)/7).clamp(0,1000)}
        }).collect();
        let walking=matches!(s.commands.and_then(|queue|queue.active),Some(HeroCommand::MoveTo {..}|HeroCommand::AttackMove {..}));
        brain.still=brain.still.filter(|(at,_)|walking && gap(*at,own.position)<=f(60)).or(Some((own.position,tick)));
        let stuck=brain.still.is_some_and(|(_,since)|tick>=since+s.settings.ticks(1500));
        // A jungle view excludes boss identities before any hero-only search.
        let heroes = view.heroes.as_slice();
        let mut mind=Self {heroes,stuck,immobilized:s.buffs.is_rooted(s.entity),team,own,seen,danger:&view.danger,shelter:&view.shelter,losing:&view.losing,home,
            lane:Lane::new(&state.routes[assignment.lane][slot.side]),part,camps,foes:Vec::new(),odds:UNOPPOSED,range,damage,interval,
            hurt_1s,hurt_2s,fronts:&view.fronts,brain,s,gone,skirmishes:&view.skirmishes,wounded:&view.wounded};
        let mut foes:Vec<SeenUnit>=mind.hero_candidates().iter().filter(|u|u.kind==1 && u.team!=team && u.team!=0 && u.hp_raw>0
            && near(u.position,own.position,f(FOE_LOCAL))).copied().collect();
        foes.sort_by_key(|u|(gap(u.position,own.position).raw(),u.canonical_id));
        mind.brain.facing.clear();
        mind.brain.facing.extend(foes.iter().map(|foe|foe.owner_player_id));
        mind.foes=foes;
        // A sixth of its health gone in two seconds with a hero about: he used what he had.
        if hurt_2s>=160 && mind.tower_over(own.position,40).is_none() {
            for foe in mind.foes.iter().filter(|foe|near(foe.position,own.position,f(900))) {
                let fresh=mind.brain.spent.get(&foe.owner_player_id).is_none_or(|at|tick>=at+s_ticks);
                if fresh {mind.brain.spent.insert(foe.owner_player_id,tick);}
            }
        }
        mind.odds=mind.odds_at(own.position);
        Some(mind)
    }

    /// Would our side win around `at`? 1000 is even.
    pub(super) fn odds_at(&self,at:Vec2)->i64 {
        let mut sides=[(0i64,0i64);2];
        let respect=|player:u32|1000+self.brain.fear.get(&player).copied().unwrap_or(0);
        // Out of sight is not gone: he counts, less and less.
        for gone in self.gone.iter().filter(|gone|gone.weight>0 && gap(gone.guess,at)<=gone.reach()) {
            sides[1].0+=gone.unit.hp_raw/1024*respect(gone.unit.owner_player_id)/1000*gone.weight/1000;sides[1].1+=gone.weight;
        }
        // Creep weight changes health only. It cannot turn an unopposed
        // position into a fight, so defer the full lane scan until needed.
        for unit in self.hero_candidates().iter().filter(|u|u.kind==1 && u.hp_raw>0 && u.team!=0) {
            let side=usize::from(unit.team!=self.team);
            if near(unit.position,at,f(if side==1 {FOE_LOCAL} else {LOCAL})) {
                let respect=if side==1 {respect(unit.owner_player_id)} else {1000};
                sides[side].0+=unit.hp_raw/1024*respect/1000;
                sides[side].1+=1000;
            }
        }
        if sides[1].1==0 {return UNOPPOSED;}
        for unit in self.seen.iter().filter(|u|u.kind==2 && u.hp_raw>0 && u.team!=0) {
            if near(unit.position,at,f(600)) {
                sides[usize::from(unit.team!=self.team)].0+=CREEP_WEIGHT;
            }
        }
        if self.shelter.iter().any(|tower|gap(tower.position,at)<=tower.threat+tower.radius) {sides[0].0+=TOWER_WEIGHT;sides[0].1+=1000;}
        if self.danger.iter().any(|tower|gap(tower.position,at)<=tower.threat+tower.radius) {sides[1].0+=TOWER_WEIGHT;sides[1].1+=1000;}
        1000*sides[0].0*sides[0].1.max(1000)/(sides[1].0*sides[1].1).max(1)
    }

    pub(super) fn hp_per_mille(&self)->i64 {self.own.hp_raw*1000/self.own.max_hp_raw.max(1)}
    /// The enemy hero the team is on, of the fight this one is part of.
    pub(super) fn focus(&self)->Option<u64> {
        self.skirmishes.iter().filter(|fight|near(fight.at,self.own.position,f(LOCAL)))
            .min_by_key(|fight|gap(fight.at,self.own.position).raw()).map(|fight|fight.focus)
    }
    /// One of ours beside us is already in it.
    pub(super) fn ally_engaged(&self)->bool {
        self.hero_candidates().iter().any(|u|u.kind==1 && u.team==self.team && u.hp_raw>0 && u.canonical_id!=self.own.canonical_id
            && near(u.position,self.own.position,f(900)) && self.wounded.contains_key(&u.canonical_id)
            && self.foes.iter().any(|foe|near(foe.position,u.position,f(900))))
    }
    /// The nearest fight away from here that this hero would turn or finish, no further than `reach`.
    pub(super) fn call_for_help(&self,reach:i32)->Option<Vec2> {
        let own=self.own.position;
        self.skirmishes.iter().filter(|fight|{let way=gap(fight.at,own);way>f(900) && way<=f(reach)}).filter(|fight|!self.guarded(fight.at)).filter(|fight| {
            let side=|ours:bool|self.hero_candidates().iter().filter(|u|u.kind==1 && u.hp_raw>0 && u.team!=0 && (u.team==self.team)==ours
                && u.canonical_id!=self.own.canonical_id && near(u.position,fight.at,f(LOCAL))).fold((0i64,0i64),|sum,u|(sum.0+u.hp_raw/1024,sum.1+1));
            let (ours,theirs)=(side(true),side(false));
            let with_me=(ours.0+self.own.hp_raw/1024)*(ours.1+1)*1000/(theirs.0*theirs.1).max(1);
            // There has to be somebody left to help, and a chance; a fight won without us needs nobody.
            ours.1>0 && with_me>=900 && ours.0*ours.1*1000/(theirs.0*theirs.1).max(1)<3000
        }).min_by_key(|fight|gap(fight.at,own).raw()).map(|fight|fight.at)
    }
    /// Enemy heroes who were here a moment ago.
    pub(super) fn lurking(&self)->usize {
        self.gone.iter().filter(|gone|gone.weight>=500 && gap(gone.guess,self.own.position)<=gone.reach()).count()
    }
    /// Enemy heroes of this lane the team has lost: seen on it before us, and for a while not at all.
    pub(super) fn missing_here(&self)->usize {
        let (here,_)=self.lane.locate(self.own.position);
        self.gone.iter().filter(|gone|(2500..25_000).contains(&gone.age_ms)).filter(|gone| {
            let (along,off)=self.lane.locate(gone.unit.position);
            off<=f(1200) && along>=here-f(800) && along<=here+f(4500)
        }).count()
    }
    /// Our foremost standing tower of this lane, along it.
    pub(super) fn front_tower(&self)->Fixed64 {
        self.seen.iter().filter(|u|matches!(u.kind,4..=6) && u.owner_player_id==0 && u.team==self.team && u.hp_raw>0)
            .filter_map(|u|self.lane.within(u.position,f(900))).max().unwrap_or(Fixed64::ZERO)
    }
    /// How far down the lane it dares go: with two of them unaccounted for and nobody of ours by,
    /// not far past our tower.
    pub(super) fn tether(&self)->Option<Fixed64> {
        let alone=!self.hero_candidates().iter().any(|u|u.kind==1 && u.team==self.team && u.hp_raw>0 && u.canonical_id!=self.own.canonical_id
            && near(u.position,self.own.position,f(LOCAL)));
        (alone && self.missing_here()>=2).then(||self.front_tower()+f(1100))
    }
    pub(super) fn too_far(&self,at:Vec2)->bool {self.tether().is_some_and(|limit|self.lane.locate(at).0>limit)}
    /// Two or more of them about, seen or lurking, and fewer of us (itself counted).
    pub(super) fn outmanned(&self)->bool {
        let theirs=self.foes.len()+self.lurking();
        theirs>1 && self.hero_candidates().iter().filter(|u|u.kind==1 && u.team==self.team && u.hp_raw>0
            && near(u.position,self.own.position,f(LOCAL))).count()<theirs
    }
    pub(super) fn nearest_foe(&self)->Option<&SeenUnit> {self.foes.first()}
    pub(super) fn foe_within(&self,distance:i32)->bool {self.nearest_foe().is_some_and(|foe|near(foe.position,self.own.position,f(distance)))}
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
    /// At `at` one of their towers stands between it and home: whoever goes there comes back under fire.
    pub(super) fn cut_off(&self,at:Vec2)->bool {
        let way=self.home-at;
        let long=way.length();
        if long<=f(200) {return false;}
        let way=way.normalized();
        self.danger.iter().filter(|tower|near(tower.position,at,f(2200))).any(|tower| {
            let to=tower.position-at;
            let along=to.dot(way);
            along>Fixed64::ZERO && along<long && (to-way*along).length()<=tower.threat+tower.radius
        })
    }
    /// Enemy creeps around `at` that no creep of ours keeps busy (they strike us), in thousandths of a
    /// fresh creep: a dying one is nearly none.
    pub(super) fn loose_creeps(&self,at:Vec2)->i64 {
        let near=|own:bool|self.seen.iter().filter(|u|u.kind==2 && u.hp_raw>0 && u.team!=0 && (u.team==self.team)==own && near(u.position,at,f(650)))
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
    /// Shut in (summoned rocks stand round it): no way out in any direction. The authority refuses
    /// every walking order from here until one of them goes.
    pub(super) fn boxed_in(&self)->bool {
        let own=self.own.position;
        !self.immobilized && !self.reachable(self.home) && ![(1,0),(1,1),(0,1),(-1,1),(-1,0),(-1,-1),(0,-1),(1,-1)].into_iter()
            .any(|(x,y)|self.reachable(own+Vec2::new(f(x*350),f(y*350))))
    }
    pub(super) fn attackable(&self,target:&SeenUnit)->bool {self.range>Fixed64::ZERO && (self.in_range(target) || self.reachable(target.position))}

    /// What one attack takes from a disclosed unit, by its disclosed damage bonus.
    pub(super) fn hit(&self,target:&SeenUnit)->Fixed64 {
        let bonus=self.s.scene.visibility.latest_disclosed_baseline_by_canonical.get(&target.canonical_id)
            .and_then(|bytes|own_component(bytes,crate::runtime::DISCLOSED_INCOMING_DAMAGE_COMPONENT_SCHEMA_ID))
            .and_then(crate::runtime::visibility::decode_disclosed_incoming_damage).unwrap_or(Fixed64::ZERO);
        crate::runtime::ability_runtime::unit_stats::settle_damage_packet(self.damage,Fixed64::ZERO,Fixed64::ZERO,bonus)
    }
    /// Health a creep will have when an attack ordered now lands: what it has been losing goes on.
    pub(super) fn health_at_impact(&self,creep:&SeenUnit)->i64 {
        let walk=(gap(self.stand_for(creep),self.own.position)/self.s.health.msd.max(f(100))).raw();
        let ready=(self.interval-self.s.attack.asd_count).max(Fixed64::ZERO).raw();
        let flight=if self.ranged() && self.s.attack.bullet_speed>Fixed64::ZERO {(gap(creep.position,self.own.position)/self.s.attack.bullet_speed).raw()} else {0};
        // The hand's own delay and the swing: about 0.45 s.
        let wait=walk.max(ready)+flight+460;
        creep.hp_raw-self.losing.binary_search_by_key(&creep.canonical_id,|row|row.0).map_or(0,|at|self.losing[at].1)*wait/1024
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
        let to=if off<=f(800) && (wide<=f(900) || near(to,self.home,f(900))) && (there-here).max(here-there)>f(1300) {
            // An order to a point no body fits on is dropped without a word: the first stretch that fits.
            [1150,900,650,400].into_iter().map(|step|self.lane.point(here+if there>here {f(step)} else {f(-step)}))
                .find(|point|self.reachable(*point)).unwrap_or(to)
        } else {to};
        if self.stuck {return self.sidestep(to);}
        self.around_towers(to)
    }
    /// Something is in the way that the path does not know of: to one side of it, then the other.
    fn sidestep(&self,to:Vec2)->Vec2 {
        let own=self.own.position;
        if near(to,own,f(1)) {return to;}
        let ahead=(to-own).normalized();
        let left=Vec2::new(-ahead.y,ahead.x);
        let turn=(self.s.tick/self.s.settings.ticks(1500)).is_multiple_of(2);
        let (first,second)=if turn {(left,-left)} else {(-left,left)};
        [first,second,-ahead].into_iter().map(|way|own+way*f(320)).find(|point|self.reachable(*point) && !self.exposed(*point)).unwrap_or(to)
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
                let friends=self.hero_candidates().iter().filter(|ally|ally.kind==1 && ally.team==self.team && ally.hp_raw>0
                    && ally.canonical_id!=self.own.canonical_id && near(ally.position,u.position,f(700))).count() as i32;
                ((gap(u.position,own)-f(700*friends)).raw(),u.canonical_id)
            });
        // Past the tower already and still pressed: keep going home.
        let Some(tower)=tower.filter(|tower|gap(tower.position,own)>f(350)) else {return self.home;};
        let behind=tower.position+(self.home-tower.position).normalized()*f(260);
        if gap(self.home,own)<=gap(tower.position,own) {return self.home;}
        if self.reachable(behind) {behind} else {self.home}
    }
}
