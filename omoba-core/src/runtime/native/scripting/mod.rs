//! Shared script runtime data used by deterministic gameplay systems.

pub mod damage_pre;
pub mod dispatch;
pub mod event;
pub mod owner_death;
pub mod parallel_world_adapter;
pub mod registry;
pub mod tag;
#[cfg(test)]
mod projectile_source_tests;

pub use dispatch::{drain_pending_tower_ability_callbacks, forget_script_visuals, run_script_dispatch};
pub use event::{
    script_visual_event_to_observable_fact, ScriptEvent, ScriptEventQueue, ScriptVisualEvent,
    ScriptVisualEventKind, ScriptVisualEventQueue, SkillTarget, ITEM_SKILL_PREFIX,
};
pub use parallel_world_adapter::{ParallelAdapterCache, ParallelWorldAdapter};
pub use registry::ScriptRegistry;
pub use tag::ScriptUnitTag;
pub mod tick_mana;
pub mod cast_mana;
