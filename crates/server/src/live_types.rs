//! The engine's live part as the API gives it (task SF-88, step 5; rule no-untyped): every type a named struct deriving
//! `ToSchema`, so `openapi.json`'s schema names, and `canvas/src/api.ts`'s, are the same on every build. They mirror the
//! engine crate's types, which know nothing of the API, and never name an engine: every key, kind and word in them is
//! the engine's own, carried through.

use schema_forge_engine::{
    ConnectionField, FieldKind, FieldValue, Inventory, InventoryObject, Need, Outcome, TestStep, Value,
};
use serde::{Deserialize, Serialize};
use utoipa::ToSchema;

/// A choice of a field that takes one of several.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize, ToSchema)]
pub struct FieldChoice {
    /// Its value, the engine's own word.
    pub value: String,
    /// What a person reads.
    pub label: String,
}

/// What a field holds.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize, ToSchema)]
#[serde(tag = "kind", rename_all = "snake_case")]
pub enum FieldKindView {
    /// Text.
    Text,
    /// A whole number.
    Number,
    /// One of the choices given.
    OneOf {
        /// The choices, in their order.
        choices: Vec<FieldChoice>,
    },
    /// A path to a file.
    File,
    /// A secret: never among a connection's values; given on its own route and kept by the app.
    Secret,
}

/// A value of a field, as saved or as sent.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize, ToSchema)]
#[serde(tag = "type", content = "value", rename_all = "snake_case")]
pub enum FieldValueView {
    /// Text, or a path.
    Text(String),
    /// A whole number.
    Number(i64),
    /// A choice's value.
    Choice(String),
}

/// A field shown only when another field holds a value.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize, ToSchema)]
pub struct ShownWhen {
    /// The other field's key.
    pub key: String,
    /// The value it holds.
    pub value: String,
}

/// One field of an engine's connection form, in its order.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize, ToSchema)]
pub struct ConnectionFieldView {
    /// Its key, the engine's own.
    pub key: String,
    /// What a person reads.
    pub label: String,
    /// What it holds.
    pub kind: FieldKindView,
    /// Its value until changed.
    pub default: Option<FieldValueView>,
    /// A line of help.
    pub help: String,
    /// Whether it must be given.
    pub required: bool,
    /// Shown only when another field holds a value.
    pub shown_when: Option<ShownWhen>,
}

/// A field's value, by its key.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize, ToSchema)]
pub struct KeyedValue {
    /// The field's key.
    pub key: String,
    /// Its value.
    pub value: FieldValueView,
}

/// A kind of object an engine reads, as the cortex names it.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize, ToSchema)]
pub struct KindView {
    /// `cortex.object_kinds.id` (`<engine>/<kind>`).
    pub id: String,
    /// As people say it.
    pub name: String,
}

/// One step of a connection's test, as it went.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize, ToSchema)]
pub struct TestStepView {
    /// Which of the five: reach, secure, sign_in, version, rights.
    pub step: String,
    /// The step, in words.
    pub name: String,
    /// passed, warned, failed or skipped.
    pub outcome: String,
    /// What it found, in words, never a secret.
    pub said: String,
}

/// What an object needs, offered with it when it is chosen.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize, ToSchema)]
pub struct NeedView {
    /// The namespace that holds it; none for an object of the source itself.
    pub namespace: Option<String>,
    /// Its name.
    pub name: String,
    /// Its kind (`cortex.object_kinds.id`).
    pub kind: String,
    /// Why, in words.
    pub why: String,
    /// Whether the design keeps a reference to it by its name when it is left out (else only a body names it).
    pub keeps_by_name: bool,
}

/// An object the source holds.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize, ToSchema)]
pub struct InventoryObjectView {
    /// The namespace that holds it; none for an object of the source itself.
    pub namespace: Option<String>,
    /// Its name.
    pub name: String,
    /// Its kind (`cortex.object_kinds.id`).
    pub kind: String,
    /// What it needs.
    pub needs: Vec<NeedView>,
    /// The object of the same namespace that owns it, by its name (a trigger's table), chosen with it; none for an
    /// object no other owns.
    pub parent: Option<String>,
}

/// What a source holds, read from its catalog.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize, ToSchema)]
pub struct InventoryView {
    /// The version a design read from it is made for.
    pub version: String,
    /// Its flavor.
    pub flavor: String,
    /// The kinds the source's version has, with their names.
    pub kinds: Vec<KindView>,
    /// Its namespaces.
    pub namespaces: Vec<String>,
    /// Every object it holds.
    pub objects: Vec<InventoryObjectView>,
}

impl From<&Value> for FieldValueView {
    fn from(v: &Value) -> FieldValueView {
        match v {
            Value::Text(t) => FieldValueView::Text(t.clone()),
            Value::Number(n) => FieldValueView::Number(*n),
            Value::Choice(c) => FieldValueView::Choice(c.clone()),
        }
    }
}

impl From<FieldValueView> for Value {
    fn from(v: FieldValueView) -> Value {
        match v {
            FieldValueView::Text(t) => Value::Text(t),
            FieldValueView::Number(n) => Value::Number(n),
            FieldValueView::Choice(c) => Value::Choice(c),
        }
    }
}

impl From<&FieldValue> for KeyedValue {
    fn from(v: &FieldValue) -> KeyedValue {
        KeyedValue {
            key: v.key.clone(),
            value: (&v.value).into(),
        }
    }
}

impl From<KeyedValue> for FieldValue {
    fn from(v: KeyedValue) -> FieldValue {
        FieldValue {
            key: v.key,
            value: v.value.into(),
        }
    }
}

impl From<&ConnectionField> for ConnectionFieldView {
    fn from(f: &ConnectionField) -> ConnectionFieldView {
        ConnectionFieldView {
            key: f.key.clone(),
            label: f.label.clone(),
            kind: match &f.kind {
                FieldKind::Text => FieldKindView::Text,
                FieldKind::Number => FieldKindView::Number,
                FieldKind::OneOf(choices) => FieldKindView::OneOf {
                    choices: choices
                        .iter()
                        .map(|c| FieldChoice {
                            value: c.value.clone(),
                            label: c.label.clone(),
                        })
                        .collect(),
                },
                FieldKind::File => FieldKindView::File,
                FieldKind::Secret => FieldKindView::Secret,
            },
            default: f.default.as_ref().map(Into::into),
            help: f.help.clone(),
            required: f.required,
            shown_when: f.shown_when.as_ref().map(|(key, value)| ShownWhen {
                key: key.clone(),
                value: value.clone(),
            }),
        }
    }
}

impl From<&TestStep> for TestStepView {
    fn from(s: &TestStep) -> TestStepView {
        TestStepView {
            step: s.step.as_str().to_string(),
            name: s.step.name().to_string(),
            outcome: s.outcome.as_str().to_string(),
            said: s.said.clone(),
        }
    }
}

impl From<&Need> for NeedView {
    fn from(n: &Need) -> NeedView {
        NeedView {
            namespace: n.namespace.clone(),
            name: n.name.clone(),
            kind: n.kind.clone(),
            why: n.why.clone(),
            keeps_by_name: n.keeps_by_name,
        }
    }
}

impl From<&InventoryObject> for InventoryObjectView {
    fn from(o: &InventoryObject) -> InventoryObjectView {
        InventoryObjectView {
            namespace: o.namespace.clone(),
            name: o.name.clone(),
            kind: o.kind.clone(),
            needs: o.needs.iter().map(Into::into).collect(),
            parent: o.parent.clone(),
        }
    }
}

impl InventoryView {
    /// The engine's inventory, its kinds named as the cortex names them (a kind the cortex does not name is shown by
    /// its id).
    pub(crate) fn of(inventory: &Inventory, names: &[KindView]) -> InventoryView {
        InventoryView {
            version: inventory.version.clone(),
            flavor: inventory.flavor.clone(),
            kinds: inventory
                .kinds
                .iter()
                .map(|id| KindView {
                    id: id.clone(),
                    name: names
                        .iter()
                        .find(|k| &k.id == id)
                        .map_or_else(|| id.clone(), |k| k.name.clone()),
                })
                .collect(),
            namespaces: inventory.namespaces.clone(),
            objects: inventory.objects.iter().map(Into::into).collect(),
        }
    }
}

/// Whether a test passed: every step passed or warned.
pub(crate) fn passed(steps: &[TestStep]) -> bool {
    !steps.is_empty()
        && steps
            .iter()
            .all(|s| matches!(s.outcome, Outcome::Passed | Outcome::Warned))
}
