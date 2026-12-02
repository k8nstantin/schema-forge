//! The shape of a design: what the canvas's perspectives group and draw, worked out from the design's model alone, the
//! same for the agent and the browser (docs/canvas_perspectives.xml, the shape of a schema). It never names an engine:
//! what it draws is every object of a kind that has columns (`cortex.object_kinds.has_columns`), the caller naming
//! those kinds.
//!
//! - **Families** come from names: a `prefix__`, else the first word after a prefix most of the namespace shares, when
//!   at least four objects share it; the rest are ungrouped. A namespace of twelve objects or fewer is one family. A
//!   subject area, and an object placed in one by hand (`ui.subject_areas`, `ui.object_places`), win over the name.
//! - **Copies** stack under one object: a series of dated objects, or temporary names (`_old`, `_bak`, `_3`). They
//!   draw no lines of their own.
//! - **Links** are the declared foreign keys, then a column whose name names an object (`node_id`, `StoreKey`,
//!   `PromotionID`), then an `_id` column whose comment names one.
//! - **Shared keys**: an object that more than max(25, 15% of its namespace's objects) objects refer to is noted and
//!   not drawn.
//!
//! The same model always gives the same shape: everything is ordered by place and name, never by the order rows came.

use std::collections::{BTreeMap, BTreeSet};

use serde::Serialize;
use serde_json::Value;
use uuid::Uuid;

use crate::Model;

/// A namespace of this many drawn objects or fewer is one family.
const SMALL_NAMESPACE: usize = 12;
/// A word makes a family when at least this many objects share it.
const FAMILY_AT_LEAST: usize = 4;
/// An object referred to by more than max(this, `SHARED_SHARE` of its namespace) objects is a shared key.
const SHARED_AT_LEAST: f64 = 25.0;
/// The share of a namespace's objects that makes a shared key, when larger than `SHARED_AT_LEAST`.
const SHARED_SHARE: f64 = 0.15;
/// The ends of a name that mark a temporary copy, besides `_` and one to three digits.
const TEMPORARY_ENDS: [&str; 6] = ["_old", "_bak", "_backup", "_tmp", "_temp", "_copy"];

/// What the perspectives group and draw.
#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
#[cfg_attr(feature = "openapi", derive(utoipa::ToSchema))]
pub struct Shape {
    /// Every family, by namespace, then by name.
    pub families: Vec<Family>,
    /// Every stack of copies.
    pub copies: Vec<Copies>,
    /// Every link drawn.
    pub links: Vec<Link>,
    /// Every object referred to too widely to be drawn.
    pub shared_keys: Vec<SharedKey>,
}

/// Where a family comes from.
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Serialize)]
#[cfg_attr(feature = "openapi", derive(utoipa::ToSchema))]
#[serde(rename_all = "snake_case")]
pub enum FamilySource {
    /// A subject area someone made, with what was placed in it.
    Area,
    /// The whole of a small namespace.
    Namespace,
    /// A `prefix__` its objects' names share.
    Prefix,
    /// The first word after the prefix most of the namespace shares.
    Word,
    /// What no family takes.
    Ungrouped,
}

/// A family of objects, drawn together.
#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
#[cfg_attr(feature = "openapi", derive(utoipa::ToSchema))]
pub struct Family {
    /// The namespace it is in.
    pub namespace: Uuid,
    /// Its name: the area's, the namespace's, the prefix, the word, or `ungrouped`.
    pub name: String,
    /// Where it comes from.
    pub source: FamilySource,
    /// The subject area, for a family that is one.
    pub area: Option<Uuid>,
    /// Its objects, in their place in the namespace.
    pub objects: Vec<Uuid>,
}

/// How copies are told.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize)]
#[cfg_attr(feature = "openapi", derive(utoipa::ToSchema))]
#[serde(rename_all = "snake_case")]
pub enum CopyKind {
    /// A series of dated objects (`ship_log_202203`, `ship_log_202204`).
    Dated,
    /// Temporary names (`orders_old`, `orders_bak`, `orders_3`).
    Temporary,
}

/// Copies stacked under one object.
#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
#[cfg_attr(feature = "openapi", derive(utoipa::ToSchema))]
pub struct Copies {
    /// The object they stack under.
    pub under: Uuid,
    /// How they were told.
    pub kind: CopyKind,
    /// The copies, in name order.
    pub copies: Vec<Uuid>,
}

/// Where a link comes from.
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Serialize)]
#[cfg_attr(feature = "openapi", derive(utoipa::ToSchema))]
#[serde(rename_all = "snake_case")]
pub enum LinkSource {
    /// A declared foreign key.
    Declared,
    /// A column whose name names the object.
    Named,
    /// An `_id` column whose comment names the object.
    Described,
}

/// One object referring to another.
#[derive(Clone, Debug, PartialEq, Eq, PartialOrd, Ord, Serialize)]
#[cfg_attr(feature = "openapi", derive(utoipa::ToSchema))]
pub struct Link {
    /// The object that refers.
    pub from: Uuid,
    /// The object referred to.
    pub to: Uuid,
    /// The referring columns, in their place in the key.
    pub columns: Vec<Uuid>,
    /// Where the link comes from.
    pub source: LinkSource,
}

/// An object referred to too widely to be drawn.
#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
#[cfg_attr(feature = "openapi", derive(utoipa::ToSchema))]
pub struct SharedKey {
    /// The object.
    pub object: Uuid,
    /// How many objects refer to it.
    pub referred_by: usize,
}

/// An object as the shape reads it.
#[derive(Clone, Debug)]
struct Object {
    id: Uuid,
    namespace: Uuid,
    name: String,
    position: f64,
}

/// A column as the shape reads it.
#[derive(Clone, Debug)]
struct Column {
    id: Uuid,
    object: Uuid,
    name: String,
    position: f64,
    comment: Option<String>,
}

fn rows<'a>(model: &'a Model, table: &str) -> &'a [Value] {
    model.tables.get(table).map_or(&[], Vec::as_slice)
}

fn uuid(row: &Value, key: &str) -> Option<Uuid> {
    row.get(key)?.as_str()?.parse().ok()
}

fn text(row: &Value, key: &str) -> Option<String> {
    row.get(key)?.as_str().map(str::to_string)
}

fn number(row: &Value, key: &str) -> f64 {
    match row.get(key) {
        Some(Value::Number(n)) => n.as_f64().unwrap_or(0.0),
        Some(Value::String(s)) => s.parse().unwrap_or(0.0),
        _ => 0.0,
    }
}

/// Works out a design's shape from its model. `drawn` names the kinds of object that have columns, as
/// `cortex.object_kinds.has_columns` gives them for the design's engine.
#[must_use]
pub fn shape(model: &Model, drawn: &BTreeSet<String>) -> Shape {
    let namespaces: BTreeMap<Uuid, (f64, String)> = rows(model, "cortex.namespaces")
        .iter()
        .filter_map(|r| Some((uuid(r, "id")?, (number(r, "position"), text(r, "name")?))))
        .collect();
    let mut objects: Vec<Object> = rows(model, "cortex.objects")
        .iter()
        .filter(|r| text(r, "kind").is_some_and(|k| drawn.contains(&k)))
        .filter_map(|r| {
            Some(Object {
                id: uuid(r, "id")?,
                namespace: uuid(r, "namespace")?,
                name: text(r, "name")?,
                position: number(r, "position"),
            })
        })
        .collect();
    let place = |o: &Object| namespaces.get(&o.namespace).map_or(0.0, |n| n.0);
    objects.sort_by(|a, b| {
        place(a)
            .total_cmp(&place(b))
            .then(a.namespace.cmp(&b.namespace))
            .then(a.position.total_cmp(&b.position))
            .then(a.name.cmp(&b.name))
            .then(a.id.cmp(&b.id))
    });

    let copies = copies(&objects);
    let copied: BTreeSet<Uuid> = copies.iter().flat_map(|c| c.copies.iter().copied()).collect();
    let kept: Vec<&Object> = objects.iter().filter(|o| !copied.contains(&o.id)).collect();
    let families = families(model, &namespaces, &kept);
    let (links, shared_keys) = links(model, &kept);
    Shape {
        families,
        copies,
        links,
        shared_keys,
    }
}

/// A name without a temporary end, when it has one: `orders_old` is `orders`, `orders_3` is `orders`.
fn temporary_base(name: &str) -> Option<&str> {
    let lower = name.to_ascii_lowercase();
    for end in TEMPORARY_ENDS {
        if lower.len() > end.len() && lower.ends_with(end) {
            return Some(&name[..name.len() - end.len()]);
        }
    }
    let digits = name.len() - name.trim_end_matches(|c: char| c.is_ascii_digit()).len();
    let stem = &name[..name.len() - digits];
    (1..=3).contains(&digits).then_some(())?;
    stem.strip_suffix('_').filter(|s| !s.is_empty())
}

/// A name's stem and its date, when it ends in one: a year (`log2023`), a year and month (`log_202203`) or a full
/// date (`log20220314`); the date as a number, so a later date is a larger one.
fn dated(name: &str) -> Option<(&str, u32)> {
    let digits = name.len() - name.trim_end_matches(|c: char| c.is_ascii_digit()).len();
    let (stem, date) = name.split_at(name.len() - digits);
    let year: u32 = date.get(..4)?.parse().ok()?;
    let valid = (1990..=2099).contains(&year)
        && match digits {
            4 => true,
            6 => (1..=12).contains(&date[4..6].parse::<u32>().ok()?),
            8 => {
                (1..=12).contains(&date[4..6].parse::<u32>().ok()?)
                    && (1..=31).contains(&date[6..8].parse::<u32>().ok()?)
            }
            _ => false,
        };
    let stem = stem.strip_suffix('_').unwrap_or(stem);
    (valid && !stem.is_empty()).then(|| (stem, date.parse().unwrap_or(0)))
}

/// Every stack of copies: temporary names under the object they copy, then dated series under the undated object
/// of their stem, or under the latest of the series.
fn copies(objects: &[Object]) -> Vec<Copies> {
    let by_name: BTreeMap<(Uuid, &str), Uuid> =
        objects.iter().map(|o| ((o.namespace, o.name.as_str()), o.id)).collect();
    let mut stacks: BTreeMap<(Uuid, CopyKindKey), Vec<(String, Uuid)>> = BTreeMap::new();
    let mut taken = BTreeSet::new();
    for o in objects {
        if let Some(base) = temporary_base(&o.name).and_then(|b| by_name.get(&(o.namespace, b))) {
            stacks
                .entry((*base, CopyKindKey::Temporary))
                .or_default()
                .push((o.name.clone(), o.id));
            taken.insert(o.id);
        }
    }
    // each dated series by its namespace and stem: its members as (date, name, id)
    let mut series: BTreeMap<(Uuid, String), Vec<DatedMember>> = BTreeMap::new();
    for o in objects.iter().filter(|o| !taken.contains(&o.id)) {
        if let Some((stem, date)) = dated(&o.name) {
            series
                .entry((o.namespace, stem.to_string()))
                .or_default()
                .push((date, o.name.clone(), o.id));
        }
    }
    for ((namespace, stem), mut members) in series {
        members.sort();
        let under = match by_name.get(&(namespace, stem.as_str())) {
            Some(id) => *id,
            None if members.len() >= 2 => members.last().map_or(Uuid::nil(), |m| m.2),
            None => continue,
        };
        let entry = stacks.entry((under, CopyKindKey::Dated)).or_default();
        entry.extend(
            members
                .into_iter()
                .filter(|m| m.2 != under)
                .map(|(_, name, id)| (name, id)),
        );
    }
    stacks
        .into_iter()
        .filter(|(_, v)| !v.is_empty())
        .map(|((under, kind), mut v)| {
            v.sort();
            Copies {
                under,
                kind: match kind {
                    CopyKindKey::Dated => CopyKind::Dated,
                    CopyKindKey::Temporary => CopyKind::Temporary,
                },
                copies: v.into_iter().map(|(_, id)| id).collect(),
            }
        })
        .collect()
}

/// A member of a dated series: its date, its name, its id.
type DatedMember = (u32, String, Uuid);

/// `CopyKind` as a map key, in a fixed order.
#[derive(Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
enum CopyKindKey {
    Temporary,
    Dated,
}

/// The prefix most of these names share (`tbl_`), when more than half of them start with it.
fn shared_prefix(names: &[&str]) -> Option<String> {
    let mut counts: BTreeMap<&str, usize> = BTreeMap::new();
    for name in names {
        if let Some(i) = name.find('_').filter(|&i| i > 0) {
            *counts.entry(&name[..=i]).or_default() += 1;
        }
    }
    let (prefix, n) = counts.into_iter().max_by(|a, b| a.1.cmp(&b.1).then(b.0.cmp(a.0)))?;
    (n * 2 > names.len()).then(|| prefix.to_string())
}

/// The first word of a name: up to its first `_`, digit, or a capital that follows a small letter (`ShopLogins` is
/// `Shop`, `shop_logins` is `shop`).
fn first_word(name: &str) -> &str {
    let mut end = name.len();
    let mut previous_lower = false;
    for (i, c) in name.char_indices() {
        if i > 0 && (c == '_' || c.is_ascii_digit() || (c.is_ascii_uppercase() && previous_lower)) {
            end = i;
            break;
        }
        previous_lower = c.is_ascii_lowercase();
    }
    &name[..end]
}

/// Every family of every namespace: the subject areas first, with what was placed in them by hand; then, for a small
/// namespace, the namespace whole; else each object's `prefix__`, or the first word after the shared prefix when at
/// least four share it; then what is left, ungrouped.
fn families(model: &Model, namespaces: &BTreeMap<Uuid, (f64, String)>, kept: &[&Object]) -> Vec<Family> {
    let areas: BTreeMap<Uuid, (Uuid, f64, String)> = rows(model, "ui.subject_areas")
        .iter()
        .filter_map(|r| {
            Some((
                uuid(r, "id")?,
                (uuid(r, "namespace")?, number(r, "position"), text(r, "name")?),
            ))
        })
        .collect();
    let placed: BTreeMap<Uuid, Uuid> = rows(model, "ui.object_places")
        .iter()
        .filter_map(|r| Some((uuid(r, "id")?, uuid(r, "subject_area")?)))
        .filter(|(_, area)| areas.contains_key(area))
        .collect();
    let mut by_namespace: BTreeMap<Uuid, Vec<&Object>> = BTreeMap::new();
    for o in kept {
        by_namespace.entry(o.namespace).or_default().push(o);
    }
    let mut ordered: Vec<(Uuid, Vec<&Object>)> = by_namespace.into_iter().collect();
    ordered.sort_by(|a, b| {
        let pa = namespaces.get(&a.0).map_or(0.0, |n| n.0);
        let pb = namespaces.get(&b.0).map_or(0.0, |n| n.0);
        pa.total_cmp(&pb).then(a.0.cmp(&b.0))
    });
    let mut out = Vec::new();
    for (namespace, members) in ordered {
        let namespace_name = namespaces.get(&namespace).map_or_else(String::new, |n| n.1.clone());
        let mut in_areas: BTreeMap<Uuid, Vec<Uuid>> = BTreeMap::new();
        let mut rest = Vec::new();
        for o in &members {
            match placed.get(&o.id) {
                Some(area) => in_areas.entry(*area).or_default().push(o.id),
                None => rest.push(*o),
            }
        }
        let mut area_families: Vec<Family> = in_areas
            .into_iter()
            .map(|(area, objects)| {
                let (_, _, name) = &areas[&area];
                Family {
                    namespace,
                    name: name.clone(),
                    source: FamilySource::Area,
                    area: Some(area),
                    objects,
                }
            })
            .collect();
        area_families.sort_by(|a, b| {
            let pa = a.area.map_or(0.0, |x| areas[&x].1);
            let pb = b.area.map_or(0.0, |x| areas[&x].1);
            pa.total_cmp(&pb).then(a.name.cmp(&b.name))
        });
        out.extend(area_families);
        if rest.is_empty() {
            continue;
        }
        if members.len() <= SMALL_NAMESPACE {
            out.push(Family {
                namespace,
                name: namespace_name,
                source: FamilySource::Namespace,
                area: None,
                objects: rest.iter().map(|o| o.id).collect(),
            });
            continue;
        }
        out.extend(named_families(namespace, &rest));
    }
    out
}

/// The families names give in a namespace too large to be one: `prefix__` families, word families of at least four,
/// and the rest ungrouped.
fn named_families(namespace: Uuid, rest: &[&Object]) -> Vec<Family> {
    let mut prefixed: BTreeMap<String, Vec<Uuid>> = BTreeMap::new();
    let mut unprefixed = Vec::new();
    for o in rest {
        match o.name.find("__").filter(|&i| i > 0) {
            Some(i) => prefixed.entry(o.name[..i].to_string()).or_default().push(o.id),
            None => unprefixed.push(*o),
        }
    }
    let names: Vec<&str> = unprefixed.iter().map(|o| o.name.as_str()).collect();
    let prefix = shared_prefix(&names);
    let word_of = |name: &str| -> String {
        let rest = prefix.as_deref().and_then(|p| name.strip_prefix(p)).unwrap_or(name);
        first_word(rest).to_string()
    };
    let mut words: BTreeMap<String, Vec<(String, Uuid)>> = BTreeMap::new();
    for o in &unprefixed {
        let word = word_of(&o.name);
        words.entry(word.to_lowercase()).or_default().push((word, o.id));
    }
    let mut out: Vec<Family> = prefixed
        .into_iter()
        .map(|(name, objects)| Family {
            namespace,
            name,
            source: FamilySource::Prefix,
            area: None,
            objects,
        })
        .collect();
    let mut ungrouped = Vec::new();
    for (_, members) in words {
        if members.len() >= FAMILY_AT_LEAST {
            let mut spellings: BTreeMap<&str, usize> = BTreeMap::new();
            for (spelling, _) in &members {
                *spellings.entry(spelling.as_str()).or_default() += 1;
            }
            let name = spellings
                .into_iter()
                .max_by(|a, b| a.1.cmp(&b.1).then(b.0.cmp(a.0)))
                .map_or_else(String::new, |s| s.0.to_string());
            out.push(Family {
                namespace,
                name,
                source: FamilySource::Word,
                area: None,
                objects: members.into_iter().map(|(_, id)| id).collect(),
            });
        } else {
            ungrouped.extend(members.into_iter().map(|(_, id)| id));
        }
    }
    let order: BTreeMap<Uuid, usize> = rest.iter().enumerate().map(|(i, o)| (o.id, i)).collect();
    for family in &mut out {
        family
            .objects
            .sort_by_key(|id| order.get(id).copied().unwrap_or(usize::MAX));
    }
    out.sort_by(|a, b| {
        a.name
            .to_lowercase()
            .cmp(&b.name.to_lowercase())
            .then(a.name.cmp(&b.name))
    });
    if !ungrouped.is_empty() {
        ungrouped.sort_by_key(|id| order.get(id).copied().unwrap_or(usize::MAX));
        out.push(Family {
            namespace,
            name: "ungrouped".to_string(),
            source: FamilySource::Ungrouped,
            area: None,
            objects: ungrouped,
        });
    }
    out
}

/// A name as names are matched: small letters, no `_`.
fn plain(name: &str) -> String {
    name.chars().filter(|c| *c != '_').collect::<String>().to_lowercase()
}

/// What a column's name refers to, without its key ending: `node_id` is `node`, `StoreKey` is `Store`,
/// `PromotionID` is `Promotion`; a column named only `id` refers to nothing.
fn named_stem(column: &str) -> Option<&str> {
    let lower = column.to_ascii_lowercase();
    for end in ["_id", "_key"] {
        if lower.len() > end.len() && lower.ends_with(end) {
            return Some(&column[..column.len() - end.len()]);
        }
    }
    for end in ["ID", "Id", "Key", "KEY"] {
        if let Some(stem) = column
            .strip_suffix(end)
            .filter(|s| s.ends_with(|c: char| c.is_ascii_lowercase()))
        {
            return Some(stem);
        }
    }
    None
}

/// Whether a plain stem names an object whose plain name (its shared prefix taken off) is `target`: as it is, or as
/// its plural (`node` and `nodes`, `box` and `boxes`, `category` and `categories`).
fn names(stem: &str, target: &str) -> bool {
    !stem.is_empty()
        && (target == stem
            || target == format!("{stem}s")
            || target == format!("{stem}es")
            || stem.strip_suffix('y').is_some_and(|s| target == format!("{s}ies")))
}

/// Every link, and the shared keys taken out of them: declared foreign keys, then names, then comments, each column
/// in one link at most; links touching a copy are not drawn.
fn links(model: &Model, kept: &[&Object]) -> (Vec<Link>, Vec<SharedKey>) {
    let kept_ids: BTreeMap<Uuid, &Object> = kept.iter().map(|o| (o.id, *o)).collect();
    let mut columns: Vec<Column> = rows(model, "cortex.columns")
        .iter()
        .filter_map(|r| {
            Some(Column {
                id: uuid(r, "id")?,
                object: uuid(r, "object")?,
                name: text(r, "name")?,
                position: number(r, "position"),
                comment: text(r, "comment"),
            })
        })
        .filter(|c| kept_ids.contains_key(&c.object))
        .collect();
    columns.sort_by(|a, b| {
        a.object
            .cmp(&b.object)
            .then(a.position.total_cmp(&b.position))
            .then(a.id.cmp(&b.id))
    });
    let mut key_columns: BTreeMap<Uuid, Vec<(f64, Uuid)>> = BTreeMap::new();
    for r in rows(model, "cortex.constraint_columns") {
        if let (Some(constraint), Some(column)) = (uuid(r, "constraint"), uuid(r, "column")) {
            key_columns
                .entry(constraint)
                .or_default()
                .push((number(r, "position"), column));
        }
    }
    let mut out = BTreeSet::new();
    let mut linked: BTreeSet<Uuid> = BTreeSet::new();
    for r in rows(model, "cortex.constraints") {
        if text(r, "kind").as_deref() != Some("foreign") {
            continue;
        }
        let (Some(id), Some(from)) = (uuid(r, "id"), uuid(r, "object")) else {
            continue;
        };
        let mut cols = key_columns.get(&id).cloned().unwrap_or_default();
        cols.sort_by(|a, b| a.0.total_cmp(&b.0).then(a.1.cmp(&b.1)));
        let cols: Vec<Uuid> = cols.into_iter().map(|c| c.1).collect();
        // a key's columns are linked where it says, so no name or comment links them elsewhere
        linked.extend(cols.iter().copied());
        // a key to a table the design does not hold (kept by its name) draws no line
        let Some(to) = uuid(r, "to_object") else {
            continue;
        };
        if kept_ids.contains_key(&from) && kept_ids.contains_key(&to) {
            out.insert(Link {
                from,
                to,
                columns: cols,
                source: LinkSource::Declared,
            });
        }
    }
    // the objects of each namespace, by their plain name with and without the namespace's shared prefix
    let mut by_namespace: BTreeMap<Uuid, Vec<&Object>> = BTreeMap::new();
    for o in kept {
        by_namespace.entry(o.namespace).or_default().push(o);
    }
    let plain_names: BTreeMap<Uuid, Vec<(String, String, Uuid)>> = by_namespace
        .iter()
        .map(|(ns, objects)| {
            let names: Vec<&str> = objects.iter().map(|o| o.name.as_str()).collect();
            let prefix = shared_prefix(&names);
            let list = objects
                .iter()
                .map(|o| {
                    let short = prefix
                        .as_deref()
                        .and_then(|p| o.name.strip_prefix(p))
                        .unwrap_or(&o.name);
                    (plain(short), plain(&o.name), o.id)
                })
                .collect();
            (*ns, list)
        })
        .collect();
    for c in &columns {
        if linked.contains(&c.id) {
            continue;
        }
        let Some(owner) = kept_ids.get(&c.object) else { continue };
        let candidates = &plain_names[&owner.namespace];
        let named = named_stem(&c.name).map(plain).and_then(|stem| {
            candidates
                .iter()
                .find(|(short, full, id)| *id != c.object && (names(&stem, short) || names(&stem, full)))
                .map(|t| (t.2, LinkSource::Named))
        });
        let described = || {
            if !c.name.to_ascii_lowercase().ends_with("_id") {
                return None;
            }
            let comment = c.comment.as_deref()?;
            comment
                .split(|ch: char| !(ch.is_ascii_alphanumeric() || ch == '_'))
                .filter(|w| !w.is_empty())
                .find_map(|word| {
                    let word = plain(word);
                    candidates
                        .iter()
                        .find(|(short, full, id)| *id != c.object && (word == *short || word == *full))
                        .map(|t| (t.2, LinkSource::Described))
                })
        };
        if let Some((to, source)) = named.or_else(described) {
            linked.insert(c.id);
            out.insert(Link {
                from: c.object,
                to,
                columns: vec![c.id],
                source,
            });
        }
    }
    // shared keys: referred to by more than max(25, 15% of the namespace's objects) objects
    let mut referrers: BTreeMap<Uuid, BTreeSet<Uuid>> = BTreeMap::new();
    for l in &out {
        referrers.entry(l.to).or_default().insert(l.from);
    }
    let mut shared = Vec::new();
    for (to, from) in &referrers {
        let size = kept_ids
            .get(to)
            .map_or(0, |o| by_namespace.get(&o.namespace).map_or(0, Vec::len));
        #[allow(clippy::cast_precision_loss)]
        let threshold = SHARED_AT_LEAST.max(SHARED_SHARE * size as f64);
        #[allow(clippy::cast_precision_loss)]
        let over = from.len() as f64 > threshold;
        if over {
            shared.push(SharedKey {
                object: *to,
                referred_by: from.len(),
            });
        }
    }
    let shared_ids: BTreeSet<Uuid> = shared.iter().map(|s| s.object).collect();
    let links = out.into_iter().filter(|l| !shared_ids.contains(&l.to)).collect();
    (links, shared)
}

#[cfg(test)]
mod tests {
    use serde_json::json;

    use super::*;

    /// A model built by hand: namespaces, objects (tables unless named otherwise), columns, foreign keys, areas.
    #[derive(Default)]
    struct Build {
        tables: BTreeMap<String, Vec<Value>>,
        next: u128,
    }

    impl Build {
        fn id(&mut self) -> Uuid {
            self.next += 1;
            Uuid::from_u128(self.next)
        }
        fn push(&mut self, table: &str, row: Value) {
            self.tables.entry(table.to_string()).or_default().push(row);
        }
        fn namespace(&mut self, name: &str) -> Uuid {
            let id = self.id();
            let position = self.tables.get("cortex.namespaces").map_or(1, Vec::len) + 1;
            self.push(
                "cortex.namespaces",
                json!({"id": id, "name": name, "position": position}),
            );
            id
        }
        fn object(&mut self, namespace: Uuid, name: &str, kind: &str) -> Uuid {
            let id = self.id();
            let position = self.tables.get("cortex.objects").map_or(1, Vec::len) + 1;
            self.push(
                "cortex.objects",
                json!({"id": id, "namespace": namespace, "name": name, "kind": kind, "position": position}),
            );
            id
        }
        fn table(&mut self, namespace: Uuid, name: &str) -> Uuid {
            self.object(namespace, name, "table")
        }
        fn column(&mut self, object: Uuid, name: &str, comment: Option<&str>) -> Uuid {
            let id = self.id();
            self.push(
                "cortex.columns",
                json!({"id": id, "object": object, "name": name, "position": 1, "comment": comment}),
            );
            id
        }
        fn foreign_key(&mut self, from: Uuid, column: Uuid, to: Uuid) {
            let id = self.id();
            self.push(
                "cortex.constraints",
                json!({"id": id, "object": from, "kind": "foreign", "to_object": to}),
            );
            let cc = self.id();
            self.push(
                "cortex.constraint_columns",
                json!({"id": cc, "constraint": id, "column": column, "position": 1}),
            );
        }
        /// A foreign key to a table the design does not hold, kept by its name (task SF-88, step 1).
        fn foreign_key_by_name(&mut self, from: Uuid, column: Uuid, namespace: &str, name: &str) {
            let id = self.id();
            self.push(
                "cortex.constraints",
                json!({"id": id, "object": from, "kind": "foreign", "to_object": null, "to_namespace": namespace, "to_name": name}),
            );
            let cc = self.id();
            self.push(
                "cortex.constraint_columns",
                json!({"id": cc, "constraint": id, "column": column, "position": 1, "to_column_name": "id"}),
            );
        }
        fn area(&mut self, namespace: Uuid, name: &str, objects: &[Uuid]) -> Uuid {
            let id = self.id();
            self.push(
                "ui.subject_areas",
                json!({"id": id, "namespace": namespace, "name": name, "position": 1}),
            );
            for o in objects {
                self.push(
                    "ui.object_places",
                    json!({"id": o, "namespace": namespace, "subject_area": id}),
                );
            }
            id
        }
        fn model(&self) -> Model {
            Model {
                tables: self.tables.clone(),
            }
        }
    }

    fn drawn() -> BTreeSet<String> {
        ["table".to_string(), "view".to_string()].into()
    }

    fn family<'a>(s: &'a Shape, name: &str) -> &'a Family {
        s.families
            .iter()
            .find(|f| f.name == name)
            .unwrap_or_else(|| panic!("no family {name}: {:?}", s.families))
    }

    /// A namespace of more than twelve tables, with these names, plus as many fillers as asked.
    fn large(b: &mut Build, names: &[&str]) -> (Uuid, BTreeMap<String, Uuid>) {
        let ns = b.namespace("shop");
        let mut ids = BTreeMap::new();
        for name in names {
            ids.insert((*name).to_string(), b.table(ns, name));
        }
        (ns, ids)
    }

    #[test]
    fn a_prefix_name_makes_a_family() {
        let mut b = Build::default();
        let names = [
            "billing__invoices",
            "billing__payments",
            "crm__leads",
            "a1",
            "b2",
            "c3",
            "d4",
            "e5",
            "f6",
            "g7",
            "h8",
            "i9",
            "j10",
        ];
        let (_, ids) = large(&mut b, &names);
        let s = shape(&b.model(), &drawn());
        assert_eq!(
            family(&s, "billing").objects,
            vec![ids["billing__invoices"], ids["billing__payments"]]
        );
        assert_eq!(family(&s, "billing").source, FamilySource::Prefix);
        assert_eq!(family(&s, "crm").objects, vec![ids["crm__leads"]]);
    }

    #[test]
    fn the_first_word_after_a_prefix_most_of_the_namespace_shares_makes_a_family_when_at_least_four_tables_share_it() {
        let mut b = Build::default();
        let names = [
            "tbl_ShopLogins",
            "tbl_ShopOrders",
            "tbl_ShopCarts",
            "tbl_ShopItems",
            "tbl_ShipLog",
            "tbl_ShipRoute",
            "tbl_ShipRates",
            "tbl_Users",
            "tbl_Roles",
            "tbl_Grants",
            "tbl_Audit",
            "tbl_Config",
            "lookup",
        ];
        let (_, ids) = large(&mut b, &names);
        let s = shape(&b.model(), &drawn());
        let shop = family(&s, "Shop");
        assert_eq!(shop.source, FamilySource::Word);
        assert_eq!(
            shop.objects,
            vec![
                ids["tbl_ShopLogins"],
                ids["tbl_ShopOrders"],
                ids["tbl_ShopCarts"],
                ids["tbl_ShopItems"]
            ]
        );
        // three Ship tables are not enough for a family
        assert!(s.families.iter().all(|f| f.name != "Ship"));
    }

    #[test]
    fn a_table_no_family_takes_is_ungrouped() {
        let mut b = Build::default();
        let names = [
            "order_a", "order_b", "order_c", "order_d", "alpha", "beta", "gamma", "delta", "epsilon", "zeta", "eta",
            "theta", "iota",
        ];
        let (_, ids) = large(&mut b, &names);
        let s = shape(&b.model(), &drawn());
        let ungrouped = family(&s, "ungrouped");
        assert_eq!(ungrouped.source, FamilySource::Ungrouped);
        assert!(ungrouped.objects.contains(&ids["alpha"]) && !ungrouped.objects.contains(&ids["order_a"]));
        assert_eq!(ungrouped.objects.len(), 9);
    }

    #[test]
    fn a_namespace_of_twelve_tables_or_fewer_is_one_family() {
        let mut b = Build::default();
        let ns = b.namespace("small");
        let ids: Vec<Uuid> = (0..12).map(|i| b.table(ns, &format!("billing__t{i}"))).collect();
        let s = shape(&b.model(), &drawn());
        assert_eq!(s.families.len(), 1);
        assert_eq!(s.families[0].source, FamilySource::Namespace);
        assert_eq!(s.families[0].name, "small");
        assert_eq!(s.families[0].objects, ids);
    }

    #[test]
    fn a_subject_area_and_an_object_placed_by_hand_win_over_the_family_its_name_gives() {
        let mut b = Build::default();
        let names = [
            "billing__invoices",
            "billing__payments",
            "billing__refunds",
            "a1",
            "b2",
            "c3",
            "d4",
            "e5",
            "f6",
            "g7",
            "h8",
            "i9",
            "j10",
        ];
        let (ns, ids) = large(&mut b, &names);
        let area = b.area(ns, "money", &[ids["billing__refunds"], ids["a1"]]);
        let s = shape(&b.model(), &drawn());
        let money = family(&s, "money");
        assert_eq!(money.source, FamilySource::Area);
        assert_eq!(money.area, Some(area));
        assert_eq!(money.objects, vec![ids["billing__refunds"], ids["a1"]]);
        assert_eq!(
            family(&s, "billing").objects,
            vec![ids["billing__invoices"], ids["billing__payments"]]
        );
    }

    #[test]
    fn dated_tables_and_temporary_names_stack_as_copies_under_one_table_and_draw_no_lines() {
        let mut b = Build::default();
        let ns = b.namespace("logs");
        let orders = b.table(ns, "orders");
        let old = b.table(ns, "orders_old");
        let bak = b.table(ns, "orders_bak");
        let three = b.table(ns, "orders_3");
        let march = b.table(ns, "tbl_ShipLog202203");
        let april = b.table(ns, "tbl_ShipLog202204");
        let customers = b.table(ns, "customers");
        let fk = b.column(old, "customer_id", None);
        b.foreign_key(old, fk, customers);
        let s = shape(&b.model(), &drawn());
        let temporary = s
            .copies
            .iter()
            .find(|c| c.kind == CopyKind::Temporary)
            .expect("temporary copies");
        assert_eq!(temporary.under, orders);
        assert_eq!(temporary.copies, vec![three, bak, old]);
        let series = s
            .copies
            .iter()
            .find(|c| c.kind == CopyKind::Dated)
            .expect("a dated series");
        assert_eq!((series.under, series.copies.clone()), (april, vec![march]));
        // a copy draws no lines and is in no family
        assert!(s.links.iter().all(|l| l.from != old && l.to != old));
        assert!(
            s.families
                .iter()
                .all(|f| !f.objects.contains(&old) && !f.objects.contains(&march))
        );
    }

    #[test]
    fn links_come_from_declared_foreign_keys_then_a_column_that_names_a_table_then_an_id_column_whose_comment_names_one()
     {
        let mut b = Build::default();
        let ns = b.namespace("graph");
        let nodes = b.table(ns, "nodes");
        let stores = b.table(ns, "tbl_Stores");
        let promotions = b.table(ns, "tbl_Promotions");
        let edges = b.table(ns, "tbl_Edges");
        let customers = b.table(ns, "customers");
        let declared = b.column(edges, "node_id", None);
        b.foreign_key(edges, declared, customers);
        let store_key = b.column(edges, "StoreKey", None);
        let promotion = b.column(edges, "PromotionID", None);
        let owner = b.column(edges, "owner_id", Some("the customers row that owns the edge"));
        let s = shape(&b.model(), &drawn());
        let find = |column: Uuid| {
            s.links
                .iter()
                .find(|l| l.columns == vec![column])
                .map(|l| (l.to, l.source))
        };
        // declared first: node_id points where its key says, not at nodes
        assert_eq!(find(declared), Some((customers, LinkSource::Declared)));
        assert_eq!(find(store_key), Some((stores, LinkSource::Named)));
        assert_eq!(find(promotion), Some((promotions, LinkSource::Named)));
        assert_eq!(find(owner), Some((customers, LinkSource::Described)));
        assert!(s.links.iter().all(|l| l.to != nodes));
    }

    #[test]
    fn a_foreign_key_by_name_marks_its_columns_linked() {
        let mut b = Build::default();
        let ns = b.namespace("graph");
        b.table(ns, "nodes");
        let edges = b.table(ns, "edges");
        // node_id's key refers to a table the read left out, by its name: the column is linked to it, so the name
        // never links it to the design's nodes table, and no line is drawn
        let node_id = b.column(edges, "node_id", Some("the nodes row it starts from"));
        b.foreign_key_by_name(edges, node_id, "archive", "nodes");
        let s = shape(&b.model(), &drawn());
        assert!(s.links.iter().all(|l| !l.columns.contains(&node_id)), "{:?}", s.links);
    }

    #[test]
    fn a_table_more_than_max_25_and_15_percent_of_its_namespace_tables_refer_to_is_a_shared_key_noted_and_not_drawn() {
        let mut b = Build::default();
        let ns = b.namespace("big");
        let tenants = b.table(ns, "tenants");
        let users = b.table(ns, "users");
        for i in 0..26 {
            let t = b.table(ns, &format!("t{i:02}"));
            let c = b.column(t, "tenant_id", None);
            b.foreign_key(t, c, tenants);
        }
        for i in 0..25 {
            let t = b.table(ns, &format!("u{i:02}"));
            let c = b.column(t, "user_id", None);
            b.foreign_key(t, c, users);
        }
        let s = shape(&b.model(), &drawn());
        assert_eq!(
            s.shared_keys,
            vec![SharedKey {
                object: tenants,
                referred_by: 26
            }]
        );
        assert!(s.links.iter().all(|l| l.to != tenants));
        // 25 is not more than max(25, 15% of 53): users is drawn
        assert_eq!(s.links.iter().filter(|l| l.to == users).count(), 25);
    }

    #[test]
    fn the_same_model_always_gives_the_same_shape() {
        let mut b = Build::default();
        let names = [
            "tbl_ShopLogins",
            "tbl_ShopOrders",
            "tbl_ShopCarts",
            "tbl_ShopItems",
            "billing__invoices",
            "orders",
            "orders_old",
            "log202201",
            "log202202",
            "tbl_Users",
            "tbl_Roles",
            "tbl_Grants",
            "tbl_Audit",
        ];
        let (_, ids) = large(&mut b, &names);
        let c = b.column(ids["tbl_ShopOrders"], "user_id", None);
        b.foreign_key(ids["tbl_ShopOrders"], c, ids["tbl_Users"]);
        let model = b.model();
        let mut reversed = model.clone();
        for rows in reversed.tables.values_mut() {
            rows.reverse();
        }
        let first = shape(&model, &drawn());
        assert_eq!(first, shape(&model, &drawn()));
        assert_eq!(first, shape(&reversed, &drawn()));
    }
}
