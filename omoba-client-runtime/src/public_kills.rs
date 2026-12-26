//! 公開的復活倒數、逐筆擊殺，與打完後的傷害統計。只讀後端送的公開指標，不從計分板的前後差推算。
use omoba_core::{game_proto::{CombatTotalsPresentation, KillPresentation, RespawnPresentation, ScoreboardPresentation}, runtime::*};
use std::collections::BTreeMap;

/// 復活時間的合理上限（一小時，Q10），超過就當成壞資料。
const RESPAWN_MAX: i64 = 3_600 * 1024;

pub fn project(snapshot: &FilteredRenderSnapshot, board: Option<&ScoreboardPresentation>) -> (Vec<RespawnPresentation>, Vec<KillPresentation>) {
    let Some(board) = board else { return Default::default() };
    let (mut respawns, mut kills) = (BTreeMap::new(), BTreeMap::new());
    for event in &snapshot.public_events {
        let p = &event.sanitized_payload;
        if event.event_kind != FactKind::Hud as u32 || p.len() != 20 || p[..4] != 0u32.to_le_bytes() { continue; }
        let id = u64::from_le_bytes(p[4..12].try_into().unwrap());
        let value = i64::from_le_bytes(p[12..20].try_into().unwrap());
        let (space, low) = (id & 0xffff_ffff_0000_0000, id as u32);
        if space == PUBLIC_RESPAWN_METRIC_ID && (1..=RESPAWN_MAX).contains(&value) && board.rows.iter().any(|row| row.player_id == low) {
            respawns.insert(low, value);
        } else if space == KILL_LOG_METRIC_ID && low != 0 {
            let Some(kill) = PublicKill::decode(value, board.rows.len()) else { continue };
            let player = |row: usize| board.rows[row].player_id;
            kills.insert(low, KillPresentation {
                sequence: low,
                killer_player_id: kill.killer.map_or(0, |row| player(row.into())),
                victim_player_id: player(kill.victim.into()),
                assist_player_ids: (0..board.rows.len()).filter(|row| kill.assists >> row & 1 == 1).map(player).collect(),
            });
        }
    }
    (respawns.into_iter().map(|(player_id, remaining_raw)| RespawnPresentation { player_id, remaining_raw }).collect(), kills.into_values().collect())
}

/// 打完後每位玩家的傷害統計，依玩家編號。計分板上有人的數字沒到齊（舊主機、還沒收到）就整份不給，不能拿 0 充數。
pub fn combat_totals(snapshot: &FilteredRenderSnapshot, board: Option<&ScoreboardPresentation>) -> Vec<CombatTotalsPresentation> {
    let mut found: BTreeMap<u32, [Option<u32>; 3]> = board.iter().flat_map(|board| &board.rows).map(|row| (row.player_id, [None; 3])).collect();
    for event in &snapshot.public_events {
        let p = &event.sanitized_payload;
        if event.event_kind != FactKind::Hud as u32 || p.len() != 20 || p[..4] != 0u32.to_le_bytes() { continue; }
        let id = u64::from_le_bytes(p[4..12].try_into().unwrap());
        let value = i64::from_le_bytes(p[12..20].try_into().unwrap());
        for (column, namespace) in [COMBAT_DAMAGE_TO_HEROES_METRIC_ID, COMBAT_DAMAGE_TAKEN_METRIC_ID, COMBAT_HEALED_METRIC_ID].into_iter().enumerate() {
            let Some(row) = single_lane_metric_player(id, namespace).and_then(|player| found.get_mut(&player)) else { continue };
            row[column] = u32::try_from(value).ok();
        }
    }
    let rows = found.into_iter().map(|(player_id, [to_heroes, taken, healed])| {
        Some(CombatTotalsPresentation { player_id, damage_to_heroes: to_heroes?, damage_taken: taken?, healed: healed? })
    });
    rows.collect::<Option<_>>().unwrap_or_default()
}

#[cfg(test)]
mod tests {
    use super::*;
    use omoba_core::game_proto::{ScoreboardRowPresentation, TeamPublicEvent};

    fn metric(team: u32, id: u64, value: i64) -> TeamPublicEvent {
        TeamPublicEvent { event_kind: FactKind::Hud as u32,
            sanitized_payload: [team.to_le_bytes().as_slice(), &id.to_le_bytes(), &value.to_le_bytes()].concat(), ..Default::default() }
    }

    #[test]
    fn rows_become_player_ids_and_bad_values_are_dropped() {
        let row = |team_id, player_id| ScoreboardRowPresentation { player_id, team_id, ..Default::default() };
        let board = ScoreboardPresentation { schema_version: 1, rows: vec![row(1, 1), row(1, 3), row(2, 2), row(2, 4)] };
        let mut s = FilteredRenderSnapshot { team_id: 1, replica_tick: 1, entities: vec![], public_events: vec![], external_effects: vec![],
            memory_directives: vec![], remembered_presentations: Default::default(), hero_attributes: Default::default(),
            disclosed_summoners: Default::default(), authoritative_mode: None, combat_preferences: None };
        let respawn = |player| single_lane_player_metric(PUBLIC_RESPAWN_METRIC_ID, player);
        s.public_events = vec![
            metric(0, KILL_LOG_METRIC_ID | 7, PublicKill { killer: None, victim: 1, assists: 0 }.encode()),
            metric(0, KILL_LOG_METRIC_ID | 6, PublicKill { killer: Some(0), victim: 2, assists: 0b10 }.encode()),
            metric(0, respawn(2), 5 * 1024),
            // 以下都要丟掉：指到第 9 列、只給一隊的、不在名單上的人、負的時間、第 0 筆。
            metric(0, KILL_LOG_METRIC_ID | 8, PublicKill { killer: Some(8), victim: 2, assists: 0 }.encode()),
            metric(2, KILL_LOG_METRIC_ID | 9, PublicKill { killer: None, victim: 2, assists: 0 }.encode()),
            metric(0, respawn(9), 1024),
            metric(0, respawn(4), -1),
            metric(0, KILL_LOG_METRIC_ID, 0),
        ];
        let (respawns, kills) = project(&s, Some(&board));
        assert_eq!(respawns, [RespawnPresentation { player_id: 2, remaining_raw: 5 * 1024 }]);
        assert_eq!(kills, [KillPresentation { sequence: 6, killer_player_id: 1, victim_player_id: 2, assist_player_ids: vec![3] },
            KillPresentation { sequence: 7, killer_player_id: 0, victim_player_id: 3, assist_player_ids: vec![] }]);
        assert_eq!(project(&s, None), Default::default());
    }

    #[test]
    fn combat_totals_are_whole_or_absent() {
        let row = |team_id, player_id| ScoreboardRowPresentation { player_id, team_id, ..Default::default() };
        let board = ScoreboardPresentation { schema_version: 1, rows: vec![row(1, 3), row(2, 2)] };
        let mut s = FilteredRenderSnapshot { team_id: 1, replica_tick: 1, entities: vec![], public_events: vec![], external_effects: vec![],
            memory_directives: vec![], remembered_presentations: Default::default(), hero_attributes: Default::default(),
            disclosed_summoners: Default::default(), authoritative_mode: None, combat_preferences: None };
        let total = |namespace, player, value| metric(0, single_lane_player_metric(namespace, player), value);
        let of = |player, values: [i64; 3]| [COMBAT_DAMAGE_TO_HEROES_METRIC_ID, COMBAT_DAMAGE_TAKEN_METRIC_ID, COMBAT_HEALED_METRIC_ID].into_iter().zip(values).map(move |(namespace, value)| total(namespace, player, value));
        assert!(combat_totals(&s, Some(&board)).is_empty() && combat_totals(&s, None).is_empty(), "舊主機");
        // 不在計分板上的人不算。
        s.public_events = of(3, [12_000, 9_000, 0]).chain(of(9, [1, 1, 1])).collect();
        assert!(combat_totals(&s, Some(&board)).is_empty(), "還有人沒到");
        s.public_events.extend(of(2, [0, 0, 0]));
        let totals = |player_id, [damage_to_heroes, damage_taken, healed]: [u32; 3]| CombatTotalsPresentation { player_id, damage_to_heroes, damage_taken, healed };
        assert_eq!(combat_totals(&s, Some(&board)), [totals(2, [0, 0, 0]), totals(3, [12_000, 9_000, 0])]);
        s.public_events[0] = total(COMBAT_DAMAGE_TO_HEROES_METRIC_ID, 3, -1);
        assert!(combat_totals(&s, Some(&board)).is_empty(), "壞的數字");
    }
}
