//! The single way out: every command a tree decides on passes here before it is an input. A decision
//! waits a reaction time, the hand keeps a gap between two commands and a rate it cannot exceed for
//! long, a click lands a little off, and an order the hero already follows is not given again.
use super::*;

/// What a tree wants done now.
pub(super) enum Wish {
    /// Exactly what it is doing.
    Stay,
    Do(Order),
}

pub(super) struct Order {
    pub(super) input: PlayerInputEnum,
    pub(super) key: Key,
    /// Median reaction, per cent of the configured one.
    pub(super) reaction: u64,
}

/// What makes two decisions the same decision.
#[derive(Clone, Copy, Debug, PartialEq)]
pub(super) enum Key { Attack(u32), Move(Vec2), AttackMove(Vec2), Hold, Cast(u32), Item(u32), Buy, Learn, Recall, Cleanse }

struct Pending { order: Order, due: u64 }

#[derive(Default)]
pub(super) struct Outlet {
    pending: Option<Pending>,
    /// No command before this tick.
    free_at: u64,
    /// Rate credit in ticks, and when it was last counted.
    credit: u64,
    counted: Option<u64>,
    /// The last item uses and casts given, by key.
    sent: Vec<(Key,u64)>,
}

/// Commands that can follow one another at once before the rate holds them.
const BURST:u64=4;
/// A move that ends this near the last one ordered is the same move; far off, an eighth of the way is.
const SAME_PLACE:i32=140;

fn near(a:Vec2,b:Vec2,limit:i32)->bool {
    let limit=Fixed64::from_i32(limit);
    (a-b).length_squared()<=limit*limit
}

fn same_place(a:Vec2,b:Vec2,own:Vec2)->bool {
    near(a,b,SAME_PLACE) || (a-b).length()<=(a-own).length()/Fixed64::from_i32(8)
}

fn same(a:Key,b:Key,own:Vec2)->bool {
    match (a,b) {
        (Key::Move(a),Key::Move(b))|(Key::AttackMove(a),Key::AttackMove(b))=>same_place(a,b,own),
        _=>a==b,
    }
}

impl Outlet {
    /// When KEY (an item or a cast) was last given.
    pub(super) fn sent(&self,key:Key)->Option<u64> {self.sent.iter().find(|(sent,_)|*sent==key).map(|(_,at)|*at)}

    pub(super) fn due(&self,tick:u64)->bool {self.pending.as_ref().is_some_and(|pending|tick>=pending.due && tick>=self.free_at)}

    /// The hero cannot act: look again shortly instead of every tick.
    pub(super) fn wait(&mut self,tick:u64,settings:&BotAiConfig) {
        if let Some(pending)=&mut self.pending {pending.due=pending.due.max(tick+settings.ticks(60));}
    }

    /// Whether the hero already follows KEY.
    fn followed(key:Key,commands:Option<&HeroCommandQueue>,own:Vec2)->bool {
        let active=commands.filter(|queue|queue.queued.is_empty()).and_then(|queue|queue.active);
        match key {
            Key::Attack(id)=>matches!(active,Some(HeroCommand::AttackTarget {target,..}) if target.id()==id),
            Key::Move(to)=>matches!(active,Some(HeroCommand::MoveTo {pos}) if same_place(pos,to,own)) || near(own,to,60),
            Key::AttackMove(to)=>matches!(active,Some(HeroCommand::AttackMove {pos}) if same_place(pos,to,own)) || near(own,to,60),
            Key::Hold=>matches!(active,Some(HeroCommand::HoldPosition)),
            _=>false,
        }
    }

    pub(super) fn propose(&mut self,wish:Wish,tick:u64,settings:&BotAiConfig,dice:&mut Dice,commands:Option<&HeroCommandQueue>,own:Vec2) {
        let order=match wish {
            Wish::Do(order) if !Self::followed(order.key,commands,own)=>order,
            _=>{self.pending=None;return;},
        };
        // Still the same intention: only its aim moves on.
        if let Some(pending)=self.pending.as_mut().filter(|pending|same(pending.order.key,order.key,own)) {pending.order=order;return;}
        let mut due=tick+settings.ticks(dice.delay(u64::from(settings.plan.reaction_ms)*order.reaction/100));
        // A changed mind does not start the wait over, or two alternating ideas would freeze the hero.
        if let Some(pending)=&self.pending {due=due.min(pending.due.max(tick+1));}
        self.pending=Some(Pending {order,due});
    }

    /// The command whose time has come, unless its target is gone from sight meanwhile.
    pub(super) fn release(&mut self,tick:u64,settings:&BotAiConfig,dice:&mut Dice,admissible:impl Fn(u32)->bool)->Option<PlayerInput> {
        if !self.due(tick) {return None;}
        let period=u64::from(settings.ticks_per_second)*60/u64::from(settings.plan.apm.max(1));
        self.credit=(self.credit+self.counted.map_or(period*BURST,|at|tick-at)).min(period*BURST);
        self.counted=Some(tick);
        if self.credit<period {self.free_at=tick+(period-self.credit);return None;}
        let Pending {order,..}=self.pending.take()?;
        let target=match &order.input {
            PlayerInputEnum::AttackTarget(attack)=>Some(attack.target_id),
            PlayerInputEnum::CastAbility(cast)=>cast.target_entity,
            PlayerInputEnum::ItemUse(item)=>item.target_entity,
            _=>None,
        };
        if target.is_some_and(|id|!admissible(id)) {return None;}
        if matches!(order.key,Key::Item(_)|Key::Cast(_)|Key::Cleanse) {
            self.sent.retain(|(key,_)|*key!=order.key);
            self.sent.push((order.key,tick));
        }
        self.credit-=period;
        self.free_at=tick+settings.ticks(dice.between(90,220) as u64);
        Some(PlayerInput {action:Some(order.input)})
    }
}

pub(super) fn wire(point:Vec2)->Option<Vec2I> {
    Some(Vec2I {x:i32::try_from(point.x.raw()).ok()?,y:i32::try_from(point.y.raw()).ok()?})
}

#[cfg(test)]
mod tests {
    use super::*;
    fn settings()->BotAiConfig {BotAiConfig {plan:BotAiPlan {version:BotAiVersion::V2,apm:120,reaction_ms:250},ticks_per_second:120}}
    fn attack(id:u32)->Wish {
        Wish::Do(Order {input:PlayerInputEnum::AttackTarget(AttackTarget {target_id:id,queued:false}),key:Key::Attack(id),reaction:100})
    }
    #[test]
    fn a_decision_waits_a_reaction_and_loses_a_target_that_left() {
        let (settings,mut dice)=(settings(),Dice::new(1,1));
        let mut outlet=Outlet::default();
        outlet.propose(attack(7),100,&settings,&mut dice,None,Vec2::ZERO);
        assert!(!outlet.due(110),"no reaction is that fast");
        let due=(100..200).find(|tick|outlet.due(*tick)).unwrap();
        assert!((118..=158).contains(&due),"{due}");
        assert!(outlet.release(due,&settings,&mut dice,|_|false).is_none());
        assert!(!outlet.due(due+500),"the decision is gone, not kept for later");
        outlet.propose(attack(7),1000,&settings,&mut dice,None,Vec2::ZERO);
        let due=(1000..1100).find(|tick|outlet.due(*tick)).unwrap();
        assert!(outlet.release(due,&settings,&mut dice,|_|true).is_some());
    }
    #[test]
    fn the_hand_keeps_its_rate_and_its_gap() {
        let (settings,mut dice)=(settings(),Dice::new(2,1));
        let mut outlet=Outlet::default();
        let mut sent=Vec::new();
        for tick in 0..120*60 {
            if tick%3==0 {outlet.propose(attack(tick as u32),tick,&settings,&mut dice,None,Vec2::ZERO);}
            if outlet.release(tick,&settings,&mut dice,|_|true).is_some() {sent.push(tick);}
        }
        assert!((100..=126).contains(&sent.len()),"{} commands in a minute at 120",sent.len());
        assert!(sent.windows(2).all(|pair|pair[1]-pair[0]>=10));
    }
    #[test]
    fn an_order_the_hero_follows_is_not_repeated() {
        let (settings,mut dice)=(settings(),Dice::new(3,1));
        let mut outlet=Outlet::default();
        let to=Vec2::new(Fixed64::from_i32(500),Fixed64::ZERO);
        let queue=HeroCommandQueue {active:Some(HeroCommand::MoveTo {pos:to}),queued:Vec::new()};
        let go=|x:i32|{let at=Vec2::new(Fixed64::from_i32(x),Fixed64::ZERO);
            Wish::Do(Order {input:PlayerInputEnum::MoveTo(MoveTo {target:wire(at),queued:false}),key:Key::Move(at),reaction:100})};
        outlet.propose(go(560),0,&settings,&mut dice,Some(&queue),Vec2::ZERO);
        assert!(outlet.pending.is_none(),"the same place");
        outlet.propose(go(900),0,&settings,&mut dice,Some(&queue),Vec2::ZERO);
        assert!(outlet.pending.is_some());
        outlet.propose(Wish::Stay,1,&settings,&mut dice,Some(&queue),Vec2::ZERO);
        assert!(outlet.pending.is_none(),"it changed its mind back");
    }
}
