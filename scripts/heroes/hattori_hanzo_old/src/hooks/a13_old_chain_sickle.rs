//! a13_old_chain_sickle（A13E_old 忍法．勾鎖鐮，舊版）：手寫的 hook，照本體 a13_chain_sickle 改成純粹傷害（D7，m3-rust-codegen-design.md §2.4）。
//!
//! 為什麼不能共用：全遊戲只有這招是「沿路徑飛、命中第一個單位後沿原路拉回」的鉤子；投射物
//! 元件沒有路徑與拉回（hook-candidates.md 複核）。行為與預期結果寫在 v3 `hooks.a13_old_chain_sickle_hook`。
//!
//! 實作：用排程逐步推進，狀態全在排程參數裡，DLL 不保存任何東西。
//! - 飛行（step 1）：每步沿施法者到第一點的方向前進 `hook_step`（原作每次 think 前進 10），
//!   到第一點後改往「第一點到第二點」的方向；沒有第二點（機器人、只點一下）就一路直飛。
//!   過了 `arm_distance` 才判定；鉤頭 `hook_width` 範圍內第一個敵人（依 id）受到 `hook_damage` 純粹傷害、
//!   帶 `a13e_old_hook_back`，轉入拉回；飛滿 `hook_distance` 或施法者死亡就結束。
//! - 拉回（step 2）：每步把目標往擲出點移動 `hook_step`，過了轉折點才命中的先拉回轉折點；到點或 `a13e_old_hook_back` 結束時加
//!   `a13e_old_phased`、移除 `a13e_old_hook_back`。
//! - 畫面：擲出、過轉折點、命中、拉回轉折點、結束各送一則 cue，每則自帶秒數，不另外記任何東西。
//!   擲出與轉彎的 `to` 只給方向，長度是秒數乘以每秒 600：最遠點常在自己隊伍的視野外，送了會被拿掉。
//!   拉回途中每 150 再送一次命中（不帶 `to`）：在草叢裡被鉤到的人，拖出來才看得到，畫面這時才接得上。
//!   綁在單位上的那一端照視野過濾，所以擲出綁施法者，不給擲出點。`end` 可能因為視野送不到，畫面要自己計時收掉。
//! 尚未做到：鉤到友方（先碰到友軍時照樣穿過，維持現狀）。
use super::super::ids::Cue;
use super::*;

pub struct Impl;

const FLY: u16 = 1;
const PULL: u16 = 2;

fn val(r: &ability_kit::Ranked<4>, cx: &Cx<'_, '_>) -> Fixed64 { r.at(cx.rank) }

/// 走這麼遠要幾秒：每個遊戲步走一個 `hook_step`，正式對局每秒 60 步。只給畫面用。
fn seconds(distance: Fixed64, cx: &Cx<'_, '_>) -> Option<Fixed64> {
    Some(distance / (val(&super::super::values::a13_old_chain_sickle::HOOK_STEP, cx) * Fixed64::from_i32(60)))
}

impl Hook for Impl {
    fn on_cast(cx: &mut Cx<'_, '_>) -> Res {
        use super::super::values::a13_old_chain_sickle as v;
        let origin = cx.pos(cx.caster)?;
        let toward = cx.target_point()?;
        let way = ability_kit::direction(origin, toward);
        if way == Vec2::ZERO { return Err("v3: a13_old_chain_sickle needs a direction"); }
        let caster = cx.caster;
        cx.apply_status(caster, &super::super::ids::status::A13E_OLD_FOLLOWTHROUGH, val(&v::FOLLOWTHROUGH, cx), &[])?;
        let mut args = vec![ability_kit::arg_point(origin), ability_kit::arg_point(way), ability_kit::arg_num(Fixed64::ZERO)];
        // 第二點和第一點重疊時沒有方向，照原作直飛。
        let turn = cx.vector_end().map_or(Vec2::ZERO, |end| ability_kit::direction(toward, end));
        if turn != Vec2::ZERO {
            args.extend([ability_kit::arg_point(toward), ability_kit::arg_point(turn)]);
        }
        cx.schedule(caster, ID, FLY, val(&v::HOOK_THINK, cx), &args)?;
        let total = val(&v::HOOK_DISTANCE, cx);
        let first = if turn == Vec2::ZERO { total } else { ability_kit::distance(origin, toward).min(total) };
        cx.cue_event(Cue::A13eHookThrowSound.as_str(), caster.into(), None, None, None);
        cx.cue_event(Cue::A13eChain.as_str(), caster.into(), Some(ability_kit::offset(origin, way, first.min(Fixed64::from_i32(600))).into()), None, seconds(first, cx));
        Ok(())
    }

    fn on_scheduled(cx: &mut Cx<'_, '_>, at: Scheduled, args: &[ScheduleArg]) -> Res {
        use super::super::values::a13_old_chain_sickle as v;
        match at.step {
            FLY => {
                let caster = cx.caster;
                let origin = ability_kit::arg_as_point(args, 0);
                let way = ability_kit::arg_as_point(args, 1);
                let flown = ability_kit::arg_as_num(args, 2) + val(&v::HOOK_STEP, cx);
                // 轉折點與之後的方向；還沒飛到、或這次沒有第二點時是 None。
                let bend = (args.len() >= 5).then(|| (ability_kit::arg_as_point(args, 3), ability_kit::arg_as_point(args, 4)))
                    .map(|(corner, turn)| (corner, turn, flown - ability_kit::distance(origin, corner)))
                    .filter(|(.., past)| *past > Fixed64::ZERO);
                let head = match bend {
                    Some((corner, turn, past)) => ability_kit::offset(corner, turn, past),
                    None => ability_kit::offset(origin, way, flown),
                };
                if !cx.alive(caster) {
                    cx.cue_event(Cue::A13eChainEnd.as_str(), head.into(), None, None, None);
                    return Ok(());
                }
                if let Some((corner, turn, past)) = bend {
                    if past <= val(&v::HOOK_STEP, cx) {
                        let rest = val(&v::HOOK_DISTANCE, cx) - ability_kit::distance(origin, corner);
                        cx.cue_event(Cue::A13eChainTurn.as_str(), corner.into(), Some(ability_kit::offset(corner, turn, rest.min(Fixed64::from_i32(100))).into()), None, seconds(rest, cx));
                    }
                }
                if flown > val(&v::ARM_DISTANCE, cx) {
                    let select = Select { types: UnitTypes::NonBuilding, include_magic_immune: true, include_invulnerable: false, include_hidden: false, include_illusions: false };
                    // v3 `radius = $hook_width`
                    if let Some(hit) = cx.enemies_in_circle(head, val(&v::HOOK_WIDTH, cx), select).into_iter().find(|u| *u != caster) {
                        cx.damage(hit, val(&v::HOOK_DAMAGE, cx), DamageKind::Pure,
                            Dmg { require_source_alive: false, no_amplify: false })?;
                        cx.apply_status(hit, &super::super::ids::status::A13E_OLD_HOOK_BACK, val(&v::PULL_MAX_TIME, cx), &[])?;
                        let mut pull = vec![ability_kit::arg_unit(hit), ability_kit::arg_point(origin)];
                        pull.extend(bend.map(|(corner, ..)| ability_kit::arg_point(corner)));
                        cx.schedule(caster, ID, PULL, val(&v::HOOK_THINK, cx), &pull)?;
                        let struck = cx.pos(hit).ok().map(Into::into);
                        cx.cue_event(Cue::A13eChainHit.as_str(), hit.into(), struck, None, Some(val(&v::PULL_MAX_TIME, cx)));
                        return Ok(());
                    }
                }
                if flown < val(&v::HOOK_DISTANCE, cx) {
                    let mut next = args.to_vec();
                    next[2] = ability_kit::arg_num(flown);
                    cx.schedule(caster, ID, FLY, val(&v::HOOK_THINK, cx), &next)?;
                } else {
                    cx.cue_event(Cue::A13eChainEnd.as_str(), head.into(), None, None, None);
                }
                Ok(())
            }
            PULL => {
                let hit = ability_kit::arg_as_unit(args, 0);
                let origin = ability_kit::arg_as_point(args, 1);
                if !cx.alive(hit) {
                    cx.cue_event(Cue::A13eChainEnd.as_str(), hit.into(), None, None, None);
                    return Ok(());
                }
                let at = cx.pos(hit)?;
                let step = val(&v::HOOK_STEP, cx);
                // 先沿第二段退回轉折點，到了就只剩擲出點。
                let corner = (args.len() >= 3).then(|| ability_kit::arg_as_point(args, 2)).filter(|corner| ability_kit::distance(at, *corner) > step);
                let straight = args.len() >= 3 && corner.is_none();
                let args = if corner.is_some() { args } else { &args[..2] };
                let goal = corner.unwrap_or(origin);
                let left = ability_kit::distance(at, origin);
                let held = cx.has_status(hit, &super::super::ids::status::A13E_OLD_HOOK_BACK);
                if !held || (corner.is_none() && left <= step) {
                    if held { cx.teleport(hit, origin, None)?; }
                    cx.apply_status(hit, &super::super::ids::status::A13E_OLD_PHASED, val(&v::PHASE_TIME, cx), &[])?;
                    cx.remove_status(hit, &super::super::ids::status::A13E_OLD_HOOK_BACK)?;
                    cx.cue_event(Cue::A13eChainEnd.as_str(), hit.into(), None, None, None);
                    return Ok(());
                }
                cx.teleport(hit, ability_kit::offset(at, ability_kit::direction(at, goal), step), None)?;
                let mark = |left: Fixed64| (left / Fixed64::from_i32(150)).raw() >> 10;
                let ahead = ability_kit::distance(at, goal);
                if mark(ahead) != mark(ahead - step) {
                    cx.cue_event(Cue::A13eChainHit.as_str(), hit.into(), None, None, Some(val(&v::PULL_MAX_TIME, cx)));
                }
                if straight { cx.cue_event(Cue::A13eChainPull.as_str(), hit.into(), None, None, seconds(left, cx)); }
                let caster = cx.caster;
                cx.schedule(caster, ID, PULL, val(&v::HOOK_THINK, cx), args)?;
                Ok(())
            }
            _ => Ok(()),
        }
    }
}
