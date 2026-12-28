//! Production contract shared by every selective-lockstep producer and consumer.
//!
//! Add newly disclosed component or resource schema IDs here only.  Projectors,
//! server observers, and external client runtimes must not maintain local copies.

use std::collections::BTreeSet;

pub const PUBLIC_BLOCKED_REGIONS_NAMESPACE: &str = "map";
pub const PUBLIC_BLOCKED_REGIONS_KEY: &str = "blocked-regions";

pub fn encode_public_blocked_regions(regions: &crate::runtime::BlockedRegions) -> Vec<u8> {
    let mut out = Vec::new();
    out.extend_from_slice(&(regions.0.len() as u32).to_be_bytes());
    for region in &regions.0 {
        let name = region.name.as_bytes();
        out.extend_from_slice(&(name.len() as u32).to_be_bytes());
        out.extend_from_slice(name);
        out.extend_from_slice(&(region.points.len() as u32).to_be_bytes());
        for point in &region.points {
            out.extend_from_slice(&point.x.to_bits().to_be_bytes());
            out.extend_from_slice(&point.y.to_bits().to_be_bytes());
        }
    }
    out
}

pub fn decode_public_blocked_regions(bytes: &[u8]) -> Option<crate::runtime::BlockedRegions> {
    fn u32_at(bytes: &[u8], cursor: &mut usize) -> Option<u32> {
        let value = u32::from_be_bytes(bytes.get(*cursor..*cursor + 4)?.try_into().ok()?);
        *cursor += 4;
        Some(value)
    }
    let mut cursor = 0;
    let count = usize::try_from(u32_at(bytes, &mut cursor)?).ok()?;
    // Each region needs at least its two length fields. Never reserve capacity
    // from an unchecked wire count, including legacy non-compiled map data.
    if count > bytes.len().saturating_sub(cursor) / 8 {
        return None;
    }
    let mut regions = Vec::with_capacity(count);
    for _ in 0..count {
        let name_len = usize::try_from(u32_at(bytes, &mut cursor)?).ok()?;
        let name = std::str::from_utf8(bytes.get(cursor..cursor + name_len)?)
            .ok()?
            .to_owned();
        cursor += name_len;
        let point_count = usize::try_from(u32_at(bytes, &mut cursor)?).ok()?;
        if point_count > bytes.len().saturating_sub(cursor) / 8 {
            return None;
        }
        let mut points = Vec::with_capacity(point_count);
        for _ in 0..point_count {
            let x = f32::from_bits(u32_at(bytes, &mut cursor)?);
            let y = f32::from_bits(u32_at(bytes, &mut cursor)?);
            if !x.is_finite() || !y.is_finite() {
                return None;
            }
            points.push(vek::Vec2::new(x, y));
        }
        regions.push(crate::runtime::BlockedRegion { name, points });
    }
    (cursor == bytes.len()).then_some(crate::runtime::BlockedRegions::new(regions))
}

#[cfg(test)]
mod terrain_decode_tests {
    use super::*;

    #[test]
    fn wire_counts_are_bounded_before_allocation() {
        assert!(decode_public_blocked_regions(&u32::MAX.to_be_bytes()).is_none());
        let mut bytes = 1u32.to_be_bytes().to_vec();
        bytes.extend_from_slice(&0u32.to_be_bytes());
        bytes.extend_from_slice(&u32::MAX.to_be_bytes());
        assert!(decode_public_blocked_regions(&bytes).is_none());
        let empty = crate::runtime::BlockedRegions::new(Vec::new());
        assert!(decode_public_blocked_regions(&encode_public_blocked_regions(&empty)).unwrap().0.is_empty());
    }
}

/// Component schemas that are safe to materialize in a team-filtered replica.
pub fn secure_replica_component_allowlist() -> BTreeSet<u32> {
    let schemas = [
        crate::runtime::DEMO_RENDER_COMPONENT_SCHEMA_ID,
        crate::runtime::DISCLOSED_PROPERTY_COMPONENT_SCHEMA_ID,
        crate::runtime::DISCLOSED_INCOMING_DAMAGE_COMPONENT_SCHEMA_ID,
        crate::runtime::DISCLOSED_ENEMY_SIGHT_COMPONENT_SCHEMA_ID,
        crate::runtime::DISCLOSED_TARGET_STATE_COMPONENT_SCHEMA_ID,
        crate::runtime::DISCLOSED_SHIELD_COMPONENT_SCHEMA_ID,
        crate::runtime::DISCLOSED_STRUCTURE_COMPONENT_SCHEMA_ID,
        crate::runtime::DISCLOSED_COMBAT_RELATION_COMPONENT_SCHEMA_ID,
        crate::runtime::DISCLOSED_WARD_BODY_COMPONENT_SCHEMA_ID,
        crate::runtime::DISCLOSED_PRESENTATION_IDENTITY_SCHEMA_ID,
        crate::runtime::native::ability_projectile::DISCLOSED_SCHEMA_ID,
        crate::runtime::buff_visual_state::SCHEMA_ID,
        crate::runtime::attack_visual_state::SCHEMA_ID,
        crate::runtime::attack_visual_state::RANGE_SCHEMA_ID,
        crate::runtime::channel_visual_state::SCHEMA_ID,
        crate::runtime::DISCLOSED_DEMO_PATROL_COMPONENT_SCHEMA_ID,
        crate::runtime::DISCLOSED_HERO_COMPONENT_SCHEMA_ID,
        crate::runtime::DISCLOSED_ATTACK_COMPONENT_SCHEMA_ID,
        crate::runtime::DISCLOSED_FACING_COMPONENT_SCHEMA_ID,
        crate::runtime::DISCLOSED_TURN_SPEED_COMPONENT_SCHEMA_ID,
        crate::runtime::native::unit_mana::SCHEMA_ID,
        crate::runtime::native::unit_abilities::SCHEMA_ID,
        crate::runtime::DISCLOSED_COLLISION_RADIUS_COMPONENT_SCHEMA_ID,
        crate::runtime::DISCLOSED_INVENTORY_COMPONENT_SCHEMA_ID,
        crate::runtime::DISCLOSED_TOWER_COMPONENT_SCHEMA_ID,
        crate::runtime::DISCLOSED_SCRIPT_UNIT_TAG_COMPONENT_SCHEMA_ID,
        crate::runtime::DISCLOSED_GOLD_COMPONENT_SCHEMA_ID,
        crate::runtime::DISCLOSED_ITEM_EFFECTS_COMPONENT_SCHEMA_ID,
        crate::runtime::native::owner_script_rows::SCHEMA_ID,
    ];
    let unique = schemas.into_iter().collect::<BTreeSet<_>>();
    assert_eq!(unique.len(), schemas.len(), "disclosed component schema IDs must be unique");
    unique
}

/// Resource schemas that are safe to materialize in a team-filtered replica.
///
/// The current protocol exposes no resource records. Keeping this API explicit
/// prevents consumers from silently inventing a different resource boundary.
pub fn secure_replica_resource_allowlist() -> BTreeSet<u32> {
    BTreeSet::new()
}
