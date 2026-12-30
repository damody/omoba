//! Native cast preparation; effects and resource transactions happen at release.
use std::collections::BTreeMap;
use omoba_sim::{Fixed64,Vec2};
use specs::{Entity,World,WorldExt};
use super::comp::*;
use super::scripting::{ScriptEvent,SkillTarget};

/// Marks a world that must follow the formal MOBA cast contract without
/// owning a `MobaMatch`: the team-filtered replica. Windups, in-progress cast
/// rejection and learned ranks must match the authority tick for tick, or the
/// replica's own-hero prediction diverges (cooldown/mana one tick early).
#[derive(Clone,Copy,Debug,Default)]
pub struct FormalCastRules;

/// Owners whose team-private recall-active fact is set this frame. The owner's
/// replica installs it from the fact; the authority installs the same snapshot
/// when it emits that fact, so both read one recall state for the whole tick.
#[derive(Clone,Debug,Default)]
pub struct DisclosedRecallingOwners(pub std::collections::BTreeSet<u32>);

/// One recall predicate for the authority and the owner's filtered replica: the
/// disclosed recall-active snapshot. A recall started and interrupted within one
/// tick still reads as recalling for that tick on both sides (E175); the replica
/// cannot see the interruption. `MobaMatch` answers only without a snapshot.
pub(crate) fn hero_recalling(moba:Option<&super::MobaMatch>,disclosed:Option<&DisclosedRecallingOwners>,
    owners:&specs::ReadStorage<'_,PlayerOwner>,entity:Entity)->bool {
    match (disclosed,moba) {
        (Some(recalls),_)=>owners.get(entity).is_some_and(|owner|recalls.0.contains(&owner.player_id)),
        (None,Some(state))=>state.is_recalling(entity),
        (None,None)=>false,
    }
}

/// Why a windup can no longer release, in one order for [`AbilityWindups::advance`] and the
/// projection sweep ([`synchronize_preparation`]); `None` while it may continue.
#[allow(clippy::too_many_arguments)]
fn interrupt_reason(entities:&specs::world::EntitiesRes,props:&specs::ReadStorage<'_,CProperty>,positions:&specs::ReadStorage<'_,Pos>,
    heroes:&specs::ReadStorage<'_,Hero>,buffs:&super::BuffStore,recalling:impl Fn(Entity)->bool,caster:Entity,cast:&Windup)->Option<&'static str> {
    if !entities.is_alive(caster) || props.get(caster).is_none_or(|p|p.hp<=Fixed64::ZERO) {Some("dead")}
    else if buffs.is_silenced(caster) {Some("silenced")}
    else if positions.get(caster).is_none_or(|p|p.0!=cast.origin) {Some("moved")}
    else if recalling(caster) {Some("recall")}
    // A non-hero casts at its unit ability's rank (unit_abilities, E529): a36 地刺陷阱's 引爆
    // (cast point 0.1) was ended "rank" every time, as no Hero holds it.
    else if heroes.get(caster).map(|h|h.get_ability_level(&cast.skill_id))
        .or_else(||super::unit_abilities::level(buffs,caster,&cast.skill_id).map(i32::from))!=Some(i32::from(cast.rank)) {Some("rank")}
    else if matches!(cast.target,SkillTarget::Entity(target) if !entities.is_alive(target)
        || props.get(target).is_none_or(|p|p.hp<=Fixed64::ZERO)) {Some("target_lost")}
    else {None}
}

#[derive(Clone,Debug)]
pub(crate) struct Windup {
    pub skill_id:String,
    pub target:SkillTarget,
    /// The end of a vector cast, kept for the release.
    pub vector_end:Option<Vec2>,
    pub origin:Vec2,
    pub remaining:Fixed64,
    pub rank:u8,
    pub interrupt_on_damage:bool,
    pub last_tick:u64,
    /// Set once `origin` holds the committed pose of the start tick.
    pub anchored:bool,
}
#[derive(Default)]
/// The windups, their cast views, and (E567) the casts that ended unreleased or failed this tick:
/// `(tick, caster, ability)`, rows of older ticks dropped as new ones come.
pub(crate) struct AbilityWindups(pub BTreeMap<Entity,Windup>,pub BTreeMap<Entity,CastView>,pub Vec<(u64,Entity,String)>);

#[derive(Clone,Debug)]
pub(crate) struct CastView {
    pub skill_id:String,pub state:u32,pub remaining:Fixed64,pub total:Fixed64,pub instance:i64,
}

pub const CAST_SLOT:u64=0x4d43535000000000;
pub const CAST_STATE:u64=0x4d43535400000000;
pub const CAST_REMAINING:u64=0x4d43535200000000;
pub const CAST_TOTAL:u64=0x4d43534400000000;
pub const CAST_INSTANCE:u64=0x4d43534900000000;
const PREPARATION:&str="cast_preparation";

/// A windup's origin is the caster's committed pose at the end of the tick the
/// windup started, on the authority and on every replica alike. Script dispatch
/// captures a mid-tick position; on the owner's replica that position is its
/// own prediction (collision with predicted bodies can leave it a step behind),
/// and the post-step Movement fact then corrects the pose. Comparing later
/// ticks against the mid-tick capture cancelled the replica's windup while the
/// authority's released (split autopilot-strength-after-9: inahime's W, asai's
/// Q). Call once the tick's pose is final: the authority before it settles
/// preparation, the replica after it applies the authoritative movement.
pub(crate) fn anchor_started_windups(world:&World) {
    anchor_started_item_windups(world);
    let Some(mut windups)=world.try_fetch_mut::<AbilityWindups>() else {return;};
    let tick=world.read_resource::<Tick>().0;
    let positions=world.read_storage::<Pos>();
    for (caster,cast) in windups.0.iter_mut() {
        // `last_tick` is the start tick until the first advance; `anchored`
        // keeps a later displacement from ever moving the origin.
        if !cast.anchored && cast.last_tick==tick {
            if let Some(pos)=positions.get(*caster) {cast.origin=pos.0;}
            cast.anchored=true;
        }
    }
}

/// Settle a public, non-combat status after outcomes and buff timers, before projection.
/// Only active windups create it, a skill's or an item's (user, 2026-12-30: others see an item's
/// windup and its cancel at once); aim previews and a cooldown never imply a cast.
pub(crate) fn synchronize_preparation(world:&World) {
    let Some(state)=world.try_fetch::<super::MobaMatch>() else {return;};
    // Taken out of the world while nobody ever cast a skill; an item may still wind up.
    let mut casts=world.try_fetch_mut::<AbilityWindups>();
    let mut desired=Vec::new();let mut invalid=Vec::new();
    {
        let props=world.read_storage::<CProperty>();let positions=world.read_storage::<Pos>();
        let heroes=world.read_storage::<Hero>();let buffs=world.read_resource::<super::BuffStore>();
        let disclosed_recalls=world.try_fetch::<DisclosedRecallingOwners>();let owners=world.read_storage::<PlayerOwner>();
        let entities=world.entities();
        if let Some(windups)=casts.as_deref() {for (&entity,cast) in &windups.0 {
            let view=windups.1.get(&entity);
            // A rule ending (death, control, movement...) keeps its reason; "invalid" is only a
            // view the replica cannot reconcile.
            let reason=if state.phase!=super::MobaMatchPhase::Playing {Some("phase")}
                else {interrupt_reason(&entities,&props,&positions,&heroes,&buffs,
                    |caster|hero_recalling(Some(&state),disclosed_recalls.as_deref(),&owners,caster),entity,cast)}
                .or_else(||(!view.is_some_and(|v|v.state==1 && v.instance>0 && v.skill_id==cast.skill_id
                    && v.total>Fixed64::ZERO && v.total<=Fixed64::from_i32(60)
                    && cast.remaining>Fixed64::ZERO && cast.remaining<=v.total)).then_some("invalid"));
            match (reason,view) {
                (None,Some(v))=>desired.push((entity,cast.remaining,v.total,v.instance)),
                (reason,_)=>invalid.push((entity,reason.unwrap_or("invalid"))),
            }
        }}
        // One that can no longer release shows its end now; `ItemWindups::advance` ends it.
        if state.phase==super::MobaMatchPhase::Playing {if let Some(items)=world.try_fetch::<ItemWindups>() {
            for (&owner,cast) in &items.0 {
                if cast.remaining>Fixed64::ZERO && !desired.iter().any(|row|row.0==owner)
                    && item_interrupt_reason(world,&entities,&props,&positions,&buffs,owner,cast).is_none() {
                    desired.push((owner,cast.remaining,cast.total,1));
                }
            }
        }}
    }
    let mut ended=Vec::new();let tick=world.read_resource::<Tick>().0;
    if let Some(windups)=casts.as_deref_mut() {for (entity,reason) in invalid {
        if let Some(cast)=windups.0.remove(&entity) {
            windups.failed(tick,entity);
            ended.push((entity,cast.skill_id,reason));
        }
        windups.result(entity,false);
    }}
    super::cast_trace::interrupted(world,ended);
    let mut buffs=world.write_resource::<super::BuffStore>();
    let stale:Vec<_>=buffs.entities_with_key(PREPARATION).filter(|entity|!desired.iter().any(|row|row.0==*entity)).collect();
    for entity in stale {buffs.remove(entity,PREPARATION);}
    for (entity,remaining,total,instance) in desired {
        let correct=buffs.get(entity,PREPARATION).is_some_and(|b|b.remaining==remaining
            && b.payload[PREPARATION]["total_raw"].as_i64()==Some(total.raw())
            && b.payload[PREPARATION]["instance"].as_str().is_some_and(|s|s.parse::<i64>()==Ok(instance)));
        if !correct {
            buffs.remove(entity,PREPARATION);
            buffs.add(entity,PREPARATION,remaining,serde_json::json!({"cast_preparation":{"total_raw":total.raw(),"instance":instance.to_string()}}));
        }
    }
}

pub(crate) fn clear_preparation(world:&World) {
    super::recovery_channel::clear(world);
    if let Some(mut items)=world.try_fetch_mut::<ItemWindups>() {
        let pending:Vec<_>=std::mem::take(&mut items.0).into_iter().map(|(owner,cast)|{
            super::order_filter::ItemUses::ended(world,owner,&cast.item_id);(owner,item_trace_id(&cast.item_id),"phase")}).collect();
        super::cast_trace::interrupted(world,pending);
    }
    super::ability_channel::clear(world);
    if let Some(mut casts)=world.try_fetch_mut::<AbilityWindups>() {
        let pending:Vec<_>=std::mem::take(&mut casts.0).into_iter().map(|(entity,cast)|(entity,cast.skill_id,"phase")).collect();
        for (entity,_,_) in &pending {casts.result(*entity,false);}
        super::cast_trace::interrupted(world,pending);
    }
    if let Some(mut buffs)=world.try_fetch_mut::<super::BuffStore>() {
        let entities:Vec<_>=buffs.entities_with_key(PREPARATION).collect();
        for entity in entities {buffs.remove(entity,PREPARATION);}
    }
}

/// Called only after a committed positive HP debit, never on a shield-only hit.
pub(crate) fn interrupt_for_damage(world:&World,entity:Entity) {
    super::recovery_channel::cancel(world,entity);
    let interrupt=world.try_fetch::<AbilityWindups>().is_some_and(|casts|
        casts.0.get(&entity).is_some_and(|cast|cast.interrupt_on_damage));
    if interrupt {cancel_because(world,entity,"damage");}
}

/// A new command (order, stop, channel, taunt) replaces the caster's windup.
pub(crate) fn cancel(world:&World,entity:Entity) {cancel_because(world,entity,"command");}

pub(crate) fn cancel_because(world:&World,entity:Entity,reason:&'static str) {
    super::recovery_channel::cancel(world,entity);
    super::ability_channel::cancel(world,entity);
    if let (Some(registry),Some(mut queue))=(world.try_fetch::<super::ability_runtime::AbilityRegistry>(),world.try_fetch_mut::<super::scripting::ScriptEventQueue>()) {
        queue.discard_channels_of(entity,&registry);
    }
    if let Some(mut items)=world.try_fetch_mut::<ItemWindups>() {
        // only an interruptible item cast point gives way to a new order
        if items.0.get(&entity).is_some_and(|cast|cast.interruptible) {
            let cast=items.0.remove(&entity).expect("checked");
            super::order_filter::ItemUses::ended(world,entity,&cast.item_id);
            super::cast_trace::interrupted(world,[(entity,item_trace_id(&cast.item_id),reason)]);
        }
    }
    let tick=world.try_fetch::<Tick>().map_or(0,|tick|tick.0);
    if let Some(mut pending)=world.try_fetch_mut::<AbilityWindups>() {
        if let Some(cast)=pending.0.remove(&entity) {
            pending.result(entity,false);
            pending.failed(tick,entity);
            super::cast_trace::interrupted(world,[(entity,cast.skill_id,reason)]);
        }
    }
}

/// Ends the item cast points whose item `wanted` accepts, interruptible or not; returns how many.
pub(crate) fn cancel_items(world:&World,wanted:impl Fn(&str)->bool,reason:&'static str)->usize {
    let Some(mut items)=world.try_fetch_mut::<ItemWindups>() else {return 0;};
    let mut ended=Vec::new();
    items.0.retain(|owner,cast| {
        let ends=wanted(&cast.item_id);
        if ends {super::order_filter::ItemUses::ended(world,*owner,&cast.item_id);ended.push((*owner,item_trace_id(&cast.item_id),reason));}
        !ends
    });
    let count=ended.len();
    super::cast_trace::interrupted(world,ended);
    count
}

impl AbilityWindups {
    pub fn start(&mut self,caster:Entity,cast:Windup) {
        let instance=self.1.get(&caster).map_or(1,|view|view.instance.saturating_add(1));
        self.1.insert(caster,CastView {skill_id:cast.skill_id.clone(),state:1,
            remaining:cast.remaining,total:cast.remaining,instance});
        self.0.insert(caster,cast);
    }
    /// The caster's current cast ended without its effect (E567): unreleased, refused when it
    /// released, or refused by the serial settlement. The authority commits the caster's cooldown
    /// of it at the end of the tick, so a team replica that predicted it drops its own.
    pub fn failed(&mut self,tick:u64,caster:Entity) {
        let Some(ability)=self.1.get(&caster).map(|view|view.skill_id.clone()) else {return;};
        self.failed_ability(tick,caster,ability);
    }
    /// [`AbilityWindups::failed`] of a named ability (a cast without a windup has no view).
    pub fn failed_ability(&mut self,tick:u64,caster:Entity,ability:String) {
        self.2.retain(|(at,..)|*at==tick);
        if !self.2.iter().any(|(_,c,a)|*c==caster&&*a==ability) {self.2.push((tick,caster,ability));}
    }
    /// A team replica: the windups the authority ended this tick (order_filter `Verdict::Ended`).
    pub fn end(&mut self,ended:&[(Entity,String)]) {
        for (caster,ability) in ended {
            if self.0.get(caster).is_some_and(|cast|cast.skill_id==*ability) {self.0.remove(caster);self.result(*caster,false);}
        }
    }
    /// The windups that ended on `tick` without their release, unless the same cast began again since.
    pub fn ended(&self,tick:u64)->Vec<(Entity,String)> {
        self.2.iter().filter(|(at,caster,ability)|*at==tick && self.0.get(caster).is_none_or(|cast|cast.skill_id!=*ability))
            .map(|(_,caster,ability)|(*caster,ability.clone())).collect()
    }
    pub fn result(&mut self,caster:Entity,success:bool) {
        if let Some(view)=self.1.get_mut(&caster) {view.state=if success {3}else{2};view.remaining=Fixed64::ZERO;}
    }
    pub fn advance(&mut self,world:&World,dt:Fixed64)->Vec<ScriptEvent> {
        let state=world.try_fetch::<super::MobaMatch>();
        if state.as_ref().is_some_and(|state|state.phase!=super::MobaMatchPhase::Playing) {
            let canceled:Vec<_>=std::mem::take(&mut self.0).into_iter().map(|(caster,cast)|(caster,cast.skill_id,"phase")).collect();
            for (caster,_,_) in &canceled {self.result(*caster,false);}
            super::cast_trace::interrupted(world,canceled);return Vec::new();
        }
        if world.read_resource::<GamePause>().is_paused || dt<=Fixed64::ZERO {return Vec::new();}
        let tick=world.read_resource::<Tick>().0;
        let entities=world.entities();let props=world.read_storage::<CProperty>();
        let positions=world.read_storage::<Pos>();let heroes=world.read_storage::<Hero>();
        let buffs=world.read_resource::<super::BuffStore>();let mut ready=Vec::new();
        let disclosed_recalls=world.try_fetch::<DisclosedRecallingOwners>();let owners=world.read_storage::<PlayerOwner>();
        let recalling=|caster:Entity|hero_recalling(state.as_deref(),disclosed_recalls.as_deref(),&owners,caster);
        self.1.retain(|entity,_|entities.is_alive(*entity));
        let views=&mut self.1;let mut ended=Vec::new();
        self.0.retain(|caster,cast| {
            let reason=interrupt_reason(&entities,&props,&positions,&heroes,&buffs,&recalling,*caster,cast);
            if let Some(reason)=reason {
                if let Some(view)=views.get_mut(caster) {view.state=2;view.remaining=Fixed64::ZERO;}
                ended.push((*caster,cast.skill_id.clone(),reason));
                return false;
            }
            if cast.last_tick==tick {return true;}
            cast.last_tick=tick;cast.remaining=(cast.remaining-dt).max(Fixed64::ZERO);
            if let Some(view)=views.get_mut(caster) {view.remaining=cast.remaining;}
            if cast.remaining>Fixed64::ZERO {return true;}
            ready.push(ScriptEvent::SkillCast {caster:*caster,skill_id:cast.skill_id.clone(),target:cast.target.clone(),vector_end:cast.vector_end});
            false
        });
        for (caster,_,_) in &ended {self.failed(tick,*caster);}
        super::cast_trace::interrupted(world,ended);
        ready
    }
}

/// A scripted item's cast point in progress (catalog `cast`, v3 `cast.cast_point`; 千里大劍): the
/// use was admitted and its `on_phase_start` ran; when `remaining` reaches zero dispatch runs its
/// effect (`ScriptEvent::ItemCast { released: true }`) and the use commits as an instant one does,
/// so a wait that ends early spends nothing. One per owner, apart from its ability windup.
#[derive(Clone,Debug)]
pub(crate) struct ItemWindup {
    pub owner_pid:u32,
    pub slot:u32,
    pub item_id:String,
    pub target:SkillTarget,
    pub origin:Vec2,
    pub remaining:Fixed64,
    pub total:Fixed64,
    /// v3 `cast.interruptible`: control (stun, mute, command restriction), moving or a new order
    /// ends the wait; otherwise only death, the match phase or a lost unit target does.
    pub interruptible:bool,
    pub last_tick:u64,
    pub anchored:bool,
}
#[derive(Default)]
pub(crate) struct ItemWindups(pub BTreeMap<Entity,ItemWindup>);

fn item_trace_id(item_id:&str)->String {format!("{}{item_id}",super::scripting::ITEM_SKILL_PREFIX)}

/// [`anchor_started_windups`] for item cast points: the origin is the owner's committed pose of
/// the start tick, on the authority and the owner's replica alike.
fn anchor_started_item_windups(world:&World) {
    let Some(mut items)=world.try_fetch_mut::<ItemWindups>() else {return;};
    let tick=world.read_resource::<Tick>().0;
    let positions=world.read_storage::<Pos>();
    for (owner,cast) in items.0.iter_mut() {
        if !cast.anchored && cast.last_tick==tick {
            if let Some(pos)=positions.get(*owner) {cast.origin=pos.0;}
            cast.anchored=true;
        }
    }
}

/// Why an item cast point can no longer release; `None` while it may continue.
fn item_interrupt_reason(world:&World,entities:&specs::world::EntitiesRes,props:&specs::ReadStorage<'_,CProperty>,
    positions:&specs::ReadStorage<'_,Pos>,buffs:&super::BuffStore,owner:Entity,cast:&ItemWindup)->Option<&'static str> {
    if !entities.is_alive(owner) || props.get(owner).is_none_or(|p|p.hp<=Fixed64::ZERO) {Some("dead")}
    else if matches!(cast.target,SkillTarget::Entity(target) if !entities.is_alive(target)
        || props.get(target).is_none_or(|p|p.hp<=Fixed64::ZERO)) {Some("target_lost")}
    else if !cast.interruptible {None}
    else if buffs.is_stunned(owner) || buffs.is_muted(owner) || super::command_restriction::restricted(world,owner) {Some("control")}
    else if positions.get(owner).is_none_or(|p|p.0!=cast.origin) {Some("moved")}
    else {None}
}

impl ItemWindups {
    /// A team replica: the item uses the authority ended this tick (order_filter `Verdict::Ended`).
    pub fn end(&mut self,rows:&super::order_filter::OrderFilterInjections) {
        self.0.retain(|owner,cast|!rows.ends_item(*owner,&cast.item_id));
    }
    /// Counts the cast points down (once per tick, frozen while paused) and returns the uses
    /// whose wait ended this tick; the ones that can no longer release end with their reason.
    pub fn advance(&mut self,world:&World,dt:Fixed64)->Vec<ScriptEvent> {
        if self.0.is_empty() {return Vec::new();}
        if world.try_fetch::<super::MobaMatch>().is_some_and(|state|state.phase!=super::MobaMatchPhase::Playing) {
            let canceled:Vec<_>=std::mem::take(&mut self.0).into_iter().map(|(owner,cast)|(owner,item_trace_id(&cast.item_id),"phase")).collect();
            super::cast_trace::interrupted(world,canceled);return Vec::new();
        }
        if world.read_resource::<GamePause>().is_paused || dt<=Fixed64::ZERO {return Vec::new();}
        let tick=world.read_resource::<Tick>().0;
        let entities=world.entities();let props=world.read_storage::<CProperty>();
        let positions=world.read_storage::<Pos>();let buffs=world.read_resource::<super::BuffStore>();
        let mut ready=Vec::new();let mut ended=Vec::new();
        self.0.retain(|owner,cast| {
            if let Some(reason)=item_interrupt_reason(world,&entities,&props,&positions,&buffs,*owner,cast) {
                super::order_filter::ItemUses::ended(world,*owner,&cast.item_id);
                ended.push((*owner,item_trace_id(&cast.item_id),reason));return false;
            }
            if cast.last_tick==tick {return true;}
            cast.last_tick=tick;cast.remaining=(cast.remaining-dt).max(Fixed64::ZERO);
            if cast.remaining>Fixed64::ZERO {return true;}
            ready.push(ScriptEvent::ItemCast {owner:*owner,owner_pid:cast.owner_pid,slot:cast.slot,
                item_id:cast.item_id.clone(),target:cast.target.clone(),released:true});
            false
        });
        super::cast_trace::interrupted(world,ended);
        ready
    }
}

pub(crate) fn emit_progress(world:&World,state:&super::MobaMatch) {
    let views=world.try_fetch::<AbilityWindups>();let heroes=world.read_storage::<Hero>();
    for (ordinal,slot) in state.heroes.iter().enumerate() {
        let current=slot.entity.filter(|entity|world.entities().is_alive(*entity)
            && world.read_storage::<CProperty>().get(*entity).is_some_and(|p|p.hp>Fixed64::ZERO))
            .filter(|_|state.phase==super::MobaMatchPhase::Playing)
            .and_then(|entity|views.as_ref()?.1.get(&entity).zip(heroes.get(entity)))
            .and_then(|(view,hero)|hero.abilities.iter().take(HERO_ABILITY_SLOTS).position(|id|id==&view.skill_id).map(|slot|(view,slot)));
        let values=current.map_or([0;5],|(view,slot)|[slot as i64+1,i64::from(view.state),view.remaining.raw(),view.total.raw(),view.instance]);
        for (index,(namespace,value)) in [CAST_SLOT,CAST_STATE,CAST_REMAINING,CAST_TOTAL,CAST_INSTANCE].into_iter().zip(values).enumerate() {
            let team=state.config.teams[slot.side];
            world.read_resource::<crate::runtime::ObservableFactBuffer>().emit(crate::runtime::OrderedFact {
                key:crate::runtime::FactOrderingKey {tick:world.read_resource::<Tick>().0,
                    phase:crate::runtime::FactPhase::PostStep,canonical_source_order:0,
                    local_ordinal:7000+ordinal as u32*5+index as u32,fact_kind:crate::runtime::FactKind::Hud},
                audience:crate::runtime::FactAudience::Team(team),
                fact:crate::runtime::ObservableFact::Hud {team,
                    metric_id:super::moba_match::single_lane_player_metric(namespace,slot.player_id),value},
            }).expect("valid team cast progress");
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use specs::Builder;
    #[test]
    fn cast_view_tracks_explicit_results_and_new_instances_without_inferring_cooldown() {
        let (mut world,caster,mut casts)=fixture();let cast=casts.0.remove(&caster).unwrap();
        casts.start(caster,cast.clone());assert_eq!((casts.1[&caster].state,casts.1[&caster].instance),(1,1));
        world.write_resource::<Tick>().0=1;
        assert_eq!(casts.advance(&world,Fixed64::ONE).len(),1);
        casts.result(caster,true);assert_eq!((casts.1[&caster].state,casts.1[&caster].remaining),(3,Fixed64::ZERO));
        casts.start(caster,cast);assert_eq!(casts.1[&caster].instance,2);
        world.insert(casts);cancel(&world,caster);
        let mut casts=world.remove::<AbilityWindups>().unwrap();
        assert!(casts.0.is_empty());assert_eq!(casts.1[&caster].state,2);
        world.delete_entity(caster).unwrap();world.maintain();casts.advance(&world,Fixed64::ONE);
        assert!(casts.1.is_empty());
    }
    fn fixture()->(World,Entity,AbilityWindups) {
        let pool=super::super::initialization::StateInitializer::create_thread_pool();
        let mut world=super::super::initialization::StateInitializer::setup_campaign_ecs_world(&pool);
        let mut hero=Hero::new("fixture".into(),"fixture".into(),"fixture".into());
        hero.ability_levels.insert("fixture".into(),1);
        let caster=world.create_entity().with(hero).with(Pos(Vec2::ZERO))
            .with(CProperty {hp:Fixed64::ONE,mhp:Fixed64::ONE,msd:Fixed64::ZERO,
                def_physic:Fixed64::ZERO,def_magic:Fixed64::ZERO}).build();
        let mut casts=AbilityWindups::default();casts.0.insert(caster,Windup {skill_id:"fixture".into(),
            target:SkillTarget::None,vector_end:None,origin:Vec2::ZERO,remaining:Fixed64::from_raw(512),rank:1,interrupt_on_damage:false,last_tick:0,anchored:false});
        (world,caster,casts)
    }
    #[test]
    fn a_unit_ability_windup_of_a_non_hero_releases_at_its_rank() {
        let (mut world,_,_)=fixture();
        let unit=world.create_entity().with(Pos(Vec2::ZERO))
            .with(CProperty {hp:Fixed64::ONE,mhp:Fixed64::ONE,msd:Fixed64::ZERO,def_physic:Fixed64::ZERO,def_magic:Fixed64::ZERO}).build();
        let windup=Windup {skill_id:"a36_detonate".into(),target:SkillTarget::None,vector_end:None,origin:Vec2::ZERO,
            remaining:Fixed64::from_raw(102),rank:2,interrupt_on_damage:false,last_tick:0,anchored:false};
        let run=|world:&mut World|{let mut casts=AbilityWindups::default();casts.start(unit,windup.clone());
            world.write_resource::<Tick>().0+=1;casts.advance(world,Fixed64::ONE).len()};
        assert_eq!(run(&mut world),0,"no unit ability held: ended");
        world.write_resource::<super::super::BuffStore>().add(unit,&super::super::unit_abilities::row_id("a36_detonate"),
            Fixed64::from_i32(60),super::super::unit_abilities::payload("a36_detonate",2).unwrap());
        assert_eq!(run(&mut world),1,"held at the windup's rank: released");
    }
    #[test]
    fn an_unreleased_windup_leaves_an_interrupted_trace_row_with_its_reason() {
        use super::super::cast_trace::{CastTrace,CastTraceResult};
        let reasons=|world:&World|world.read_resource::<CastTrace>().0.iter().map(|row|match &row.result {
            CastTraceResult::Interrupted(reason)=>(row.ability.clone(),*reason),other=>panic!("{other:?}")}).collect::<Vec<_>>();
        let (mut world,caster,casts)=fixture();world.insert(CastTrace::default());world.insert(casts);
        cancel(&world,caster);cancel(&world,caster);
        assert_eq!(reasons(&world),[("fixture".to_string(),"command")],"a new order, once");
        let (mut world,caster,mut casts)=fixture();world.insert(CastTrace::default());
        casts.0.get_mut(&caster).unwrap().origin=Vec2::new(Fixed64::ONE,Fixed64::ZERO);
        world.write_resource::<Tick>().0=1;
        assert!(casts.advance(&world,Fixed64::from_raw(17)).is_empty());
        assert_eq!(reasons(&world),[("fixture".to_string(),"moved")]);
    }
    #[test]
    fn replica_without_moba_match_cancels_windup_on_its_disclosed_recall() {
        // split17: a bot Recall cancelled the authority windup; the owner's
        // replica (no MobaMatch) must read the same recall from its fact.
        for (recalling,released) in [(false,1usize),(true,0)] {
            let (mut world,caster,mut casts)=fixture();
let cast=casts.0.remove(&caster).unwrap();casts.start(caster,cast);
                        world.write_storage::<PlayerOwner>().insert(caster,PlayerOwner {player_id:6}).unwrap();
            let owners:std::collections::BTreeSet<u32>=if recalling {[6].into()} else {[7].into()};
            world.insert(DisclosedRecallingOwners(owners));
            world.write_resource::<Tick>().0=1;
            assert_eq!(casts.advance(&world,Fixed64::ONE).len(),released);
            assert!(casts.0.is_empty());
            assert_eq!(casts.1[&caster].state,if recalling {2} else {1});
        }
    }
    #[test]
    fn authority_and_replica_read_one_disclosed_recall_snapshot() {
        // E175: a Recall started and then interrupted by damage within one tick
        // left the authority's MobaMatch not recalling, while the owner's replica
        // only saw the disclosed recall-active fact and cancelled the windup, so
        // its cooldown went missing. Both sides now read the disclosed snapshot.
        for recalling in [false,true] {
            let mut results=Vec::new();
            for authority in [true,false] {
                let (mut world,caster,mut casts)=if authority {
                    let (mut world,caster)=public_fixture();let casts=world.remove::<AbilityWindups>().unwrap();(world,caster,casts)
                } else {
                    let (world,caster,mut casts)=fixture();let cast=casts.0.remove(&caster).unwrap();casts.start(caster,cast);(world,caster,casts)
                };
                world.write_storage::<PlayerOwner>().insert(caster,PlayerOwner {player_id:6}).unwrap();
                assert!(world.try_fetch::<super::super::MobaMatch>().is_none_or(|state|!state.is_recalling(caster)));
                world.insert(DisclosedRecallingOwners(if recalling {[6].into()} else {[7].into()}));
                world.write_resource::<Tick>().0=1;
                results.push((casts.advance(&world,Fixed64::ONE).len(),casts.1[&caster].state));
            }
            assert_eq!(results[0],results[1],"recalling={recalling}");
            assert_eq!(results[0],if recalling {(0,2)} else {(1,1)});
        }
    }
    #[test]
    fn windup_origin_is_the_committed_pose_of_its_start_tick() {
        // The owner's replica captured a predicted mid-tick position one step
        // behind; the post-step Movement fact moved the caster to the
        // authority's pose. Anchoring keeps the windup; without it the next
        // advance cancelled it (autopilot-strength-after-9).
        let committed=Vec2::new(Fixed64::from_raw(7037),Fixed64::from_raw(1499));
        for anchored in [true,false] {
            let (mut world,caster,mut casts)=fixture();
            let mut cast=casts.0.remove(&caster).unwrap();cast.last_tick=5;casts.start(caster,cast);world.insert(casts);
            world.write_resource::<Tick>().0=5;
            world.write_storage::<Pos>().get_mut(caster).unwrap().0=committed;
            if anchored {anchor_started_windups(&world);}
            world.write_resource::<Tick>().0=6;
            let mut casts=world.remove::<AbilityWindups>().unwrap();
            assert!(casts.advance(&world,Fixed64::from_raw(17)).is_empty());
            assert_eq!(casts.0.contains_key(&caster),anchored,"anchored={anchored}");
            if anchored {
                assert_eq!(casts.0[&caster].origin,committed);
                // Only the start tick anchors: a displacement afterwards still cancels.
                world.insert(casts);
                world.write_storage::<Pos>().get_mut(caster).unwrap().0=Vec2::ZERO;
                // End of tick 6: the windup was already anchored at its start tick.
                anchor_started_windups(&world);
                assert_eq!(world.read_resource::<AbilityWindups>().0[&caster].origin,committed);
                world.write_resource::<Tick>().0=7;
                let mut casts=world.remove::<AbilityWindups>().unwrap();
                assert!(casts.advance(&world,Fixed64::from_raw(17)).is_empty());
                assert!(casts.0.is_empty(),"moved after its start tick");
            }
        }
    }
    #[test]
    fn windup_uses_exact_fixed_time_and_cannot_double_advance_in_one_tick() {
        for hz in [60,120] {
            let (mut world,_,mut casts)=fixture();
            for tick in 1..=hz/2 {
                world.write_resource::<Tick>().0=tick;
                let dt=Fixed64::from_raw((tick*1024/hz-(tick-1)*1024/hz) as i64);
                assert_eq!(casts.advance(&world,dt).len(),usize::from(tick==hz/2));
                assert!(casts.advance(&world,dt).is_empty());
            }
            assert!(casts.0.is_empty());
        }
    }
    #[test]
    fn pause_freezes_and_retired_generation_cannot_release_for_a_replacement() {
        let (mut world,caster,mut casts)=fixture();world.write_resource::<GamePause>().is_paused=true;
        world.write_resource::<Tick>().0=1;assert!(casts.advance(&world,Fixed64::ONE).is_empty());
        assert_eq!(casts.0[&caster].remaining,Fixed64::from_raw(512));
        world.write_resource::<GamePause>().is_paused=false;
        world.delete_entity(caster).unwrap();world.maintain();let replacement=world.create_entity().build();
        assert_eq!(replacement.id(),caster.id());assert_ne!(replacement.gen(),caster.gen());
        assert!(casts.advance(&world,Fixed64::ONE).is_empty());assert!(casts.0.is_empty());
    }

    fn public_fixture()->(World,Entity) {
        let (mut world,caster,mut casts)=fixture();
        world.insert(super::super::TowerTemplateRegistry::default());
        super::super::setup_single_lane_match(&mut world,super::super::SingleLaneConfig {warmup:Fixed64::ZERO,..Default::default()}).unwrap();
        world.write_resource::<super::super::MobaMatch>().phase=super::super::MobaMatchPhase::Playing;
        let cast=casts.0.remove(&caster).unwrap();casts.start(caster,cast);world.insert(casts);(world,caster)
    }
    #[test]
    fn public_preparation_matches_exact_windup_clock_and_pause_without_combat_modifiers() {
        let (mut world,caster)=public_fixture();synchronize_preparation(&world);
        let check=|world:&World,raw:i64| {let buffs=world.read_resource::<super::super::BuffStore>();let entry=buffs.get(caster,PREPARATION).unwrap();
            assert_eq!(entry.remaining.raw(),raw);assert_eq!(entry.payload[PREPARATION]["total_raw"],512);
            assert_eq!(entry.payload[PREPARATION]["instance"],"1");};
        check(&world,512);world.write_resource::<Tick>().0=1;
        let mut casts=world.remove::<AbilityWindups>().unwrap();assert!(casts.advance(&world,Fixed64::from_raw(17)).is_empty());world.insert(casts);
        synchronize_preparation(&world);check(&world,495);
        world.write_resource::<GamePause>().is_paused=true;
        let mut casts=world.remove::<AbilityWindups>().unwrap();assert!(casts.advance(&world,Fixed64::ONE).is_empty());world.insert(casts);
        synchronize_preparation(&world);check(&world,495);
        cancel(&world,caster);synchronize_preparation(&world);assert!(world.read_resource::<super::super::BuffStore>().get(caster,PREPARATION).is_none());
    }
    #[test]
    fn public_preparation_settles_late_control_movement_rank_and_death_before_projection() {
        for (mode,reason) in ["silenced","moved","rank","dead"].into_iter().enumerate() {
            let (mut world,caster)=public_fixture();synchronize_preparation(&world);
            world.insert(super::super::cast_trace::CastTrace::default());
            match mode {
                0=>{world.write_resource::<super::super::BuffStore>().add(caster,"stun",Fixed64::ONE,serde_json::json!({}));},
                1=>world.write_storage::<Pos>().get_mut(caster).unwrap().0.x=Fixed64::ONE,
                2=>{world.write_storage::<Hero>().get_mut(caster).unwrap().ability_levels.insert("fixture".into(),2);},
                _=>world.write_storage::<CProperty>().get_mut(caster).unwrap().hp=Fixed64::ZERO,
            }
            synchronize_preparation(&world);let casts=world.read_resource::<AbilityWindups>();
            assert!(casts.0.is_empty());assert_eq!(casts.1[&caster].state,2);
            // The rule's reason, not "invalid" (a caster dying in its windup read as invalid).
            assert!(matches!(world.read_resource::<super::super::cast_trace::CastTrace>().0.last().map(|row|&row.result),
                Some(super::super::cast_trace::CastTraceResult::Interrupted(r)) if *r==reason),"mode {mode}");
            assert!(world.read_resource::<super::super::BuffStore>().get(caster,PREPARATION).is_none());
        }
    }
    #[test]
    fn an_item_windup_shows_as_a_skills_does_until_it_ends_or_is_cancelled() {
        for interruptible in [false,true] {
            let (mut world,owner)=public_fixture();cancel(&world,owner);synchronize_preparation(&world);
            let shown=|world:&World|world.read_resource::<super::super::BuffStore>().get(owner,PREPARATION).map(|row|(row.remaining.raw(),row.payload[PREPARATION]["total_raw"].as_i64().unwrap()));
            assert_eq!(shown(&world),None);
            let origin=world.read_storage::<Pos>().get(owner).unwrap().0;let time=Fixed64::from_raw(205);
            if interruptible {world.remove::<AbilityWindups>();} // nobody cast a skill yet
            world.insert(ItemWindups(BTreeMap::from([(owner,ItemWindup {owner_pid:1,slot:0,item_id:"a".into(),target:SkillTarget::None,
                origin,remaining:time,total:time,interruptible,last_tick:0,anchored:true})])));
            synchronize_preparation(&world);assert_eq!(shown(&world),Some((205,205)));
            world.write_resource::<Tick>().0=1;
            let mut items=world.remove::<ItemWindups>().unwrap();assert!(items.advance(&world,Fixed64::from_raw(34)).is_empty());world.insert(items);
            synchronize_preparation(&world);assert_eq!(shown(&world),Some((171,205)));
            world.write_storage::<Pos>().get_mut(owner).unwrap().0.x+=Fixed64::ONE;
            synchronize_preparation(&world);
            assert_eq!(shown(&world).is_none(),interruptible,"walking off cancels only an interruptible one");
            world.write_storage::<CProperty>().get_mut(owner).unwrap().hp=Fixed64::ZERO;
            synchronize_preparation(&world);assert_eq!(shown(&world),None,"death ends either");
        }
    }
    #[test]
    fn public_preparation_rejects_unadmitted_views_and_retires_terminal_or_replaced_entities() {
        let (mut world,caster)=public_fixture();synchronize_preparation(&world);
        clear_preparation(&world);assert!(world.read_resource::<AbilityWindups>().0.is_empty());
        synchronize_preparation(&world);assert!(world.read_resource::<super::super::BuffStore>().get(caster,PREPARATION).is_none());
        let (_,_,mut casts)=fixture();let key=*casts.0.keys().next().unwrap();let cast=casts.0.remove(&key).unwrap();
        casts.0.insert(caster,cast);world.insert(casts);synchronize_preparation(&world);
        assert!(world.read_resource::<super::super::BuffStore>().get(caster,PREPARATION).is_none());
        world.delete_entity(caster).unwrap();world.maintain();let replacement=world.create_entity().build();
        assert_ne!(replacement.gen(),caster.gen());synchronize_preparation(&world);
        assert!(world.read_resource::<super::super::BuffStore>().get(replacement,PREPARATION).is_none());
    }
    #[test]
    fn damage_interrupt_policy_cancels_only_pending_opt_in_and_changes_digest() {
        for enabled in [false,true] {
            let (world,caster)=public_fixture();
            let before=super::super::moba_match::single_lane_replay_digest(&world);
            world.write_resource::<AbilityWindups>().0.get_mut(&caster).unwrap().interrupt_on_damage=enabled;
            if enabled {assert_ne!(before,super::super::moba_match::single_lane_replay_digest(&world));}
            synchronize_preparation(&world);interrupt_for_damage(&world,caster);synchronize_preparation(&world);
            assert_eq!(world.read_resource::<AbilityWindups>().0.contains_key(&caster),!enabled);
            assert_eq!(world.read_resource::<super::super::BuffStore>().get(caster,PREPARATION).is_some(),!enabled);
            if enabled {assert_eq!(world.read_resource::<AbilityWindups>().1[&caster].state,2);}
            cancel(&world,caster);world.write_resource::<AbilityWindups>().result(caster,true);
            interrupt_for_damage(&world,caster);assert_eq!(world.read_resource::<AbilityWindups>().1[&caster].state,3,"released result is immutable to later damage");
        }
    }
}
