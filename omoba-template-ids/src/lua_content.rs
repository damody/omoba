#![allow(dead_code)]

use mlua::{Lua, LuaSerdeExt, Value as LuaValue};
use serde::de::DeserializeOwned;
use serde::{Deserialize, Serialize};
use std::cell::RefCell;
use std::collections::{BTreeMap, BTreeSet, HashSet};
use std::fs;
use std::path::{Component, Path, PathBuf};
use std::rc::Rc;

#[derive(Debug)]
pub(crate) struct LuaContent {
    pub(crate) manifest: Manifest,
    pub(crate) manifest_value: serde_json::Value,
    pub(crate) stories: Vec<StoryBundle>,
    pub(crate) read_files: Vec<PathBuf>,
}

#[derive(Debug, Deserialize, Serialize)]
pub(crate) struct Manifest {
    #[serde(default)]
    pub(crate) moba_maps: Vec<MobaMapEntry>,
    #[serde(default)]
    pub(crate) moba_economy: MobaEconomyRules,
    /// What one point of a hero attribute is worth (templates/attribute_rules.lua). A catalog
    /// without it has no attribute conversion (every coefficient is zero).
    #[serde(default)]
    pub(crate) attribute_rules: Option<omoba_content_model::attribute_rules::AttributeRules>,
    /// Game mode rules (templates/game_rules.lua). A catalog without them keeps the legacy rules.
    #[serde(default)]
    pub(crate) game_rules: Option<omoba_content_model::game_rules::GameRules>,
    #[serde(default)]
    pub(crate) moba_items: Vec<MobaItemEntry>,
    pub(crate) moba_summoners: Vec<MobaSummonerEntry>,
    pub(crate) moba_trinkets: Vec<MobaTrinketEntry>,
    /// Non-MOBA catalogs may omit communication; no synthesized content is used.
    #[serde(default)]
    pub(crate) moba_communication: Vec<omoba_content_model::moba_communication::CommunicationContentEntry>,
    #[serde(default)]
    pub(crate) towers: Vec<TowerEntry>,
    #[serde(default)]
    pub(crate) heroes: Vec<HeroEntry>,
    /// Generated source roster (templates/hero_sources.lua): what a playable hero may be.
    #[serde(default)]
    pub(crate) hero_sources: Option<HeroSourceRoster>,
    #[serde(default)]
    pub(crate) abilities: Vec<AbilityEntry>,
    #[serde(default)]
    pub(crate) buffs: Vec<Entry>,
    #[serde(default)]
    pub(crate) summons: Vec<SummonEntry>,
    #[serde(default)]
    pub(crate) creeps: Vec<CreepEntry>,
    #[serde(default)]
    pub(crate) projectile_kinds: Vec<ProjKind>,
    #[serde(default)]
    pub(crate) td_layers: Vec<TdLayerEntry>,
}

#[derive(Debug, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct MobaEconomyRules {
    #[serde(default)]
    pub(crate) objective_comeback: omoba_content_model::objective_comeback::ObjectiveComebackRules,
    #[serde(default)]
    pub(crate) first_kill_bonus_gold: u32,
    #[serde(default)]
    pub(crate) death_streak_basis_points: Vec<u32>,
    #[serde(default)]
    pub(crate) kill_streak_bounty: KillStreakBountyRules,
    pub(crate) passive_gold_per_second: u32,
    pub(crate) hero_kill_gold: u32,
    pub(crate) recall_channel_seconds: u32,
    pub(crate) hero_assist_gold: u32,
    pub(crate) assist_window_seconds: u32,
    pub(crate) hero_kill_xp: u32,
    pub(crate) hero_assist_xp: u32,
    pub(crate) lane_creep_xp: u32,
    #[serde(default)]
    pub(crate) lane_creep_gold: u32,
    pub(crate) lane_xp_radius: u32,
    #[serde(default)]
    pub(crate) base_recovery_hp_per_second: u32,
    #[serde(default)]
    pub(crate) base_recovery_radius: u32,
    #[serde(default)]
    pub(crate) mana_regen_per_second: u32,
    #[serde(default)]
    pub(crate) base_recovery_mana_per_second: u32,
}

#[derive(Clone, Copy, Debug, Default, Deserialize, Serialize, PartialEq, Eq)]
#[serde(deny_unknown_fields)]
pub(crate) struct KillStreakBountyRules {
    pub(crate) threshold: u32,
    pub(crate) initial_gold: u32,
    pub(crate) per_kill_gold: u32,
    pub(crate) max_gold: u32,
}

pub(crate) fn validate_death_streak(curve: &[u32])->Result<(),String> {
    if curve.len()>101 || (!curve.is_empty() && curve[0]!=10000)
        || curve.iter().any(|n|*n>10000) || curve.windows(2).any(|w|w[1]>w[0]) {
        return Err("MOBA death streak curve needs <=101 nonincreasing basis points, starting at 10000".into());
    }
    Ok(())
}

pub(crate) fn validate_kill_streak_bounty(bounty:KillStreakBountyRules)->Result<(),String> {
    if (bounty.threshold==0 && bounty!=KillStreakBountyRules::default())
        || bounty.threshold>100 || bounty.initial_gold>bounty.max_gold
        || bounty.per_kill_gold>1_000_000 || bounty.max_gold>1_000_000
        || (bounty.threshold>0 && bounty.initial_gold==0) {
        return Err("MOBA kill streak bounty must be disabled or bounded threshold 1..100 and gold <=1000000".into());
    }
    Ok(())
}

#[derive(Debug, Deserialize, Serialize, Clone)]
#[serde(deny_unknown_fields)]
pub(crate) struct MobaMapEntry {
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub(crate) base_structures: Option<MobaBaseStructuresEntry>,
    pub(crate) id: String,
    pub(crate) lane_length: i32,
    pub(crate) tower_offset: i32,
    /// Optional lane-tower and base hit points; absent keeps the shipped 1200 / 1600.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub(crate) tower_hp: Option<i32>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub(crate) base_hp: Option<i32>,
    /// Optional multiplier on every hero XP award (lane, jungle, kill, assist); absent keeps 1.0.
    /// 0.1..=10 in exact thousandths: the simulation applies it as integer per-mille.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub(crate) hero_xp_scale: Option<f64>,
    /// Optional outer-to-inner offsets; absent preserves the single-tower map.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub(crate) tower_layers: Option<Vec<i32>>,
    pub(crate) base_unlock: String,
    pub(crate) lanes: Vec<MobaLaneEntry>,
    #[serde(default)]
    pub(crate) jungle_camps: Vec<MobaJungleEntry>,
    #[serde(default)]
    pub(crate) terrain: Vec<MobaTerrainEntry>,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub(crate) brushes: Vec<MobaTerrainEntry>,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub(crate) presentation_surfaces: Vec<MobaMapSurfaceEntry>,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub(crate) minion_wave: Vec<MobaMinionEntry>,
    #[serde(default = "default_wave_interval")]
    pub(crate) wave_interval_seconds: u32,
    /// Optional delay of the first wave after the match starts; absent keeps 0 (a wave at once).
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub(crate) first_wave_seconds: Option<u32>,
    /// Optional structure combat stats; absent keeps the shipped training values.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub(crate) structure_stats: Option<MobaStructureStatsEntry>,
    /// Optional time-based minion growth; absent keeps the shipped training growth.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub(crate) minion_time_growth: Option<MobaMinionTimeGrowthEntry>,
    /// Playable extent, original camera extent and minimap extent (E187 §5.8); absent: derived
    /// from lanes, camps and terrain.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub(crate) bounds: Option<MobaBoundsEntry>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub(crate) world_bounds: Option<MobaBoundsEntry>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub(crate) minimap_bounds: Option<MobaBoundsEntry>,
    /// Explicit lane towers replacing `tower_layers` (E187 §5.2).
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub(crate) towers: Vec<MobaTowerEntry>,
    /// Explicit soldier camps and general towers replacing the offset inhibitors / nexus towers
    /// (E187 §5.3); they need `base_structures`.
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub(crate) barracks: Vec<MobaBarracksEntry>,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub(crate) general_towers: Vec<MobaTeamPointEntry>,
    /// Explicit main base, fountain and hero spawns per team (E187).
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub(crate) bases: Vec<MobaTeamPointEntry>,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub(crate) fountains: Vec<MobaTeamPointEntry>,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub(crate) hero_spawns: Vec<MobaTeamPointEntry>,
    /// Shops and their purchase radius (E187 §5.9); absent: the own base's shop radius.
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub(crate) shops: Vec<MobaShopEntry>,
    #[serde(default, skip_serializing_if = "is_zero")]
    pub(crate) shop_radius: i32,
    /// Clearance a lane segment keeps from terrain (E070 hero body check); absent: 100.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub(crate) lane_clearance: Option<i32>,
    /// Trees (E187 §5.5, nobu_map.lua `trees`): each blocks movement as the square of half-extent
    /// `tree_radius` around its point (Dota: a tree holds the 2x2 gridnav cells around its lattice
    /// corner) and vision as a VisionTree circle of that radius. Absent: no trees.
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub(crate) trees: Vec<MobaTreeEntry>,
    #[serde(default, skip_serializing_if = "is_zero")]
    pub(crate) tree_radius: i32,
    /// Ground levels (nobu_map.lua `ground_levels`): lower ground does not see higher ground.
    /// Absent: flat, vision as on every map without them.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub(crate) ground_levels: Option<MobaGroundLevelsEntry>,
}

/// Levels at the corners of a square tile grid. `rows[y]` holds one digit per corner along +x; the
/// first digit of the first row stands at `origin`.
#[derive(Debug, Deserialize, Serialize, Clone, PartialEq, Eq)]
#[serde(deny_unknown_fields)]
pub(crate) struct MobaGroundLevelsEntry {
    pub(crate) origin: [i32; 2],
    pub(crate) tile: i32,
    pub(crate) rows: Vec<String>,
}

/// A tree of the map (E187 §5.5): its point, the original tree model kind (presentation only) and
/// the model variant.
#[derive(Debug, Deserialize, Serialize, Clone, PartialEq, Eq)]
#[serde(deny_unknown_fields)]
pub(crate) struct MobaTreeEntry {
    pub(crate) position: [i32; 2],
    pub(crate) kind: String,
    #[serde(default)]
    pub(crate) variant: u8,
}

fn default_wave_interval() -> u32 { 12 }

/// Attack, range, attack interval and armor of the lane structures.
#[derive(Debug, Deserialize, Serialize, Clone, Copy, PartialEq)]
#[serde(deny_unknown_fields)]
pub(crate) struct MobaStructureStatsEntry {
    pub(crate) tower_damage: i32,
    pub(crate) tower_attack_range: i32,
    pub(crate) tower_attack_interval_ms: i32,
    pub(crate) tower_armor: i32,
    pub(crate) nexus_tower_damage: i32,
    pub(crate) nexus_tower_attack_range: i32,
    pub(crate) nexus_tower_attack_interval_ms: i32,
    pub(crate) nexus_tower_armor: i32,
    pub(crate) inhibitor_armor: i32,
    pub(crate) base_armor: i32,
    /// Lane tower attack growth (E187: the original +4 at 30 s and every 45 s); absent is none.
    #[serde(default, skip_serializing_if = "is_zero")]
    pub(crate) tower_damage_growth: i32,
    #[serde(default, skip_serializing_if = "is_zero")]
    pub(crate) tower_damage_growth_first_seconds: i32,
    #[serde(default, skip_serializing_if = "is_zero")]
    pub(crate) tower_damage_growth_interval_seconds: i32,
    /// General tower attack and armor until their team's first inhibitor falls (E187: the original
    /// modifier_intensify); absent is none.
    #[serde(default, skip_serializing_if = "is_zero")]
    pub(crate) nexus_tower_intensify_damage: i32,
    #[serde(default, skip_serializing_if = "is_zero")]
    pub(crate) nexus_tower_intensify_armor: i32,
    /// HP per second each living structure of the kind regains (E187: the original
    /// StatusHealthRegen); absent is none.
    #[serde(default, skip_serializing_if = "is_zero")]
    pub(crate) tower_hp_regen: i32,
    #[serde(default, skip_serializing_if = "is_zero")]
    pub(crate) inhibitor_hp_regen: i32,
    #[serde(default, skip_serializing_if = "is_zero")]
    pub(crate) nexus_tower_hp_regen: i32,
    #[serde(default, skip_serializing_if = "is_zero")]
    pub(crate) base_hp_regen: i32,
}

impl Default for MobaStructureStatsEntry {
    /// The shipped training values (towers 110 attack, 650 range, 1 s; armor 12 / 15 / 13; no growth).
    fn default() -> Self {
        Self { tower_damage:110, tower_attack_range:650, tower_attack_interval_ms:1000, tower_armor:12,
            nexus_tower_damage:110, nexus_tower_attack_range:650, nexus_tower_attack_interval_ms:1000, nexus_tower_armor:15,
            inhibitor_armor:15, base_armor:13, tower_damage_growth:0, tower_damage_growth_first_seconds:0,
            tower_damage_growth_interval_seconds:0, nexus_tower_intensify_damage:0, nexus_tower_intensify_armor:0,
            tower_hp_regen:0, inhibitor_hp_regen:0, nexus_tower_hp_regen:0, base_hp_regen:0 }
    }
}

impl MobaStructureStatsEntry {
    fn is_valid(&self) -> bool {
        [self.tower_damage, self.nexus_tower_damage].iter().all(|v| (1..=10_000).contains(v))
            && [self.tower_attack_range, self.nexus_tower_attack_range].iter().all(|v| (1..=5_000).contains(v))
            && [self.tower_attack_interval_ms, self.nexus_tower_attack_interval_ms].iter().all(|v| (100..=10_000).contains(v))
            && [self.tower_armor, self.nexus_tower_armor, self.inhibitor_armor, self.base_armor].iter().all(|v| (0..=200).contains(v))
            && (0..=1000).contains(&self.tower_damage_growth)
            && (0..=3600).contains(&self.tower_damage_growth_first_seconds)
            && (if self.tower_damage_growth==0 {(0..=3600).contains(&self.tower_damage_growth_interval_seconds)}
                else {(1..=3600).contains(&self.tower_damage_growth_interval_seconds)})
            && (0..=10_000).contains(&self.nexus_tower_intensify_damage)
            && (0..=200).contains(&self.nexus_tower_intensify_armor)
            && [self.tower_hp_regen, self.inhibitor_hp_regen, self.nexus_tower_hp_regen, self.base_hp_regen]
                .iter().all(|v| (0..=1000).contains(v))
    }
}

/// Minion growth by match time: every `interval_seconds` adds the step percents, up to the caps.
#[derive(Debug, Deserialize, Serialize, Clone, Copy, PartialEq)]
#[serde(deny_unknown_fields)]
pub(crate) struct MobaMinionTimeGrowthEntry {
    pub(crate) interval_seconds: u32,
    pub(crate) hp_step_percent: u16,
    pub(crate) damage_step_percent: u16,
    pub(crate) max_hp_bonus_percent: u16,
    pub(crate) max_damage_bonus_percent: u16,
    /// Flat armor added every interval (E187: the original +1 every 300 s); absent is none.
    #[serde(default, skip_serializing_if = "is_zero_u16")]
    pub(crate) armor_step: u16,
}
fn is_zero_u16(value:&u16)->bool {*value==0}

impl Default for MobaMinionTimeGrowthEntry {
    /// The shipped training growth (+10 % HP and +5 % attack every 180 s, capped at +200 % / +100 %).
    fn default() -> Self {
        Self { interval_seconds:180, hp_step_percent:10, damage_step_percent:5, max_hp_bonus_percent:200, max_damage_bonus_percent:100, armor_step:0 }
    }
}

#[derive(Debug, Deserialize, Serialize, Clone)]
#[serde(deny_unknown_fields)]
pub(crate) struct MobaBaseStructuresEntry {
    pub(crate) minimum_spacing: i32,
    pub(crate) inhibitor_offset: i32,
    pub(crate) inhibitor_hp: i32,
    pub(crate) inhibitor_respawn_seconds: i32,
    pub(crate) nexus_tower_offset: i32,
    pub(crate) nexus_tower_hp: i32,
    pub(crate) nexus_tower_respawn_seconds: i32,
    pub(crate) nexus_tower_respawn_hp_percent: i32,
    pub(crate) siege_minion_id: String,
    pub(crate) super_minion: MobaMinionEntry,
    /// Training rule (default on): a fallen inhibitor swaps the lane's siege minions for super
    /// minions. Original maps turn it off and reinforce by minion lane_down_percent instead.
    #[serde(default = "default_true", skip_serializing_if = "is_true")]
    pub(crate) super_minion_replaces_siege: bool,
    /// Extra minions a fallen inhibitor calls for the attackers in its lane (E187: the original
    /// barracks waves); absent is none.
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub(crate) fall_reinforcements: Vec<MobaFallReinforcementEntry>,
    /// Base unlock: general towers within this distance of the base must be down (E187,
    /// war_magic.lua:838-861 radius 500); absent: every general tower of the side.
    #[serde(default, skip_serializing_if = "is_zero")]
    pub(crate) general_guard_radius: i32,
}

/// `count` minions of the map's `minion_id` wave group, `delay_seconds` after an inhibitor falls.
#[derive(Debug, Deserialize, Serialize, Clone, PartialEq)]
#[serde(deny_unknown_fields)]
pub(crate) struct MobaFallReinforcementEntry {
    pub(crate) delay_seconds: u32,
    pub(crate) minion_id: String,
    pub(crate) count: u32,
}

fn is_true(value:&bool)->bool {*value}

#[derive(Debug, Deserialize, Serialize, Clone)]
#[serde(deny_unknown_fields)]
pub(crate) struct MobaMinionEntry {
    pub(crate) id: String,
    pub(crate) count: u32,
    pub(crate) every: u32,
    pub(crate) hp: i32,
    pub(crate) damage: i32,
    pub(crate) attack_range: i32,
    pub(crate) move_speed: i32,
    #[serde(default = "default_minion_attack_interval_ms")]
    pub(crate) attack_interval_ms: i32,
    /// Optional first wave (1-based) of this group; absent is `every` (waves every, 2*every, ...).
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub(crate) first_wave: Option<u32>,
    /// Optional flat growth each time this group spawns again (added to hp and damage).
    #[serde(default, skip_serializing_if = "is_zero")]
    pub(crate) hp_per_wave: i32,
    #[serde(default, skip_serializing_if = "is_zero")]
    pub(crate) damage_per_wave: i32,
    #[serde(default, skip_serializing_if = "is_zero")]
    pub(crate) armor: i32,
    /// Optional later cadence: from wave `from_wave` the group spawns every `every` waves.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub(crate) late: Option<MobaMinionLateEntry>,
    /// HP, attack and armor percent when the defenders' inhibitor of this lane is down.
    #[serde(default = "default_percent", skip_serializing_if = "is_hundred")]
    pub(crate) lane_down_percent: u32,
    /// Percent while some but not all of the lane's soldier camps are down (E187, chubing.lua
    /// team_broken == 1); only maps with several camps per lane reach it.
    #[serde(default = "default_percent", skip_serializing_if = "is_hundred")]
    pub(crate) first_barracks_percent: u32,
    /// Optional per-lane count by lane id (E187: the original mid lane sends more); absent lanes
    /// spawn `count`.
    #[serde(default, skip_serializing_if = "BTreeMap::is_empty")]
    pub(crate) lane_counts: BTreeMap<String, u32>,
    /// Optional growth by the map's wave counter (E187: the original infantry counter A_count): a
    /// spawn on wave w grows w + offset times instead of by this group's own spawn count.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub(crate) wave_growth_offset: Option<i32>,
}
#[derive(Debug, Deserialize, Serialize, Clone, Copy, PartialEq)]
#[serde(deny_unknown_fields)]
pub(crate) struct MobaMinionLateEntry { pub(crate) from_wave: u32, pub(crate) every: u32 }
fn default_percent()->u32 {100}
fn is_hundred(value:&u32)->bool {*value==100}
fn default_minion_attack_interval_ms()->i32 {1000}
fn is_zero(value:&i32)->bool {*value==0}

#[derive(Debug, Deserialize, Serialize, Clone, Copy)]
#[serde(rename_all = "snake_case")]
pub(crate) enum MobaMapSurfaceKindEntry { River, Jungle }

#[derive(Debug, Deserialize, Serialize, Clone)]
#[serde(deny_unknown_fields)]
pub(crate) struct MobaMapSurfaceEntry {
    pub(crate) id: String,
    pub(crate) kind: MobaMapSurfaceKindEntry,
    pub(crate) width: i32,
    pub(crate) points: Vec<[i32; 2]>,
}

/// Terrain rectangles one map may have.
pub(crate) const MAX_TERRAIN_RECTS: usize = 1024;

#[derive(Debug, Deserialize, Serialize, Clone)]
#[serde(deny_unknown_fields)]
pub(crate) struct MobaTerrainEntry {
    pub(crate) id: String,
    pub(crate) min: [i32; 2],
    pub(crate) max: [i32; 2],
    /// Blocks movement but not vision (nobu's cliff edges); absent: blocks both.
    #[serde(default, skip_serializing_if = "std::ops::Not::not")]
    pub(crate) passes_vision: bool,
}

#[derive(Debug, Deserialize, Serialize, Clone)]
#[serde(deny_unknown_fields)]
pub(crate) struct MobaJungleEntry {
    #[serde(default)]
    pub(crate) death_children: Vec<MobaJungleMemberEntry>,
    #[serde(default)]
    pub(crate) additional_objective_buffs: Vec<MobaObjectiveBuffEntry>,
    #[serde(default)]
    pub(crate) personal_buff: Option<MobaObjectiveBuffEntry>,
    #[serde(default)]
    pub(crate) objective_buff: Option<MobaObjectiveBuffEntry>,
    #[serde(default)]
    pub(crate) members: Vec<MobaJungleMemberEntry>,
    #[serde(default)]
    pub(crate) patience_seconds: i32,
    #[serde(default)]
    pub(crate) soft_reset_seconds: i32,
    pub(crate) id: String,
    pub(crate) position: [i32; 2],
    pub(crate) hp: i32,
    pub(crate) damage: i32,
    pub(crate) move_speed: i32,
    pub(crate) attack_range: i32,
    pub(crate) leash_radius: i32,
    pub(crate) attack_interval_seconds: i32,
    pub(crate) respawn_seconds: i32,
    pub(crate) gold: u32,
    pub(crate) xp: u32,
    /// Exact attack interval (E187, e.g. 1.2 s); absent: `attack_interval_seconds`. It must round
    /// to `attack_interval_seconds`, which stays the whole-second presentation value.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub(crate) attack_interval_ms: Option<i32>,
    /// Playing time (after warmup) of the camp's first appearance; 0: at match start (E187).
    #[serde(default, skip_serializing_if = "is_zero")]
    pub(crate) first_spawn_seconds: i32,
    /// HP and attack the camp leader gains per respawn n (E187, eventforkill.lua CP_Monster).
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub(crate) respawn_growth: Option<MobaCampGrowthEntry>,
    /// Leader body armor and magic resistance (percent) (E187).
    #[serde(default, skip_serializing_if = "is_zero")]
    pub(crate) armor: i32,
    #[serde(default, skip_serializing_if = "is_zero")]
    pub(crate) magic_resistance: i32,
    /// Queryable unit tags of the leader body (`MOBA_UNIT_TAGS`), e.g. "boss" (E187).
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub(crate) tags: Vec<String>,
    /// The original game's reward (E187): replaces the training objective buffs in a match that
    /// plays by the original rules (game_rules); without them it is unused.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub(crate) original_reward: Option<MobaOriginalRewardEntry>,
    /// Unit template (presentation identity) of the leader body (E187 §5.4, the original neutral
    /// type); absent: the camp id.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub(crate) unit: Option<String>,
    /// Leader home relative to `position` (E187 §5.4: `position` is the camp center, every body
    /// stands at its own vmap point); absent: the leader stands at `position`.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub(crate) leader_offset: Option<[i32; 2]>,
    /// Each body comes back `respawn_seconds` after its own death at its own home (E187 §5.4,
    /// eventforkill.lua:388-437 / 467-512 respawn every neutral unit by itself, 120 s after its own death); false: the camp
    /// respawns as a whole once every body is down.
    #[serde(default, skip_serializing_if = "std::ops::Not::not")]
    pub(crate) unit_respawn: bool,
    /// The side whose jungle this camp is (E187 §5.4): jungle bots of a map with sided camps farm
    /// their own side's camps; absent: shared (corner camps, river, bosses).
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub(crate) side: Option<MobaTeamEntry>,
}

/// Leader HP / attack added per respawn (E187).
#[derive(Debug, Deserialize, Serialize, Clone, Copy, PartialEq, Eq)]
#[serde(deny_unknown_fields)]
pub(crate) struct MobaCampGrowthEntry {
    pub(crate) hp: i32,
    pub(crate) damage: i32,
}

/// How a camp's original reward picks among its buffs (E187).
#[derive(Debug, Deserialize, Serialize, Clone, Copy, PartialEq, Eq, Default)]
#[serde(rename_all = "snake_case")]
pub(crate) enum MobaBuffChoiceEntry {
    /// Every listed buff.
    #[default]
    All,
    /// One buff per kill: index (match seed + earlier kills of this camp) mod count.
    Rotation,
}

/// The original game's reward for killing a camp leader (E187): gold and XP for every hero of the
/// killing side, and team buffs.
#[derive(Debug, Deserialize, Serialize, Clone)]
#[serde(deny_unknown_fields)]
pub(crate) struct MobaOriginalRewardEntry {
    #[serde(default)]
    pub(crate) team_gold: u32,
    #[serde(default)]
    pub(crate) team_xp: u32,
    #[serde(default)]
    pub(crate) buff_choice: MobaBuffChoiceEntry,
    #[serde(default)]
    pub(crate) buffs: Vec<MobaObjectiveBuffEntry>,
}

/// Unit tags a camp may carry (E187). Rust: `omoba_template_ids::MobaUnitTag`.
pub(crate) const MOBA_UNIT_TAGS: &[&str] = &["boss"];

#[derive(Debug, Deserialize, Serialize, Clone)]
#[serde(deny_unknown_fields)]
pub(crate) struct MobaObjectiveBuffEntry {
    #[serde(default)]
    pub(crate) minion_aura: Option<MobaMinionAuraEntry>,
    #[serde(default)]
    pub(crate) transfer_on_kill: bool,
    pub(crate) buff_id: String,
    #[serde(default = "default_objective_max_stacks")]
    pub(crate) max_stacks: u32,
    pub(crate) duration_seconds: i32,
    #[serde(default)]
    pub(crate) attack_bonus: i32,
    #[serde(default)]
    pub(crate) armor_bonus: i32,
    pub(crate) lost_on_death: bool,
    /// Further stats (E187, the original bosses' modifiers), per stack: attack damage percent
    /// (DAMAGEOUTGOING_PERCENTAGE), spell amplification percent, attack speed, move speed percent,
    /// magic resistance (percent points, multiplied like the KV MAGICAL_RESISTANCE_BONUS), percent
    /// of max HP regenerated per second and flat mana regeneration.
    #[serde(default, skip_serializing_if = "MobaBuffStatsEntry::is_empty")]
    pub(crate) stats: MobaBuffStatsEntry,
}

#[derive(Debug, Deserialize, Serialize, Clone, Copy, Default, PartialEq, Eq)]
#[serde(deny_unknown_fields)]
pub(crate) struct MobaBuffStatsEntry {
    #[serde(default, skip_serializing_if = "is_zero")]
    pub(crate) damage_percent: i32,
    #[serde(default, skip_serializing_if = "is_zero")]
    pub(crate) spell_amp_percent: i32,
    #[serde(default, skip_serializing_if = "is_zero")]
    pub(crate) attack_speed: i32,
    #[serde(default, skip_serializing_if = "is_zero")]
    pub(crate) move_speed_percent: i32,
    #[serde(default, skip_serializing_if = "is_zero")]
    pub(crate) magic_resistance: i32,
    #[serde(default, skip_serializing_if = "is_zero")]
    pub(crate) hp_regen_max_percent: i32,
    #[serde(default, skip_serializing_if = "is_zero")]
    pub(crate) mana_regen: i32,
}

impl MobaBuffStatsEntry {
    pub(crate) fn is_empty(&self)->bool {*self==Self::default()}
    fn values(&self)->[i32;7] {
        [self.damage_percent,self.spell_amp_percent,self.attack_speed,self.move_speed_percent,
            self.magic_resistance,self.hp_regen_max_percent,self.mana_regen]
    }
    /// Each stat 0..=1000 (magic resistance and regeneration percent 0..=100).
    pub(crate) fn is_valid(&self)->bool {
        self.values().iter().all(|v|(0..=1000).contains(v))
            && self.magic_resistance<=100 && self.hp_regen_max_percent<=100
    }
}

fn default_objective_max_stacks()->u32 {1}

#[derive(Debug, Deserialize, Serialize, Clone, PartialEq, Eq)]
#[serde(deny_unknown_fields)]
pub(crate) struct MobaMinionAuraEntry {
    pub(crate) buff_id: String,
    pub(crate) radius: i32,
    pub(crate) attack_bonus: i32,
    pub(crate) armor_bonus: i32,
}

#[derive(Debug, Deserialize, Serialize, Clone)]
#[serde(deny_unknown_fields)]
pub(crate) struct MobaJungleMemberEntry {
    #[serde(default)]
    pub(crate) death_children: Vec<MobaJungleMemberEntry>,
    pub(crate) id: String,
    pub(crate) offset: [i32; 2],
    pub(crate) hp: i32,
    pub(crate) damage: i32,
    pub(crate) gold: u32,
    pub(crate) xp: u32,
    /// The member's own movement speed, attack range, exact attack interval, armor and magic
    /// resistance (E187 §5.4: a camp mixes original neutral types); absent: the leader's.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub(crate) move_speed: Option<i32>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub(crate) attack_range: Option<i32>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub(crate) attack_interval_ms: Option<i32>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub(crate) armor: Option<i32>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub(crate) magic_resistance: Option<i32>,
}

#[derive(Debug, Deserialize, Serialize, Clone)]
#[serde(deny_unknown_fields)]
pub(crate) struct MobaLaneEntry {
    pub(crate) id: String,
    /// The team that walks this lane in its own direction (E187 §5.1); absent: shared by both.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub(crate) team: Option<MobaTeamEntry>,
    pub(crate) waypoints: Vec<[i32; 2]>,
}

/// The original's two sides (E187): goodguys (織田, nobu_*) is lane side 0, badguys (聯軍, wl_*) side 1.
#[derive(Debug, Deserialize, Serialize, Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
#[serde(rename_all = "snake_case")]
pub(crate) enum MobaTeamEntry { Goodguys, Badguys }

impl MobaTeamEntry {
    pub(crate) fn side(self) -> u8 { match self { Self::Goodguys => 0, Self::Badguys => 1 } }
}

/// An axis-aligned rectangle (E187 §5.8).
#[derive(Debug, Deserialize, Serialize, Clone, Copy, PartialEq, Eq)]
#[serde(deny_unknown_fields)]
pub(crate) struct MobaBoundsEntry {
    pub(crate) min: [i32; 2],
    pub(crate) max: [i32; 2],
}

impl MobaBoundsEntry {
    fn is_valid(&self) -> bool {
        self.min.iter().chain(&self.max).all(|v| (-100_000..=100_000).contains(v))
            && self.min[0] < self.max[0] && self.min[1] < self.max[1]
    }
    fn contains(&self, p: [i32; 2]) -> bool {
        (0..2).all(|axis| self.min[axis] <= p[axis] && p[axis] <= self.max[axis])
    }
}

/// An explicit lane tower (E187 §5.2).
#[derive(Debug, Deserialize, Serialize, Clone)]
#[serde(deny_unknown_fields)]
pub(crate) struct MobaTowerEntry {
    pub(crate) team: MobaTeamEntry,
    pub(crate) lane: String,
    pub(crate) tier: u8,
    pub(crate) position: [i32; 2],
}

/// An explicit soldier camp of a lane (E187 §5.3).
#[derive(Debug, Deserialize, Serialize, Clone)]
#[serde(deny_unknown_fields)]
pub(crate) struct MobaBarracksEntry {
    pub(crate) team: MobaTeamEntry,
    pub(crate) lane: String,
    pub(crate) position: [i32; 2],
}

/// A per-team point: general tower, main base, fountain or hero spawn (E187).
#[derive(Debug, Deserialize, Serialize, Clone, Copy)]
#[serde(deny_unknown_fields)]
pub(crate) struct MobaTeamPointEntry {
    pub(crate) team: MobaTeamEntry,
    pub(crate) position: [i32; 2],
}

#[derive(Debug, Deserialize, Serialize, Clone, Copy, PartialEq, Eq)]
#[serde(rename_all = "snake_case")]
pub(crate) enum MobaShopKindEntry { Home, Side, Secret }

/// A shop (E187 §5.9); absent team: either side may use it.
#[derive(Debug, Deserialize, Serialize, Clone, Copy)]
#[serde(deny_unknown_fields)]
pub(crate) struct MobaShopEntry {
    pub(crate) kind: MobaShopKindEntry,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub(crate) team: Option<MobaTeamEntry>,
    pub(crate) position: [i32; 2],
}

fn validate_objective_buff_catalog(maps:&[MobaMapEntry],buffs:&[Entry])->Result<(),String> {
    for map in maps {
        let mut policies=BTreeMap::new();
        for camp in &map.jungle_camps {
            let mut ids=BTreeSet::new();
            // E187: the original reward's buffs are team leases like the objective buffs.
            for (personal,buff) in camp.objective_buff.iter().chain(&camp.additional_objective_buffs)
                .chain(camp.original_reward.iter().flat_map(|r|&r.buffs)).map(|b|(false,b))
                .chain(camp.personal_buff.iter().map(|b|(true,b))) {
                if !ids.insert(&buff.buff_id) {return Err(format!("duplicate camp buff '{}'",buff.buff_id));}
                if !buffs.iter().any(|b|b.id==buff.buff_id && !b.tombstone) {return Err(format!("unknown objective buff '{}'",buff.buff_id));}
                let policy=(personal,buff.duration_seconds,buff.attack_bonus,buff.armor_bonus,buff.max_stacks,buff.lost_on_death,buff.transfer_on_kill,buff.minion_aura.as_ref(),buff.stats);
                if policies.insert(&buff.buff_id,policy).is_some_and(|old|old!=policy) {
                    return Err(format!("inconsistent buff policy or scope '{}'",buff.buff_id));
                }
            }
        }
        for scope in [false,true] {
            if policies.values().filter(|p|p.0==scope).count()>32 {return Err("map exceeds 32 buff policies per scope".into());}
        }
        let mut auras=BTreeMap::new();
        for buff in map.jungle_camps.iter().flat_map(|c|c.objective_buff.iter().chain(&c.additional_objective_buffs)) {
            if let Some(aura)=&buff.minion_aura {
                if policies.contains_key(&aura.buff_id) || !buffs.iter().any(|b|b.id==aura.buff_id && !b.tombstone)
                    || auras.insert(&aura.buff_id,aura).is_some_and(|old|old!=aura) {
                    return Err(format!("invalid or inconsistent minion aura buff '{}'",aura.buff_id));
                }
            }
        }
    }
    Ok(())
}

fn camp_home_positions(camp:&MobaJungleEntry)->Vec<[i32;2]> {
    fn collect(nodes:&[MobaJungleMemberEntry],parent:[i32;2],out:&mut Vec<[i32;2]>) {
        for node in nodes {let home=[parent[0]+node.offset[0],parent[1]+node.offset[1]];
            out.push(home);collect(&node.death_children,home,out);}
    }
    let mut out=vec![camp.position];collect(&camp.death_children,camp.position,&mut out);
    collect(&camp.members,camp.position,&mut out);
    // E187 §5.4: a leader away from the camp center stands at its own home.
    if let Some([x,y])=camp.leader_offset {out.push([camp.position[0]+x,camp.position[1]+y]);}
    out
}

/// E187 §5.4 camp fields: leader template and offset, per-unit respawn and the members' own stats.
fn validate_camp_units(camp:&MobaJungleEntry)->Result<(),String> {
    let bad=||Err(format!("invalid camp unit, leader offset, unit respawn or member stats '{}'",camp.id));
    let radius=i64::from(camp.leash_radius)-20;
    let inside=|o:[i32;2]|o.iter().all(|v|(-500..=500).contains(v))
        && o.iter().map(|v|i64::from(*v)*i64::from(*v)).sum::<i64>()<=radius*radius;
    if camp.unit.as_deref().is_some_and(|unit|!valid_id(unit))
        || camp.leader_offset.is_some_and(|o|o==[0,0] || !inside(o)
            || camp.members.iter().any(|m|m.offset==o)) {return bad();}
    // A body that respawns by itself has no split children and is no objective or timed boss.
    if camp.unit_respawn && (!camp.death_children.is_empty() || camp.members.iter().any(|m|!m.death_children.is_empty())
        || camp.objective_buff.is_some() || camp.personal_buff.is_some() || !camp.additional_objective_buffs.is_empty()
        || camp.original_reward.is_some() || camp.first_spawn_seconds!=0 || camp.respawn_growth.is_some()) {return bad();}
    fn stats_ok(nodes:&[MobaJungleMemberEntry],leash:i32)->bool {
        nodes.iter().all(|m|m.move_speed.is_none_or(|v|(1..=2000).contains(&v))
            && m.attack_range.is_none_or(|v|(1..=1000).contains(&v) && v<leash)
            && m.attack_interval_ms.is_none_or(|v|(100..=10_000).contains(&v))
            && m.armor.is_none_or(|v|(0..=1000).contains(&v))
            && m.magic_resistance.is_none_or(|v|(0..=100).contains(&v))
            && stats_ok(&m.death_children,leash))
    }
    if !stats_ok(&camp.members,camp.leash_radius) || !stats_ok(&camp.death_children,camp.leash_radius) {return bad();}
    Ok(())
}

fn validate_camp_descendants(camp:&MobaJungleEntry)->Result<(),String> {
    fn walk(nodes:&[MobaJungleMemberEntry],parent:[i64;2],depth:u32,initial:bool,
        root:&MobaJungleEntry,count:&mut usize)->Result<(),String> {
        if nodes.len()>if initial {8}else{4} || (depth>2 && !nodes.is_empty()) {
            return Err(format!("invalid camp split bounds '{}'",root.id));
        }
        let mut offsets=BTreeSet::new();
        for node in nodes {
            *count+=1;
            let home=[parent[0]+i64::from(node.offset[0]),parent[1]+i64::from(node.offset[1])];
            let delta=[home[0]-i64::from(root.position[0]),home[1]-i64::from(root.position[1])];
            let radius=i64::from(root.leash_radius)-20;
            if *count>32 || !valid_id(&node.id) || !(1..=100_000).contains(&node.hp)
                || !(1..=10_000).contains(&node.damage) || node.gold>10_000 || node.xp>10_000
                || node.offset.iter().any(|v|!(-500..=500).contains(v))
                || node.offset==[0,0] || !offsets.insert(node.offset)
                || home.iter().any(|v|!(-100_000..=100_000).contains(v))
                || delta.iter().map(|v|v*v).sum::<i64>()>radius*radius {
                return Err(format!("invalid camp descendant '{}' in '{}'",node.id,root.id));
            }
            walk(&node.death_children,home,depth+1,false,root,count)?;
        }
        Ok(())
    }
    let mut count=1;let home=camp.position.map(i64::from);
    walk(&camp.death_children,home,1,false,camp,&mut count)?;
    walk(&camp.members,home,0,true,camp,&mut count)
}

fn valid_id(id:&str)->bool {
    !id.is_empty() && id.len()<=64
        && id.bytes().all(|b|b.is_ascii_lowercase() || b.is_ascii_digit() || b==b'_')
}

/// `hero_xp_scale` as integer per-mille: finite, 0.1..=10 and an exact multiple of 0.001.
pub(crate) fn hero_xp_scale_permille(scale: f64) -> Option<u32> {
    if !scale.is_finite() || !(0.1..=10.0).contains(&scale) { return None; }
    let permille = (scale * 1000.0).round();
    ((scale * 1000.0 - permille).abs() < 1e-6).then_some(permille as u32)
}

/// The source site's hero roster at a pinned commit (generated from source-catalog.lua).
#[derive(Debug, Deserialize, Serialize, Clone)]
#[serde(deny_unknown_fields)]
pub(crate) struct HeroSourceRoster {
    pub(crate) name: String,
    pub(crate) repository: String,
    pub(crate) commit: String,
    pub(crate) heroes: Vec<HeroSourceEntry>,
}

#[derive(Debug, Deserialize, Serialize, Clone)]
#[serde(deny_unknown_fields)]
pub(crate) struct HeroSourceEntry {
    pub(crate) id: String,
    #[serde(default)]
    pub(crate) name: String,
    #[serde(default)]
    pub(crate) listed_on_site: bool,
    /// The unit's stats as the source writes them (X_2.txt); absent fields stay None.
    #[serde(default)]
    pub(crate) stats: HeroSourceStats,
}

#[derive(Debug, Deserialize, Serialize, Clone, Default)]
#[serde(deny_unknown_fields)]
pub(crate) struct HeroSourceStats {
    pub(crate) primary: Option<String>,
    pub(crate) base_strength: Option<f64>,
    pub(crate) base_agility: Option<f64>,
    pub(crate) base_intelligence: Option<f64>,
    pub(crate) strength_gain: Option<f64>,
    pub(crate) agility_gain: Option<f64>,
    pub(crate) intelligence_gain: Option<f64>,
    pub(crate) health: Option<f64>,
    pub(crate) health_regen: Option<f64>,
    pub(crate) mana: Option<f64>,
    pub(crate) mana_regen: Option<f64>,
    pub(crate) starting_mana: Option<f64>,
    pub(crate) armor: Option<f64>,
    pub(crate) magic_resistance: Option<f64>,
    pub(crate) attack_damage_min: Option<f64>,
    pub(crate) attack_damage_max: Option<f64>,
    pub(crate) attack_rate: Option<f64>,
    pub(crate) attack_range: Option<f64>,
    pub(crate) movement_speed: Option<f64>,
    pub(crate) turn_rate: Option<f64>,
    /// AttackAcquisitionRange (inherited from npc_dota_hero_base when the unit omits it).
    pub(crate) acquisition_range: Option<f64>,
}

impl HeroSourceStats {
    /// `primary_attribute` code shared with HeroStats: 0 strength, 1 agility, 2 intelligence, 3 universal.
    pub(crate) fn primary_code(&self)->Option<u8> {
        match self.primary.as_deref() {Some("strength")=>Some(0),Some("agility")=>Some(1),Some("intelligence")=>Some(2),Some("universal")=>Some(3),_=>None}
    }
    /// Every required stat, in HeroSourceStatsConst field order (starting_mana is optional).
    pub(crate) fn required(&self)->[(&'static str,Option<f64>);19] {
        [("base_strength",self.base_strength),("base_agility",self.base_agility),("base_intelligence",self.base_intelligence),
         ("strength_gain",self.strength_gain),("agility_gain",self.agility_gain),("intelligence_gain",self.intelligence_gain),
         ("health",self.health),("health_regen",self.health_regen),("mana",self.mana),("mana_regen",self.mana_regen),
         ("armor",self.armor),("magic_resistance",self.magic_resistance),
         ("attack_damage_min",self.attack_damage_min),("attack_damage_max",self.attack_damage_max),
         ("attack_rate",self.attack_rate),("attack_range",self.attack_range),
         ("movement_speed",self.movement_speed),("turn_rate",self.turn_rate),("acquisition_range",self.acquisition_range)]
    }
    /// Complete and plausible: every required stat present, finite and within bounds the
    /// fixed-point runtime can hold; positive where zero would break play.
    pub(crate) fn validate(&self,source:&str)->Result<(),String> {
        if self.primary_code().is_none() {return Err(format!("source hero '{source}' has no known primary attribute"));}
        for (name,value) in self.required().into_iter().chain(std::iter::once(("starting_mana",self.starting_mana.or(Some(0.0))))) {
            let value=value.ok_or_else(||format!("source hero '{source}' unit stats lack {name}"))?;
            if !value.is_finite() || !(0.0..=100_000.0).contains(&value) {
                return Err(format!("source hero '{source}' {name}={value} is outside 0..=100000"));
            }
        }
        for (name,value) in [("health",self.health),("attack_rate",self.attack_rate),("attack_range",self.attack_range),("movement_speed",self.movement_speed),("acquisition_range",self.acquisition_range)] {
            if value.unwrap_or(0.0)<=0.0 {return Err(format!("source hero '{source}' {name} must be positive"));}
        }
        if self.attack_damage_max<self.attack_damage_min {return Err(format!("source hero '{source}' attack damage max is below min"));}
        Ok(())
    }
}

/// Every hero in the game is a source hero or explicitly test-only. A playable hero names exactly
/// one roster hero (`<roster name>@<roster commit>:<id>`), each roster hero at most once; a hero
/// with neither marker, or both, fails the content build. A skill-set variant (`variant_of`, D22)
/// names its base's roster hero, which stays claimed by the base.
pub(crate) fn validate_hero_sources(heroes:&[HeroEntry],roster:Option<&HeroSourceRoster>)->Result<(),String> {
    let mut claimed=BTreeSet::new();
    for hero in heroes.iter().filter(|hero|!hero.tombstone) {
        if let Some(base)=&hero.variant_of {
            let of=heroes.iter().find(|other|!other.tombstone && &other.id==base)
                .ok_or_else(||format!("hero '{}' is a variant of '{base}', which is not a hero",hero.id))?;
            if of.variant_of.is_some() || hero.source_ref.is_none() || of.source_ref!=hero.source_ref {
                return Err(format!("hero '{}': a variant names its base '{base}' source_ref, and the base is no variant",hero.id));
            }
        }
        if let Some(id)=&hero.source_stats {
            if !hero.test_only {return Err(format!("hero '{}': source_stats is for test_only heroes (a playable hero uses source_ref)",hero.id));}
            let entry=roster.and_then(|roster|roster.heroes.iter().find(|entry|&entry.id==id))
                .ok_or_else(||format!("hero '{}' source_stats names '{id}', which is not a roster hero",hero.id))?;
            entry.stats.validate(id).map_err(|error|format!("hero '{}': {error}",hero.id))?;
        }
        match (&hero.source_ref,hero.test_only) {
            (Some(_),true)=>return Err(format!("hero '{}' is both test_only and source_ref; pick one",hero.id)),
            (None,false)=>return Err(format!("hero '{}' has no source_ref: only heroes of the source site may be in the game (mark fixtures test_only)",hero.id)),
            (None,true)=>{}
            (Some(source),false)=>{
                let roster=roster.ok_or_else(||format!("hero '{}' has a source_ref but the content has no hero_sources roster",hero.id))?;
                let (name,rest)=source.split_once('@').ok_or_else(||format!("hero '{}' source_ref '{source}' is not <site>@<commit>:<id>",hero.id))?;
                let (commit,id)=rest.split_once(':').ok_or_else(||format!("hero '{}' source_ref '{source}' is not <site>@<commit>:<id>",hero.id))?;
                if name!=roster.name || commit!=roster.commit {
                    return Err(format!("hero '{}' source_ref '{source}' does not match the roster {}@{}",hero.id,roster.name,roster.commit));
                }
                let Some(entry)=roster.heroes.iter().find(|entry|entry.id==id) else {
                    return Err(format!("hero '{}' source_ref names '{id}', which is not a hero of {}",hero.id,roster.name));
                };
                // A playable hero takes its stats from the source unit; they must be complete.
                entry.stats.validate(id).map_err(|error|format!("hero '{}': {error}",hero.id))?;
                if hero.variant_of.is_none() && !claimed.insert(id.to_owned()) {
                    return Err(format!("source hero '{id}' is claimed by more than one hero (second: '{}')",hero.id));
                }
            }
        }
    }
    Ok(())
}

/// E187 (nobu-map-comparison.md §5.1-5.3, 5.8, 5.9): per-team lanes, explicit towers, soldier
/// camps, general towers, team points, shops and bounds. Every field is optional; a map without
/// them keeps the derived layout.
fn validate_moba_map_layout(map: &MobaMapEntry) -> Result<(), String> {
    let bad = |what: &str| Err(format!("invalid {what} in MOBA map '{}'", map.id));
    let teams = [MobaTeamEntry::Goodguys, MobaTeamEntry::Badguys];
    let team_lanes = map.lanes.iter().any(|lane| lane.team.is_some());
    // Lane ids of the match: per team the same three ids, one lane per (team, id).
    let ids: BTreeSet<&str> = map.lanes.iter().map(|lane| lane.id.as_str()).collect();
    if team_lanes {
        for team in teams {
            let own: Vec<&str> = map.lanes.iter().filter(|lane| lane.team == Some(team)).map(|lane| lane.id.as_str()).collect();
            if map.lanes.iter().any(|lane| lane.team.is_none()) || own.len() != 3
                || own.iter().copied().collect::<BTreeSet<_>>() != ids { return bad("per-team lanes"); }
        }
    }
    for b in [map.bounds, map.world_bounds, map.minimap_bounds].into_iter().flatten() {
        if !b.is_valid() { return bad("bounds"); }
    }
    let point_ok = |p: [i32; 2]| p.iter().all(|v| (-100_000..=100_000).contains(v))
        && map.bounds.is_none_or(|b| b.contains(p));
    // Camp homes (leader positions; members stay within the leash) and lanes inside the bounds.
    if map.lanes.iter().flat_map(|lane| lane.waypoints.iter().copied())
        .chain(map.jungle_camps.iter().map(|camp| camp.position))
        .any(|p| !point_ok(p)) { return bad("lane or camp outside bounds"); }
    // Explicit towers: per team and lane, tiers 1..n with one or two towers each, every lane.
    if !map.towers.is_empty() {
        if map.tower_layers.is_some() || map.towers.len() > 64 { return bad("explicit towers"); }
        let mut tiers = BTreeMap::<(MobaTeamEntry, &str), BTreeMap<u8, usize>>::new();
        for tower in &map.towers {
            if !ids.contains(tower.lane.as_str()) || !(1..=8).contains(&tower.tier) || !point_ok(tower.position) {
                return bad("explicit tower");
            }
            *tiers.entry((tower.team, tower.lane.as_str())).or_default().entry(tower.tier).or_default() += 1;
        }
        for team in teams {
            for id in &ids {
                let Some(lane) = tiers.get(&(team, *id)) else { return bad("explicit towers of a lane"); };
                if lane.values().any(|count| *count > 2) || lane.keys().copied().ne(1..=lane.len() as u8) {
                    return bad("explicit tower tiers");
                }
            }
        }
    }
    // Explicit soldier camps and general towers come together and need the base structure rules.
    if map.barracks.is_empty() != map.general_towers.is_empty()
        || (!map.barracks.is_empty() && map.base_structures.is_none()) { return bad("barracks and general towers"); }
    if !map.barracks.is_empty() {
        for team in teams {
            for id in &ids {
                let count = map.barracks.iter().filter(|b| b.team == team && b.lane == *id).count();
                if !(1..=4).contains(&count) { return bad("soldier camps of a lane"); }
            }
            if !(1..=8).contains(&map.general_towers.iter().filter(|g| g.team == team).count()) { return bad("general towers"); }
        }
        if map.barracks.iter().any(|b| !ids.contains(b.lane.as_str()) || !point_ok(b.position))
            || map.general_towers.iter().any(|g| !point_ok(g.position)) { return bad("soldier camp or general tower"); }
    }
    // One base and one fountain per team; up to 16 hero spawns per team.
    for (points, most) in [(&map.bases, 1), (&map.fountains, 1), (&map.hero_spawns, 16)] {
        if points.is_empty() { continue; }
        for team in teams {
            if !(1..=most).contains(&points.iter().filter(|p| p.team == team).count()) { return bad("team points"); }
        }
        if points.iter().any(|p| !point_ok(p.position)) { return bad("team point outside bounds"); }
    }
    if map.shops.len() > 16 || map.shops.iter().any(|shop| !point_ok(shop.position))
        || (map.shops.is_empty() && map.shop_radius != 0)
        || (!map.shops.is_empty() && !(1..=5000).contains(&map.shop_radius)) { return bad("shops"); }
    // Trees (E187 §5.5): up to 4096, a radius only with trees, points inside the bounds.
    if map.trees.len() > 4096 || map.trees.is_empty() != (map.tree_radius == 0)
        || (!map.trees.is_empty() && !(1..=256).contains(&map.tree_radius))
        || map.trees.iter().any(|tree| !point_ok(tree.position) || !valid_id(&tree.kind) || tree.variant > 15) {
        return bad("trees");
    }
    // Ground levels: a full rectangle of digits, 2..=256 corners a side.
    if let Some(ground) = &map.ground_levels {
        let columns = ground.rows.first().map_or(0, String::len);
        if !(2..=256).contains(&ground.rows.len()) || !(2..=256).contains(&columns) || !(1..=1024).contains(&ground.tile)
            || ground.origin.iter().any(|v| !(-100_000..=100_000).contains(v))
            || ground.rows.iter().any(|row| row.len() != columns || !row.bytes().all(|digit| digit.is_ascii_digit())) {
            return bad("ground levels");
        }
    }
    Ok(())
}

pub(crate) fn validate_moba_maps(maps: &[MobaMapEntry]) -> Result<(), String> {
    let mut ids = BTreeSet::new();
    if maps.len() > 32 { return Err("MOBA map catalog exceeds 32 maps".into()); }
    for map in maps {
        if !valid_id(&map.id) || !ids.insert(&map.id)
            || !(2000..=100_000).contains(&map.lane_length)
            || map.tower_offset < 300
            || map.tower_hp.is_some_and(|hp| !(1..=100_000).contains(&hp))
            || map.base_hp.is_some_and(|hp| !(1..=100_000).contains(&hp))
            || map.hero_xp_scale.is_some_and(|scale| hero_xp_scale_permille(scale).is_none())
            || !matches!(map.base_unlock.as_str(), "all_lane_towers" | "any_lane_towers")
            || map.lanes.len() != if map.lanes.iter().any(|lane| lane.team.is_some()) {6} else {3}
        { return Err(format!("invalid MOBA map '{}'", map.id)); }
        validate_moba_map_layout(map)?;
        if let Some(layers) = &map.tower_layers {
            if layers.is_empty() || layers.len() > 8
                || layers.iter().any(|offset| *offset < 300)
                || layers.windows(2).any(|pair| i64::from(pair[0]) - i64::from(pair[1]) < 200)
            {
                return Err(format!("invalid outer-to-inner tower layers in MOBA map '{}'", map.id));
            }
        }
        let mut lanes = BTreeSet::new();
        // Units of one wave in one lane with the per-lane counts (E187), the largest over the map's
        // lanes and the default count, leaving out the group `skip`.
        let largest_lane_wave=|skip:&str| map.lanes.iter().map(|lane|Some(lane.id.as_str())).chain([None])
            .map(|lane|map.minion_wave.iter().filter(|entry|entry.id!=skip)
                .map(|entry|u64::from(lane.and_then(|id|entry.lane_counts.get(id)).copied().unwrap_or(entry.count))).sum::<u64>())
            .max().unwrap_or(0);
        if let Some(rules) = &map.base_structures {
            let inner = map.tower_layers.as_ref().and_then(|v|v.last()).copied().unwrap_or(map.tower_offset);
            let m = &rules.super_minion;
            if !(1..=1000).contains(&rules.minimum_spacing)
                || i64::from(rules.nexus_tower_offset)<i64::from(rules.minimum_spacing)
                || i64::from(rules.inhibitor_offset)-i64::from(rules.nexus_tower_offset)<i64::from(rules.minimum_spacing)
                || i64::from(inner)-i64::from(rules.inhibitor_offset)<i64::from(rules.minimum_spacing)
                || !(40..inner).contains(&rules.inhibitor_offset)
                || !(20..rules.inhibitor_offset).contains(&rules.nexus_tower_offset)
                || !(1..=100_000).contains(&rules.inhibitor_hp)
                || !(1..=100_000).contains(&rules.nexus_tower_hp)
                // 0 = never rebuilt (the original game's soldier camps and general towers, E187).
                || !(0..=3600).contains(&rules.inhibitor_respawn_seconds)
                || !(0..=3600).contains(&rules.nexus_tower_respawn_seconds)
                || !(1..=100).contains(&rules.nexus_tower_respawn_hp_percent)
                || !map.minion_wave.iter().any(|entry| entry.id==rules.siege_minion_id)
                || largest_lane_wave(&rules.siege_minion_id)+2>16
                || !valid_id(&m.id) || map.minion_wave.iter().any(|entry|entry.id==m.id)
                || m.count!=1 || m.every!=1 || !m.lane_counts.is_empty() || !(1..=100_000).contains(&m.hp)
                || !(1..=10_000).contains(&m.damage) || !(1..=1000).contains(&m.attack_range)
                || !(1..=2000).contains(&m.move_speed) || !(1..=10000).contains(&m.attack_interval_ms)
                || !(0..=5000).contains(&rules.general_guard_radius) {
                return Err(format!("invalid base structure rules in '{}'", map.id));
            }
            // Fall reinforcements name a regular wave group and stay within the wave bounds.
            if rules.fall_reinforcements.len()>16 || rules.fall_reinforcements.iter().any(|extra|
                !(1..=3600).contains(&extra.delay_seconds) || !(1..=16).contains(&extra.count)
                    || !map.minion_wave.iter().any(|entry|entry.id==extra.minion_id)) {
                return Err(format!("invalid inhibitor fall reinforcements in '{}'", map.id));
            }
        }
        let mut camps = BTreeSet::new();
        if map.jungle_camps.len() > 32 { return Err("MOBA map exceeds 32 jungle camps".into()); }
        for camp in &map.jungle_camps {
            if camp.additional_objective_buffs.len()>4
                || camp.objective_buff.iter().chain(&camp.additional_objective_buffs).any(|b|b.transfer_on_kill
                    || (b.duration_seconds==0 && b.lost_on_death))
                || camp.personal_buff.as_ref().is_some_and(|b|b.minion_aura.is_some() || b.max_stacks!=1 || b.duration_seconds==0
                    || (b.transfer_on_kill && !b.lost_on_death) || !b.stats.is_empty()) {
                return Err(format!("invalid personal/transfer buff policy for '{}'",camp.id));
            }
            // E187: the original reward pays every hero of the killing side and grants team leases
            // (no minion aura, no kill transfer); a rotation needs at least two buffs to rotate.
            if camp.original_reward.as_ref().is_some_and(|r| r.team_gold>10_000 || r.team_xp>10_000 || r.buffs.len()>4
                || (r.team_gold==0 && r.team_xp==0 && r.buffs.is_empty())
                || (r.buff_choice==MobaBuffChoiceEntry::Rotation && r.buffs.len()<2)
                || r.buffs.iter().any(|b|b.minion_aura.is_some() || b.transfer_on_kill || (b.duration_seconds==0 && b.lost_on_death))) {
                return Err(format!("invalid original reward for '{}'",camp.id));
            }
            if camp.objective_buff.iter().chain(&camp.additional_objective_buffs).chain(camp.personal_buff.iter())
                .chain(camp.original_reward.iter().flat_map(|r|&r.buffs)).any(|b| !valid_id(&b.buff_id)
                || b.minion_aura.as_ref().is_some_and(|a| !valid_id(&a.buff_id) || a.buff_id==b.buff_id
                    || !(1..=3000).contains(&a.radius) || !(0..=1000).contains(&a.attack_bonus)
                    || !(0..=1000).contains(&a.armor_bonus) || (a.attack_bonus==0 && a.armor_bonus==0))
                || !(1..=16).contains(&b.max_stacks)
                || !(0..=3600).contains(&b.duration_seconds) || !(0..=1000).contains(&b.attack_bonus)
                || !(0..=1000).contains(&b.armor_bonus) || !b.stats.is_valid()
                || (b.attack_bonus==0 && b.armor_bonus==0 && b.stats.is_empty())) {
                return Err(format!("invalid objective buff for '{}'",camp.id));
            }
            // E187 boss fields: first appearance, respawn growth, defenses, exact attack interval, tags.
            let mut tags=BTreeSet::new();
            if !(0..=7200).contains(&camp.first_spawn_seconds)
                || camp.respawn_growth.is_some_and(|g|!(0..=100_000).contains(&g.hp) || !(0..=10_000).contains(&g.damage))
                || !(0..=1000).contains(&camp.armor) || !(0..=100).contains(&camp.magic_resistance)
                || camp.attack_interval_ms.is_some_and(|ms|!(100..=10_000).contains(&ms)
                    || ((ms+500)/1000).max(1)!=camp.attack_interval_seconds)
                || camp.tags.iter().any(|tag|!MOBA_UNIT_TAGS.contains(&tag.as_str()) || !tags.insert(tag)) {
                return Err(format!("invalid boss timing, growth, defense, interval or tags for camp '{}'",camp.id));
            }
            if camp.members.len()>8 || !(0..=30).contains(&camp.patience_seconds)
                || !(0..=10).contains(&camp.soft_reset_seconds)
                || (camp.patience_seconds==0)!=(camp.soft_reset_seconds==0) {
                return Err(format!("invalid camp group/reset '{}'",camp.id));
            }
            validate_camp_descendants(camp)?;
            validate_camp_units(camp)?;
            if !valid_id(&camp.id) || !camps.insert(&camp.id)
                || camp.position.iter().any(|v| !(-100_000..=100_000).contains(v))
                || !(1..=100_000).contains(&camp.hp) || !(1..=10_000).contains(&camp.damage)
                || !(1..=2000).contains(&camp.move_speed) || !(1..=1000).contains(&camp.attack_range)
                || !(100..=5000).contains(&camp.leash_radius) || camp.attack_range >= camp.leash_radius
                || !(1..=10).contains(&camp.attack_interval_seconds) || !(1..=3600).contains(&camp.respawn_seconds)
                || camp.gold > 10_000 || camp.xp > 10_000
            { return Err(format!("invalid MOBA jungle camp '{}' in '{}'", camp.id, map.id)); }
        }
        if !(1..=300).contains(&map.wave_interval_seconds) || map.minion_wave.len()>4
            || map.first_wave_seconds.is_some_and(|s| s>600)
            || map.structure_stats.is_some_and(|s| !s.is_valid())
            || map.minion_time_growth.is_some_and(|g| !(1..=3600).contains(&g.interval_seconds) || g.hp_step_percent>100
                || g.damage_step_percent>100 || g.max_hp_bonus_percent>1000 || g.max_damage_bonus_percent>1000
                || g.armor_step>100) {
            return Err(format!("invalid minion wave in '{}'",map.id));
        }
        let mut minions=BTreeSet::new();let mut wave_count=0u64;
        for minion in &map.minion_wave {
            wave_count+=u64::from(minion.count);
            if !valid_id(&minion.id) || !minions.insert(&minion.id) || !(1..=8).contains(&minion.count)
                || !(1..=100).contains(&minion.every) || !(1..=100_000).contains(&minion.hp)
                || !(1..=10_000).contains(&minion.damage) || !(1..=1000).contains(&minion.attack_range)
                || !(1..=2000).contains(&minion.move_speed) || !(1..=10000).contains(&minion.attack_interval_ms)
                || minion.first_wave.is_some_and(|w| !(1..=1000).contains(&w))
                || !(0..=1000).contains(&minion.hp_per_wave) || !(0..=100).contains(&minion.damage_per_wave)
                || !(0..=100).contains(&minion.armor)
                || minion.late.is_some_and(|late| !(1..=100).contains(&late.every)
                    || late.from_wave<=minion.first_wave.unwrap_or(minion.every) || late.from_wave>10_000)
                || !(1..=1000).contains(&minion.lane_down_percent)
                || !(1..=1000).contains(&minion.first_barracks_percent)
                || minion.wave_growth_offset.is_some_and(|offset| !(-8..=8).contains(&offset))
                || minion.lane_counts.iter().any(|(lane,count)|!(1..=8).contains(count)
                    || !map.lanes.iter().any(|entry|&entry.id==lane)) {
                return Err(format!("invalid minion '{}' in '{}'",minion.id,map.id));
            }
        }
        if wave_count>16 || largest_lane_wave("")>16 || (!map.minion_wave.is_empty() && !map.minion_wave.iter().any(|m|m.every==1)) {
            return Err(format!("minion wave exceeds 16 units or lacks a regular group in '{}'",map.id));
        }
        // Shared lanes meet at the two common bases; per-team lanes (E187 §5.1) each start at their
        // own side and are checked in validate_moba_map_layout.
        let team_lanes = map.lanes.iter().any(|lane| lane.team.is_some());
        let start = map.lanes.first().and_then(|lane| lane.waypoints.first());
        let end = map.lanes.first().and_then(|lane| lane.waypoints.last());
        if start.is_none() || end.is_none() || start == end {
            return Err(format!("invalid shared base endpoints in MOBA map '{}'", map.id));
        }
        for lane in &map.lanes {
            if !valid_id(&lane.id) || !lanes.insert((lane.team, &lane.id))
                || !(2..=16).contains(&lane.waypoints.len())
                || (!team_lanes && (lane.waypoints.first() != start || lane.waypoints.last() != end))
                || lane.waypoints.iter().flatten().any(|v| !(-100_000..=100_000).contains(v))
                || lane.waypoints.windows(2).any(|p| p[0] == p[1])
            { return Err(format!("invalid MOBA lane '{}' in '{}'", lane.id, map.id)); }
        }
        // Use route arc length, not the old horizontal side scalar. Coordinates
        // are validated above; integer roots conservatively round each segment.
        let shortest=map.lanes.iter().map(|lane|lane.waypoints.windows(2).map(|pair| {
            let dx=i64::from(pair[1][0])-i64::from(pair[0][0]);
            let dy=i64::from(pair[1][1])-i64::from(pair[0][1]);
            ((dx*dx+dy*dy) as u64).isqrt()
        }).sum::<u64>()).min().unwrap_or(0);
        if i64::from(map.tower_offset)*2>=shortest as i64
            || map.tower_layers.as_ref().is_some_and(|layers|layers.iter().any(|&offset|i64::from(offset)*2>=shortest as i64)) {
            return Err(format!("tower offsets exceed lane arc length in '{}'",map.id));
        }
        // Presentation is bounded by existing public geometry. It never expands
        // fog geometry, lane paths, camp leashes or collision.
        let geometry = map.lanes.iter().flat_map(|lane| lane.waypoints.iter().copied())
            .chain(map.jungle_camps.iter().flat_map(|camp|camp_home_positions(camp).into_iter()))
            .chain(map.terrain.iter().flat_map(|region| [region.min, region.max]));
        let bounds = geometry.fold([i32::MAX, i32::MAX, i32::MIN, i32::MIN], |b, p|
            [b[0].min(p[0]), b[1].min(p[1]), b[2].max(p[0]), b[3].max(p[1])]);
        let mut surface_ids = BTreeSet::new();
        let mut surface_points = 0;
        if map.presentation_surfaces.len() > 32 { return Err("MOBA map exceeds 32 presentation surfaces".into()); }
        for surface in &map.presentation_surfaces {
            surface_points += surface.points.len();
            let (shape_valid, margin) = match surface.kind {
                MobaMapSurfaceKindEntry::River => ((2..=16).contains(&surface.points.len())
                    && (10..=200).contains(&surface.width)
                    && !surface.points.windows(2).any(|p| p[0] == p[1]), (i64::from(surface.width)+1)/2),
                MobaMapSurfaceKindEntry::Jungle => (surface.width == 0 && surface.points.len() == 2
                    && surface.points[0][0] < surface.points[1][0]
                    && surface.points[0][1] < surface.points[1][1], 0),
            };
            if !valid_id(&surface.id) || !surface_ids.insert(&surface.id) || !shape_valid || surface_points > 256
                || surface.points.iter().any(|p| (0..2).any(|axis|
                    i64::from(p[axis])-margin < i64::from(bounds[axis])
                    || i64::from(p[axis])+margin > i64::from(bounds[axis+2]))) {
                return Err(format!("invalid public presentation surface '{}' in '{}'",surface.id,map.id));
            }
        }
        let mut terrain_ids = BTreeSet::new();
        let mut brush_ids = BTreeSet::new();
        if map.brushes.len() > 32 { return Err("MOBA map exceeds 32 brushes".into()); }
        for brush in &map.brushes {
            if !valid_id(&brush.id) || !brush_ids.insert(&brush.id) || brush.passes_vision
                || (0..2).any(|axis| brush.min[axis] < bounds[axis] || brush.max[axis] > bounds[axis+2]
                    || brush.min[axis] >= brush.max[axis]) {
                return Err(format!("invalid MOBA brush '{}' in '{}'",brush.id,map.id));
            }
        }
        // 1024: nobu has 305 gridnav rectangles (E187 §5.6) and 622 cliff rectangles. The bridge's
        // OM_MAX_TERRAIN_RECTS carries the same number.
        if map.terrain.len() > MAX_TERRAIN_RECTS { return Err(format!("MOBA map '{}' exceeds {MAX_TERRAIN_RECTS} terrain rectangles",map.id)); }
        let clearance = map.lane_clearance.unwrap_or(100);
        if !(20..=100).contains(&clearance) { return Err(format!("invalid lane clearance in '{}'",map.id)); }
        use omoba_sim::{Fixed64,Vec2};
        let p=|[x,y]:[i32;2]| Vec2::new(Fixed64::from_i32(x),Fixed64::from_i32(y));
        // Hero spawns: the authored points (E187), else five ranks out from each end of mid.
        let hero_spawns:Vec<Vec2> = if !map.hero_spawns.is_empty() {
            map.hero_spawns.iter().map(|spawn|p(spawn.position)).collect()
        } else {
            let mid = map.lanes.iter().find(|lane| lane.id == "mid").unwrap_or(&map.lanes[0]);
            (0..2).flat_map(|side| {
                let index = if side == 0 { 0 } else { mid.waypoints.len()-1 };
                let next = if side == 0 { 1 } else { index-1 };
                let origin = p(mid.waypoints[index]);
                let direction = p(mid.waypoints[next])-origin;
                (0..5).map(move |rank| origin+direction*(Fixed64::from_i32(120+rank*60)/direction.length()))
            }).collect()
        };
        for terrain in &map.terrain {
            if !valid_id(&terrain.id) || !terrain_ids.insert(&terrain.id)
                || terrain.min.iter().chain(&terrain.max).any(|v| !(-100_000..=100_000).contains(v))
                || terrain.min[0]>=terrain.max[0] || terrain.min[1]>=terrain.max[1] {
                return Err(format!("invalid MOBA terrain '{}' in '{}'",terrain.id,map.id));
            }
        }
        // Trees block movement like terrain (E187 §5.5): the same spawn, lane and camp checks.
        let tree_squares = map.trees.iter().enumerate().map(|(index, tree)| {
            let [x, y] = tree.position;
            MobaTerrainEntry { id: format!("tree {index}"), min: [x - map.tree_radius, y - map.tree_radius],
                max: [x + map.tree_radius, y + map.tree_radius], passes_vision: false }
        });
        for terrain in map.terrain.iter().cloned().chain(tree_squares) {
            let polygon=[p(terrain.min),p([terrain.max[0],terrain.min[1]]),p(terrain.max),p([terrain.min[0],terrain.max[1]])];
            for &spawn in &hero_spawns {
                if omoba_sim::terrain::swept_circle_hits_polygon(spawn,spawn,Fixed64::from_i32(20),&polygon) {
                    return Err(format!("MOBA terrain '{}' blocks hero spawn in '{}'",terrain.id,map.id));
                }
            }
            // Keep lane spawn/structure corridors clear. Jungle AI already
            // navigates public obstacles; only its home body must be clear.
            // Every public route point and the segment between neighbours must
            // be walkable by a hero body (E070): name the exact edge on failure.
            for lane in &map.lanes {
                if let Some((index, edge)) = lane.waypoints.windows(2).enumerate().find(|(_, edge)| omoba_sim::terrain::swept_circle_hits_polygon(
                    p(edge[0]),p(edge[1]),Fixed64::from_i32(clearance),&polygon)) {
                    return Err(format!("MOBA terrain '{}' blocks lane '{}' segment {} ({},{})->({},{}) in '{}'",
                        terrain.id,lane.id,index,edge[0][0],edge[0][1],edge[1][0],edge[1][1],map.id));
                }
            }
            for camp in &map.jungle_camps {
                for point in camp_home_positions(camp) {
                    if omoba_sim::terrain::swept_circle_hits_polygon(p(point),p(point),Fixed64::from_i32(20),&polygon) {
                        return Err(format!("MOBA terrain '{}' blocks camp member '{}'",terrain.id,camp.id));
                    }
                }
                if omoba_sim::terrain::swept_circle_hits_polygon(p(camp.position),p(camp.position),
                    Fixed64::from_i32(20),&polygon) {
                    return Err(format!("MOBA terrain '{}' blocks jungle home '{}' in '{}'",terrain.id,camp.id,map.id));
                }
            }
        }
    }
    Ok(())
}

impl Default for MobaEconomyRules {
    fn default() -> Self {
        // Legacy TD-only manifests omit the entire MOBA rules section.
        Self { objective_comeback: Default::default(), death_streak_basis_points: Vec::new(), first_kill_bonus_gold: 0, kill_streak_bounty: KillStreakBountyRules::default(), passive_gold_per_second: 0, hero_kill_gold: 0, recall_channel_seconds: omoba_content_model::recall_rules::DEFAULT_RECALL_CHANNEL_SECONDS,
            hero_assist_gold: 0, assist_window_seconds: 10, hero_kill_xp: 0, hero_assist_xp: 0,
            lane_creep_xp: 0, lane_creep_gold: 0, lane_xp_radius: 1200,
            base_recovery_hp_per_second: 0, base_recovery_radius: 0, mana_regen_per_second: 0,
            base_recovery_mana_per_second: 0 }
    }
}

pub(crate) use omoba_content_model::moba_items::{MobaItemEntry, validate_moba_items};
pub(crate) use omoba_content_model::moba_summoners::{MobaSummonerEntry, validate_moba_summoners};
pub(crate) use omoba_content_model::moba_trinkets::{MobaTrinketEntry, validate_moba_trinkets};
#[cfg(test)]
use omoba_content_model::moba_items::MobaItemActiveEntry;

#[derive(Debug, Deserialize, Serialize, Clone)]
pub(crate) struct TdLayerEntry {
    pub(crate) id: String,
    #[serde(default)]
    pub(crate) label: String,
    pub(crate) hp: u32,
    pub(crate) move_speed: u32,
    #[serde(default)]
    pub(crate) children: Vec<String>,
    pub(crate) cash: u32,
    pub(crate) leak_value: u32,
    #[serde(default)]
    pub(crate) properties: u32,
    pub(crate) accepted_damage: u32,
    #[serde(default = "default_true")]
    pub(crate) regrow_eligible: bool,
    #[serde(default = "default_true")]
    pub(crate) fortified_eligible: bool,
}

fn default_true() -> bool {
    true
}

#[derive(Debug, Deserialize, Serialize, Clone)]
pub(crate) struct Entry {
    pub(crate) id: String,
    #[serde(default)]
    pub(crate) display_name: String,
    #[serde(default)]
    pub(crate) tombstone: bool,
    /// A buff a v3 status shows (templates/status_buffs.lua): the BuffStore key it is held
    /// under, `{caster}` and `{rank}` placeholders included (E218).
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub(crate) runtime_id: Option<String>,
    /// Every v3 status held under this buff is `reveal = "public"` (templates/status_buffs.lua, E216).
    #[serde(default, skip_serializing_if = "std::ops::Not::not")]
    pub(crate) public: bool,
    /// A hidden status's look (templates/status_buffs.lua `cue_only`): only its owner team gets it, no icon.
    #[serde(default, skip_serializing_if = "std::ops::Not::not")]
    pub(crate) cue_only: bool,
}

#[derive(Debug, Deserialize, Serialize, Clone)]
pub(crate) struct TowerEntry {
    pub(crate) id: String,
    #[serde(default)]
    pub(crate) display_name: String,
    #[serde(default)]
    pub(crate) tombstone: bool,
    #[serde(default)]
    pub(crate) atk: f32,
    #[serde(default)]
    pub(crate) asd_interval: f32,
    #[serde(default)]
    pub(crate) range: f32,
    #[serde(default)]
    pub(crate) bullet_speed: f32,
    #[serde(default)]
    pub(crate) splash_radius: f32,
    #[serde(default)]
    pub(crate) hit_radius: f32,
    #[serde(default)]
    pub(crate) slow_factor: f32,
    #[serde(default)]
    pub(crate) slow_duration: f32,
    #[serde(default)]
    pub(crate) cost: i32,
    #[serde(default)]
    pub(crate) footprint: f32,
    #[serde(default)]
    pub(crate) placement_radius: f32,
    #[serde(default)]
    pub(crate) hp: f32,
    #[serde(default)]
    pub(crate) turn_speed_deg: f32,
    #[serde(default)]
    pub(crate) render: TowerRenderEntry,
    #[serde(default = "default_attack_timing")]
    pub(crate) attack_timing: AttackTimingEntry,
    #[serde(default)]
    pub(crate) upgrades: Vec<Vec<UpgradeEntry>>,
}

#[derive(Debug, Deserialize, Serialize, Clone, Default)]
pub(crate) struct TowerRenderEntry {
    #[serde(default)]
    pub(crate) render_mode: String,
    #[serde(default)]
    pub(crate) base: String,
    #[serde(default)]
    pub(crate) barrel: String,
    #[serde(default)]
    pub(crate) visual_size: f32,
    #[serde(default)]
    pub(crate) barrel_frames: Vec<String>,
    #[serde(default)]
    pub(crate) animation: TowerAnimationEntry,
    #[serde(default)]
    pub(crate) barrel_animation: TowerAnimationEntry,
    #[serde(default)]
    pub(crate) rotation_mode: String,
    #[serde(default)]
    pub(crate) barrel_layout: String,
    #[serde(default)]
    pub(crate) barrel_variants: Vec<TowerBarrelVariantEntry>,
    #[serde(default)]
    pub(crate) barrel_offset: TowerPointEntry,
    #[serde(default)]
    pub(crate) barrel_pivot: TowerPointEntry,
    #[serde(default)]
    pub(crate) muzzle_offset: TowerPointEntry,
    #[serde(default)]
    pub(crate) default_angle_deg: f32,
    #[serde(default)]
    pub(crate) recoil: TowerRecoilEntry,
}

#[derive(Debug, Deserialize, Serialize, Clone)]
pub(crate) struct TowerAnimationEntry {
    #[serde(default)]
    pub(crate) frames: Vec<String>,
    #[serde(default)]
    pub(crate) fps: f32,
    #[serde(default, rename = "loop")]
    pub(crate) loop_animation: bool,
    #[serde(default)]
    pub(crate) fire_fps: f32,
    #[serde(default)]
    pub(crate) fire_once: bool,
}

impl Default for TowerAnimationEntry {
    fn default() -> Self {
        Self {
            frames: Vec::new(),
            fps: 10.0,
            loop_animation: true,
            fire_fps: 18.0,
            fire_once: true,
        }
    }
}

#[derive(Debug, Deserialize, Serialize, Clone)]
pub(crate) struct TowerPointEntry {
    #[serde(default)]
    pub(crate) x: f32,
    #[serde(default)]
    pub(crate) y: f32,
}

impl Default for TowerPointEntry {
    fn default() -> Self {
        Self { x: 0.0, y: 0.0 }
    }
}

#[derive(Debug, Deserialize, Serialize, Clone)]
pub(crate) struct TowerRecoilEntry {
    #[serde(default)]
    pub(crate) mode: String,
    #[serde(default)]
    pub(crate) distance: f32,
    #[serde(default)]
    pub(crate) scale: f32,
    #[serde(default)]
    pub(crate) duration_ms: u32,
    #[serde(default)]
    pub(crate) return_ms: u32,
}

impl Default for TowerRecoilEntry {
    fn default() -> Self {
        Self {
            mode: "directional".into(),
            distance: 7.0,
            scale: 0.94,
            duration_ms: 70,
            return_ms: 110,
        }
    }
}

#[derive(Debug, Deserialize, Serialize, Clone)]
pub(crate) struct TowerBarrelVariantEntry {
    #[serde(default)]
    pub(crate) min_path: u8,
    #[serde(default)]
    pub(crate) min_level: u8,
    #[serde(default)]
    pub(crate) count: u16,
    #[serde(default)]
    pub(crate) image: String,
    #[serde(default)]
    pub(crate) frames: Vec<String>,
}

#[derive(Debug, Deserialize, Serialize, Copy, Clone)]
pub(crate) struct AttackTimingEntry {
    #[serde(default = "default_attack_windup")]
    pub(crate) windup: u16,
    #[serde(default = "default_attack_backswing")]
    pub(crate) backswing: u16,
}

pub(crate) fn default_attack_windup() -> u16 {
    350
}

pub(crate) fn default_attack_backswing() -> u16 {
    650
}

pub(crate) fn default_attack_timing() -> AttackTimingEntry {
    AttackTimingEntry {
        windup: default_attack_windup(),
        backswing: default_attack_backswing(),
    }
}

#[derive(Debug, Deserialize, Serialize, Clone)]
pub(crate) struct UpgradeEntry {
    #[serde(default)]
    pub(crate) name: String,
    #[serde(default)]
    pub(crate) description: String,
    #[serde(default)]
    pub(crate) cost: i32,
    #[serde(default)]
    pub(crate) effects: Vec<UpgradeEffectEntry>,
    #[serde(default)]
    pub(crate) active_ability: Option<ActiveAbilityEntry>,
}

#[derive(Debug, Deserialize, Serialize, Clone)]
pub(crate) struct ActiveAbilityEntry {
    #[serde(default)]
    pub(crate) ability_id: String,
    #[serde(default)]
    pub(crate) display_name: String,
    #[serde(default)]
    pub(crate) description: String,
    #[serde(default)]
    pub(crate) icon: String,
    #[serde(default)]
    pub(crate) cooldown: f32,
    #[serde(default)]
    pub(crate) duration: f32,
    #[serde(default)]
    pub(crate) pulse_interval: f32,
    #[serde(default)]
    pub(crate) pulse_count: u16,
}

#[derive(Copy, Clone, Debug)]
pub(crate) struct ActiveAbilityFixedRaw {
    pub(crate) cooldown: i64,
    pub(crate) duration: i64,
    pub(crate) pulse_interval: i64,
}

pub(crate) fn validate_active_ability_quantization(
    ability: &ActiveAbilityEntry,
) -> Result<ActiveAbilityFixedRaw, String> {
    let quantize = |field: &str, value: f32| {
        if !value.is_finite() {
            return Err(format!(
                "active ability '{}' {} must be finite",
                ability.ability_id, field
            ));
        }
        Ok((value * 1024.0).round() as i64)
    };
    let raw = ActiveAbilityFixedRaw {
        cooldown: quantize("cooldown", ability.cooldown)?,
        duration: quantize("duration", ability.duration)?,
        pulse_interval: quantize("pulse_interval", ability.pulse_interval)?,
    };
    if raw.cooldown <= 0 || raw.duration < 0 {
        return Err(format!(
            "active ability '{}' cooldown must quantize positive and duration must not be negative",
            ability.ability_id
        ));
    }
    let pulses_zero = raw.pulse_interval == 0 && ability.pulse_count == 0;
    let pulses_positive = raw.pulse_interval > 0 && ability.pulse_count > 0;
    if !pulses_zero && !pulses_positive {
        return Err(format!(
            "active ability '{}' pulse_interval and pulse_count must both quantize positive or both be zero",
            ability.ability_id
        ));
    }
    if pulses_positive
        && raw.duration
            < raw
                .pulse_interval
                .saturating_mul(ability.pulse_count as i64)
    {
        return Err(format!(
            "active ability '{}' duration must cover every authored pulse",
            ability.ability_id
        ));
    }
    Ok(raw)
}

#[derive(Debug, Deserialize, Serialize, Clone)]
#[serde(tag = "type", rename_all = "snake_case")]
pub(crate) enum UpgradeEffectEntry {
    StatMod {
        key: String,
        value: f32,
        #[serde(default = "default_stat_op")]
        op: String,
    },
    BehaviorFlag {
        flag: String,
    },
}

fn default_stat_op() -> String {
    "add".into()
}

#[derive(Debug, Deserialize, Serialize, Clone)]
pub(crate) struct HeroEntry {
    #[serde(flatten)]
    pub(crate) common: omoba_content_model::HeroDefinition,
    #[serde(default = "default_attack_timing")]
    pub(crate) attack_timing: AttackTimingEntry,
}

impl std::ops::Deref for HeroEntry {
    type Target = omoba_content_model::HeroDefinition;

    fn deref(&self) -> &Self::Target {
        &self.common
    }
}

pub(crate) use omoba_content_model::HeroRender as HeroRenderEntry;

#[derive(Debug, Deserialize, Serialize, Clone)]
pub(crate) struct CreepEntry {
    pub(crate) id: String,
    #[serde(default)]
    pub(crate) display_name: String,
    #[serde(default)]
    pub(crate) tombstone: bool,
    #[serde(default)]
    pub(crate) hp: f32,
    #[serde(default)]
    pub(crate) armor: f32,
    #[serde(default)]
    pub(crate) magic_resistance: f32,
    #[serde(default)]
    pub(crate) damage: f32,
    #[serde(default)]
    pub(crate) attack_range: f32,
    #[serde(default)]
    pub(crate) move_speed: f32,
    #[serde(default)]
    pub(crate) enemy_type: String,
    #[serde(default)]
    pub(crate) ai_type: String,
    #[serde(default = "default_attack_timing")]
    pub(crate) attack_timing: AttackTimingEntry,
    #[serde(default)]
    pub(crate) exp_reward: i32,
    #[serde(default)]
    pub(crate) gold_reward: i32,
}

#[derive(Debug, Deserialize, Serialize, Clone, Copy, Default, PartialEq, Eq)]
#[serde(rename_all="snake_case")]
pub(crate) enum SummonTargetPriorityEntry {
    #[default]
    Nearest,
    OwnerFocus,
}
impl SummonTargetPriorityEntry {
    pub(crate) fn rust_variant(self)->&'static str {
        match self {Self::Nearest=>"Nearest",Self::OwnerFocus=>"OwnerFocus"}
    }
}

/// A summon's own AI (base_content summons::generic): `guard` attacks the nearest enemy in attack
/// range and closes on one within its acquisition range; `idle` never acquires a target by itself.
#[derive(Debug, Deserialize, Serialize, Clone, Copy, Default, PartialEq, Eq)]
#[serde(rename_all="snake_case")]
pub(crate) enum SummonAiEntry {
    #[default]
    Guard,
    Idle,
    /// The host moves it by its `chase` table (E406); no script AI acts.
    ChaseTarget,
}
impl SummonAiEntry {
    pub(crate) fn rust_variant(self)->&'static str {
        match self {Self::Guard=>"Guard",Self::Idle|Self::ChaseTarget=>"Idle"}
    }
}

/// v3 unit_template `attack.damage_type` (E503).
#[derive(Debug, Deserialize, Serialize, Clone, Copy, Default, PartialEq, Eq)]
#[serde(rename_all="snake_case")]
pub(crate) enum SummonDamageTypeEntry {
    #[default]
    Physical,
    Magical,
    Pure,
}
impl SummonDamageTypeEntry {
    pub(crate) fn rust_variant(self)->&'static str {
        match self {Self::Physical=>"Physical",Self::Magical=>"Magical",Self::Pure=>"Pure"}
    }
}

/// What happens to a summon when its owner dies or retires (G-3).
#[derive(Debug, Deserialize, Serialize, Clone, Copy, Default, PartialEq, Eq)]
#[serde(rename_all="snake_case")]
pub(crate) enum SummonOwnerDeathEntry {
    /// Legacy: keeps fighting with launch allegiance; stops following.
    #[default]
    Persist,
    /// Removed on the first tick its owner is dead or retired.
    Expire,
}
impl SummonOwnerDeathEntry {
    pub(crate) fn rust_variant(self)->&'static str {
        match self {Self::Persist=>"Persist",Self::Expire=>"Expire"}
    }
}

#[derive(Debug, Deserialize, Serialize, Clone)]
pub(crate) struct SummonEntry {
    pub(crate) id: String,
    #[serde(default)]
    pub(crate) display_name: String,
    #[serde(default)]
    pub(crate) tombstone: bool,
    #[serde(default)]
    pub(crate) hp: f32,
    #[serde(default)]
    pub(crate) damage: f32,
    #[serde(default)]
    pub(crate) duration: f32,
    #[serde(default)]
    pub(crate) move_speed: f32,
    #[serde(default)]
    pub(crate) attack_range: f32,
    #[serde(default)]
    pub(crate) attack_interval: f32,
    #[serde(default)]
    pub(crate) armor: f32,
    #[serde(default)]
    pub(crate) magic_resistance: f32,
    #[serde(default)]
    pub(crate) collision_radius: f32,
    #[serde(default)]
    pub(crate) vision_radius: f32,
    #[serde(default)]
    pub(crate) follow_start_distance: f32,
    #[serde(default)]
    pub(crate) follow_stop_distance: f32,
    #[serde(default)]
    pub(crate) target_priority: SummonTargetPriorityEntry,
    #[serde(default = "default_attack_timing")]
    pub(crate) attack_timing: AttackTimingEntry,
    /// Fixed emplacement (G-3): never moves, follows or accepts move orders.
    #[serde(default)]
    pub(crate) immobile: bool,
    /// Flies over terrain and trees (E397).
    #[serde(default)]
    pub(crate) flying: bool,
    /// Blocks pathing as public geometry, a square of half side `collision_radius` (E426).
    #[serde(default)]
    pub(crate) blocks_pathing: bool,
    /// A building unit (原作 npc_dota_building, E428); immobile.
    #[serde(default)]
    pub(crate) building: bool,
    /// A courier (原作 npc_dota_courier2): UnitType::Courier.
    #[serde(default)]
    pub(crate) courier: bool,
    /// Magic immune from its spawn (a courier's for_magic_immune).
    #[serde(default)]
    pub(crate) magic_immune: bool,
    /// Attack damage added per owner hero level above 1, sampled at spawn.
    #[serde(default)]
    pub(crate) damage_per_owner_level: f32,
    #[serde(default)]
    pub(crate) owner_death: SummonOwnerDeathEntry,
    /// Never attackable or damageable while alive (lethal arrows, wisps).
    #[serde(default)]
    pub(crate) invulnerable: bool,
    /// Status and aura holder only (原作 dummy); see `SummonStats::dummy`.
    #[serde(default)]
    pub(crate) dummy: bool,
    /// Killer's reward (`SummonStats::bounty_gold` / `bounty_xp`).
    #[serde(default)]
    pub(crate) bounty_gold: u32,
    #[serde(default)]
    pub(crate) bounty_xp: u32,
    /// Auto-acquisition radius (原作 AttackAcquisitionRange); 0 = its attack range.
    #[serde(default)]
    pub(crate) acquisition_range: f32,
    #[serde(default)]
    pub(crate) ai: SummonAiEntry,
    /// Its attack projectile's speed; 0 = the default 900.
    #[serde(default)]
    pub(crate) projectile_speed: f32,
    /// Its attack's damage type (E503); physical when absent.
    #[serde(default)]
    pub(crate) attack_damage_type: SummonDamageTypeEntry,
    /// It never attacks (E511).
    #[serde(default)]
    pub(crate) no_attack: bool,
    /// v3 tag `ward` (E530).
    #[serde(default)]
    pub(crate) ward: bool,
    /// Health regenerated per second.
    #[serde(default)]
    pub(crate) hp_regen: f32,
    /// Sight at night; 0 = its `vision_radius` day and night.
    #[serde(default)]
    pub(crate) night_vision_radius: f32,
    /// The source's MovementTurnRate (radians per 0.03 s); 0 = the engine's default turn speed.
    #[serde(default)]
    pub(crate) turn_rate: f32,
    /// Mana (full at birth; 0 = no mana), and mana regenerated per second.
    #[serde(default)]
    pub(crate) mana: f32,
    #[serde(default)]
    pub(crate) mana_regen: f32,
    /// `ai = "chase_target"`: how the host chases (E406).
    #[serde(default)]
    pub(crate) chase: Option<SummonChaseEntry>,
}

/// v3 unit_template `chase` (omoba-template-ids SummonChaseConst).
#[derive(Debug, Deserialize, Serialize, Clone, PartialEq)]
#[serde(deny_unknown_fields)]
pub(crate) struct SummonChaseEntry {
    pub(crate) speed: f32,
    pub(crate) max_distance: f32,
    pub(crate) teleport_back_distance: f32,
    pub(crate) reach_radius: f32,
    /// `owner` or `spawn`.
    pub(crate) anchor: String,
    /// `owner_target` or `none`.
    #[serde(default = "default_chase_retarget")]
    pub(crate) retarget: String,
    pub(crate) turn_degrees: f32,
    pub(crate) turn_every_frames: u16,
    pub(crate) snap_degrees: f32,
    pub(crate) random_retarget_chance: f32,
    pub(crate) wander_return_chance: f32,
    pub(crate) reach_ability: String,
}
fn default_chase_retarget() -> String { "none".into() }

impl SummonChaseEntry {
    pub(crate) fn per_mille(chance: f32) -> u16 { (chance * 1000.0).round() as u16 }
    fn valid(&self) -> bool {
        let distance = |v: f32| v.is_finite() && (1.0..=20_000.0).contains(&v);
        distance(self.speed) && distance(self.max_distance) && distance(self.teleport_back_distance) && distance(self.reach_radius)
            && matches!(self.anchor.as_str(), "owner" | "spawn") && matches!(self.retarget.as_str(), "owner_target" | "none")
            && self.turn_degrees.is_finite() && (1.0..=180.0).contains(&self.turn_degrees) && (1..=30).contains(&self.turn_every_frames)
            && self.snap_degrees.is_finite() && (0.0..=180.0).contains(&self.snap_degrees)
            && [self.random_retarget_chance, self.wander_return_chance].iter().all(|c| c.is_finite() && (0.0..=1.0).contains(c))
            && !self.reach_ability.is_empty() && self.reach_ability.len() <= 96
            && self.reach_ability.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'_')
    }
}

impl SummonEntry {
    /// Turn speed in radians per second: MovementTurnRate turns that many radians every 0.03 s;
    /// 0 keeps the engine default (π/2 rad/s, `TurnSpeed::default`).
    pub(crate) fn turn_speed(&self) -> f32 {
        if self.turn_rate > 0.0 { self.turn_rate / 0.03 } else { std::f32::consts::FRAC_PI_2 }
    }
}

pub(crate) fn validate_summon_navigation(entries:&[SummonEntry])->Result<(),String> {
    for entry in entries.iter().filter(|entry|!entry.tombstone) {
        if entry.immobile && (entry.move_speed!=0.0 || entry.follow_start_distance!=0.0 || entry.follow_stop_distance!=0.0) {
            return Err(format!("summon {} is immobile but has move speed or follow distances",entry.id));
        }
        if entry.no_attack && (entry.damage!=0.0 || entry.damage_per_owner_level!=0.0) {
            return Err(format!("summon {} has no attack but an attack damage",entry.id));
        }
        if !entry.damage_per_owner_level.is_finite() || !(0.0..=10_000.0).contains(&entry.damage_per_owner_level) {
            return Err(format!("summon {} has invalid damage_per_owner_level",entry.id));
        }
        // A dummy may have life and defenses (then it can be destroyed), never an attack, collision or
        // follow rules. It moves only when it is mobile: by its own move speed under the orders a
        // script gives it (hero_command, E412; 原作 a moving majia, E417), or by its chase table (E406).
        // A pathing blocker (E426) is immobile, its square's half side its collision radius;
        // a dummy blocker is the only dummy with a collision radius.
        if entry.blocks_pathing && (!entry.immobile || !entry.collision_radius.is_finite()
            || !(1.0..=512.0).contains(&entry.collision_radius) || entry.chase.is_some()) {
            return Err(format!("summon {} blocks pathing but is not immobile with a collision radius in 1..=512",entry.id));
        }
        // A building (E428) never moves (omoba-core UnitStats holds a building's speed at zero).
        if entry.building && (!entry.immobile || entry.chase.is_some() || entry.move_speed>0.0) {
            return Err(format!("summon {} is a building but can move",entry.id));
        }
        let bodiless=[entry.damage,entry.attack_range,entry.attack_interval,
            if entry.blocks_pathing {0.0} else {entry.collision_radius},entry.follow_start_distance,entry.follow_stop_distance,
            entry.damage_per_owner_level].iter().all(|value|*value==0.0);
        let moves=entry.chase.is_some() || entry.move_speed>0.0;
        if entry.dummy && (!bodiless || entry.immobile==moves || entry.invulnerable) {
            return Err(format!("summon {} is a dummy but has an attack, collision or follow rules, or moves while immobile (or is mobile without a way to move)",entry.id));
        }
        if (entry.ai==SummonAiEntry::ChaseTarget) != entry.chase.is_some() || entry.chase.as_ref().is_some_and(|chase| !chase.valid())
            || (entry.chase.is_some() && entry.immobile) {
            return Err(format!("summon {} has ai chase_target without a valid chase table, or a chase table without it",entry.id));
        }
        // A negative hp_regen is a degeneration (原作 StatusHealthRegen -1 on c15t_arrow, E499).
        if !entry.hp_regen.is_finite() || !(-10_000.0..=10_000.0).contains(&entry.hp_regen)
            || !entry.night_vision_radius.is_finite() || !(0.0..=10_000.0).contains(&entry.night_vision_radius) {
            return Err(format!("summon {} has an invalid hp_regen or night_vision_radius",entry.id));
        }
        if !entry.turn_rate.is_finite() || !(0.0..=10.0).contains(&entry.turn_rate) {
            return Err(format!("summon {} has an invalid turn_rate",entry.id));
        }
        if !entry.mana.is_finite() || !(0.0..=100_000.0).contains(&entry.mana)
            || !entry.mana_regen.is_finite() || !(0.0..=1_000.0).contains(&entry.mana_regen) || (entry.mana_regen > 0.0 && entry.mana == 0.0) {
            return Err(format!("summon {} has an invalid mana or mana_regen (regen needs mana)",entry.id));
        }
        if [entry.acquisition_range,entry.projectile_speed].iter().any(|value|!value.is_finite()||!(0.0..=20_000.0).contains(value)) {
            return Err(format!("summon {} has an invalid acquisition range or projectile speed",entry.id));
        }
        let (start,stop)=(entry.follow_start_distance,entry.follow_stop_distance);
        if !start.is_finite() || !stop.is_finite() || start<0.0 || start>10_000.0 || stop<0.0
            || (start==0.0 && stop!=0.0) || (start>0.0 && (stop<=0.0 || stop>=start)) {
            return Err(format!("summon {} has invalid follow distances",entry.id));
        }
    }
    Ok(())
}

#[test]
fn summon_target_policy_is_closed_default_nearest_and_compiled_authoring_matches() {
    let entry:SummonEntry=serde_json::from_value(serde_json::json!({"id":"fixture"})).unwrap();
    assert_eq!(entry.target_priority,SummonTargetPriorityEntry::Nearest);
    for value in [serde_json::json!(true),serde_json::json!(null),serde_json::json!(1),serde_json::json!("unknown"),serde_json::json!("OwnerFocus"),serde_json::json!({})] {
        assert!(serde_json::from_value::<SummonEntry>(serde_json::json!({"id":"fixture","target_priority":value})).is_err());
    }
    let focus:SummonEntry=serde_json::from_value(serde_json::json!({"id":"fixture","target_priority":"owner_focus"})).unwrap();
    assert_eq!(focus.target_priority,SummonTargetPriorityEntry::OwnerFocus);
    assert_eq!(serde_json::to_value(focus).unwrap()["target_priority"],"owner_focus");
    assert_eq!(crate::summon_stats(crate::SUMMON_SAIKA_GUNNER).unwrap().target_priority,crate::SummonTargetPriority::OwnerFocus);
}

#[test]
fn summon_follow_metadata_rejects_invalid_hysteresis_and_preserves_disabled_defaults() {
    let mut entry:SummonEntry=serde_json::from_value(serde_json::json!({"id":"fixture"})).unwrap();
    assert!(validate_summon_navigation(&[entry.clone()]).is_ok());
    entry.follow_start_distance=750.0;entry.follow_stop_distance=350.0;
    assert!(validate_summon_navigation(&[entry.clone()]).is_ok());
    for (start,stop) in [(0.0,1.0),(1.0,1.0),(1.0,2.0),(-1.0,0.0),
        (750.0,0.0),(f32::NAN,1.0),(10001.0,10.0),(750.0,f32::INFINITY)] {
        entry.follow_start_distance=start;entry.follow_stop_distance=stop;
        assert!(validate_summon_navigation(&[entry.clone()]).is_err());
    }
}

#[test]
fn a_summon_without_attack_has_no_attack_damage() {
    let ghost:SummonEntry=serde_json::from_value(serde_json::json!({"id":"fixture","no_attack":true,"move_speed":200.0})).unwrap();
    assert!(validate_summon_navigation(std::slice::from_ref(&ghost)).is_ok());
    let mut armed=ghost.clone();armed.damage=10.0;
    assert!(validate_summon_navigation(&[armed]).is_err(),"no attack with a damage");
}

#[test]
fn a_dummy_summon_is_bodiless_and_immobile() {
    let dummy:SummonEntry=serde_json::from_value(serde_json::json!({"id":"fixture","dummy":true,"immobile":true,
        "duration":3.0,"vision_radius":300.0})).unwrap();
    assert!(validate_summon_navigation(&[dummy.clone()]).is_ok());
    let mut moving=dummy.clone();moving.immobile=false;
    let mut breakable=dummy.clone();breakable.hp=120.0;breakable.armor=2.0;
    assert!(validate_summon_navigation(&[breakable]).is_ok(),"a dummy may have life and armor");
    let mut blocking=dummy.clone();blocking.collision_radius=24.0;
    let mut attacking=dummy.clone();attacking.attack_interval=1.0;
    let mut doubled=dummy.clone();doubled.invulnerable=true;
    for entry in [moving.clone(),blocking,attacking,doubled] {assert!(validate_summon_navigation(&[entry]).is_err());}
    // E417: a mobile dummy walks at its own move speed (under a script's orders).
    moving.move_speed=300.0;assert!(validate_summon_navigation(&[moving.clone()]).is_ok(),"a walking dummy");
    let mut stuck=moving.clone();stuck.immobile=true;assert!(validate_summon_navigation(&[stuck]).is_err(),"immobile with a move speed");
    // MovementTurnRate 1.5 turns 1.5 rad every 0.03 s (50 rad/s); none keeps π/2 rad/s.
    let mut turning=dummy.clone();turning.turn_rate=1.5;
    assert!((turning.turn_speed()-50.0).abs()<1e-3 && dummy.turn_speed()==std::f32::consts::FRAC_PI_2);
    turning.turn_rate=11.0;assert!(validate_summon_navigation(&[turning]).is_err());
    let mut regen_only=dummy.clone();regen_only.mana_regen=2.0;assert!(validate_summon_navigation(&[regen_only.clone()]).is_err());
    regen_only.mana=400.0;assert!(validate_summon_navigation(&[regen_only]).is_ok());
    // E426/E428: a pathing blocker keeps its collision radius; a building never moves.
    let mut rock=dummy.clone();rock.hp=500.0;rock.blocks_pathing=true;rock.building=true;rock.collision_radius=48.0;
    assert!(validate_summon_navigation(&[rock.clone()]).is_ok(),"an immobile building rock");
    let mut walking_building=moving.clone();walking_building.building=true;
    assert!(validate_summon_navigation(&[walking_building]).is_err(),"a building never moves");
}

pub(crate) use omoba_content_model::AbilityDefinition as AbilityEntry;

#[derive(Debug, Deserialize, Serialize, Clone)]
pub(crate) struct ProjKind {
    pub(crate) id: String,
    #[serde(default)]
    pub(crate) tombstone: bool,
}

#[derive(Clone)]
pub(crate) struct LuaContentLoader {
    root: PathBuf,
    root_canonical: PathBuf,
    state: Rc<RefCell<LuaLoaderState>>,
}

#[derive(Default)]
struct LuaLoaderState {
    read_files: BTreeSet<PathBuf>,
    include_stack: Vec<PathBuf>,
}

impl LuaContentLoader {
    pub(crate) fn new(root: PathBuf) -> Result<Self, String> {
        let root_canonical = root
            .canonicalize()
            .map_err(|e| format!("canonicalize content root {}: {}", root.display(), e))?;
        Ok(Self {
            root,
            root_canonical,
            state: Rc::new(RefCell::new(LuaLoaderState::default())),
        })
    }

    pub(crate) fn load<T>(&self, lua: &Lua, rel_path: &str) -> Result<T, String>
    where
        T: DeserializeOwned,
    {
        let value = self
            .load_value(lua, rel_path)
            .map_err(|e| format!("load Lua builder {}: {}", rel_path, e))?;
        lua.from_value(value)
            .map_err(|e| format!("convert Lua builder {} output: {}", rel_path, e))
    }

    pub(crate) fn load_json_value(
        &self,
        lua: &Lua,
        rel_path: &str,
    ) -> Result<serde_json::Value, String> {
        self.load(lua, rel_path)
    }

    pub(crate) fn load_map_json_value(
        &self,
        lua: &Lua,
        rel_path: &str,
        story_id: &str,
    ) -> Result<serde_json::Value, String> {
        let value = self
            .load_value(lua, rel_path)
            .map_err(|e| format!("load Lua builder {rel_path}: {e}"))?;
        let LuaValue::Table(map) = value else {
            return Err(format!("map builder {rel_path} must return a table"));
        };

        let selector_value: LuaValue = map
            .get("SelectSpawnPath")
            .map_err(|e| format!("read {story_id}.SelectSpawnPath: {e}"))?;
        map.set("SelectSpawnPath", LuaValue::Nil)
            .map_err(|e| format!("remove {story_id}.SelectSpawnPath before serialization: {e}"))?;

        if let LuaValue::Function(selector) = selector_value {
            let paths: mlua::Table = map
                .get("Path")
                .map_err(|e| format!("read {story_id}.Path for SelectSpawnPath: {e}"))?;
            let path_count = paths.raw_len();
            if path_count == 0 {
                return Err(format!(
                    "story {story_id} defines SelectSpawnPath but has no paths"
                ));
            }

            let rounds = lua
                .create_table()
                .map_err(|e| format!("create {story_id} spawn path selection table: {e}"))?;
            for round_index in 0..crate::td_rounds::round_count() {
                let round = lua.create_table().map_err(|e| {
                    format!(
                        "create {story_id} round {} selection table: {e}",
                        round_index + 1
                    )
                })?;
                for (balloon_index, balloon) in
                    crate::td_rounds::round(round_index).into_iter().enumerate()
                {
                    let params = lua.create_table().map_err(|e| {
                        format!(
                            "create {story_id} round {} balloon {} params: {e}",
                            round_index + 1,
                            balloon_index + 1
                        )
                    })?;
                    params.set("id", balloon.id).map_err(|e| e.to_string())?;
                    params
                        .set("label", balloon.label)
                        .map_err(|e| e.to_string())?;
                    params
                        .set("base", balloon.base)
                        .map_err(|e| e.to_string())?;
                    params
                        .set("hp", balloon.selector_hp)
                        .map_err(|e| e.to_string())?;
                    params
                        .set("camo", balloon.camo)
                        .map_err(|e| e.to_string())?;
                    params
                        .set("regrow", balloon.regrow)
                        .map_err(|e| e.to_string())?;
                    params
                        .set("fortified", balloon.fortified)
                        .map_err(|e| e.to_string())?;

                    let context = || {
                        format!(
                            "story {story_id} SelectSpawnPath round {} balloon {}",
                            round_index + 1,
                            balloon_index + 1
                        )
                    };
                    let selected: LuaValue = selector
                        .call((round_index + 1, balloon_index + 1, params))
                        .map_err(|e| format!("{} failed: {e}", context()))?;
                    let selected = valid_path_index(selected, path_count)
                        .map_err(|reason| format!("{} {reason}", context()))?;
                    round
                        .set(balloon_index + 1, selected)
                        .map_err(|e| format!("store {} result: {e}", context()))?;
                }
                rounds.set(round_index + 1, round).map_err(|e| {
                    format!("store {story_id} round {} selections: {e}", round_index + 1)
                })?;
            }
            map.set("SpawnPathSelections", rounds)
                .map_err(|e| format!("store {story_id}.SpawnPathSelections: {e}"))?;
        } else if !matches!(selector_value, LuaValue::Nil) {
            return Err(format!(
                "story {story_id} SelectSpawnPath must be a function, got {}",
                selector_value.type_name()
            ));
        }

        lua.from_value(LuaValue::Table(map))
            .map_err(|e| format!("convert Lua builder {rel_path} output: {e}"))
    }

    fn load_value(&self, lua: &Lua, rel_path: &str) -> mlua::Result<LuaValue> {
        let full_path = self.resolve_existing(rel_path)?;
        {
            let state = self.state.borrow();
            if let Some(first) = state.include_stack.iter().position(|p| p == &full_path) {
                let mut cycle: Vec<String> = state.include_stack[first..]
                    .iter()
                    .map(|p| p.display().to_string())
                    .collect();
                cycle.push(full_path.display().to_string());
                return Err(mlua::Error::external(format!(
                    "Lua include cycle: {}",
                    cycle.join(" -> ")
                )));
            }
        }

        {
            let mut state = self.state.borrow_mut();
            state.read_files.insert(full_path.clone());
            state.include_stack.push(full_path.clone());
        }

        let result = (|| {
            let source = fs::read_to_string(&full_path).map_err(|e| {
                mlua::Error::external(format!("read {}: {}", full_path.display(), e))
            })?;
            let builder: mlua::Function = lua.load(&source).set_name(rel_path).eval()?;
            let ctx = self.create_context(lua)?;
            builder.call(ctx)
        })();

        self.state.borrow_mut().include_stack.pop();
        result
    }

    fn create_context(&self, lua: &Lua) -> mlua::Result<mlua::Table> {
        let ctx = lua.create_table()?;

        // Lua 的空 table 預設會被 serde 視為 map。Content descriptor 經常需要
        // 明確的空 sequence，因此提供 ctx.array({})，避免用假資料佔位。
        ctx.set(
            "array",
            lua.create_function(|lua, table: mlua::Table| {
                table.set_metatable(Some(lua.array_metatable()));
                Ok(table)
            })?,
        )?;

        let include_loader = self.clone();
        ctx.set(
            "include",
            lua.create_function(move |lua, rel_path: String| {
                include_loader.load_value(lua, &rel_path)
            })?,
        )?;

        let read_text_loader = self.clone();
        ctx.set(
            "read_text",
            lua.create_function(move |_lua, rel_path: String| {
                read_text_loader.read_text(&rel_path)
            })?,
        )?;

        let read_toml_loader = self.clone();
        ctx.set(
            "read_toml",
            lua.create_function(move |lua, rel_path: String| {
                let text = read_toml_loader.read_text(&rel_path)?;
                let parsed: toml::Value = toml::from_str(&text).map_err(|e| {
                    mlua::Error::external(format!("parse TOML {}: {}", rel_path, e))
                })?;
                lua.to_value(&parsed)
            })?,
        )?;

        Ok(ctx)
    }

    fn read_text(&self, rel_path: &str) -> mlua::Result<String> {
        let full_path = self.resolve_existing(rel_path)?;
        self.state.borrow_mut().read_files.insert(full_path.clone());
        fs::read_to_string(&full_path)
            .map_err(|e| mlua::Error::external(format!("read {}: {}", full_path.display(), e)))
    }

    fn resolve_existing(&self, rel_path: &str) -> mlua::Result<PathBuf> {
        let rel = Path::new(rel_path);
        if rel.as_os_str().is_empty() || rel.is_absolute() {
            return Err(mlua::Error::external(format!(
                "rejected content path '{}': must be relative to scripts/lua_data",
                rel_path
            )));
        }
        for component in rel.components() {
            match component {
                Component::Normal(_) | Component::CurDir => {}
                Component::ParentDir | Component::Prefix(_) | Component::RootDir => {
                    return Err(mlua::Error::external(format!(
                        "rejected content path '{}': parent/absolute paths are not allowed",
                        rel_path
                    )));
                }
            }
        }
        let full_path = self.root.join(rel);
        let canonical = full_path.canonicalize().map_err(|e| {
            mlua::Error::external(format!("resolve {}: {}", full_path.display(), e))
        })?;
        if !canonical.starts_with(&self.root_canonical) {
            return Err(mlua::Error::external(format!(
                "rejected content path '{}': resolved outside scripts/lua_data",
                rel_path
            )));
        }
        Ok(canonical)
    }

    pub(crate) fn read_files(&self) -> Vec<PathBuf> {
        self.state.borrow().read_files.iter().cloned().collect()
    }
}

fn valid_path_index(value: LuaValue, path_count: usize) -> Result<usize, String> {
    let index = match value {
        LuaValue::Integer(index) => usize::try_from(index).ok(),
        LuaValue::Number(index) if index.is_finite() && index.fract() == 0.0 => {
            if index >= 1.0 && index <= usize::MAX as f64 {
                Some(index as usize)
            } else {
                None
            }
        }
        _ => None,
    };
    match index {
        Some(index) if (1..=path_count).contains(&index) => Ok(index),
        Some(index) => Err(format!(
            "returned path index {index}; expected an integer in 1..={path_count}"
        )),
        None => Err(format!(
            "returned {}; expected an integer in 1..={path_count}",
            lua_value_description(&value)
        )),
    }
}

fn lua_value_description(value: &LuaValue) -> String {
    match value {
        LuaValue::Nil => "nil".into(),
        LuaValue::Boolean(value) => value.to_string(),
        LuaValue::Integer(value) => value.to_string(),
        LuaValue::Number(value) => value.to_string(),
        LuaValue::String(value) => format!("string {:?}", value.to_string_lossy()),
        _ => value.type_name().to_string(),
    }
}

#[derive(Debug, Serialize, Clone)]
pub(crate) struct StoryBundle {
    pub(crate) id: String,
    pub(crate) entity: serde_json::Value,
    pub(crate) ability: serde_json::Value,
    pub(crate) mission: serde_json::Value,
    pub(crate) map: serde_json::Value,
}

pub(crate) fn load_content(content_root: PathBuf) -> Result<LuaContent, String> {
    let lua = Lua::new();
    let loader = LuaContentLoader::new(content_root.clone())?;
    let template_value = loader
        .load_value(&lua, "templates.lua")
        .map_err(|e| format!("load Lua builder templates.lua: {e}"))?;
    let manifest_value: serde_json::Value = lua
        .from_value(template_value.clone())
        .map_err(|e| format!("convert Lua builder templates.lua JSON value: {e}"))?;
    if let Some(trinkets) = manifest_value.get("moba_trinkets") {
        if serde_json::from_value::<Vec<MobaTrinketEntry>>(trinkets.clone()).is_err() {
            return Err("malformed trinket catalog; rebuild all peers".into());
        }
    }
    let manifest: Manifest = lua
        .from_value(template_value)
        .map_err(|e| {
            let message = format!("convert Lua builder templates.lua output: {e}");
            if message.contains("moba_trinkets") {
                format!("{message}; rebuild all peers")
            } else {
                message
            }
        })?;
    omoba_content_model::animation_metadata::validate_animation_catalog(&manifest_value)?;
    validate_td_layers(&manifest.td_layers)?;
    validate_moba_items(&manifest.moba_items)?;
    validate_moba_summoners(&manifest.moba_summoners)?;
    match manifest_value.get("moba_summoners").and_then(serde_json::Value::as_array) {
        Some(rows) if !rows.is_empty() => {}
        _ => return Err("absent or empty summoner catalog is unsupported".into()),
    }
    validate_moba_trinkets(&manifest.moba_trinkets).map_err(|error| format!("{error}; rebuild all peers"))?;
    match manifest_value.get("moba_trinkets").and_then(serde_json::Value::as_array) {
        Some(rows) if !rows.is_empty() => {}
        _ => return Err("absent or empty trinket catalog is unsupported; rebuild all peers".into()),
    }
    validate_moba_maps(&manifest.moba_maps)?;
    validate_hero_sources(&manifest.heroes,manifest.hero_sources.as_ref())?;
    validate_summon_navigation(&manifest.summons)?;
    for ability in manifest.abilities.iter().filter(|ability|!ability.tombstone) {
        if let Some(summon)=&ability.summon {
            if !manifest.summons.iter().any(|entry|!entry.tombstone&&entry.id==summon.unit) {
                return Err(format!("ability {} summons unknown or tombstoned unit {}",ability.id,summon.unit));
            }
        }
    }
    validate_objective_buff_catalog(&manifest.moba_maps,&manifest.buffs)?;
    if manifest_value.get("moba_communication").is_some() {
        omoba_content_model::moba_communication::validate_communication_content(&manifest.moba_communication)?;
    }
    for hero in &manifest.heroes {
        let bat_ok = hero.base_attack_time.is_none_or(|v| v.is_finite() && (0.1..=10.0).contains(&v));
        let regen_ok = [hero.health_regen, hero.mana_regen].iter().all(|v| v.is_finite() && (0.0..=1000.0).contains(v));
        let acquisition_ok = hero.acquisition_range.is_none_or(|v| v.is_finite() && (1.0..=10_000.0).contains(&v));
        if !bat_ok || !regen_ok || !acquisition_ok {
            return Err(format!("hero '{}': base_attack_time must be 0.1..=10 s, regen 0..=1000 per second and acquisition_range 1..=10000", hero.id));
        }
        omoba_content_model::validate_hero_animation_clips(&hero.common)?;
        omoba_content_model::validate_moba_loadout(&hero.common,manifest.abilities.iter())?;
    }
    if let Some(rules) = &manifest.attribute_rules { rules.validate()?; }
    if let Some(rules) = &manifest.game_rules {
        rules.validate()?;
        // The original reward model pays lane minions by map id (E187): every authored minion needs a row.
        for map in &manifest.moba_maps {
            if let Some(minion) = map.minion_wave.iter().find(|m| !rules.lane_minions.iter().any(|row| row.id == m.id)) {
                return Err(format!("map '{}': minion '{}' has no game_rules.lane_minions reward row", map.id, minion.id));
            }
        }
    }
    validate_death_streak(&manifest.moba_economy.death_streak_basis_points)?;
    validate_kill_streak_bounty(manifest.moba_economy.kill_streak_bounty)?;
    if !manifest.moba_economy.objective_comeback.is_valid() {return Err("invalid MOBA objective comeback rules".into());}
    if manifest.moba_economy.passive_gold_per_second > 10_000 {
        return Err("MOBA passive gold rate exceeds 10000 per second".into());
    }
    if manifest.moba_economy.first_kill_bonus_gold > 1_000_000 {
        return Err("MOBA first kill bonus exceeds 1000000".into());
    }
    if manifest.moba_economy.hero_kill_gold > 1_000_000 {
        return Err("MOBA hero kill gold exceeds 1000000".into());
    }
    if manifest.moba_economy.hero_kill_xp > 1_000_000 || manifest.moba_economy.hero_assist_xp > 1_000_000 {
        return Err("MOBA hero XP reward must be <=1000000".into());
    }
    if manifest.moba_economy.lane_creep_gold > 1_000_000 {
        return Err("MOBA lane creep gold must be in 0..=1000000".into());
    }
    if manifest.moba_economy.lane_creep_xp > 1_000_000 || !(1..=10_000).contains(&manifest.moba_economy.lane_xp_radius) {
        return Err("MOBA lane XP must be <=1000000 and radius 1..10000".into());
    }
    omoba_content_model::recall_rules::validate_recall_channel_seconds(manifest.moba_economy.recall_channel_seconds)?;
    if manifest.moba_economy.base_recovery_hp_per_second>10_000
        || manifest.moba_economy.base_recovery_mana_per_second>10_000
        || manifest.moba_economy.base_recovery_radius>10_000
        || ((manifest.moba_economy.base_recovery_hp_per_second>0
            || manifest.moba_economy.base_recovery_mana_per_second>0) && manifest.moba_economy.base_recovery_radius==0) {
        return Err("MOBA base recovery rate/radius must be <=10000 with a positive enabled radius".into());
    }
    if manifest.moba_economy.hero_assist_gold > 1_000_000 || !(1..=60).contains(&manifest.moba_economy.assist_window_seconds) {
        return Err("MOBA assist gold must be <=1000000 and window 1..60 seconds".into());
    }
    if manifest.moba_economy.mana_regen_per_second > 10_000 {
        return Err("MOBA mana regeneration rate must be <=10000".into());
    }
    let stories = load_stories(&loader, &lua, &content_root, &manifest)?;
    if stories.iter().any(|story| {
        story
            .map
            .get("GameMode")
            .and_then(serde_json::Value::as_str)
            == Some("TowerDefense")
    }) {
        validate_td_round_references(&manifest.td_layers)?;
    }
    Ok(LuaContent {
        manifest,
        manifest_value,
        stories,
        read_files: loader.read_files(),
    })
}

pub(crate) fn validate_td_layers(entries: &[TdLayerEntry]) -> Result<(), String> {
    const KNOWN_PROPERTIES: u32 = 0b1111;
    const KNOWN_DAMAGE: u32 = 0xff;
    let by_id: BTreeMap<&str, &TdLayerEntry> = entries
        .iter()
        .map(|entry| (entry.id.as_str(), entry))
        .collect();
    if by_id.len() != entries.len() {
        return Err("TD layer catalog contains duplicate ids".into());
    }
    for entry in entries {
        if entry.id.is_empty() {
            return Err("TD layer id must not be empty".into());
        }
        if entry.hp == 0 {
            return Err(format!("TD layer '{}' hp must be positive", entry.id));
        }
        if entry.move_speed == 0 {
            return Err(format!(
                "TD layer '{}' move_speed must be positive",
                entry.id
            ));
        }
        if entry.accepted_damage == 0 || entry.accepted_damage & !KNOWN_DAMAGE != 0 {
            return Err(format!(
                "TD layer '{}' has invalid accepted_damage mask {:#x}",
                entry.id, entry.accepted_damage
            ));
        }
        if entry.properties & !KNOWN_PROPERTIES != 0 {
            return Err(format!(
                "TD layer '{}' has invalid properties mask {:#x}",
                entry.id, entry.properties
            ));
        }
        if entry.properties & 0b0110 != 0 {
            return Err(format!(
                "TD layer '{}' must author Regrow/Fortified as round modifiers, not base properties",
                entry.id
            ));
        }
        for child in &entry.children {
            if !by_id.contains_key(child.as_str()) {
                return Err(format!(
                    "TD layer '{}' field children references unknown layer '{}'",
                    entry.id, child
                ));
            }
        }
    }

    fn visit<'a>(
        id: &'a str,
        by_id: &BTreeMap<&'a str, &'a TdLayerEntry>,
        visiting: &mut Vec<&'a str>,
        done: &mut BTreeSet<&'a str>,
    ) -> Result<(), String> {
        if let Some(start) = visiting.iter().position(|candidate| *candidate == id) {
            let mut cycle = visiting[start..].to_vec();
            cycle.push(id);
            return Err(format!("TD layer cycle: {}", cycle.join(" -> ")));
        }
        if done.contains(id) {
            return Ok(());
        }
        visiting.push(id);
        let entry = by_id[id];
        for child in &entry.children {
            visit(child, by_id, visiting, done)?;
        }
        visiting.pop();
        done.insert(id);
        Ok(())
    }

    let mut done = BTreeSet::new();
    for entry in entries {
        visit(&entry.id, &by_id, &mut Vec::new(), &mut done)?;
    }
    for entry in entries {
        let child_leak = entry.children.iter().try_fold(0u32, |total, child| {
            total
                .checked_add(by_id[child.as_str()].leak_value)
                .ok_or_else(|| format!("TD layer '{}' child leak_value overflow", entry.id))
        })?;
        let expected_leak = entry
            .hp
            .checked_add(child_leak)
            .ok_or_else(|| format!("TD layer '{}' leak_value overflow", entry.id))?;
        if entry.leak_value != expected_leak {
            return Err(format!(
                "TD layer '{}' leak_value={} does not equal hp+children={}",
                entry.id, entry.leak_value, expected_leak
            ));
        }
    }
    if !entries.is_empty() {
        validate_td_round_references(entries)?;
    }
    Ok(())
}

fn validate_td_round_references(entries: &[TdLayerEntry]) -> Result<(), String> {
    let by_id: BTreeMap<&str, &TdLayerEntry> = entries
        .iter()
        .map(|entry| (entry.id.as_str(), entry))
        .collect();
    for round_index in 0..crate::td_rounds::round_count() {
        for balloon in crate::td_rounds::round(round_index) {
            let entry = by_id.get(balloon.base).ok_or_else(|| {
                format!(
                    "TD round {} references unknown layer '{}'",
                    round_index + 1,
                    balloon.base
                )
            })?;
            if balloon.regrow && !entry.regrow_eligible {
                return Err(format!(
                    "TD round {} layer '{}' is not Regrow eligible",
                    round_index + 1,
                    balloon.base
                ));
            }
            if balloon.fortified && !entry.fortified_eligible {
                return Err(format!(
                    "TD round {} layer '{}' is not Fortified eligible",
                    round_index + 1,
                    balloon.base
                ));
            }
        }
    }
    Ok(())
}

fn load_stories(
    loader: &LuaContentLoader,
    lua: &Lua,
    content_root: &Path,
    manifest: &Manifest,
) -> Result<Vec<StoryBundle>, String> {
    let mut story_ids: Vec<String> = fs::read_dir(content_root)
        .map_err(|e| format!("read content root {}: {}", content_root.display(), e))?
        .filter_map(|entry| {
            let entry = entry.ok()?;
            let path = entry.path();
            if !path.is_dir() {
                return None;
            }
            let id = entry.file_name().to_string_lossy().into_owned();
            let has_story_files = ["entity.lua", "ability.lua", "mission.lua", "map.lua"]
                .iter()
                .all(|name| path.join(name).is_file());
            has_story_files.then_some(id)
        })
        .collect();
    story_ids.sort();

    let active_creeps: HashSet<&str> = manifest
        .creeps
        .iter()
        .filter(|creep| !creep.tombstone)
        .map(|creep| creep.id.as_str())
        .collect();

    story_ids
        .into_iter()
        .map(|id| {
            let entity = loader.load_json_value(lua, &format!("{}/entity.lua", id))?;
            let ability = loader.load_json_value(lua, &format!("{}/ability.lua", id))?;
            let mission = loader.load_json_value(lua, &format!("{}/mission.lua", id))?;
            let map = loader.load_map_json_value(lua, &format!("{}/map.lua", id), &id)?;
            validate_map_creep_references(&id, &map, &active_creeps)?;
            Ok(StoryBundle {
                id,
                entity,
                ability,
                mission,
                map,
            })
        })
        .collect()
}

fn validate_map_creep_references(
    story_id: &str,
    map: &serde_json::Value,
    active_creeps: &HashSet<&str>,
) -> Result<(), String> {
    let forbidden = [
        "Label",
        "HP",
        "DefendPhysic",
        "DefendMagic",
        "MoveSpeed",
        "damage",
        "attack_range",
        "enemy_type",
        "ai_type",
        "exp_reward",
        "gold_reward",
        "coins",
    ];
    let Some(creeps) = map.get("Creep").and_then(serde_json::Value::as_array) else {
        return Ok(());
    };
    for creep in creeps {
        let name = creep
            .get("Name")
            .and_then(serde_json::Value::as_str)
            .ok_or_else(|| format!("story {} map Creep[] entry missing Name", story_id))?;
        for field in forbidden {
            if creep.get(field).is_some() {
                return Err(format!(
                    "story {} map Creep '{}' has forbidden map-local unit field '{}'",
                    story_id, name, field
                ));
            }
        }
        if !active_creeps.contains(name) {
            return Err(format!(
                "story {} map Creep '{}' does not resolve to a generated creep template",
                story_id, name
            ));
        }
    }
    Ok(())
}

/// Strictly valid summoner and trinket rows for tests whose subject is not the catalog.
/// Production templates and the intentional missing-catalog fixtures do not use this.
#[cfg(test)]
pub(crate) const FIXTURE_REQUIRED_MOBA_CATALOGS: &str = concat!(
    "moba_summoners = { { catalog_id = 1, id = 'fixture_blink', display_name = 'Blink', description = 'Fixture blink.', cooldown = 12, target = 'point', operation = { kind = 'point_blink', range = 30, out_of_range = 'reject' } } }",
    ", ",
    "moba_trinkets = { { catalog_id = 1, id = 'fixture_lantern', display_name = 'Lantern', description = 'Fixture trinket.', placement_range = 600, initial_charges = 1, max_charges = 2, recharge_seconds = 120, lifetime_seconds = 90, sight_radius = 900, detection_level = 0, stealth_level = 1, hit_points = 3, maximum_owned_placements = 3, direct_attack = 'disclosed_enemy', automatic_acquisition = 'disabled' } }",
);

#[cfg(test)]
mod tests {
    #[test]
    fn healing_reduction_content_is_optional_bounded_and_hashed() {
        use super::*;
        let root=PathBuf::from(env!("CARGO_MANIFEST_DIR")).parent().unwrap().join("scripts/lua_data");
        let content=load_content(root).unwrap();
        let item=content.manifest.moba_items.iter().find(|i|i.id=="moba_training_hex").unwrap();
        let raw=serde_json::to_value(item).unwrap();
        for bad in [serde_json::json!({"multiplier":-0.1,"duration":4}),serde_json::json!({"multiplier":1,"duration":4}),
            serde_json::json!({"multiplier":0.9999,"duration":4}),serde_json::json!({"multiplier":0.5,"duration":0}),
            serde_json::json!({"multiplier":0.5,"duration":61}),serde_json::json!({"multiplier":"0.5","duration":4}),
            serde_json::json!({"multiplier":0.5,"duration":4,"typo":1})] {
            let mut value=raw.clone();value["active"]["healing_reduction"]=bad;
            assert!(serde_json::from_value::<MobaItemEntry>(value).map_or(true,|i|validate_moba_items(&[i]).is_err()));
        }
        let before=omoba_content_model::canonical_template_hash(&raw).unwrap();
        let mut changed=raw.clone();changed["active"]["healing_reduction"]["duration"]=serde_json::json!(5);
        assert_ne!(before,omoba_content_model::canonical_template_hash(&changed).unwrap());
        let mut legacy=raw;legacy["active"].as_object_mut().unwrap().remove("healing_reduction");
        let legacy=serde_json::from_value::<MobaItemEntry>(legacy).unwrap();validate_moba_items(&[legacy.clone()]).unwrap();
        assert!(legacy.active.unwrap().rust_literal().contains("healing_reduction:None"));
    }
    #[test]
    fn brush_bounds_identity_capacity_and_optional_serialization_are_validated() {
        use super::*;
        let root=PathBuf::from(env!("CARGO_MANIFEST_DIR")).parent().unwrap().join("scripts/lua_data");
        let map=load_content(root).unwrap().manifest.moba_maps.remove(0);
        assert_eq!(map.brushes.len(),6);
        for brush in &map.brushes {
            let surface=map.presentation_surfaces.iter().find(|s|s.id==brush.id).unwrap();
            assert_eq!(surface.points,vec![brush.min,brush.max]);
        }
        let mut overlapping=map.clone();
        overlapping.brushes[1].min=overlapping.brushes[0].min;
        overlapping.brushes[1].max=overlapping.brushes[0].max;
        assert!(validate_moba_maps(&[overlapping]).is_ok(),"distinct identities may form connected brush");
        for case in 0..5 {
            let mut bad=map.clone();
            match case {
                0=>bad.brushes[0].min=bad.brushes[0].max,
                1=>bad.brushes[0].id="../bad".into(),
                2=>bad.brushes[0].min[0]=-100001,
                3=>bad.brushes.push(bad.brushes[0].clone()),
                _=>bad.brushes=vec![bad.brushes[0].clone();33],
            }
            assert!(validate_moba_maps(&[bad]).is_err(),"brush case {case}");
        }
        let before=omoba_content_model::canonical_template_hash(&serde_json::to_value(&map).unwrap()).unwrap();
        let mut changed=map.clone();changed.brushes[0].min[0]+=1;
        assert_ne!(before,omoba_content_model::canonical_template_hash(&serde_json::to_value(&changed).unwrap()).unwrap());
        changed.brushes.clear();
        let legacy=serde_json::to_value(changed).unwrap();assert!(legacy.get("brushes").is_none());
        assert!(serde_json::from_value::<MobaMapEntry>(legacy).unwrap().brushes.is_empty());
    }
    #[test]
    fn public_map_surfaces_validate_shapes_bounds_capacity_and_identity() {
        use super::*;
        use omoba_content_model::canonical_template_hash;
        let root=PathBuf::from(env!("CARGO_MANIFEST_DIR")).parent().unwrap().join("scripts/lua_data");
        let mut map=load_content(root).unwrap().manifest.moba_maps.remove(0);
        map.presentation_surfaces.clear();
        let legacy=serde_json::to_value(&map).unwrap();
        assert!(legacy.get("presentation_surfaces").is_none(),"empty new field preserves legacy catalog serialization");
        assert!(serde_json::from_value::<MobaMapEntry>(legacy.clone()).unwrap().presentation_surfaces.is_empty());
        map.presentation_surfaces=vec![
            MobaMapSurfaceEntry {id:"central_river".into(),kind:MobaMapSurfaceKindEntry::River,width:80,
                points:vec![[120,2280],[650,1700],[1200,1200],[1700,650],[2280,120]]},
            MobaMapSurfaceEntry {id:"north_grove".into(),kind:MobaMapSurfaceKindEntry::Jungle,width:0,
                points:vec![[400,200],[1000,1150]]}];
        validate_moba_maps(&[map.clone()]).unwrap();
        let authored=serde_json::to_value(&map).unwrap();
        assert_ne!(canonical_template_hash(&legacy).unwrap(),canonical_template_hash(&authored).unwrap());
        assert_eq!(legacy["lanes"],authored["lanes"]);
        assert_eq!(legacy["terrain"],authored["terrain"]);
        assert_eq!(legacy["jungle_camps"],authored["jungle_camps"]);
        for case in 0..14 {
            let mut bad=map.clone();
            match case {
                0=>bad.presentation_surfaces[0].id="Invalid".into(),
                1=>bad.presentation_surfaces[1].id="central_river".into(),
                2=>bad.presentation_surfaces[0].width=9,
                3=>bad.presentation_surfaces[0].width=201,
                4=>bad.presentation_surfaces[0].points.truncate(1),
                5=>bad.presentation_surfaces[0].points=vec![[1200,0];17],
                6=>bad.presentation_surfaces[0].points[1]=bad.presentation_surfaces[0].points[0],
                7=>bad.presentation_surfaces[0].points[0][1]=-1400,
                8=>bad.presentation_surfaces[1].width=1,
                9=>bad.presentation_surfaces[1].points.push([700,800]),
                10=>bad.presentation_surfaces[1].points[1][0]=400,
                11=>bad.presentation_surfaces[1].points[0][0]=-1,
                12=>bad.presentation_surfaces=vec![bad.presentation_surfaces[0].clone();33],
                _=>bad.presentation_surfaces=(0..17).map(|i|MobaMapSurfaceEntry {
                    id:format!("river_{i}"),kind:MobaMapSurfaceKindEntry::River,width:10,
                    points:(0..16).map(|n|[1000+n*5,-1200+n*100]).collect()}).collect(),
            }
            assert!(validate_moba_maps(&[bad]).is_err(),"surface case {case}");
        }
        for (field,value) in [("kind",serde_json::json!("lane")),("width",serde_json::json!(80.5)),
            ("points",serde_json::json!([[1200.5,0],[1250,100]])),("unknown",serde_json::json!(true))] {
            let mut bad=serde_json::to_value(&map.presentation_surfaces[0]).unwrap();bad[field]=value;
            assert!(serde_json::from_value::<MobaMapSurfaceEntry>(bad).is_err(),"invalid {field}");
        }
    }

    #[test]
    fn terrain_catalog_validates_corridors_leashes_and_hash() {
        use super::*;
        use omoba_content_model::canonical_template_hash;
        let root=PathBuf::from(env!("CARGO_MANIFEST_DIR")).parent().unwrap().join("scripts/lua_data");
        let maps=load_content(root).unwrap().manifest.moba_maps;
        assert_eq!(maps[0].terrain.len(),14);
        for case in 0..11 {
            let mut bad=maps.clone();
            match case {
                0=>bad[0].terrain[0].id="BAD".into(),
                1=>bad[0].terrain[1].id=bad[0].terrain[0].id.clone(),
                2=>bad[0].terrain[0].min[0]=i32::MIN,
                3=>bad[0].terrain[0].max[0]=bad[0].terrain[0].min[0],
                4=>bad[0].terrain[0].max[1]=bad[0].terrain[0].min[1]-1,
                5=>{ bad[0].terrain[0].min=[1100,1100];bad[0].terrain[0].max=[1200,1200]; },
                6=>{ bad[0].terrain[0].min=[-10,1300];bad[0].terrain[0].max=[10,1310]; },
                7=>{ let [x,y]=bad[0].jungle_camps[0].position;bad[0].terrain[0].min=[x,y];bad[0].terrain[0].max=[x+10,y+10]; },
                8=>{ let [x,y]=bad[0].jungle_camps[0].position;bad[0].terrain[0].min=[x+19,y];bad[0].terrain[0].max=[x+30,y+10]; },
                9=>bad[0].terrain=vec![bad[0].terrain[0].clone();33],
                10=>{
                    for lane in &mut bad[0].lanes { lane.waypoints=vec![[0,0],[2400,0]]; }
                    bad[0].terrain=vec![MobaTerrainEntry { id:"spawn_wall".into(),min:[350,-10],max:[370,10],passes_vision:false }];
                },
                _=>unreachable!(),
            }
            assert!(validate_moba_maps(&bad).is_err(),"terrain case {case}");
        }
        let before=canonical_template_hash(&serde_json::to_value(&maps).unwrap()).unwrap();
        let mut changed=maps.clone();changed[0].terrain[0].max[0]+=1;
        assert!(validate_moba_maps(&changed).is_ok());
        let mut detour=maps[0].clone();let [x,y]=detour.jungle_camps[0].position;
        detour.terrain=vec![MobaTerrainEntry {id:"camp_detour".into(),min:[x+100,y],max:[x+110,y+10],passes_vision:false}];
        assert!(validate_moba_maps(&[detour]).is_ok(),"public obstacle inside leash is supported by real NPC pathing");
        assert_ne!(before,canonical_template_hash(&serde_json::to_value(changed).unwrap()).unwrap());
        let raw=serde_json::to_value(&maps[0].terrain[0]).unwrap();
        for (key,value) in [("min",serde_json::json!([1.5,2])),("max",serde_json::json!([1,2,3])),("typo",serde_json::json!(1))] {
            let mut bad=raw.clone();bad[key]=value;
            assert!(serde_json::from_value::<MobaTerrainEntry>(bad).is_err());
        }
        let mut legacy=serde_json::to_value(&maps[0]).unwrap();legacy.as_object_mut().unwrap().remove("terrain");
        assert!(serde_json::from_value::<MobaMapEntry>(legacy).unwrap().terrain.is_empty());
    }
    #[test]
    fn jungle_catalog_rejects_bad_values_and_hashes_every_rule() {
        use super::*;
        use omoba_content_model::canonical_template_hash;
        let root = PathBuf::from(env!("CARGO_MANIFEST_DIR")).parent().unwrap().join("scripts/lua_data");
        let maps = load_content(root).unwrap().manifest.moba_maps;
        assert_eq!(maps[0].jungle_camps.len(), 16);
        let group=maps[0].jungle_camps.iter().position(|c|c.members.len()==5).unwrap();
        for case in 0..11 {
            let mut bad=maps.clone();let camp=&mut bad[0].jungle_camps[group];
            match case {
                0=>camp.members=vec![camp.members[0].clone();9],
                1=>camp.members[0].offset=[0,0],
                2=>camp.members[0].hp=0,
                3=>camp.members[0].offset=[i32::MAX,0],
                4=>camp.patience_seconds=-1,
                5=>camp.soft_reset_seconds=0,
                6=>camp.soft_reset_seconds=11,
                7=>camp.members[0].id="BAD".into(),
                8=>camp.members[0].offset=camp.members[1].offset,
                9=>camp.members[0].xp=10001,
                10=>camp.leash_radius=i32::MIN,
                _=>unreachable!(),
            }
            assert!(validate_moba_maps(&bad).is_err(),"member/reset case {case}");
        }
        for case in 0..13 {
            let mut bad = maps.clone();
            let c = &mut bad[0].jungle_camps[0];
            match case {
                0 => c.id = "BAD".into(), 1 => c.hp = 0, 2 => c.damage = -1,
                3 => c.move_speed = 0, 4 => c.attack_range = 5000, 5 => c.leash_radius = 0,
                6 => c.attack_interval_seconds = 0, 7 => c.respawn_seconds = 0,
                8 => c.gold = 10_001, 9 => c.xp = 10_001, 10 => c.position[0] = i32::MAX,
                11 => { bad[0].jungle_camps[1].id = bad[0].jungle_camps[0].id.clone(); },
                12 => { bad[0].jungle_camps = vec![bad[0].jungle_camps[0].clone();33]; },
                _ => unreachable!(),
            }
            assert!(validate_moba_maps(&bad).is_err(), "camp case {case}");
        }
        let before = canonical_template_hash(&serde_json::to_value(&maps).unwrap()).unwrap();
        let mut changed = maps.clone(); changed[0].jungle_camps[0].gold += 1;
        assert_ne!(before, canonical_template_hash(&serde_json::to_value(changed).unwrap()).unwrap());
        let raw = serde_json::to_value(&maps[0].jungle_camps[0]).unwrap();
        for (key,value) in [("hp",serde_json::json!(1.5)),("typo",serde_json::json!(1)),("gold",serde_json::json!(-1))] {
            let mut bad = raw.clone(); bad[key] = value;
            assert!(serde_json::from_value::<MobaJungleEntry>(bad).is_err());
        }
    }
    #[test]
    fn death_split_trees_bound_depth_population_homes_and_hash_descendants() {
        use super::*;
        use omoba_content_model::canonical_template_hash;
        let root=PathBuf::from(env!("CARGO_MANIFEST_DIR")).parent().unwrap().join("scripts/lua_data");
        let maps=load_content(root).unwrap().manifest.moba_maps;
        // The nobu map has only its two bosses until nobu-map-comparison.md §5.4 (E187).
        for map in maps.iter().filter(|map|map.id!="nobu") {
            assert_eq!(map.jungle_camps.iter().filter(|c|!c.death_children.is_empty()).count(),2);
        }
        let index=maps[0].jungle_camps.iter().position(|c|!c.death_children.is_empty()).unwrap();
        for case in 0..9 {
            let mut bad=maps.clone();let c=&mut bad[0].jungle_camps[index];
            match case {
                0=>c.death_children=vec![c.death_children[0].clone();5],
                1=>c.death_children[0].death_children[0].death_children=vec![c.members[0].clone()],
                2=>{c.members=(0..8).map(|i| {
                    let mut m=c.death_children[0].clone();m.offset=[20+i*20,100];
                    m.death_children=(0..4).map(|j|{let mut n=m.death_children[0].clone();n.offset=[10+j*10,10];n}).collect();m
                }).collect();},
                3=>c.death_children[0].hp=0,
                4=>c.death_children[0].offset=[i32::MAX,0],
                5=>{c.leash_radius=100;c.attack_range=50;},
                6=>c.death_children[1].offset=c.death_children[0].offset,
                7=>c.death_children[0].death_children[0].gold=10001,
                8=>c.death_children[0].death_children[0].id="BAD".into(),
                _=>unreachable!(),
            }
            assert!(validate_moba_maps(&bad).is_err(),"split case {case}");
        }
        let before=canonical_template_hash(&serde_json::to_value(&maps).unwrap()).unwrap();
        let mut changed=maps.clone();changed[0].jungle_camps[index].death_children[0].death_children[0].gold+=1;
        assert_ne!(before,canonical_template_hash(&serde_json::to_value(changed).unwrap()).unwrap());
        let mut legacy=serde_json::to_value(&maps[0].jungle_camps[index]).unwrap();
        legacy.as_object_mut().unwrap().remove("death_children");
        assert!(serde_json::from_value::<MobaJungleEntry>(legacy).unwrap().death_children.is_empty());
    }

    #[test]
    fn base_structure_rules_are_bounded_optional_and_part_of_map_hash() {
        use super::*;
        let root=PathBuf::from(env!("CARGO_MANIFEST_DIR")).parent().unwrap().join("scripts/lua_data");
        let map=load_content(root).unwrap().manifest.moba_maps.remove(0);
        for case in 0..13 {
            let mut bad=map.clone();let s=bad.base_structures.as_mut().unwrap();
            match case {
                0=>s.inhibitor_offset=400,1=>s.inhibitor_hp=0,2=>s.inhibitor_respawn_seconds=-1,
                3=>s.nexus_tower_offset=s.inhibitor_offset,4=>s.nexus_tower_hp=100_001,
                5=>s.nexus_tower_respawn_seconds=3601,6=>s.nexus_tower_respawn_hp_percent=0,
                7=>s.nexus_tower_respawn_hp_percent=101,8=>s.siege_minion_id="missing".into(),
                9=>s.super_minion.id=bad.minion_wave[0].id.clone(),10=>s.super_minion.count=2,
                11=>s.super_minion.every=3,_=>s.super_minion.move_speed=0,
            }
            assert!(validate_moba_maps(&[bad]).is_err(),"base structure case {case}");
        }
        let before=omoba_content_model::canonical_template_hash(&serde_json::to_value(&map).unwrap()).unwrap();
        let mut changed=map;changed.base_structures=None;
        validate_moba_maps(&[changed.clone()]).unwrap();
        assert_ne!(before,omoba_content_model::canonical_template_hash(&serde_json::to_value(changed).unwrap()).unwrap());
    }
    #[test]
    fn minion_composition_rejects_invalid_and_unbounded_waves_and_hashes_rules() {
        use super::*;
        let root=PathBuf::from(env!("CARGO_MANIFEST_DIR")).parent().unwrap().join("scripts/lua_data");
        let map=load_content(root).unwrap().manifest.moba_maps.remove(0);
        // The original side-lane counts (E187: infantry, archers, gunners, cavalry).
        assert_eq!(map.minion_wave.iter().map(|m|m.count).collect::<Vec<_>>(),vec![3,2,2,1]);
        for case in 0..12 {
            let mut bad=map.clone();
            match case {
                0=>bad.minion_wave[0].id="BAD".into(),
                1=>bad.minion_wave[0].count=0,
                2=>bad.minion_wave[0].count=u32::MAX,
                3=>bad.minion_wave[0].every=0,
                4=>bad.minion_wave[0].hp=0,
                5=>bad.minion_wave[0].damage=-1,
                6=>bad.minion_wave[0].attack_range=1001,
                7=>bad.minion_wave[0].move_speed=0,
                8=>bad.wave_interval_seconds=0,
                9=>bad.minion_wave[1].id=bad.minion_wave[0].id.clone(),
                10=>for m in &mut bad.minion_wave {m.count=8;},
                _=>for m in &mut bad.minion_wave {m.every=3;},
            }
            assert!(validate_moba_maps(&[bad]).is_err(),"invalid wave case {case}");
        }
        let before=omoba_content_model::canonical_template_hash(&serde_json::to_value(&map).unwrap()).unwrap();
        let mut changed=map;changed.minion_wave[1].attack_range+=1;
        validate_moba_maps(&[changed.clone()]).unwrap();
        assert_ne!(before,omoba_content_model::canonical_template_hash(&serde_json::to_value(changed).unwrap()).unwrap());
    }
    #[test]
    fn original_lane_counts_fall_waves_intensify_and_regen_are_bounded_and_hashed() {
        // E187: the original mid lane counts, the inhibitor fall waves, the general tower intensify
        // and the structure HP regeneration are validated map data and part of the map hash.
        use super::*;
        let root=PathBuf::from(env!("CARGO_MANIFEST_DIR")).parent().unwrap().join("scripts/lua_data");
        let map=load_content(root).unwrap().manifest.moba_maps.into_iter().find(|m|m.id=="three_lane_training").unwrap();
        validate_moba_maps(&[map.clone()]).unwrap();
        assert_eq!(map.minion_wave.iter().map(|m|m.lane_counts.get("mid").copied()).collect::<Vec<_>>(),vec![Some(4),Some(3),Some(3),None]);
        for case in 0..16 {
            let mut bad=map.clone();let s=bad.base_structures.as_mut().unwrap();
            match case {
                0=>{bad.minion_wave[0].lane_counts.insert("nowhere".into(),2);},
                1=>{bad.minion_wave[0].lane_counts.insert("mid".into(),0);},
                2=>{bad.minion_wave[0].lane_counts.insert("mid".into(),9);},
                // 8 + 3 + 3 + 3 > 16 in mid only.
                3=>{for m in &mut bad.minion_wave {m.lane_counts.insert("mid".into(),if m.id=="lane_melee"{8}else{3});}},
                4=>{s.super_minion.lane_counts.insert("mid".into(),1);},
                5=>s.fall_reinforcements[0].delay_seconds=0,
                6=>s.fall_reinforcements[0].delay_seconds=3601,
                7=>s.fall_reinforcements[0].count=0,
                8=>s.fall_reinforcements[0].count=17,
                9=>s.fall_reinforcements[0].minion_id="missing".into(),
                10=>s.fall_reinforcements[0].minion_id=s.super_minion.id.clone(),
                11=>{let extra=s.fall_reinforcements[0].clone();s.fall_reinforcements.resize(17,extra);},
                12=>bad.structure_stats.as_mut().unwrap().nexus_tower_intensify_damage=-1,
                13=>bad.structure_stats.as_mut().unwrap().nexus_tower_intensify_armor=201,
                14=>bad.structure_stats.as_mut().unwrap().base_hp_regen=-1,
                _=>bad.structure_stats.as_mut().unwrap().nexus_tower_hp_regen=1001,
            }
            assert!(validate_moba_maps(&[bad]).is_err(),"case {case}");
        }
        // Mid at the bound (16 units, with room for the super minions' 2 left out by the siege
        // swap) stays valid.
        let mut bound=map.clone();
        for m in &mut bound.minion_wave {m.lane_counts.insert("mid".into(),if m.id=="lane_siege"{2}else if m.id=="lane_melee"{8}else{3});}
        validate_moba_maps(&[bound]).unwrap();
        let hash=|m:&MobaMapEntry|omoba_content_model::canonical_template_hash(&serde_json::to_value(m).unwrap()).unwrap();
        let before=hash(&map);
        let mut changed=map.clone();changed.minion_wave[0].lane_counts.clear();assert_ne!(hash(&changed),before);
        let mut changed=map.clone();changed.base_structures.as_mut().unwrap().fall_reinforcements.pop();assert_ne!(hash(&changed),before);
        let mut changed=map.clone();changed.structure_stats.as_mut().unwrap().nexus_tower_intensify_armor=0;assert_ne!(hash(&changed),before);
        let mut changed=map.clone();changed.structure_stats.as_mut().unwrap().base_hp_regen=0;assert_ne!(hash(&changed),before);
        // Absent fields are the old behaviour and keep the old JSON (no empty keys).
        let mut legacy=map;legacy.minion_wave.iter_mut().for_each(|m|m.lane_counts.clear());
        legacy.base_structures.as_mut().unwrap().fall_reinforcements.clear();
        let json=serde_json::to_string(&legacy).unwrap();
        assert!(!json.contains("lane_counts") && !json.contains("fall_reinforcements"));
    }
    #[test]
    fn minion_cadence_schema_defaults_bounds_types_and_canonical_hash() {
        use super::*;
        let root=PathBuf::from(env!("CARGO_MANIFEST_DIR")).parent().unwrap().join("scripts/lua_data");
        let map=load_content(root).unwrap().manifest.moba_maps.remove(0);
        let mut legacy=serde_json::to_value(&map.minion_wave[0]).unwrap();legacy.as_object_mut().unwrap().remove("attack_interval_ms");
        assert_eq!(serde_json::from_value::<MobaMinionEntry>(legacy.clone()).unwrap().attack_interval_ms,1000);
        for value in [serde_json::json!(1.5),serde_json::json!("1000"),serde_json::json!(true),serde_json::Value::Null]{let mut bad=legacy.clone();bad["attack_interval_ms"]=value;assert!(serde_json::from_value::<MobaMinionEntry>(bad).is_err());}
        for ms in [0,-1,10001,i32::MAX]{for special in [false,true]{let mut bad=map.clone();if special{bad.base_structures.as_mut().unwrap().super_minion.attack_interval_ms=ms;}else{bad.minion_wave[0].attack_interval_ms=ms;}assert!(validate_moba_maps(&[bad]).is_err());}}
        for ms in [1,1000,1500,10000]{let mut valid=map.clone();valid.minion_wave[0].attack_interval_ms=ms;valid.base_structures.as_mut().unwrap().super_minion.attack_interval_ms=ms;validate_moba_maps(&[valid]).unwrap();}
        let hash=|m:&MobaMapEntry|omoba_content_model::canonical_template_hash(&serde_json::to_value(m).unwrap()).unwrap();let before=hash(&map);let mut changed=map;changed.minion_wave[0].attack_interval_ms+=1;assert_ne!(hash(&changed),before);
    }
    #[test]
    fn hero_source_validation_admits_only_roster_heroes_or_test_only_fixtures() {
        use super::*;
        let root = PathBuf::from(env!("CARGO_MANIFEST_DIR")).parent().unwrap().join("scripts/lua_data");
        let manifest = load_content(root).unwrap().manifest;
        let roster = manifest.hero_sources.clone().expect("generated source roster");
        validate_hero_sources(&manifest.heroes,Some(&roster)).unwrap();
        let source = manifest.heroes.iter().find(|h|h.id=="saika_magoichi").unwrap().clone();
        let fixture = manifest.heroes.iter().find(|h|h.id=="training_luminary").unwrap().clone();
        assert!(fixture.test_only && fixture.source_ref.is_none());
        let commit = roster.commit.clone();
        for case in 0..7 {
            let (mut a, mut b) = (source.clone(), fixture.clone());
            match case {
                0 => b.common.test_only = false,                                            // neither marker
                1 => a.common.test_only = true,                                             // both markers
                2 => a.common.source_ref = Some(format!("other_site@{commit}:B01")),
                3 => a.common.source_ref = Some("history_nobu@0000000000000000000000000000000000000000:B01".into()),
                4 => a.common.source_ref = Some(format!("history_nobu@{commit}:Z99")),
                5 => a.common.source_ref = Some("history_nobu:B01".into()),
                6 => { b.common.test_only = false; b.common.source_ref = a.common.source_ref.clone(); } // one source hero twice
                _ => unreachable!(),
            }
            assert!(validate_hero_sources(&[a,b],Some(&roster)).is_err(),"hero source case {case}");
        }
        // Playable heroes take their stats from the source unit: incomplete or implausible stats fail.
        for case in 0..4 {
            let mut broken = roster.clone();
            let stats = &mut broken.heroes.iter_mut().find(|entry|entry.id=="B01").unwrap().stats;
            match case {
                0 => stats.health = None,
                1 => stats.primary = Some("cunning".into()),
                2 => stats.attack_rate = Some(0.0),
                3 => stats.attack_damage_max = Some(1.0),
                _ => unreachable!(),
            }
            assert!(validate_hero_sources(&[source.clone()],Some(&broken)).is_err(),"source stats case {case}");
        }
        // A skill-set variant shares its base's source hero; it may not borrow another's or chain.
        let mut variant = source.clone();
        variant.common.id = "saika_magoichi_old".into();
        variant.common.variant_of = Some("saika_magoichi".into());
        validate_hero_sources(&[source.clone(),variant.clone()],Some(&roster)).unwrap();
        for case in 0..4 {
            let (a, mut v) = (source.clone(), variant.clone());
            match case {
                0 => v.common.variant_of = Some("missing_hero".into()),
                1 => v.common.source_ref = Some(format!("history_nobu@{commit}:B02")),
                2 => v.common.variant_of = None,                                          // then a second claim
                3 => { let mut w = v.clone(); w.common.id = "w".into(); w.common.variant_of = Some(v.common.id.clone());
                       assert!(validate_hero_sources(&[a.clone(),v.clone(),w],Some(&roster)).is_err(),"variant of a variant"); continue; }
                _ => unreachable!(),
            }
            assert!(validate_hero_sources(&[a,v],Some(&roster)).is_err(),"variant case {case}");
        }
        let mut no_start = roster.clone();
        no_start.heroes.iter_mut().find(|entry|entry.id=="B01").unwrap().stats.starting_mana = None;
        validate_hero_sources(&[source.clone()],Some(&no_start)).unwrap();
        assert!(validate_hero_sources(&[source],None).is_err(),"a source_ref needs the roster");
        validate_hero_sources(&[fixture],None).unwrap();
    }

    #[test]
    fn moba_map_validation_rejects_bad_routes_before_generation() {
        use super::*;
        let root = PathBuf::from(env!("CARGO_MANIFEST_DIR")).parent().unwrap().join("scripts/lua_data");
        let maps = load_content(root).unwrap().manifest.moba_maps;
        assert!(validate_moba_maps(&maps).is_ok());
        for case in 0..15 {
            let mut maps = maps.clone();
            match case {
                11 => maps[0].hero_xp_scale = Some(0.05),
                12 => maps[0].hero_xp_scale = Some(10.5),
                13 => maps[0].hero_xp_scale = Some(1.0005),
                14 => maps[0].hero_xp_scale = Some(f64::NAN),
                0 => maps.push(maps[0].clone()),
                1 => maps[0].id = "BAD".into(),
                2 => maps[0].base_unlock = "unknown".into(),
                3 => maps[0].tower_offset = i32::MAX,
                4 => { maps[0].lanes.pop(); },
                5 => maps[0].lanes[1].id = maps[0].lanes[0].id.clone(),
                6 => maps[0].lanes[0].waypoints[0] = [1,0],
                7 => maps[0].lanes[0].waypoints.last_mut().unwrap()[0] += 1,
                8 => maps[0].lanes[0].waypoints[1][1] = 100_001,
                9 => maps[0].lanes[0].waypoints[1] = [0,0],
                10 => maps[0].lanes[0].waypoints = vec![[0,0];17],
                _ => unreachable!(),
            }
            assert!(validate_moba_maps(&maps).is_err(),"invalid map accepted: case {case}");
        }
        let raw = serde_json::to_value(&maps[0]).unwrap();
        for (field,value) in [("lane_length",serde_json::json!(2400.5)),
            ("tower_offset",serde_json::json!("700")),("typo",serde_json::json!(1))] {
            let mut bad = raw.clone(); bad[field] = value;
            assert!(serde_json::from_value::<MobaMapEntry>(bad).is_err());
        }
    }

    #[test]
    fn moba_tower_layers_are_bounded_ordered_and_catalog_bound() {
        use super::*;
        use omoba_content_model::canonical_template_hash;
        let root = PathBuf::from(env!("CARGO_MANIFEST_DIR")).parent().unwrap().join("scripts/lua_data");
        let maps = load_content(root).unwrap().manifest.moba_maps;
        let map = maps.iter().find(|map| map.id == "three_lane_layered_training").unwrap();
        assert_eq!(map.tower_layers.as_deref(), Some([2200, 1600, 1000].as_slice()));
        for offsets in [vec![], vec![1000; 9], vec![300,700], vec![700,700], vec![700,600], vec![3400], vec![299], vec![i32::MAX]] {
            let mut bad = map.clone(); bad.tower_layers = Some(offsets);
            assert!(validate_moba_maps(&[bad]).is_err());
        }
        let raw = serde_json::to_value(map).unwrap();
        let mut changed = map.clone(); changed.tower_layers = Some(vec![2250,1650,1050]);
        assert!(validate_moba_maps(&[changed.clone()]).is_ok());
        assert_ne!(canonical_template_hash(&raw).unwrap(), canonical_template_hash(&serde_json::to_value(changed).unwrap()).unwrap());
        for value in [serde_json::json!([700.5]), serde_json::json!(["700"])] {
            let mut bad = raw.clone(); bad["tower_layers"] = value;
            assert!(serde_json::from_value::<MobaMapEntry>(bad).is_err());
        }
    }
    #[test]
    fn moba_item_active_authoring_validates_and_emits_all_native_variants() {
        use omoba_content_model::canonical_template_hash;
        let lua = Lua::new();
        let authored: LuaValue = lua.load("return { catalog_id = 1, id = 'fixture', name = 'Fixture', cost = 100, active = { kind = 'shield', amount = 100, duration = 3 }, cooldown = 5 }").eval().unwrap();
        let authored: MobaItemEntry = lua.from_value(authored).unwrap();
        validate_moba_items(&[authored.clone()]).unwrap();
        assert_eq!(authored.active.unwrap().rust_literal(),
            "MobaItemActiveConst::Shield { amount: Fixed64::from_raw(102400), duration: Fixed64::from_raw(3072) }");
        let base = serde_json::json!({ "catalog_id": 1, "id": "fixture", "name": "Fixture", "cost": 100,
            "atk": 0.0, "hp": 0.0, "ms": 0.0, "armor": 0.0, "recipe": [] });
        let passive: MobaItemEntry = serde_json::from_value(base.clone()).unwrap();
        assert_eq!(serde_json::to_value(&passive).unwrap(), base, "passive canonical catalog must not change");
        for (effect, variant, first_raw) in [
            (serde_json::json!({"kind":"shield","amount":100,"duration":3}), "Shield", 102400),
            (serde_json::json!({"kind":"sprint_buff","ms_bonus":60,"duration":1}), "SprintBuff", 61440),
            (serde_json::json!({"kind":"restore_mana","amount":20}), "RestoreMana", 20480),
            (serde_json::json!({"kind":"damage_reduce","percent":0.5,"duration":1}), "DamageReduce", 512),
            (serde_json::json!({"kind":"headshot_next","bonus_damage":60}), "HeadshotNext", 61440),
        ] {
            let mut value = base.clone(); value["active"] = effect.clone(); value["cooldown"] = serde_json::json!(5);
            let item: MobaItemEntry = serde_json::from_value(value).unwrap();
            validate_moba_items(&[item.clone()]).unwrap();
            let literal = item.active.as_ref().unwrap().rust_literal();
            assert!(literal.starts_with(&format!("MobaItemActiveConst::{variant}")));
            assert!(literal.contains(&format!("Fixed64::from_raw({first_raw})")));
            assert_ne!(canonical_template_hash(&serde_json::to_value(&item).unwrap()).unwrap(),
                canonical_template_hash(&base).unwrap());
            let mut unknown = effect.clone(); unknown["typo"] = serde_json::json!(1);
            assert!(serde_json::from_value::<MobaItemActiveEntry>(unknown).is_err());
            for invalid in [0.0, -1.0, 0.0001, f32::INFINITY, f32::NAN, 1_000_001.0] {
                let mut bad = item.clone();
                bad.active = Some(match variant {
                    "Shield" => MobaItemActiveEntry::Shield { amount: invalid, duration: 1.0 },
                    "SprintBuff" => MobaItemActiveEntry::SprintBuff { ms_bonus: invalid, duration: 1.0 },
                    "RestoreMana" => MobaItemActiveEntry::RestoreMana { amount: invalid },
                    "DamageReduce" => MobaItemActiveEntry::DamageReduce { percent: invalid, duration: 1.0 },
                    _ => MobaItemActiveEntry::HeadshotNext { bonus_damage: invalid },
                });
                assert!(validate_moba_items(&[bad]).is_err());
            }
            for cooldown in [-1.0, 0.0001, 3601.0, f32::INFINITY, f32::NAN] {
                let mut bad = item.clone(); bad.cooldown = cooldown;
                assert!(validate_moba_items(&[bad]).is_err());
            }
        }
        for duration in [0.0, -1.0, 0.0001, 61.0, f32::INFINITY, f32::NAN] {
            for active in [MobaItemActiveEntry::Shield { amount: 100.0, duration },
                MobaItemActiveEntry::SprintBuff { ms_bonus: 60.0, duration },
                MobaItemActiveEntry::DamageReduce { percent: 0.5, duration }] {
                let mut bad = passive.clone(); bad.active = Some(active);
                assert!(validate_moba_items(&[bad]).is_err());
            }
        }
        let mut bad = passive; bad.cooldown = 1.0;
        assert!(validate_moba_items(&[bad]).is_err());
        assert!(serde_json::from_value::<MobaItemActiveEntry>(serde_json::json!({"kind":"unknown"})).is_err());
    }

    #[test]
    fn moba_item_validation_rejects_bad_ids_values_recipes_and_unknown_fields() {
        use super::*;
        let item = |id: &str, cost: i32, recipe: &[&str]| MobaItemEntry {
            catalog_id: if id == "sword" || id == "a" { 1 } else { 2 },
            id: id.into(), name: id.into(), cost, atk: 10.0, hp: 0.0, ms: 0.0, armor: 0.0,
            active: None, cooldown: 0.0, lifesteal: 0.0, critical_chance: 0.0, unique_passive: None, purchase_group: None,
            mana_cost: 0.0, consumable: false, charges: None, cast: None, shares_cooldown_with: Vec::new(), aura: None,
            recipe: recipe.iter().map(|id| (*id).into()).collect(),
            target: omoba_content_model::moba_items::MobaItemTargetEntry::legacy_self(),
            source_ref: None, description: None, test_only: false, modifiers: Default::default(), v3: None,
        };
        let sword = item("sword", 100, &[]);
        let upgrade = item("upgrade", 250, &["sword", "sword"]);
        assert!(validate_moba_items(&[sword.clone(), upgrade.clone()]).is_ok());
        let mut invalid_id = upgrade.clone();
        invalid_id.catalog_id = 0;
        assert!(validate_moba_items(&[invalid_id]).is_err());
        invalid_id = upgrade.clone();
        invalid_id.catalog_id = sword.catalog_id;
        assert!(validate_moba_items(&[sword.clone(), invalid_id]).is_err());
        assert!(validate_moba_items(&[upgrade.clone(), sword.clone()]).is_ok(), "declaration order must not define numeric identity");
        for entries in [
            vec![sword.clone(), sword.clone()], vec![item("UPPER", 100, &[])],
            vec![item("negative", -1, &[])], vec![item("unknown", 100, &["missing"])],
            vec![item("self_cycle", 100, &["self_cycle"])],
            vec![item("a", 100, &["b"]), item("b", 100, &["a"])],
            vec![sword.clone(), item("upgrade", 150, &["sword", "sword"])],
            vec![sword.clone(), item("upgrade", 800, &["sword"; 7])],
        ] { assert!(validate_moba_items(&entries).is_err()); }
        for value in [f32::NAN, f32::INFINITY, -1.0, 100_001.0, 0.0001] {
            let mut invalid = sword.clone(); invalid.atk = value;
            assert!(validate_moba_items(&[invalid]).is_err());
        }
        assert!(serde_json::from_value::<MobaItemEntry>(serde_json::json!({
            "id": "bad", "name": "Bad", "cost": 1, "mp": 100
        })).is_err(), "unsupported mana must not be silently ignored");
    }

    #[test]
    fn moba_item_target_contract_keeps_legacy_self_json_and_rejects_mismatches() {
        use omoba_content_model::moba_items::{MobaItemActiveEntry, MobaItemTargetEntry, MobaItemTargetShape, MobaItemTeamFilter};
        let passive = serde_json::json!({ "catalog_id": 1, "id": "fixture", "name": "Fixture", "cost": 100,
            "atk": 0.0, "hp": 0.0, "ms": 0.0, "armor": 0.0, "recipe": [] });
        let item: MobaItemEntry = serde_json::from_value(passive.clone()).unwrap();
        assert!(item.target.is_legacy_self());
        assert_eq!(serde_json::to_value(&item).unwrap(), passive);
        let point = serde_json::json!({
            "catalog_id": 10, "id": "moba_training_flare", "name": "Training Flare", "cost": 450,
            "active": { "kind": "point_nova", "damage": 40, "radius": 80 }, "cooldown": 8,
            "target": { "shape": "point", "range": 500, "team": "enemy", "requires_visible": true, "out_of_range": "reject" }
        });
        let flare: MobaItemEntry = serde_json::from_value(point).unwrap();
        validate_moba_items(&[flare.clone()]).unwrap();
        assert_eq!(flare.target.shape, MobaItemTargetShape::Point);
        assert!(flare.target.rust_literal().contains("MobaItemTargetShapeConst::Point"));
        assert!(flare.active.as_ref().unwrap().rust_literal().contains("PointNova"));
        let mut swapped = flare.clone();
        swapped.target.shape = MobaItemTargetShape::Unit;
        swapped.target.team = MobaItemTeamFilter::Enemy;
        assert!(validate_moba_items(&[swapped]).is_err());
        let mut approach = flare.clone();
        let mut raw = serde_json::to_value(&approach).unwrap();
        raw["target"]["out_of_range"] = serde_json::json!("approach");
        assert!(serde_json::from_value::<MobaItemEntry>(raw).is_err());
        approach.active = Some(MobaItemActiveEntry::Shield { amount: 100.0, duration: 1.0 });
        assert!(validate_moba_items(&[approach]).is_err());
        let mut self_with_point = flare;
        self_with_point.target = MobaItemTargetEntry::legacy_self();
        assert!(validate_moba_items(&[self_with_point]).is_err());
    }
    use super::*;
    use std::fs;
    use std::path::Path;
    use std::time::{SystemTime, UNIX_EPOCH};

    fn temp_root(name: &str) -> PathBuf {
        let stamp = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        std::env::temp_dir().join(format!("omoba_lua_content_{name}_{stamp}"))
    }

    fn td_layer(id: &str, children: &[&str]) -> TdLayerEntry {
        TdLayerEntry {
            id: id.into(),
            label: id.into(),
            hp: 1,
            move_speed: 100,
            children: children.iter().map(|child| (*child).into()).collect(),
            cash: 1,
            leak_value: 1,
            properties: 0,
            accepted_damage: 0xff,
            regrow_eligible: true,
            fortified_eligible: true,
        }
    }

    #[test]
    fn td_layer_validation_reports_unknown_child_and_cycle_paths() {
        let unknown = validate_td_layers(&[td_layer("red", &["missing"])]).unwrap_err();
        assert!(unknown.contains("red"), "{unknown}");
        assert!(unknown.contains("missing"), "{unknown}");
        assert!(unknown.contains("children"), "{unknown}");

        let cyclic = validate_td_layers(&[
            td_layer("red", &["blue"]),
            td_layer("blue", &["green"]),
            td_layer("green", &["red"]),
        ])
        .unwrap_err();
        assert!(cyclic.contains("red -> blue -> green -> red"), "{cyclic}");
    }

    #[test]
    fn td_layer_validation_rejects_invalid_masks_and_stats() {
        let mut invalid_mask = td_layer("red", &[]);
        invalid_mask.accepted_damage = 1 << 12;
        let error = validate_td_layers(&[invalid_mask]).unwrap_err();
        assert!(error.contains("red"), "{error}");
        assert!(error.contains("accepted_damage"), "{error}");

        let mut invalid_hp = td_layer("red", &[]);
        invalid_hp.hp = 0;
        let error = validate_td_layers(&[invalid_hp]).unwrap_err();
        assert!(error.contains("red"), "{error}");
        assert!(error.contains("hp"), "{error}");
    }

    fn write(path: &Path, text: &str) {
        if let Some(parent) = path.parent() {
            fs::create_dir_all(parent).unwrap();
        }
        fs::write(path, text).unwrap();
    }

    fn active_ability() -> ActiveAbilityEntry {
        ActiveAbilityEntry {
            ability_id: "test_active".into(),
            display_name: "Test".into(),
            description: "Test ability".into(),
            icon: "test.png".into(),
            cooldown: 10.0,
            duration: 5.0,
            pulse_interval: 0.5,
            pulse_count: 10,
        }
    }

    #[test]
    fn active_ability_rejects_positive_values_that_quantize_to_zero() {
        let mut ability = active_ability();
        ability.cooldown = 0.0001;
        assert!(validate_active_ability_quantization(&ability).is_err());

        ability.cooldown = 10.0;
        ability.pulse_interval = 0.0001;
        assert!(validate_active_ability_quantization(&ability).is_err());
    }

    #[test]
    fn instant_active_ability_allows_zero_duration_without_pulses() {
        let mut ability = active_ability();
        ability.duration = 0.0;
        ability.pulse_interval = 0.0;
        ability.pulse_count = 0;

        let raw = validate_active_ability_quantization(&ability).unwrap();

        assert_eq!(raw.duration, 0);
    }

    #[test]
    fn active_ability_rejects_non_finite_fixed_values() {
        for value in [f32::NAN, f32::INFINITY, f32::NEG_INFINITY] {
            let mut ability = active_ability();
            ability.duration = value;
            assert!(validate_active_ability_quantization(&ability).is_err());
        }
    }

    fn with_required_catalogs(fields: &str) -> String {
        format!(
            "return function(ctx) return {{ {fields}, {} }} end\n",
            super::FIXTURE_REQUIRED_MOBA_CATALOGS
        )
    }

    fn minimal_story(root: &Path, story: &str, creep: &str) {
        let dir = root.join(story);
        write(
            &dir.join("entity.lua"),
            "return function(ctx) return {} end\n",
        );
        write(
            &dir.join("ability.lua"),
            "return function(ctx) return {} end\n",
        );
        write(
            &dir.join("mission.lua"),
            "return function(ctx) return {} end\n",
        );
        write(
            &dir.join("map.lua"),
            &format!(
                "return function(ctx) return {{ Creep = {{ {{ Name = '{}' }} }} }} end\n",
                creep
            ),
        );
    }

    #[test]
    fn spawn_path_selector_receives_one_based_indices_and_balloon_fields() {
        let root = temp_root("spawn_path_selector_args");
        write(
            &root.join("templates.lua"),
            &with_required_catalogs("creeps = { { id = 'known_creep' } }"),
        );
        minimal_story(&root, "S", "known_creep");
        write(
            &root.join("S/map.lua"),
            r#"return function(ctx)
  return {
    Path = { { Name = 'a' }, { Name = 'b' }, { Name = 'c' } },
    Creep = { { Name = 'known_creep' } },
    SelectSpawnPath = function(round_index, balloon_index, balloon)
      if round_index < 1 or balloon_index < 1 then error('indices must be one-based') end
      for _, key in ipairs({ 'id', 'label', 'base', 'hp', 'camo', 'regrow', 'fortified' }) do
        if balloon[key] == nil then error('missing balloon field ' .. key) end
      end
      return ((balloon_index - 1) % 3) + 1
    end,
  }
end
"#,
        );

        let content = load_content(root.clone()).expect("valid selector content");
        let first_round = content.stories[0].map["SpawnPathSelections"][0]
            .as_array()
            .expect("round selections");
        assert_eq!(
            &first_round[..6],
            serde_json::json!([1, 2, 3, 1, 2, 3]).as_array().unwrap()
        );
        fs::remove_dir_all(root).ok();
    }

    #[test]
    fn spawn_path_selector_rejects_out_of_range_result_with_context() {
        let root = temp_root("spawn_path_selector_range");
        write(
            &root.join("templates.lua"),
            &with_required_catalogs("creeps = { { id = 'known_creep' } }"),
        );
        minimal_story(&root, "S", "known_creep");
        write(
            &root.join("S/map.lua"),
            "return function(ctx) return { Path = { { Name = 'only' } }, Creep = { { Name = 'known_creep' } }, SelectSpawnPath = function() return 2 end } end\n",
        );

        let error = load_content(root.clone()).expect_err("path 2 must be rejected");
        assert!(
            error.contains("story S SelectSpawnPath round 1 balloon 1"),
            "{error}"
        );
        assert!(error.contains("expected an integer in 1..=1"), "{error}");
        fs::remove_dir_all(root).ok();
    }

    #[test]
    fn include_order_is_preserved() {
        let root = temp_root("include_order");
        write(
            &root.join("templates.lua"),
            &with_required_catalogs("creeps = { ctx.include('a.lua')[1], ctx.include('b.lua')[1] }"),
        );
        write(
            &root.join("a.lua"),
            "return function(ctx) return { { id = 'a' } } end\n",
        );
        write(
            &root.join("b.lua"),
            "return function(ctx) return { { id = 'b' } } end\n",
        );
        minimal_story(&root, "S", "a");

        let content = load_content(root.clone()).unwrap();
        let ids: Vec<&str> = content
            .manifest
            .creeps
            .iter()
            .map(|entry| entry.id.as_str())
            .collect();
        assert_eq!(ids, ["a", "b"]);
        fs::remove_dir_all(root).ok();
    }

    #[test]
    fn unsafe_paths_are_rejected() {
        let root = temp_root("unsafe_path");
        write(
            &root.join("templates.lua"),
            "return function(ctx) ctx.read_text('../secret.txt') return {} end\n",
        );
        let err = load_content(root.clone()).unwrap_err();
        assert!(
            err.contains("rejected content path '../secret.txt'"),
            "{err}"
        );
        fs::remove_dir_all(root).ok();
    }

    #[test]
    fn include_cycles_fail_clearly() {
        let root = temp_root("include_cycle");
        write(
            &root.join("templates.lua"),
            "return function(ctx) return ctx.include('a.lua') end\n",
        );
        write(
            &root.join("a.lua"),
            "return function(ctx) return ctx.include('b.lua') end\n",
        );
        write(
            &root.join("b.lua"),
            "return function(ctx) return ctx.include('a.lua') end\n",
        );
        let err = load_content(root.clone()).unwrap_err();
        assert!(err.contains("Lua include cycle"), "{err}");
        fs::remove_dir_all(root).ok();
    }

    #[test]
    fn stories_are_sorted() {
        let root = temp_root("story_sort");
        write(
            &root.join("templates.lua"),
            &with_required_catalogs("creeps = { { id = 'creep_a' } }"),
        );
        minimal_story(&root, "Z", "creep_a");
        minimal_story(&root, "A", "creep_a");
        let content = load_content(root.clone()).unwrap();
        let ids: Vec<&str> = content
            .stories
            .iter()
            .map(|story| story.id.as_str())
            .collect();
        assert_eq!(ids, ["A", "Z"]);
        fs::remove_dir_all(root).ok();
    }

    #[test]
    fn missing_creep_template_reference_fails() {
        let root = temp_root("missing_creep_ref");
        write(
            &root.join("templates.lua"),
            &with_required_catalogs("creeps = { { id = 'known_creep' } }"),
        );
        minimal_story(&root, "S", "missing_creep_template");
        let err = load_content(root.clone()).unwrap_err();
        assert!(err.contains("missing_creep_template"), "{err}");
        fs::remove_dir_all(root).ok();
    }

    #[test]
    fn tower_defense_story_requires_complete_layer_catalog() {
        let root = temp_root("td_requires_layers");
        write(
            &root.join("templates.lua"),
            &with_required_catalogs("creeps = { { id = 'known_creep' } }"),
        );
        minimal_story(&root, "TD", "known_creep");
        write(
            &root.join("TD/map.lua"),
            "return function(ctx) return { GameMode = 'TowerDefense', Creep = { { Name = 'known_creep' } } } end\n",
        );

        let error = load_content(root.clone()).expect_err("TD content needs layer catalog");
        assert!(
            error.contains("TD round 1 references unknown layer 'red'"),
            "{error}"
        );
        fs::remove_dir_all(root).ok();
    }

    const TRAINING_TRINKET_DESCRIPTION: &str = "放置後暫時提供友方視野。電荷有限，用盡後需等待回復。";

    fn training_trinket_lua(rows: &str) -> String {
        format!(
            "return function(ctx) return {{ moba_summoners = {{ {{ catalog_id = 1, id = 'fixture_blink', display_name = 'Blink', description = 'Fixture blink.', cooldown = 12, target = 'point', operation = {{ kind = 'point_blink', range = 30, out_of_range = 'reject' }} }} }}, moba_trinkets = {rows} }} end\n"
        )
    }

    fn valid_trinket_row(catalog_id: u16, id: &str) -> String {
        format!(
            "{{ catalog_id = {catalog_id}, id = '{id}', display_name = '偵察燈', description = '{TRAINING_TRINKET_DESCRIPTION}', placement_range = 600, initial_charges = 1, max_charges = 2, recharge_seconds = 120, lifetime_seconds = 90, sight_radius = 900, detection_level = 0, stealth_level = 1, hit_points = 3, maximum_owned_placements = 3, direct_attack = 'disclosed_enemy', automatic_acquisition = 'disabled' }}"
        )
    }

    #[test]
    fn authored_zone_lifetime_matches_compiled_policy_and_description() {
        let root=PathBuf::from(env!("CARGO_MANIFEST_DIR")).parent().unwrap().join("scripts/lua_data");
        let content=load_content(root).unwrap();
        let independent=content.manifest.abilities.iter().find(|a|a.id=="flame_blade").unwrap();
        assert_eq!(independent.zone_lifetime,Some(omoba_content_model::GroundZoneLifetime::Independent));
        assert!(crate::active_ability_const(crate::ABILITY_FLAME_BLADE).unwrap().zone_independent);
        assert!(!crate::active_ability_const(crate::ABILITY_FLAME_ASSAULT).unwrap().zone_independent);
        assert!(independent.description.contains("施法者死亡後仍持續"));
    }

    #[test]
    fn authored_line_loadout_and_compiled_width_match_shared_semantic_preview() {
        use crate::Fixed64;
        let root=PathBuf::from(env!("CARGO_MANIFEST_DIR")).parent().unwrap().join("scripts/lua_data");let content=load_content(root).unwrap();
        let ability=content.manifest.abilities.iter().find(|a|a.id=="lumen_ray").unwrap();let preview=omoba_content_model::ability_aim_preview(ability).unwrap();
        let compiled=crate::active_ability_const(crate::ability_by_name("lumen_ray").unwrap()).unwrap();
        assert_eq!(compiled.line_widths,vec![Fixed64::from_i32(120);4]);assert!(!preview.requires_movement);
        assert_eq!(compiled.aim_preview_signature,omoba_content_model::ability_aim_preview_signature(ability).unwrap());
        assert_eq!(crate::active_ability_const(crate::ABILITY_FIRE_DASH).unwrap().line_widths,vec![Fixed64::ZERO;4]);
        let hero=content.manifest.heroes.iter().find(|h|h.id=="training_line_mage").unwrap();assert_eq!(hero.abilities[0],"lumen_ray");
    }

    #[test]
    fn shipped_trinket_catalog_loads_training_scout_lantern() {
        let root = PathBuf::from(env!("CARGO_MANIFEST_DIR")).parent().unwrap().join("scripts/lua_data");
        let content = load_content(root).expect("shipped Lua content");
        let trinkets = &content.manifest.moba_trinkets;
        assert_eq!(trinkets.len(), 2);
        let row = &trinkets[0];
        assert_eq!(row.catalog_id, 1);
        assert_eq!(row.id, "training_scout_lantern_v1");
        assert_eq!(row.display_name, "偵察燈");
        assert_eq!(row.description, TRAINING_TRINKET_DESCRIPTION);
        assert_eq!(row.placement_range, 600.0);
        assert_eq!(row.initial_charges, 1);
        assert_eq!(row.max_charges, 2);
        assert_eq!(row.recharge_seconds, 120.0);
        assert_eq!(row.lifetime_seconds, 90.0);
        assert_eq!(row.sight_radius, 900.0);
        assert_eq!(row.detection_level, 0);
        assert_eq!(row.stealth_level, 1);
        assert_eq!(row.hit_points, 3);
        assert_eq!(row.maximum_owned_placements, 3);
        assert_eq!(row.direct_attack, omoba_content_model::moba_trinkets::MobaTrinketDirectAttack::DisclosedEnemy);
        assert_eq!(row.automatic_acquisition, omoba_content_model::moba_trinkets::MobaTrinketAutomaticAcquisition::Disabled);
        validate_moba_trinkets(trinkets).unwrap();
        let authored = content.manifest_value.get("moba_trinkets").and_then(|value| value.as_array()).unwrap();
        assert_eq!(authored.len(), 2);
        assert_eq!(authored[0]["id"], "training_scout_lantern_v1");
        assert_eq!(authored[1]["id"], "training_detection_lantern_v1");
        assert_eq!(content.manifest.moba_summoners.len(), 7);
        let mana=&content.manifest.moba_summoners[6];assert_eq!(mana.catalog_id,7);assert_eq!(mana.id,"training_self_mana_v1");
        assert!(matches!(mana.operation,omoba_content_model::moba_summoners::MobaSummonerOperation::SelfRestoreMana {amount:200.0}));
        let guard=&content.manifest.moba_summoners[5];assert_eq!(guard.catalog_id,6);assert_eq!(guard.id,"training_self_guard_v1");
        assert!(matches!(guard.operation,omoba_content_model::moba_summoners::MobaSummonerOperation::SelfDamageReduction {reduction:0.25,duration:3.0}));
        let sprint=&content.manifest.moba_summoners[4];assert_eq!(sprint.catalog_id,5);assert_eq!(sprint.id,"training_self_sprint_v1");assert_eq!(sprint.cooldown,180.0);
        assert!(matches!(sprint.operation,omoba_content_model::moba_summoners::MobaSummonerOperation::SelfSprint {ms_bonus:80.0,duration:6.0}));
        assert_eq!(content.manifest.moba_summoners[0].id, "training_point_blink_v1");
        assert_eq!(content.manifest.moba_summoners[1].id, "training_self_heal_v1");
    }

    #[test]
    fn trinket_loader_rejects_missing_empty_and_malformed_fixtures() {
        let missing = temp_root("trinket_missing");
        write(
            &missing.join("templates.lua"),
            "return function(ctx) return { moba_summoners = { { catalog_id = 1, id = 'fixture_blink', display_name = 'Blink', description = 'Fixture blink.', cooldown = 12, target = 'point', operation = { kind = 'point_blink', range = 30, out_of_range = 'reject' } } } } end\n",
        );
        let error = load_content(missing.clone()).unwrap_err();
        assert!(error.contains("moba_trinkets"), "{error}");
        assert!(error.contains("rebuild all peers"), "{error}");
        assert!(!error.contains("training_scout_lantern_v1"), "{error}");
        fs::remove_dir_all(missing).ok();

        for (name, rows) in [
            ("trinket_empty", "{}"),
            ("trinket_not_list", "1"),
            ("trinket_unknown_field", "{ catalog_id = 1, id = 'training_scout_lantern_v1', display_name = '偵察燈', description = '放置後暫時提供友方視野。電荷有限，用盡後需等待回復。', placement_range = 600, initial_charges = 1, max_charges = 2, recharge_seconds = 120, lifetime_seconds = 90, sight_radius = 900, detection_level = 0, stealth_level = 1, hit_points = 3, maximum_owned_placements = 3, direct_attack = 'disclosed_enemy', automatic_acquisition = 'disabled', creep_index = true }"),
            ("trinket_unknown_policy", "{ catalog_id = 1, id = 'training_scout_lantern_v1', display_name = '偵察燈', description = '放置後暫時提供友方視野。電荷有限，用盡後需等待回復。', placement_range = 600, initial_charges = 1, max_charges = 2, recharge_seconds = 120, lifetime_seconds = 90, sight_radius = 900, detection_level = 0, stealth_level = 1, hit_points = 3, maximum_owned_placements = 3, direct_attack = 'creep', automatic_acquisition = 'disabled' }"),
            ("trinket_bad_range", "{ catalog_id = 1, id = 'training_scout_lantern_v1', display_name = '偵察燈', description = '放置後暫時提供友方視野。電荷有限，用盡後需等待回復。', placement_range = 0, initial_charges = 1, max_charges = 2, recharge_seconds = 120, lifetime_seconds = 90, sight_radius = 900, detection_level = 0, stealth_level = 1, hit_points = 3, maximum_owned_placements = 3, direct_attack = 'disclosed_enemy', automatic_acquisition = 'disabled' }"),
            ("trinket_bad_charges", "{ catalog_id = 1, id = 'training_scout_lantern_v1', display_name = '偵察燈', description = '放置後暫時提供友方視野。電荷有限，用盡後需等待回復。', placement_range = 600, initial_charges = 2, max_charges = 1, recharge_seconds = 120, lifetime_seconds = 90, sight_radius = 900, detection_level = 0, stealth_level = 1, hit_points = 3, maximum_owned_placements = 3, direct_attack = 'disclosed_enemy', automatic_acquisition = 'disabled' }"),
            ("trinket_control_char", "{ catalog_id = 1, id = 'training_scout_lantern_v1', display_name = '偵察燈\\n', description = '放置後暫時提供友方視野。電荷有限，用盡後需等待回復。', placement_range = 600, initial_charges = 1, max_charges = 2, recharge_seconds = 120, lifetime_seconds = 90, sight_radius = 900, detection_level = 0, stealth_level = 1, hit_points = 3, maximum_owned_placements = 3, direct_attack = 'disclosed_enemy', automatic_acquisition = 'disabled' }"),
        ] {
            let root = temp_root(name);
            let rows = if name == "trinket_empty" || name == "trinket_not_list" {
                rows.to_string()
            } else {
                format!("{{ {rows} }}")
            };
            write(&root.join("templates.lua"), &training_trinket_lua(&rows));
            let error = load_content(root.clone()).expect_err(name);
            assert!(error.contains("rebuild all peers") || error.contains("moba_trinkets") || error.contains("trinket"), "{name}: {error}");
            assert!(error.contains("rebuild all peers"), "{name}: {error}");
            fs::remove_dir_all(root).ok();
        }
    }

    #[test]
    fn trinket_catalog_ids_stay_with_rows_when_declaration_order_changes() {
        let root = temp_root("trinket_reorder");
        let rows = format!("{{ {}, {} }}", valid_trinket_row(2, "second_lantern_v1"), valid_trinket_row(1, "training_scout_lantern_v1"));
        write(&root.join("templates.lua"), &training_trinket_lua(&rows));
        let content = load_content(root.clone()).expect("reordered trinket catalog");
        assert_eq!(content.manifest.moba_trinkets[0].catalog_id, 2);
        assert_eq!(content.manifest.moba_trinkets[0].id, "second_lantern_v1");
        assert_eq!(content.manifest.moba_trinkets[1].catalog_id, 1);
        assert_eq!(content.manifest.moba_trinkets[1].id, "training_scout_lantern_v1");
        assert_eq!(content.manifest_value["moba_trinkets"][0]["catalog_id"], 2);
        fs::remove_dir_all(root).ok();
    }

    #[test]
    fn objective_buff_rules_are_authored_bounded_and_require_known_catalog() {
        let content=load_content(PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../scripts/lua_data")).unwrap();
        let maps=content.manifest.moba_maps;
        assert!(maps.iter().all(|m|m.jungle_camps.iter().filter(|c|c.objective_buff.is_some()).count()==2));
        for case in 0..7 {
            let mut bad=maps.clone();let rule=bad[0].jungle_camps.iter_mut().find_map(|c|c.objective_buff.as_mut()).unwrap();
            match case {0=>rule.duration_seconds=0,1=>rule.duration_seconds=3601,2=>rule.attack_bonus=-1,
                3=>rule.attack_bonus=1001,4=>rule.armor_bonus=1001,5=>{rule.attack_bonus=0;rule.armor_bonus=0;},_=>rule.buff_id="bad id".into()}
            assert!(validate_moba_maps(&bad).is_err(),"case {case}");
        }
        let mut unknown=maps.clone();unknown[0].jungle_camps.iter_mut().find_map(|c|c.objective_buff.as_mut()).unwrap().buff_id="not_catalogued".into();
        assert!(validate_objective_buff_catalog(&unknown,&content.manifest.buffs).is_err());
        assert!(validate_objective_buff_catalog(&maps,&content.manifest.buffs).is_ok());
    }

    #[test]
    fn boss_fields_and_original_rewards_are_bounded_catalogued_hashed_and_optional() {
        // E187: first appearance, respawn growth, defenses, exact interval, tags and original reward.
        use omoba_content_model::canonical_template_hash;
        let content=load_content(PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../scripts/lua_data")).unwrap();
        let maps=content.manifest.moba_maps;
        assert!(validate_moba_maps(&maps).is_ok());
        let boss=maps[0].jungle_camps.iter().position(|c|c.id=="south_epic_guardian").unwrap();
        for case in 0..14 {
            let mut bad=maps.clone();let c=&mut bad[0].jungle_camps[boss];
            match case {
                0=>c.tags=vec!["dragon".into()],
                1=>c.tags=vec!["boss".into(),"boss".into()],
                2=>c.first_spawn_seconds=-1,
                3=>c.first_spawn_seconds=7201,
                4=>c.attack_interval_ms=Some(1600), // rounds to 2 s; the whole-second value says 1
                5=>c.attack_interval_ms=Some(50),
                6=>c.respawn_growth=Some(MobaCampGrowthEntry {hp:-1,damage:0}),
                7=>c.magic_resistance=101,
                8=>c.armor=-1,
                9=>c.original_reward.as_mut().unwrap().buffs.truncate(1), // a rotation of one buff
                10=>c.original_reward.as_mut().unwrap().team_gold=10_001,
                11=>c.original_reward.as_mut().unwrap().buffs[0].stats.magic_resistance=101,
                12=>{let b=&mut c.original_reward.as_mut().unwrap().buffs[0];b.stats=MobaBuffStatsEntry::default();b.attack_bonus=0;b.armor_bonus=0;},
                _=>c.original_reward.as_mut().unwrap().buffs[0].transfer_on_kill=true,
            }
            assert!(validate_moba_maps(&bad).is_err(),"boss case {case}");
        }
        let mut bad=maps.clone();bad[0].jungle_camps.iter_mut().find_map(|c|c.personal_buff.as_mut()).unwrap().stats.attack_speed=5;
        assert!(validate_moba_maps(&bad).is_err(),"personal buffs carry no stats block");
        let mut unknown=maps.clone();unknown[0].jungle_camps[boss].original_reward.as_mut().unwrap().buffs[0].buff_id="not_catalogued".into();
        assert!(validate_objective_buff_catalog(&unknown,&content.manifest.buffs).is_err());
        let mut duplicate=maps.clone();let c=&mut duplicate[0].jungle_camps[boss];
        c.original_reward.as_mut().unwrap().buffs[0].buff_id=c.objective_buff.as_ref().unwrap().buff_id.clone();
        assert!(validate_objective_buff_catalog(&duplicate,&content.manifest.buffs).is_err());
        let before=canonical_template_hash(&serde_json::to_value(&maps).unwrap()).unwrap();
        let mut changed=maps.clone();changed[0].jungle_camps[boss].respawn_growth.as_mut().unwrap().hp+=1;
        assert_ne!(before,canonical_template_hash(&serde_json::to_value(changed).unwrap()).unwrap());
        let mut legacy=serde_json::to_value(&maps[0].jungle_camps[boss]).unwrap();
        for key in ["tags","first_spawn_seconds","respawn_growth","armor","magic_resistance","attack_interval_ms","original_reward"] {
            assert!(legacy.as_object_mut().unwrap().remove(key).is_some(),"{key} is serialized when set");
        }
        let parsed=serde_json::from_value::<MobaJungleEntry>(legacy.clone()).unwrap();
        assert!(parsed.tags.is_empty() && parsed.original_reward.is_none() && parsed.first_spawn_seconds==0 && parsed.attack_interval_ms.is_none());
        legacy["original_reward"]=serde_json::json!({"team_gold":1,"typo":1});
        assert!(serde_json::from_value::<MobaJungleEntry>(legacy).is_err());
        // An ordinary camp serializes none of the new fields (its catalog JSON is unchanged).
        let ordinary=serde_json::to_value(&maps[0].jungle_camps[0]).unwrap();
        assert!(["tags","first_spawn_seconds","respawn_growth","armor","magic_resistance","attack_interval_ms","original_reward"]
            .iter().all(|key|ordinary.get(key).is_none()));
    }

    #[test]
    fn objective_stack_limits_are_bounded_and_legacy_defaults_to_one() {
        let content=load_content(PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../scripts/lua_data")).unwrap();
        for limit in [0,17,u32::MAX] {
            let mut maps=content.manifest.moba_maps.clone();
            maps[0].jungle_camps.iter_mut().find_map(|c|c.objective_buff.as_mut()).unwrap().max_stacks=limit;
            assert!(validate_moba_maps(&maps).is_err());
        }
        let rule=content.manifest.moba_maps[0].jungle_camps.iter().find_map(|c|c.objective_buff.as_ref()).unwrap();
        let mut legacy=serde_json::to_value(rule).unwrap();legacy.as_object_mut().unwrap().remove("max_stacks");
        assert_eq!(serde_json::from_value::<MobaObjectiveBuffEntry>(legacy.clone()).unwrap().max_stacks,1);
        for value in [serde_json::json!(-1),serde_json::json!(1.5),serde_json::json!("4")] {
            legacy["max_stacks"]=value;assert!(serde_json::from_value::<MobaObjectiveBuffEntry>(legacy.clone()).is_err());
        }
    }

    #[test]
    fn personal_buff_scope_transfer_defaults_and_catalog_are_validated() {
        let content=load_content(PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../scripts/lua_data")).unwrap();
        assert_eq!(content.manifest.moba_maps[0].jungle_camps.iter().filter(|c|c.personal_buff.is_some()).count(),4);
        let mut maps=content.manifest.moba_maps.clone();
        let index=maps[0].jungle_camps.iter().position(|c|c.personal_buff.is_some()).unwrap();
        for case in 0..3 {
            let mut bad=maps.clone();let r=bad[0].jungle_camps[index].personal_buff.as_mut().unwrap();
            match case {0=>r.max_stacks=2,1=>r.lost_on_death=false,_=>r.duration_seconds=0}
            assert!(validate_moba_maps(&bad).is_err());
        }
        maps[0].jungle_camps[index].objective_buff=maps[0].jungle_camps[index].personal_buff.clone();
        assert!(validate_objective_buff_catalog(&maps,&content.manifest.buffs).is_err());
        let mut legacy=serde_json::to_value(content.manifest.moba_maps[0].jungle_camps.iter().find_map(|c|c.objective_buff.as_ref()).unwrap()).unwrap();
        legacy.as_object_mut().unwrap().remove("transfer_on_kill");
        assert!(!serde_json::from_value::<MobaObjectiveBuffEntry>(legacy).unwrap().transfer_on_kill);
        let mut unknown=content.manifest.moba_maps.clone();unknown[0].jungle_camps[index].personal_buff.as_mut().unwrap().buff_id="unknown_personal".into();
        assert!(validate_objective_buff_catalog(&unknown,&content.manifest.buffs).is_err());
    }

    #[test]
    fn minion_aura_policy_boundaries_and_legacy_defaults_are_validated() {
        let content=load_content(PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../scripts/lua_data")).unwrap();
        let maps=&content.manifest.moba_maps;let i=maps[0].jungle_camps.iter().position(|c|c.objective_buff.as_ref().is_some_and(|b|b.minion_aura.is_some())).unwrap();
        for case in 0..8 {
            let mut bad=maps.clone();let b=bad[0].jungle_camps[i].objective_buff.as_mut().unwrap();let id=b.buff_id.clone();
            let a=b.minion_aura.as_mut().unwrap();
            match case {0=>a.radius=0,1=>a.radius=3001,2=>a.attack_bonus=-1,3=>a.armor_bonus=1001,
                4=>{a.attack_bonus=0;a.armor_bonus=0},5=>a.buff_id=id,6=>a.buff_id=String::new(),_=>{
                    let personal=b.clone();bad[0].jungle_camps[i].objective_buff=None;bad[0].jungle_camps[i].personal_buff=Some(personal);}}
            assert!(validate_moba_maps(&bad).is_err(),"case {case}");
        }
        let mut legacy=serde_json::to_value(maps[0].jungle_camps[i].objective_buff.as_ref().unwrap()).unwrap();
        legacy.as_object_mut().unwrap().remove("minion_aura");
        assert!(serde_json::from_value::<MobaObjectiveBuffEntry>(legacy).unwrap().minion_aura.is_none());
    }
    #[test]
    fn minion_aura_catalog_identity_consistency_and_content_hash_cover_policy() {
        let root=PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../scripts/lua_data");
        let content=load_content(root).unwrap();let maps=&content.manifest.moba_maps;
        let i=maps[0].jungle_camps.iter().position(|c|c.objective_buff.as_ref().is_some_and(|b|b.minion_aura.is_some())).unwrap();
        for id in ["missing_aura","objective_guard"] {
            let mut bad=maps.clone();bad[0].jungle_camps[i].objective_buff.as_mut().unwrap().minion_aura.as_mut().unwrap().buff_id=id.into();
            assert!(validate_objective_buff_catalog(&bad,&content.manifest.buffs).is_err());
        }
        let mut bad=maps.clone();let mut reward=bad[0].jungle_camps[i].objective_buff.clone().unwrap();
        reward.buff_id="objective_legacy".into();reward.minion_aura.as_mut().unwrap().radius+=1;
        for camp in &mut bad[0].jungle_camps {camp.additional_objective_buffs.clear();}
        bad[0].jungle_camps[i].additional_objective_buffs.push(reward);
        assert!(validate_objective_buff_catalog(&bad,&content.manifest.buffs).is_err());
        let original=serde_json::to_vec(&content.manifest.moba_maps).unwrap();let mut changed=maps.clone();
        changed[0].jungle_camps[i].objective_buff.as_mut().unwrap().minion_aura.as_mut().unwrap().radius+=1;
        assert_ne!(original,serde_json::to_vec(&changed).unwrap(),"canonical serialized content includes aura policy");
    }
    #[test]
    fn permanent_and_multiple_objective_policies_are_bounded_and_legacy_compatible() {
        let content=load_content(PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../scripts/lua_data")).unwrap();
        let maps=&content.manifest.moba_maps;let i=maps[0].jungle_camps.iter().position(|c|!c.additional_objective_buffs.is_empty()).unwrap();
        let r=maps[0].jungle_camps[i].additional_objective_buffs[0].clone();
        assert_eq!(r.duration_seconds,0);assert!(!r.lost_on_death);assert!(!r.transfer_on_kill);
        for case in 0..5 {
            let mut bad=maps.clone();let c=&mut bad[0].jungle_camps[i];
            match case {0=>c.additional_objective_buffs[0].lost_on_death=true,
                1=>c.additional_objective_buffs[0].transfer_on_kill=true,
                2=>c.additional_objective_buffs=vec![r.clone();5],
                3=>c.additional_objective_buffs[0].duration_seconds=-1,
                _=>c.personal_buff=Some(r.clone())}
            assert!(validate_moba_maps(&bad).is_err());
        }
        let mut duplicate=maps.clone();duplicate[0].jungle_camps[i].additional_objective_buffs.push(r.clone());
        assert!(validate_objective_buff_catalog(&duplicate,&content.manifest.buffs).is_err());
        let mut legacy=serde_json::to_value(&maps[0].jungle_camps[i]).unwrap();legacy.as_object_mut().unwrap().remove("additional_objective_buffs");
        assert!(serde_json::from_value::<MobaJungleEntry>(legacy).unwrap().additional_objective_buffs.is_empty());
        let mut over=maps.clone();over[0].jungle_camps.clear();let mut catalog=content.manifest.buffs.clone();
        for group in 0..9 {
            let mut camp=maps[0].jungle_camps[i].clone();camp.objective_buff=None;camp.personal_buff=None;camp.additional_objective_buffs.clear();
            for slot in 0..4 {
                let mut reward=r.clone();reward.buff_id=format!("budget_{group}_{slot}");
                let mut entry=catalog[0].clone();entry.id=reward.buff_id.clone();catalog.push(entry);camp.additional_objective_buffs.push(reward);
            }
            over[0].jungle_camps.push(camp);
        }
        assert!(validate_objective_buff_catalog(&over,&catalog).unwrap_err().contains("32 buff policies"));
    }
    #[test]
    fn nobu_map_takes_every_position_from_the_generated_template() {
        // E187 (nobu-map-comparison.md §3.1 point 3, §5): the nobu map's lanes, towers, soldier camps,
        // general towers, fort, fountain, hero spawns, terrain, bounds and shops are nobu_map.lua's,
        // and its structure / wave values are the standard map's.
        use super::*;
        let root=PathBuf::from(env!("CARGO_MANIFEST_DIR")).parent().unwrap().join("scripts/lua_data");
        let content=load_content(root).unwrap();
        let source=&content.manifest_value["nobu_map"];
        let maps=&content.manifest.moba_maps;
        let nobu=maps.iter().find(|m|m.id=="nobu").expect("nobu map");
        let standard=maps.iter().find(|m|m.id=="three_lane_training").unwrap();
        let xy=|v:&serde_json::Value|[v[0].as_i64().unwrap() as i32,v[1].as_i64().unwrap() as i32];
        let lane_id=|id:&str|if id=="bot" {"bottom".to_string()} else {id.to_string()};
        for (team,name) in [(MobaTeamEntry::Goodguys,"goodguys"),(MobaTeamEntry::Badguys,"badguys")] {
            let t=&source["teams"][name];
            for lane in ["top","mid","bot"] {
                let want:Vec<_>=t["lanes"][lane]["waypoints"].as_array().unwrap().iter().map(xy).collect();
                let got=nobu.lanes.iter().find(|l|l.team==Some(team) && l.id==lane_id(lane)).unwrap();
                assert_eq!(got.waypoints,want,"{name} {lane}");
            }
            let mut want:Vec<_>=t["towers"].as_array().unwrap().iter()
                .map(|r|(lane_id(r["lane"].as_str().unwrap()),r["tier"].as_u64().unwrap() as u8,xy(&r["position"]))).collect();
            let mut got:Vec<_>=nobu.towers.iter().filter(|r|r.team==team).map(|r|(r.lane.clone(),r.tier,r.position)).collect();
            want.sort();got.sort();assert_eq!(got,want);assert_eq!(got.len(),16,"16 towers per side");
            let mut want:Vec<_>=t["barracks"].as_array().unwrap().iter().map(|r|(lane_id(r["lane"].as_str().unwrap()),xy(&r["position"]))).collect();
            let mut got:Vec<_>=nobu.barracks.iter().filter(|r|r.team==team).map(|r|(r.lane.clone(),r.position)).collect();
            want.sort();got.sort();assert_eq!(got,want);assert_eq!(got.len(),6,"two soldier camps per lane");
            let want:Vec<_>=t["general_towers"].as_array().unwrap().iter().map(|r|xy(&r["position"])).collect();
            let got:Vec<_>=nobu.general_towers.iter().filter(|r|r.team==team).map(|r|r.position).collect();
            assert_eq!(got,want);assert_eq!(got.len(),5);
            let point=|list:&[MobaTeamPointEntry]|list.iter().filter(|p|p.team==team).map(|p|p.position).collect::<Vec<_>>();
            assert_eq!(point(&nobu.bases),vec![xy(&t["fort"]["position"])]);
            assert_eq!(point(&nobu.fountains),vec![xy(&t["fountain"]["position"])]);
            assert_eq!(point(&nobu.hero_spawns),t["spawns"].as_array().unwrap().iter().map(|r|xy(&r["position"])).collect::<Vec<_>>());
            // The home shop is the fountain.
            assert!(nobu.shops.iter().any(|s|s.kind==MobaShopKindEntry::Home && s.team==Some(team) && s.position==xy(&t["fountain"]["position"])));
        }
        // The gridnav walls first, unchanged; then the cliffs, which block movement only.
        let rects=|key:&str|source[key].as_array().unwrap().iter().map(|r|(xy(&r["min"]),xy(&r["max"]))).collect::<Vec<_>>();
        let (terrain,cliffs)=(rects("terrain"),rects("cliffs"));
        let (walls,edges)=nobu.terrain.split_at(terrain.len());
        assert_eq!(walls.iter().map(|r|(r.min,r.max)).collect::<Vec<_>>(),terrain);
        assert_eq!(edges.iter().map(|r|(r.min,r.max)).collect::<Vec<_>>(),cliffs);
        assert!(walls.iter().all(|r|!r.passes_vision) && edges.iter().all(|r|r.passes_vision));
        assert_eq!(terrain.len(),305);assert!(cliffs.len()>300);
        assert!(maps.iter().filter(|m|m.id!="nobu").all(|m|m.terrain.iter().all(|r|!r.passes_vision)));
        let bounds=|key:&str|MobaBoundsEntry {min:xy(&source[key]["min"]),max:xy(&source[key]["max"])};
        assert_eq!((nobu.bounds,nobu.world_bounds,nobu.minimap_bounds),(Some(bounds("bounds")),Some(bounds("world_bounds")),Some(bounds("minimap_bounds"))));
        // Shops inside the bounds only (3 of the 6 ent_dota_shop lie outside), plus the two fountains.
        let inside:Vec<_>=source["shops"].as_array().unwrap().iter().filter(|s|s["outside_bounds"].as_bool()!=Some(true)).map(|s|xy(&s["position"])).collect();
        assert_eq!(inside.len(),3);
        assert_eq!(nobu.shops.iter().filter(|s|s.team.is_none()).map(|s|s.position).collect::<Vec<_>>(),inside);
        assert_eq!(nobu.shop_radius,1040);
        // Every authored hero spawn of every map can buy where it stands, with 50 to spare.
        for map in maps.iter() {for spawn in &map.hero_spawns {
            let near=map.shops.iter().filter(|s|matches!(s.kind,MobaShopKindEntry::Home) && s.team==Some(spawn.team))
                .map(|s|(i64::from(s.position[0]-spawn.position[0]).pow(2)+i64::from(s.position[1]-spawn.position[1]).pow(2)) as f64)
                .fold(f64::MAX,f64::min).sqrt();
            assert!(near+50.0<=f64::from(map.shop_radius),"{}: spawn {:?} is {near} from its home shop",map.id,spawn.position);
        }}
        // Bosses at their vmap positions with the standard map's values.
        for boss in source["bosses"].as_array().unwrap() {
            assert!(nobu.jungle_camps.iter().any(|c|c.position==xy(&boss["position"]) && c.tags==vec!["boss".to_string()]));
        }
        // Camps (§5.4): the two bosses and the 24 original camps. Every body stands at its vmap point
        // with the KV of its neutral type (nobu_neutrals.lua) and respawns by itself after 120 s.
        assert_eq!(nobu.jungle_camps.len(),26);
        let neutrals=&content.manifest_value["nobu_neutrals"];
        let int=|v:&serde_json::Value|v.as_i64().unwrap();
        let mean=|row:&serde_json::Value|{let sum=int(&row["damage_min"])+int(&row["damage_max"]);let half=sum/2;
            if sum%2==1 && half%2==1 {half+1} else {half}};
        let add=|a:[i32;2],b:[i32;2]|[a[0]+b[0],a[1]+b[1]];
        let mut sides=[0,0,0];let mut bodies_total=0;
        for source_camp in source["neutral_camps"].as_array().unwrap() {
            let id=source_camp["id"].as_str().unwrap();
            let camp=nobu.jungle_camps.iter().find(|c|c.id==id).unwrap_or_else(||panic!("camp {id}"));
            let center=xy(&source_camp["center"]);
            assert_eq!(camp.position,center,"{id}");
            assert!(camp.unit_respawn && camp.respawn_seconds==120 && camp.leash_radius==1000 && camp.tags.is_empty(),"{id}");
            sides[camp.side.map_or(2,|side|side.side() as usize)]+=1;
            let mut bodies=vec![(camp.unit.clone().unwrap(),add(center,camp.leader_offset.unwrap()),
                [i64::from(camp.hp),i64::from(camp.damage),i64::from(camp.gold),i64::from(camp.xp),i64::from(camp.move_speed),
                 i64::from(camp.attack_range),i64::from(camp.attack_interval_ms.unwrap()),i64::from(camp.armor),i64::from(camp.magic_resistance)])];
            for m in &camp.members {
                bodies.push((m.id.clone(),add(center,m.offset),[i64::from(m.hp),i64::from(m.damage),i64::from(m.gold),i64::from(m.xp),
                    i64::from(m.move_speed.unwrap()),i64::from(m.attack_range.unwrap()),i64::from(m.attack_interval_ms.unwrap()),
                    i64::from(m.armor.unwrap()),i64::from(m.magic_resistance.unwrap())]));
            }
            let mut want:Vec<_>=source_camp["units"].as_array().unwrap().iter().map(|u| {
                let row=&neutrals[u["unit"].as_str().unwrap()];
                (row["id"].as_str().unwrap().to_string(),xy(&u["position"]),[int(&row["hp"]),mean(row),int(&row["gold"]),int(&row["xp"]),
                    int(&row["move_speed"]),int(&row["attack_range"]),int(&row["attack_rate_ms"]),int(&row["armor"]),int(&row["magic_resistance"])])
            }).collect();
            bodies.sort();want.sort();assert_eq!(bodies,want,"{id}");
            bodies_total+=bodies.len();
            // The leader is the camp's strongest body.
            assert!(camp.members.iter().all(|m|m.hp<=camp.hp),"{id}");
        }
        assert_eq!((sides,bodies_total),([11,11,2],68),"eleven camps a side, the two corner camps shared; 68 units");
        // Trees (§5.5): every tree of the template at its point with its model kind and variant.
        let trees:Vec<_>=source["trees"].as_array().unwrap().iter().map(|t|MobaTreeEntry {position:xy(t),
            kind:t[2].as_str().unwrap().into(),variant:t[3].as_u64().unwrap() as u8}).collect();
        assert_eq!((trees.len(),nobu.tree_radius),(1564,64));
        assert_eq!(nobu.trees,trees);
        // The ground levels are the template's.
        let ground=nobu.ground_levels.as_ref().unwrap();
        let mut want=source["ground_levels"].clone();want.as_object_mut().unwrap().remove("source");
        assert_eq!(serde_json::to_value(ground).unwrap(),want);
        assert_eq!((ground.rows.len(),ground.rows[0].len(),ground.tile),(71,71,256));
        // The standard map's original values; the intermediate soldier camp level is x1.3.
        assert_eq!(nobu.structure_stats,standard.structure_stats);
        assert_eq!((nobu.tower_hp,nobu.base_hp,nobu.first_wave_seconds,nobu.wave_interval_seconds,nobu.minion_time_growth,nobu.hero_xp_scale),
            (standard.tower_hp,standard.base_hp,standard.first_wave_seconds,standard.wave_interval_seconds,standard.minion_time_growth,None));
        let s=serde_json::to_value(nobu.base_structures.as_ref().unwrap()).unwrap();
        let mut expected=serde_json::to_value(standard.base_structures.as_ref().unwrap()).unwrap();
        expected["general_guard_radius"]=serde_json::json!(500);
        assert_eq!(s,expected);
        for (n,m) in nobu.minion_wave.iter().zip(&standard.minion_wave) {
            let mut want=serde_json::to_value(m).unwrap();want["first_barracks_percent"]=serde_json::json!(130);
            assert_eq!(serde_json::to_value(n).unwrap(),want);
        }
        // Every other map keeps its compiled JSON: none of the new fields is serialized.
        for map in maps.iter().filter(|m|m.id!="nobu") {
            let value=serde_json::to_value(map).unwrap();
            for key in ["bounds","world_bounds","minimap_bounds","towers","barracks","general_towers","bases","fountains","hero_spawns","shops","shop_radius","lane_clearance","trees","tree_radius","ground_levels"] {
                assert!(value.get(key).is_none(),"{} {key}",map.id);
            }
            // E187 §5.4: no camp or member serializes the new camp fields.
            for camp in value["jungle_camps"].as_array().unwrap() {
                for key in ["unit","leader_offset","unit_respawn","side"] {assert!(camp.get(key).is_none(),"{} {key}",map.id);}
                for member in camp["members"].as_array().unwrap() {
                    for key in ["move_speed","attack_range","attack_interval_ms","armor","magic_resistance"] {
                        assert!(member.get(key).is_none(),"{} member {key}",map.id);
                    }
                }
            }
            assert!(value["lanes"].as_array().unwrap().iter().all(|lane|lane.get("team").is_none()));
            assert!(value["minion_wave"].as_array().unwrap().iter().all(|m|m.get("first_barracks_percent").is_none()));
            assert!(value["base_structures"].get("general_guard_radius").is_none());
        }
    }
    #[test]
    fn camp_units_member_stats_unit_respawn_and_trees_are_validated() {
        // E187 §5.4 / §5.5: the optional camp fields and the trees are bounded and consistent.
        use super::*;
        let root=PathBuf::from(env!("CARGO_MANIFEST_DIR")).parent().unwrap().join("scripts/lua_data");
        let nobu=load_content(root).unwrap().manifest.moba_maps.into_iter().find(|m|m.id=="nobu").unwrap();
        validate_moba_maps(&[nobu.clone()]).unwrap();
        let camp=nobu.jungle_camps.iter().position(|c|c.unit_respawn && c.members.len()>=2).unwrap();
        for case in 0..17 {
            let mut bad=nobu.clone();let c=&mut bad.jungle_camps[camp];
            match case {
                // Leader template and offset: a bad id, the center, beyond the leash, on a member.
                0=>c.unit=Some("BAD".into()),
                1=>c.leader_offset=Some([0,0]),
                2=>c.leader_offset=Some([990,0]),
                3=>c.leader_offset=Some(c.members[0].offset),
                // Member stats out of range.
                4=>c.members[0].move_speed=Some(0),
                5=>c.members[0].attack_range=Some(c.leash_radius),
                6=>c.members[0].attack_interval_ms=Some(99),
                7=>c.members[0].armor=Some(-1),
                8=>c.members[0].magic_resistance=Some(101),
                // A body respawning by itself is no timed boss, has no growth and no split children.
                9=>c.first_spawn_seconds=10,
                10=>c.respawn_growth=Some(MobaCampGrowthEntry {hp:1,damage:0}),
                11=>{let m=c.members[0].clone();c.members[0].death_children=vec![MobaJungleMemberEntry {offset:[5,5],..m}];},
                // Trees: no radius, too many, a bad kind, a bad variant, one on a lane point.
                12=>bad.tree_radius=0,
                13=>{let t=bad.trees[0].clone();bad.trees=vec![t;4097];},
                14=>bad.trees[0].kind="Bad Kind".into(),
                15=>bad.trees[0].variant=16,
                _=>{let [x,y]=bad.lanes[1].waypoints[1];bad.trees[0].position=[x,y];},
            }
            assert!(validate_moba_maps(&[bad]).is_err(),"case {case}");
        }
        // A tree on a camp body is caught like terrain.
        let mut walled=nobu.clone();let home=camp_home_positions(&walled.jungle_camps[camp])[1];walled.trees[0].position=home;
        assert!(validate_moba_maps(&[walled]).unwrap_err().contains("blocks"));
        // A radius without trees, and unknown fields, are rejected.
        let mut bare=nobu.clone();bare.trees.clear();assert!(validate_moba_maps(&[bare]).is_err());
        assert!(serde_json::from_value::<MobaTreeEntry>(serde_json::json!({"position":[0,0],"kind":"pine","radius":3})).is_err());
        assert!(serde_json::from_value::<MobaJungleMemberEntry>(serde_json::json!(
            {"id":"a","offset":[1,0],"hp":1,"damage":1,"gold":0,"xp":0,"level":1})).is_err());
    }
    #[test]
    fn per_team_lanes_explicit_structures_team_points_shops_and_bounds_are_validated() {
        // E187 §5.1-5.3, 5.8, 5.9: the optional explicit layout is bounded and consistent.
        use super::*;
        let root=PathBuf::from(env!("CARGO_MANIFEST_DIR")).parent().unwrap().join("scripts/lua_data");
        let nobu=load_content(root).unwrap().manifest.moba_maps.into_iter().find(|m|m.id=="nobu").unwrap();
        validate_moba_maps(&[nobu.clone()]).unwrap();
        // The two sides' routes of a lane may have different point counts.
        let mut longer=nobu.clone();
        let (a,b)=(longer.lanes[0].waypoints[0],longer.lanes[0].waypoints[1]);
        longer.lanes[0].waypoints.insert(1,[(a[0]+b[0])/2,(a[1]+b[1])/2]);
        validate_moba_maps(&[longer]).unwrap();
        for case in 0..33 {
            let mut bad=nobu.clone();
            match case {
                // Lanes: a duplicate (team, lane), an id the other team lacks, a lane without a team.
                0=>bad.lanes[1].id=bad.lanes[0].id.clone(),
                1=>bad.lanes[0].id="river".into(),
                2=>bad.lanes[0].team=None,
                3=>{bad.lanes.pop();},
                // Towers: three in a tier, a missing tier, a tier 0, an unknown lane, with tower_layers,
                // a lane without towers.
                4=>{let t=bad.towers[0].clone();bad.towers.push(t);},
                5=>{bad.towers.retain(|t|!(t.team==MobaTeamEntry::Goodguys && t.lane=="top" && t.tier==2));},
                6=>bad.towers[0].tier=0,
                7=>bad.towers[0].lane="river".into(),
                8=>bad.tower_layers=Some(vec![2200,1600,1000]),
                9=>{bad.towers.retain(|t|!(t.team==MobaTeamEntry::Badguys && t.lane=="mid"));},
                // Soldier camps and general towers: one without the other, a lane without camps,
                // five in a lane, no base structure rules, a side without general towers.
                10=>bad.general_towers.clear(),
                11=>bad.barracks.clear(),
                12=>{bad.barracks.retain(|b|!(b.team==MobaTeamEntry::Goodguys && b.lane=="mid"));},
                13=>{let b=bad.barracks[0].clone();bad.barracks.extend(std::iter::repeat_n(b,3));},
                14=>bad.base_structures=None,
                15=>{bad.general_towers.retain(|g|g.team!=MobaTeamEntry::Badguys);},
                // Team points: two bases of a side, a side without a fountain, too many spawns.
                16=>{let b=bad.bases[0];bad.bases.push(b);},
                17=>{bad.fountains.retain(|f|f.team!=MobaTeamEntry::Goodguys);},
                18=>{let s=bad.hero_spawns[0];bad.hero_spawns.extend(std::iter::repeat_n(s,10));},
                // Shops: no radius, a radius without shops, too far a radius.
                19=>bad.shop_radius=0,
                20=>bad.shops.clear(),
                21=>bad.shop_radius=5001,
                // Bounds: degenerate, a lane outside it, a shop outside it, out of range.
                22=>{let min=bad.bounds.unwrap().min[0];bad.bounds.as_mut().unwrap().max[0]=min;},
                23=>bad.bounds.as_mut().unwrap().max=[0,0],
                24=>bad.shops[0].position=[100_000,0],
                25=>bad.minimap_bounds.as_mut().unwrap().min[1]=200_000,
                // Reinforcement and base guard bounds; terrain capacity and lane clearance.
                26=>bad.minion_wave[0].first_barracks_percent=0,
                27=>bad.base_structures.as_mut().unwrap().general_guard_radius=5001,
                28=>{let r=bad.terrain[0].clone();bad.terrain=(0..=MAX_TERRAIN_RECTS).map(|i|MobaTerrainEntry {id:format!("wall_{i}"),..r.clone()}).collect();},
                // Ground levels: a short row, a character that is no digit, no tile size.
                29=>{bad.ground_levels.as_mut().unwrap().rows[3].pop();},
                30=>bad.ground_levels.as_mut().unwrap().rows[3].replace_range(0..1,"x"),
                31=>bad.ground_levels.as_mut().unwrap().tile=0,
                _=>bad.lane_clearance=Some(10),
            }
            assert!(validate_moba_maps(&[bad]).is_err(),"case {case}");
        }
        // A wall across a lane point is still caught at the map's clearance.
        let mut walled=nobu.clone();let [x,y]=walled.lanes[1].waypoints[1];
        walled.terrain.push(MobaTerrainEntry {id:"probe".into(),min:[x-10,y-10],max:[x+10,y+10],passes_vision:false});
        assert!(validate_moba_maps(&[walled]).unwrap_err().contains("blocks"));
        // Unknown fields and values are rejected.
        assert!(serde_json::from_value::<MobaTowerEntry>(serde_json::json!({"team":"goodguys","lane":"top","tier":1,"position":[0,0],"unit":"x"})).is_err());
        assert!(serde_json::from_value::<MobaLaneEntry>(serde_json::json!({"id":"top","team":"neutral","waypoints":[[0,0],[1,1]]})).is_err());
        assert!(serde_json::from_value::<MobaShopEntry>(serde_json::json!({"kind":"market","position":[0,0]})).is_err());
    }
}
