//! 對局代理：常駐在開局的那台機器上，連著配對伺服器 erps。每收到一場，就開一支
//! `scripts/matched_match.lua`（選角房間 → 後端 → 結果），把它的進度轉給 erps。
//!
//! 不影響玩家的小事自己處理；開不起來就請 erps 換一台，打到一半壞掉就回報作廢，不會讓人平白輸掉。

mod flow;

use erps_client::host::{Host, HostEvent, HostOptions, Launch, Outcome};
use erps_client::ConnectOptions;
use flow::{Event, Flow, Settings};
use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::time::Duration;
use tokio::sync::oneshot;

type Result<T> = std::result::Result<T, Box<dyn std::error::Error + Send + Sync>>;

const USAGE: &str = "用法：omoba-match-agent [--erps http://127.0.0.1:50051] [--region tw] [--matches 1] [--class 等級]
    [--root repo根目錄] [--runs 輸出資料夾] [--recipe 配方] [--bind 對外IP] [--selection-seconds 90] [--profile release|debug]

金鑰放在環境變數 OMOBA_HOST_SECRET（對應 erps 的 ERPS_SERVER_AUTH_TOKEN_MAP）。
--erps 用 https:// 時走加密連線；明文只能連本機。
--matches 是同時最多幾場；本機目前的規則是所有局合計最多 4 場。
--bind 是玩家連得到的這台主機的 IPv4；每場用一段 100 個埠：+0 是對局（UDP），+80 是選角（TCP）。";

struct Options {
    erps: String,
    region: String,
    class: String,
    matches: u32,
    settings: Settings,
}

fn options(mut args: impl Iterator<Item = String>) -> std::result::Result<Options, String> {
    let mut root = PathBuf::from(".");
    let (mut erps, mut region, mut class, mut matches) = ("http://127.0.0.1:50051".to_owned(), "tw".to_owned(), String::new(), 1);
    let (mut runs, mut bind, mut extra) = (None, "127.0.0.1".to_owned(), Vec::new());
    while let Some(key) = args.next() {
        let mut value = || args.next().ok_or_else(|| format!("{key} 需要一個值"));
        match key.as_str() {
            "--erps" => erps = value()?,
            "--region" => region = value()?,
            "--class" => class = value()?,
            "--matches" => matches = value()?.parse().ok().filter(|n| *n > 0).ok_or("--matches 要是正整數")?,
            "--root" => root = value()?.into(),
            "--runs" => runs = Some(PathBuf::from(value()?)),
            "--bind" => bind = value()?,
            "--recipe" | "--selection-seconds" | "--profile" => {
                let given = value()?;
                extra.extend([key, given]);
            }
            _ => return Err(format!("不認得的參數：{key}\n\n{USAGE}")),
        }
    }
    let root = std::path::absolute(&root).map_err(|e| e.to_string())?;
    let lua = root.join("tools/lua/lua.exe");
    if !lua.is_file() {
        return Err(format!("找不到 {}；--root 要指向 repo 根目錄", lua.display()));
    }
    let runs = std::path::absolute(runs.unwrap_or_else(|| root.join("target/matched"))).map_err(|e| e.to_string())?;
    let settings = Settings { lua, script: root.join("scripts/matched_match.lua"), root, runs, bind, extra };
    Ok(Options { erps, region, class, matches, settings })
}

/// 這台主機的固定編號：第一次產生後存起來，重開還是同一台。
fn server_id(runs: &Path) -> std::io::Result<String> {
    let file = runs.join("server-id.txt");
    if let Some(id) = std::fs::read_to_string(&file).ok().and_then(|text| uuid::Uuid::parse_str(text.trim()).ok()) {
        return Ok(id.to_string());
    }
    let id = uuid::Uuid::new_v4().to_string();
    std::fs::write(file, &id)?;
    Ok(id)
}

fn say(text: impl std::fmt::Display) {
    println!("[match-agent] {text}");
}

#[tokio::main]
async fn main() -> Result<()> {
    if std::env::args().any(|arg| arg == "--help" || arg == "-h") {
        println!("{USAGE}");
        return Ok(());
    }
    let options = options(std::env::args().skip(1))?;
    let secret = std::env::var("OMOBA_HOST_SECRET").map_err(|_| "要設環境變數 OMOBA_HOST_SECRET（這台主機的金鑰）")?;
    std::fs::create_dir_all(&options.settings.runs)?;
    // 加密連線要核對對方的網域名稱。
    let connection = match options.erps.strip_prefix("https://") {
        Some(rest) => ConnectOptions::tls(&options.erps, secret, rest.split([':', '/']).next().unwrap_or_default()),
        None => ConnectOptions::plaintext_loopback(&options.erps, secret),
    };
    let mut host = HostOptions::five_v_five(connection, server_id(&options.settings.runs)?, &options.region, format!("{}:0", options.settings.bind), options.matches);
    host.server_class = options.class;
    let (host, mut events) = Host::connect(host).await?;
    say(format_args!("已連上 {}，同時最多 {} 場，等配對", options.erps, options.matches));

    // 丟掉 sender 就是要那一場停下來。
    let mut running: HashMap<String, (oneshot::Sender<()>, tokio::task::JoinHandle<()>)> = HashMap::new();
    loop {
        let event = tokio::select! {
            event = events.recv() => event,
            _ = tokio::signal::ctrl_c() => {
                say("收工：停掉進行中的對局並回報作廢");
                for (stop, task) in std::mem::take(&mut running).into_values() {
                    drop(stop);
                    let _ = tokio::time::timeout(Duration::from_secs(20), task).await;
                }
                return Ok(());
            }
        };
        match event {
            None => return Err("和配對伺服器的連線已經結束".into()),
            Some(HostEvent::Refused(error)) => return Err(format!("配對伺服器不接受這台主機：{error}").into()),
            Some(HostEvent::Cancel { match_id }) => {
                say(format_args!("{match_id}：配對系統取消"));
                running.remove(&match_id);
            }
            Some(HostEvent::Launch(launch)) => {
                running.retain(|_, (_, task)| !task.is_finished());
                let (stop, stopped) = oneshot::channel();
                let id = launch.match_id.clone();
                let task = tokio::spawn(play(host.clone(), launch, options.settings.clone(), stopped));
                running.insert(id, (stop, task));
            }
        }
    }
}

/// 一場的處理結果。
enum End {
    Reported(std::result::Result<(), erps_client::Error>),
    Report(Outcome, Vec<String>, String),
    Reject(String),
    /// erps 已經不要這一場了，不用再說什麼。
    Dropped(String),
}

async fn play(host: Host, launch: Launch, settings: Settings, stopped: oneshot::Receiver<()>) {
    let id = launch.match_id.clone();
    let people: Vec<_> = launch.teams.iter().map(|team| team.players.len()).collect();
    say(format_args!("{id}：開局，兩隊真人 {people:?}"));
    let sent = match run(&host, &launch, &settings, stopped).await {
        End::Reported(sent) => sent,
        End::Report(outcome, leavers, why) => {
            say(format_args!("{id}：{outcome:?}，離開的人 {}{why}", leavers.len()));
            host.report(&id, outcome, leavers).await
        }
        End::Reject(why) => {
            say(format_args!("{id}：開不起來：{why}"));
            host.reject(&id, &why).await
        }
        End::Dropped(why) => {
            say(format_args!("{id}：{why}"));
            Ok(())
        }
    };
    match sent {
        Ok(()) => say(format_args!("{id}：結束")),
        Err(error) => say(format_args!("{id}：配對伺服器不收這個結果：{error}")),
    }
}

async fn run(host: &Host, launch: &Launch, settings: &Settings, mut stopped: oneshot::Receiver<()>) -> End {
    let mut flow = match Flow::start(settings, launch) {
        Ok(flow) => flow,
        Err(error) => return End::Reject(error.to_string()),
    };
    let mut opened = false;
    loop {
        let event = tokio::select! {
            event = flow.next() => event,
            // 取消，或代理要收工。
            _ = &mut stopped => {
                flow.stop().await;
                return if opened { End::Report(Outcome::NoContest, vec![], "（中途取消）".into()) } else { End::Dropped("還沒開就取消了".into()) };
            }
        };
        match event {
            Some(Event::Selection { endpoint, players } | Event::Match { endpoint, players }) => {
                say(format_args!("{}：{} {endpoint}", launch.match_id, if opened { "對局開好了" } else { "選角房間開好了" }));
                if let Err(error) = host.publish(&launch.match_id, &endpoint, players).await {
                    flow.stop().await;
                    return End::Dropped(format!("配對伺服器已經不要這一場：{error}"));
                }
                opened = true;
            }
            Some(Event::Finished { outcome, team, leavers, reason }) => {
                // 先回報，評分才不必等後端收完；後端自己再過幾秒會關。
                let (outcome, why) = (outcome.with(team), reason.map(|reason| format!("（{reason}）")).unwrap_or_default());
                say(format_args!("{}：{outcome:?}，離開的人 {}{why}", launch.match_id, leavers.len()));
                let sent = host.report(&launch.match_id, outcome, leavers).await;
                flow.wait().await;
                return End::Reported(sent);
            }
            Some(Event::Rejected { reason }) => return End::Reject(reason),
            None if opened => return End::Report(Outcome::NoContest, vec![], format!("（流程中斷，見 {}）", flow.folder().display())),
            None => return End::Reject(format!("流程沒有開起來，見 {}", flow.folder().display())),
        }
    }
}
