//! 階段 3.4：每次調度程式勾選時都會耗盡「PendingPlayerInputs」。
//!
//! Lockstep runtime consumer 將每個 TickBatch 的
//! `(player_id, PlayerInput)` 寫入資源。這
//! 系統依序消耗它們（清除資源，這樣過時的輸入就不會
//! 累積）並將每個變體路由到適當的遊戲端
//! 處理程序。
//!
//! 路由刻意保持輕量：需要 `&mut World` 寫入的變體會先推進 pending queue，
//! 再由 `GameProcessor` 在 dispatcher input routing 之後、script dispatch
//! 之前統一 drain。

#[cfg(feature = "kcp")]
use specs::{Read, Write};

use crate::comp::ecs::{Job, System};
use crate::comp::PendingPlayerInputs;
#[cfg(feature = "kcp")]
use crate::comp::{
    CurrentCreepWave, GamePause, GameSpeed, PendingAbilityCastQueue, PendingAbilityUpgradeQueue,
    AdmittedCommandIdentities, PendingSummonerCastQueue, PendingWardPlacementQueue,
    PendingDebugCreepSpawnQueue, PendingHeroCommandClearQueue, PendingHeroCommandKind,
    PendingItemUseQueue, PendingMoveQueue, PendingTowerAbilityCastQueue, PendingTowerSellQueue,
    PendingTowerSpawnQueue, PendingTowerTargetPriorityQueue, PendingTowerUpgradeQueue, SandboxMode,
    Time, TowerTargetPriority,
};

#[derive(Default)]
pub struct Sys;

#[cfg(feature = "kcp")]
impl<'a> System<'a> for Sys {
    type SystemData = (
        Write<'a, PendingPlayerInputs>,
        Write<'a, CurrentCreepWave>,
        Write<'a, GamePause>,
        Write<'a, GameSpeed>,
        Read<'a, Time>,
        Write<'a, PendingTowerSpawnQueue>,
        Write<'a, PendingTowerSellQueue>,
        Write<'a, PendingTowerUpgradeQueue>,
        Write<'a, PendingAbilityUpgradeQueue>,
        Write<'a, PendingAbilityCastQueue>,
        Write<'a, PendingSummonerCastQueue>,
        Write<'a, PendingWardPlacementQueue>,
        Write<'a, AdmittedCommandIdentities>,
        Write<'a, PendingItemUseQueue>,
        Write<'a, PendingMoveQueue>,
        Write<'a, PendingHeroCommandClearQueue>,
        Write<'a, PendingTowerTargetPriorityQueue>,
        Write<'a, PendingDebugCreepSpawnQueue>,
        Write<'a, PendingTowerAbilityCastQueue>,
        Read<'a, SandboxMode>,
        Option<Write<'a, crate::runtime::MobaMatch>>,
        (Option<Write<'a, super::super::held_orders::HeldOrders>>, super::super::held_orders::Casters<'a>),
    );

    const NAME: &'static str = "player_input";

    fn run(
        _job: &mut Job<Self>,
        (
            mut pending,
            mut cw,
            mut pause,
            mut speed,
            time,
            mut tower_q,
            mut sell_q,
            mut upgrade_q,
            mut ability_q,
            mut cast_q,
            mut summoner_q,
            mut ward_q,
            mut admitted,
            mut item_q,
            mut move_q,
            mut clear_q,
            mut target_priority_q,
            mut debug_spawn_q,
            mut tower_ability_cast_q,
            sandbox_mode,
            mut combat_match,
            (mut held, casters),
        ): Self::SystemData,
    ) {
        if pending.inputs.is_empty() && held.as_ref().is_none_or(|held| held.is_empty()) {
            return;
        }
        let target_tick = pending.tick;
        let totaltime = time.0 as f32;
        let drained: Vec<_> = pending.inputs.drain(..).collect();
        let admitted_rows = std::mem::take(&mut admitted.rows);
        log::trace!(
            "player_input_tick: draining {} inputs for tick {}",
            drained.len(),
            target_tick
        );
        // What a hero cannot do yet waits its turn (held_orders.rs).
        let rows = drained.into_iter().enumerate().map(|(index, (player_id, input))| {
            let row = admitted_rows.get(index);
            super::super::held_orders::Order { player_id, input, correlation: row.map_or(0, |row| row.correlation),
                actor_generation: row.and_then(|row| row.actor_generation) }
        }).collect();
        let rows = match held.as_mut() { Some(held) => held.sort(rows, &casters), None => rows };
        for super::super::held_orders::Order { player_id, input, correlation, actor_generation } in rows {
            if let Some(omoba_core::runtime::PlayerInputEnum::CombatPreferences(update)) = input.action.as_ref() {
                if let (Ok(raw), Some(state)) = (crate::runtime::combat_transport::validate_update(update), combat_match.as_mut()) {
                    if let Err(reason) = state.admit_combat_preferences(player_id, player_id, raw, update.idle_auto_attack) {
                        log::warn!("combat preferences rejected for owner {}: {:?}", player_id, reason);
                    }
                }
                continue;
            }
            route_input(
                player_id,
                target_tick,
                input,
                &mut cw,
                &mut pause,
                &mut speed,
                totaltime,
                &mut tower_q,
                &mut sell_q,
                &mut upgrade_q,
                &mut ability_q,
                &mut cast_q,
                &mut summoner_q,
                &mut ward_q,
                &mut item_q,
                &mut move_q,
                &mut clear_q,
                &mut target_priority_q,
                &mut debug_spawn_q,
                &mut tower_ability_cast_q,
                sandbox_mode.0,
                correlation,
                actor_generation,
            );
        }
    }
}

#[cfg(not(feature = "kcp"))]
impl<'a> System<'a> for Sys {
    // 非 kcp build 只有空 marker resource，沒有內容需要 drain。
    type SystemData = specs::Read<'a, PendingPlayerInputs>;

    const NAME: &'static str = "player_input";

    fn run(_job: &mut Job<Self>, _: Self::SystemData) {}
}

#[cfg(feature = "kcp")]
fn route_input(
    player_id: u32,
    tick: u32,
    input: omoba_core::runtime::PlayerInput,
    cw: &mut CurrentCreepWave,
    pause: &mut GamePause,
    speed: &mut GameSpeed,
    totaltime: f32,
    tower_q: &mut PendingTowerSpawnQueue,
    sell_q: &mut PendingTowerSellQueue,
    upgrade_q: &mut PendingTowerUpgradeQueue,
    ability_q: &mut PendingAbilityUpgradeQueue,
    cast_q: &mut PendingAbilityCastQueue,
    summoner_q: &mut PendingSummonerCastQueue,
    ward_q: &mut PendingWardPlacementQueue,
    item_q: &mut PendingItemUseQueue,
    move_q: &mut PendingMoveQueue,
    clear_q: &mut PendingHeroCommandClearQueue,
    target_priority_q: &mut PendingTowerTargetPriorityQueue,
    debug_spawn_q: &mut PendingDebugCreepSpawnQueue,
    tower_ability_cast_q: &mut PendingTowerAbilityCastQueue,
    sandbox_mode: bool,
    admitted_correlation: u32,
    actor_generation: Option<u32>,
) {
    use omoba_core::runtime::PlayerInputEnum;

    match input.action {
        Some(PlayerInputEnum::StartRound(_)) => {
            // TD：客戶按下「開始回合」。翻轉 is_running 所以 cree_wave_tick
            // 開始發射下一波。 wave_start_time 每個蠕動錨點
            // 回合開始時出現延誤。
            if !cw.is_running {
                cw.is_running = true;
                cw.wave_start_time = totaltime;
                log::info!(
                    "player_input_tick: pid={} tick={} StartRound → wave={} start_time={:.2}",
                    player_id,
                    tick,
                    cw.wave,
                    totaltime,
                );
                clear_q.requests.push(player_id);
            } else {
                log::warn!(
                    "player_input_tick: pid={} tick={} StartRound ignored (round already running)",
                    player_id,
                    tick,
                );
            }
        }
        Some(PlayerInputEnum::TogglePause(_)) => {
            pause.is_paused = !pause.is_paused;
            log::info!(
                "player_input_tick: pid={} tick={} TogglePause → {}",
                player_id,
                tick,
                if pause.is_paused { "paused" } else { "resumed" }
            );
        }
        Some(PlayerInputEnum::ToggleGameSpeed(_)) => {
            speed.toggle_between_1x_and_2x();
            log::info!(
                "player_input_tick: pid={} tick={} ToggleGameSpeed → {}x",
                player_id,
                tick,
                speed.multiplier()
            );
        }
        Some(PlayerInputEnum::NoOp(_)) => {
            // 僅確認 - 保持活動心跳，沒有副作用。
        }
        Some(PlayerInputEnum::OwnedSummonOrder(order)) => {
            // Each step of a summon order names itself in the log (E627).
            if let Err(reason)=super::super::summon_orders::decode(&order) {
                log::info!("OwnedSummonOrder dropped pid={} tick={} operation={} reason={}",player_id,tick,order.operation,reason);
                return;
            }
            let count=move_q.requests.iter().filter(|pending|pending.owner_pid==player_id
                && matches!(&pending.kind,PendingHeroCommandKind::OwnedSummonOrder {..})).count();
            if count>=32 {log::info!("OwnedSummonOrder dropped pid={} tick={} reason=queue_full",player_id,tick);return;}
            log::info!("OwnedSummonOrder queued pid={} tick={} operation={} ability='{}'",player_id,tick,order.operation,order.ability);
            move_q.requests.push(crate::comp::PendingHeroCommand { admitted_correlation,owner_pid:player_id,queued:false,
                kind:PendingHeroCommandKind::OwnedSummonOrder {order}});
        }
        // Client references must be resolved by the authenticated edge first.
        Some(PlayerInputEnum::SummonCommand(_)) => return,
        Some(PlayerInputEnum::MoveTo(m)) => {
            let (x, y) = m.target.map(|v| (v.x, v.y)).unwrap_or((0, 0));
            log::info!(
                "player_input_tick: pid={} tick={} MoveTo target_raw=({}, {}) queued={}",
                player_id,
                tick,
                x,
                y,
                m.queued,
            );
            // 遵循 PendingMoveQueue：將 MoveTarget 寫入玩家的佇列中
            // 英雄需要加入系統儲存的（英雄、派系）
            // 已經可以了，但是我們保持隊列模式的對稱性
            // 與 TowerPlace/Sell/Upgrade/ItemUse — 透過
            // 雙方調度後的“GameProcessor::drain_pending_moves”
            // 主機和副本。
            let pos = omoba_sim::Vec2::new(
                omoba_sim::Fixed64::from_raw(x as i64),
                omoba_sim::Fixed64::from_raw(y as i64),
            );
            move_q.requests.push(crate::comp::PendingHeroCommand { admitted_correlation,
                owner_pid: player_id,
                queued: m.queued,
                kind: PendingHeroCommandKind::MoveTo { pos },
            });
        }
        Some(PlayerInputEnum::AttackMove(a)) => {
            let (x, y) = a.target.map(|v| (v.x, v.y)).unwrap_or((0, 0));
            log::info!(
                "player_input_tick: pid={} tick={} AttackMove target_raw=({}, {}) queued={}",
                player_id,
                tick,
                x,
                y,
                a.queued,
            );
            let pos = omoba_sim::Vec2::new(
                omoba_sim::Fixed64::from_raw(x as i64),
                omoba_sim::Fixed64::from_raw(y as i64),
            );
            move_q.requests.push(crate::comp::PendingHeroCommand { admitted_correlation,
                owner_pid: player_id,
                queued: a.queued,
                kind: PendingHeroCommandKind::AttackMove { pos },
            });
        }
        Some(PlayerInputEnum::HoldPosition(a)) => {
            move_q.requests.push(crate::comp::PendingHeroCommand { admitted_correlation,
                owner_pid:player_id,queued:a.queued,kind:PendingHeroCommandKind::HoldPosition,
            });
        }
        Some(PlayerInputEnum::ShowcaseResetHero(_)) => {
            move_q.requests.push(crate::comp::PendingHeroCommand { admitted_correlation,
                owner_pid: player_id,
                queued: false,
                kind: PendingHeroCommandKind::ShowcaseResetHero,
            });
        }
        // 每格一開始就執行過了（cheats::begin）。
        Some(PlayerInputEnum::Cheat(_)) => {}
        Some(PlayerInputEnum::Stop(_)) => {
            move_q.requests.push(crate::comp::PendingHeroCommand { admitted_correlation,
                owner_pid: player_id,
                queued: false,
                kind: PendingHeroCommandKind::Stop,
            });
        }
        Some(PlayerInputEnum::AttackTarget(a)) => {
            log::info!(
                "player_input_tick: pid={} tick={} AttackTarget target_id={} queued={}",
                player_id,
                tick,
                a.target_id,
                a.queued,
            );
            move_q.requests.push(crate::comp::PendingHeroCommand { admitted_correlation,
                owner_pid: player_id,
                queued: a.queued,
                kind: PendingHeroCommandKind::AttackTarget {
                    target_entity_id: a.target_id,
                },
            });
        }
        Some(PlayerInputEnum::SetTowerTargetPriority(p)) => {
            let Some(priority) = map_target_priority(p.priority) else {
                log::warn!(
                    "player_input_tick: pid={} tick={} SetTowerTargetPriority ignored invalid priority={}",
                    player_id,
                    tick,
                    p.priority,
                );
                return;
            };
            log::info!(
                "player_input_tick: pid={} tick={} SetTowerTargetPriority tower={} priority={}",
                player_id,
                tick,
                p.tower_entity_id,
                priority.as_str(),
            );
            target_priority_q
                .requests
                .push(crate::comp::PendingTowerTargetPriority {
                    tower_entity_id: p.tower_entity_id,
                    priority,
                    owner_pid: player_id,
                });
        }
        Some(PlayerInputEnum::CastAbility(c)) => {
            log::info!(
                "player_input_tick: pid={} tick={} CastAbility ability_index={} target_entity={:?}",
                player_id,
                tick,
                c.ability_index,
                c.target_entity
            );
            let point = |v: &crate::game_proto::Vec2I| {
                omoba_sim::Vec2::new(
                    omoba_sim::Fixed64::from_raw(v.x as i64),
                    omoba_sim::Fixed64::from_raw(v.y as i64),
                )
            };
            let target_pos = c.target_pos.as_ref().map(point);
            cast_q.requests.push(crate::comp::PendingAbilityCast {
                ability_index: c.ability_index,
                target_pos,
                // An end without its start means nothing.
                vector_end: c.vector_end.as_ref().filter(|_| target_pos.is_some()).map(point),
                target_entity: c.target_entity,
                owner_pid: player_id,
                correlation: admitted_correlation,
            });
        }
        Some(PlayerInputEnum::UpgradeAbility(u)) => {
            log::info!(
                "player_input_tick: pid={} tick={} UpgradeAbility ability_index={}",
                player_id,
                tick,
                u.ability_index,
            );
            ability_q.requests.push(crate::comp::PendingAbilityUpgrade {
                ability_index: u.ability_index,
                owner_pid: player_id,
                correlation: admitted_correlation,
            });
        }
        Some(PlayerInputEnum::TowerPlace(t)) => {
            let pos_raw = t.pos.as_ref();
            let (px, py) = pos_raw.map(|v| (v.x, v.y)).unwrap_or((0, 0));
            log::info!(
                "player_input_tick: pid={} tick={} TowerPlace kind_id={} pos_raw=({}, {})",
                player_id,
                tick,
                t.tower_kind_id,
                px,
                py,
            );
            // 遵循 PendingTowerSpawnQueue：spawn_td_tower 需要 &mut World
            // （TowerTemplateRegistry 尋找 + 實體建立 + ScriptEvent::
            // 產生推送），這是“系統”規格無法借用的。隊列是
            // 在主機和副本上調度後立即耗盡
            // `GameProcessor::drain_pending_tower_spawns`。
            let pos = omoba_sim::Vec2::new(
                omoba_sim::Fixed64::from_raw(px as i64),
                omoba_sim::Fixed64::from_raw(py as i64),
            );
            tower_q.requests.push(crate::comp::PendingTowerSpawn {
                kind_id: t.tower_kind_id,
                pos,
                owner_pid: player_id,
            });
        }
        Some(PlayerInputEnum::TowerUpgrade(u)) => {
            log::info!(
                "player_input_tick: pid={} tick={} TowerUpgrade eid={} path={} level={}",
                player_id,
                tick,
                u.tower_entity_id,
                u.path,
                u.level,
            );
            // 遵循 PendingTowerUpgradeQueue：規則驗證 + Gold
            // 扣除 + Tower.upgrade_levels 寫入 + BuffStore 添加
            // StatMod 效果都需要“&mut World”，其中一個規格為“System”
            // 借不到。在主機和主機上發送後立即排空
            // 透過“GameProcessor::drain_pending_tower_upgrades”複製。
            //
            // `level` 被處理程序視為提示 - 實際的
            // 目標液位是根據塔的當前電流計算的
            // `upgrade_levels[path] + 1` 所以一個過時的客戶端（一個沒有
            // 但仍透過快照觀察到實體的upgrade_levels）
            // 產生正確的結果。
            upgrade_q.requests.push(crate::comp::PendingTowerUpgrade {
                tower_entity_id: u.tower_entity_id,
                path: u.path as u8,
                level: u.level as u8,
                owner_pid: player_id,
            });
        }
        Some(PlayerInputEnum::TowerAbilityCast(c)) => {
            log::info!(
                "player_input_tick: pid={} tick={} TowerAbilityCast eid={} ability={}",
                player_id,
                tick,
                c.tower_entity_id,
                c.ability_id,
            );
            tower_ability_cast_q
                .requests
                .push(crate::comp::PendingTowerAbilityCast {
                    tower_entity_id: c.tower_entity_id,
                    ability_id: c.ability_id,
                    owner_pid: player_id,
                });
        }
        Some(PlayerInputEnum::TowerSell(s)) => {
            log::info!(
                "player_input_tick: pid={} tick={} TowerSell tower_entity_id={}",
                player_id,
                tick,
                s.tower_entity_id,
            );
            // 遵循 PendingTowerSellQueue：退款 + 實體刪除 + buff
            // 清理所有需要 `&mut World` （閱讀 TowerTemplateRegistry +
            // TowerUpgradeRegistry，寫入Gold存儲，寫入BuffStore，
            // 刪除實體），這是「系統」規範無法借用的。瀝乾
            // 在主機和副本上分派後立即透過
            // `GameProcessor::drain_pending_tower_sells`。
            sell_q.requests.push(crate::comp::PendingTowerSell {
                tower_entity_id: s.tower_entity_id,
                owner_pid: player_id,
            });
        }
        Some(PlayerInputEnum::ItemUse(i)) => {
            log::info!(
                "player_input_tick: pid={} tick={} ItemUse slot={} target_entity={:?}",
                player_id,
                tick,
                i.item_slot,
                i.target_entity,
            );
            // 遵循 PendingItemUseQueue：ItemRegistry 讀取 + Inventory
            // write + CProperty (HP / msd) 寫入所有需要的`&mut World`。
            // 透過在主機和副本上調度後立即耗盡
            // `GameProcessor::drain_pending_item_uses`。
            item_q.requests.push(crate::comp::PendingItemAction::Use(
                super::super::game_processor::pending_item_use_from_command(player_id, &i),
            ));
        }
        Some(PlayerInputEnum::ItemBuy(i)) => {
            item_q.requests.push(crate::comp::PendingItemAction::Shop {
                owner_pid: player_id,
                command: crate::runtime::shop::ShopCommand::Buy(i.item_id),
            });
        }
        Some(PlayerInputEnum::ItemSell(i)) => {
            item_q.requests.push(crate::comp::PendingItemAction::Shop {
                owner_pid: player_id,
                command: crate::runtime::shop::ShopCommand::Sell(i.item_slot as usize),
            });
        }
        Some(PlayerInputEnum::ShopUndo(undo)) => {
            // Newest is pinned before this route. A remaining Newest, or any other
            // shape, is sequence 0 and cannot bind a later purchase.
            let request = match (undo.mode, undo.sequence) {
                (crate::runtime::shop_undo_wire::SHOP_UNDO_MODE_SEQUENCE, sequence) => {
                    crate::runtime::shop::ShopUndoRequest::Sequence(sequence)
                }
                _ => crate::runtime::shop::ShopUndoRequest::Sequence(0),
            };
            item_q.requests.push(crate::comp::PendingItemAction::Undo {
                owner_pid: player_id,
                request,
            });
        }
        Some(PlayerInputEnum::DebugSpawnCreep(d)) => {
            log::info!(
                "player_input_tick: pid={} tick={} DebugSpawnCreep emitter_index={} count={}",
                player_id,
                tick,
                d.emitter_index,
                d.count,
            );
            // 安全性閘門：DebugSpawnCreep 是 BTD6 風格沙箱「發送氣球」除錯
            // 工具，絕不能在正式對戰生效（否則任何 client 都能無限生怪）。
            // 這裡是權威後端，唯一能真正擋下惡意/被竄改 client 的地方——
            // 前端隱藏按鈕只是體驗優化，不是安全邊界。
            if sandbox_mode {
                // 沙箱測試生怪：creep_wave::Sys 每 tick 開頭 drain（該系統
                // 已有 creep_emiters / paths / outcomes 存取權限）。
                debug_spawn_q
                    .requests
                    .push(crate::comp::PendingDebugCreepSpawn {
                        emitter_index: d.emitter_index,
                        count: d.count.max(1),
                    });
            } else {
                log::warn!(
                    "DebugSpawnCreep rejected: not a sandbox session (pid={} tick={})",
                    player_id,
                    tick
                );
            }
        }
        // Authority MobaMatch consumes Recall before dispatch; other modes do not support it.
        Some(PlayerInputEnum::Recall(_)) => {}
        Some(PlayerInputEnum::SummonerCast(cast)) => {
            if summoner_q.tick != Some(tick) {
                summoner_q.tick = Some(tick);
                summoner_q.requests.clear();
                summoner_q.receipts.clear();
            }
            if summoner_q.requests.iter().any(|pending| pending.owner_pid == player_id) {
                summoner_q.receipts.push(crate::comp::SummonerCastReceipt {
                    player_id,
                    slot: cast.slot,
                    stage: crate::runtime::summoner_transport::SummonerReceiptStage::AdmissionRejected,
                    code: "QUEUED_SUMMONER_CAST",
                    effect_class: None,
                });
                return;
            }
            match crate::runtime::summoner_transport::admit_summoner_cast(cast.slot, cast.x_raw, cast.y_raw) {
                Ok(request) => {
                    summoner_q.receipts.push(crate::comp::SummonerCastReceipt {
                        player_id,
                        slot: cast.slot,
                        stage: crate::runtime::summoner_transport::SummonerReceiptStage::Admitted,
                        code: crate::runtime::summoner_transport::RECEIPT_ADMITTED,
                        effect_class: None,
                    });
                    summoner_q.requests.push(crate::comp::PendingSummonerCast {
                        owner_pid: player_id,
                        request,
                    });
                }
                Err(code) => summoner_q.receipts.push(crate::comp::SummonerCastReceipt {
                    player_id,
                    slot: cast.slot,
                    stage: crate::runtime::summoner_transport::SummonerReceiptStage::AdmissionRejected,
                    code,
                    effect_class: None,
                }),
            }
        }
        Some(PlayerInputEnum::WardPlacement(placement)) => {
            crate::runtime::route_admitted_ward_placement(
                player_id,
                tick,
                &placement,
                admitted_correlation,
                actor_generation,
                ward_q,
            );
        }
        // Processed in ordered input admission above, never queued as movement.
        Some(PlayerInputEnum::CombatPreferences(_)) => {}
        Some(PlayerInputEnum::InputScheme(_)) => {}
        Some(PlayerInputEnum::Direction(_)) => {} // consumed by ordered authority pre-dispatch admission
        None => {
            log::warn!(
                "player_input_tick: pid={} tick={} input action is None (malformed proto?)",
                player_id,
                tick
            );
        }
    }
}

#[cfg(feature = "kcp")]
fn map_target_priority(raw: i32) -> Option<TowerTargetPriority> {
    match raw {
        0 => Some(TowerTargetPriority::First),
        1 => Some(TowerTargetPriority::Last),
        2 => Some(TowerTargetPriority::Nearest),
        3 => Some(TowerTargetPriority::Farthest),
        4 => Some(TowerTargetPriority::HighestHealth),
        5 => Some(TowerTargetPriority::LowestHealth),
        _ => None,
    }
}

#[cfg(all(test, feature = "kcp"))]
mod tests {
    use super::*;
    use omoba_core::runtime::{
        AttackMove, AttackTarget, DebugSpawnCreep, PlayerInput, PlayerInputEnum,
        SetTowerTargetPriority, TargetPriority, ToggleGameSpeed, TogglePause,
        TowerAbilityCastInput, Vec2I,
    };

    #[allow(clippy::too_many_arguments)]
    fn route_input(
        player_id: u32,
        tick: u32,
        input: PlayerInput,
        cw: &mut CurrentCreepWave,
        pause: &mut GamePause,
        speed: &mut GameSpeed,
        totaltime: f32,
        tower_q: &mut PendingTowerSpawnQueue,
        sell_q: &mut PendingTowerSellQueue,
        upgrade_q: &mut PendingTowerUpgradeQueue,
        ability_q: &mut PendingAbilityUpgradeQueue,
        cast_q: &mut PendingAbilityCastQueue,
        item_q: &mut PendingItemUseQueue,
        move_q: &mut PendingMoveQueue,
        clear_q: &mut PendingHeroCommandClearQueue,
        target_priority_q: &mut PendingTowerTargetPriorityQueue,
        debug_spawn_q: &mut PendingDebugCreepSpawnQueue,
        tower_ability_cast_q: &mut PendingTowerAbilityCastQueue,
        sandbox_mode: bool,
    ) {
        let mut summoner_q = PendingSummonerCastQueue::default();
        let mut ward_q = PendingWardPlacementQueue::default();
        super::route_input(
            player_id, tick, input, cw, pause, speed, totaltime, tower_q, sell_q, upgrade_q,
            ability_q, cast_q, &mut summoner_q, &mut ward_q, item_q, move_q, clear_q, target_priority_q,
            debug_spawn_q, tower_ability_cast_q, sandbox_mode, 0, None,
        );
    }

    #[test]
    fn a_vector_cast_reaches_the_queue_with_its_end_only_beside_its_start() {
        let (start, end) = (Some(Vec2I { x: 1024, y: -2048 }), Some(Vec2I { x: 3072, y: 0 }));
        for (target_pos, vector_end, wanted) in [(start, end, true), (start, None, false), (None, end, false)] {
            let mut cast_q = PendingAbilityCastQueue::default();
            route_input(
                1, 1,
                PlayerInput { action: Some(PlayerInputEnum::CastAbility(crate::game_proto::CastAbility {
                    ability_index: 2, target_pos, vector_end, ..Default::default() })) },
                &mut CurrentCreepWave::default(), &mut GamePause::default(), &mut GameSpeed::default(), 0.0,
                &mut PendingTowerSpawnQueue::default(), &mut PendingTowerSellQueue::default(),
                &mut PendingTowerUpgradeQueue::default(), &mut PendingAbilityUpgradeQueue::default(), &mut cast_q,
                &mut PendingItemUseQueue::default(), &mut PendingMoveQueue::default(),
                &mut PendingHeroCommandClearQueue::default(), &mut PendingTowerTargetPriorityQueue::default(),
                &mut PendingDebugCreepSpawnQueue::default(), &mut PendingTowerAbilityCastQueue::default(), false,
            );
            let got = cast_q.requests[0].vector_end;
            assert_eq!(got.map(|p| (p.x.raw(), p.y.raw())), wanted.then_some((3072, 0)));
        }
    }

    #[test]
    fn tower_ability_cast_input_routes_to_pending_queue() {
        let mut cw = CurrentCreepWave::default();
        let mut pause = GamePause::default();
        let mut speed = GameSpeed::default();
        let mut tower_q = PendingTowerSpawnQueue::default();
        let mut sell_q = PendingTowerSellQueue::default();
        let mut upgrade_q = PendingTowerUpgradeQueue::default();
        let mut ability_q = PendingAbilityUpgradeQueue::default();
        let mut cast_q = PendingAbilityCastQueue::default();
        let mut item_q = PendingItemUseQueue::default();
        let mut move_q = PendingMoveQueue::default();
        let mut clear_q = PendingHeroCommandClearQueue::default();
        let mut target_priority_q = PendingTowerTargetPriorityQueue::default();
        let mut debug_spawn_q = PendingDebugCreepSpawnQueue::default();
        let mut tower_ability_cast_q = PendingTowerAbilityCastQueue::default();

        route_input(
            7,
            42,
            PlayerInput {
                action: Some(PlayerInputEnum::TowerAbilityCast(TowerAbilityCastInput {
                    tower_entity_id: 123,
                    ability_id: "boomerang_turbo_charge".to_string(),
                })),
            },
            &mut cw,
            &mut pause,
            &mut speed,
            0.0,
            &mut tower_q,
            &mut sell_q,
            &mut upgrade_q,
            &mut ability_q,
            &mut cast_q,
            &mut item_q,
            &mut move_q,
            &mut clear_q,
            &mut target_priority_q,
            &mut debug_spawn_q,
            &mut tower_ability_cast_q,
            true,
        );

        assert_eq!(tower_ability_cast_q.requests.len(), 1);
        let request = &tower_ability_cast_q.requests[0];
        assert_eq!(request.owner_pid, 7);
        assert_eq!(request.tower_entity_id, 123);
        assert_eq!(request.ability_id, "boomerang_turbo_charge");
    }

    #[test]
    fn routes_toggle_pause_to_authoritative_pause_state() {
        let mut cw = CurrentCreepWave::default();
        let mut pause = GamePause::default();
        let mut speed = GameSpeed::default();
        let mut tower_q = PendingTowerSpawnQueue::default();
        let mut sell_q = PendingTowerSellQueue::default();
        let mut upgrade_q = PendingTowerUpgradeQueue::default();
        let mut ability_q = PendingAbilityUpgradeQueue::default();
        let mut cast_q = PendingAbilityCastQueue::default();
        let mut item_q = PendingItemUseQueue::default();
        let mut move_q = PendingMoveQueue::default();
        let mut clear_q = PendingHeroCommandClearQueue::default();
        let mut target_priority_q = PendingTowerTargetPriorityQueue::default();
        let mut debug_spawn_q = PendingDebugCreepSpawnQueue::default();

        route_input(
            7,
            42,
            PlayerInput {
                action: Some(PlayerInputEnum::TogglePause(TogglePause {})),
            },
            &mut cw,
            &mut pause,
            &mut speed,
            0.0,
            &mut tower_q,
            &mut sell_q,
            &mut upgrade_q,
            &mut ability_q,
            &mut cast_q,
            &mut item_q,
            &mut move_q,
            &mut clear_q,
            &mut target_priority_q,
            &mut debug_spawn_q,
            &mut PendingTowerAbilityCastQueue::default(),
            true,
        );
        assert!(pause.is_paused);

        route_input(
            7,
            43,
            PlayerInput {
                action: Some(PlayerInputEnum::TogglePause(TogglePause {})),
            },
            &mut cw,
            &mut pause,
            &mut speed,
            0.0,
            &mut tower_q,
            &mut sell_q,
            &mut upgrade_q,
            &mut ability_q,
            &mut cast_q,
            &mut item_q,
            &mut move_q,
            &mut clear_q,
            &mut target_priority_q,
            &mut debug_spawn_q,
            &mut PendingTowerAbilityCastQueue::default(),
            true,
        );
        assert!(!pause.is_paused);
    }

    #[test]
    fn routes_toggle_game_speed_between_normal_and_double_speed() {
        let mut cw = CurrentCreepWave::default();
        let mut pause = GamePause::default();
        let mut speed = GameSpeed::default();
        let mut tower_q = PendingTowerSpawnQueue::default();
        let mut sell_q = PendingTowerSellQueue::default();
        let mut upgrade_q = PendingTowerUpgradeQueue::default();
        let mut ability_q = PendingAbilityUpgradeQueue::default();
        let mut cast_q = PendingAbilityCastQueue::default();
        let mut item_q = PendingItemUseQueue::default();
        let mut move_q = PendingMoveQueue::default();
        let mut clear_q = PendingHeroCommandClearQueue::default();
        let mut target_priority_q = PendingTowerTargetPriorityQueue::default();
        let mut debug_spawn_q = PendingDebugCreepSpawnQueue::default();

        route_input(
            7,
            42,
            PlayerInput {
                action: Some(PlayerInputEnum::ToggleGameSpeed(ToggleGameSpeed {})),
            },
            &mut cw,
            &mut pause,
            &mut speed,
            0.0,
            &mut tower_q,
            &mut sell_q,
            &mut upgrade_q,
            &mut ability_q,
            &mut cast_q,
            &mut item_q,
            &mut move_q,
            &mut clear_q,
            &mut target_priority_q,
            &mut debug_spawn_q,
            &mut PendingTowerAbilityCastQueue::default(),
            true,
        );
        assert_eq!(speed.multiplier(), 2);

        route_input(
            7,
            43,
            PlayerInput {
                action: Some(PlayerInputEnum::ToggleGameSpeed(ToggleGameSpeed {})),
            },
            &mut cw,
            &mut pause,
            &mut speed,
            0.0,
            &mut tower_q,
            &mut sell_q,
            &mut upgrade_q,
            &mut ability_q,
            &mut cast_q,
            &mut item_q,
            &mut move_q,
            &mut clear_q,
            &mut target_priority_q,
            &mut debug_spawn_q,
            &mut PendingTowerAbilityCastQueue::default(),
            true,
        );
        assert_eq!(speed.multiplier(), 1);
    }

    #[test]
    fn routes_new_rts_inputs_to_pending_queues() {
        let mut cw = CurrentCreepWave::default();
        let mut pause = GamePause::default();
        let mut speed = GameSpeed::default();
        let mut tower_q = PendingTowerSpawnQueue::default();
        let mut sell_q = PendingTowerSellQueue::default();
        let mut upgrade_q = PendingTowerUpgradeQueue::default();
        let mut ability_q = PendingAbilityUpgradeQueue::default();
        let mut cast_q = PendingAbilityCastQueue::default();
        let mut item_q = PendingItemUseQueue::default();
        let mut move_q = PendingMoveQueue::default();
        let mut clear_q = PendingHeroCommandClearQueue::default();
        let mut target_priority_q = PendingTowerTargetPriorityQueue::default();
        let mut debug_spawn_q = PendingDebugCreepSpawnQueue::default();

        route_input(
            7,
            42,
            PlayerInput {
                action: Some(PlayerInputEnum::AttackMove(AttackMove {
                    target: Some(Vec2I { x: 10, y: 20 }),
                    queued: true,
                })),
            },
            &mut cw,
            &mut pause,
            &mut speed,
            0.0,
            &mut tower_q,
            &mut sell_q,
            &mut upgrade_q,
            &mut ability_q,
            &mut cast_q,
            &mut item_q,
            &mut move_q,
            &mut clear_q,
            &mut target_priority_q,
            &mut debug_spawn_q,
            &mut PendingTowerAbilityCastQueue::default(),
            true,
        );
        route_input(
            7,
            43,
            PlayerInput {
                action: Some(PlayerInputEnum::AttackTarget(AttackTarget {
                    target_id: 99,
                    queued: false,
                })),
            },
            &mut cw,
            &mut pause,
            &mut speed,
            0.0,
            &mut tower_q,
            &mut sell_q,
            &mut upgrade_q,
            &mut ability_q,
            &mut cast_q,
            &mut item_q,
            &mut move_q,
            &mut clear_q,
            &mut target_priority_q,
            &mut debug_spawn_q,
            &mut PendingTowerAbilityCastQueue::default(),
            true,
        );
        route_input(
            7,
            44,
            PlayerInput {
                action: Some(PlayerInputEnum::SetTowerTargetPriority(
                    SetTowerTargetPriority {
                        tower_entity_id: 123,
                        priority: TargetPriority::Farthest as i32,
                    },
                )),
            },
            &mut cw,
            &mut pause,
            &mut speed,
            0.0,
            &mut tower_q,
            &mut sell_q,
            &mut upgrade_q,
            &mut ability_q,
            &mut cast_q,
            &mut item_q,
            &mut move_q,
            &mut clear_q,
            &mut target_priority_q,
            &mut debug_spawn_q,
            &mut PendingTowerAbilityCastQueue::default(),
            true,
        );

        assert_eq!(move_q.requests.len(), 2);
        assert!(move_q.requests[0].queued);
        assert!(matches!(
            move_q.requests[0].kind,
            PendingHeroCommandKind::AttackMove { .. }
        ));
        assert!(matches!(
            move_q.requests[1].kind,
            PendingHeroCommandKind::AttackTarget {
                target_entity_id: 99
            }
        ));
        assert_eq!(target_priority_q.requests.len(), 1);
        assert_eq!(
            target_priority_q.requests[0].priority,
            TowerTargetPriority::Farthest
        );
    }

    /// 安全性迴歸測試：非沙箱 session（真實對戰）必須擋下
    /// DebugSpawnCreep，絕不能讓任意 client 無限生怪。
    #[test]
    fn debug_spawn_creep_rejected_when_not_sandbox() {
        let mut cw = CurrentCreepWave::default();
        let mut pause = GamePause::default();
        let mut speed = GameSpeed::default();
        let mut tower_q = PendingTowerSpawnQueue::default();
        let mut sell_q = PendingTowerSellQueue::default();
        let mut upgrade_q = PendingTowerUpgradeQueue::default();
        let mut ability_q = PendingAbilityUpgradeQueue::default();
        let mut cast_q = PendingAbilityCastQueue::default();
        let mut item_q = PendingItemUseQueue::default();
        let mut move_q = PendingMoveQueue::default();
        let mut clear_q = PendingHeroCommandClearQueue::default();
        let mut target_priority_q = PendingTowerTargetPriorityQueue::default();
        let mut debug_spawn_q = PendingDebugCreepSpawnQueue::default();

        route_input(
            7,
            42,
            PlayerInput {
                action: Some(PlayerInputEnum::DebugSpawnCreep(DebugSpawnCreep {
                    emitter_index: 0,
                    count: 5,
                })),
            },
            &mut cw,
            &mut pause,
            &mut speed,
            0.0,
            &mut tower_q,
            &mut sell_q,
            &mut upgrade_q,
            &mut ability_q,
            &mut cast_q,
            &mut item_q,
            &mut move_q,
            &mut clear_q,
            &mut target_priority_q,
            &mut debug_spawn_q,
            &mut PendingTowerAbilityCastQueue::default(),
            false, // sandbox_mode = off: this is what a real match looks like
        );

        assert!(
            debug_spawn_q.requests.is_empty(),
            "DebugSpawnCreep must be dropped by the authoritative backend when SandboxMode is off"
        );
    }

    /// Sandbox session（沙箱測試/開發環境）仍應允許 DebugSpawnCreep 正常運作。
    #[test]
    fn debug_spawn_creep_allowed_when_sandbox() {
        let mut cw = CurrentCreepWave::default();
        let mut pause = GamePause::default();
        let mut speed = GameSpeed::default();
        let mut tower_q = PendingTowerSpawnQueue::default();
        let mut sell_q = PendingTowerSellQueue::default();
        let mut upgrade_q = PendingTowerUpgradeQueue::default();
        let mut ability_q = PendingAbilityUpgradeQueue::default();
        let mut cast_q = PendingAbilityCastQueue::default();
        let mut item_q = PendingItemUseQueue::default();
        let mut move_q = PendingMoveQueue::default();
        let mut clear_q = PendingHeroCommandClearQueue::default();
        let mut target_priority_q = PendingTowerTargetPriorityQueue::default();
        let mut debug_spawn_q = PendingDebugCreepSpawnQueue::default();

        route_input(
            7,
            42,
            PlayerInput {
                action: Some(PlayerInputEnum::DebugSpawnCreep(DebugSpawnCreep {
                    emitter_index: 2,
                    count: 5,
                })),
            },
            &mut cw,
            &mut pause,
            &mut speed,
            0.0,
            &mut tower_q,
            &mut sell_q,
            &mut upgrade_q,
            &mut ability_q,
            &mut cast_q,
            &mut item_q,
            &mut move_q,
            &mut clear_q,
            &mut target_priority_q,
            &mut debug_spawn_q,
            &mut PendingTowerAbilityCastQueue::default(),
            true, // sandbox_mode = on
        );

        assert_eq!(debug_spawn_q.requests.len(), 1);
        assert_eq!(debug_spawn_q.requests[0].emitter_index, 2);
        assert_eq!(debug_spawn_q.requests[0].count, 5);
    }

    #[test]
    fn stop_command_routes_as_immediate_pending_clear() {
        let mut cw = CurrentCreepWave::default();
        let mut pause = GamePause::default();
        let mut speed = GameSpeed::default();
        let mut tower_q = PendingTowerSpawnQueue::default();
        let mut sell_q = PendingTowerSellQueue::default();
        let mut upgrade_q = PendingTowerUpgradeQueue::default();
        let mut ability_q = PendingAbilityUpgradeQueue::default();
        let mut cast_q = PendingAbilityCastQueue::default();
        let mut item_q = PendingItemUseQueue::default();
        let mut move_q = PendingMoveQueue::default();
        let mut clear_q = PendingHeroCommandClearQueue::default();
        let mut target_priority_q = PendingTowerTargetPriorityQueue::default();
        let mut debug_spawn_q = PendingDebugCreepSpawnQueue::default();
        route_input(
            7,
            3,
            PlayerInput { action: Some(PlayerInputEnum::Stop(crate::game_proto::Stop {})) },
            &mut cw,
            &mut pause,
            &mut speed,
            0.0,
            &mut tower_q,
            &mut sell_q,
            &mut upgrade_q,
            &mut ability_q,
            &mut cast_q,
            &mut item_q,
            &mut move_q,
            &mut clear_q,
            &mut target_priority_q,
            &mut debug_spawn_q,
            &mut PendingTowerAbilityCastQueue::default(),
            false,
        );
        assert_eq!(move_q.requests.len(), 1);
        assert_eq!(move_q.requests[0].owner_pid, 7);
        assert!(!move_q.requests[0].queued);
        assert!(matches!(move_q.requests[0].kind, PendingHeroCommandKind::Stop));
        assert!(clear_q.requests.is_empty());
    }

    #[test]
    fn summoner_wire_admission_rejects_malformed_slot_point_and_queue() {
        let mut queues = (
            CurrentCreepWave::default(), GamePause::default(), GameSpeed::default(),
            PendingTowerSpawnQueue::default(), PendingTowerSellQueue::default(),
            PendingTowerUpgradeQueue::default(), PendingAbilityUpgradeQueue::default(),
            PendingAbilityCastQueue::default(), PendingItemUseQueue::default(),
            PendingMoveQueue::default(), PendingHeroCommandClearQueue::default(),
            PendingTowerTargetPriorityQueue::default(), PendingDebugCreepSpawnQueue::default(),
            PendingTowerAbilityCastQueue::default(), PendingSummonerCastQueue::default(),
        );
        let cast = |slot, x: Option<i64>, y: Option<i64>| PlayerInput {
            action: Some(PlayerInputEnum::SummonerCast(crate::game_proto::SummonerCast { slot, x_raw: x, y_raw: y })),
        };
        let route = |queues: &mut (_, _, _, _, _, _, _, _, _, _, _, _, _, _, PendingSummonerCastQueue), input| {
            let mut ward_q = PendingWardPlacementQueue::default();
            super::route_input(7, 4, input, &mut queues.0, &mut queues.1, &mut queues.2, 0.0,
                &mut queues.3, &mut queues.4, &mut queues.5, &mut queues.6, &mut queues.7,
                &mut queues.14, &mut ward_q, &mut queues.8, &mut queues.9, &mut queues.10, &mut queues.11,
                &mut queues.12, &mut queues.13, false, 0, None);
        };
        route(&mut queues, cast(4, None, None));
        route(&mut queues, cast(0, Some(1), None));
        assert!(queues.14.requests.is_empty());
        assert!(queues.14.receipts.iter().all(|receipt| receipt.stage == crate::runtime::summoner_transport::SummonerReceiptStage::AdmissionRejected));
        route(&mut queues, cast(1, None, None));
        route(&mut queues, cast(0, Some(3), Some(4)));
        assert_eq!(queues.14.requests.len(), 1);
        assert_eq!(queues.14.requests[0].request.slot, 1);
        assert!(queues.14.receipts.iter().any(|receipt| receipt.code == "QUEUED_SUMMONER_CAST"));
        assert!(queues.9.requests.is_empty());
    }

    #[test]
    fn ward_wire_admission_rejects_wrong_slot_one_sided_point_and_duplicate_queue() {
        let mut queues = (
            CurrentCreepWave::default(), GamePause::default(), GameSpeed::default(),
            PendingTowerSpawnQueue::default(), PendingTowerSellQueue::default(),
            PendingTowerUpgradeQueue::default(), PendingAbilityUpgradeQueue::default(),
            PendingAbilityCastQueue::default(), PendingItemUseQueue::default(),
            PendingMoveQueue::default(), PendingHeroCommandClearQueue::default(),
            PendingTowerTargetPriorityQueue::default(), PendingDebugCreepSpawnQueue::default(),
            PendingTowerAbilityCastQueue::default(), PendingSummonerCastQueue::default(),
        );
        let mut ward_q = PendingWardPlacementQueue::default();
        let place = |slot, x: Option<i64>, y: Option<i64>| PlayerInput {
            action: Some(PlayerInputEnum::WardPlacement(crate::game_proto::WardPlacement { slot, x_raw: x, y_raw: y })),
        };
        let route = |queues: &mut (_, _, _, _, _, _, _, _, _, _, _, _, _, _, PendingSummonerCastQueue), ward_q: &mut PendingWardPlacementQueue, input, correlation: u32, generation: Option<u32>| {
            super::route_input(7, 4, input, &mut queues.0, &mut queues.1, &mut queues.2, 0.0,
                &mut queues.3, &mut queues.4, &mut queues.5, &mut queues.6, &mut queues.7,
                &mut queues.14, ward_q, &mut queues.8, &mut queues.9, &mut queues.10, &mut queues.11,
                &mut queues.12, &mut queues.13, false, correlation, generation);
        };
        route(&mut queues, &mut ward_q, place(1, Some(3), Some(4)), 81, Some(9));
        route(&mut queues, &mut ward_q, place(0, Some(3), None), 82, Some(9));
        route(&mut queues, &mut ward_q, place(0, None, Some(4)), 83, Some(9));
        route(&mut queues, &mut ward_q, place(0, Some(3), Some(4)), 0, Some(9));
        assert!(ward_q.requests.is_empty());
        assert!(ward_q.receipts.iter().all(|receipt| receipt.stage == crate::runtime::ward_transport::WardReceiptStage::AdmissionRejected));
        assert!(ward_q.receipts.iter().any(|receipt| receipt.code == "INVALID_WARD_SLOT"));
        assert!(ward_q.receipts.iter().any(|receipt| receipt.code == "MALFORMED_WARD_POINT"));
        assert!(ward_q.receipts.iter().any(|receipt| receipt.code == "INVALID_WARD_REQUEST_ID"));
        route(&mut queues, &mut ward_q, place(0, Some(3), Some(4)), 84, Some(9));
        route(&mut queues, &mut ward_q, place(0, Some(5), Some(6)), 85, Some(9));
        assert_eq!(ward_q.requests.len(), 1);
        assert_eq!(ward_q.requests[0].local_slot, 0);
        assert_eq!(ward_q.requests[0].source_generation, Some(9));
        assert_eq!(ward_q.requests[0].admitted_correlation, 84);
        assert!(ward_q.receipts.iter().any(|receipt| receipt.code == "QUEUED_WARD_PLACEMENT"));
        assert!(queues.9.requests.is_empty());
        assert!(queues.14.requests.is_empty());
    }
}
