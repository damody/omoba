//! 對局代理：常駐在開局的那台機器上，連著配對伺服器 erps。每收到一場，就開一支
//! `scripts/matched_match.lua`（選角房間 → 後端 → 結果），把它的進度轉給 erps。
//!
//! 不影響玩家的小事自己處理；開不起來就請 erps 換一台，打到一半壞掉就回報作廢，不會讓人平白輸掉。

mod flow;
mod network;
mod records;

use erps_client::host::{Host, HostEvent, HostOptions, Launch, Outcome};
use erps_client::ConnectOptions;
use flow::{Event, Flow, Settings};
use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::sync::Arc;
use std::time::{Duration, Instant};
use tokio::sync::{oneshot, Mutex};

type Result<T> = std::result::Result<T, Box<dyn std::error::Error + Send + Sync>>;

const USAGE: &str = "用法：omoba-match-agent [--erps http://127.0.0.1:50051] [--region tw] [--matches 1] [--class 等級]
    [--root repo根目錄] [--runs 輸出資料夾] [--recipe 配方] [--bind 127.0.0.1|lan|區網IP] [--selection-seconds 90] [--profile release|debug]
    [--erps-ca 憑證檔.pem] [--keep-logs]

金鑰放在環境變數 OMOBA_HOST_SECRET（對應 erps 的 ERPS_SERVER_AUTH_TOKEN_MAP）。
--erps 用 https:// 時走加密連線；明文只能連本機。
--matches 是同時最多幾場；本機目前的規則是所有局合計最多 4 場。
--erps-ca 是自簽憑證的配對伺服器用的根憑證，要搭配 https://。
--bind 是選角房與對局開在哪個位址，預設 127.0.0.1，只有這台電腦連得到。給 lan 就自動用這台的區網位址，
同一個區網的手機與電腦都連得到；不接受外網位址。選角與對局的連線沒有加密，只在信任的區網使用。
每場用一段 100 個埠，從 42000 起：+0 是對局（UDP），+80 是選角（TCP）。Windows 防火牆要自己放行。
每場的紀錄在 --runs（預設 target/matched），滿 3 天或超過 200 場就刪，每小時清一次。
--keep-logs（或環境變數 OMOBA_KEEP_LOGS=1）是除錯用：這次開的場次都不自動刪。";

struct Options {
    erps: String,
    erps_ca: Option<Vec<u8>>,
    region: String,
    class: String,
    matches: u32,
    settings: Settings,
}

fn options(mut args: impl Iterator<Item = String>) -> std::result::Result<Options, String> {
    let mut root = PathBuf::from(".");
    let (mut erps, mut region, mut class, mut matches) = ("http://127.0.0.1:50051".to_owned(), "tw".to_owned(), String::new(), 1);
    let (mut runs, mut bind, mut extra) = (None, "127.0.0.1".to_owned(), Vec::new());
    let (mut erps_ca, mut keep) = (None, std::env::var(records::KEEP_ENV).is_ok_and(|value| value == "1"));
    while let Some(key) = args.next() {
        let mut value = || args.next().ok_or_else(|| format!("{key} 需要一個值"));
        match key.as_str() {
            "--erps" => erps = value()?,
            "--erps-ca" => {
                let file = value()?;
                erps_ca = Some(std::fs::read(&file).map_err(|error| format!("讀不到 --erps-ca {file}：{error}"))?);
            }
            "--region" => region = value()?,
            "--class" => class = value()?,
            "--matches" => matches = value()?.parse().ok().filter(|n| *n > 0).ok_or("--matches 要是正整數")?,
            "--root" => root = value()?.into(),
            "--runs" => runs = Some(PathBuf::from(value()?)),
            "--bind" => bind = value()?,
            "--keep-logs" => keep = true,
            "--recipe" | "--selection-seconds" | "--profile" => {
                let given = value()?;
                extra.extend([key, given]);
            }
            _ => return Err(format!("不認得的參數：{key}\n\n{USAGE}")),
        }
    }
    if erps_ca.is_some() && !erps.starts_with("https://") {
        return Err("--erps-ca 要搭配 https:// 的 --erps".into());
    }
    let bind = network::bind_address(&bind)?.to_string();
    let root = std::path::absolute(&root).map_err(|e| e.to_string())?;
    let lua = root.join("tools/lua/lua.exe");
    if !lua.is_file() {
        return Err(format!("找不到 {}；--root 要指向 repo 根目錄", lua.display()));
    }
    let runs = std::path::absolute(runs.unwrap_or_else(|| root.join("target/matched"))).map_err(|e| e.to_string())?;
    let settings = Settings { lua, script: root.join("scripts/matched_match.lua"), root, runs, bind, keep, extra };
    Ok(Options { erps, erps_ca, region, class, matches, settings })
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
        Some(rest) => {
            let domain = rest.split([':', '/']).next().unwrap_or_default();
            match options.erps_ca {
                Some(ca) => ConnectOptions::tls_with_ca(&options.erps, secret, domain, ca),
                None => ConnectOptions::tls(&options.erps, secret, domain),
            }
        }
        None => ConnectOptions::plaintext_loopback(&options.erps, secret),
    };
    tokio::spawn(records::keep_clean(options.settings.runs.clone()));
    // 玩家只會配到同一版的主機，所以登記時就要說清楚。
    let mut flow = Flow::standby(&options.settings)?;
    let waiting = Instant::now();
    let version = loop {
        if let Some((_, version)) = flow.seen() {
            break version;
        }
        if flow.ended() || waiting.elapsed() > Duration::from_secs(60) {
            flow.stop().await;
            return Err(format!("準備對局的流程開不起來；見 {}", flow.folder().display()).into());
        }
        tokio::time::sleep(Duration::from_millis(100)).await;
    };
    let mut host = HostOptions::five_v_five(connection.with_game_version(&version), server_id(&options.settings.runs)?, &options.region, format!("{}:0", options.settings.bind), options.matches);
    host.server_class = options.class;
    let (host, mut events) = match Host::connect(host).await {
        Ok(connected) => connected,
        Err(error) => {
            flow.stop().await;
            return Err(error.into());
        }
    };
    say(format_args!("已連上 {}，遊戲版本 {version}，同時最多 {} 場，等配對", options.erps, options.matches));
    let bind = &options.settings.bind;
    if !bind.starts_with("127.") {
        say(format_args!("選角房與對局對區網開放：{bind}。別台連不上時，先看 Windows 防火牆有沒有放行"));
    }

    let standby = Arc::new(Mutex::new(Standby { flow: Some(flow), ..Default::default() }));
    let (outdated, mut changed) = oneshot::channel();
    tokio::spawn(keep_ready(host.clone(), options.settings.clone(), standby.clone(), version, outdated));

    // 丟掉 sender 就是要那一場停下來。
    let mut running: HashMap<String, (oneshot::Sender<()>, tokio::task::JoinHandle<()>)> = HashMap::new();
    // 這台換上的另一個遊戲版本。登記的是舊的，所以手上的打完就結束。
    let mut newer = None;
    loop {
        let event = tokio::select! {
            event = events.recv() => event,
            Ok(version) = &mut changed, if newer.is_none() => {
                say(format_args!("這台的遊戲換成 {version} 了，不再接新的對局"));
                newer = Some(version);
                continue;
            }
            () = tokio::time::sleep(Duration::from_secs(1)), if newer.is_some() => {
                running.retain(|_, (_, task)| !task.is_finished());
                if running.is_empty() {
                    return Err("遊戲版本換了，手上的對局也都結束了；請重新啟動對局代理".into());
                }
                continue;
            }
            _ = tokio::signal::ctrl_c() => {
                say("收工：停掉進行中的對局並回報作廢");
                for (stop, task) in std::mem::take(&mut running).into_values() {
                    drop(stop);
                    let _ = tokio::time::timeout(Duration::from_secs(20), task).await;
                }
                let mut standby = standby.lock().await;
                if let Some(mut flow) = standby.flow.take() {
                    flow.stop().await;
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
            Some(HostEvent::Launch(launch)) if newer.is_some() => {
                // 還沒聽到「沒有空位」之前派來的。
                let host = host.clone();
                tokio::spawn(async move { host.reject(&launch.match_id, "game version changed").await });
            }
            Some(HostEvent::Launch(launch)) => {
                running.retain(|_, (_, task)| !task.is_finished());
                let (stop, stopped) = oneshot::channel();
                let id = launch.match_id.clone();
                let task = tokio::spawn(play(host.clone(), launch, options.settings.clone(), standby.clone(), stopped));
                running.insert(id, (stop, task));
            }
        }
    }
}

/// 待命的流程，以及它看到的空位數。
#[derive(Default)]
struct Standby {
    flow: Option<Flow>,
    free: u32,
    taken: Option<Instant>,
}

/// 隨時備好一支流程，並讓 erps 知道這台現在還能再開幾場：沒有空位時玩家只會繼續排隊，不會白按同意。
async fn keep_ready(host: Host, settings: Settings, standby: Arc<Mutex<Standby>>, version: String, outdated: oneshot::Sender<String>) {
    // 剛開始的一場正需要處理器，晚一點再備下一支。
    const AFTER_LAUNCH: Duration = Duration::from_secs(10);
    let mut retry = Instant::now();
    loop {
        {
            let mut standby = standby.lock().await;
            if standby.flow.as_mut().is_some_and(Flow::ended) {
                let folder = standby.flow.take().map(|flow| flow.folder().display().to_string()).unwrap_or_default();
                say(format_args!("待命的流程自己結束了，30 秒後再試；見 {folder}"));
                standby.free = 0;
                retry = Instant::now() + Duration::from_secs(30);
            }
            let rested = standby.taken.is_none_or(|at| at.elapsed() >= AFTER_LAUNCH);
            if standby.flow.is_none() && rested && Instant::now() >= retry {
                match Flow::standby(&settings) {
                    Ok(flow) => standby.flow = Some(flow),
                    Err(error) => {
                        say(format_args!("待命的流程開不起來：{error}"));
                        retry = Instant::now() + Duration::from_secs(30);
                    }
                }
            }
            if let Some((free, now)) = standby.flow.as_ref().and_then(Flow::seen) {
                if now != version {
                    host.set_free(0);
                    if let Some(mut flow) = standby.flow.take() {
                        flow.stop().await;
                    }
                    let _ = outdated.send(now);
                    return;
                }
                if (free == 0) != (standby.free == 0) {
                    say(if free == 0 { "這台的場次滿了，先不接新的對局" } else { "有空位，可以接對局" });
                }
                standby.free = free;
            }
            host.set_free(standby.free);
        }
        tokio::time::sleep(Duration::from_millis(500)).await;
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

async fn play(host: Host, launch: Launch, settings: Settings, standby: Arc<Mutex<Standby>>, stopped: oneshot::Receiver<()>) {
    let id = launch.match_id.clone();
    let people: Vec<_> = launch.teams.iter().map(|team| team.players.len()).collect();
    say(format_args!("{id}：開局，兩隊真人 {people:?}"));
    let sent = match run(&host, &launch, &settings, &standby, stopped).await {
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

/// 收到配對到選角房間開好，平常 1～2 秒。超過這麼久就記一筆，配對伺服器第一次預設只等 20 秒就會取消。
const SLOW_ROOM: Duration = Duration::from_secs(10);

/// 房間開得慢時的警告；沒開成就說等了多久。
fn slow_room(id: &str, took: Duration, opened: bool, folder: &Path) -> Option<String> {
    (took >= SLOW_ROOM).then(|| {
        let what = if opened { "才開好" } else { "還沒開好就被取消" };
        format!("警告：{id} 的選角房間花了 {:.1} 秒{what}，這台主機可能太忙（平常 1～2 秒）；每一步的時間見 {}", took.as_secs_f64(), folder.join("stdout.log").display())
    })
}

async fn run(host: &Host, launch: &Launch, settings: &Settings, standby: &Mutex<Standby>, mut stopped: oneshot::Receiver<()>) -> End {
    let received = Instant::now();
    let ready = {
        let mut standby = standby.lock().await;
        standby.taken = Some(Instant::now());
        // 這一場馬上會用掉一個空位；下一支待命的流程再看實際的數字。
        standby.free = standby.free.saturating_sub(1);
        host.set_free(standby.free);
        standby.flow.take()
    };
    let started = ready.map_or_else(|| Flow::standby(settings), Ok).and_then(|mut flow| flow.begin(launch).map(|()| flow));
    let mut flow = match started {
        Ok(flow) => flow,
        Err(error) => return End::Reject(error.to_string()),
    };
    let mut opened = false;
    loop {
        let event = tokio::select! {
            event = flow.next() => event,
            // 取消，或代理要收工。
            _ = &mut stopped => {
                if let Some(warning) = (!opened).then(|| slow_room(&launch.match_id, received.elapsed(), false, flow.folder())).flatten() {
                    say(warning);
                }
                flow.stop().await;
                return if opened { End::Report(Outcome::NoContest, vec![], "（中途取消）".into()) } else { End::Dropped("還沒開就取消了".into()) };
            }
        };
        match event {
            Some(Event::Selection { endpoint, players } | Event::Match { endpoint, players }) => {
                say(format_args!("{}：{} {endpoint}", launch.match_id, if opened { "對局開好了" } else { "選角房間開好了" }));
                if let Some(warning) = (!opened).then(|| slow_room(&launch.match_id, received.elapsed(), true, flow.folder())).flatten() {
                    say(warning);
                }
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

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_slow_room_is_reported_with_its_seconds() {
        let folder = Path::new("runs/match-1");
        assert!(slow_room("m", Duration::from_secs(2), true, folder).is_none());
        let late = slow_room("m", Duration::from_millis(44_500), true, folder).unwrap();
        assert!(late.contains("44.5 秒才開好") && late.contains("match-1"), "{late}");
        assert!(slow_room("m", Duration::from_secs(45), false, folder).unwrap().contains("45.0 秒還沒開好就被取消"));
    }
}
