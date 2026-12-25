//! 每場資料夾的保存期限（使用者 2026-12-25）：滿 3 天或超過 200 場，先到的先刪。
//! 裡面有玩家的連線位址與那一場的憑證，所以代理執行時每小時清一次，沒在執行就下次啟動時補清。
use std::path::{Path, PathBuf};
use std::time::{Duration, SystemTime};

const DAYS: u64 = 3;
const MATCHES: usize = 200;
const EVERY: Duration = Duration::from_secs(3600);
/// 除錯時要留著的場次有這個檔，永遠不自動刪。和後端紀錄檔用同一個開關（scripts/server_logs.lua）。
const KEEP: &str = "keep";
pub const KEEP_ENV: &str = "OMOBA_KEEP_LOGS";

pub fn mark_kept(folder: &Path) -> std::io::Result<()> {
    std::fs::write(folder.join(KEEP), "")
}

/// 這一場最後有動靜的時間。待命與進行中的場次會一直更新，所以不會被當成舊的。
fn last_used(folder: &Path) -> Option<SystemTime> {
    let run = folder.join("run");
    [folder.to_owned(), folder.join("free.txt"), folder.join("stdout.log"), run.join("events.jsonl"), run.join("match/server.stdout.log")]
        .iter().filter_map(|path| path.metadata().ok()?.modified().ok()).max()
}

/// 該刪的場次。`found` 是（最後有動靜的時間，資料夾）。
fn expired(mut found: Vec<(SystemTime, PathBuf)>, now: SystemTime) -> Vec<PathBuf> {
    found.sort();
    let extra = found.len().saturating_sub(MATCHES);
    let old = |at: SystemTime| now.duration_since(at).is_ok_and(|age| age >= Duration::from_secs(DAYS * 86400));
    found.into_iter().enumerate().filter(|(index, (at, _))| *index < extra || old(*at)).map(|(_, (_, folder))| folder).collect()
}

/// 只刪代理自己開的資料夾。回傳刪了幾場、幾場刪不乾淨。
fn clean(runs: &Path, now: SystemTime) -> (usize, usize) {
    let found = std::fs::read_dir(runs).into_iter().flatten().flatten()
        .filter(|entry| entry.file_name().to_string_lossy().starts_with("match-"))
        .map(|entry| entry.path())
        .filter(|folder| folder.is_dir() && !folder.join(KEEP).exists())
        .filter_map(|folder| Some((last_used(&folder)?, folder)))
        .collect();
    let gone: Vec<_> = expired(found, now).iter().map(|folder| std::fs::remove_dir_all(folder).is_ok()).collect();
    let done = gone.iter().filter(|done| **done).count();
    (done, gone.len() - done)
}

/// 現在清一次，之後每小時一次。
pub async fn keep_clean(runs: PathBuf) {
    loop {
        let folder = runs.clone();
        if let Ok((done, failed)) = tokio::task::spawn_blocking(move || clean(&folder, SystemTime::now())).await {
            if done > 0 {
                crate::say(format_args!("刪掉 {done} 場過期的紀錄（滿 {DAYS} 天或超過 {MATCHES} 場）"));
            }
            if failed > 0 {
                crate::say(format_args!("有 {failed} 場過期的紀錄刪不乾淨，一小時後再試；見 {}", runs.display()));
            }
        }
        tokio::time::sleep(EVERY).await;
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn three_days_or_two_hundred_matches_whichever_comes_first() {
        let now = SystemTime::now();
        let ago = |hours: u64| now - Duration::from_secs(hours * 3600);
        let name = |n: usize| PathBuf::from(format!("match-{n}"));
        assert_eq!(expired(vec![(ago(71), name(1)), (ago(72), name(2)), (ago(0), name(3))], now), [name(2)]);
        // 都還沒到三天，但多了兩場：刪最舊的兩場。
        let many = (0..MATCHES + 2).map(|n| (now - Duration::from_secs(n as u64), name(n))).collect();
        assert_eq!(expired(many, now), [name(MATCHES + 1), name(MATCHES)]);
    }

    #[test]
    fn only_finished_matches_of_the_agent_are_removed() {
        let runs = std::env::temp_dir().join(format!("match-agent-records-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&runs);
        for name in ["match-1", "match-2", "other"] {
            std::fs::create_dir_all(runs.join(name).join("run")).unwrap();
        }
        std::fs::write(runs.join("server-id.txt"), "x").unwrap();
        mark_kept(&runs.join("match-2")).unwrap();
        let later = SystemTime::now() + Duration::from_secs(4 * 86400);
        // 還在待命：剛寫過空位數。
        let busy = runs.join("match-3");
        std::fs::create_dir_all(&busy).unwrap();
        std::fs::File::create(busy.join("free.txt")).unwrap().set_modified(later).unwrap();
        assert_eq!(clean(&runs, SystemTime::now()), (0, 0));
        assert_eq!(clean(&runs, later), (1, 0));
        let left = |name: &str| runs.join(name).exists();
        assert!(!left("match-1") && left("match-2") && left("match-3") && left("other") && left("server-id.txt"));
        std::fs::remove_dir_all(runs).unwrap();
    }
}
