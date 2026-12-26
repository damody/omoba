//! 自己陣亡前的受傷紀錄，以及我方看到被清空的野怪營地多久後重生。
//! 後端每半秒送一次，這裡記住最後的值；誰看得到由後端決定，受傷紀錄再只留自己的。
//! 每套用一格都要呼叫 `observe`：趕進度時中間的格子不組畫面，只看組好的畫面會漏掉。
use omoba_core::{game_proto::{CampRespawnPresentation, DamageRecapPresentation, ScoreboardPresentation, TeamPublicEvent}, runtime::*};
use std::collections::BTreeMap;

#[derive(Debug, Default)]
pub struct FightMemory {
    /// 第幾列 -> 還沒解開的值；要有計分板才知道是誰。
    recap: BTreeMap<u32, i64>,
    /// 營地 -> (重生時間, 位置)。
    camps: BTreeMap<u32, (i64, (i32, i32))>,
}

impl FightMemory {
    pub fn observe(&mut self, team_id: u32, own_player: u32, events: &[TeamPublicEvent]) {
        let (mut recap, mut camps) = (BTreeMap::new(), BTreeMap::<u32, (Option<i64>, Option<i64>)>::new());
        for event in events {
            let p = &event.sanitized_payload;
            if event.event_kind != FactKind::Hud as u32 || p.len() != 20 || p[..4] != team_id.to_le_bytes() { continue; }
            let id = u64::from_le_bytes(p[4..12].try_into().unwrap());
            let value = i64::from_le_bytes(p[12..20].try_into().unwrap());
            let (space, low) = (id & 0xffff_ffff_0000_0000, id as u32);
            match space {
                RECAP_METRIC_ID if low >> 8 == own_player => drop(recap.insert(low & 255, value)),
                CAMP_RESPAWN_METRIC_ID => camps.entry(low).or_default().0 = Some(value),
                CAMP_PLACE_METRIC_ID => camps.entry(low).or_default().1 = Some(value),
                _ => {}
            }
        }
        if !recap.is_empty() { self.recap = recap; }
        for (camp, times) in camps {
            let (Some(at), Some(place)) = times else { continue };
            self.camps.insert(camp, (at, (place as i32, (place >> 32) as i32)));
        }
    }

    /// 上一次陣亡的紀錄，依傷害由大到小；留到下一次陣亡。
    pub fn recap(&self, board: Option<&ScoreboardPresentation>) -> Vec<DamageRecapPresentation> {
        let Some(board) = board else { return Vec::new() };
        self.recap.values().filter_map(|value| {
            let row = RecapRow::decode(*value, board.rows.len())?;
            let (source_kind, player_id) = match row.source {
                RecapSource::Unknown => (0, 0), RecapSource::Building => (1, 0), RecapSource::Minion => (2, 0), RecapSource::Monster => (3, 0),
                RecapSource::Player(at) => (4, board.rows[usize::from(at)].player_id),
            };
            let [physical, magical, pure] = row.amounts;
            Some(DamageRecapPresentation { source_kind, player_id, physical, magical, pure })
        }).collect()
    }

    pub fn camps(&self, elapsed_raw: i64) -> Vec<CampRespawnPresentation> {
        self.camps.values().filter(|(at, _)| *at > elapsed_raw).map(|(at, (x, y))| CampRespawnPresentation { x: *x, y: *y, respawn_elapsed_raw: *at }).collect()
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use omoba_core::game_proto::ScoreboardRowPresentation;

    #[test]
    fn only_the_own_recap_is_kept_and_camps_go_when_they_are_due() {
        let metric = |team: u32, id: u64, value: i64| TeamPublicEvent { event_kind: FactKind::Hud as u32,
            sanitized_payload: [team.to_le_bytes().as_slice(), &id.to_le_bytes(), &value.to_le_bytes()].concat(), ..Default::default() };
        let board = ScoreboardPresentation { schema_version: 1, rows: [(1, 1), (1, 3), (2, 2)].map(|(team_id, player_id)| ScoreboardRowPresentation { team_id, player_id, ..Default::default() }).to_vec() };
        let row = |source, amounts| RecapRow { source, amounts }.encode();
        let mut memory = FightMemory::default();
        memory.observe(1, 3, &[
            metric(1, RECAP_METRIC_ID | 3 << 8 | 1, row(RecapSource::Building, [0, 0, 9])),
            metric(1, RECAP_METRIC_ID | 3 << 8, row(RecapSource::Player(2), [500, 20, 0])),
            // 隊友的、別隊的都不收。
            metric(1, RECAP_METRIC_ID | 1 << 8 | 2, row(RecapSource::Minion, [1, 1, 1])),
            metric(2, RECAP_METRIC_ID | 3 << 8 | 3, row(RecapSource::Minion, [1, 1, 1])),
            metric(1, CAMP_RESPAWN_METRIC_ID | 5, 90 * 1024),
            metric(1, CAMP_PLACE_METRIC_ID | 5, i64::from(-300) << 32 | i64::from(-7_200i32 as u32)),
            metric(1, CAMP_RESPAWN_METRIC_ID | 6, 90 * 1024),
        ]);
        memory.observe(1, 3, &[]);
        assert!(memory.recap(None).is_empty());
        assert_eq!(memory.recap(Some(&board)), [DamageRecapPresentation { source_kind: 4, player_id: 2, physical: 500, magical: 20, pure: 0 },
            DamageRecapPresentation { source_kind: 1, player_id: 0, physical: 0, magical: 0, pure: 9 }]);
        assert_eq!(memory.camps(89 * 1024), [CampRespawnPresentation { x: -7_200, y: -300, respawn_elapsed_raw: 90 * 1024 }]);
        assert!(memory.camps(90 * 1024).is_empty());
    }
}
