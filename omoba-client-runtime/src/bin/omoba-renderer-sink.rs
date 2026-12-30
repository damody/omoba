//! 量測用：代替畫面端連上用戶端，收下所有畫面資料並回報用掉了，什麼都不畫。
//!   omoba-renderer-sink 位址:玩家:隊伍 ...
//! 第一個目標再加上連招檔時，替那位玩家照時間按鍵，印出每一招從按下到畫面資料裡放出來隔多久：
//!   omoba-renderer-sink --combo 連招檔 位址:玩家:隊伍 ...
//! 連招檔一行一招：毫秒 ability|item|move 編號或道具名 unit|point|past 名稱。`past` 是越過目標 250，`move` 是走過去。
//! 每位玩家的畫面上看到誰開始前搖、結束或取消、放招，也各印一行「SIGN」，時間從程式開始算，和按鍵同一個鐘。
use omoba_client_runtime::presentation_bridge::{read_envelope, write_envelope};
use omoba_core::game_proto::{
    renderer_input::Intent, renderer_ipc_envelope::Payload, MoveToIntent, AbilityCastIntent, AbilityUpgradeIntent, AttackTargetIntent, HoldPosition, ItemUseIntent,
    RendererConsumed, RendererInput, RendererIpcEnvelope, RendererReady, ShowcaseResetHero, TeamPresentationSnapshot,
};
use omoba_core::renderer_protocol::{PRESENTATION_MAGIC, PRESENTATION_PROTOCOL_VERSION};
use omoba_core::runtime::{decode_demo_render_state, DEMO_RENDER_COMPONENT_SCHEMA_ID, DISCLOSED_PROPERTY_COMPONENT_SCHEMA_ID};
use std::time::{Duration, Instant};
use tokio::sync::mpsc;

#[derive(Clone)]
struct Press { at_ms: u64, item: bool, walk: bool, key: String, aim: String, name: String }

/// Cooldowns are long: one round a match.
const ROUNDS: u32 = 1;
const ROUND: Duration = Duration::from_millis(4500);

/// What the pressed player's screen shows.
#[derive(Default)]
struct Seen { tick: u64, view: u64, me: Option<[i64; 2]>, foe: Option<(u64, [i64; 2])>, abilities: Vec<(u32, u32, i64)>, items: Vec<Option<(String, f32)>>, playing: bool }

impl Seen {
    fn read(&mut self, snapshot: &TeamPresentationSnapshot, player: u32, team: u32) {
        self.tick = snapshot.replica_tick;
        self.view = snapshot.view_epoch;
        self.foe = None;
        for entity in &snapshot.entities {
            let part = |schema| entity.components.iter().find(|c| c.schema_id == schema).map(|c| &c.safe_payload[..]);
            let Some(state) = part(DEMO_RENDER_COMPONENT_SCHEMA_ID).and_then(decode_demo_render_state) else { continue; };
            if state.kind != 1 { continue; }
            let at = [state.x_raw, state.y_raw];
            if state.owner_player_id == player {
                self.me = Some(at);
            } else if state.team_id != team {
                let far = |to: [i64; 2]| self.me.map_or(0, |me| (0..2).map(|i| ((to[i] - me[i]) >> 10).pow(2)).sum::<i64>());
                if self.foe.is_none_or(|(_, held)| far(at) < far(held)) { self.foe = Some((entity.render_id, at)); }
            }
        }
        if let Some(bag) = &snapshot.owner_economy {
            self.items = bag.slots.iter().map(|slot| omoba_template_ids::MOBA_ITEM_CATALOG.iter().find(|item| u32::from(item.catalog_id) == slot.catalog_id)
                .map(|item| (item.id.to_string(), slot.cooldown_seconds))).collect();
        }
        if let Some(hud) = &snapshot.moba_hud {
            self.playing = hud.phase == 1;
            if let Some(hero) = &hud.hero { self.abilities = hero.abilities.iter().map(|a| (a.slot, a.level, a.cooldown_raw)).collect(); }
        }
    }
    fn cooling(&self, press: &Press) -> Option<bool> {
        if press.item { self.items.iter().flatten().find(|(id, _)| *id == press.key).map(|(_, left)| *left > 0.0) }
        else { let slot = press.key.parse::<u32>().ok()?; self.abilities.iter().find(|a| a.0 == slot).map(|a| a.2 > 0) }
    }
}

struct Combo {
    list: Vec<Press>, seen: Seen, request: u64, ready_at: Option<Instant>, round: u32, began: Instant, next: usize,
    /// request, press, when it was pressed, the tick shown then
    waiting: Vec<(u64, usize, Instant, u64)>, last: Option<u64>, learned: Instant, held: Instant,
    /// Points put into each slot; a slot that stopped growing is full.
    raised: std::collections::BTreeMap<u32, (u32, u32)>,
}

impl Combo {
    fn new(file: &str) -> Self {
        let list = std::fs::read_to_string(file).expect("combo file").lines().filter(|l| !l.trim().is_empty()).map(|line| {
            let v: Vec<&str> = line.split_whitespace().collect();
            Press { at_ms: v[0].parse().expect("ms"), item: v[1] == "item", walk: v[1] == "move", key: v[2].into(), aim: v[3].into(), name: v[4].into() }
        }).collect();
        Self { list, seen: Seen::default(), request: 1000, ready_at: None, round: 0, began: Instant::now(), next: usize::MAX, waiting: Vec::new(), last: None, learned: Instant::now(), held: Instant::now(), raised: Default::default() }
    }
    fn input(&mut self, player_id: u32, intent: Intent) -> RendererIpcEnvelope {
        self.request += 1;
        wrap(Payload::RendererInput(RendererInput { request_id: self.request, player_id, disclosure_epoch: self.seen.view, intent: Some(intent) }))
    }
    fn close_round(&mut self) {
        for (_, press, ..) in std::mem::take(&mut self.waiting) { println!("COMBO {} {} 沒放出", self.round, self.list[press].name); }
    }
    /// What to press now.
    fn step(&mut self, player: u32) -> Vec<RendererIpcEnvelope> {
        let mut out = Vec::new();
        let now = Instant::now();
        if !self.seen.playing || self.seen.me.is_none() || self.seen.foe.is_none() || self.seen.abilities.is_empty() {
            if now.duration_since(self.learned) > Duration::from_secs(5) {
                self.learned = now;
                println!("COMBO 還在等：開打 {} 自己 {:?} 敵人 {:?} 技能 {:?}", self.seen.playing, self.seen.me, self.seen.foe, self.seen.abilities);
            }
            return out;
        }
        let wants: Vec<u32> = self.list.iter().filter(|p| !p.item && !p.walk).filter_map(|p| p.key.parse().ok()).collect();
        if now.duration_since(self.learned) > Duration::from_millis(120) && self.ready_at.is_none() {
            self.learned = now;
            // Slot by slot until it takes no more: three tries at one level.
            let next = wants.iter().find_map(|slot| {
                let level = self.seen.abilities.iter().find(|a| a.0 == *slot)?.1;
                let (at, tries) = self.raised.get(slot).copied().filter(|(at, _)| *at == level).unwrap_or((level, 0));
                (tries < 3).then_some((*slot, at, tries))
            });
            if let Some((slot, at, tries)) = next {
                self.raised.insert(slot, (at, tries + 1));
                out.push(self.input(player, Intent::AbilityUpgrade(AbilityUpgradeIntent { ability_index: slot })));
                return out;
            }
            println!("COMBO 準備好：技能 {:?} 道具 {:?}", self.seen.abilities, self.seen.items);
            // With attacks to come, before the bystanders are cut down.
            self.ready_at = Some(now + Duration::from_secs(if self.list.iter().any(|press| press.key == "attack") { 7 } else { 12 }));
        }
        if self.ready_at.is_none_or(|at| now < at) && now.duration_since(self.held) > Duration::from_millis(500) {
            // An idle hero walks up to whoever it sees; stay put until the round.
            self.held = now;
            out.push(self.input(player, Intent::HoldPosition(HoldPosition::default())));
            // `OMOBA_CHEATS=cd off;mana on`: typed one by one before the round (a test match only).
            static TYPED: std::sync::atomic::AtomicUsize = std::sync::atomic::AtomicUsize::new(0);
            let lines = std::env::var("OMOBA_CHEATS").unwrap_or_default();
            if self.ready_at.is_some() {
                if let Some(line) = lines.split(';').nth(TYPED.fetch_add(1, std::sync::atomic::Ordering::Relaxed)).filter(|line| !line.is_empty()) {
                    out.push(self.input(player, Intent::Cheat(omoba_core::game_proto::CheatLine { line: line.into() })));
                }
            }
        }
        if self.ready_at.is_none_or(|at| now < at) || self.round > ROUNDS { return out; }
        if self.next == usize::MAX || now.duration_since(self.began) >= ROUND {
            self.close_round();
            self.round += 1;
            if self.round > ROUNDS { println!("COMBO 完"); return out; }
            self.began = now + Duration::from_millis(500);
            self.next = 0;
            self.last = None;
            out.push(self.input(player, Intent::ShowcaseResetHero(ShowcaseResetHero {})));
        }
        while self.next < self.list.len() && now >= self.began + Duration::from_millis(self.list[self.next].at_ms) {
            let press = self.list[self.next].clone();
            let (id, foe) = self.seen.foe.expect("checked");
            let me = self.seen.me.expect("checked");
            let [x, y] = if press.aim == "past" {
                // On top of the target there is no way to aim at it: straight ahead then.
                let gap = if foe == me { [1 << 20, 0] } else { [foe[0] - me[0], foe[1] - me[1]] };
                let long = (((gap[0] >> 10).pow(2) + (gap[1] >> 10).pow(2)) as f64).sqrt().max(1.0);
                [0, 1].map(|i| foe[i] + (gap[i] as f64 / long * 250.0) as i64)
            } else { foe };
            let target_render_id = if press.aim == "unit" { id } else { 0 };
            println!("PRESS {} {} 第 {} 格", clock_ms(), press.name, self.seen.tick);
            if press.key == "attack" {
                let attack = self.input(player, Intent::AttackTarget(AttackTargetIntent { target_render_id: id, queued: false }));
                out.push(attack);
                self.next += 1;
                continue;
            }
            if press.walk {
                let walk = self.input(player, Intent::MoveTo(MoveToIntent { x_raw: x, y_raw: y, queued: false }));
                out.push(walk);
                self.next += 1;
                continue;
            }
            let intent = if press.item {
                let Some(slot) = self.seen.items.iter().position(|v| v.as_ref().is_some_and(|(id, _)| *id == press.key)) else {
                    println!("COMBO {} {} 身上沒有", self.round, press.name);
                    self.next += 1;
                    continue;
                };
                let point = (press.aim != "unit").then_some([x, y]);
                Intent::ItemUse(ItemUseIntent { item_slot: slot as u32, target_render_id, x_raw: x, y_raw: y,
                    explicit_x_raw: point.map(|p| p[0]), explicit_y_raw: point.map(|p| p[1]) })
            } else {
                Intent::AbilityCast(AbilityCastIntent { ability_index: press.key.parse().expect("slot"), target_render_id, x_raw: x, y_raw: y, end_x_raw: None, end_y_raw: None })
            };
            if self.seen.cooling(&press) == Some(true) { println!("COMBO {} {} 按下時還在冷卻", self.round, press.name); }
            let sent = self.input(player, intent);
            self.waiting.push((self.request, self.next, now, self.seen.tick));
            out.push(sent);
            self.next += 1;
        }
        out
    }
    fn shown(&mut self) {
        let now = Instant::now();
        let (seen, list, round, last) = (&self.seen, &self.list, self.round, &mut self.last);
        self.waiting.retain(|(_, press, at, tick)| {
            if seen.cooling(&list[*press]) != Some(true) { return true; }
            println!("COMBO {round} {} 按下→看到放出 {} ms（{} 格）；離上一招 {} 格", list[*press].name, now.duration_since(*at).as_millis(),
                seen.tick - tick, last.map_or("-".into(), |before: u64| (seen.tick - before).to_string()));
            *last = Some(seen.tick);
            false
        });
    }
}

fn clock_ms() -> u128 {
    static START: std::sync::OnceLock<Instant> = std::sync::OnceLock::new();
    START.get_or_init(Instant::now).elapsed().as_millis()
}

/// Prints who is seen to begin or end a windup, or to cast.
fn signs((winding, health): &mut (std::collections::BTreeSet<u64>, std::collections::HashMap<u64, i64>), snapshot: &TeamPresentationSnapshot, player: u32) {
    use omoba_core::runtime::{buff_visual_state::{BuffVisualSnapshot, SCHEMA_ID}, presentation_cue::PresentationCue};
    let id = omoba_template_ids::buff_by_name("cast_preparation").map(|id| id.raw());
    let now: std::collections::BTreeSet<u64> = snapshot.entities.iter().filter(|entity| entity.components.iter()
        .any(|part| part.schema_id == SCHEMA_ID && BuffVisualSnapshot::decode(&part.safe_payload)
            .is_some_and(|state| state.buffs.0.iter().any(|row| Some(row.0) == id)))).map(|entity| entity.render_id).collect();
    let at = clock_ms();
    for unit in now.difference(winding) { println!("SIGN {at} p{player} {unit} start"); }
    for unit in winding.difference(&now) { println!("SIGN {at} p{player} {unit} end"); }
    for effect in &snapshot.effects {
        match PresentationCue::decode(&effect.safe_payload) {
            Some(PresentationCue::Ability(cue)) => println!("SIGN {at} p{player} {} cast", cue.caster_id),
            Some(PresentationCue::DamageTypes(cue)) => println!("SIGN {at} p{player} {} hit {:?}{}", cue.target_id, cue.amounts,
                if snapshot.entities.iter().any(|entity| entity.render_id == cue.target_id) { "" } else { " gone" }),
            _ => {}
        }
    }
    *winding = now;
    for entity in &snapshot.entities {
        let Some(bytes) = entity.components.iter().find(|part| part.schema_id == DISCLOSED_PROPERTY_COMPONENT_SCHEMA_ID).and_then(|part| part.safe_payload.get(..8)) else { continue };
        let hp = i64::from_be_bytes(bytes.try_into().expect("eight bytes")) >> 10;
        // 回血不算，只看被打。
        if let Some(lost) = health.insert(entity.render_id, hp).map(|old| old - hp).filter(|lost| *lost > 5) { println!("SIGN {at} p{player} {} hp -{lost}", entity.render_id); }
    }
}

fn wrap(payload: Payload) -> RendererIpcEnvelope {
    RendererIpcEnvelope { magic: PRESENTATION_MAGIC, protocol_version: PRESENTATION_PROTOCOL_VERSION, sequence: 0, payload: Some(payload) }
}

async fn sink(target: String, combo: Option<String>, watch: bool) {
    let mut winding = Default::default();
    let mut parts = target.rsplitn(3, ':');
    let team_id = parts.next().and_then(|v| v.parse().ok()).expect("team");
    let player_id = parts.next().and_then(|v| v.parse().ok()).expect("player");
    let address = parts.next().expect("address");
    let mut combo = combo.map(|file| Combo::new(&file));
    loop {
        let Ok(stream) = tokio::net::TcpStream::connect(address).await else {
            tokio::time::sleep(Duration::from_millis(100)).await;
            continue;
        };
        let _ = stream.set_nodelay(true);
        let (mut reader, mut writer) = stream.into_split();
        let ready = RendererReady { latest_snapshot_sequence: 0, player_id, team_id };
        if write_envelope(&mut writer, &wrap(Payload::RendererReady(ready))).await.is_err() { continue; }
        // Reading on its own: a frame half read must not be dropped for a key press.
        let (tx, mut rx) = mpsc::unbounded_channel();
        let reading = tokio::spawn(async move {
            loop {
                let got = read_envelope(&mut reader).await;
                let failed = got.is_err();
                if tx.send(got).is_err() || failed { return; }
            }
        });
        let mut keys = tokio::time::interval(Duration::from_millis(2));
        let why = 'link: loop {
            tokio::select! {
                got = rx.recv() => match got {
                    Some(Ok(RendererIpcEnvelope { payload: Some(Payload::Snapshot(snapshot)), sequence, .. })) => {
                        if watch { signs(&mut winding, &snapshot, player_id); }
                        if let Some(combo) = &mut combo { combo.seen.read(&snapshot, player_id, team_id); combo.shown(); }
                        let used = RendererConsumed { snapshot_sequence: sequence };
                        if let Err(error) = write_envelope(&mut writer, &wrap(Payload::RendererConsumed(used))).await { break error.to_string(); }
                    }
                    Some(Ok(RendererIpcEnvelope { payload: Some(Payload::CriticalInputResult(result)), .. })) => {
                        if let Some(combo) = &mut combo {
                            if let Some((_, press, at, _)) = combo.waiting.iter().find(|row| row.0 == result.request_id) {
                                println!("COMBO {} {} 回覆 {}（{} ms）", combo.round, combo.list[*press].name, result.result_code, at.elapsed().as_millis());
                            }
                        }
                    }
                    Some(Ok(_)) => {}
                    Some(Err(error)) => break error.to_string(),
                    None => break "closed".into(),
                },
                _ = keys.tick(), if combo.is_some() => {
                    for input in combo.as_mut().expect("combo").step(player_id) {
                        if let Err(error) = write_envelope(&mut writer, &input).await { break 'link error.to_string(); }
                    }
                }
            }
        };
        reading.abort();
        eprintln!("player {player_id}: {why}");
        tokio::time::sleep(Duration::from_millis(100)).await;
    }
}

#[tokio::main]
async fn main() {
    let mut args: Vec<String> = std::env::args().skip(1).collect();
    let mut combo = (args.first().map(String::as_str) == Some("--combo")).then(|| { args.remove(0); args.remove(0) });
    let watch = combo.is_some();
    let all: Vec<_> = args.into_iter().map(|target| tokio::spawn(sink(target, combo.take(), watch))).collect();
    for one in all { let _ = one.await; }
}
