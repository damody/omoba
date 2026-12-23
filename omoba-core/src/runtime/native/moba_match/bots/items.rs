//! Desired final inventories, derived from owner data without purchase cursors.
use super::BotRole;
use crate::runtime::native::{comp::{Gold, Inventory, INVENTORY_SLOTS}, item::ItemRegistry,
    shop::preview_buy_item};
use std::collections::{BTreeMap, BTreeSet};

#[derive(Clone, Debug, serde::Serialize, serde::Deserialize)]
#[serde(deny_unknown_fields)]
pub struct BotItemBuild {
    pub role: BotRole,
    /// Ordered final goals, not an imperative list of component purchases.
    pub items: Vec<String>,
    #[serde(default)]
    pub return_to_shop: Option<BotShopReturnPolicy>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub active_use: Option<BotActiveItemPolicy>,
}

/// Opt-in, owner-only thresholds. Zero disables the corresponding resource rule.
#[derive(Clone, Copy, Debug, serde::Serialize, serde::Deserialize)]
#[serde(deny_unknown_fields)]
pub struct BotActiveItemPolicy {
    pub combat_radius: u32,
    pub defend_below_hp_per_mille: u16,
    pub restore_below_mana_per_mille: u16,
    /// Stationary recovery only outside currently disclosed threats. Zero is off.
    #[serde(default)]
    pub channel_below_hp_per_mille: u16,
}

pub(super) struct ActiveItemObservation<'a> {
    pub health: &'a crate::runtime::CProperty,
    pub mana: Option<&'a crate::runtime::ability_runtime::ManaPool>,
    pub shield_raw: i64,
    pub next_attack_bonus_raw: i64,
    pub reduction_active: bool,
    pub sprint_active: bool,
    pub immobilized: bool,
    pub silenced: bool,
    pub attack_windup: bool,
    pub attack_range: omoba_sim::Fixed64,
    /// Own disclosed CollisionRadius; attack reach is edge to edge (E555).
    pub own_radius: omoba_sim::Fixed64,
    /// The owner's hero state, for a charged item's stored uses (v3 `cost.charges`).
    pub hero: Option<&'a crate::runtime::Hero>,
}

impl ActiveItemObservation<'_> {
    /// A charged item (game_processor::item_charge_key) with none of its uses stored: the
    /// authority would reject the use.
    fn out_of_charges(&self, item_id: &str) -> bool {
        self.hero.and_then(|hero| hero.ability_charges.get(&crate::runtime::native::game_processor::item_charge_key(item_id)))
            .is_some_and(|state| state.charges == 0)
    }
}

// ItemUse replaces the current order. Emergency defense may interrupt an
// attack; routine resource recovery and attack preparation must not do so.
#[derive(Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
enum ActiveItemPriority { Shield, Reduction, Escape, Recovery, ChannelRecovery, AttackPreparation, Engage }

/// The v3 bot policy of a shop item's active (`V3_CATALOG_JSON` items[].v3.bot: authored or
/// derived by v3_bot.lua, the same vocabulary as a hero ability's [`super::BotAbilityIntent`]) and
/// the item's own values (a `radius_key` names one). A scripted active (items.dll) has no host
/// effect to read its purpose from, so the bot uses it by this policy.
struct ItemBotPolicy { intent: super::BotAbilityIntent, values: BTreeMap<String, omoba_sim::Fixed64> }

/// Builds the item policies now (world setup), not in the first tick a bot thinks.
pub(crate) fn warm_item_policies() { let _ = item_bot_policies(); }

/// Catalog item id -> its active's bot policy; items whose policy is `none` or names a kind the
/// runtime does not know are absent.
fn item_bot_policies() -> &'static BTreeMap<String, ItemBotPolicy> {
    static POLICIES: std::sync::OnceLock<BTreeMap<String, ItemBotPolicy>> = std::sync::OnceLock::new();
    POLICIES.get_or_init(|| {
        let doc: serde_json::Value = serde_json::from_str(omoba_template_ids::V3_CATALOG_JSON).unwrap_or_default();
        doc["items"].as_array().into_iter().flatten().filter_map(|item| {
            let id = item["id"].as_str()?;
            let mut bot = item["v3"]["bot"].as_object()?.clone();
            // provenance, not part of the intent
            bot.remove("source"); bot.remove("reason");
            let intent = serde_json::from_value(serde_json::Value::Object(bot)).ok()?;
            let values = item["v3"]["values"].as_array().into_iter().flatten().filter_map(|row| Some((row["name"].as_str()?.to_owned(),
                omoba_sim::Fixed64::from_raw(row["raw"].as_array()?.first()?.as_i64()?)))).collect();
            Some((id.to_owned(), ItemBotPolicy { intent, values }))
        }).collect()
    })
}

/// The bot policy of `config`'s active when it is a scripted one.
fn scripted_bot_policy(config:&crate::runtime::native::item::ItemConfig)->Option<&'static ItemBotPolicy> {
    matches!(config.active.as_ref()?,crate::runtime::native::item::ActiveEffect::Scripted {}).then_some(())?;
    item_bot_policies().get(&config.id)
}

fn within(a:omoba_sim::Vec2,b:omoba_sim::Vec2,radius:omoba_sim::Fixed64)->bool {(a-b).length_squared()<=radius*radius}

/// A scripted untargeted active by its bot policy: a fight buff when an enemy hero comes within
/// its threat radius, an area when enough enemies stand in it, a recovery below its thresholds,
/// an untargeted summon near an enemy.
fn scripted_own_priority(bot:&ItemBotPolicy,own:omoba_sim::Vec2,team:u32,seen:&[super::SeenUnit],
    observation:&ActiveItemObservation<'_>)->Option<ActiveItemPriority> {
    use super::BotAbilityIntent as I;
    use omoba_sim::Fixed64;
    let enemy=|u:&&super::SeenUnit,kinds:&[u8],radius:Fixed64| u.team!=team && u.team!=0 && u.hp_raw>0 && kinds.contains(&u.kind) && within(u.position,own,radius);
    let below=|per_mille:u16,current:Fixed64,maximum:Fixed64| per_mille>0 && maximum>Fixed64::ZERO
        && i128::from(current.raw())*1000<i128::from(maximum.raw())*i128::from(per_mille);
    if observation.attack_windup {return None;}
    match &bot.intent {
        I::SelfEngage {threat_radius} => seen.iter().any(|u|enemy(&u,&[1],Fixed64::from_i32(*threat_radius as i32))).then_some(ActiveItemPriority::Engage),
        I::SummonNearEnemy {threat_radius} => seen.iter().any(|u|enemy(&u,&[1,2,3],Fixed64::from_i32(*threat_radius as i32))).then_some(ActiveItemPriority::Engage),
        I::SelfArea {radius_key,min_targets} => {
            let radius=*bot.values.get(radius_key)?;
            (seen.iter().filter(|u|enemy(u,&[1,2,3],radius)).count()>=usize::from(*min_targets).max(1)).then_some(ActiveItemPriority::Engage)
        }
        I::SelfHeal {below_hp_per_mille} => below(*below_hp_per_mille,observation.health.hp,observation.health.mhp).then_some(ActiveItemPriority::Recovery),
        I::SelfRecovery {below_hp_per_mille,below_mana_per_mille,..} => (below(*below_hp_per_mille,observation.health.hp,observation.health.mhp)
            || observation.mana.is_some_and(|pool|below(*below_mana_per_mille,pool.current(),pool.maximum()))).then_some(ActiveItemPriority::Recovery),
        _ => None,
    }
}

/// A scripted unit or point active by its bot policy (`shape`: the catalog target rule's): an
/// enemy unit item on the weakest enemy hero in range; an ally heal on the most hurt allied hero
/// below its threshold; an ally engage on the allied hero nearest a fight; a point area on the
/// enemy hero whose area covers the most enemies (at least `min_targets`); a point summon, line or
/// approach at an enemy in range.
fn scripted_targeted(bot:&ItemBotPolicy,shape:omoba_template_ids::MobaItemTargetShapeConst,own:omoba_sim::Vec2,team:u32,
    seen:&[super::SeenUnit],reach:&dyn Fn(omoba_sim::Vec2)->bool)->Option<(TargetedItemPriority,ActiveItemTarget)> {
    use super::BotAbilityIntent as I;
    use omoba_sim::Fixed64;
    use omoba_template_ids::MobaItemTargetShapeConst as Shape;
    // unit_or_point (巨龍): what its intent aims at, a unit or else a point
    if shape==Shape::UnitOrPoint {
        return scripted_targeted(bot,Shape::Unit,own,team,seen,reach).or_else(||scripted_targeted(bot,Shape::Point,own,team,seen,reach));
    }
    let enemy=|u:&&super::SeenUnit| u.team!=team && u.team!=0 && u.hp_raw>0;
    let hurt=|u:&super::SeenUnit| (i128::from(u.hp_raw)*1000/i128::from(u.max_hp_raw.max(1)),u.canonical_id);
    let weakest_hero=||seen.iter().filter(enemy).filter(|u|u.kind==1 && reach(u.position)).min_by_key(|u|(u.hp_raw,u.canonical_id));
    match (&bot.intent,shape) {
        (I::EnemyUnit|I::EnemyHero,Shape::Unit) => Some((TargetedItemPriority::Offense,ActiveItemTarget::Unit(weakest_hero()?.canonical_id))),
        (I::AllyHeal {below_hp_per_mille}|I::AllyHealOrCleanse {below_hp_per_mille},Shape::Unit) => {
            let target=seen.iter().filter(|u|u.kind==1 && u.team==team && u.hp_raw>0 && u.max_hp_raw>0 && reach(u.position)
                && i128::from(u.hp_raw)*1000<i128::from(u.max_hp_raw)*i128::from(*below_hp_per_mille)).min_by_key(|u|hurt(u))?;
            Some((TargetedItemPriority::AllyHeal,ActiveItemTarget::Unit(target.canonical_id)))
        }
        (I::AllyAnchorUnit {types,min_distance},Shape::Unit) => {
            // disclosed kinds as AllyAnchorPoint's: 2 lane creep, 4 summon or attacking structure, 5/6 other structures
            let wanted=|kind:u8|types.iter().any(|name|match name.as_str() {
                "creep"=>kind==2,"summon"=>kind==4,"building"=>matches!(kind,4|5|6),_=>false});
            let far=Fixed64::from_i32(i32::try_from(*min_distance).ok()?);
            let heroes:Vec<_>=seen.iter().filter(enemy).filter(|u|u.kind==1).collect();
            let (_,target)=seen.iter().filter(|u|u.team==team && u.hp_raw>0 && u.kind!=1 && wanted(u.kind) && reach(u.position)
                && (u.position-own).length_squared()>=far*far)
                .filter_map(|u|heroes.iter().map(|h|(h.position-u.position).length_squared().raw()).min().map(|near|(near,u.canonical_id)))
                .min()?;
            Some((TargetedItemPriority::Offense,ActiveItemTarget::Unit(target)))
        }
        (I::AllyEngage {threat_radius},Shape::Unit) => {
            let radius=Fixed64::from_i32(*threat_radius as i32);
            let target=seen.iter().filter(|u|u.kind==1 && u.team==team && u.hp_raw>0 && reach(u.position) && (u.position-own).length_squared()>Fixed64::ZERO
                && seen.iter().filter(enemy).any(|e|e.kind==1 && within(e.position,u.position,radius))).min_by_key(|u|hurt(u))?;
            Some((TargetedItemPriority::Offense,ActiveItemTarget::Unit(target.canonical_id)))
        }
        (I::EnemyPoint {radius_key,min_targets}|I::GlobalEnemyPoint {radius_key,min_targets},Shape::Point) => {
            let radius=*bot.values.get(radius_key)?;
            let hits:Vec<_>=seen.iter().filter(enemy).filter(|u|matches!(u.kind,1|2|3)).collect();
            let (covered,_,_,at)=hits.iter().filter(|u|u.kind==1 && reach(u.position)).map(|u|{
                let covered=hits.iter().filter(|v|within(v.position,u.position,radius)).count();
                (std::cmp::Reverse(covered),(u.position-own).length_squared().raw(),u.canonical_id,u.position)
            }).min_by_key(|(covered,distance,id,_)|(*covered,*distance,*id))?;
            (covered.0>=usize::from(*min_targets).max(1)).then_some((TargetedItemPriority::Offense,ActiveItemTarget::Point(at)))
        }
        (I::SummonNearEnemy {threat_radius},Shape::Point) => {
            let radius=Fixed64::from_i32(*threat_radius as i32);
            let target=seen.iter().filter(enemy).filter(|u|matches!(u.kind,1|2|3) && within(u.position,own,radius) && reach(u.position))
                .min_by_key(|u|((u.position-own).length_squared().raw(),u.canonical_id))?;
            Some((TargetedItemPriority::Offense,ActiveItemTarget::Point(target.position)))
        }
        (I::EnemyLine {..}|I::EnemyCone {..},Shape::Point) => Some((TargetedItemPriority::Offense,ActiveItemTarget::Point(weakest_hero()?.position))),
        (I::ApproachEnemyPoint {min_distance,..},Shape::Point) => {
            let target=seen.iter().filter(enemy).filter(|u|u.kind==1 && reach(u.position)
                && (u.position-own).length_squared()>Fixed64::from_i32(*min_distance as i32)*Fixed64::from_i32(*min_distance as i32))
                .min_by_key(|u|(u.hp_raw,u.canonical_id))?;
            Some((TargetedItemPriority::Offense,ActiveItemTarget::Point(target.position)))
        }
        _ => None,
    }
}

fn active_policy(role:BotRole,builds:&[BotItemBuild])->Option<BotActiveItemPolicy> {
    let policy=builds.iter().find(|b|b.role==role)?.active_use?;
    ((1..=10_000).contains(&policy.combat_radius) && policy.defend_below_hp_per_mille<=1000
        && policy.restore_below_mana_per_mille<=1000 && policy.channel_below_hp_per_mille<=1000).then_some(policy)
}

/// Emergency owner-only action. No threat/HP threshold is needed to remove
/// actual controls, and no other item is admitted through a stunned-owner gate.
pub(super) fn choose_control_cleanse(role:BotRole,builds:&[BotItemBuild],registry:&ItemRegistry,inventory:&Inventory,
    health:&crate::runtime::CProperty,has_control:bool)->Option<usize> {
    active_policy(role,builds)?;
    if !has_control || health.hp<=omoba_sim::Fixed64::ZERO || health.mhp<=omoba_sim::Fixed64::ZERO{return None;}
    inventory.items().filter_map(|(slot,item)|{
        if !item.cooldown_remaining.is_finite() || item.cooldown_remaining!=0.0{return None;}
        matches!(registry.get(&item.item_id)?.active.as_ref()?,crate::runtime::native::item::ActiveEffect::SelfControlCleanse {}).then_some(slot)
    }).min()
}

pub(super) fn active_input(slot:usize)->crate::runtime::PlayerInput {
    crate::runtime::PlayerInput {action:Some(crate::runtime::PlayerInputEnum::ItemUse(crate::game_proto::ItemUse {
        item_slot:slot as u32,target_pos:None,target_entity:None,point_explicit:None,target_generation:None,owner_entity:None,owner_generation:None,
    }))}
}

/// Returns a normal input slot, never mutates resources or simulates a use.
pub(super) fn choose_active(role: BotRole, builds: &[BotItemBuild], registry: &ItemRegistry,
    inventory: &Inventory, own: omoba_sim::Vec2, team: u32, seen: &[super::SeenUnit],
    observation: &ActiveItemObservation<'_>) -> Option<usize>
{
    use crate::runtime::native::item::ActiveEffect;
    use omoba_sim::Fixed64;
    let policy=active_policy(role,builds)?;
    if team==0
        || observation.health.hp<=Fixed64::ZERO || observation.health.mhp<=Fixed64::ZERO {return None;}
    let threatened=super::disclosed_threat(own,team,seen,policy.combat_radius);
    let defend=threatened && i128::from(observation.health.hp.raw())*1000
        < i128::from(observation.health.mhp.raw())*i128::from(policy.defend_below_hp_per_mille);
    let attack_radius=observation.attack_range.min(Fixed64::from_i32(policy.combat_radius as i32));
    let attack_opportunity=attack_radius>Fixed64::ZERO && seen.iter().any(|u|
        matches!(u.kind,1|2|3) && u.team!=team && u.hp_raw>0
        && crate::runtime::combat_controls::within_attack_reach(own,u.position,attack_radius,observation.own_radius,u.radius));
    inventory.items().filter_map(|(slot,item)| {
        if !item.cooldown_remaining.is_finite() || item.cooldown_remaining!=0.0 || observation.out_of_charges(&item.item_id) {return None;}
        let config=registry.get(&item.item_id)?;
        let effect=config.active.as_ref()?;
        // An unaffordable mana cost would only be rejected by the authority.
        let mana_cost=omoba_template_ids::MOBA_ITEM_CATALOG.iter().find(|entry|entry.id==config.id).map_or(Fixed64::ZERO,|entry|entry.mana_cost);
        if mana_cost>Fixed64::ZERO && observation.mana.is_some_and(|pool|pool.current()<mana_cost) {return None;}
        let priority=match effect {
            ActiveEffect::RestoreMana {..} if !observation.attack_windup && observation.mana.is_some_and(|pool|
                pool.maximum()>Fixed64::ZERO && i128::from(pool.current().raw())*1000
                    < i128::from(pool.maximum().raw())*i128::from(policy.restore_below_mana_per_mille))=>ActiveItemPriority::Recovery,
            ActiveEffect::Shield {..} if defend && observation.shield_raw==0=>ActiveItemPriority::Shield,
            ActiveEffect::DamageReduce {..} if defend && !observation.reduction_active=>ActiveItemPriority::Reduction,
            ActiveEffect::SprintBuff {..} if defend && !observation.immobilized && !observation.sprint_active=>ActiveItemPriority::Escape,
            ActiveEffect::HeadshotNext {..} if attack_opportunity && !observation.attack_windup
                && observation.next_attack_bonus_raw==0=>ActiveItemPriority::AttackPreparation,
            ActiveEffect::ChannelHeal {amount,duration,interval} if !threatened && !observation.silenced
                && !observation.attack_windup && i128::from(observation.health.hp.raw())*1000
                    < i128::from(observation.health.mhp.raw())*i128::from(policy.channel_below_hp_per_mille)
                && (crate::runtime::native::recovery_channel::Spec {amount:*amount,duration:*duration,interval:*interval}).valid()
                =>ActiveItemPriority::ChannelRecovery,
            // Source modifier actives (E336): magic immunity defends; a buff that only regenerates
            // recovers low health, one that only speeds the owner escapes; other buffs open a fight.
            // A pure heal/mana item recovers.
            ActiveEffect::ApplyModifiers {magic_immunity,..} if *magic_immunity>Fixed64::ZERO && defend
                =>ActiveItemPriority::Reduction,
            ActiveEffect::ApplyModifiers {modifiers,..} if !modifiers.is_empty()
                && modifier_purpose(modifiers)==ModifierPurpose::Regeneration && !observation.attack_windup
                && i128::from(observation.health.hp.raw())*1000
                    < i128::from(observation.health.mhp.raw())*i128::from(policy.defend_below_hp_per_mille)
                =>ActiveItemPriority::Recovery,
            ActiveEffect::ApplyModifiers {modifiers,..} if !modifiers.is_empty()
                && modifier_purpose(modifiers)==ModifierPurpose::Movement && defend && !observation.immobilized
                =>ActiveItemPriority::Escape,
            ActiveEffect::ApplyModifiers {modifiers,..} if !modifiers.is_empty()
                && modifier_purpose(modifiers)==ModifierPurpose::Fight && attack_opportunity
                && !observation.attack_windup=>ActiveItemPriority::Engage,
            ActiveEffect::ApplyModifiers {modifiers,heal,..} if modifiers.is_empty() && *heal>Fixed64::ZERO && defend
                =>ActiveItemPriority::Recovery,
            // a scripted untargeted active (items.dll) by its v3 bot policy
            ActiveEffect::Scripted {} if omoba_template_ids::MOBA_ITEM_CATALOG.iter().find(|entry|entry.id==config.id)
                .is_some_and(|entry|entry.target.shape==omoba_template_ids::MobaItemTargetShapeConst::Self_)
                =>scripted_own_priority(scripted_bot_policy(&config)?,own,team,seen,observation)?,
            _=>return None,
        };
        Some((priority,slot))
    }).min().map(|(_,slot)|slot)
}

/// What a modifier active is for, read from its stats (E336): every stat a regeneration, every
/// stat a movement speed, or anything else (damage, attack speed, armor...) for a fight.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum ModifierPurpose { Regeneration, Movement, Fight }

fn modifier_purpose(modifiers:&[crate::runtime::native::item_modifiers::ItemModifier])->ModifierPurpose {
    let stats=||modifiers.iter().flat_map(|m|m.stats.iter().map(|(name,_)|name.as_str()));
    if stats().next().is_some() && stats().all(|name|name.contains("regen")) {ModifierPurpose::Regeneration}
    else if stats().next().is_some() && stats().all(|name|name.contains("movespeed")) {ModifierPurpose::Movement}
    else {ModifierPurpose::Fight}
}

/// The disclosed target of a unit or point active (E336).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(super) enum ActiveItemTarget { Unit(u64), Point(omoba_sim::Vec2) }

#[derive(Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
enum TargetedItemPriority { AllyHeal, Offense }

/// Unit and point actives (E336), after the owner's own actives: a heal on the most injured allied
/// hero in range below the defend threshold; an enemy unit item (damage, control) on the weakest
/// disclosed enemy hero in range; a point area centred on the disclosed enemy hero in range that
/// covers the most enemies. Range and team come from the catalog target rule; only disclosed units.
pub(super) fn choose_targeted_active(role: BotRole, builds: &[BotItemBuild], registry: &ItemRegistry,
    inventory: &Inventory, own: omoba_sim::Vec2, team: u32, seen: &[super::SeenUnit],
    observation: &ActiveItemObservation<'_>) -> Option<(usize, ActiveItemTarget)>
{
    use crate::runtime::native::item::ActiveEffect;
    use omoba_sim::Fixed64;
    let policy=active_policy(role,builds)?;
    if team==0 || observation.attack_windup
        || observation.health.hp<=Fixed64::ZERO || observation.health.mhp<=Fixed64::ZERO {return None;}
    let injured=|u:&super::SeenUnit| u.max_hp_raw>0
        && i128::from(u.hp_raw)*1000<i128::from(u.max_hp_raw)*i128::from(policy.defend_below_hp_per_mille);
    let enemy=|u:&&super::SeenUnit| u.team!=team && u.team!=0 && u.hp_raw>0;
    inventory.items().filter_map(|(slot,item)| {
        if !item.cooldown_remaining.is_finite() || item.cooldown_remaining!=0.0 || observation.out_of_charges(&item.item_id) {return None;}
        let config=registry.get(&item.item_id)?;
        let effect=config.active.as_ref()?;
        let entry=omoba_template_ids::MOBA_ITEM_CATALOG.iter().find(|entry|entry.id==config.id)?;
        if entry.mana_cost>Fixed64::ZERO && observation.mana.is_some_and(|pool|pool.current()<entry.mana_cost) {return None;}
        let range=entry.target.range;
        let reach=|position:omoba_sim::Vec2| range<=Fixed64::ZERO || (position-own).length_squared()<=range*range;
        match effect {
            ActiveEffect::UnitHeal {..}=>{
                let target=seen.iter().filter(|u|u.kind==1 && u.team==team && u.hp_raw>0 && injured(u) && reach(u.position))
                    .min_by_key(|u|(i128::from(u.hp_raw)*1000/i128::from(u.max_hp_raw),u.canonical_id))?;
                Some((TargetedItemPriority::AllyHeal,slot,ActiveItemTarget::Unit(target.canonical_id)))
            }
            ActiveEffect::UnitHex {..}=>{
                let target=seen.iter().filter(enemy).filter(|u|u.kind==1 && reach(u.position))
                    .min_by_key(|u|(u.hp_raw,u.canonical_id))?;
                Some((TargetedItemPriority::Offense,slot,ActiveItemTarget::Unit(target.canonical_id)))
            }
            ActiveEffect::PointNova {radius,..}=>{
                let hits:Vec<_>=seen.iter().filter(enemy).filter(|u|matches!(u.kind,1|2|3)).collect();
                let center=hits.iter().filter(|u|u.kind==1 && reach(u.position)).map(|u|{
                    let covered=hits.iter().filter(|v|(v.position-u.position).length_squared()<=*radius**radius).count();
                    (std::cmp::Reverse(covered),(u.position-own).length_squared().raw(),u.canonical_id,u.position)
                }).min_by_key(|(covered,distance,id,_)|(*covered,*distance,*id))?;
                Some((TargetedItemPriority::Offense,slot,ActiveItemTarget::Point(center.3)))
            }
            // a scripted unit or point active (items.dll) by its v3 bot policy
            ActiveEffect::Scripted {}=>{
                let (priority,target)=scripted_targeted(scripted_bot_policy(&config)?,entry.target.shape,own,team,seen,&reach)?;
                Some((priority,slot,target))
            }
            _=>None,
        }
    }).min_by_key(|(priority,slot,_)|(*priority,*slot)).map(|(_,slot,target)|(slot,target))
}

/// ItemUse for a unit (index and life generation of the disclosed unit) or an explicit point.
pub(super) fn targeted_input(slot:usize,target:ActiveItemTarget)->Option<crate::runtime::PlayerInput> {
    let (target_entity,target_generation,target_pos,point_explicit)=match target {
        ActiveItemTarget::Unit(id)=>(Some(id as u32),Some((id>>32) as u32).filter(|generation|*generation!=0),None,None),
        ActiveItemTarget::Point(point)=>{
            let (x,y)=(i32::try_from(point.x.raw()).ok()?,i32::try_from(point.y.raw()).ok()?);
            (None,None,Some(crate::runtime::Vec2I {x,y}),Some(true))
        }
    };
    Some(crate::runtime::PlayerInput {action:Some(crate::runtime::PlayerInputEnum::ItemUse(crate::game_proto::ItemUse {
        item_slot:u32::try_from(slot).ok()?,target_pos,target_entity,point_explicit,target_generation,owner_entity:None,owner_generation:None,
    }))})
}

#[derive(Clone, Copy, Debug, serde::Serialize, serde::Deserialize)]
#[serde(deny_unknown_fields)]
pub struct BotShopReturnPolicy {
    pub min_gold: u32,
    pub threat_radius: u32,
}

pub(super) fn validate(builds: &[BotItemBuild]) -> Result<(), &'static str> {
    if builds.len()>5 {return Err("at most five bot item builds");}
    let mut roles=BTreeSet::new();
    for build in builds {
        if build.active_use.is_some_and(|p| !(1..=10_000).contains(&p.combat_radius)
            || p.defend_below_hp_per_mille>1000 || p.restore_below_mana_per_mille>1000 || p.channel_below_hp_per_mille>1000) {
            return Err("bot active item policy requires radius 1..10000 and thresholds 0..1000");
        }
        if build.return_to_shop.is_some_and(|p|p.min_gold==0 || p.min_gold>i32::MAX as u32
            || !(1..=10_000).contains(&p.threat_radius)) {
            return Err("bot shop return requires positive i32 balance threshold and threat radius 1..10000");
        }
        if !roles.insert(build.role) {return Err("duplicate bot item build role");}
        if build.items.is_empty() || build.items.len()>INVENTORY_SLOTS {
            return Err("bot item build requires one to six final items");
        }
        if build.items.iter().any(|id| !omoba_template_ids::MOBA_ITEM_CATALOG.iter().any(|i|i.id==id)) {
            return Err("unknown compiled bot item goal");
        }
        // Bots buy only what the shop sells; engine fixtures are never a goal (E155).
        if !cfg!(any(test, feature = "test-support")) && build.items.iter()
            .any(|id| omoba_template_ids::MOBA_ITEM_CATALOG.iter().any(|i|i.id==id && !i.in_shop())) {
            return Err("bot item goal is a test_only fixture");
        }
    }
    Ok(())
}

/// Pre-match only: reject declared priorities that exhaust six slots before a
/// recipe can be assembled. Do not run this simulation on the Bot hot path.
pub(super) fn validate_feasible(builds: &[BotItemBuild]) -> Result<(), &'static str> {
    validate(builds)?;
    let registry=ItemRegistry::generated_moba();
    for build in builds {
        let mut inventory=Inventory::new();
        let mut complete=false;
        for _ in 0..4096 {
            let mut available=BTreeMap::new();
            for (_,item) in inventory.items() {*available.entry(item.item_id.clone()).or_insert(0)+=1;}
            if build.items.iter().all(|id|take(&mut available,id)) {complete=true;break;}
            let mut gold=Gold(i32::MAX);
            let id=choose_purchase(build.role,std::slice::from_ref(build),&registry,&inventory,&gold)
                .ok_or("bot item priorities cannot assemble final inventory in six slots")?;
            crate::runtime::native::shop::buy_item(&registry,&mut inventory,&mut gold,&id)
                .map_err(|_|"bot item build cannot be purchased")?;
        }
        if !complete {return Err("bot item build exceeds bounded purchase planning budget");}
    }
    Ok(())
}

fn take(available: &mut BTreeMap<String,usize>, id: &str) -> bool {
    if let Some(count)=available.get_mut(id) {
        if *count>0 {*count-=1;return true;}
    }
    false
}

/// Caller must also have an affordable pending purchase. Unknown opponents are
/// never looked up: absence of disclosed threats is not a safety guarantee.
pub(super) fn may_recall(role:BotRole,builds:&[BotItemBuild],gold:&Gold,
    own:omoba_sim::Vec2,home:omoba_sim::Vec2,team:u32,seen:&[super::SeenUnit]) -> bool {
    let Some(policy)=builds.iter().find(|b|b.role==role).and_then(|b|b.return_to_shop) else {return false;};
    let Ok(threshold)=i32::try_from(policy.min_gold) else {return false;};
    let radius=omoba_sim::Fixed64::from_i32(crate::runtime::native::shop::MOBA_SHOP_RADIUS);
    gold.0>=threshold && (own-home).length_squared()>radius*radius
        && !super::disclosed_threat(own,team,seen,policy.threat_radius)
}

fn missing_purchase(registry: &ItemRegistry, available: &mut BTreeMap<String,usize>,
    id: &str, visiting: &mut BTreeSet<String>) -> Option<String>
{
    // Defensive cycle rejection also bounds recursion by catalog size.
    if !visiting.insert(id.into()) {return None;}
    let item=registry.get(id)?;
    for component in &item.recipe {
        if !take(available,component) {
            return missing_purchase(registry,available,component,visiting);
        }
    }
    Some(id.into())
}

pub(super) fn choose_purchase(role: BotRole, builds: &[BotItemBuild], registry: &ItemRegistry,
    inventory: &Inventory, gold: &Gold) -> Option<String>
{
    let build=builds.iter().find(|b|b.role==role)?;
    let mut available=BTreeMap::new();
    for (_,item) in inventory.items() {*available.entry(item.item_id.clone()).or_insert(0)+=1;}
    // Reserve ALL already satisfied final goals, including later ones. Recipe
    // components must not repeatedly consume and repurchase completed goals.
    let mut missing=Vec::new();
    for goal in &build.items {if !take(&mut available,goal) {missing.push(goal);}}
    let goal=missing.first()?;
    let purchase=missing_purchase(registry,&mut available,goal,&mut BTreeSet::new())?;
    // Respect declared priority: insufficient balance/capacity never triggers
    // sales or skipping to a cheaper later goal. Formal authority may still deny.
    preview_buy_item(registry,inventory,gold,&purchase).ok()?;
    Some(purchase)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::runtime::native::{comp::ItemInstance, shop::buy_item};
    fn build(items: &[&str]) -> Vec<BotItemBuild> {
        vec![BotItemBuild {role:BotRole::Carry,items:items.iter().map(|s|(*s).into()).collect(),return_to_shop:None,active_use:None}]
    }
    /// E336: unit and point shop actives target disclosed units by their catalog rule, and the
    /// modifier actives are used by what their stats do.
    #[test]
    fn shop_unit_point_and_modifier_actives_choose_disclosed_targets_e333() {
        use omoba_sim::{Fixed64,Vec2};
        use crate::runtime::CProperty;
        use super::super::SeenUnit;
        let registry=ItemRegistry::generated_moba();
        let health=|hp:i32|CProperty {hp:Fixed64::from_i32(hp),mhp:Fixed64::from_i32(100),
            msd:Fixed64::ZERO,def_physic:Fixed64::ZERO,def_magic:Fixed64::ZERO};
        let full=health(100);
        let low=health(20);
        fn observation(health:&CProperty)->ActiveItemObservation<'_> {
            ActiveItemObservation {health,mana:None,shield_raw:0,next_attack_bonus_raw:0,reduction_active:false,
                sprint_active:false,immobilized:false,silenced:false,attack_windup:false,attack_range:Fixed64::from_i32(500),own_radius:Fixed64::ZERO,hero:None}
        }
        let unit=|id:u64,x:i32,team:u32,kind:u8,hp:i64|SeenUnit {canonical_id:id,position:Vec2::new(Fixed64::from_i32(x),Fixed64::ZERO),
            team,kind,owner_player_id:0,hp_raw:hp,max_hp_raw:1000,threat:Fixed64::ZERO,radius:Fixed64::ZERO};
        let policy=BotActiveItemPolicy {combat_radius:700,defend_below_hp_per_mille:500,restore_below_mana_per_mille:0,channel_below_hp_per_mille:0};
        let holding=|id:&str|{
            // Recipe items are assembled through the planner, component by component.
            let goal=build(&[id]);let mut inventory=Inventory::new();let mut gold=Gold(100_000);
            while let Some(next)=choose_purchase(BotRole::Carry,&goal,&registry,&inventory,&gold) {buy_item(&registry,&mut inventory,&mut gold,&next).unwrap();}
            inventory};
        let mut builds=build(&["blowgun"]);builds[0].active_use=Some(policy);
        let targeted=|item:&str,seen:&[SeenUnit],health:&CProperty|
            choose_targeted_active(BotRole::Carry,&builds,&registry,&holding(item),Vec2::ZERO,1,seen,&observation(health));
        let own=|item:&str,seen:&[SeenUnit],health:&CProperty|
            choose_active(BotRole::Carry,&builds,&registry,&holding(item),Vec2::ZERO,1,seen,&observation(health));
        // Enemy unit: the weakest enemy hero in the catalog range (700); creeps and far heroes are not targets.
        let seen=[unit(5,600,2,1,900),unit(6,650,2,1,400),unit(7,300,2,2,10),unit(8,900,2,1,1)];
        assert_eq!(targeted("blowgun",&seen,&full),Some((0,ActiveItemTarget::Unit(6))));
        assert!(targeted("blowgun",&seen[2..3],&full).is_none());
        // Point area: centred on the enemy hero whose radius covers the most enemies.
        let seen=[unit(5,100,2,1,900),unit(6,500,2,1,900),unit(7,550,2,2,900),unit(9,520,2,2,900)];
        assert_eq!(targeted("napalm_bomb",&seen,&full),Some((0,ActiveItemTarget::Point(Vec2::new(Fixed64::from_i32(500),Fixed64::ZERO)))));
        // Ally heal: the most injured allied hero in range below the defend threshold, the owner included.
        let seen=[unit(1,0,1,1,450),unit(2,300,1,1,200),unit(3,900,1,1,10),unit(4,100,2,1,10)];
        assert_eq!(targeted("izuminokami_kanesada",&seen,&full),Some((0,ActiveItemTarget::Unit(2))));
        assert!(targeted("izuminokami_kanesada",&[unit(2,300,1,1,900)],&full).is_none());
        // Modifier actives by purpose: magic immunity defends; regeneration recovers low health;
        // movement escapes a threat at low health.
        let threat=[unit(5,100,2,1,900)];
        assert_eq!(own("perceive_wine",&threat,&low),Some(0));
        assert!(own("perceive_wine",&threat,&full).is_none());
        assert_eq!(own("the_poketto_of_meiso",&[],&low),Some(0));
        assert!(own("the_poketto_of_meiso",&[],&full).is_none());
        assert_eq!(own("sake",&threat,&low),Some(0));
        // The input names the unit by index and life generation, a point explicitly.
        let input=targeted_input(2,ActiveItemTarget::Unit((3u64<<32)|17)).unwrap();
        let Some(crate::runtime::PlayerInputEnum::ItemUse(item))=input.action else {panic!("item use")};
        assert_eq!((item.item_slot,item.target_entity,item.target_generation,item.point_explicit),(2,Some(17),Some(3),None));
    }
    /// Scripted shop actives (items.dll) are used by their v3 bot policy (E: cover7's scripted
    /// actives were never used): a self engage item when an enemy hero comes near, an enemy unit
    /// item on the weakest enemy hero in range, a point area where it covers the most enemies.
    #[test]
    fn scripted_actives_follow_their_v3_bot_policy() {
        use omoba_sim::{Fixed64,Vec2};
        use crate::runtime::CProperty;
        use super::super::{BotAbilityIntent as I, SeenUnit};
        use omoba_template_ids::MobaItemTargetShapeConst as Shape;
        let registry=ItemRegistry::generated_moba();
        let health=CProperty {hp:Fixed64::from_i32(100),mhp:Fixed64::from_i32(100),msd:Fixed64::ZERO,def_physic:Fixed64::ZERO,def_magic:Fixed64::ZERO};
        let observation=ActiveItemObservation {health:&health,mana:None,shield_raw:0,next_attack_bonus_raw:0,reduction_active:false,
            sprint_active:false,immobilized:false,silenced:false,attack_windup:false,attack_range:Fixed64::from_i32(500),own_radius:Fixed64::ZERO,hero:None};
        let mut builds=build(&["blowgun"]);
        builds[0].active_use=Some(BotActiveItemPolicy {combat_radius:700,defend_below_hp_per_mille:500,restore_below_mana_per_mille:0,channel_below_hp_per_mille:0});
        let unit=|id:u64,x:i32,team:u32,kind:u8,hp:i64|SeenUnit {canonical_id:id,position:Vec2::new(Fixed64::from_i32(x),Fixed64::ZERO),
            team,kind,owner_player_id:0,hp_raw:hp,max_hp_raw:1000,threat:Fixed64::ZERO,radius:Fixed64::ZERO};
        // a scripted catalog item whose policy and target rule match
        let find=|shape:Shape,kind:&dyn Fn(&I)->bool|omoba_template_ids::MOBA_ITEM_CATALOG.iter().find(|entry| entry.target.shape==shape
            && registry.get(entry.id).and_then(|config|scripted_bot_policy(&config)).is_some_and(|bot|kind(&bot.intent))
            && (shape==Shape::Self_ || entry.target.range>=Fixed64::from_i32(300)))
            .map(|entry|entry.id).expect("a scripted item with this bot policy");
        let holding=|id:&str|{let mut inventory=Inventory::new();inventory.slots[3]=Some(ItemInstance {item_id:id.into(),cooldown_remaining:0.0});inventory};
        // self engage: only with an enemy hero within its threat radius
        let engage=find(Shape::Self_,&|intent|matches!(intent,I::SelfEngage {..}));
        let I::SelfEngage {threat_radius}=registry.get(engage).and_then(|config|scripted_bot_policy(&config)).unwrap().intent else {unreachable!()};
        let own=|seen:&[SeenUnit]|choose_active(BotRole::Carry,&builds,&registry,&holding(engage),Vec2::ZERO,1,seen,&observation);
        assert_eq!(own(&[unit(5,threat_radius as i32-10,2,1,900)]),Some(3), "{engage}");
        assert!(own(&[unit(5,threat_radius as i32+10,2,1,900)]).is_none(), "{engage}: no hero near");
        assert!(own(&[unit(5,10,2,2,900)]).is_none(), "{engage}: a creep is no fight");
        // enemy unit: the weakest enemy hero in range
        let strike=find(Shape::Unit,&|intent|matches!(intent,I::EnemyUnit|I::EnemyHero));
        let targeted=|item:&str,seen:&[SeenUnit]|choose_targeted_active(BotRole::Carry,&builds,&registry,&holding(item),Vec2::ZERO,1,seen,&observation);
        assert_eq!(targeted(strike,&[unit(5,200,2,1,900),unit(6,250,2,1,400),unit(7,100,2,2,10)]),Some((3,ActiveItemTarget::Unit(6))), "{strike}");
        assert!(targeted(strike,&[unit(7,100,2,2,10)]).is_none(), "{strike}: no hero");
        // a point area: centred where it covers the most enemies
        if let Some(area)=omoba_template_ids::MOBA_ITEM_CATALOG.iter().find(|entry|entry.target.shape==Shape::Point && entry.target.range>=Fixed64::from_i32(300)
            && registry.get(entry.id).and_then(|config|scripted_bot_policy(&config)).is_some_and(|bot|matches!(bot.intent,I::EnemyPoint {min_targets:1,..})))
            .map(|entry|entry.id) {
            assert!(matches!(targeted(area,&[unit(5,250,2,1,900)]),Some((3,ActiveItemTarget::Point(_)))), "{area}");
            assert!(targeted(area,&[]).is_none(), "{area}: nothing to hit");
        }
    }

    #[test]
    fn bot_self_cleanse_selector_requires_opt_in_ready_typed_item_and_living_controlled_owner() {
        use omoba_sim::Fixed64;
        let registry=ItemRegistry::generated_moba();let mut health=crate::runtime::CProperty{hp:Fixed64::from_i32(100),mhp:Fixed64::from_i32(100),msd:Fixed64::ZERO,def_physic:Fixed64::ZERO,def_magic:Fixed64::ZERO};
        let mut builds=build(&["moba_guard_charm","moba_purification_charm"]);let mut inventory=Inventory::default();
        inventory.slots[0]=Some(ItemInstance{item_id:"moba_guard_charm".into(),cooldown_remaining:0.});
        inventory.slots[2]=Some(ItemInstance{item_id:"moba_purification_charm".into(),cooldown_remaining:0.});
        let decide=|b:&[BotItemBuild],i:&Inventory,h:&crate::runtime::CProperty,controlled|choose_control_cleanse(BotRole::Carry,b,&registry,i,h,controlled);
        assert!(decide(&builds,&inventory,&health,true).is_none());builds[0].active_use=Some(BotActiveItemPolicy{combat_radius:700,defend_below_hp_per_mille:0,restore_below_mana_per_mille:0,channel_below_hp_per_mille:0});
        assert_eq!(decide(&builds,&inventory,&health,true),Some(2));assert!(decide(&builds,&inventory,&health,false).is_none());
        for cd in [1.,-1.,f32::NAN,f32::INFINITY]{inventory.slots[2].as_mut().unwrap().cooldown_remaining=cd;assert!(decide(&builds,&inventory,&health,true).is_none());}inventory.slots[2].as_mut().unwrap().cooldown_remaining=0.;
        inventory.slots[1]=inventory.slots[2].clone();assert_eq!(decide(&builds,&inventory,&health,true),Some(1));inventory.slots[1]=None;
        health.hp=Fixed64::ZERO;assert!(decide(&builds,&inventory,&health,true).is_none());health.hp=Fixed64::from_i32(100);
        builds[0].active_use.as_mut().unwrap().combat_radius=0;assert!(decide(&builds,&inventory,&health,true).is_none());builds[0].active_use.as_mut().unwrap().combat_radius=700;
        inventory.slots[2].as_mut().unwrap().item_id="unknown_item".into();assert!(decide(&builds,&inventory,&health,true).is_none());
    }

    #[test]
    fn bot_channel_item_policy_legacy_disabled_strict_and_bounded() {
        let legacy=r#"{"combat_radius":700,"defend_below_hp_per_mille":500,"restore_below_mana_per_mille":0}"#;
        let policy:BotActiveItemPolicy=serde_json::from_str(legacy).unwrap();assert_eq!(policy.channel_below_hp_per_mille,0);
        let mut builds=build(&["moba_recovery_charm"]);builds[0].active_use=Some(policy);
        assert!(validate(&builds).is_ok());
        for value in [0,1,600,1000] {builds[0].active_use.as_mut().unwrap().channel_below_hp_per_mille=value;assert!(validate(&builds).is_ok());assert!(active_policy(BotRole::Carry,&builds).is_some());}
        builds[0].active_use.as_mut().unwrap().channel_below_hp_per_mille=1001;
        assert!(validate(&builds).is_err());assert!(active_policy(BotRole::Carry,&builds).is_none());
        for extra in [r#", "channel_below_hp_per_mille":-1"#,r#", "channel_below_hp_per_mille":0.5"#,r#", "hidden_threat":true"#] {
            assert!(serde_json::from_str::<BotActiveItemPolicy>(&format!("{}{}{}",&legacy[..legacy.len()-1],extra,"}")).is_err());
        }
    }
    #[test]
    fn bot_channel_item_selector_public_threat_controls_windup_resources_spec_and_order() {
        use omoba_sim::{Fixed64,Vec2};use crate::runtime::CProperty;
        let mut registry=ItemRegistry::generated_moba();let mut inventory=Inventory::new();
        for id in ["moba_recovery_charm","moba_recovery_charm"] {buy_item(&registry,&mut inventory,&mut Gold(2000),id).unwrap();}
        let health=CProperty{hp:Fixed64::from_i32(40),mhp:Fixed64::from_i32(100),msd:Fixed64::ZERO,def_physic:Fixed64::ZERO,def_magic:Fixed64::ZERO};
        let boundary=CProperty{hp:Fixed64::from_i32(60),mhp:Fixed64::from_i32(100),msd:Fixed64::ZERO,def_physic:Fixed64::ZERO,def_magic:Fixed64::ZERO};
        let mut observation=ActiveItemObservation{health:&health,mana:None,shield_raw:0,next_attack_bonus_raw:0,reduction_active:false,sprint_active:false,immobilized:false,silenced:false,attack_windup:false,attack_range:Fixed64::from_i32(500),own_radius:Fixed64::ZERO,hero:None};
        let mut builds=build(&["moba_recovery_charm"]);builds[0].active_use=Some(BotActiveItemPolicy{combat_radius:700,defend_below_hp_per_mille:500,restore_below_mana_per_mille:0,channel_below_hp_per_mille:0});
        let choose=|builds:&[BotItemBuild],registry:&ItemRegistry,inventory:&Inventory,observation:&ActiveItemObservation<'_>,seen:&[super::super::SeenUnit]|choose_active(BotRole::Carry,builds,registry,inventory,Vec2::ZERO,1,seen,observation);
        assert!(choose(&builds,&registry,&inventory,&observation,&[]).is_none());builds[0].active_use.as_mut().unwrap().channel_below_hp_per_mille=600;
        let before=serde_json::to_value(&inventory).unwrap();assert_eq!(choose(&builds,&registry,&inventory,&observation,&[]),Some(0));assert_eq!(serde_json::to_value(&inventory).unwrap(),before);
        let enemy=super::super::SeenUnit{canonical_id:2,position:Vec2::new(Fixed64::from_i32(700),Fixed64::ZERO),team:2,kind:1,owner_player_id:2,hp_raw:1,max_hp_raw:100,threat:Fixed64::ZERO,radius:Fixed64::ZERO};
        assert!(choose(&builds,&registry,&inventory,&observation,&[enemy]).is_none());
        for unit in [super::super::SeenUnit{position:Vec2::new(Fixed64::from_raw(700*1024+1),Fixed64::ZERO),..enemy},super::super::SeenUnit{team:1,..enemy},super::super::SeenUnit{team:0,..enemy},super::super::SeenUnit{hp_raw:0,..enemy}] {assert_eq!(choose(&builds,&registry,&inventory,&observation,&[unit]),Some(0));}
        observation.silenced=true;assert!(choose(&builds,&registry,&inventory,&observation,&[]).is_none());observation.silenced=false;
        observation.attack_windup=true;assert!(choose(&builds,&registry,&inventory,&observation,&[]).is_none());observation.attack_windup=false;
        observation.immobilized=true;assert_eq!(choose(&builds,&registry,&inventory,&observation,&[]),Some(0));observation.immobilized=false;
        observation.health=&boundary;assert!(choose(&builds,&registry,&inventory,&observation,&[]).is_none());observation.health=&health;
        for cd in [1.0,-1.0,f32::NAN,f32::INFINITY] {inventory.slots[0].as_mut().unwrap().cooldown_remaining=cd;assert_eq!(choose(&builds,&registry,&inventory,&observation,&[]),Some(1));}
        inventory.slots[0].as_mut().unwrap().cooldown_remaining=0.0;
        // a charged item with no use stored is skipped; one stored use is enough
        let mut charged=crate::runtime::Hero::default();
        charged.prime_charges(&crate::runtime::native::game_processor::item_charge_key("moba_recovery_charm"),2,Fixed64::from_i32(40),0);
        observation.hero=Some(&charged);assert!(choose(&builds,&registry,&inventory,&observation,&[]).is_none());
        let mut stored=charged.clone();stored.tick_cooldowns(Fixed64::from_i32(40));
        observation.hero=Some(&stored);assert_eq!(choose(&builds,&registry,&inventory,&observation,&[]),Some(0));observation.hero=None;
        let mut arbitrary=(*registry.get("moba_recovery_charm").unwrap()).clone();arbitrary.id="arbitrary_channel".into();registry.items.insert(arbitrary.id.clone(),std::sync::Arc::new(arbitrary.clone()));
        inventory.slots[0].as_mut().unwrap().item_id=arbitrary.id.clone();assert_eq!(choose(&builds,&registry,&inventory,&observation,&[]),Some(0));
        arbitrary.active=Some(crate::runtime::native::item::ActiveEffect::ChannelHeal{amount:Fixed64::ONE,duration:Fixed64::ONE,interval:Fixed64::ZERO});registry.items.insert(arbitrary.id.clone(),std::sync::Arc::new(arbitrary));
        assert_eq!(choose(&builds,&registry,&inventory,&observation,&[]),Some(1));
        builds[0].active_use.as_mut().unwrap().channel_below_hp_per_mille=1001;assert!(choose(&builds,&registry,&inventory,&observation,&[]).is_none());
    }
    #[test]
    fn role_bot_active_items_generated_kinds_owner_thresholds_and_safe_skip() {
        use omoba_sim::{Fixed64,Vec2};
        use crate::runtime::{CProperty,ability_runtime::ManaPool};
        let registry=ItemRegistry::generated_moba();
        let health=CProperty {hp:Fixed64::from_i32(20),mhp:Fixed64::from_i32(100),
            msd:Fixed64::ZERO,def_physic:Fixed64::ZERO,def_magic:Fixed64::ZERO};
        let mana=ManaPool::new(Fixed64::from_i32(10),Fixed64::from_i32(100)).unwrap();
        let enemy=super::super::SeenUnit {canonical_id:2,position:Vec2::ZERO,team:2,kind:1,
            owner_player_id:2,hp_raw:1024,max_hp_raw:1024,threat:Fixed64::ZERO,radius:Fixed64::ZERO};
        let mut observation=ActiveItemObservation {health:&health,mana:Some(&mana),shield_raw:0,
            next_attack_bonus_raw:0,reduction_active:false,sprint_active:false,immobilized:false,silenced:false,
            attack_windup:false,attack_range:Fixed64::from_i32(500),own_radius:Fixed64::ZERO,hero:None};
        for id in ["moba_guard_charm","moba_stride_charm","moba_mana_charm","moba_ward_charm","moba_strike_charm"] {
            let mut builds=build(&[id]);
            let mut inventory=Inventory::new();
            buy_item(&registry,&mut inventory,&mut Gold(2000),id).unwrap();
            assert!(choose_active(BotRole::Carry,&builds,&registry,&inventory,Vec2::ZERO,1,&[enemy],&observation).is_none());
            builds[0].active_use=Some(BotActiveItemPolicy {combat_radius:1000,
                defend_below_hp_per_mille:500,restore_below_mana_per_mille:300,channel_below_hp_per_mille:0});
            assert_eq!(choose_active(BotRole::Carry,&builds,&registry,&inventory,Vec2::ZERO,1,&[enemy],&observation),Some(0));
            if id!="moba_mana_charm" {
                assert!(choose_active(BotRole::Carry,&builds,&registry,&inventory,Vec2::ZERO,1,&[],&observation).is_none());
                assert!(choose_active(BotRole::Carry,&builds,&registry,&inventory,Vec2::ZERO,1,&[super::super::SeenUnit {hp_raw:0,..enemy}],&observation).is_none());
            }
            for cooldown in [1.0,-1.0,f32::NAN,f32::INFINITY] {
                inventory.slots[0].as_mut().unwrap().cooldown_remaining=cooldown;
                assert!(choose_active(BotRole::Carry,&builds,&registry,&inventory,Vec2::ZERO,1,&[enemy],&observation).is_none());
            }
            inventory.slots[0].as_mut().unwrap().cooldown_remaining=0.0;
            observation.shield_raw=1;observation.next_attack_bonus_raw=1;
            observation.reduction_active=true;observation.sprint_active=true;observation.mana=None;
            assert!(choose_active(BotRole::Carry,&builds,&registry,&inventory,Vec2::ZERO,1,&[enemy],&observation).is_none());
            observation.shield_raw=0;observation.next_attack_bonus_raw=0;
            observation.reduction_active=false;observation.sprint_active=false;observation.mana=Some(&mana);
            if id=="moba_stride_charm" {observation.immobilized=true;}
            if matches!(id,"moba_strike_charm"|"moba_mana_charm") {observation.attack_windup=true;}
            if observation.immobilized || observation.attack_windup {
                assert!(choose_active(BotRole::Carry,&builds,&registry,&inventory,Vec2::ZERO,1,&[enemy],&observation).is_none());
            }
            observation.immobilized=false;observation.attack_windup=false;
            builds[0].active_use.as_mut().unwrap().combat_radius=0;
            assert!(validate(&builds).is_err());
        }
    }
    #[test]
    fn role_bot_active_items_defense_precedes_recovery_and_windup_preserves_routine_order() {
        use omoba_sim::{Fixed64,Vec2};
        use crate::runtime::{CProperty,ability_runtime::ManaPool};
        let registry=ItemRegistry::generated_moba();
        let health=CProperty {hp:Fixed64::from_i32(20),mhp:Fixed64::from_i32(100),
            msd:Fixed64::ZERO,def_physic:Fixed64::ZERO,def_magic:Fixed64::ZERO};
        let mana=ManaPool::new(Fixed64::from_i32(10),Fixed64::from_i32(100)).unwrap();
        let enemy=super::super::SeenUnit {canonical_id:2,position:Vec2::ZERO,team:2,kind:1,
            owner_player_id:2,hp_raw:1024,max_hp_raw:1024,threat:Fixed64::ZERO,radius:Fixed64::ZERO};
        for ids in [vec!["moba_mana_charm","moba_guard_charm","moba_ward_charm","moba_stride_charm"],
            vec!["moba_stride_charm","moba_ward_charm","moba_guard_charm","moba_mana_charm"]] {
            let mut builds=build(&ids);
            builds[0].active_use=Some(BotActiveItemPolicy {combat_radius:700,
                defend_below_hp_per_mille:500,restore_below_mana_per_mille:300,channel_below_hp_per_mille:0});
            let mut inventory=Inventory::new();
            for id in &ids {buy_item(&registry,&mut inventory,&mut Gold(2000),id).unwrap();}
            let before=serde_json::to_value(&inventory).unwrap();
            let mut observation=ActiveItemObservation {health:&health,mana:Some(&mana),shield_raw:0,
                next_attack_bonus_raw:0,reduction_active:false,sprint_active:false,immobilized:false,silenced:false,
                attack_windup:true,attack_range:Fixed64::from_i32(500),own_radius:Fixed64::ZERO,hero:None};
            let choose=|obs:&ActiveItemObservation<'_>,seen:&[super::super::SeenUnit]| {
                choose_active(BotRole::Carry,&builds,&registry,&inventory,Vec2::ZERO,1,seen,obs)
                    .map(|slot|inventory.slots[slot].as_ref().unwrap().item_id.as_str())
            };
            assert_eq!(choose(&observation,&[enemy]),Some("moba_guard_charm"));
            observation.shield_raw=1;
            assert_eq!(choose(&observation,&[enemy]),Some("moba_ward_charm"));
            observation.reduction_active=true;
            assert_eq!(choose(&observation,&[enemy]),Some("moba_stride_charm"));
            observation.sprint_active=true;
            assert_eq!(choose(&observation,&[enemy]),None);
            observation.attack_windup=false;
            assert_eq!(choose(&observation,&[enemy]),Some("moba_mana_charm"));
            assert_eq!(choose(&observation,&[]),Some("moba_mana_charm"));
            observation.attack_windup=true;
            assert_eq!(choose(&observation,&[]),None);
            assert_eq!(serde_json::to_value(&inventory).unwrap(),before);
        }
    }

    #[test]
    fn role_bot_items_buy_duplicate_materials_combine_and_stop_without_cursor() {
        let registry=ItemRegistry::generated_moba();
        let builds=build(&["moba_greatsword","moba_boots"]);
        let mut inventory=Inventory::new(); let mut gold=Gold(1250);
        for (id,cost) in [("moba_sword",350),("moba_sword",350),("moba_greatsword",250),("moba_boots",300)] {
            let before=serde_json::to_string(&inventory).unwrap();let balance=gold.0;
            assert_eq!(choose_purchase(BotRole::Carry,&builds,&registry,&inventory,&gold).as_deref(),Some(id));
            assert_eq!(serde_json::to_string(&inventory).unwrap(),before);assert_eq!(gold.0,balance);
            buy_item(&registry,&mut inventory,&mut gold,id).unwrap();assert_eq!(gold.0,balance-cost);
        }
        assert_eq!(inventory.items().count(),2);assert_eq!(gold.0,0);
        assert!(choose_purchase(BotRole::Carry,&builds,&registry,&inventory,&Gold(9999)).is_none());
        // Multi-level recipes use catalog edges, never item-specific Rust branches.
        let mut registry=registry;
        let mut nested=(*registry.get("moba_greatsword").unwrap()).clone();
        nested.id="test_nested".into();nested.cost=2000;
        nested.recipe=vec!["moba_greatsword".into(),"moba_greatsword".into()];
        registry.items.insert(nested.id.clone(),std::sync::Arc::new(nested));
        let builds=build(&["test_nested"]);
        let mut inventory=Inventory::new();let mut gold=Gold(2000);
        for id in ["moba_sword","moba_sword","moba_greatsword","moba_sword","moba_sword","moba_greatsword","test_nested"] {
            assert_eq!(choose_purchase(BotRole::Carry,&builds,&registry,&inventory,&gold).as_deref(),Some(id));
            buy_item(&registry,&mut inventory,&mut gold,id).unwrap();
        }
        assert_eq!(gold.0,0);assert_eq!(inventory.items().count(),1);
        assert!(choose_purchase(BotRole::Carry,&builds,&registry,&inventory,&Gold(9999)).is_none());
    }
    #[test]
    fn role_bot_items_reserve_final_goals_and_fail_closed_on_balance_capacity_and_cycle() {
        let mut registry=ItemRegistry::generated_moba();
        let builds=build(&["moba_greatsword","moba_sword"]);
        let mut inventory=Inventory::new();
        buy_item(&registry,&mut inventory,&mut Gold(350),"moba_sword").unwrap();
        assert_eq!(choose_purchase(BotRole::Carry,&builds,&registry,&inventory,&Gold(350)).as_deref(),Some("moba_sword"));
        assert!(choose_purchase(BotRole::Carry,&builds,&registry,&inventory,&Gold(349)).is_none());
        assert!(choose_purchase(BotRole::Carry,&builds,&registry,&inventory,&Gold(-1)).is_none());
        for slot in &mut inventory.slots {*slot=Some(ItemInstance {item_id:"moba_armor".into(),cooldown_remaining:0.0});}
        assert!(choose_purchase(BotRole::Carry,&builds,&registry,&inventory,&Gold(9999)).is_none());
        // Full inventory can combine: use the transaction kernel, not free-slot heuristics.
        for slot in &mut inventory.slots[..2] {*slot=Some(ItemInstance {item_id:"moba_sword".into(),cooldown_remaining:0.0});}
        assert_eq!(choose_purchase(BotRole::Carry,&build(&["moba_greatsword"]),&registry,&inventory,&Gold(250)).as_deref(),Some("moba_greatsword"));
        let mut cyclic=(*registry.get("moba_sword").unwrap()).clone();cyclic.recipe=vec!["moba_greatsword".into()];
        registry.items.insert(cyclic.id.clone(),std::sync::Arc::new(cyclic));
        assert!(choose_purchase(BotRole::Carry,&builds,&registry,&Inventory::new(),&Gold(9999)).is_none());
        assert!(validate(&build(&["unknown"])).is_err());
        assert!(validate(&build(&["moba_sword";7])).is_err());
        let mut duplicate=build(&["moba_sword"]);duplicate.extend(build(&["moba_boots"]));
        assert!(validate(&duplicate).is_err());
        assert!(validate(&build(&["moba_sword","moba_sword"])).is_ok());
        assert!(validate_feasible(&build(&["moba_armor","moba_armor","moba_armor","moba_armor","moba_armor","moba_greatsword"])).is_err());
        assert!(validate_feasible(&build(&["moba_greatsword","moba_armor","moba_armor","moba_armor","moba_armor","moba_armor"])).is_ok());
        assert!(validate_feasible(&builds).is_ok());
    }

    #[test]
    fn role_bot_items_shop_recall_is_opt_in_and_only_uses_disclosed_threats() {
        use omoba_sim::{Vec2,Fixed64};
        let home=Vec2::ZERO;let own=Vec2::new(Fixed64::from_i32(2000),Fixed64::ZERO);
        let mut builds=build(&["moba_greatsword"]);
        assert!(!may_recall(BotRole::Carry,&builds,&Gold(9999),own,home,1,&[]));
        builds[0].return_to_shop=Some(BotShopReturnPolicy {min_gold:950,threat_radius:1000});
        assert!(may_recall(BotRole::Carry,&builds,&Gold(950),own,home,1,&[]));
        assert!(!may_recall(BotRole::Carry,&builds,&Gold(949),own,home,1,&[]));
        assert!(!may_recall(BotRole::Carry,&builds,&Gold(950),home,home,1,&[]));
        let enemy=super::super::SeenUnit {canonical_id:2,position:own,team:2,kind:1,owner_player_id:2,hp_raw:1,max_hp_raw:100,threat:Fixed64::ZERO,radius:Fixed64::ZERO};
        assert!(!may_recall(BotRole::Carry,&builds,&Gold(950),own,home,1,&[enemy]));
        assert!(may_recall(BotRole::Carry,&builds,&Gold(950),own,home,1,&[super::super::SeenUnit {team:0,kind:3,..enemy}]),"idle neutral is not an enemy team threat");
        assert!(may_recall(BotRole::Carry,&builds,&Gold(950),own,home,1,&[super::super::SeenUnit {hp_raw:0,..enemy}]));
        assert!(may_recall(BotRole::Carry,&builds,&Gold(950),own,home,1,&[super::super::SeenUnit {team:1,..enemy}]));
        builds[0].return_to_shop.as_mut().unwrap().min_gold=0;
        assert!(validate(&builds).is_err());
    }
}

#[cfg(test)]
mod unit_or_point_tests {
    use super::*;
    use omoba_sim::{Fixed64, Vec2};

    /// A unit_or_point active (巨龍) is aimed by its intent: an enemy unit intent at the weakest
    /// enemy hero in range, a point intent at a point; before, no intent matched it (E: 8 bought,
    /// 0 used).
    #[test]
    fn a_unit_or_point_active_is_aimed_by_its_intent() {
        use super::super::BotAbilityIntent as I;
        use omoba_template_ids::MobaItemTargetShapeConst as Shape;
        let unit=|id:u64,x:i32,hp:i64|super::super::SeenUnit {canonical_id:id,position:Vec2::new(Fixed64::from_i32(x),Fixed64::ZERO),
            team:2,kind:1,owner_player_id:0,hp_raw:hp,max_hp_raw:1000,threat:Fixed64::ZERO,radius:Fixed64::ZERO};
        let seen=[unit(5,200,900),unit(6,250,400)];
        let reach=|at:Vec2|at.x<=Fixed64::from_i32(600);
        let policy=|intent|ItemBotPolicy {intent,values:BTreeMap::new()};
        assert!(matches!(scripted_targeted(&policy(I::EnemyUnit),Shape::UnitOrPoint,Vec2::ZERO,1,&seen,&reach),
            Some((TargetedItemPriority::Offense,ActiveItemTarget::Unit(6)))));
        assert!(matches!(scripted_targeted(&policy(I::SummonNearEnemy {threat_radius:700}),Shape::UnitOrPoint,Vec2::ZERO,1,&seen,&reach),
            Some((TargetedItemPriority::Offense,ActiveItemTarget::Point(at))) if at==seen[0].position));
        assert!(scripted_targeted(&policy(I::EnemyUnit),Shape::UnitOrPoint,Vec2::ZERO,1,&[],&reach).is_none(), "no one to aim at");
    }

    /// 千里大劍 (ally_anchor_unit): the allied creep, summon or building nearest a disclosed enemy
    /// hero, at least min_distance away; never a hero, never one too near to be worth it.
    #[test]
    fn an_ally_anchor_unit_item_goes_to_the_ally_nearest_the_enemy() {
        use super::super::BotAbilityIntent as I;
        use omoba_template_ids::MobaItemTargetShapeConst as Shape;
        let at=|id:u64,x:i32,team:u32,kind:u8|super::super::SeenUnit {canonical_id:id,position:Vec2::new(Fixed64::from_i32(x),Fixed64::ZERO),
            team,kind,owner_player_id:0,hp_raw:500,max_hp_raw:1000,threat:Fixed64::ZERO,radius:Fixed64::ZERO};
        let policy=ItemBotPolicy {intent:I::AllyAnchorUnit {types:vec!["creep".into(),"building".into()],min_distance:2500},values:BTreeMap::new()};
        let anywhere=|_:Vec2|true;
        let aim=|seen:&[super::super::SeenUnit]|match scripted_targeted(&policy,Shape::Unit,Vec2::ZERO,1,seen,&anywhere) {
            Some((_,ActiveItemTarget::Unit(id)))=>Some(id),_=>None};
        let enemy=at(9,8000,2,1);
        // creep 3000 and tower 6000 away: the tower is nearer the enemy hero at 8000
        assert_eq!(aim(&[at(1,3000,1,2),at(2,6000,1,5),enemy]),Some(2));
        // an allied hero next to the enemy is no anchor; a creep 1000 away is too near
        assert_eq!(aim(&[at(3,7900,1,1),at(4,1000,1,2),enemy]),None);
        // no enemy hero seen: nowhere to go
        assert_eq!(aim(&[at(1,3000,1,2)]),None);
        // kind 4 is a summon or an attacking structure: a building to these types
        assert_eq!(aim(&[at(5,7000,1,4),enemy]),Some(5),"kind 4 is an attacking structure too");
    }
}
