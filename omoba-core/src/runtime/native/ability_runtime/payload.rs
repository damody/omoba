//! What a status row carries, shared: an aura puts one content on a thousand units, and each of them
//! would otherwise parse, copy, compare and index it anew. Read it as the JSON value it is.
use serde_json::Value;
use std::sync::{Arc, OnceLock};

#[derive(Default)]
pub struct Payload(Arc<Row>, Option<(u32, u32, u64, usize)>);

impl Clone for Payload {
    fn clone(&self) -> Self {
        // Clones are other outcomes, not the original direct effect.
        Self(Arc::clone(&self.0), None)
    }
}

#[derive(Default)]
struct Row {
    value: Value,
    /// What [`super::buff_store`] indexes such a row by, whatever its id.
    keys: OnceLock<Box<[String]>>,
    /// The icon such a row shows, with the id it was asked for: a crowd holds it under one.
    icon: OnceLock<(Box<str>, Icon)>,
}

/// What a status shows on its unit, as far as its id and content alone say.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Icon { None, Buff(u16), /// Its time or its unit's other rows matter, too.
    Depends }

impl Payload {
    pub(crate) fn has_direct_input(&self) -> bool { self.1.is_some() }

    pub(crate) fn attach_direct_input(&mut self, input: (u32, u32, u64, usize)) {
        self.1 = Some(input);
    }

    pub(crate) fn take_direct_input(&mut self) -> Option<(u32, u32, u64, usize)> {
        self.1.take()
    }

    /// The index keys, made once by `make`.
    pub(super) fn keys(&self, make: impl FnOnce(&Value) -> Vec<String>) -> &[String] {
        self.0.keys.get_or_init(|| make(&self.0.value).into_boxed_slice())
    }

    pub fn icon(&self, id: &str, make: impl Fn(&Value) -> Icon) -> Icon {
        let known = self.0.icon.get_or_init(|| (id.into(), make(&self.0.value)));
        if &*known.0 == id { known.1 } else { make(&self.0.value) }
    }

    pub(super) fn same(&self, other: &Self) -> bool { Arc::ptr_eq(&self.0, &other.0) }

    pub fn into_value(self) -> Value {
        match Arc::try_unwrap(self.0) { Ok(row) => row.value, Err(shared) => shared.value.clone() }
    }
}

impl From<Value> for Payload {
    fn from(value: Value) -> Self { Self(Arc::new(Row { value, keys: OnceLock::new(), icon: OnceLock::new() }), None) }
}

impl std::ops::Deref for Payload {
    type Target = Value;
    fn deref(&self) -> &Value { &self.0.value }
}

/// A change makes this one its own.
impl std::ops::DerefMut for Payload {
    fn deref_mut(&mut self) -> &mut Value {
        if Arc::get_mut(&mut self.0).is_none() { *self = Self::from(self.0.value.clone()); }
        let row = Arc::get_mut(&mut self.0).expect("nobody else has it");
        (row.keys, row.icon) = (OnceLock::new(), OnceLock::new());
        &mut row.value
    }
}

impl PartialEq for Payload {
    fn eq(&self, other: &Self) -> bool { Arc::ptr_eq(&self.0, &other.0) || self.0.value == other.0.value }
}

impl PartialEq<Value> for Payload {
    fn eq(&self, other: &Value) -> bool { self.0.value == *other }
}

impl std::fmt::Debug for Payload {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result { self.0.value.fmt(f) }
}

impl serde::Serialize for Payload {
    fn serialize<S: serde::Serializer>(&self, to: S) -> Result<S::Ok, S::Error> { self.0.value.serialize(to) }
}

impl<'de> serde::Deserialize<'de> for Payload {
    fn deserialize<D: serde::Deserializer<'de>>(from: D) -> Result<Self, D::Error> { Value::deserialize(from).map(Self::from) }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_change_stays_with_the_one_that_made_it() {
        let one = Payload::from(serde_json::json!({ "armor": 5 }));
        let mut other = one.clone();
        assert_eq!(one.keys(|value| value.as_object().unwrap().keys().cloned().collect()), ["armor"]);
        assert_eq!(one, other);
        other["speed"] = 7.into();
        assert_eq!((one["armor"].as_i64(), one.get("speed"), other["armor"].as_i64()), (Some(5), None, Some(5)));
        assert_ne!(one, other);
        assert_eq!(other.keys(|value| value.as_object().unwrap().keys().cloned().collect()).len(), 2);
        other["speed"] = 8.into();
        assert_eq!(other.into_value(), serde_json::json!({ "armor": 5, "speed": 8 }));
    }
}
