//! 反覆不同步時結束對局。
//!
//! 伺服器收到用戶端的 `ClientTeamHashMismatch` 就重建該隊的狀態，但不限次數。雙方 script 程式
//! 不同時，每次重建之後又會算出不同結果，畫面會一直跳而對局不會結束。握手不逐位元組比對檔案時，
//! 這是唯一會發現程式不同的地方，所以由用戶端停下來並說明原因：
//!
//! - 短時間內重建了 [`MAX_REBASES`] 次仍然不同步：重建沒有用，立刻結束。
//! - 整局因不同步而重建了 [`MAX_TOTAL_REBASES`] 次又不同步：間隔再長也結束。
//!
//! 計數屬於一局，斷線重連不歸零；重新加入時收到的完整狀態也算一次重建。兩種握手模式都適用。
//! 用戶端程序整個重開時會重新計數。

use std::collections::VecDeque;

/// 視窗長度（秒，以 replica tick 計）。
pub const WINDOW_SECONDS: u64 = 60;
/// 視窗內因不同步而重建的次數上限；再不同步一次就結束。
pub const MAX_REBASES: usize = 3;
/// 整局因不同步而重建的次數上限；再不同步一次就結束。
pub const MAX_TOTAL_REBASES: u32 = 8;

/// 給渲染端的原因（`match_terminated:<class>`）；只含可列印 ASCII。
pub const REASON_CLASS: &str = "script-desync-check-versions";

#[derive(Debug)]
pub struct DivergenceGuard {
    window_ticks: u64,
    /// 已回報、還沒被重建回應的不同步。
    outstanding: bool,
    /// 視窗內的重建（tick）。
    rebased_at: VecDeque<u64>,
    /// 整局的重建次數。
    total: u32,
}

impl DivergenceGuard {
    pub fn new(tick_rate_hz: u32) -> Self {
        Self {
            window_ticks: WINDOW_SECONDS * u64::from(tick_rate_hz.max(1)),
            outstanding: false,
            rebased_at: VecDeque::new(),
            total: 0,
        }
    }

    /// 這個 tick 和伺服器不同步。回傳 `true` 表示重建沒有用，應該結束對局。
    pub fn mismatched(&mut self, tick: u64) -> bool {
        self.outstanding = true;
        while self.rebased_at.front().is_some_and(|&at| at.saturating_add(self.window_ticks) < tick) {
            self.rebased_at.pop_front();
        }
        self.rebased_at.len() >= MAX_REBASES || self.total >= MAX_TOTAL_REBASES
    }

    /// 伺服器的狀態已套用（重建，或重新加入時的完整狀態）。與不同步無關的（漏訊、單純斷線）不計。
    pub fn rebased(&mut self, tick: u64) {
        if std::mem::take(&mut self.outstanding) {
            self.rebased_at.push_back(tick);
            self.total = self.total.saturating_add(1);
        }
    }

    /// 這一局到目前為止因不同步而重建的次數。
    pub fn total(&self) -> u32 {
        self.total
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn repeated_divergence_ends_the_match_only_after_the_rebases_failed() {
        let mut guard = DivergenceGuard::new(60);
        for round in 0..MAX_REBASES as u64 {
            // Several frames may mismatch before the rebase arrives: one episode.
            assert!(!guard.mismatched(100 + round * 10));
            assert!(!guard.mismatched(101 + round * 10));
            guard.rebased(105 + round * 10);
        }
        assert!(guard.mismatched(200));
    }

    #[test]
    fn divergence_far_apart_ends_the_match_at_the_total() {
        let mut guard = DivergenceGuard::new(60);
        let apart = 60 * (WINDOW_SECONDS + 30);
        for round in 0..u64::from(MAX_TOTAL_REBASES) {
            assert!(!guard.mismatched(round * apart), "round {round}");
            guard.rebased(round * apart + 5);
        }
        assert_eq!(guard.total(), MAX_TOTAL_REBASES);
        assert!(guard.mismatched(u64::from(MAX_TOTAL_REBASES) * apart));
    }

    #[test]
    fn a_rejoin_cures_one_episode_and_keeps_the_count() {
        let mut guard = DivergenceGuard::new(60);
        for round in 0..MAX_REBASES as u64 {
            assert!(!guard.mismatched(round * 100));
            // The link dropped before the rebase came; the rejoin brings the whole state.
            guard.rebased(round * 100 + 50);
        }
        assert!(guard.mismatched(400));
    }

    #[test]
    fn rebases_and_rejoins_without_divergence_are_not_counted() {
        let mut guard = DivergenceGuard::new(60);
        for tick in 0..50 {
            guard.rebased(tick);
        }
        assert_eq!(guard.total(), 0);
        assert!(!guard.mismatched(51));
    }

    #[test]
    fn the_reason_survives_the_renderer_filter() {
        assert!(REASON_CLASS.len() <= 64 && REASON_CLASS.bytes().all(|byte| byte.is_ascii_graphic()));
    }
}
