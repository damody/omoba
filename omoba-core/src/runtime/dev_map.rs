//! 開發局的地圖：啟動時用檔案裡的地圖取代編進執行檔的那一份，改完地圖不必重建就能重開一場。
//!
//! 只有設了環境變數 `OMB_DEV_MAP`（檔案路徑）才會動作；沒設時地圖完全照編進去的資料。後端、用戶端執行期
//! 與前端都要拿同一個檔：檔案的雜湊取代地圖目錄的雜湊，兩邊不同就連不上，不會各走各的地圖。
//!
//! 檔案由 `scripts/map_reload.lua` 產生：Lua 來源經過和建置相同的檢查，再寫成 JSON。這裡把 JSON 轉成
//! 和 `omoba-template-ids/build.rs` 的 `emit_moba_maps` 相同的內容；兩邊由測試比對每一張編進去的地圖。
//! 建置那邊加欄位時，這裡要一起加：不認得的欄位會被拒絕，不會默默忽略。

use omoba_template_ids as ids;
use serde_json::{Map, Value};
use std::cell::RefCell;
use std::collections::BTreeSet;

pub const ENV: &str = "OMB_DEV_MAP";
pub const SCHEMA: &str = "omoba-dev-map/1";

/// 設了 `OMB_DEV_MAP` 就載入並取代這個程序的地圖；要在第一次查地圖之前呼叫。回傳檔案的雜湊。
pub fn install_from_env() -> Result<Option<&'static str>, String> {
    let Some(path) = std::env::var_os(ENV).filter(|path| !path.is_empty()) else { return Ok(None) };
    let shown = std::path::Path::new(&path).display().to_string();
    let text = std::fs::read_to_string(&path).map_err(|error| format!("{ENV} 讀不到 {shown}：{error}"))?;
    let maps = parse(&text).map_err(|error| format!("{ENV} 的 {shown} 不能用：{error}"))?;
    ids::install_dev_maps(maps)?;
    log::warn!("[dev-map] 使用開發地圖（只供開發）：{shown}，雜湊 {}", maps.hash);
    Ok(Some(maps.hash))
}

/// 讀出的地圖用到程序結束，所以直接留在記憶體裡。
pub fn parse(text: &str) -> Result<ids::DevMapsConst, String> {
    let value: Value = serde_json::from_str(text).map_err(|error| error.to_string())?;
    let file = Row::new("檔案", &value)?;
    if file.text("schema")? != SCHEMA {
        return Err(format!("格式不是 {SCHEMA}，請重新匯出"));
    }
    let hash = file.text("hash")?;
    if hash.is_empty() || hash.len() > 64 {
        return Err("雜湊不對".into());
    }
    let maps = file.rows("maps", map)?;
    file.done()?;
    if maps.is_empty() {
        return Err("沒有地圖".into());
    }
    Ok(ids::DevMapsConst { hash, maps })
}

type Result<T, E = String> = std::result::Result<T, E>;
type Point = (i32, i32);

fn leak<T>(list: Vec<T>) -> &'static [T] {
    Box::leak(list.into_boxed_slice())
}

/// 一個 JSON 物件；記下讀過的欄位，結束時剩下的就是不認得的。
struct Row<'a> {
    at: String,
    fields: &'a Map<String, Value>,
    seen: RefCell<BTreeSet<&'static str>>,
}

impl<'a> Row<'a> {
    fn new(at: &str, value: &'a Value) -> Result<Self> {
        let fields = value.as_object().ok_or_else(|| format!("{at} 要是物件"))?;
        let at = fields.get("id").and_then(Value::as_str).map_or_else(|| at.to_owned(), |id| format!("{at} {id}"));
        Ok(Self { at, fields, seen: RefCell::default() })
    }
    fn get(&self, name: &'static str) -> Option<&'a Value> {
        self.seen.borrow_mut().insert(name);
        self.fields.get(name).filter(|value| !value.is_null())
    }
    fn bad(&self, name: &str) -> String {
        format!("{} 的 {name} 缺少或型別不對", self.at)
    }
    fn done(&self) -> Result<()> {
        match self.fields.keys().find(|key| !self.seen.borrow().contains(key.as_str())) {
            Some(key) => Err(format!("{} 有不認得的欄位 {key}；程式比地圖資料舊，請重新建置", self.at)),
            None => Ok(()),
        }
    }

    fn maybe<T: TryFrom<i64>>(&self, name: &'static str) -> Result<Option<T>> {
        self.get(name).map(|value| value.as_i64().and_then(|n| T::try_from(n).ok()).ok_or_else(|| self.bad(name))).transpose()
    }
    fn int<T: TryFrom<i64>>(&self, name: &'static str) -> Result<T> {
        self.maybe(name)?.ok_or_else(|| self.bad(name))
    }
    /// 等於 0 時來源不寫。
    fn zero<T: TryFrom<i64> + Default>(&self, name: &'static str) -> Result<T> {
        Ok(self.maybe(name)?.unwrap_or_default())
    }
    fn flag(&self, name: &'static str, default: bool) -> Result<bool> {
        self.get(name).map_or(Ok(default), |value| value.as_bool().ok_or_else(|| self.bad(name)))
    }
    fn maybe_text(&self, name: &'static str) -> Result<Option<&'static str>> {
        let leaked = |text: &str| &*Box::leak(text.to_owned().into_boxed_str());
        self.get(name).map(|value| value.as_str().map(leaked).ok_or_else(|| self.bad(name))).transpose()
    }
    fn text(&self, name: &'static str) -> Result<&'static str> {
        self.maybe_text(name)?.ok_or_else(|| self.bad(name))
    }
    fn maybe_point(&self, name: &'static str) -> Result<Option<Point>> {
        self.get(name).map(|value| point(value).ok_or_else(|| self.bad(name))).transpose()
    }
    fn point(&self, name: &'static str) -> Result<Point> {
        self.maybe_point(name)?.ok_or_else(|| self.bad(name))
    }
    fn list<T>(&self, name: &'static str, read: impl Fn(&Value) -> Option<T>) -> Result<&'static [T]> {
        let Some(value) = self.get(name) else { return Ok(&[]) };
        let list = value.as_array().and_then(|list| list.iter().map(read).collect::<Option<Vec<_>>>());
        list.map(leak).ok_or_else(|| self.bad(name))
    }
    fn child<T>(&self, name: &'static str, read: fn(&Row) -> Result<T>) -> Result<Option<T>> {
        self.get(name).map(|value| self.read(name, value, read)).transpose()
    }
    fn rows<T>(&self, name: &'static str, read: fn(&Row) -> Result<T>) -> Result<&'static [T]> {
        let Some(value) = self.get(name) else { return Ok(&[]) };
        let list = value.as_array().ok_or_else(|| self.bad(name))?;
        list.iter().map(|value| self.read(name, value, read)).collect::<Result<Vec<_>>>().map(leak)
    }
    fn read<T>(&self, name: &str, value: &Value, read: fn(&Row) -> Result<T>) -> Result<T> {
        let row = Row::new(&format!("{}/{name}", self.at), value)?;
        let out = read(&row)?;
        row.done()?;
        Ok(out)
    }
    fn maybe_team(&self) -> Result<Option<u8>> {
        self.side("team")
    }
    fn side(&self, name: &'static str) -> Result<Option<u8>> {
        match self.get(name).map(Value::as_str) {
            None => Ok(None),
            Some(Some("goodguys")) => Ok(Some(0)),
            Some(Some("badguys")) => Ok(Some(1)),
            Some(_) => Err(self.bad(name)),
        }
    }
    fn team(&self) -> Result<u8> {
        self.maybe_team()?.ok_or_else(|| self.bad("team"))
    }
}

fn point(value: &Value) -> Option<Point> {
    let [x, y] = value.as_array()?.as_slice() else { return None };
    Some((i32::try_from(x.as_i64()?).ok()?, i32::try_from(y.as_i64()?).ok()?))
}

fn map(row: &Row) -> Result<ids::DevMapConst> {
    let tower_offset = row.int("tower_offset")?;
    let layers = row.list("tower_layers", |value| value.as_i64().and_then(|n| i32::try_from(n).ok()))?;
    let xp_scale = row.get("hero_xp_scale").map(|value| value.as_f64().ok_or_else(|| row.bad("hero_xp_scale"))).transpose()?;
    // 只給來源檢查用，對局不看。
    row.get("lane_clearance");
    let trees = row.rows("trees", tree)?;
    let tree_radius = row.zero("tree_radius")?;
    Ok(ids::DevMapConst {
        map: ids::MobaMapConst {
            base_structures: row.child("base_structures", base_structures)?,
            base_unlock: if row.text("base_unlock")? == "any_lane_towers" { ids::MobaBaseUnlockConst::AnyLaneTowers } else { ids::MobaBaseUnlockConst::AllLaneTowers },
            minion_wave: row.rows("minion_wave", minion)?,
            wave_interval_seconds: row.int("wave_interval_seconds")?,
            id: row.text("id")?,
            lane_length: row.int("lane_length")?,
            tower_offset,
            tower_hp: row.maybe("tower_hp")?.unwrap_or(1200),
            base_hp: row.maybe("base_hp")?.unwrap_or(1600),
            tower_layers: if row.get("tower_layers").is_some() { layers } else { leak(vec![tower_offset]) },
            lanes: row.rows("lanes", |lane| {
                Ok(ids::MobaLaneConst { id: lane.text("id")?, team: lane.maybe_team()?, waypoints: lane.list("waypoints", point)? })
            })?,
            jungle_camps: row.rows("jungle_camps", camp)?,
            terrain: row.rows("terrain", rect)?,
            brushes: row.rows("brushes", rect)?,
            presentation_surfaces: row.rows("presentation_surfaces", surface)?,
            bounds: row.child("bounds", bounds)?,
            world_bounds: row.child("world_bounds", bounds)?,
            minimap_bounds: row.child("minimap_bounds", bounds)?,
            towers: row.rows("towers", |tower| {
                Ok(ids::MobaTowerConst { team: tower.team()?, lane: tower.text("lane")?, tier: tower.int("tier")?, position: tower.point("position")? })
            })?,
            barracks: row.rows("barracks", |camp| {
                Ok(ids::MobaBarracksConst { team: camp.team()?, lane: camp.text("lane")?, position: camp.point("position")? })
            })?,
            general_towers: row.rows("general_towers", team_point)?,
            bases: row.rows("bases", team_point)?,
            fountains: row.rows("fountains", team_point)?,
            hero_spawns: row.rows("hero_spawns", team_point)?,
            shops: row.rows("shops", shop)?,
            shop_radius: row.zero("shop_radius")?,
        },
        hero_xp_scale_permille: xp_scale.map_or(1000, |scale| (scale * 1000.0).round() as u32),
        // 沒有的地圖用訓練場的數值，和編進去的查詢相同。
        structure_stats: row.child("structure_stats", structure_stats)?.unwrap_or_else(|| ids::moba_map_structure_stats("")),
        first_wave_seconds: row.zero("first_wave_seconds")?,
        minion_time_growth: row.child("minion_time_growth", minion_growth)?.unwrap_or_else(|| ids::moba_map_minion_time_growth("")),
        trees: if trees.is_empty() { ids::MobaTreesConst::NONE } else { ids::MobaTreesConst { radius: tree_radius, trees } },
        ground_levels: row.child("ground_levels", ground_levels)?.map(|levels| &*Box::leak(Box::new(levels))),
    })
}

fn rect(row: &Row) -> Result<ids::MobaTerrainConst> {
    Ok(ids::MobaTerrainConst { id: row.text("id")?, min: row.point("min")?, max: row.point("max")?, passes_vision: row.flag("passes_vision", false)? })
}

fn surface(row: &Row) -> Result<ids::MobaMapSurfaceConst> {
    let kind = match row.text("kind")? {
        "river" => ids::MobaMapSurfaceKind::River,
        "jungle" => ids::MobaMapSurfaceKind::Jungle,
        _ => return Err(row.bad("kind")),
    };
    Ok(ids::MobaMapSurfaceConst { id: row.text("id")?, kind, width: row.int("width")?, points: row.list("points", point)? })
}

fn bounds(row: &Row) -> Result<ids::MobaBoundsConst> {
    Ok(ids::MobaBoundsConst { min: row.point("min")?, max: row.point("max")? })
}

fn team_point(row: &Row) -> Result<ids::MobaTeamPointConst> {
    Ok(ids::MobaTeamPointConst { team: row.team()?, position: row.point("position")? })
}

fn shop(row: &Row) -> Result<ids::MobaShopConst> {
    let kind = match row.text("kind")? {
        "home" => ids::MobaShopKind::Home,
        "side" => ids::MobaShopKind::Side,
        "secret" => ids::MobaShopKind::Secret,
        _ => return Err(row.bad("kind")),
    };
    Ok(ids::MobaShopConst { kind, team: row.maybe_team()?, position: row.point("position")? })
}

fn tree(row: &Row) -> Result<ids::MobaTreeConst> {
    Ok(ids::MobaTreeConst { position: row.point("position")?, kind: row.text("kind")?, variant: row.zero("variant")? })
}

fn ground_levels(row: &Row) -> Result<ids::MobaGroundLevelsConst> {
    let rows = row.list("rows", |value| value.as_str().map(str::to_owned))?;
    let columns = rows.first().map_or(0, String::len);
    if columns == 0 || rows.iter().any(|line| line.len() != columns || !line.bytes().all(|digit| digit.is_ascii_digit())) {
        return Err(row.bad("rows"));
    }
    let levels = rows.iter().flat_map(|line| line.bytes()).map(|digit| digit - b'0').collect();
    Ok(ids::MobaGroundLevelsConst { origin: row.point("origin")?, tile: row.int("tile")?, columns, levels: leak(levels) })
}

fn structure_stats(row: &Row) -> Result<ids::MobaStructureStatsConst> {
    Ok(ids::MobaStructureStatsConst {
        tower_damage: row.int("tower_damage")?,
        tower_attack_range: row.int("tower_attack_range")?,
        tower_attack_interval_ms: row.int("tower_attack_interval_ms")?,
        tower_armor: row.int("tower_armor")?,
        nexus_tower_damage: row.int("nexus_tower_damage")?,
        nexus_tower_attack_range: row.int("nexus_tower_attack_range")?,
        nexus_tower_attack_interval_ms: row.int("nexus_tower_attack_interval_ms")?,
        nexus_tower_armor: row.int("nexus_tower_armor")?,
        inhibitor_armor: row.int("inhibitor_armor")?,
        base_armor: row.int("base_armor")?,
        tower_damage_growth: row.zero("tower_damage_growth")?,
        tower_damage_growth_first_seconds: row.zero("tower_damage_growth_first_seconds")?,
        tower_damage_growth_interval_seconds: row.zero("tower_damage_growth_interval_seconds")?,
        nexus_tower_intensify_damage: row.zero("nexus_tower_intensify_damage")?,
        nexus_tower_intensify_armor: row.zero("nexus_tower_intensify_armor")?,
        tower_hp_regen: row.zero("tower_hp_regen")?,
        inhibitor_hp_regen: row.zero("inhibitor_hp_regen")?,
        nexus_tower_hp_regen: row.zero("nexus_tower_hp_regen")?,
        base_hp_regen: row.zero("base_hp_regen")?,
    })
}

fn minion_growth(row: &Row) -> Result<ids::MobaMinionTimeGrowthConst> {
    Ok(ids::MobaMinionTimeGrowthConst {
        interval_seconds: row.int("interval_seconds")?,
        hp_step_percent: row.int("hp_step_percent")?,
        damage_step_percent: row.int("damage_step_percent")?,
        max_hp_bonus_percent: row.int("max_hp_bonus_percent")?,
        max_damage_bonus_percent: row.int("max_damage_bonus_percent")?,
        armor_step: row.zero("armor_step")?,
    })
}

fn base_structures(row: &Row) -> Result<ids::MobaBaseStructuresConst> {
    Ok(ids::MobaBaseStructuresConst {
        minimum_spacing: row.int("minimum_spacing")?,
        inhibitor_offset: row.int("inhibitor_offset")?,
        inhibitor_hp: row.int("inhibitor_hp")?,
        inhibitor_respawn_seconds: row.int("inhibitor_respawn_seconds")?,
        nexus_tower_offset: row.int("nexus_tower_offset")?,
        nexus_tower_hp: row.int("nexus_tower_hp")?,
        nexus_tower_respawn_seconds: row.int("nexus_tower_respawn_seconds")?,
        nexus_tower_respawn_hp_percent: row.int("nexus_tower_respawn_hp_percent")?,
        siege_minion_id: row.text("siege_minion_id")?,
        super_minion: row.child("super_minion", minion)?.ok_or_else(|| row.bad("super_minion"))?,
        super_minion_replaces_siege: row.flag("super_minion_replaces_siege", true)?,
        fall_reinforcements: row.rows("fall_reinforcements", |fall| {
            Ok(ids::MobaFallReinforcementConst { delay_seconds: fall.int("delay_seconds")?, minion_id: fall.text("minion_id")?, count: fall.int("count")? })
        })?,
        general_guard_radius: row.zero("general_guard_radius")?,
    })
}

fn minion(row: &Row) -> Result<ids::MobaMinionConst> {
    let every = row.int("every")?;
    let late = row.child("late", |late| Ok((late.int("from_wave")?, late.int("every")?)))?.unwrap_or((0, 0));
    let mut lane_counts = Vec::new();
    if let Some(value) = row.get("lane_counts") {
        for (lane, count) in value.as_object().ok_or_else(|| row.bad("lane_counts"))? {
            let count = count.as_u64().and_then(|n| u32::try_from(n).ok()).ok_or_else(|| row.bad("lane_counts"))?;
            lane_counts.push((&*Box::leak(lane.clone().into_boxed_str()), count));
        }
        // 建置那邊用排序的表。
        lane_counts.sort_unstable();
    }
    Ok(ids::MobaMinionConst {
        id: row.text("id")?,
        count: row.int("count")?,
        every,
        hp: row.int("hp")?,
        damage: row.int("damage")?,
        attack_range: row.int("attack_range")?,
        move_speed: row.int("move_speed")?,
        attack_interval_ms: row.int("attack_interval_ms")?,
        first_wave: row.maybe("first_wave")?.unwrap_or(every),
        hp_per_wave: row.zero("hp_per_wave")?,
        damage_per_wave: row.zero("damage_per_wave")?,
        armor: row.zero("armor")?,
        late_from_wave: late.0,
        late_every: late.1,
        lane_down_percent: row.maybe("lane_down_percent")?.unwrap_or(100),
        first_barracks_percent: row.maybe("first_barracks_percent")?.unwrap_or(100),
        lane_counts: leak(lane_counts),
        wave_growth_offset: row.maybe("wave_growth_offset")?,
    })
}

fn member(row: &Row) -> Result<ids::MobaJungleMemberConst> {
    Ok(ids::MobaJungleMemberConst {
        death_children: row.rows("death_children", member)?,
        id: row.text("id")?,
        offset: row.point("offset")?,
        hp: row.int("hp")?,
        damage: row.int("damage")?,
        gold: row.int("gold")?,
        xp: row.int("xp")?,
        move_speed: row.maybe("move_speed")?,
        attack_range: row.maybe("attack_range")?,
        attack_interval_ms: row.maybe("attack_interval_ms")?,
        armor: row.maybe("armor")?,
        magic_resistance: row.maybe("magic_resistance")?,
    })
}

fn buff(row: &Row) -> Result<ids::MobaObjectiveBuffConst> {
    Ok(ids::MobaObjectiveBuffConst {
        minion_aura: row.child("minion_aura", |aura| {
            Ok(ids::MobaMinionAuraConst {
                buff_id: aura.text("buff_id")?,
                radius: aura.int("radius")?,
                attack_bonus: aura.int("attack_bonus")?,
                armor_bonus: aura.int("armor_bonus")?,
            })
        })?,
        transfer_on_kill: row.flag("transfer_on_kill", false)?,
        buff_id: row.text("buff_id")?,
        max_stacks: row.maybe("max_stacks")?.unwrap_or(1),
        duration_seconds: row.int("duration_seconds")?,
        attack_bonus: row.zero("attack_bonus")?,
        armor_bonus: row.zero("armor_bonus")?,
        lost_on_death: row.flag("lost_on_death", false)?,
        stats: row
            .child("stats", |stats| {
                Ok(ids::MobaBuffStatsConst {
                    damage_percent: stats.zero("damage_percent")?,
                    spell_amp_percent: stats.zero("spell_amp_percent")?,
                    attack_speed: stats.zero("attack_speed")?,
                    move_speed_percent: stats.zero("move_speed_percent")?,
                    magic_resistance: stats.zero("magic_resistance")?,
                    hp_regen_max_percent: stats.zero("hp_regen_max_percent")?,
                    mana_regen: stats.zero("mana_regen")?,
                })
            })?
            .unwrap_or(ids::MobaBuffStatsConst::NONE),
    })
}

fn camp(row: &Row) -> Result<ids::MobaJungleConst> {
    let id = row.text("id")?;
    let interval: i32 = row.int("attack_interval_seconds")?;
    let growth = row.child("respawn_growth", |growth| Ok((growth.int("hp")?, growth.int("damage")?)))?.unwrap_or((0, 0));
    Ok(ids::MobaJungleConst {
        death_children: row.rows("death_children", member)?,
        additional_objective_buffs: row.rows("additional_objective_buffs", buff)?,
        personal_buff: row.child("personal_buff", buff)?,
        objective_buff: row.child("objective_buff", buff)?,
        members: row.rows("members", member)?,
        patience_seconds: row.zero("patience_seconds")?,
        soft_reset_seconds: row.zero("soft_reset_seconds")?,
        id,
        position: row.point("position")?,
        hp: row.int("hp")?,
        damage: row.int("damage")?,
        move_speed: row.int("move_speed")?,
        attack_range: row.int("attack_range")?,
        leash_radius: row.int("leash_radius")?,
        attack_interval_seconds: interval,
        respawn_seconds: row.int("respawn_seconds")?,
        gold: row.int("gold")?,
        xp: row.int("xp")?,
        attack_interval_ms: row.maybe("attack_interval_ms")?.unwrap_or(interval.saturating_mul(1000)),
        first_spawn_seconds: row.zero("first_spawn_seconds")?,
        respawn_growth_hp: growth.0,
        respawn_growth_damage: growth.1,
        armor: row.zero("armor")?,
        magic_resistance: row.zero("magic_resistance")?,
        tags: row.list("tags", |tag| ids::MobaUnitTag::from_name(tag.as_str()?))?,
        original_reward: row.child("original_reward", |reward| {
            let buff_choice = match reward.maybe_text("buff_choice")? {
                None | Some("all") => ids::MobaBuffChoiceConst::All,
                Some("rotation") => ids::MobaBuffChoiceConst::Rotation,
                Some(_) => return Err(reward.bad("buff_choice")),
            };
            Ok(ids::MobaOriginalRewardConst {
                team_gold: reward.zero("team_gold")?,
                team_xp: reward.zero("team_xp")?,
                buff_choice,
                buffs: reward.rows("buffs", buff)?,
            })
        })?,
        unit: row.maybe_text("unit")?.unwrap_or(id),
        leader_offset: row.maybe_point("leader_offset")?.unwrap_or((0, 0)),
        unit_respawn: row.flag("unit_respawn", false)?,
        side: row.side("side")?,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    fn file(maps: &Value) -> String {
        serde_json::json!({ "schema": SCHEMA, "hash": "abc", "maps": maps }).to_string()
    }
    fn compiled() -> Value {
        serde_json::from_str(ids::MOBA_MAP_CATALOG_JSON).unwrap()
    }

    /// 轉換結果要和編進去的每一張地圖一模一樣，包含依地圖查的那幾張表。
    #[test]
    fn every_compiled_map_reads_back_the_same() {
        let maps = parse(&file(&compiled())).unwrap();
        assert_eq!((maps.hash, maps.maps.len()), ("abc", ids::MOBA_MAPS.len()));
        for (read, compiled) in maps.maps.iter().zip(ids::MOBA_MAPS) {
            let id = compiled.id;
            assert_eq!(format!("{:#?}", read.map), format!("{compiled:#?}"), "{id}");
            assert_eq!(read.hero_xp_scale_permille, ids::moba_map_hero_xp_scale_permille(id), "{id}");
            assert_eq!(read.structure_stats, ids::moba_map_structure_stats(id), "{id}");
            assert_eq!(read.first_wave_seconds, ids::moba_map_first_wave_seconds(id), "{id}");
            assert_eq!(read.minion_time_growth, ids::moba_map_minion_time_growth(id), "{id}");
            assert_eq!(read.trees, ids::moba_map_trees(id), "{id}");
            assert_eq!(format!("{:?}", read.ground_levels), format!("{:?}", ids::moba_map_ground_levels(id)), "{id}");
        }
    }

    #[test]
    fn bad_files_are_refused_with_the_place_named() {
        let changed = |change: fn(&mut Value)| {
            let mut maps = compiled();
            change(&mut maps);
            parse(&file(&maps)).unwrap_err()
        };
        let error = changed(|maps| maps[0]["jungle_camps"][0]["new_rule"] = 1.into());
        assert!(error.contains("new_rule") && error.contains("jungle_camps"), "{error}");
        assert!(changed(|maps| maps[0]["lanes"][0]["waypoints"][0] = "x".into()).contains("waypoints"));
        assert!(changed(|maps| maps[0]["base_hp"] = (1_i64 << 40).into()).contains("base_hp"));
        assert!(changed(|maps| maps.as_array_mut().unwrap().clear()).contains("沒有地圖"));
        assert!(parse(&file(&compiled()).replace(SCHEMA, "omoba-dev-map/0")).unwrap_err().contains("重新匯出"));
        assert!(parse("{").is_err());
    }
}
