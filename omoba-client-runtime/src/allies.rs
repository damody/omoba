//! 隊友的大招：從這一隊本來就收得到的隊友英雄算，後端不用多送。
//! 隊友陣亡時沒有英雄，留著最後一次的結果；冷卻記成「幾時好」，所以倒數照樣會走。
use omoba_core::{game_proto::AllyUltimatePresentation, runtime::*};
use omoba_template_ids::AbilityTypeC;
use std::collections::BTreeMap;

/// 每隔幾格重算一次；要解開每位隊友的英雄資料，不必每格做。
const EVERY: u64 = 12;

#[derive(Debug, Default)]
pub struct AllyUltimates {
    rows: BTreeMap<u32, AllyUltimatePresentation>,
    next: u64,
}

impl AllyUltimates {
    /// `elapsed_raw` 是現在的對局時間；自己不算隊友。
    pub fn observe(&mut self, snapshot: &FilteredRenderSnapshot, own_player: u32, elapsed_raw: i64) {
        // 重新連線後格數可能倒退，那就馬上重算。
        if snapshot.replica_tick < self.next && snapshot.replica_tick + EVERY >= self.next { return; }
        self.next = snapshot.replica_tick + EVERY;
        let illusions = runtime_fact_state::illusions(&snapshot.public_events);
        for entity in snapshot.entities.iter().filter(|entity| !illusions.contains(&entity.replica_id)) {
            let Some(render) = entity.components.get(&DEMO_RENDER_COMPONENT_SCHEMA_ID).and_then(|bytes| decode_demo_render_state(bytes)) else { continue };
            if render.kind != 1 || render.team_id != snapshot.team_id || render.owner_player_id == own_player || render.owner_player_id == 0 { continue; }
            let Some(hero) = entity.components.get(&DISCLOSED_HERO_COMPONENT_SCHEMA_ID).and_then(|bytes| serde_json::from_slice::<Hero>(bytes).ok()) else { continue };
            match ultimate(snapshot, &hero, render.owner_player_id, elapsed_raw) {
                Some(row) => self.rows.insert(render.owner_player_id, row),
                None => self.rows.remove(&render.owner_player_id),
            };
        }
    }

    pub fn rows(&self) -> Vec<AllyUltimatePresentation> {
        self.rows.values().cloned().collect()
    }
}

fn ultimate(snapshot: &FilteredRenderSnapshot, hero: &Hero, player_id: u32, elapsed_raw: i64) -> Option<AllyUltimatePresentation> {
    let (slot, name, id, def) = hero.abilities.iter().enumerate().find_map(|(slot, name)| {
        let id = omoba_template_ids::ability_by_name(name)?;
        let def = omoba_template_ids::active_ability_const(id)?;
        (def.ability_type == AbilityTypeC::Ultimate).then_some((slot, name, id, def))
    })?;
    let level = u32::try_from(hero.get_ability_level(name)).unwrap_or(0);
    let base = level.checked_sub(1).and_then(|rank| def.levels.get(rank as usize)).map_or(0, |data| data.cooldown.raw());
    let charges = hero.ability_charges.get(name).filter(|state| state.max > 0);
    let remaining = match charges {
        Some(state) if state.charges > 0 => 0,
        Some(state) => state.remaining.raw(),
        None => hero.ability_cooldowns.get(name).map_or(0, |left| left.raw()),
    }.max(0);
    let total = match charges {
        Some(state) => state.recharge.raw(),
        None => hero.cooldown_total(name, omoba_template_ids::Fixed64::from_raw(base)).map_or(remaining, |total| total.raw()),
    };
    let mana = hero.mana_pool.as_ref().map(|pool| pool.current().raw());
    let short_of_mana = mana.is_some_and(|mana| crate::moba_hud::effective_mana_cost(snapshot, player_id, slot, name, level, mana).0 == 2);
    Some(AllyUltimatePresentation {
        player_id,
        ability_catalog_id: id.raw().into(),
        level,
        ready_elapsed_raw: if remaining == 0 { 0 } else { elapsed_raw + remaining },
        total_cooldown_raw: total.max(remaining),
        short_of_mana,
    })
}
