//! Deterministic output collection shared by the authoritative server and replicas.
//!
//! Parallel Specs systems may finish in any order.  They therefore write into
//! independent shards and attach a canonical key at the production site.  Only
//! the merged, validated stream is allowed to cross an event/projection bridge.

use std::sync::{Arc, Mutex};

use serde::{Deserialize, Serialize};

pub fn canonical_entity_id(entity: specs::Entity) -> u64 {
    ((entity.gen().id() as u32 as u64) << 32) | u64::from(entity.id())
}

/// Reserved maximum values are rejected so accidental sentinel/uninitialised
/// keys fail closed instead of being silently placed at the end of a tick.
pub const MAX_CANONICAL_SOURCE_ORDER: u64 = u64::MAX - 1;
pub const MAX_LOCAL_ORDINAL: u32 = u32::MAX - 1;

#[derive(Clone, Copy, Debug, Eq, Ord, PartialEq, PartialOrd, Serialize, Deserialize)]
#[repr(u8)]
pub enum FactPhase {
    PreStep = 0,
    Step = 1,
    PostStep = 2,
}

#[derive(Clone, Copy, Debug, Eq, Ord, PartialEq, PartialOrd, Serialize, Deserialize)]
#[repr(u8)]
pub enum FactKind {
    Movement = 0,
    Spawn = 1,
    Death = 2,
    Ownership = 3,
    DirectCombat = 4,
    Projectile = 5,
    AreaEffect = 6,
    Buff = 7,
    Ability = 8,
    Tower = 9,
    Item = 10,
    Hud = 11,
    Terminal = 12,
    Collision = 13,
    Random = 14,
    MovementPriority = 15,
    /// Authority NPC motion happens before player gameplay, not after it.
    PreStepMovement = 16,
    CommittedVitals = 17,
    CommittedCooldown = 18,
    CommittedAttack = 19,
    CommittedProgression = 20,
    CommittedEconomy = 21,
    CommittedEquipmentStats = 22,
    ShopReceipt = 23,
    OwnerEconomy = 24,
    CommittedAbilityRanks = 25,
    CommittedMana = 26,
    CommittedIncomingDamage = 27,
    CommittedStructure = 28,
    ProjectileImpact = 29,
    OwnerBuffVisual = 30,
    AttackVisual = 31,
    /// Owner-team undo availability. Not part of the 95-byte economy codec.
    OwnerShopUndo = 32,
    /// Version-2 undo settlement. Never a v1 shop receipt.
    ShopUndoReceipt = 33,
    /// Absolute channel animation state, only for currently disclosed entities.
    ChannelVisual = 34,
    /// Absolute combat admission for an already disclosed subject.
    DisclosedCombatRelation = 35,
    AttackAvoided = 36,
    CriticalHit = 37,
    DisclosedAttackRange = 38,
    /// G-2 stored uses after a settled spend, for disclosed opponents only.
    CommittedCharge = 39,
    /// Own-team controls and channel statuses after one outcome batch (split16).
    OwnerControl = 40,
    /// Own-team unit: whether the opposing team has it disclosed now (E312, v3 `is_visible_to`).
    EnemySight = 41,
    /// A visible hero's derived attributes (totals and attribute max HP) after the authority's settle,
    /// for replicas that do not receive its inventory (E374).
    CommittedAttributes = 42,
    /// A visible hero's ability in each slot (a swap_abilities changes them on the authority,
    /// whose scripts an opposing replica does not run; E401).
    CommittedAbilitySlots = 43,
    /// A disclosed unit's target state bits (magic immune, unselectable, invulnerable; E460) this
    /// step; an empty payload once it has none (EVENT ONLY, team_projector; E541).
    TargetState = 44,
    /// A disclosed non-hero's unit abilities and cooldowns (unit_abilities, E531) this step; an
    /// empty payload once it has none (EVENT ONLY, team_projector; E541).
    UnitAbilities = 45,
    /// A script's presentation cue (team_projector projects it on what the team sees).
    Cue = 46,
    /// The authority's order filter refused a unit order (status_event ORDER_FILTER): the
    /// caster's team replica refuses the same cast, the holder's team replica runs the same hooks
    /// (EVENT ONLY, team_projector; order_filter in scripting dispatch).
    OrderFiltered = 47,
    /// What a disclosed unit's shields still take off this step; an empty payload once it has none
    /// (EVENT ONLY, team_projector, as TargetState).
    Shield = 48,
    /// Damage a unit took while a status of it listens (status_event TAKE_DAMAGE), to its own
    /// team's replica, which does not settle that damage (EVENT ONLY, team_projector; heard_damage).
    DamageHeard = 49,
    /// Statuses of an own-team hero that ended before their time, by the icon its team had of them
    /// (owner_status_end).
    OwnerStatusEnded = 50,
    /// The damage of each type and the healing a disclosed unit took this tick
    /// (native::damage_types). For the renderer only.
    DamageTypes = 51,
    /// Test matches only: one hit or heal of a player with every step of its formula, for that
    /// player's own team (native::battle_log). For the renderer only.
    BattleLog = 52,
}

#[derive(Clone, Copy, Debug, Eq, Ord, PartialEq, PartialOrd, Serialize, Deserialize)]
pub struct FactOrderingKey {
    pub tick: u64,
    pub phase: FactPhase,
    pub canonical_source_order: u64,
    pub local_ordinal: u32,
    pub fact_kind: FactKind,
}

impl FactOrderingKey {
    pub fn validate(self) -> Result<Self, StableOutputError> {
        if self.canonical_source_order > MAX_CANONICAL_SOURCE_ORDER {
            return Err(StableOutputError::MalformedCanonicalSourceOrder);
        }
        if self.local_ordinal > MAX_LOCAL_ORDINAL {
            return Err(StableOutputError::MalformedLocalOrdinal);
        }
        Ok(self)
    }
}

/// Integer/fixed-point-only public metadata. It deliberately cannot carry an
/// ECS entity handle, pointer, arbitrary JSON value, or server-only component.
#[derive(Clone, Debug, Eq, Ord, PartialEq, PartialOrd, Serialize, Deserialize)]
pub enum ObservableFact {
    /// Actual projectile contact, with no attacker, kind or trajectory disclosure.
    ProjectileImpact { target: u64 },
    CommittedStructure { source: u64, state: [u8;2] },
    /// Public aggregate only; never buff identity, caster or expiry.
    CommittedIncomingDamage { source: u64, bonus_raw: i64 },
    OwnerEconomy { team: u32, state: crate::runtime::native::economy_projection::OwnerEconomyState },
    OwnerShopUndo { team: u32, state: crate::runtime::shop_undo_wire::OwnerShopUndoProjection },
    CommittedEconomy { source: u64, state: crate::runtime::native::economy_projection::CommittedEconomyState },
    CommittedEquipmentStats { source: u64, hp_raw: i64, max_hp_raw: i64, speed_raw: i64, armor_raw: i64, attack_raw: i64 },
    /// Public derived values only (what the attribute panel shows); never the items behind them.
    CommittedAttributes { source: u64, strength_raw: i64, agility_raw: i64, intelligence_raw: i64, attribute_hp_raw: i64,
        /// The base points under those totals: a settled base stat change (v3 modify_stat permanent).
        base: [i32; 3] },
    /// The compiled ability id (`AbilityId`, 0 = empty slot) in each of a visible hero's slots.
    CommittedAbilitySlots { source: u64, abilities: Vec<u16> },
    /// Final, already-disclosable state after an authority-owned settlement.
    CommittedVitals { source: u64, hp_raw: i64, max_hp_raw: i64 },
    CommittedCooldown { source: u64, slot: u32, remaining_raw: i64 },
    /// Full stored-use state of one slot (G-2); the owning team predicts its own.
    CommittedCharge { source: u64, slot: u32, charges: u16, max: u16, recharge_raw: i64, remaining_raw: i64 },
    /// Own-team hero controls and channel statuses after outcome batch `batch`.
    OwnerControl { source: u64, batch: u8, row: crate::runtime::native::owner_control::OwnerControlRow },
    /// The status icons (`BuffId`) of an own-team hero that went out early in outcome batch `batch`.
    OwnerStatusEnded { source: u64, batch: u8, buffs: Vec<u16> },
    /// The opposing team has `source` disclosed (`true`) or not, for `source`'s own team only.
    EnemySight { source: u64, seen: bool },
    CommittedAttack { source: u64, elapsed_raw: i64, sequence: u32, phase: u8 },
    CommittedProgression { source: u64, level: i32, experience: i32, experience_to_next: i32, skill_points: i32 },
    /// One rank per slot: four for a Q-R hero, five when it has the extra action slot.
    CommittedAbilityRanks { source: u64, ranks: Vec<i32> },
    CommittedMana { source: u64, state: crate::runtime::ability_runtime::CommittedManaState },
    /// A visible actor is prioritizing movement, without disclosing its
    /// destination, input, or any entity target.
    MovementPriority {
        source: u64,
        active: bool,
    },
    Movement {
        source: u64,
        x_mm: i64,
        y_mm: i64,
        /// `None` is used by entities such as projectiles that have no Facing component.
        facing_ticks: Option<i32>,
    },
    Spawn {
        source: Option<u64>,
        template_id: u64,
        team: u32,
    },
    Death {
        source: u64,
        killer: Option<u64>,
    },
    Ownership {
        source: u64,
        team: u32,
    },
    DirectCombat {
        source: u64,
        target: u64,
        amount_milli: i64,
    },
    Projectile {
        source: u64,
        target: Option<u64>,
        effect_id: u64,
        active: bool,
    },
    AreaEffect {
        source: u64,
        x_mm: i64,
        y_mm: i64,
        radius_mm: u64,
    },
    Buff {
        source: u64,
        target: u64,
        effect_id: u64,
        active: bool,
    },
    Ability {
        source: u64,
        ability_id: u64,
        /// Successful invocation rank; zero means unavailable in legacy hooks.
        rank: u32,
        /// Only this team may receive the successful caster's relocation point.
        caster_relocation: Option<(u32, i64, i64)>,
        target: Option<u64>,
    },
    AbilityArea {
        source:u64, team:u32, ability_id:u64, rank:u32,
        x_raw:i64, y_raw:i64, radius_raw:i64, duration_raw:i64,
    },
    /// Where a successful cast (or item use) landed, for the one-shot cues played there: a unit
    /// or a ground point. Only teams that see the target receive it, and the caster's identity
    /// rides along only for teams that see the caster (team_projector).
    AbilityTarget {
        source: u64, ability_id: u64, rank: u32,
        target: Option<u64>, point: Option<(i64, i64)>,
    },
    /// A script's presentation cue: at a unit or a point, optionally toward another. Each team
    /// receives only the ends it sees (team_projector).
    Cue {
        cue: u64, source: Option<u64>,
        at_unit: Option<u64>, at_point: (i64, i64),
        to_unit: Option<u64>, to_point: Option<(i64, i64)>,
        radius_raw: i64, duration_raw: i64,
    },
    /// The order filters of `holder`'s statuses heard `caster`'s order to use `ability`
    /// (`item:<id>` for an item) on it this step, and whether they refused it.
    OrderFiltered { caster: u64, holder: u64, ability: String, verdict: crate::runtime::native::order_filter::Verdict },
    /// The statuses of `holder` heard `source` damage it (heard_damage).
    DamageHeard { holder: u64, source: u64, hit: crate::runtime::native::heard_damage::Hit },
    Tower {
        source: u64,
        action_id: u64,
    },
    Item {
        source: u64,
        item_id: u64,
        target: Option<u64>,
    },
    Hud {
        team: u32,
        metric_id: u64,
        value: i64,
    },
    Terminal {
        result_code: u32,
        winning_team: Option<u32>,
    },
    Collision {
        source: u64,
        target: u64,
        x_raw: i64,
        y_raw: i64,
    },
    RandomOutcome {
        source: u64,
        target: u64,
        value: u64,
    },
    /// Confirmed avoidance, target only; never a hidden attacker identity.
    AttackAvoided { target: u64 },
    /// Settled physical critical contact; no hidden source or damage amount.
    CriticalHit { target: u64 },
    /// Whole points of physical, magical and pure damage and healing; target only, never the source.
    /// `by` is the ability or item that dealt it (presentation_cue::name_hash), 0 for an attack; a
    /// team that does not see `source` is not told it.
    DamageTypes { target: u64, by: u32, source: u64, amounts: [u16; 4], fatal: bool },
    /// Test matches only; what the team cannot see is taken out of it (team_projector).
    BattleLog { team: u32, entry: Box<crate::runtime::native::battle_log::Entry> },
}

#[derive(Clone, Debug, Eq, Ord, PartialEq, PartialOrd, Serialize, Deserialize)]
pub struct OrderedFact {
    pub key: FactOrderingKey,
    pub audience: FactAudience,
    pub fact: ObservableFact,
}

#[derive(Clone, Debug, Eq, Ord, PartialEq, PartialOrd, Serialize, Deserialize)]
pub enum FactAudience {
    VisibilityPolicy(std::borrow::Cow<'static, str>),
    Team(u32),
    AllPlayers,
}

/// Existing outcomes/events use this wrapper while they are migrated to facts.
#[derive(Clone, Debug, PartialEq)]
pub struct OrderedOutput<T> {
    pub key: FactOrderingKey,
    pub value: T,
}

#[derive(Clone, Debug, Default)]
pub struct OrderedRuntimeEventBuffer {
    pub events: Vec<OrderedOutput<crate::runtime::RuntimeEvent>>,
}

pub trait StableKeyed {
    fn stable_key(&self) -> FactOrderingKey;
}

impl StableKeyed for OrderedFact {
    fn stable_key(&self) -> FactOrderingKey {
        self.key
    }
}

impl<T> StableKeyed for OrderedOutput<T> {
    fn stable_key(&self) -> FactOrderingKey {
        self.key
    }
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum StableOutputError {
    NoShards,
    InvalidShard,
    PoisonedShard,
    MalformedCanonicalSourceOrder,
    MalformedLocalOrdinal,
}

/// Cloneable Specs resource handle. Systems receive a stable shard index from
/// dispatcher construction; lock acquisition order never affects merge order.
#[derive(Clone)]
pub struct ShardedStableBuffer<T> {
    shards: Arc<Vec<Mutex<Vec<T>>>>,
}

impl<T> ShardedStableBuffer<T> {
    pub fn new(shard_count: usize) -> Result<Self, StableOutputError> {
        if shard_count == 0 {
            return Err(StableOutputError::NoShards);
        }
        Ok(Self {
            shards: Arc::new((0..shard_count).map(|_| Mutex::new(Vec::new())).collect()),
        })
    }

    pub fn push(&self, shard: usize, value: T) -> Result<(), StableOutputError> {
        let slot = self
            .shards
            .get(shard)
            .ok_or(StableOutputError::InvalidShard)?;
        slot.lock()
            .map_err(|_| StableOutputError::PoisonedShard)?
            .push(value);
        Ok(())
    }

    pub fn shard_count(&self) -> usize {
        self.shards.len()
    }
}

impl<T: StableKeyed> ShardedStableBuffer<T> {
    pub fn drain_sorted(&self) -> Result<Vec<T>, StableOutputError> {
        let mut merged = Vec::new();
        for shard in self.shards.iter() {
            merged.append(&mut *shard.lock().map_err(|_| StableOutputError::PoisonedShard)?);
        }
        for value in &merged {
            value.stable_key().validate()?;
        }
        merged.sort_by_key(StableKeyed::stable_key);
        Ok(merged)
    }
}

impl ShardedStableBuffer<OrderedFact> {
    pub fn drain_sorted_deduped(&self) -> Result<Vec<OrderedFact>, StableOutputError> {
        let facts = self.drain_sorted()?;
        // Equal facts have equal keys, so they stand in one run of the sorted list; runs are short.
        let mut kept: Vec<OrderedFact> = Vec::with_capacity(facts.len());
        for fact in facts {
            if !kept.iter().rev().take_while(|last| last.key == fact.key).any(|last| *last == fact) { kept.push(fact); }
        }
        Ok(kept)
    }
}

pub trait TeamProjectionBridge {
    type Error;
    fn project_ordered_facts(&mut self, facts: &[OrderedFact]) -> Result<(), Self::Error>;
}

#[derive(Clone)]
pub struct ObservableFactBuffer {
    inner: ShardedStableBuffer<OrderedFact>,
}

impl Default for ObservableFactBuffer {
    fn default() -> Self {
        Self {
            inner: ShardedStableBuffer::new(64).expect("fixed non-zero fact shard count"),
        }
    }
}

impl ObservableFactBuffer {
    pub fn emit(&self, fact: OrderedFact) -> Result<(), StableOutputError> {
        let shard = (fact.key.canonical_source_order as usize) % self.inner.shard_count();
        self.inner.push(shard, fact)
    }

    pub fn drain_ordered(&self) -> Result<Vec<OrderedFact>, StableOutputError> {
        self.inner.drain_sorted_deduped()
    }
}
