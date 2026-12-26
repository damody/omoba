//! 計分板上每位玩家的英雄、補刀、等級與道具。後端每秒才送一次，這裡記住最後的值；誰看得到由後端決定。
//! 每套用一格都要呼叫 `observe`：趕進度時中間的格子不組畫面，只看組好的畫面會漏掉。
use omoba_core::{game_proto::{RosterDetailPresentation, ScoreboardPresentation, TeamPublicEvent}, runtime::*};
use std::collections::BTreeMap;

#[derive(Clone, Copy, Debug, Default)]
struct Row {
    hero: u32,
    last_hits: u32,
    sight: Option<RosterSight>,
}

#[derive(Debug, Default)]
pub struct RosterMemory(BTreeMap<u32, Row>);

impl RosterMemory {
    pub fn observe(&mut self, team_id: u32, events: &[TeamPublicEvent]) {
        let mut levels = BTreeMap::new();
        for event in events {
            let p = &event.sanitized_payload;
            if event.event_kind != FactKind::Hud as u32 || p.len() != 20 { continue; }
            let team = u32::from_le_bytes(p[..4].try_into().unwrap());
            let id = u64::from_le_bytes(p[4..12].try_into().unwrap());
            let value = i64::from_le_bytes(p[12..20].try_into().unwrap());
            if let Some(player) = single_lane_metric_player(id, ROSTER_HERO_METRIC_ID).filter(|_| team == 0 && value >= 0) {
                let row = self.0.entry(player).or_default();
                (row.hero, row.last_hits) = (value as u32 & 0xffff, u32::try_from(value >> 16).unwrap_or(u32::MAX));
            }
            if team != team_id { continue; }
            if let Some(player) = single_lane_metric_player(id, ROSTER_LEVEL_METRIC_ID) { levels.entry(player).or_insert((None, None)).0 = Some(value); }
            if let Some(player) = single_lane_metric_player(id, ROSTER_ITEMS_METRIC_ID) { levels.entry(player).or_insert((None, None)).1 = Some(value); }
        }
        for (player, seen) in levels {
            let (Some(level), Some(items)) = seen else { continue };
            if let Some(sight) = RosterSight::decode(level, items) { self.0.entry(player).or_default().sight = Some(sight); }
        }
    }

    /// 只給計分板上有的人，依玩家編號。
    pub fn rows(&self, board: Option<&ScoreboardPresentation>) -> Vec<RosterDetailPresentation> {
        let on_board = |player: &u32| board.is_some_and(|board| board.rows.iter().any(|row| row.player_id == *player));
        self.0.iter().filter(|(player, _)| on_board(player)).map(|(player_id, row)| RosterDetailPresentation {
            player_id: *player_id,
            hero_catalog_id: row.hero,
            last_hits: row.last_hits,
            level: row.sight.map_or(0, |sight| sight.level.into()),
            item_catalog_ids: row.sight.map_or(Vec::new(), |sight| sight.items.to_vec()),
            seen_elapsed_raw: row.sight.map_or(0, |sight| sight.seen.raw()),
        }).collect()
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use omoba_core::game_proto::ScoreboardRowPresentation;

    #[test]
    fn the_last_word_stays_until_the_next_one() {
        let metric = |team: u32, namespace, player, value: i64| TeamPublicEvent { event_kind: FactKind::Hud as u32,
            sanitized_payload: [team.to_le_bytes().as_slice(), &single_lane_player_metric(namespace, player).to_le_bytes(), &value.to_le_bytes()].concat(), ..Default::default() };
        let board = ScoreboardPresentation { schema_version: 1, rows: [(1, 1), (2, 2)].map(|(team_id, player_id)| ScoreboardRowPresentation { team_id, player_id, ..Default::default() }).to_vec() };
        let item = u32::from(omoba_template_ids::MOBA_ITEM_CATALOG[0].catalog_id);
        let sight = RosterSight { level: 7, items: [item, 0, 0, 0, 0, item], seen: omoba_template_ids::Fixed64::from_i32(90) };
        let (level, items) = sight.encode();
        let mut memory = RosterMemory::default();
        assert!(memory.rows(Some(&board)).is_empty());
        memory.observe(1, &[metric(0, ROSTER_HERO_METRIC_ID, 2, 31 << 16 | 5), metric(0, ROSTER_HERO_METRIC_ID, 9, 1),
            // 別隊的、只有一半的、壞掉的都不收。
            metric(2, ROSTER_LEVEL_METRIC_ID, 2, level), metric(2, ROSTER_ITEMS_METRIC_ID, 2, items), metric(1, ROSTER_LEVEL_METRIC_ID, 1, level)]);
        let row = |level, items: &[u32], seen| RosterDetailPresentation { player_id: 2, hero_catalog_id: 5, last_hits: 31, level, item_catalog_ids: items.to_vec(), seen_elapsed_raw: seen };
        assert_eq!(memory.rows(Some(&board)).last().unwrap(), &row(0, &[], 0), "沒看過");
        assert!(memory.rows(None).is_empty());
        memory.observe(1, &[metric(1, ROSTER_LEVEL_METRIC_ID, 2, level), metric(1, ROSTER_ITEMS_METRIC_ID, 2, items)]);
        memory.observe(1, &[]);
        assert_eq!(memory.rows(Some(&board)).last().unwrap(), &row(7, &[item, 0, 0, 0, 0, item], 90 * 1024));
        assert_eq!(memory.rows(Some(&board)).iter().filter(|row| row.player_id == 9).count(), 0, "不在計分板上");
    }
}
