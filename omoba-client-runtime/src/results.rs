//! 伺服器已經算好、隨封包送到的結果：血量、道具與技能冷卻、普攻動作。收到就畫，不等模擬演到那一格
//! （使用者 2026-12-30：「扣血、傷害數字跟移動不一樣，應該要下一個封包來就可以顯示了」「冷卻應該要即時才對」）。
//! 普攻動作要連續，所以和走路同一個時間軸（`ahead`），刀才不會比傷害數字慢。
//! 只改送給前端的畫面資料，不碰模擬。
use std::collections::HashMap;

use omoba_core::game_proto::TeamTickFrame;
use omoba_core::lockstep_timing::LOCKSTEP_TPS_U64;
use omoba_core::runtime::attack_visual_state::{self, AttackVisualState};
use omoba_core::runtime::native::economy_projection::OwnerEconomyState;
use omoba_core::runtime::presentation_cue::{stable_content_fact_id, AbilityPresentationCue};
use omoba_core::runtime::{comp::Hero, FactKind, FilteredRenderSnapshot, DISCLOSED_HERO_COMPONENT_SCHEMA_ID, DISCLOSED_PROPERTY_COMPONENT_SCHEMA_ID};
use omoba_sim::Fixed64;

#[derive(Default)]
pub struct Results {
    latest: u64,
    /// 每個單位最後收到的生命與最大生命。
    vitals: HashMap<u64, (u64, [i64; 2])>,
    attacks: HashMap<u64, Vec<(u64, AttackVisualState)>>,
    economy: Vec<(u64, OwnerEconomyState)>,
    /// 放出的技能：哪一格、誰、哪一招、幾級。
    casts: Vec<(u64, u64, u64, u32)>,
}

impl Results {
    pub fn arrived(&mut self, frame: &TeamTickFrame) {
        let tick = frame.server_tick;
        self.latest = tick;
        for event in frame.step.iter().flat_map(|step| &step.public_events) {
            let raw = event.sanitized_payload.as_slice();
            let unit = event.subject.as_ref().map(|id| id.value);
            match (event.event_kind, unit) {
                (kind, Some(unit)) if kind == FactKind::CommittedVitals as u32 && raw.len() == 16 => {
                    let number = |at: usize| i64::from_le_bytes(raw[at..at + 8].try_into().expect("eight bytes"));
                    self.vitals.insert(unit, (tick, [number(0), number(8)]));
                }
                (kind, Some(unit)) if kind == FactKind::AttackVisual as u32 => {
                    if let Some(state) = AttackVisualState::decode(raw) { self.attacks.entry(unit).or_default().push((tick, state)); }
                }
                (kind, None) if kind == FactKind::OwnerEconomy as u32 => self.economy.extend(OwnerEconomyState::decode(raw).map(|state| (tick, state))),
                (kind, Some(_)) if kind == FactKind::Ability as u32 => {
                    if let Some((_, cast)) = AbilityPresentationCue::from_public_event(tick, event, |_| Some(1)) {
                        self.casts.push((tick, cast.caster_id, cast.ability_id, cast.rank));
                    }
                }
                _ => {}
            }
        }
        // 有些命中（飛行物、看不到出手的人）改帶結算後的整份屬性，和模擬讀的是同一段。
        for effect in frame.step.iter().flat_map(|step| &step.external_effects) {
            let (Some(unit), Some(at)) = (effect.visible_target.as_ref(), effect.sanitized_payload.len().checked_sub(44)) else { continue };
            let Some(property) = effect.sanitized_payload[at..].strip_prefix(b"PROP") else { continue };
            let number = |at: usize| i64::from_be_bytes(property[at..at + 8].try_into().expect("eight bytes"));
            self.vitals.insert(unit.value, (tick, [number(0), number(8)]));
        }
    }

    /// `tick`：模擬演到哪一格；`lead`：走路的畫面比它快幾格。
    pub fn show(&mut self, tick: u64, lead: f64, snapshot: &mut FilteredRenderSnapshot, cooldown: impl Fn(u64, Fixed64) -> Option<Fixed64>) {
        self.vitals.retain(|_, row| row.0 > tick);
        self.attacks.retain(|_, rows| { rows.retain(|row| row.0 > tick); !rows.is_empty() });
        self.economy.retain(|row| row.0 > tick);
        self.casts.retain(|row| row.0 > tick);
        let now = (tick as f64 + lead).min(self.latest.max(tick) as f64);
        let passed = |since: u64| ((now - since as f64) * 1024.0 / LOCKSTEP_TPS_U64 as f64) as i64;
        for entity in &mut snapshot.entities {
            if let (Some((_, vitals)), Some(property)) = (self.vitals.get(&entity.replica_id), entity.components.get_mut(&DISCLOSED_PROPERTY_COMPONENT_SCHEMA_ID)) {
                if property.len() == 40 {
                    for (at, value) in vitals.iter().enumerate() { property[8 * at..8 * at + 8].copy_from_slice(&value.to_be_bytes()); }
                }
            }
            if let Some(attack) = entity.components.get_mut(&attack_visual_state::SCHEMA_ID) {
                let told = self.attacks.get(&entity.replica_id).and_then(|rows| rows.iter().rev().find(|row| row.0 as f64 <= now));
                if let Some(bytes) = told.and_then(|(_, state)| state.encode()) { *attack = bytes; }
                AttackVisualState::advance_encoded(attack, passed(told.map_or(tick, |row| row.0)));
            }
            if !self.casts.iter().any(|row| row.1 == entity.replica_id) { continue; }
            let Some(bytes) = entity.components.get_mut(&DISCLOSED_HERO_COMPONENT_SCHEMA_ID) else { continue };
            let Ok(mut hero) = serde_json::from_slice::<Hero>(bytes) else { continue };
            let mut changed = false;
            for (_, unit, fact, rank) in self.casts.iter().filter(|row| row.1 == entity.replica_id) {
                let Some(ability) = hero.abilities.iter().find(|name| stable_content_fact_id(name) == *fact).cloned() else { continue };
                if hero.is_on_cooldown(&ability) { continue; }
                let base = omoba_template_ids::ability_by_name(&ability).and_then(omoba_template_ids::active_ability_const)
                    .and_then(|ability| ability.levels.get((*rank as usize).checked_sub(1)?)).map(|level| Fixed64::from_raw(level.cooldown.raw()));
                // 模擬演到那一格之前都停在滿的，之後才開始倒數，不會跳回去。
                let Some(total) = base.and_then(|base| cooldown(*unit, base)) else { continue };
                hero.start_cooldown(&ability, total);
                hero.consume_charge(&ability);
                changed = true;
            }
            if changed { if let Ok(new) = serde_json::to_vec(&hero) { *bytes = new; } }
        }
        for event in snapshot.public_events.iter_mut().filter(|event| event.event_kind == FactKind::OwnerEconomy as u32) {
            let Some(mut state) = OwnerEconomyState::decode(&event.sanitized_payload) else { continue };
            let before = state.economy.cooldown_bits;
            for (_, told) in self.economy.iter().filter(|(_, told)| told.player_id == state.player_id) {
                for slot in 0..before.len() {
                    if state.economy.item_ids[slot] != told.economy.item_ids[slot] { continue; }
                    let left = |bits| f32::from_bits(bits);
                    if left(told.economy.cooldown_bits[slot]) > left(state.economy.cooldown_bits[slot]) { state.economy.cooldown_bits[slot] = told.economy.cooldown_bits[slot]; }
                }
            }
            if state.economy.cooldown_bits != before { event.sanitized_payload = state.encode(); }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use omoba_core::game_proto::{ReplicaEntityId, SanitizedExternalEffect, Step, TeamPublicEvent};
    use omoba_core::runtime::FilteredRenderEntity;

    #[test]
    fn what_the_server_settled_shows_at_once_and_then_the_simulation_has_it() {
        let event = |kind: FactKind, payload: Vec<u8>| TeamPublicEvent { event_kind: kind as u32, subject: Some(ReplicaEntityId { value: 1 }), sanitized_payload: payload, stable_sub_index: 0 };
        let vitals = |hp: i64| [hp.to_le_bytes(), 100_i64.to_le_bytes()].concat();
        let swing = AttackVisualState { sequence: 5, phase: 1, paused: false, elapsed_raw: 0, duration_raw: 512, critical: false };
        let ability = "lumen_bolt";
        let mut results = Results::default();
        for (tick, events) in [
            (11, vec![event(FactKind::CommittedVitals, vitals(80)), event(FactKind::AttackVisual, swing.encode().unwrap())]),
            (12, vec![event(FactKind::CommittedVitals, vitals(60)), event(FactKind::Ability, AbilityPresentationCue::public_payload(stable_content_fact_id(ability), 1))]),
        ] {
            results.arrived(&TeamTickFrame { server_tick: tick, step: Some(Step { public_events: events, ..Default::default() }), ..Default::default() });
        }
        let mut hero = Hero::new("hero".into(), "hero".into(), "hero".into());
        hero.abilities = vec![ability.into()];
        let shared = std::cell::RefCell::new(results);
        let view = |tick, lead| {
            let property = [100_i64, 100, 7, 8, 9].iter().flat_map(|v| v.to_be_bytes()).collect();
            let mut view = FilteredRenderSnapshot { team_id: 1, replica_tick: tick, public_events: vec![], external_effects: vec![], memory_directives: vec![],
                entities: vec![FilteredRenderEntity { replica_id: 1, disclosure_epoch: 1, entity_kind: 1, components: [
                    (DISCLOSED_PROPERTY_COMPONENT_SCHEMA_ID, property), (attack_visual_state::SCHEMA_ID, AttackVisualState::default().encode().unwrap()),
                    (DISCLOSED_HERO_COMPONENT_SCHEMA_ID, serde_json::to_vec(&hero).unwrap())].into() }],
                remembered_presentations: Default::default(), hero_attributes: Default::default(), disclosed_summoners: Default::default(),
                authoritative_mode: None, combat_preferences: None };
            shared.borrow_mut().show(tick, lead, &mut view, |_, base| Some(Fixed64::from_raw(base.raw() / 2)));
            let parts = &view.entities[0].components;
            let hero: Hero = serde_json::from_slice(&parts[&DISCLOSED_HERO_COMPONENT_SCHEMA_ID]).unwrap();
            let property = &parts[&DISCLOSED_PROPERTY_COMPONENT_SCHEMA_ID];
            (i64::from_be_bytes(property[..8].try_into().unwrap()), property[16..].len(), AttackVisualState::decode(&parts[&attack_visual_state::SCHEMA_ID]).unwrap(), hero.get_cooldown(ability).raw())
        };
        let full = omoba_template_ids::active_ability_const(omoba_template_ids::ability_by_name(ability).unwrap()).unwrap().levels[0].cooldown.raw();
        let shown = view(9, 2.5);
        assert_eq!((shown.0, shown.1, shown.3), (60, 24, full / 2), "the newest health, and the reduced cooldown of the cast");
        assert_eq!((shown.2.sequence, shown.2.elapsed_raw), (5, 17), "the swing runs with the walking, not with the packets");
        assert_eq!(view(9, 1.0).2, AttackVisualState::default(), "not yet begun there");
        let own = view(12, 0.0);
        assert_eq!((own.0, own.2, own.3), (100, AttackVisualState::default(), 0), "from its own tick on it is the simulation's");
        let hit = [5_i64.to_le_bytes().to_vec(), b"PROP".to_vec(), [40_i64, 100, 7, 8, 9].iter().flat_map(|v| v.to_be_bytes()).collect()].concat();
        let effect = SanitizedExternalEffect { effect_kind: FactKind::Projectile as u32, visible_target: Some(ReplicaEntityId { value: 1 }), sanitized_payload: hit, stable_sub_index: 0 };
        shared.borrow_mut().arrived(&TeamTickFrame { server_tick: 14, step: Some(Step { external_effects: vec![effect], ..Default::default() }), ..Default::default() });
        assert_eq!(view(13, 0.0).0, 40, "a hit that tells the whole property");
    }
}
