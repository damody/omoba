#[cfg(feature = "runtime-lua-content")]
#[test]
fn compiled_map_hash_covers_layout_and_unlock_rule() {
    use omoba_content_model::canonical_template_hash;
    use omoba_template_ids::{MOBA_MAP_CATALOG_HASH,MOBA_MAP_CATALOG_JSON};
    let original: serde_json::Value = serde_json::from_str(MOBA_MAP_CATALOG_JSON).unwrap();
    assert_eq!(canonical_template_hash(&original).unwrap(),MOBA_MAP_CATALOG_HASH);
    for (field,value) in [("id",serde_json::json!("changed")),
        ("tower_offset",serde_json::json!(701)),("base_unlock",serde_json::json!("changed")),
        ("lanes",serde_json::json!([]))] {
        let mut changed = original.clone(); changed[0][field] = value;
        assert_ne!(canonical_template_hash(&changed).unwrap(),MOBA_MAP_CATALOG_HASH);
    }
}

#[cfg(feature = "runtime-lua-content")]
#[test]
fn compiled_shop_hash_covers_prices_ids_names_and_recipes() {
    use omoba_content_model::canonical_template_hash;
    use omoba_template_ids::{MOBA_ITEM_CATALOG_HASH, MOBA_ITEM_CATALOG_JSON};
    let original: serde_json::Value = serde_json::from_str(MOBA_ITEM_CATALOG_JSON).unwrap();
    assert_eq!(
        canonical_template_hash(&original).unwrap(),
        MOBA_ITEM_CATALOG_HASH
    );
    for (field, value) in [
        ("cost", serde_json::json!(99999)),
        ("catalog_id", serde_json::json!(999)),
        ("name", serde_json::json!("changed")),
        ("recipe", serde_json::json!(["changed"])),
    ] {
        let mut changed = original.clone();
        changed[0][field] = value;
        assert_ne!(
            canonical_template_hash(&changed).unwrap(),
            MOBA_ITEM_CATALOG_HASH
        );
    }
}

// 巡檢 2026-11-19: a status row carries its v3 `states` (the renderer's stealth overlay, hidden health
// bar and nameplate line read them), and still no behavior IR (M3' ④). Before, the compile dropped
// them and no look ever showed in a match.
#[cfg(feature = "runtime-lua-content")]
#[test]
fn v3_catalog_status_rows_carry_their_states_and_no_ir() {
    use omoba_template_ids::V3_CATALOG_JSON;
    let doc: serde_json::Value = serde_json::from_str(V3_CATALOG_JSON).unwrap();
    let mut states = std::collections::BTreeMap::<String, Vec<String>>::new();
    for ability in doc["abilities"].as_array().unwrap() {
        assert!(ability["v3"].get("ir").is_none(), "{}: the catalog carries no IR", ability["id"]);
        for status in ability["v3"]["statuses"].as_array().into_iter().flatten() {
            let names = status["states"].as_array().into_iter().flatten()
                .map(|s| s.as_str().unwrap().to_string()).collect();
            states.insert(status["id"].as_str().unwrap().to_string(), names);
        }
    }
    assert_eq!(states.get("c08d_invisible"), Some(&vec!["invisible".to_string()]), "加藤段藏 迷蹤步");
    assert_eq!(states.get("c22w_vanish"),
        Some(&vec!["invulnerable".to_string(), "unselectable".to_string(), "no_healthbar".to_string()]), "佐佐木 c22w_vanish");
    assert!(states.values().filter(|s| !s.is_empty()).count() > 100, "most hero statuses declare states");
}
