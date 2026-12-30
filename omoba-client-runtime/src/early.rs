//! 前搖開始、取消、放出的招式、傷害數字與其他一次性特效：封包一到就套進下一張畫面，不等輪到那一格；
//! 血量與冷卻也是（`results`）。
//! 只改送給前端的畫面資料，不碰模擬；輪到那一格時，已經播過的招式不再播一次。
use std::collections::BTreeMap;
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

use omoba_core::game_proto::{PresentationEffect, SanitizedExternalEffect, TeamPublicEvent, TeamTickFrame};
use omoba_core::runtime::presentation_cue::{presentation_effect_id, PresentationCue};
use omoba_sim::Fixed64;
use omoba_core::runtime::{buff_visual_state, team_link::cast_news::CastNews, FactKind, FilteredRenderSnapshot};

/// 提早播的招式事件編號從這裡起算，不和當格自己的事件撞號。
const EARLY_INDEX: u32 = 0x4000_0000;

/// 播一次就沒了的事件：收到就播。
const ONCE: [FactKind; 6] = [FactKind::Ability, FactKind::Cue, FactKind::ProjectileImpact, FactKind::AttackAvoided, FactKind::CriticalHit, FactKind::DamageTypes];

const TICK: Duration = Duration::from_micros(1_000_000 / omoba_core::lockstep_timing::LOCKSTEP_TPS_U64);

/// 量測用（`OM_EARLY_LOG=1`）。
fn log_on() -> bool {
    static ON: std::sync::OnceLock<bool> = std::sync::OnceLock::new();
    *ON.get_or_init(|| std::env::var_os("OM_EARLY_LOG").is_some())
}

#[derive(Default)]
struct Rows {
    news: CastNews,
    waiting: Vec<(u64, TeamPublicEvent)>,
    /// 已經提早播過的招式：在哪一格、哪一種、第幾個。
    shown: Vec<(u64, u32, u32)>,
    count: u32,
    /// 收到、還沒播的傷害數字，與收到的時刻。
    hits: Vec<(u64, SanitizedExternalEffect)>,
    /// 量測用：提早播的傷害在哪一格、什麼時候播的。
    hit_at: Vec<(u64, Instant)>,
    results: crate::results::Results,
    ahead: crate::ahead::Ahead,
    /// 每個正在前搖的單位：伺服器那邊走完時，消息傳到這裡的時刻。
    winding: BTreeMap<u64, Instant>,
    /// 上一張畫面裡的單位與它的揭露編號：被打死的單位當格就不在了，那一下的數字還要送。
    seen: Vec<(u64, u64)>,
}

#[derive(Clone, Default)]
pub struct Early(Arc<Mutex<Rows>>);

impl Early {
    /// `behind`：模擬比最快的封包晚幾格（`Playout::behind`）。
    pub fn arrived(&self, frame: &TeamTickFrame, behind: f64) {
        let mut rows = self.0.lock().expect("early rows");
        rows.ahead.arrived(frame, behind);
        rows.results.arrived(frame);
        let mut news: Vec<_> = rows.news.see(frame).shown.into_iter().filter(|event| event.event_kind == FactKind::OwnerBuffVisual as u32)
            .map(|event| (frame.server_tick, event.clone())).collect();
        if let Some(step) = &frame.step {
            news.extend(step.public_events.iter().filter(|event| ONCE.iter().any(|kind| event.event_kind == *kind as u32))
                .map(|event| (frame.server_tick, event.clone())));
            rows.hits.extend(step.external_effects.iter().filter(|effect| effect.effect_kind == FactKind::DirectCombat as u32)
                .map(|effect| (frame.server_tick, effect.clone())));
        }
        let now = Instant::now();
        if log_on() {
            let cues: Vec<_> = frame.step.iter().flat_map(|step| &step.public_events)
                .filter(|event| [FactKind::Ability, FactKind::Cue].iter().any(|kind| event.event_kind == *kind as u32))
                .map(|event| (event.event_kind, event.subject.as_ref().map(|id| id.value))).collect();
            if !news.is_empty() || !cues.is_empty() {
                eprintln!("EARLY arrived {} news {:?} cues {cues:?}", frame.server_tick, news.iter().map(|(_, event)| (event.event_kind, event.subject.as_ref().map(|id| id.value))).collect::<Vec<_>>());
            }
        }
        for (tick, event) in news.iter().filter(|(_, event)| [FactKind::OwnerBuffVisual, FactKind::Ability].iter().any(|kind| event.event_kind == *kind as u32)) {
            let Some(unit) = event.subject.as_ref().map(|id| id.value) else { continue };
            match rows.news.ends(unit) {
                Some(ends) => rows.winding.insert(unit, now + TICK * ends.saturating_sub(*tick) as u32),
                None => rows.winding.remove(&unit),
            };
        }
        rows.winding.retain(|_, ends| *ends > now);
        rows.waiting.extend(news);
    }

    pub fn windup_ends(&self, unit: u64) -> Option<Instant> {
        self.0.lock().expect("early rows").winding.get(&unit).copied()
    }

    /// `tick`：這張畫面演到哪一格。`cooldown`：這個單位的技能冷卻照身上的狀態縮減後是多少。
    pub fn show(&self, tick: u64, ping: Option<Duration>, snapshot: &mut FilteredRenderSnapshot, cooldown: impl Fn(u64, Fixed64) -> Option<Fixed64>) {
        let mut rows = self.0.lock().expect("early rows");
        let lead = rows.ahead.show(tick, crate::ahead::frames_kept(ping, TICK), snapshot);
        rows.results.show(tick, lead, snapshot, cooldown);
        rows.seen.clear();
        rows.seen.extend(snapshot.entities.iter().map(|row| (row.replica_id, row.disclosure_epoch)));
        if tick % 900 == 0 {
            let mut errors = std::mem::take(&mut rows.ahead.errors);
            let guesses = std::mem::take(&mut rows.ahead.guesses);
            errors.sort_by(f32::total_cmp);
            if let Some(most) = errors.last() {
                if log_on() { eprintln!("shown ahead: {} of {guesses} walking guesses off by more than 1 in 30 s, half within {:.1}, 95% within {:.1}, at most {most:.1}",
                    errors.len(), errors[errors.len() / 2], errors[errors.len() * 95 / 100]); }
            }
        }
        let Rows { waiting, shown, .. } = &mut *rows;
        snapshot.public_events.retain(|event| !shown.contains(&(tick, event.event_kind, event.stable_sub_index)));
        for (_, event) in waiting.iter().filter(|(at, event)| *at > tick && event.event_kind == FactKind::OwnerBuffVisual as u32) {
            let Some(id) = event.subject.as_ref().map(|id| id.value) else { continue };
            if let Some(unit) = snapshot.entities.iter_mut().find(|row| row.replica_id == id) {
                // 直到輪到那一格都維持這個狀態。
                unit.components.insert(buff_visual_state::SCHEMA_ID, event.sanitized_payload.clone());
            }
        }
    }

    /// 模擬演完 `tick` 之後要播的一次性特效：`own` 是這一格自己的，拿掉已經提早播過的，再加上剛收到的招式。
    pub fn effects(&self, tick: u64, own: &mut Vec<PresentationEffect>, live_epoch: impl Fn(u64) -> Option<u64>) {
        let mut rows = self.0.lock().expect("early rows");
        let Rows { waiting, shown, count, hits, hit_at, seen, .. } = &mut *rows;
        let epoch = |id| live_epoch(id).or_else(|| seen.iter().find(|row| row.0 == id).map(|row| row.1));
        let killed = |event: &TeamPublicEvent| event.event_kind == FactKind::DamageTypes as u32
            && event.subject.as_ref().is_some_and(|id| live_epoch(id.value).is_none());
        waiting.retain(|(at, event)| *at > tick || *at == tick && killed(event));
        hits.retain(|(at, _)| *at > tick);
        hit_at.retain(|(at, when)| {
            if *at <= tick { eprintln!("EARLY hit {} ms sooner", when.elapsed().as_millis()); }
            *at > tick
        });
        shown.retain(|(at, ..)| *at >= tick);
        let played: Vec<_> = shown.iter().filter(|row| row.0 == tick && row.1 != FactKind::OwnerBuffVisual as u32)
            .filter_map(|row| presentation_effect_id(tick, row.2)).collect();
        own.retain(|effect| !played.contains(&effect.effect_id));
        waiting.retain(|(at, event)| {
            if event.event_kind == FactKind::OwnerBuffVisual as u32 { return true; }
            let early = TeamPublicEvent { stable_sub_index: EARLY_INDEX + *count, ..event.clone() };
            // 還不認得這個單位：等輪到那一格再播。
            let Some((effect_id, cue)) = PresentationCue::from_public_event(tick, &early, &epoch) else { return true };
            if log_on() { eprintln!("EARLY cast of tick {at} shown at {tick}"); }
            *count = count.wrapping_add(1) % EARLY_INDEX;
            own.push(PresentationEffect { effect_id, safe_payload: cue.encode() });
            shown.push((*at, event.event_kind, event.stable_sub_index));
            false
        });
        hits.retain(|(at, hit)| {
            let early = SanitizedExternalEffect { stable_sub_index: EARLY_INDEX + *count, ..hit.clone() };
            let Some(effect) = crate::replica_host::damage_effect(tick, early, &live_epoch) else { return true };
            *count = count.wrapping_add(1) % EARLY_INDEX;
            own.push(effect);
            shown.push((*at, FactKind::DirectCombat as u32, hit.stable_sub_index));
            if log_on() { hit_at.push((*at, Instant::now())); }
            false
        });
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use omoba_core::game_proto::{ReplicaEntityId, Step};
    use omoba_core::runtime::FilteredRenderEntity;

    /// 封包第一格就打死人：單位那一格已經不在，致命那一下照樣播一次。
    #[test]
    fn the_killing_hit_plays_when_the_unit_is_already_gone() {
        use omoba_core::runtime::presentation_cue::DamageTypesPresentationCue;
        let hit = TeamPublicEvent { event_kind: FactKind::DamageTypes as u32, subject: Some(ReplicaEntityId { value: 7 }),
            sanitized_payload: DamageTypesPresentationCue::payload([5, 0, 0, 0], true, 0), stable_sub_index: 0 };
        let early = Early::default();
        early.0.lock().unwrap().seen = vec![(7, 3)];
        early.arrived(&TeamTickFrame { server_tick: 12, step: Some(Step { public_events: vec![hit], ..Default::default() }), ..Default::default() }, 0.0);
        let mut effects = Vec::new();
        early.effects(12, &mut effects, |_| None);
        let cue = PresentationCue::decode(&effects[0].safe_payload).unwrap();
        assert!(matches!(cue, PresentationCue::DamageTypes(hit) if hit.disclosure_epoch == 3 && hit.amounts == [5, 0, 0, 0]));
        assert_eq!(cue.disclosed_entity(), None, "單位不在也不丟");
        early.effects(13, &mut effects, |_| None);
        assert_eq!(effects.len(), 1);
    }

    #[test]
    fn news_show_at_once_and_a_cast_plays_only_once() {
        let id = omoba_template_ids::buff_by_name("cast_preparation").unwrap().raw();
        let unit = |value| Some(ReplicaEntityId { value });
        let windup = TeamPublicEvent { event_kind: FactKind::OwnerBuffVisual as u32, subject: unit(1),
            sanitized_payload: buff_visual_state::BuffVisualState(vec![(id, 205)]).encode().unwrap(), stable_sub_index: 0 };
        let cast = TeamPublicEvent { event_kind: FactKind::Ability as u32, subject: unit(2), sanitized_payload: 9_u64.to_le_bytes().to_vec(), stable_sub_index: 3 };
        let early = Early::default();
        early.arrived(&TeamTickFrame { server_tick: 12, step: Some(Step { public_events: vec![windup.clone(), cast.clone()], ..Default::default() }), ..Default::default() }, 1.0);
        let view = |tick, events| {
            let mut view = FilteredRenderSnapshot { team_id: 1, replica_tick: tick, public_events: events, external_effects: vec![], memory_directives: vec![],
                entities: [1, 2].map(|replica_id| FilteredRenderEntity { replica_id, disclosure_epoch: 1, entity_kind: 1, components: Default::default() }).to_vec(),
                remembered_presentations: Default::default(), hero_attributes: Default::default(), disclosed_summoners: Default::default(),
                authoritative_mode: None, combat_preferences: None };
            let mut effects: Vec<_> = view.public_events.iter()
                .filter_map(|event| PresentationCue::from_public_event(tick, event, |_| Some(1)))
                .map(|(effect_id, cue)| PresentationEffect { effect_id, safe_payload: cue.encode() }).collect();
            early.effects(tick, &mut effects, |_| Some(1));
            early.show(tick, None, &mut view, |_, base| Some(base));
            assert!(view.public_events.len() <= effects.len() + 1, "one shown early is not in the snapshot either");
            let shown = view.entities[0].components.get(&buff_visual_state::SCHEMA_ID) == Some(&windup.sanitized_payload);
            (shown, effects.len())
        };
        let left = early.windup_ends(1).unwrap().duration_since(Instant::now());
        assert!((Duration::from_millis(150)..=Duration::from_millis(234)).contains(&left), "{left:?}");
        assert_eq!(view(10, vec![]), (true, 1), "at once");
        assert_eq!(view(11, vec![]), (true, 0));
        assert_eq!(view(12, vec![windup.clone(), cast.clone()]), (false, 0), "its own tick: the simulation has the windup, the cast was played");
        assert_eq!(view(13, vec![cast.clone()]), (false, 1), "another cast");
    }
}
