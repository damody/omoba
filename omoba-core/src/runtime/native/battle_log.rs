//! 對戰事件紀錄（使用者 2026-12-30，只在測試時用）：每一筆傷害與補血照結算順序記下每一步的數字，
//! 讓前端左下角的事件視窗展開完整算式。
//!
//! 伺服器設了環境變數 `OMOBA_BATTLE_LOG` 才放進 [`BattleLog`] 資源（[`install`]）：`1` 是記每位玩家，
//! `1,7` 是只記這幾位。沒有這個資源時什麼都不算、不記也不送，封包和平常完全一樣。它不進比賽 digest，
//! 規則、腳本與副本都不讀它，所以不影響模擬。
//!
//! 傳送：每筆是一個只給本人那一隊的事件（`FactKind::BattleLog`），搭那一格本來就要送的封包，不會為它
//! 提早發包。前端只列自己的。
//!
//! 視野：看不到的目標整筆不送（持續傷害打在霧裡的敵人不會說出來）。看不到的攻擊者沒有編號、招式與
//! 屬性，它那邊的加成合併成一步、不說是多少（[`Entry::hide_source`]）。看得到的敵人會列出護甲、魔抗、
//! 格擋、減傷與護盾的數字，還有它出招當下的屬性與加成：這是測試模式才有的例外，平常畫面上沒有這麼細。
use std::collections::VecDeque;
use std::sync::Mutex;

use omoba_sim::Fixed64;
use specs::{Entity, World, WorldExt};

use super::ability_runtime::{buff_store::read_fixed_from_payload, unit_stats::damage_taken_bonus, BuffStore, UnitStats};
use super::comp::{CProperty, Faction, Hero, IsBuilding, PlayerOwner, TAttack};
use super::rules::damage as pipeline;
use crate::runtime::{FactAudience, FactKind, FactOrderingKey, FactPhase, ObservableFact, OrderedFact};
use omb_script_abi::stat_keys::StatKey;

pub const ENV: &str = "OMOBA_BATTLE_LOG";
/// 一位玩家一格最多幾筆，多的不送。
const PER_TICK: usize = 48;
/// 還在飛的普攻最多記幾支。
const FLYING: usize = 256;

/// 算式的一步。`value` 的意思看種類；百分比都是比例（1024 是 100%）。
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, serde::Serialize, serde::Deserialize)]
#[repr(u8)]
pub enum Code {
    /// 招式算出來的量，防禦與加成之前。
    Raw = 0,
    /// 普攻：英雄本身的攻擊力。
    AttackBase = 1,
    /// 普攻：屬性給的攻擊力。
    AttackAttribute = 2,
    /// 普攻：裝備與狀態給的攻擊力。
    AttackBonus = 3,
    /// 普攻：攻擊力百分比。
    AttackPercent = 4,
    /// 普攻：「下一次攻擊」加的。
    NextAttack = 5,
    /// 爆擊倍率。
    Critical = 6,
    /// 物理格擋的量。
    Block = 7,
    /// 目標的護甲。
    Armor = 8,
    /// 目標的魔抗，百分點。
    MagicResist = 9,
    SpellAmp = 10,
    /// 攻擊者造成傷害的加成。
    Outgoing = 11,
    /// 狀態改了這一筆的量（v3 `modify_damage`）。
    StatusEdit = 12,
    /// 分身的傷害倍率。
    Illusion = 13,
    /// 免疫，或轉成治療的部分。
    Immunity = 14,
    /// 目標受到傷害的加成。
    Incoming = 15,
    /// 建築的受傷修正。
    Structure = 16,
    /// 護盾狀態擋掉的量。
    StatusShield = 17,
    /// 一般護盾擋掉的量。
    Shield = 18,
    /// 超過目標剩下生命的部分。
    Overkill = 19,
    /// 補血：受到治療的加成或減療。
    HealReceived = 20,
    /// 補血：超過最大生命的部分。
    HealFull = 21,
    /// 看不到的攻擊者那邊的加成，不說是多少。
    Hidden = 22,
}

impl Code {
    const ALL: [Self; 23] = [Self::Raw, Self::AttackBase, Self::AttackAttribute, Self::AttackBonus, Self::AttackPercent, Self::NextAttack,
        Self::Critical, Self::Block, Self::Armor, Self::MagicResist, Self::SpellAmp, Self::Outgoing, Self::StatusEdit, Self::Illusion,
        Self::Immunity, Self::Incoming, Self::Structure, Self::StatusShield, Self::Shield, Self::Overkill, Self::HealReceived, Self::HealFull,
        Self::Hidden];

    /// 說的是攻擊者的事。
    fn of_source(self) -> bool {
        matches!(self, Self::AttackBase | Self::AttackAttribute | Self::AttackBonus | Self::AttackPercent | Self::NextAttack | Self::Critical
            | Self::SpellAmp | Self::Outgoing | Self::StatusEdit | Self::Illusion)
    }
}

/// 一步，與算完之後的總量（Q10）。
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, serde::Serialize, serde::Deserialize)]
pub struct Step {
    pub code: Code,
    pub value: i64,
    pub after: i64,
}

/// 招式算式會用到的單位數值，順序：最大生命、目前生命、力量、敏捷、智力、攻擊力（Q10）。
pub type Attributes = [i64; 6];

/// 一筆傷害或補血。單位編號在伺服器上是正式編號，送出去的是這一隊的編號，0 是看不到。
#[derive(Clone, Debug, Default, PartialEq, Eq, PartialOrd, Ord, serde::Serialize, serde::Deserialize)]
pub struct Entry {
    /// 給哪位玩家看。
    pub player: u32,
    pub source: u64,
    pub target: u64,
    /// 招式或道具 id 的雜湊（[`name_hash`]）；0 是普攻或說不出是什麼。
    pub ability: u32,
    /// 招式裡哪一個動作（v3 效果路徑）的雜湊。
    pub path: u32,
    pub level: u8,
    pub heal: bool,
    pub attack: bool,
    pub critical: bool,
    pub lethal: bool,
    /// 實際少掉的物理、法術、真實傷害；補血時第一個是實際補到的。
    pub amounts: [i64; 3],
    pub steps: Vec<Step>,
    pub source_attributes: Option<Attributes>,
    pub target_attributes: Option<Attributes>,
    /// 密技的回覆：有字的時候只有它和 `player`。
    pub note: String,
}

pub fn name_hash(text: &str) -> u32 {
    if text.is_empty() { return 0; }
    text.bytes().fold(0x811c_9dc5u32, |hash, byte| (hash ^ u32::from(byte)).wrapping_mul(0x0100_0193)).max(1)
}

fn put(out: &mut Vec<u8>, value: i64) {
    let mut left = ((value << 1) ^ (value >> 63)) as u64;
    while left >= 0x80 { out.push(left as u8 | 0x80); left >>= 7; }
    out.push(left as u8);
}

fn take(bytes: &mut &[u8]) -> Option<i64> {
    let mut whole = 0u64;
    for shift in (0..64).step_by(7) {
        let (&byte, rest) = bytes.split_first()?;
        *bytes = rest;
        whole |= u64::from(byte & 0x7f) << shift;
        if byte & 0x80 == 0 { return Some((whole >> 1) as i64 ^ -((whole & 1) as i64)); }
    }
    None
}

impl Entry {
    /// 送出去最多多長；前端照這個大小收。
    pub const MOST: usize = 250;

    /// 旗標的這一位代表整筆只是一行字。
    const NOTE: u8 = 1 << 6;

    pub fn encode(&self) -> Vec<u8> {
        if !self.note.is_empty() {
            let mut out = vec![Self::NOTE];
            put(&mut out, i64::from(self.player));
            out.extend(self.note.as_bytes());
            return out;
        }
        let flags = [self.heal, self.attack, self.critical, self.lethal, self.source_attributes.is_some(), self.target_attributes.is_some()];
        let mut out = vec![flags.iter().enumerate().fold(0, |bits, (at, on)| bits | u8::from(*on) << at), self.level, self.steps.len() as u8];
        for value in [i64::from(self.player), self.source as i64, self.target as i64] { put(&mut out, value); }
        for hash in [self.ability, self.path] { out.extend(hash.to_le_bytes()); }
        self.amounts.iter().for_each(|value| put(&mut out, *value));
        for step in &self.steps { out.push(step.code as u8); put(&mut out, step.value); put(&mut out, step.after); }
        self.source_attributes.iter().chain(&self.target_attributes).flatten().for_each(|value| put(&mut out, *value));
        out
    }

    pub fn decode(bytes: &[u8]) -> Option<Self> {
        if bytes.len() > Self::MOST { return None; }
        if let Some((&Self::NOTE, mut rest)) = bytes.split_first() {
            let player = u32::try_from(take(&mut rest)?).ok().filter(|player| *player != 0)?;
            let note = std::str::from_utf8(rest).ok().filter(|note| !note.is_empty())?.to_owned();
            return Some(Self { player, note, ..Self::default() });
        }
        let (&[flags, level, count], mut rest) = bytes.split_first_chunk::<3>()?;
        if flags >> 6 != 0 { return None; }
        let rest = &mut rest;
        let player = u32::try_from(take(rest)?).ok()?;
        let (source, target) = (take(rest)? as u64, take(rest)? as u64);
        let mut hash = || { let (head, tail) = rest.split_first_chunk::<4>()?; *rest = tail; Some(u32::from_le_bytes(*head)) };
        let (ability, path) = (hash()?, hash()?);
        let amounts = [take(rest)?, take(rest)?, take(rest)?];
        let mut steps = Vec::with_capacity(usize::from(count));
        for _ in 0..count {
            let (&code, tail) = rest.split_first()?;
            *rest = tail;
            steps.push(Step { code: *Code::ALL.get(usize::from(code))?, value: take(rest)?, after: take(rest)? });
        }
        let mut attributes = |bit: u8| -> Option<Option<Attributes>> {
            if flags >> bit & 1 == 0 { return Some(None); }
            let mut row = [0; 6];
            for value in &mut row { *value = take(rest)?; }
            Some(Some(row))
        };
        let (source_attributes, target_attributes) = (attributes(4)?, attributes(5)?);
        let on = |bit: u8| flags >> bit & 1 != 0;
        (rest.is_empty() && player != 0 && target != 0).then_some(Self { player, source, target, ability, path, level, heal: on(0), attack: on(1),
            critical: on(2), lethal: on(3), amounts, steps, source_attributes, target_attributes, note: String::new() })
    }

    /// 攻擊者看不到：只留目標這邊的事，攻擊者那邊的加成合併成一步。
    fn hide_source(&mut self) {
        (self.source, self.ability, self.path, self.level, self.source_attributes) = (0, 0, 0, 0, None);
        let mut steps: Vec<Step> = Vec::with_capacity(self.steps.len());
        for step in self.steps.drain(..) {
            if !step.code.of_source() { steps.push(step); continue; }
            match steps.last_mut().filter(|last| last.code == Code::Hidden) {
                Some(last) => last.after = step.after,
                None => steps.push(Step { code: Code::Hidden, value: 0, after: step.after }),
            }
        }
        self.steps = steps;
    }

    /// 給這一隊的事件內容；`seen` 是這一隊看得到的單位現在的編號。
    pub(crate) fn project(&self, seen: impl Fn(u64) -> Option<u64>) -> Option<Vec<u8>> {
        if !self.note.is_empty() { return Some(self.encode()); }
        let mut entry = self.clone();
        entry.target = seen(self.target)?;
        match seen(self.source).filter(|_| self.source != 0) {
            Some(source) => entry.source = source,
            None if self.heal => entry.source = 0,
            None => entry.hide_source(),
        }
        let mut bytes = entry.encode();
        if bytes.len() > Entry::MOST {
            (entry.source_attributes, entry.target_attributes) = (None, None);
            bytes = entry.encode();
        }
        (bytes.len() <= Entry::MOST).then_some(bytes)
    }
}

/// 正在結算的那一筆。
#[derive(Clone, Debug, Default)]
struct Draft {
    entry: Entry,
    total: Fixed64,
}

impl Draft {
    fn step(&mut self, code: Code, value: Fixed64, after: Fixed64) {
        self.entry.steps.push(Step { code, value: value.raw(), after: after.raw() });
        self.total = after;
    }

    /// 沒有改變量的就不列。
    fn change(&mut self, code: Code, value: Fixed64, after: Fixed64) {
        if after != self.total { self.step(code, value, after); }
    }
}

/// 一次普攻出手時的攻擊力是怎麼來的。
#[derive(Clone, Debug)]
struct Launch {
    source: Entity,
    target: Entity,
    /// 投射物帶著的量，抵達時用來認是哪一支。
    amount: Fixed64,
    steps: Vec<Step>,
}

#[derive(Debug, Default)]
struct Inner {
    /// 只記這幾位；空的是每位都記。
    players: Vec<u32>,
    /// 目前這一則結果前面的標籤：招式與動作。
    label: Option<(String, String)>,
    draft: Option<Draft>,
    /// 同一則結果裡剛結算完的傷害，吸血要說是誰、哪一招。
    settled: Option<Entry>,
    launches: VecDeque<Launch>,
    entries: Vec<(u32, Entry)>,
}

/// 放進世界才會記錄。
#[derive(Debug, Default)]
pub struct BattleLog(Mutex<Inner>);

/// 伺服器建好對局時呼叫；只有設了 [`ENV`] 才會記錄。
pub fn install(world: &mut World) {
    let Ok(setting) = std::env::var(ENV) else { return };
    let players: Vec<u32> = setting.split(',').filter_map(|part| part.trim().parse().ok()).collect();
    if players.is_empty() || players == [0] { return; }
    enable(world, if players == [1] { Vec::new() } else { players });
    log::warn!("測試用的對戰事件紀錄開著（{ENV}={setting}），正式對局不要開");
}

/// 記這幾位玩家的事件；空的是每位都記。
pub fn enable(world: &mut World, players: Vec<u32>) {
    world.insert(BattleLog(Mutex::new(Inner { players, ..Inner::default() })));
}

pub(crate) fn on(world: &World) -> bool { world.has_value::<BattleLog>() }

fn with<R>(world: &World, act: impl FnOnce(&mut Inner) -> R) -> Option<R> {
    let log = world.try_fetch::<BattleLog>()?;
    let mut inner = log.0.lock().ok()?;
    Some(act(&mut inner))
}

fn with_draft(world: &World, act: impl FnOnce(&mut Draft)) {
    with(world, |inner| if let Some(draft) = &mut inner.draft { act(draft) });
}

/// 換下一則結果；`tag` 是腳本在它前面放的標籤。
pub(crate) fn next(world: &World, tag: Option<&super::damage_trace::DamageTag>) {
    with(world, |inner| {
        inner.label = tag.map(|tag| (tag.ability.clone(), tag.path.clone()));
        (inner.draft, inner.settled) = (None, None);
    });
}

/// 接下來直接結算的傷害是這個道具造成的。
pub(crate) fn label(world: &World, ability: &str) {
    with(world, |inner| (inner.label, inner.draft, inner.settled) = (Some((ability.to_owned(), String::new())), None, None));
}

fn attributes(world: &World, unit: Entity) -> Option<Attributes> {
    let (hp, most) = world.read_storage::<CProperty>().get(unit).map(|p| (p.hp, p.mhp))?;
    let [strength, agility, intelligence] = world.read_storage::<Hero>().get(unit).map_or([Fixed64::ZERO; 3], |hero| hero.attribute_totals);
    let buffs = world.read_resource::<BuffStore>();
    let attack = world.read_storage::<TAttack>().get(unit).map_or(Fixed64::ZERO, |attack|
        UnitStats::from_refs(&buffs, world.read_storage::<IsBuilding>().get(unit).is_some()).normal_attack_physical(attack.atk_physic.v, unit));
    Some([most, hp, strength, agility, intelligence, attack].map(Fixed64::raw))
}

/// 這個單位是哪位玩家的英雄或召喚物，與他的英雄。
fn owner(world: &World, unit: Entity) -> Option<u32> { world.read_storage::<PlayerOwner>().get(unit).map(|owner| owner.player_id) }

fn rank(world: &World, source: Entity, ability: &str) -> u8 {
    let heroes = world.read_storage::<Hero>();
    let of = |unit: Entity| heroes.get(unit).map(|hero| hero.get_ability_level(ability));
    let level = of(source).or_else(|| {
        let player = owner(world, source)?;
        let hero = world.try_fetch::<crate::runtime::MobaMatch>()?.heroes.iter().find(|slot| slot.player_id == player)?.entity?;
        of(hero)
    });
    level.unwrap_or(0).clamp(0, 255) as u8
}

fn named(world: &World, entry: &mut Entry, label: &Option<(String, String)>, source: Option<Entity>) {
    let Some((ability, path)) = label else { return };
    (entry.ability, entry.path) = (name_hash(ability), name_hash(path));
    if let Some(source) = source { entry.level = rank(world, source, ability); }
}

fn begin(world: &World, source: Option<Entity>, target: Entity, amounts: [Fixed64; 3], attack: bool) {
    let label = with(world, |inner| inner.label.clone()).flatten();
    let mut entry = Entry { attack, target: crate::runtime::canonical_entity_id(target),
        source: source.map_or(0, crate::runtime::canonical_entity_id), ..Entry::default() };
    named(world, &mut entry, &label, source);
    if entry.path != 0 {
        entry.source_attributes = source.and_then(|source| attributes(world, source));
        entry.target_attributes = attributes(world, target);
    }
    let total = amounts[0] + amounts[1] + amounts[2];
    with(world, |inner| {
        let mut draft = Draft { entry, total };
        let launch = source.filter(|_| attack).and_then(|source| inner.launches.iter()
            .position(|launch| launch.source == source && launch.target == target && launch.amount == amounts[0]))
            .and_then(|at| inner.launches.remove(at));
        match launch {
            Some(launch) => {
                draft.entry.critical = launch.steps.iter().any(|step| step.code == Code::Critical);
                draft.entry.steps = launch.steps;
                // 命中時另外帶的法術或真實傷害。
                if draft.entry.steps.last().is_some_and(|last| last.after != total.raw()) { draft.step(Code::Raw, total, total); }
            }
            None => draft.step(Code::Raw, total, total),
        }
        inner.draft = Some(draft);
    });
}

impl Inner {
    fn fly(&mut self, launch: Launch) {
        if self.launches.len() == FLYING { self.launches.pop_front(); }
        self.launches.push_back(launch);
    }
}

/// 普攻出手（`handle_projectile`）：`amount` 是投射物帶著的量，`steps` 來自 [`attack_steps`]。
pub(crate) fn launched(world: &World, source: Entity, target: Entity, amount: Fixed64, steps: Vec<Step>) {
    if amount > Fixed64::ZERO { with(world, |inner| inner.fly(Launch { source, target, amount, steps })); }
}

/// 一次瞬發攻擊（小兵、野怪、兵線塔，`tick/damage_tick.rs`）：防禦在那裡就算完了。
pub struct Instant {
    pub source: Entity,
    pub target: Entity,
    pub attack: Fixed64,
    pub critical: Option<Fixed64>,
    pub block: Fixed64,
    pub armor: Fixed64,
    pub dealt: Fixed64,
}

impl BattleLog {
    pub fn instant(&self, hit: Instant) {
        let mut draft = Draft::default();
        draft.step(Code::AttackBase, hit.attack, hit.attack);
        if let Some(multiplier) = hit.critical { draft.step(Code::Critical, multiplier, hit.attack * multiplier); }
        draft.change(Code::Block, hit.block, (draft.total - hit.block).max(Fixed64::ZERO));
        draft.change(Code::Armor, hit.armor, hit.dealt);
        let launch = Launch { source: hit.source, target: hit.target, amount: hit.dealt, steps: draft.entry.steps };
        if let Ok(mut inner) = self.0.lock() { inner.fly(launch); }
    }
}

/// 和 `UnitStats::normal_attack_physical` 同一條算式，一步一步列出來；最後一步一定是 `amount`。
/// 要在「下一次攻擊」的加成用掉之前呼叫。
pub(crate) fn attack_steps(world: &World, source: Entity, critical: Option<Fixed64>, amount: Fixed64) -> Vec<Step> {
    let Some((base, now)) = world.read_storage::<TAttack>().get(source).map(|attack| (attack.atk_physic.bv, attack.atk_physic.v)) else { return Vec::new() };
    let buffs = world.read_resource::<BuffStore>();
    let mut draft = Draft::default();
    let flat = [StatKey::PreattackBonusDamage, StatKey::BaseAttackBonusDamage];
    let bonus = flat.iter().fold(Fixed64::ZERO, |sum, key| sum + buffs.sum_add(source, *key));
    let attribute = buffs.get(source, super::attributes::KEY).map_or(Fixed64::ZERO, |entry| flat.iter()
        .filter_map(|key| entry.payload.get(key.as_str())).fold(Fixed64::ZERO, |sum, value| sum + read_fixed_from_payload(value)));
    let percent = [StatKey::TotalDamageOutgoingPercentage, StatKey::BaseDamageOutgoingPercentage, StatKey::BaseDamageOutgoingPercentageUnique]
        .iter().fold(Fixed64::ZERO, |sum, key| sum + buffs.sum_add(source, *key));
    let base = if base > Fixed64::ZERO && base <= now { base } else { now };
    draft.step(Code::AttackBase, base, base);
    draft.change(Code::AttackAttribute, attribute, base + attribute);
    draft.change(Code::AttackBonus, now - base + bonus - attribute, now + bonus);
    draft.change(Code::AttackPercent, percent, ((now + bonus) * (Fixed64::ONE + percent)).max(Fixed64::ZERO));
    let armed = buffs.next_attack_bonus(source);
    let ready = draft.total + armed;
    draft.change(Code::NextAttack, armed, ready);
    if let Some(multiplier) = critical { draft.step(Code::Critical, multiplier, ready * multiplier); }
    // 出手之後狀態變了，或算式以外的調整：照實際的量收尾。
    draft.change(Code::StatusEdit, amount - draft.total, amount);
    draft.entry.steps
}

/// 還沒減免的一筆：招式的量，再扣格擋、護甲與魔抗（和 `rules::damage::defenses` 同一份輸入）。
pub(crate) fn raw(world: &World, source: Entity, target: Entity, amounts: [Fixed64; 3], profile: u32, attack: bool) {
    begin(world, Some(source), target, amounts, attack);
    let Some((blocked, armor, resistance)) = pipeline::defense_inputs(world, target, amounts[0], amounts[1], amounts[2], profile, attack) else { return };
    defended(world, amounts, [blocked.physical, blocked.magical, blocked.pure], armor, resistance);
}

fn defended(world: &World, raw: [Fixed64; 3], blocked: [Fixed64; 3], armor: Fixed64, resistance: Fixed64) {
    let sum = |parts: [Fixed64; 3]| parts[0] + parts[1] + parts[2];
    let types = |parts: [Fixed64; 3]| super::comp::DamageTypes::new(parts[0], parts[1], parts[2]);
    let armored = super::comp::mitigate_base_defenses(&types(blocked), armor, Fixed64::ZERO, false, false);
    let resisted = super::comp::mitigate_base_defenses(&types(blocked), armor, resistance, false, false);
    with_draft(world, |draft| {
        draft.change(Code::Block, raw[0] - blocked[0], sum(blocked));
        draft.change(Code::Armor, armor, armored.total());
        draft.change(Code::MagicResist, resistance, resisted.total());
    });
}

/// 進入傷害管線：沒有經過 [`raw`] 的（小兵與野怪的瞬發攻擊、道具）從這裡開始。
pub(crate) fn packet(world: &World, packet: &pipeline::Packet, attack: bool) {
    let amounts = [packet.physical, packet.magical, packet.pure];
    if with(world, |inner| inner.draft.is_none()).unwrap_or(false) { begin(world, Some(packet.source), packet.target, amounts, attack); }
}

/// 減免前的第 `index` 條規則（`rules::damage::BEFORE_MITIGATION`）跑完。
pub(crate) fn source_rule(world: &World, index: usize, packet: &pipeline::Packet) {
    let after = packet.physical + packet.magical + packet.pure;
    let buffs = world.read_resource::<BuffStore>();
    with_draft(world, |draft| {
        let (code, value) = match index {
            0 => (Code::SpellAmp, super::spell_amplify::amplification(&buffs, packet.source)),
            1 => (Code::Outgoing, buffs.sum_add(packet.source, StatKey::DamageOutgoingPercentage)),
            2 => (Code::StatusEdit, after - draft.total),
            _ => (Code::Illusion, if draft.total > Fixed64::ZERO { after / draft.total } else { Fixed64::ONE }),
        };
        draft.change(code, value, after);
    });
}

/// 免疫與轉成治療之後、受到傷害加成之後、建築修正之後各剩多少。
pub(crate) fn mitigated(world: &World, target: Entity, dealt: Fixed64, incoming: Fixed64, structure: Fixed64) {
    let bonus = damage_taken_bonus(&world.read_resource::<BuffStore>(), target);
    with_draft(world, |draft| {
        draft.change(Code::Immunity, draft.total - dealt, dealt);
        draft.change(Code::Incoming, bonus, incoming);
        let factor = if incoming > Fixed64::ZERO { structure / incoming } else { Fixed64::ONE };
        draft.change(Code::Structure, factor, structure);
    });
}

/// 狀態的護盾與一般護盾擋掉之後各剩多少。
pub(crate) fn shielded(world: &World, after_statuses: Fixed64, after_shield: Fixed64) {
    with_draft(world, |draft| {
        draft.change(Code::StatusShield, draft.total - after_statuses, after_statuses);
        draft.change(Code::Shield, draft.total - after_shield, after_shield);
    });
}

/// 扣血了：`lost` 是實際少掉的生命，`by_type` 是護盾之前的三種量。
pub(crate) fn landed(world: &World, source: Entity, target: Entity, by_type: [Fixed64; 3], lost: Fixed64, lethal: bool) {
    let Some(mut draft) = with(world, |inner| inner.draft.take()).flatten() else { return };
    draft.change(Code::Overkill, draft.total - lost, lost);
    draft.entry.lethal = lethal;
    draft.entry.amounts = super::damage_types::shares(by_type, lost).map(Fixed64::raw);
    with(world, |inner| inner.settled = Some(draft.entry.clone()));
    // 完全被擋下來的也列，才看得出為什麼沒扣血。
    if draft.entry.steps.first().is_some_and(|step| step.after > 0) { push(world, Some(source), target, draft.entry); }
}

/// 不經過防禦、直接扣血的傷害。
pub(crate) fn direct(world: &World, source: Option<Entity>, target: Entity, amount: Fixed64, after_shield: Fixed64, lost: Fixed64, lethal: bool) {
    begin(world, source, target, [Fixed64::ZERO, Fixed64::ZERO, amount], false);
    shielded(world, amount, after_shield);
    let Some(mut draft) = with(world, |inner| inner.draft.take()).flatten() else { return };
    draft.change(Code::Overkill, draft.total - lost, lost);
    (draft.entry.lethal, draft.entry.amounts) = (lethal, [0, 0, lost.raw()]);
    push(world, source, target, draft.entry);
}

/// 補血：`amount` 是要補的量，`received` 是加成或減療之後的，`gained` 是實際補到的。
pub(crate) fn healed(world: &World, target: Entity, amount: Fixed64, received: Fixed64, gained: Fixed64) {
    if amount <= Fixed64::ZERO || world.read_storage::<Hero>().get(target).is_none() { return; }
    let (label, settled) = with(world, |inner| (inner.label.clone(), inner.settled.clone())).unwrap_or_default();
    let mut draft = Draft { entry: Entry { heal: true, target: crate::runtime::canonical_entity_id(target), ..Entry::default() }, total: amount };
    match settled {
        // 傷害帶來的吸血。
        Some(hit) => (draft.entry.source, draft.entry.ability, draft.entry.level, draft.entry.attack) = (hit.source, hit.ability, hit.level, hit.attack),
        None => named(world, &mut draft.entry, &label, None),
    }
    draft.step(Code::Raw, amount, amount);
    draft.change(Code::HealReceived, if amount > Fixed64::ZERO { received / amount } else { Fixed64::ONE }, received);
    draft.change(Code::HealFull, received - gained, gained);
    draft.entry.amounts = [gained.raw(), 0, 0];
    push(world, None, target, draft.entry);
}

/// 給造成的那位玩家，和挨打（或被補）的那位玩家。
fn push(world: &World, source: Option<Entity>, target: Entity, entry: Entry) {
    let dealer = source.and_then(|source| Some((owner(world, source)?, source)));
    let victim = world.read_storage::<Hero>().get(target).and_then(|_| Some((owner(world, target)?, target)));
    let victim = victim.filter(|victim| dealer.is_none_or(|dealer| dealer.0 != victim.0));
    let factions = world.read_storage::<Faction>();
    for (player, unit) in [dealer, victim].into_iter().flatten() {
        let Some(team) = factions.get(unit).and_then(|faction| u32::try_from(faction.team_id).ok()) else { continue };
        with(world, |inner| {
            let wanted = inner.players.is_empty() || inner.players.contains(&player);
            if wanted && inner.entries.iter().filter(|(_, held)| held.player == player).count() < PER_TICK {
                inner.entries.push((team, Entry { player, ..entry.clone() }));
            }
        });
    }
}

/// 密技的回覆；一般對局也要能說「不行」，所以不放在 [`BattleLog`] 裡。沒有人下密技就沒有這個資源。
#[derive(Default)]
struct Replies(Vec<(u32, Entry)>);

/// 這一格結束時告訴這位玩家一行字。
pub(crate) fn reply(world: &mut World, player: u32, mut note: String) {
    let Some(team) = world.try_fetch::<crate::runtime::MobaMatch>().and_then(|state|
        state.heroes.iter().find(|slot| slot.player_id == player).map(|slot| state.config.teams[slot.side])) else { return };
    let mut end = note.len().min(Entry::MOST - 11);
    while !note.is_char_boundary(end) { end -= 1; }
    note.truncate(end);
    if world.try_fetch::<Replies>().is_none() { world.insert(Replies::default()); }
    world.write_resource::<Replies>().0.push((team, Entry { player, note, ..Entry::default() }));
}

pub(crate) fn take_replies(world: &World) -> Vec<(u32, Entry)> {
    world.try_fetch_mut::<Replies>().map(|mut replies| std::mem::take(&mut replies.0)).unwrap_or_default()
}

/// 伺服器一格結束時呼叫。
pub(crate) fn emit(world: &World) {
    let mut entries = with(world, |inner| {
        (inner.label, inner.draft, inner.settled) = (None, None, None);
        std::mem::take(&mut inner.entries)
    }).unwrap_or_default();
    entries.extend(take_replies(world));
    if entries.is_empty() { return; }
    let Some(facts) = world.try_fetch::<crate::runtime::ObservableFactBuffer>() else { return };
    let tick = world.try_fetch::<crate::runtime::Tick>().map_or(0, |tick| tick.0);
    for (ordinal, (team, entry)) in entries.into_iter().enumerate() {
        let _ = facts.emit(OrderedFact {
            key: FactOrderingKey { tick, phase: FactPhase::PostStep, canonical_source_order: 0, local_ordinal: ordinal as u32, fact_kind: FactKind::BattleLog },
            audience: FactAudience::Team(team),
            fact: ObservableFact::BattleLog { team, entry: Box::new(entry) },
        });
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::runtime::comp::Outcome;
    use omb_script_abi::types::DamageProfile;

    const fn n(value: i32) -> Fixed64 { Fixed64::from_i32(value) }

    fn duel(log: bool) -> (World, Entity, Entity) {
        use crate::runtime::{setup_single_lane_match, SingleLaneConfig, StateInitializer};
        let mut world = StateInitializer::setup_campaign_ecs_world(&StateInitializer::create_thread_pool());
        setup_single_lane_match(&mut world, SingleLaneConfig { warmup: Fixed64::ZERO, wave_interval: n(1_000_000), ..SingleLaneConfig::default() }).unwrap();
        let heroes: Vec<_> = world.read_resource::<crate::runtime::MobaMatch>().heroes.iter().filter_map(|slot| slot.entity).collect();
        world.insert(crate::runtime::TowerTemplateRegistry::default());
        world.insert(crate::runtime::ScriptRegistry::new());
        // 開打了才算傷害。
        crate::runtime::SimulationDriver::from_world(&mut world, crate::runtime::SimulationTickProfile::Production60Hz).unwrap().step(&mut world, []).unwrap();
        if log { enable(&mut world, Vec::new()); }
        for unit in &heroes[..2] {
            let mut properties = world.write_storage::<CProperty>();
            let body = properties.get_mut(*unit).unwrap();
            (body.hp, body.mhp, body.def_physic, body.def_magic) = (n(2000), n(2000), n(10), n(25));
        }
        let mut buffs = world.write_resource::<BuffStore>();
        buffs.add(heroes[0], "amp", n(9), serde_json::json!({ (StatKey::SpellAmplifyPercentage.as_str()): 256 }));
        buffs.add(heroes[1], "soft", n(9), serde_json::json!({ (StatKey::DamageTakenBonus.as_str()): 102 }));
        assert!(buffs.grant_damage_shield(heroes[1], n(50), n(9)));
        drop(buffs);
        (world, heroes[0], heroes[1])
    }

    fn settle(world: &mut World, outcomes: Vec<Outcome>) {
        world.write_resource::<Vec<Outcome>>().extend(outcomes);
        super::super::game_processor::process_outcomes(world, &mut super::super::events::RuntimeEventVecSink::default()).unwrap();
    }

    fn hit(source: Entity, target: Entity, [phys, magi, real]: [i32; 3]) -> Vec<Outcome> {
        vec![Outcome::ScriptDamageTag { ability: "probe".into(), path: "events.on_cast[1]".into() },
            Outcome::RawDamage { pos: omoba_sim::Vec2::ZERO, phys: n(phys), magi: n(magi), real: n(real), source, target,
                damage_profile: DamageProfile::NORMAL.union(DamageProfile::SPELL).bits(), origin: None }]
    }

    fn entries(world: &World) -> Vec<(u32, Entry)> { with(world, |inner| std::mem::take(&mut inner.entries)).unwrap() }

    /// 每一步都有數字，最後一步就是實際少掉的生命；造成的和挨打的各有一份。
    #[test]
    fn every_step_of_a_hit_is_told_and_ends_at_the_health_lost() {
        let (mut world, a, b) = duel(true);
        settle(&mut world, hit(a, b, [100, 400, 30]));
        let rows = entries(&world);
        assert_eq!(rows.len(), 2);
        let entry = &rows[0].1;
        let codes: Vec<_> = entry.steps.iter().map(|step| step.code).collect();
        assert_eq!(codes, [Code::Raw, Code::Armor, Code::MagicResist, Code::SpellAmp, Code::Incoming, Code::Shield]);
        assert_eq!(entry.steps[0].after, n(530).raw());
        assert_eq!((entry.steps[2].value, entry.steps[3].value, entry.steps[4].value, entry.steps[5].value), (n(25).raw(), 256, 102, n(50).raw()));
        let lost = n(2000) - world.read_storage::<CProperty>().get(b).unwrap().hp;
        assert!(lost > n(100));
        assert_eq!((entry.steps.last().unwrap().after, entry.amounts.iter().sum::<i64>()), (lost.raw(), lost.raw()));
        assert_eq!((entry.ability, entry.path), (name_hash("probe"), name_hash("events.on_cast[1]")));
        assert!(entry.source_attributes.is_some() && !entry.lethal);
        assert_eq!(Entry::decode(&entry.encode()).as_ref(), Some(entry));
        // 打死人的那一下只算剩下的生命。
        settle(&mut world, hit(a, b, [0, 0, 9000]));
        let last = entries(&world).remove(0).1;
        assert_eq!(last.steps.last().unwrap().code, Code::Overkill);
        assert!(last.lethal && last.amounts[2] == n(2000).raw() - lost.raw());
    }

    #[test]
    fn a_heal_tells_what_was_lost_to_full_health() {
        let (mut world, a, _) = duel(true);
        world.write_storage::<CProperty>().get_mut(a).unwrap().hp = n(1900);
        settle(&mut world, vec![Outcome::ScriptDamageTag { ability: "mend".into(), path: String::new() }, Outcome::ScriptHeal { target: a, amount: n(250) }]);
        let rows = entries(&world);
        assert_eq!(rows.len(), 1);
        let entry = &rows[0].1;
        assert!(entry.heal && entry.ability == name_hash("mend") && entry.amounts[0] == n(100).raw());
        assert_eq!(entry.steps.iter().map(|step| (step.code, step.after)).collect::<Vec<_>>(), [(Code::Raw, n(250).raw()), (Code::HealFull, n(100).raw())]);
    }

    /// 開著也不改變任何結果；關著什麼都不留。
    #[test]
    fn the_log_changes_nothing() {
        let run = |log: bool| {
            let (mut world, a, b) = duel(log);
            settle(&mut world, [hit(a, b, [100, 400, 30]), hit(b, a, [90, 0, 0]), vec![Outcome::ScriptHeal { target: b, amount: n(40) }]].concat());
            let hp = [a, b].map(|unit| world.read_storage::<CProperty>().get(unit).unwrap().hp.raw());
            assert!(hp.iter().all(|hp| *hp < n(2000).raw()) && on(&world) == log);
            (hp, crate::runtime::single_lane_replay_digest(&world))
        };
        assert_eq!(run(true), run(false));
    }

    /// 看不到的目標整筆不送；看不到的攻擊者不說是誰、哪一招、加成多少。
    #[test]
    fn what_the_team_does_not_see_is_not_told() {
        let (mut world, a, b) = duel(true);
        settle(&mut world, hit(a, b, [100, 400, 30]));
        let entry = entries(&world).remove(1).1;
        let (source, target) = (entry.source, entry.target);
        assert_eq!(entry.project(|id| (id == source).then_some(5)), None);
        let seen = Entry::decode(&entry.project(|id| Some(if id == source { 5 } else { 6 })).unwrap()).unwrap();
        assert_eq!((seen.source, seen.target, seen.ability), (5, 6, entry.ability));
        let hidden = Entry::decode(&entry.project(|id| (id == target).then_some(6)).unwrap()).unwrap();
        assert_eq!((hidden.source, hidden.ability, hidden.path, hidden.level, hidden.source_attributes), (0, 0, 0, 0, None));
        assert!(hidden.steps.iter().all(|step| !step.code.of_source()) && hidden.steps.iter().any(|step| step.code == Code::Hidden && step.value == 0));
        assert_eq!(hidden.amounts, entry.amounts);
    }

    #[test]
    fn broken_bytes_are_refused() {
        let entry = Entry { player: 1, target: 9, steps: vec![Step { code: Code::Raw, value: -5, after: i64::MIN }], amounts: [i64::MAX, 0, -1], ..Entry::default() };
        let bytes = entry.encode();
        assert_eq!(Entry::decode(&bytes), Some(entry));
        assert!((0..bytes.len()).all(|size| Entry::decode(&bytes[..size]).is_none()));
        assert!(Entry::decode(&[bytes, vec![0]].concat()).is_none());
    }

    /// 比實際會出現的都長的算式也放得進一則事件。
    #[test]
    fn the_longest_formula_fits() {
        let steps = Code::ALL.iter().take(18).map(|code| Step { code: *code, value: n(9999).raw(), after: n(9999).raw() }).collect();
        let entry = Entry { player: 10, source: 1 << 20, target: 1 << 20, ability: 1, path: 1, steps, amounts: [n(9999).raw(); 3],
            source_attributes: Some([n(20000).raw(); 6]), target_attributes: Some([n(20000).raw(); 6]), ..Entry::default() };
        assert!(entry.encode().len() <= Entry::MOST, "{}", entry.encode().len());
    }
}
