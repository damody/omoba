//! 一場對局的 `matched_match.lua`：把配對內容寫成檔案交給它，再照順序讀它寫的進度。
use erps_client::host::{Launch, Outcome};
use serde::Deserialize;
use std::collections::{BTreeMap, VecDeque};
use std::fs::File;
use std::io::{Read, Result, Seek, SeekFrom};
use std::path::{Path, PathBuf};
use std::process::Stdio;
use std::time::Duration;
use tokio::process::{Child, Command};

/// 留著最近幾場的紀錄，更早的在開新局時刪掉。
const KEEP: usize = 20;
const POLL: Duration = Duration::from_millis(100);

#[derive(Clone)]
pub struct Settings {
    pub lua: PathBuf,
    pub script: PathBuf,
    pub root: PathBuf,
    pub runs: PathBuf,
    pub bind: String,
    /// 原樣轉給腳本的參數。
    pub extra: Vec<String>,
}

/// 不衍生 Debug：裡面有每個人的憑證。
#[derive(Deserialize)]
#[serde(tag = "event", rename_all = "snake_case")]
pub enum Event {
    Selection { endpoint: String, players: BTreeMap<String, String> },
    Match { endpoint: String, players: BTreeMap<String, String> },
    Finished { outcome: Ending, team: Option<u32>, leavers: Vec<String>, reason: Option<String> },
    Rejected { reason: String },
}

#[derive(Clone, Copy, Debug, Deserialize, PartialEq)]
#[serde(rename_all = "snake_case")]
pub enum Ending {
    Won,
    Draw,
    NoContest,
}

impl Ending {
    pub fn with(self, team: Option<u32>) -> Outcome {
        match (self, team) {
            (Self::Won, Some(team)) => Outcome::Won(team),
            (Self::Draw, _) => Outcome::Draw,
            // 說贏了卻沒說誰贏：寧可作廢。
            (Self::Won, None) | (Self::NoContest, _) => Outcome::NoContest,
        }
    }
}

/// 邊寫邊讀的進度檔；最後一行可能只寫了一半。
struct Events {
    file: PathBuf,
    read: u64,
    partial: Vec<u8>,
    ready: VecDeque<Event>,
}

impl Events {
    fn new(file: PathBuf) -> Self {
        Self { file, read: 0, partial: Vec::new(), ready: VecDeque::new() }
    }

    fn poll(&mut self) -> Option<Event> {
        if self.ready.is_empty() {
            if let Ok(mut file) = File::open(&self.file) {
                let start = self.partial.len();
                if file.seek(SeekFrom::Start(self.read)).and_then(|_| file.read_to_end(&mut self.partial)).is_ok() {
                    self.read += (self.partial.len() - start) as u64;
                }
                while let Some(end) = self.partial.iter().position(|byte| *byte == b'\n') {
                    let line: Vec<u8> = self.partial.drain(..=end).collect();
                    match serde_json::from_slice(&line) {
                        Ok(event) => self.ready.push_back(event),
                        // 不印內容：可能有憑證。
                        Err(error) => println!("[match-agent] 看不懂的進度（第 {} 欄）：{}", error.column(), self.file.display()),
                    }
                }
            }
        }
        self.ready.pop_front()
    }
}

pub struct Flow {
    child: Child,
    folder: PathBuf,
    events: Events,
}

/// 交給腳本的配對內容；每位真人配一張新的入場憑證。
fn request(launch: &Launch) -> serde_json::Value {
    let teams: Vec<_> = launch.teams.iter().map(|team| {
        let players: Vec<_> = team.players.iter().map(|player| &player.id).collect();
        let bots: Vec<_> = team.bots.iter().map(|bot| bot.level).collect();
        serde_json::json!({"players": players, "bots": bots})
    }).collect();
    let everyone = launch.teams.iter().flat_map(|team| &team.players);
    let tickets: BTreeMap<_, String> = everyone.map(|player| {
        let secret: [u8; 32] = rand::random();
        (&player.id, secret.iter().map(|byte| format!("{byte:02x}")).collect())
    }).collect();
    serde_json::json!({"schema_version": 1, "match_id": launch.match_id, "teams": teams, "tickets": tickets})
}

/// 只刪自己開的、最舊的那幾場。
fn prune(runs: &Path) {
    let folders = std::fs::read_dir(runs).into_iter().flatten().flatten();
    let mut old: Vec<_> = folders
        .filter(|entry| entry.file_name().to_string_lossy().starts_with("match-"))
        .filter_map(|entry| Some((entry.metadata().ok()?.modified().ok()?, entry.path())))
        .collect();
    old.sort();
    for (_, folder) in old.iter().take(old.len().saturating_sub(KEEP)) {
        let _ = std::fs::remove_dir_all(folder);
    }
}

impl Flow {
    /// 開一支待命的流程：每場都一樣的準備先做完，等 [`Self::begin`] 給內容。
    pub fn standby(settings: &Settings) -> Result<Self> {
        prune(&settings.runs);
        let started = std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).unwrap_or_default().as_millis();
        let folder = settings.runs.join(format!("match-{started}"));
        std::fs::create_dir_all(&folder)?;
        let output = folder.join("run");
        let mut command = Command::new(&settings.lua);
        command.arg(&settings.script).arg("--match").arg(folder.join("request.json")).arg("--standby").arg(folder.join("free.txt")).arg("--output").arg(&output);
        command.args(["--bind", &settings.bind, "--parent", &std::process::id().to_string()]).args(&settings.extra);
        command.current_dir(&settings.root).stdin(Stdio::null());
        command.stdout(File::create(folder.join("stdout.log"))?).stderr(File::create(folder.join("stderr.log"))?);
        #[cfg(windows)]
        command.creation_flags(0x0800_0000); // 不開主控台視窗
        Ok(Self { child: command.spawn()?, events: Events::new(output.join("events.jsonl")), folder })
    }

    /// 開始這一場。改名是最後一步，流程不會讀到一半。
    pub fn begin(&mut self, launch: &Launch) -> Result<()> {
        let partial = self.folder.join("request.partial");
        std::fs::write(&partial, request(launch).to_string())?;
        std::fs::rename(partial, self.folder.join("request.json"))?;
        Ok(())
    }

    /// 待命中看到的空位數，和這台會開的遊戲版本；還沒看過、或正在寫，就是 None。
    pub fn seen(&self) -> Option<(u32, String)> {
        let text = std::fs::read_to_string(self.folder.join("free.txt")).ok()?;
        let (free, version) = text.strip_suffix('\n')?.split_once(' ')?;
        Some((free.parse().ok()?, version.trim().to_owned()))
    }

    pub fn ended(&mut self) -> bool {
        !matches!(self.child.try_wait(), Ok(None))
    }

    pub fn folder(&self) -> &Path {
        &self.folder
    }

    /// 下一則進度；流程結束而且都讀完了就是 None。可以中途放棄等待，不會漏掉。
    pub async fn next(&mut self) -> Option<Event> {
        loop {
            // 先看它結束沒，再讀檔：結束前寫的一定讀得到。
            let ended = self.ended();
            if let Some(event) = self.events.poll() {
                return Some(event);
            }
            if ended {
                return None;
            }
            tokio::time::sleep(POLL).await;
        }
    }

    /// 等它自己收尾。
    pub async fn wait(&mut self) {
        if tokio::time::timeout(Duration::from_secs(60), self.child.wait()).await.is_err() {
            let _ = self.child.kill().await;
        }
    }

    /// 請它停下來並收掉自己開的程序。
    pub async fn stop(&mut self) {
        let _ = File::create(self.folder.join("run").join("cancel"));
        self.wait().await;
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::io::Write;

    #[test]
    fn progress_is_read_in_order_and_never_half_a_line() {
        let file = std::env::temp_dir().join(format!("match-agent-{}.jsonl", std::process::id()));
        let _ = std::fs::remove_file(&file);
        let mut events = Events::new(file.clone());
        assert!(events.poll().is_none(), "還沒有檔案");
        let mut out = File::create(&file).unwrap();
        write!(out, r#"{{"event":"selection","endpoint":"1.2.3.4:80","players":{{"a":"x"}}}}"#).unwrap();
        assert!(events.poll().is_none(), "一行還沒寫完");
        writeln!(out).unwrap();
        writeln!(out, "壞掉的一行").unwrap();
        writeln!(out, r#"{{"event":"finished","outcome":"won","team":1,"leavers":["a"]}}"#).unwrap();
        let Some(Event::Selection { endpoint, players }) = events.poll() else { panic!() };
        assert_eq!((endpoint.as_str(), players["a"].as_str()), ("1.2.3.4:80", "x"));
        let Some(Event::Finished { outcome, team, leavers, reason }) = events.poll() else { panic!() };
        assert_eq!((outcome.with(team), leavers.len(), reason), (Outcome::Won(1), 1, None));
        assert!(events.poll().is_none());
        std::fs::remove_file(file).unwrap();
    }

    #[test]
    fn an_unclear_ending_counts_for_nobody() {
        assert_eq!(Ending::Won.with(None), Outcome::NoContest);
        assert_eq!(Ending::NoContest.with(Some(1)), Outcome::NoContest);
        assert_eq!(Ending::Draw.with(None), Outcome::Draw);
    }
}
