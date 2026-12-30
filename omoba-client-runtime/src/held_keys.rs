//! 前搖中按的招式和道具先留在這裡，算好讓它們在前搖結束前兩格到伺服器再送（使用者 2026-12-30：「排隊中的
//! 命令就等前搖結束的前2幀送出就好」）。同一個鍵再按一次只送最後那次；不同的鍵照按的順序全部送。
//! 走開、攻擊、停止會取消前搖，所以立刻送，還留著的也不要了，和伺服器的規則一樣（`held_orders`）。
use std::time::{Duration, Instant};

use omoba_core::game_proto::{renderer_input::Intent, RendererInput};

/// 兩格。
const AHEAD: Duration = Duration::from_micros(66_667);

#[derive(Default)]
pub struct HeldKeys { rows: Vec<RendererInput>, due: Option<Instant> }

/// 一次按鍵之後要做什麼。
#[derive(Default)]
pub struct Pressed {
    pub send: Option<RendererInput>,
    /// 不送了的按鍵編號。
    pub dropped: Vec<u64>,
}

fn same_key(a: &RendererInput, b: &RendererInput) -> bool {
    match (&a.intent, &b.intent) {
        (Some(Intent::AbilityCast(a)), Some(Intent::AbilityCast(b))) => a.ability_index == b.ability_index,
        (Some(Intent::ItemUse(a)), Some(Intent::ItemUse(b))) => a.item_slot == b.item_slot,
        _ => false,
    }
}

impl HeldKeys {
    pub fn due(&self) -> Option<Instant> { self.due }

    /// `windup_ends`：自己的前搖走完的消息會在什麼時候到；`round_trip`：來回要多久。
    pub fn press(&mut self, input: RendererInput, windup_ends: Option<Instant>, round_trip: Duration, now: Instant) -> Pressed {
        match input.intent {
            Some(Intent::AbilityCast(_) | Intent::ItemUse(_)) => {
                let due = windup_ends.and_then(|ends| ends.checked_sub(AHEAD + round_trip)).filter(|due| *due > now);
                // 還有留著的就排在後面，順序才不會亂。
                if due.is_none() && self.rows.is_empty() { return Pressed { send: Some(input), dropped: Vec::new() }; }
                let mut dropped = Vec::new();
                if self.rows.last().is_some_and(|last| same_key(last, &input)) { dropped.extend(self.rows.pop().map(|row| row.request_id)); }
                self.rows.push(input);
                self.due = self.due.or(due);
                Pressed { send: None, dropped }
            }
            Some(Intent::MoveTo(_) | Intent::AttackMove(_) | Intent::AttackTarget(_) | Intent::HoldPosition(_) | Intent::Stop(_)
                | Intent::Direction(_) | Intent::Recall(_) | Intent::ShowcaseResetHero(_)) => {
                self.due = None;
                Pressed { send: Some(input), dropped: self.rows.drain(..).map(|row| row.request_id).collect() }
            }
            _ => Pressed { send: Some(input), dropped: Vec::new() },
        }
    }

    pub fn take(&mut self) -> Vec<RendererInput> { self.due = None; std::mem::take(&mut self.rows) }
}

#[cfg(test)]
mod tests {
    use super::*;
    use omoba_core::game_proto::{AbilityCastIntent, ItemUseIntent, MoveToIntent};

    fn input(request_id: u64, intent: Intent) -> RendererInput { RendererInput { request_id, intent: Some(intent), ..Default::default() } }
    fn cast(id: u64, slot: u32) -> RendererInput { input(id, Intent::AbilityCast(AbilityCastIntent { ability_index: slot, ..Default::default() })) }
    fn item(id: u64, slot: u32) -> RendererInput { input(id, Intent::ItemUse(ItemUseIntent { item_slot: slot, ..Default::default() })) }

    #[test]
    fn keys_of_a_windup_leave_together_two_ticks_before_it_ends() {
        let now = Instant::now();
        let ends = Some(now + Duration::from_millis(200));
        let trip = Duration::from_millis(30);
        let mut held = HeldKeys::default();
        assert!(held.press(cast(1, 0), None, trip, now).send.is_some(), "no windup");
        assert!(held.press(item(2, 0), ends, trip, now).send.is_none());
        assert!(held.press(cast(3, 1), ends, trip, now).send.is_none());
        assert_eq!(held.press(cast(4, 1), ends, trip, now).dropped, [3], "aimed anew");
        let due = held.due().unwrap().duration_since(now).as_millis();
        assert!((103..=104).contains(&due), "{due}");
        assert_eq!(held.take().iter().map(|row| row.request_id).collect::<Vec<_>>(), [2, 4]);
        assert!(held.due().is_none());
        assert!(held.press(item(5, 0), Some(now + Duration::from_millis(90)), trip, now).send.is_some(), "too late to wait");
        held.press(item(6, 0), ends, trip, now);
        let walk = held.press(input(7, Intent::MoveTo(MoveToIntent::default())), ends, trip, now);
        assert!(walk.send.is_some() && walk.dropped == [6] && held.due().is_none(), "walking off ends the windup and what waited");
    }
}
