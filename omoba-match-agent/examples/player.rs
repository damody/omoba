//! 測試用的玩家：按配對、自動同意，把兩次拿到的憑證寫成檔案，打完印出評分變化。
//! 正式的大廳由 om-game 做；這支只用來在沒有大廳的情況下走完整條流程。
//!
//! 用法：player <erps 位址> <這位玩家的密碼> <輸出資料夾>
use erps_client::{Client, ConnectOptions, Event, QueueMode};
use std::path::Path;
use std::time::Instant;
use tokio::time::{interval, Duration};

type Result<T> = std::result::Result<T, Box<dyn std::error::Error>>;

/// 憑證的 scope 決定檔名：selection-room-link.json、match-entry.json。
fn save(folder: &Path, token: &str) -> Result<String> {
    let scope = serde_json::from_str::<serde_json::Value>(token)?["scope"].as_str().ok_or("憑證沒有 scope")?.to_owned();
    let partial = folder.join("token.partial");
    std::fs::write(&partial, token)?;
    std::fs::rename(partial, folder.join(format!("{scope}.json")))?;
    Ok(scope)
}

#[tokio::main]
async fn main() -> Result<()> {
    let args: Vec<_> = std::env::args().skip(1).collect();
    let [erps, secret, folder] = args.as_slice() else { return Err("用法：player <erps 位址> <密碼> <輸出資料夾>".into()) };
    let folder = Path::new(folder);
    std::fs::create_dir_all(folder)?;
    let started = Instant::now();
    let say = |text: String| println!("[{:6.1}s] {text}", started.elapsed().as_secs_f64());
    let mut client = Client::connect(ConnectOptions::plaintext_loopback(erps, secret)).await?;
    let mut events = client.events().await?;
    let state = client.get_state().await?;
    let before = state.profile.as_ref().map_or(0, |me| me.rating_five_v_five);
    if state.match_id.is_none() {
        let (id, revision) = match state.party {
            Some(party) => (party.id, party.revision),
            None => {
                let party = client.create_party("Player").await?;
                (party.entity_id, party.revision)
            }
        };
        // 上一次的隊伍可能還卡在剛作廢的對局裡，過一下就好。
        let mut tries = 0;
        while let Err(error) = client.enqueue(id.clone(), revision, QueueMode::FiveVsFive, ["tw".to_owned()]).await {
            tries += 1;
            if tries > 20 {
                return Err(error.into());
            }
            tokio::time::sleep(Duration::from_secs(1)).await;
        }
        say(format!("開始配對，評分 {before}"));
    }
    let (mut joined, mut tick) = (false, interval(Duration::from_secs(2)));
    loop {
        tokio::select! {
            event = tokio_stream::StreamExt::next(&mut events) => match event {
                None => return Err("配對伺服器關閉了".into()),
                Some(Ok(Event::Proposal { proposal_id, .. })) => {
                    say("找到對局，同意".into());
                    client.accept_match(proposal_id).await?;
                }
                Some(Ok(Event::Matched { endpoint, connection_token, bots, .. })) => {
                    let scope = save(folder, &connection_token)?;
                    say(format!("收到 {scope}：{endpoint}，機器人 {} 個", bots.iter().map(Vec::len).sum::<usize>()));
                    joined = true;
                }
                Some(Ok(_)) => {}
                Some(Err(error)) => say(format!("連線問題：{error}")),
            },
            _ = tick.tick() => if joined {
                let state = client.get_state().await?;
                if state.match_id.is_none() {
                    let after = state.profile.as_ref().map_or(0, |me| me.rating_five_v_five);
                    say(format!("對局結束，評分 {before} → {after}"));
                    return Ok(());
                }
            }
        }
    }
}
