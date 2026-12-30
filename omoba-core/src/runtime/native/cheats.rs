//! 測試局的密技（使用者 2026-12-30：「這個對話視窗也可以用來打字打密技」）。
//!
//! 只有伺服器判斷：開著 [`super::battle_log`]（伺服器設了 `OMOBA_BATTLE_LOG`）的對局才執行，其他對局一律
//! 拒絕並說明原因，前端藏不藏輸入列都一樣。結果寫回下密技的那位玩家的事件視窗（[`super::battle_log::reply`]）。
//!
//! 多半接現有的測試功能（[`ShowcaseConfig`] 平常在開局前設定的那些），其餘的也只是改數值，不另寫規則。
//! 每格一開始就執行（[`begin`]），所以陣亡、暫停、開打前都能下。
use omoba_sim::{Fixed64, Vec2};
use specs::{Entity, World, WorldExt};
use std::collections::BTreeSet;

use super::battle_log;
use super::comp::{BlockedRegions, CProperty, CollisionRadius, GamePause, GameSpeed, Gold, Hero, HeroCommand, HeroCommandQueue, Inventory, ItemEffects, Pos};
use super::moba_match::{raise_hero_level, showcase_reset_hero, MobaMatch, MobaMatchPhase, ShowcaseConfig, ShowcaseCrowd};
use super::rules::world as night;

/// 一行最長多少位元組。
pub const MOST: usize = 96;
/// 收件回報的種類，同 `PlayerInput.cheat` 的編號。
pub const ACTION_KIND: u32 = 32;
/// 一次最多叫多少小兵；整場的量測另外有自己的設定。
const CROWD: u32 = 600;
/// 最快幾倍；再快，一格就會跳過整段出招。
const FASTEST: u32 = 4;

/// 一個密技；輸入列的清單與 `help` 都從這裡來。
#[derive(Debug)]
pub struct Cheat {
    pub name: &'static str,
    /// 後面要接什麼，給人看的；空的是不用接。
    pub args: &'static str,
    pub about: &'static str,
    /// 不接東西也能執行。
    pub bare: bool,
    /// 後面常接的字；[`ITEM`] 換成每件道具、[`PLAYER`] 換成每位玩家。
    pub choices: &'static [&'static str],
}
pub const ITEM: &str = "{item}";
pub const PLAYER: &str = "{player}";

const SWITCH: &[&str] = &["on", "off"];
const fn cheat(name: &'static str, args: &'static str, about: &'static str, bare: bool, choices: &'static [&'static str]) -> Cheat {
    Cheat { name, args, about, bare, choices }
}

pub const CHEATS: &[Cheat] = &[
    cheat("help", "", "列出可以用的密技", true, &[]),
    cheat("level", "等級", "自己升到這一級", false, &["6", "11", "16", "25"]),
    cheat("gold", "數量", "加錢", false, &["1000", "5000", "20000"]),
    cheat("item", "道具", "拿一件道具，不花錢，名稱或代號都可以（合成道具要先有材料）", false, &[ITEM]),
    cheat("cd", "on｜off", "off 是技能、道具、召喚師技能都不用等", false, SWITCH),
    cheat("mana", "on｜off", "on 是魔力一直補滿", false, SWITCH),
    cheat("refill", "on｜off", "自己的血一少就補滿", false, SWITCH),
    cheat("lowhp", "百分比｜off", "自己的血壓在這個比例以下；lowhp 6 30 是壓 6 號玩家", false, &["30", "10", "off"]),
    cheat("tp", "", "瞬移到滑鼠指的地方；tp 6 是到 6 號玩家身邊", true, &[PLAYER]),
    cheat("kill", "玩家", "擊倒這位玩家；不寫是自己", true, &[PLAYER]),
    cheat("revive", "玩家", "馬上復活；不寫是自己", true, &[PLAYER]),
    cheat("hold", "玩家｜off", "讓這位玩家站著不動、不還手；off 是全部放開", false, &[PLAYER, "off"]),
    cheat("reset", "", "清掉自己身上有時限的狀態，和正在做的動作", true, &[]),
    cheat("pause", "on｜off", "暫停；不寫是切換", true, SWITCH),
    cheat("speed", "倍數", "整場加速，1 到 4 倍", false, &["1", "2", "4"]),
    cheat("night", "秒數｜off", "變成夜晚", false, &["60", "off"]),
    cheat("waves", "on｜off", "兵線要不要出兵", false, SWITCH),
    cheat("crowd", "隻數｜off", "兵線上一直補到這麼多小兵，2 到 600", false, &["60", "200", "off"]),
];

impl Cheat {
    pub fn find(name: &str) -> Option<&'static Self> { CHEATS.iter().find(|cheat| cheat.name == name) }

    /// 一行說明：寫法與作用。
    pub fn usage(&self) -> String {
        if self.args.is_empty() { format!("{}：{}", self.name, self.about) } else { format!("{} {}：{}", self.name, self.args, self.about) }
    }
}

/// 下一次改之前一直有效的密技。
#[derive(Default)]
struct Lasting { no_cooldown: BTreeSet<u32>, full_mana: BTreeSet<u32>, held: BTreeSet<u32> }

fn lasting<R>(world: &mut World, act: impl FnOnce(&mut Lasting) -> R) -> R {
    if !world.has_value::<Lasting>() { world.insert(Lasting::default()); }
    act(&mut world.write_resource::<Lasting>())
}

/// 這一格收到的密技。副本（沒有 [`MobaMatch`]）不執行，等伺服器的結果。
#[cfg(feature = "kcp")]
pub(crate) fn begin(world: &mut World) {
    use crate::runtime::PlayerInputEnum;
    if world.try_fetch::<MobaMatch>().is_none() { return; }
    // 留在佇列裡：其他輸入的編號照位置對，拿掉會錯位。
    let lines: Vec<(u32, String)> = world.read_resource::<super::comp::PendingPlayerInputs>().inputs.iter()
        .filter_map(|(player, input)| match &input.action { Some(PlayerInputEnum::Cheat(cheat)) => Some((*player, cheat.line.clone())), _ => None }).collect();
    for (player, line) in lines { run(world, player, &line); }
    // 定住之前就下好的攻擊命令：這一格才輪到，或原本在排隊。
    for player in world.try_fetch::<Lasting>().map(|on| on.held.clone()).unwrap_or_default() {
        let Some(hero) = hero_of(world, player) else { continue };
        let attacking = world.read_storage::<HeroCommandQueue>().get(hero)
            .is_some_and(|queue| matches!(queue.active, Some(HeroCommand::AttackTarget { .. } | HeroCommand::AttackMove { .. })));
        if attacking { stop(world, hero); }
    }
}

/// 每格最後：不用等冷卻的、魔力補滿的。
pub(crate) fn keep(world: &mut World) {
    let Some((no_cooldown, full_mana)) = world.try_fetch::<Lasting>().map(|on| (on.no_cooldown.clone(), on.full_mana.clone())) else { return };
    for player in no_cooldown {
        world.write_resource::<MobaMatch>().clear_summoner_cooldowns(player);
        let Some(hero) = hero_of(world, player) else { continue };
        let ready: Vec<String> = world.write_storage::<Hero>().get_mut(hero).map(|hero| {
            let mut ready: BTreeSet<String> = hero.ability_cooldowns.keys().cloned().collect();
            for id in &ready { hero.start_cooldown(id, Fixed64::ZERO); }
            for (id, state) in &mut hero.ability_charges {
                if state.charges < state.max { (state.charges, state.remaining) = (state.max, Fixed64::ZERO); ready.insert(id.clone()); }
            }
            ready.into_iter().collect()
        }).unwrap_or_default();
        for id in ready { super::game_processor::ScriptedCooldowns::record(world, hero, &id); }
        if let Some(inventory) = world.write_storage::<Inventory>().get_mut(hero) {
            inventory.slots.iter_mut().flatten().for_each(|item| item.cooldown_remaining = 0.0);
        }
    }
    for player in full_mana {
        if let Some(hero) = hero_of(world, player) {
            super::unit_mana::with_pool_mut(world, hero, |pool| { let _ = pool.restore(pool.maximum()); });
        }
    }
}

/// 用 `hold` 定住的玩家，電腦或真人，下的命令一律不收；只有站好和被推開後走回原地可以。
#[cfg(feature = "kcp")]
pub fn held_back(world: &World, state: &MobaMatch, player: u32, input: &crate::runtime::PlayerInput) -> bool {
    use crate::runtime::PlayerInputEnum as I;
    if !world.try_fetch::<Lasting>().is_some_and(|on| on.held.contains(&player)) { return false; }
    match &input.action {
        Some(I::Cheat(_) | I::HoldPosition(_)) => false,
        Some(I::MoveTo(to)) => {
            let place = state.config.showcase.as_ref().and_then(|stage| stage.placements.get(&player));
            !to.target.as_ref().zip(place).is_some_and(|(to, [x, y])| (to.x, to.y) == (x * 1024, y * 1024))
        }
        _ => true,
    }
}

/// 收件回報裡只有那一行字，不帶單位。
pub(crate) fn validate_ack(value: &crate::game_proto::TeamAcceptedInput) -> Result<(), &'static str> {
    use prost::Message;
    let line = crate::game_proto::PlayerInput::decode(value.sanitized_payload.as_slice()).ok().and_then(|input| match input.action {
        Some(crate::game_proto::player_input::Action::Cheat(cheat)) => Some(cheat.line), _ => None });
    if value.player_id != 0 && value.input_id != 0 && value.actor.is_none() && value.target.is_none() && line.is_some_and(|line| line.len() <= MOST) {
        Ok(())
    } else { Err("CHEAT_ACK") }
}

/// 這位玩家活著的英雄。
fn hero_of(world: &World, player: u32) -> Option<Entity> {
    let hero = world.read_resource::<MobaMatch>().heroes.iter().find(|slot| slot.player_id == player)?.entity?;
    world.read_storage::<CProperty>().get(hero).is_some_and(|property| property.hp > Fixed64::ZERO).then_some(hero)
}

/// 執行一行密技，把結果告訴下的人。
fn run(world: &mut World, player: u32, line: &str) {
    let line = line.trim().trim_start_matches(['/', '-']).trim();
    battle_log::reply(world, player, format!("＞ {line}"));
    if !battle_log::on(world) {
        log::warn!("cheat refused pid={player}: not a test match");
        battle_log::reply(world, player, "不行：密技只在測試局有效".into());
        return;
    }
    log::info!("cheat pid={player} line={line:?}");
    let mut words = line.split_whitespace();
    let name = words.next().unwrap_or_default().to_lowercase();
    if name == "help" || name.is_empty() {
        CHEATS.iter().for_each(|cheat| battle_log::reply(world, player, cheat.usage()));
        return;
    }
    let over = matches!(world.read_resource::<MobaMatch>().phase, MobaMatchPhase::Finished { .. });
    let result = if over {
        Err("這一場已經結束".into())
    } else { carry_out(world, player, &name, &words.collect::<Vec<_>>()) };
    battle_log::reply(world, player, match result {
        Ok(text) => format!("好了：{text}"),
        Err(text) => format!("不行：{text}"),
    });
}

fn carry_out(world: &mut World, player: u32, name: &str, rest: &[&str]) -> Result<String, String> {
    const DOWN: &str = "你的英雄倒下了，先打 revive";
    let hero = hero_of(world, player).ok_or(DOWN);
    match (name, rest) {
        ("level", [level]) => raise(world, hero?, whole(level, 1, 25)? as i32),
        ("gold", [amount]) => {
            let amount = whole(amount, 1, 100_000)?;
            let now = { let world = &*world; world.write_resource::<MobaMatch>().add_gold(world, player, amount as i32) }.ok_or(DOWN)?;
            Ok(format!("加了 {amount}，現在有 {now}"))
        }
        ("item", [_, ..]) => item(world, hero?, &rest.join(" ")),
        ("cd", [state]) => on_off(state).map(|on| {
            lasting(world, |lasting| if on { lasting.no_cooldown.remove(&player) } else { lasting.no_cooldown.insert(player) });
            if on { "照常要等冷卻" } else { "技能和道具都不用等冷卻" }.into()
        }),
        ("mana", ["on"]) if world.read_storage::<Hero>().get(hero.clone()?).is_none_or(|hero| hero.mana_pool.is_none()) => Err("這一場的英雄不用魔力".into()),
        ("mana", [state]) => on_off(state).map(|on| {
            lasting(world, |lasting| if on { lasting.full_mana.insert(player) } else { lasting.full_mana.remove(&player) });
            if on { "魔力會一直補滿" } else { "魔力照常消耗" }.into()
        }),
        ("refill", [state]) => on_off(state).map(|on| {
            stage(world, |stage| if on { stage.refill_players.insert(player) } else { stage.refill_players.remove(&player) });
            if on { "血會一直補滿" } else { "不再補滿血" }.into()
        }),
        ("lowhp", [share]) => low_hp(world, player, share),
        ("lowhp", [who, share]) => { let who = known(world, who)?; low_hp(world, who, share) }
        ("tp", []) => Err("滑鼠要指在地上，不能停在介面上".into()),
        ("tp", [who]) => {
            let who = known(world, who)?;
            let there = hero_of(world, who).ok_or_else(|| format!("{who} 號玩家倒下了"))?;
            let at = world.read_storage::<Pos>().get(there).ok_or("找不到位置")?.0;
            teleport(world, hero?, at)
        }
        ("tp", [x, y]) => {
            let near = |text: &str| text.parse::<i32>().ok().filter(|value| value.abs() <= 100_000).ok_or_else(|| format!("「{text}」不是座標"));
            teleport(world, hero?, Vec2::new(Fixed64::from_i32(near(x)?), Fixed64::from_i32(near(y)?)))
        }
        ("kill", who @ ([] | [_])) => {
            let who = who.first().map_or(Ok(player), |who| known(world, who))?;
            let target = hero_of(world, who).ok_or_else(|| format!("{who} 號玩家已經倒下了"))?;
            if let Some(property) = world.write_storage::<CProperty>().get_mut(target) { property.hp = Fixed64::ZERO; }
            Ok(format!("{who} 號玩家倒下了"))
        }
        ("revive", who @ ([] | [_])) => {
            let who = who.first().map_or(Ok(player), |who| known(world, who))?;
            match world.write_resource::<MobaMatch>().revive_now(who) {
                Some(true) => Ok(format!("{who} 號玩家復活了")),
                _ => Err(format!("{who} 號玩家還活著")),
            }
        }
        ("hold", ["off"]) => {
            let held = lasting(world, |lasting| std::mem::take(&mut lasting.held));
            for who in &held { world.write_resource::<MobaMatch>().hold_still(*who, None); }
            Ok("都放開了".into())
        }
        ("hold", [who]) => {
            let who = known(world, who)?;
            if who == player { return Err("不能定住自己".into()); }
            let target = hero_of(world, who).ok_or_else(|| format!("{who} 號玩家倒下了"))?;
            let at = world.read_storage::<Pos>().get(target).ok_or("找不到位置")?.0;
            stop(world, target);
            world.write_resource::<MobaMatch>().hold_still(who, Some(at));
            lasting(world, |lasting| lasting.held.insert(who));
            Ok(format!("{who} 號玩家站著不動了"))
        }
        ("reset", []) => {
            let hero = hero?;
            stage(world, |_| ());
            if showcase_reset_hero(world, hero) { Ok("已清掉有時限的狀態".into()) } else { Err("現在不能重置".into()) }
        }
        ("pause", state @ ([] | [_])) => {
            let was = world.read_resource::<GamePause>().is_paused;
            let on = state.first().map_or(Ok(!was), |state| on_off(state))?;
            world.write_resource::<GamePause>().is_paused = on;
            Ok(if on { "暫停了，再打一次 pause 繼續" } else { "繼續" }.into())
        }
        ("speed", [times]) => {
            let times = whole(times, 1, FASTEST)?;
            world.write_resource::<GameSpeed>().set(times);
            Ok(format!("{times} 倍速"))
        }
        ("night", ["off"]) => { night::end_temporary_night(world); Ok("天亮了".into()) }
        ("night", [secs]) => whole(secs, 1, 7200).map(|secs| {
            night::end_temporary_night(world);
            night::start_temporary_night(world, Fixed64::from_i32(secs as i32));
            format!("夜晚 {secs} 秒")
        }),
        ("waves", [state]) => on_off(state).map(|on| {
            stage(world, |stage| stage.minion_waves = on);
            if on { "兵線照常出兵" } else { "兵線不再出兵" }.into()
        }),
        ("crowd", ["off"]) => { stage(world, |stage| stage.crowd = None); Ok("不再補小兵，場上的會打完為止".into()) }
        ("crowd", [units]) => crowd(world, units),
        _ => Err(Cheat::find(name).map_or_else(|| format!("沒有「{name}」這個密技，打 help 看全部"), |cheat| format!("寫法不對。{}", cheat.usage()))),
    }
}

fn known(world: &World, who: &str) -> Result<u32, String> {
    let who = whole(who, 1, u32::MAX)?;
    if world.read_resource::<MobaMatch>().heroes.iter().any(|slot| slot.player_id == who) { Ok(who) } else { Err(format!("沒有 {who} 號玩家")) }
}

/// 放掉正在做的事。
fn stop(world: &mut World, hero: Entity) {
    super::game_processor::clear_hero_command_queue(world, hero);
    super::cast_windup::cancel(world, hero);
    super::game_processor::interrupt_attack_for_accepted_command(world, hero);
}

fn teleport(world: &mut World, hero: Entity, to: Vec2) -> Result<String, String> {
    let radius = world.read_storage::<CollisionRadius>().get(hero).map_or(Fixed64::ZERO, |radius| radius.0);
    let to = super::blink_landing::clear_space(&world.read_resource::<BlockedRegions>(), to, radius).ok_or("那裡站不下")?;
    stop(world, hero);
    world.write_storage::<Pos>().get_mut(hero).ok_or("找不到位置")?.0 = to;
    Ok(format!("到了 {}, {}", to.x.raw() / 1024, to.y.raw() / 1024))
}

fn whole(text: &str, from: u32, to: u32) -> Result<u32, String> {
    text.parse().ok().filter(|value| (from..=to).contains(value))
        .ok_or_else(|| if to == u32::MAX { format!("「{text}」要是整數") } else { format!("「{text}」要是 {from} 到 {to} 的整數") })
}

fn on_off(text: &str) -> Result<bool, String> {
    match text { "on" => Ok(true), "off" => Ok(false), _ => Err(format!("「{text}」要是 on 或 off")) }
}

/// 改這一場的展示設定；一般測試局原本沒有，就放一份不改變任何規則的。
fn stage<R>(world: &World, act: impl FnOnce(&mut ShowcaseConfig) -> R) -> R {
    let mut state = world.write_resource::<MobaMatch>();
    act(state.config.showcase.get_or_insert_with(ShowcaseConfig::plain))
}

fn raise(world: &mut World, hero: Entity, level: i32) -> Result<String, String> {
    let (before, now) = raise_hero_level(world, hero, level).ok_or("英雄不在場上")?;
    if now > before { Ok(format!("升到 {now} 級")) } else { Err(format!("現在已經 {before} 級，只能往上升")) }
}

fn item(world: &World, hero: Entity, wanted: &str) -> Result<String, String> {
    let row = omoba_template_ids::MOBA_ITEM_CATALOG.iter().find(|row| row.id == wanted || row.name == wanted)
        .ok_or_else(|| format!("沒有「{wanted}」這件道具"))?;
    let registry = world.read_resource::<crate::runtime::ItemRegistry>();
    let mut inventories = world.write_storage::<Inventory>();
    let inventory = inventories.get_mut(hero).ok_or("英雄沒有道具欄")?;
    // 照商店的規則放進去，只是不動自己的錢。
    super::shop::buy_item(&registry, inventory, &mut Gold(i32::MAX), row.id).map_err(|error| {
        use super::shop::ShopError;
        match error {
            ShopError::InventoryFull => "道具欄滿了".into(),
            ShopError::MissingComponent => format!("{} 要先有材料：{}", row.name, registry.get(row.id).map_or_else(String::new, |item|
                item.recipe.iter().map(|id| omoba_template_ids::MOBA_ITEM_CATALOG.iter().find(|row| row.id == id).map_or(&id[..], |row| row.name))
                    .collect::<Vec<_>>().join("、"))),
            other => format!("商店不收這一筆（{other:?}）"),
        }
    })?;
    if let Some(effects) = world.write_storage::<ItemEffects>().get_mut(hero) { effects.dirty = true; }
    Ok(format!("拿到 {}", row.name))
}

fn low_hp(world: &World, player: u32, share: &str) -> Result<String, String> {
    if share == "off" {
        stage(world, |stage| stage.low_hp_players.remove(&player));
        return Ok(format!("{player} 號玩家的血不再壓低"));
    }
    let percent = whole(share, 1, 99)?;
    stage(world, |stage| stage.low_hp_players.insert(player, percent * 10));
    Ok(format!("{player} 號玩家的血壓在 {percent}% 以下"))
}

fn crowd(world: &World, units: &str) -> Result<String, String> {
    let units = whole(units, 2, CROWD)? / 2 * 2;
    stage(world, |stage| stage.crowd = Some(ShowcaseCrowd { units, lanes: Vec::new(), opening: [250, 497], refill: Some([380, 485]),
        mix: Vec::new(), guards: 0, summons: 0 }));
    Ok(format!("兵線上會一直補到 {units} 隻小兵"))
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::runtime::{setup_single_lane_match, SingleLaneConfig, StateInitializer};

    fn fight(test: bool) -> (World, crate::runtime::SimulationDriver, Entity, u32) {
        let mut world = StateInitializer::setup_campaign_ecs_world(&StateInitializer::create_thread_pool());
        setup_single_lane_match(&mut world, SingleLaneConfig { warmup: Fixed64::ZERO, wave_interval: Fixed64::from_i32(1_000_000), ..SingleLaneConfig::default() }).unwrap();
        world.insert(crate::runtime::TowerTemplateRegistry::default());
        world.insert(crate::runtime::ScriptRegistry::new());
        let mut driver = crate::runtime::SimulationDriver::from_world(&mut world, crate::runtime::SimulationTickProfile::Production60Hz).unwrap();
        driver.step(&mut world, []).unwrap();
        if test { battle_log::enable(&mut world, Vec::new()); }
        let (hero, player) = { let state = world.read_resource::<MobaMatch>(); (state.heroes[0].entity.unwrap(), state.heroes[0].player_id) };
        (world, driver, hero, player)
    }

    fn say(world: &mut World, player: u32, line: &str) -> String {
        run(world, player, line);
        let replies = battle_log::take_replies(world);
        assert!(replies.iter().all(|(_, entry)| entry.player == player && battle_log::Entry::decode(&entry.encode()).as_ref() == Some(entry)));
        assert!(replies[0].1.note.starts_with('＞'), "先回聲打了什麼");
        replies[1..].iter().map(|(_, entry)| entry.note.clone()).collect::<Vec<_>>().join("\n")
    }

    #[test]
    fn a_real_match_refuses_every_line_and_changes_nothing() {
        let (mut world, _, hero, player) = fight(false);
        for line in ["help", "level 18", "refill on", "waves off", "night 60"] {
            assert_eq!(say(&mut world, player, line), "不行：密技只在測試局有效");
        }
        assert!(world.read_resource::<MobaMatch>().config.showcase.is_none());
        assert_eq!(world.read_storage::<crate::runtime::comp::Hero>().get(hero).unwrap().level, 1);
    }

    #[test]
    fn a_test_match_runs_them_and_says_what_happened() {
        let (mut world, mut driver, hero, player) = fight(true);
        let level = |world: &World| world.read_storage::<crate::runtime::comp::Hero>().get(hero).unwrap().level;
        assert_eq!(say(&mut world, player, "help").lines().count(), CHEATS.len());
        assert_eq!(say(&mut world, player, "/Level 6"), "好了：升到 6 級");
        assert_eq!(level(&world), 6);
        assert!(say(&mut world, player, "level 3").starts_with("不行：現在已經 6 級"));
        assert!(say(&mut world, player, "level 99").contains("1 到 25"));
        assert!(say(&mut world, player, "level").starts_with("不行：寫法不對。level"));
        assert!(say(&mut world, player, "fly").contains("打 help"));
        assert!(say(&mut world, player, "item 沒有的東西").starts_with("不行：沒有"));
        assert!(say(&mut world, player, "lowhp 99 30").contains("沒有 99 號玩家"));

        assert!(say(&mut world, player, "lowhp 30").starts_with("好了"));
        let health = |world: &World| { let properties = world.read_storage::<CProperty>(); let p = properties.get(hero).unwrap(); (p.hp, p.mhp) };
        driver.step(&mut world, []).unwrap();
        let (hp, most) = health(&world);
        assert!(hp <= most * Fixed64::from_i32(31) / Fixed64::from_i32(100), "{hp:?} {most:?}");
        say(&mut world, player, "lowhp off");
        say(&mut world, player, "refill on");
        driver.step(&mut world, []).unwrap();
        assert_eq!(health(&world).0, most);

        assert_eq!(say(&mut world, player, "night 60"), "好了：夜晚 60 秒");
        let left = |world: &World| night::night_remaining(world, world.read_resource::<MobaMatch>().elapsed);
        assert!(left(&world) > Fixed64::from_i32(59));
        say(&mut world, player, "night off");
        assert_eq!(left(&world), Fixed64::ZERO);
        assert!(world.read_resource::<MobaMatch>().config.showcase.as_ref().unwrap().minion_waves, "照常出兵，除非說不要");
        say(&mut world, player, "waves off");
        assert!(!world.read_resource::<MobaMatch>().config.showcase.as_ref().unwrap().minion_waves);
        assert!(say(&mut world, player, "reset").starts_with("好了"));
    }

    #[test]
    fn items_come_by_name_without_spending_gold() {
        let (mut world, _, hero, player) = fight(true);
        world.insert(crate::runtime::ItemRegistry::generated_moba());
        let gold = world.read_storage::<Gold>().get(hero).unwrap().0;
        let plain = omoba_template_ids::MOBA_ITEM_CATALOG.iter().find(|row| row.name == "雷之卷").unwrap();
        assert_eq!(say(&mut world, player, "item 雷之卷"), "好了：拿到 雷之卷");
        assert!(world.read_storage::<crate::runtime::comp::Inventory>().get(hero).unwrap().find_item(plain.id).is_some());
        assert_eq!(world.read_storage::<Gold>().get(hero).unwrap().0, gold);
    }

    #[test]
    fn every_listed_cheat_is_known_and_says_how_to_write_it() {
        let (mut world, _, _, player) = fight(true);
        for cheat in CHEATS {
            assert!(CHEATS.iter().filter(|other| other.name == cheat.name).count() == 1);
            let answer = say(&mut world, player, &format!("{} x y z", cheat.name));
            if cheat.name != "help" { assert!(answer.starts_with("不行：") && !answer.contains(&format!("沒有「{}」", cheat.name)), "{} {answer}", cheat.name); }
        }
    }

    #[test]
    fn gold_mana_and_cooldowns() {
        let (mut world, mut driver, hero, player) = fight(true);
        let gold = world.read_storage::<Gold>().get(hero).unwrap().0;
        assert!(say(&mut world, player, "gold 5000").contains("加了 5000"));
        assert_eq!(world.read_storage::<Gold>().get(hero).unwrap().0, gold + 5000);

        let ability = world.read_storage::<Hero>().get(hero).unwrap().abilities[0].clone();
        let wait = |world: &World| world.write_storage::<Hero>().get_mut(hero).unwrap().start_cooldown(&ability, Fixed64::from_i32(30));
        let left = |world: &World| world.read_storage::<Hero>().get(hero).unwrap().get_cooldown(&ability);
        wait(&world);
        driver.step(&mut world, []).unwrap();
        assert!(left(&world) > Fixed64::from_i32(29));
        say(&mut world, player, "cd off");
        driver.step(&mut world, []).unwrap();
        assert_eq!(left(&world), Fixed64::ZERO);
        say(&mut world, player, "cd on");
        wait(&world);
        driver.step(&mut world, []).unwrap();
        assert!(left(&world) > Fixed64::ZERO);

        let had = world.write_storage::<Hero>().get_mut(hero).unwrap().mana_pool.take();
        assert_eq!(say(&mut world, player, "mana on"), "不行：這一場的英雄不用魔力");
        world.write_storage::<Hero>().get_mut(hero).unwrap().mana_pool = had;
        let most = Fixed64::from_i32(200);
        let pool = |world: &World| world.read_storage::<Hero>().get(hero).unwrap().mana_pool.clone().unwrap().current();
        let mut empty = crate::runtime::ability_runtime::ManaPool::full(most).unwrap();
        empty.spend(most).unwrap();
        world.write_storage::<Hero>().get_mut(hero).unwrap().mana_pool = Some(empty);
        say(&mut world, player, "mana on");
        keep(&mut world);
        assert_eq!(pool(&world), most);
    }

    #[test]
    fn teleport_kill_revive_and_hold() {
        let (mut world, mut driver, hero, player) = fight(true);
        let other = world.read_resource::<MobaMatch>().heroes.iter().find(|slot| slot.player_id != player).unwrap().player_id;
        let at = |world: &World, hero: Entity| world.read_storage::<Pos>().get(hero).unwrap().0;
        let to = at(&world, hero) + Vec2::new(Fixed64::from_i32(300), Fixed64::ZERO);
        let line = format!("tp {} {}", to.x.raw() / 1024, to.y.raw() / 1024);
        assert!(say(&mut world, player, &line).starts_with("好了：到了"));
        assert!((at(&world, hero) - to).length_squared() < Fixed64::from_i32(4));
        assert!(say(&mut world, player, "tp").starts_with("不行：滑鼠"));

        assert!(say(&mut world, player, "revive").contains("還活著"));
        assert!(say(&mut world, player, "kill").starts_with("好了"));
        for _ in 0..3 { driver.step(&mut world, []).unwrap(); }
        let slot = |world: &World| { let state = world.read_resource::<MobaMatch>(); let slot = state.heroes.iter().find(|slot| slot.player_id == player).unwrap(); (slot.entity, slot.deaths) };
        assert_eq!(slot(&world), (None, 1));
        assert!(say(&mut world, player, "level 9").contains("revive"));
        assert!(say(&mut world, player, "gold 10").starts_with("好了"), "倒下時錢也加得進去");
        assert!(say(&mut world, player, "revive").starts_with("好了"));
        driver.step(&mut world, []).unwrap();
        assert!(slot(&world).0.is_some());

        assert!(say(&mut world, player, &format!("hold {player}")).starts_with("不行"));
        assert!(say(&mut world, player, &format!("hold {other}")).starts_with("好了"));
        assert!(world.read_resource::<MobaMatch>().config.showcase.as_ref().unwrap().hold_players.contains(&other));
        #[cfg(feature = "kcp")]
        {
            use crate::runtime::{PlayerInput, PlayerInputEnum as I};
            let state = world.read_resource::<MobaMatch>();
            let back = |player, action| held_back(&world, &state, player, &PlayerInput { action: Some(action) });
            assert!(back(other, I::AttackTarget(Default::default())) && back(other, I::MoveTo(Default::default())));
            assert!(!back(other, I::HoldPosition(Default::default())) && !back(player, I::AttackTarget(Default::default())));
        }
        // 定住的那一格才送到的攻擊命令也不算。
        let me = slot(&world).0.unwrap();
        let foe = world.read_resource::<MobaMatch>().heroes.iter().find(|slot| slot.player_id == other).unwrap().entity.unwrap();
        world.write_storage::<HeroCommandQueue>().get_mut(foe).unwrap().replace(HeroCommand::AttackTarget { target: me, chase_origin: None });
        driver.step(&mut world, []).unwrap();
        assert!(!matches!(world.read_storage::<HeroCommandQueue>().get(foe).unwrap().active, Some(HeroCommand::AttackTarget { .. })));
        say(&mut world, player, "hold off");
        assert!(world.read_resource::<MobaMatch>().config.showcase.as_ref().unwrap().hold_players.is_empty());
    }

    /// 暫停時密技照樣收得到，不然就解不開；加速是同一格走更多時間。
    #[cfg(feature = "kcp")]
    #[test]
    fn pause_can_be_lifted_and_speed_multiplies_time() {
        use crate::runtime::{PlayerInput, PlayerInputEnum};
        let (mut world, mut driver, _, player) = fight(true);
        let elapsed = |world: &World| world.read_resource::<MobaMatch>().elapsed;
        let mut typed = |world: &mut World, line: &str| {
            let input = PlayerInput { action: Some(PlayerInputEnum::Cheat(crate::game_proto::CheatLine { line: line.into() })) };
            let before = elapsed(world);
            driver.step(world, [(player, input)]).unwrap();
            driver.step(world, []).unwrap();
            elapsed(world) - before
        };
        let usual = typed(&mut world, "help");
        assert!(usual > Fixed64::ZERO);
        typed(&mut world, "pause");
        assert_eq!(typed(&mut world, "help"), Fixed64::ZERO);
        assert!(typed(&mut world, "pause off") > Fixed64::ZERO);
        typed(&mut world, "speed 4");
        let fast = typed(&mut world, "help");
        assert!(fast >= usual * Fixed64::from_i32(3), "{fast:?} {usual:?}");
        assert!(say(&mut world, player, "speed 9").contains("1 到 4"));
    }
}
