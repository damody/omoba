//! 由主機的滴答系統排隊的事件；由「run_script_dispatch」耗盡。
//!
//! 直接在主機端使用“specs::Entity”（跨越 FFI 邊界
//! 轉換為 `omb_script_abi::EntityHandle`)。
//!
//! 變種分類：
//! * **生命週期**：Spawn / Death / Respawn
//! * **傷害 / 攻擊**：Damage / AttackHit / AttackStart / AttackLanded / AttackFail / Attacked
//! * **資源 / 狀態**：HealthGained / ManaGained / SpentMana / HealReceived
//! / StateChanged / 修改器已新增 / 修改器已刪除
//! * **技能 / 命令**：SkillCast / Order

use omb_script_abi::types::DamageKind;
use omoba_sim::Fixed64;
use specs::Entity;

#[derive(Clone, Debug)]
pub enum ScriptEvent {
    // ---- 生命週期 ----
    Spawn {
        e: Entity,
    },
    Death {
        victim: Entity,
        killer: Option<Entity>,
    },
    Respawn {
        e: Entity,
    },

    // ---- 傷害 / 攻擊 ----
    /// 在 HP 減少之前由傷害管道提高。
    /// 腳本可能會在調度期間改變金額。
    Damage {
        attacker: Option<Entity>,
        victim: Entity,
        amount: Fixed64,
        kind: DamageKind,
    },
    AttackHit {
        attacker: Entity,
        victim: Entity,
    },
    ProjectileHit {
        attacker: Entity,
        victim: Entity,
        kind_id: u16,
        generation: u8,
        origin: Option<crate::comp::ProjectileOrigin>,
    },
    /// 攻擊動作準備發射（target 可能為 None，例如 orb 技能無目標）。
    AttackStart {
        attacker: Entity,
        target: Option<Entity>,
    },
    /// 攻擊確認命中（含最終 damage）。
    AttackLanded {
        attacker: Entity,
        victim: Entity,
        damage: Fixed64,
    },
    /// 攻擊 miss / 被閃避。
    AttackFail {
        attacker: Entity,
        victim: Entity,
    },
    /// 被攻擊的通用事件（victim side；命中或未命中皆派發）。
    Attacked {
        attacker: Entity,
        victim: Entity,
    },

    // ---- 資源 / 狀態 ----
    HealthGained {
        e: Entity,
        amount: Fixed64,
    },
    ManaGained {
        e: Entity,
        amount: Fixed64,
    },
    SpentMana {
        caster: Entity,
        cost: Fixed64,
        ability_id: String,
    },
    HealReceived {
        target: Entity,
        amount: Fixed64,
        source: Option<Entity>,
    },
    StateChanged {
        e: Entity,
        state_id: String,
        active: bool,
    },
    ModifierAdded {
        e: Entity,
        modifier_id: String,
    },
    ModifierRemoved {
        e: Entity,
        modifier_id: String,
    },

    // ---- 技能 / 命令 ----
    SkillCast {
        caster: Entity,
        skill_id: String,
        target: SkillTarget,
        /// The end of a vector cast (a point target is its start).
        vector_end: Option<omoba_sim::Vec2>,
    },
    /// 英雄習得技能（或升等）時 push。dispatch 會呼對應 AbilityScript::on_learn；
    /// Passive 技用此時機套永久 buff。
    SkillLearn {
        caster: Entity,
        skill_id: String,
        new_level: u8,
    },
    /// A new life gets a rank its hero already held (`relearn_life_ranks`): the same hook, but nothing
    /// was upgraded, so what an upgrade sets off after a delay does not come again. A replica makes a
    /// new life of an enemy each time it walks out of the fog, and 馬場信房's 不死鬼美濃 stunned
    /// everyone around him there.
    SkillRelearn {
        caster: Entity,
        skill_id: String,
        new_level: u8,
    },
    Order {
        e: Entity,
        order_kind: String,
        target: SkillTarget,
    },
    /// The owner committed an item's active use (source OnAbilityExecuted also
    /// fires for items). Dispatch calls the owner's `UnitScript::on_skill_cast`
    /// with skill id `ITEM_SKILL_PREFIX + item id` and `Target::None`.
    ItemUsed {
        owner: Entity,
        item_id: String,
    },
    /// An admitted use of a scripted item (items.dll, M7): dispatch runs its `execute` (rank 1)
    /// and, when it succeeds, emits `Outcome::ScriptItemTransaction`; nothing is spent before.
    /// An item with a cast point (catalog `cast`) first waits in `cast_windup::ItemWindups`;
    /// `released` marks the use coming back from that wait.
    ItemCast {
        owner: Entity,
        owner_pid: u32,
        slot: u32,
        item_id: String,
        target: SkillTarget,
        released: bool,
    },
}

/// Skill-id prefix of an item use passed to `UnitScript::on_skill_cast`.
pub const ITEM_SKILL_PREFIX: &str = "item:";

#[derive(Clone, Debug)]
pub enum SkillTarget {
    Entity(Entity),
    Point { x: Fixed64, y: Fixed64 },
    None,
}

/// 規範「資源」保存待處理腳本事件的佇列。
#[derive(Default)]
pub struct ScriptEventQueue {
    events: Vec<ScriptEvent>,
    direct_input: std::collections::BTreeMap<usize, (u32, u32, u64)>,
}

impl ScriptEventQueue {
    pub(crate) fn discard_channels_of(&mut self,caster:Entity,registry:&crate::runtime::ability_runtime::AbilityRegistry) {
        self.direct_input.clear(); // Removing rows changes queue offsets.
        self.events.retain(|event|!matches!(event,ScriptEvent::SkillCast {caster:source,skill_id,..}
            if *source==caster&&registry.get(skill_id).is_some_and(|def|def.cast_type==crate::ability_meta::CastType::Channeled)));
    }
    pub fn push(&mut self, ev: ScriptEvent) {
        self.events.push(ev);
    }
    pub(crate) fn push_direct_input(&mut self, ev: ScriptEvent, input: Option<(u32, u32, u64)>) {
        if let Some(input) = input {
            self.direct_input.insert(self.events.len(), input);
        }
        self.push(ev);
    }
    pub(crate) fn drain_direct_input(&mut self) -> (Vec<ScriptEvent>, std::collections::BTreeMap<usize, (u32, u32, u64)>) {
        (std::mem::take(&mut self.events), std::mem::take(&mut self.direct_input))
    }
    pub fn drain(&mut self) -> Vec<ScriptEvent> {
        self.direct_input.clear();
        std::mem::take(&mut self.events)
    }
    pub fn len(&self) -> usize {
        self.events.len()
    }
    pub fn is_empty(&self) -> bool {
        self.events.is_empty()
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ScriptVisualEventKind {
    Spawn,
    Tick,
    Death,
    DamageTaken,
    DamageDealt,
    SkillCast,
    SkillArea,
    AttackHit,
    AttackStart,
    AttackLanded,
    AttackFail,
    Attacked,
    HealthGained,
    ManaGained,
    SpentMana,
    HealReceived,
    StateChanged,
    ModifierAdded,
    ModifierRemoved,
    Order,
    Respawn,
}

#[derive(Clone, Debug)]
pub struct ScriptVisualEvent {
    pub kind: ScriptVisualEventKind,
    pub primary: Entity,
    pub secondary: Option<Entity>,
    pub skill_id: Option<String>,
    pub ability_rank: u32,
    /// Team-scoped caster relocation: team, x raw Fixed64, y raw Fixed64.
    pub caster_relocation: Option<(u32, i64, i64)>,
    pub ability_area: Option<(u32, i64, i64, i64, i64)>,
    /// A point-targeted cast's ground point, raw Fixed64 (a unit target is `secondary`).
    pub target_point: Option<(i64, i64)>,
    pub state_id: Option<String>,
    pub modifier_id: Option<String>,
    pub order_id: Option<String>,
    pub amount: Fixed64,
    pub damage: Fixed64,
    pub action_instance_id: u64,
    pub first_tick: u64,
    pub latest_tick: u64,
    pub hook_count: u32,
    pub accumulated_dt: Fixed64,
    pub projection_policy_id: Option<omb_script_abi::types::ProjectionPolicyId>,
}

impl ScriptVisualEvent {
    pub fn new(kind: ScriptVisualEventKind, primary: Entity, tick: u64) -> Self {
        Self {
            kind,
            primary,
            secondary: None,
            skill_id: None,
            ability_rank: 0,
            caster_relocation: None,
            ability_area: None,
            target_point: None,
            state_id: None,
            modifier_id: None,
            order_id: None,
            amount: Fixed64::ZERO,
            damage: Fixed64::ZERO,
            action_instance_id: 0,
            first_tick: tick,
            latest_tick: tick,
            hook_count: 1,
            accumulated_dt: Fixed64::ZERO,
            projection_policy_id: None,
        }
    }

    pub fn with_projection_policy(
        mut self,
        policy_id: omb_script_abi::types::ProjectionPolicyId,
    ) -> Self {
        self.projection_policy_id = Some(policy_id);
        self
    }
}

pub fn script_visual_event_to_observable_fact(
    event: &ScriptVisualEvent,
    registry: &crate::runtime::ProjectionPolicyRegistry,
    source_module_path: &str,
) -> Result<crate::runtime::OrderedFact, crate::runtime::MissingProjectionPolicy> {
    use crate::runtime::{
        FactAudience, FactKind, FactOrderingKey, FactPhase, ObservableFact, OrderedFact,
    };
    let policy = event.projection_policy_id.as_ref().ok_or_else(|| {
        crate::runtime::MissingProjectionPolicy {
            action_id: format!("script::{:?}", event.kind),
            source_module_path: source_module_path.to_owned(),
        }
    })?;
    let mut checked = registry.clone();
    checked.register_script_policy(policy, source_module_path)?;
    let source = crate::runtime::canonical_entity_id(event.primary);
    let target = event.secondary.map(crate::runtime::canonical_entity_id);
    let (fact_kind, fact) = match event.kind {
        ScriptVisualEventKind::Spawn | ScriptVisualEventKind::Respawn => (
            FactKind::Spawn,
            ObservableFact::Spawn {
                source: Some(source),
                template_id: stable_text_id(event.state_id.as_deref()),
                team: 0,
            },
        ),
        ScriptVisualEventKind::Death => (
            FactKind::Death,
            ObservableFact::Death {
                source,
                killer: target,
            },
        ),
        ScriptVisualEventKind::ModifierAdded | ScriptVisualEventKind::ModifierRemoved => (
            FactKind::Buff,
            ObservableFact::Buff {
                source,
                target: target.unwrap_or(source),
                effect_id: stable_text_id(event.modifier_id.as_deref()),
                active: event.kind == ScriptVisualEventKind::ModifierAdded,
            },
        ),
        ScriptVisualEventKind::SkillArea => {
            let (team,x,y,radius,duration) = event.ability_area.expect("resolved area visual metadata");
            (FactKind::Ability, ObservableFact::AbilityArea {source, team,
                ability_id: stable_text_id(event.skill_id.as_deref()), rank: event.ability_rank,
                x_raw:x, y_raw:y, radius_raw:radius, duration_raw:duration})
        },
        ScriptVisualEventKind::SkillCast => (
            FactKind::Ability,
            ObservableFact::Ability {
                source,
                ability_id: stable_text_id(event.skill_id.as_deref()),
                rank: event.ability_rank,
                caster_relocation: event.caster_relocation,
                target,
            },
        ),
        _ => (
            FactKind::DirectCombat,
            ObservableFact::DirectCombat {
                source,
                target: target.unwrap_or(source),
                amount_milli: if event.damage != Fixed64::ZERO {
                    event.damage.raw()
                } else {
                    event.amount.raw()
                },
            },
        ),
    };
    Ok(OrderedFact {
        key: FactOrderingKey {
            tick: event.latest_tick,
            phase: FactPhase::PostStep,
            canonical_source_order: source,
            local_ordinal: event.hook_count.saturating_sub(1),
            fact_kind,
        },
        audience: FactAudience::VisibilityPolicy(policy.value.as_str().to_owned().into()),
        fact,
    })
}

fn stable_text_id(text: Option<&str>) -> u64 {
    crate::runtime::presentation_cue::stable_content_fact_id(text.unwrap_or_default())
}

#[derive(Default)]
pub struct ScriptVisualEventQueue {
    events: Vec<ScriptVisualEvent>,
}

#[cfg(test)]
#[test]
fn visuals_nobody_takes_are_forgotten() {
    use specs::{Builder, World, WorldExt};
    let mut world = World::new();
    let unit = world.create_entity().build();
    super::forget_script_visuals(&world); // a world without the list is none of its business
    world.insert(ScriptVisualEventQueue::default());
    world.write_resource::<ScriptVisualEventQueue>().push(ScriptVisualEvent::new(ScriptVisualEventKind::Spawn, unit, 1));
    super::forget_script_visuals(&world);
    assert!(world.write_resource::<ScriptVisualEventQueue>().drain().is_empty());
}

impl ScriptVisualEventQueue {
    pub fn push(&mut self, event: ScriptVisualEvent) {
        self.events.push(event);
    }

    pub fn extend(&mut self, events: impl IntoIterator<Item = ScriptVisualEvent>) {
        self.events.extend(events);
    }

    pub fn push_tick(&mut self, entity: Entity, tick: u64, dt: Fixed64) {
        if let Some(existing) = self
            .events
            .iter_mut()
            .find(|event| event.kind == ScriptVisualEventKind::Tick && event.primary == entity)
        {
            existing.latest_tick = tick;
            existing.hook_count = existing.hook_count.saturating_add(1);
            existing.accumulated_dt += dt;
            return;
        }
        let mut event = ScriptVisualEvent::new(ScriptVisualEventKind::Tick, entity, tick);
        event.accumulated_dt = dt;
        self.events.push(event);
    }

    pub fn clear(&mut self) { self.events.clear(); }

    pub fn drain(&mut self) -> Vec<ScriptVisualEvent> {
        std::mem::take(&mut self.events)
    }
}
