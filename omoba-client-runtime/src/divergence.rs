//! 重複不同步時結束對局。
//!
//! 伺服器收到用戶端的 `ClientTeamHashMismatch` 就重建該隊的狀態，但不限次數。雙方 script 程式
//! 不同時，每次重建之後又會算出不同結果，畫面會一直跳而對局不會結束。握手用
//! `ScriptHandshake::ContentVersion` 時檔案不再逐位元組比對，這是唯一會發現程式不同的地方，
//! 所以：短時間內重建了 [`MAX_REBASES`] 次仍然不同步，就停止這個用戶端並說明原因。

use std::collections::VecDeque;

/// 視窗長度（秒，以 replica tick 計）。
pub const WINDOW_SECONDS: u64 = 60;
/// 視窗內因不同步而重建的次數上限；再不同步一次就結束。
pub const MAX_REBASES: usize = 3;

/// 給渲染端的原因（`match_terminated:<class>`）；只含可列印 ASCII。
pub const REASON_CLASS: &str = "script-desync-check-versions";

#[derive(Debug, Default)]
pub struct DivergenceGuard {
    enabled: bool,
    window_ticks: u64,
    /// 已回報、還沒被重建回應的不同步。
    outstanding: bool,
    rebased_at: VecDeque<u64>,
}

impl DivergenceGuard {
    /// `enabled`：這一局的伺服器用內容版本握手。檔案雜湊握手維持原本的行為。
    pub fn new(enabled: bool, tick_rate_hz: u32) -> Self {
        Self { enabled, window_ticks: WINDOW_SECONDS * u64::from(tick_rate_hz.max(1)), ..Self::default() }
    }

    /// 這個 tick 和伺服器不同步。回傳 `true` 表示重建沒有用，應該結束對局。
    pub fn mismatched(&mut self, tick: u64) -> bool {
        if !self.enabled {
            return false;
        }
        self.outstanding = true;
        while self.rebased_at.front().is_some_and(|&at| at.saturating_add(self.window_ticks) < tick) {
            self.rebased_at.pop_front();
        }
        self.rebased_at.len() >= MAX_REBASES
    }

    /// 伺服器的重建已套用。與不同步無關的重建（例如漏訊）不計。
    pub fn rebased(&mut self, tick: u64) {
        if std::mem::take(&mut self.outstanding) {
            self.rebased_at.push_back(tick);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn repeated_divergence_ends_the_match_only_after_the_rebases_failed() {
        let mut guard = DivergenceGuard::new(true, 60);
        for round in 0..MAX_REBASES as u64 {
            // Several frames may mismatch before the rebase arrives: one episode.
            assert!(!guard.mismatched(100 + round * 10));
            assert!(!guard.mismatched(101 + round * 10));
            guard.rebased(105 + round * 10);
        }
        assert!(guard.mismatched(200));
    }

    #[test]
    fn rare_divergence_and_other_rebases_never_end_the_match() {
        let mut guard = DivergenceGuard::new(true, 60);
        for round in 0..20_u64 {
            assert!(!guard.mismatched(round * 60 * 40));
            guard.rebased(round * 60 * 40 + 5);
        }
        let mut guard = DivergenceGuard::new(true, 60);
        for tick in 0..20 {
            guard.rebased(tick);
        }
        assert!(!guard.mismatched(21));
    }

    #[test]
    fn file_hash_matches_keep_the_unbounded_recovery() {
        let mut guard = DivergenceGuard::new(false, 60);
        for tick in 0..50 {
            assert!(!guard.mismatched(tick));
            guard.rebased(tick);
        }
    }

    #[test]
    fn the_reason_survives_the_renderer_filter() {
        assert!(REASON_CLASS.len() <= 64 && REASON_CLASS.bytes().all(|byte| byte.is_ascii_graphic()));
    }
}
