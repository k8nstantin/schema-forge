//! The store compared with the schema this binary was built from, object by object (decision schema-dump: the
//! database always matches the repository). The query is the repository's own, `schema/dump/store_inventory.sql`:
//! every role, schema, table, column, constraint, index, function, trigger, policy, type, privilege and comment, and
//! the rows the repository writes (the plugins, the engines with their versions, flavors and kinds, the migrations
//! with their checksums). What it must find is `schema/dump/schema_forge_inventory.tsv`, the same query run on the
//! store CI builds from the repository. Both are built into the binary, so a binary opening a store installed from
//! other files says so before it works on it. Drift is reported, never repaired.

use std::collections::BTreeMap;

use crate::{Account, Store, StoreError};

/// The query: one row per object, `(kind, name, detail)`.
const QUERY: &str = include_str!("../../../schema/dump/store_inventory.sql");
/// What the query finds on the store CI builds from the repository this binary was built from.
const BUILT: &str = include_str!("../../../schema/dump/schema_forge_inventory.tsv");

/// How an object of the store stands against the schema the binary was built from.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Verdict {
    /// In both, with a different detail.
    Differs,
    /// In the schema the binary was built from, not in the store.
    Missing,
    /// In the store, not in the schema the binary was built from.
    Extra,
}

/// One object that is not as the binary was built to find it.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Difference {
    /// How it stands.
    pub verdict: Verdict,
    /// The kind of object: `table`, `column`, `function`, `policy`, `row`, ...
    pub kind: String,
    /// Its name: `cortex.undo(turn uuid)`, `ui.layout_pins.design`, ...
    pub name: String,
    /// Its detail in the store, when the store has it.
    pub store: Option<String>,
    /// Its detail in the schema the binary was built from, when that has it.
    pub built: Option<String>,
}

/// The store against the schema the binary was built from.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Drift {
    /// How many objects were compared: the store's and the built schema's together.
    pub checked: usize,
    /// Every object that is not the same, in kind and name order.
    pub differences: Vec<Difference>,
}

impl Drift {
    /// True when every object is the same.
    #[must_use]
    pub fn is_clean(&self) -> bool {
        self.differences.is_empty()
    }
}

/// The objects of a kept inventory or of the query's rows: `(kind, name) -> detail`.
type Objects = BTreeMap<(String, String), String>;

/// The kept inventory's objects. Lines starting with `#` are comments.
fn parse(text: &str) -> Objects {
    text.lines()
        .filter(|line| !line.trim().is_empty() && !line.starts_with('#'))
        .filter_map(|line| {
            let mut parts = line.splitn(3, '\t');
            Some((
                (parts.next()?.to_string(), parts.next()?.to_string()),
                parts.next()?.to_string(),
            ))
        })
        .collect()
}

/// Every object of either side that is not the same in both.
fn compare(store: &Objects, built: &Objects) -> Drift {
    let mut keys: Vec<&(String, String)> = store.keys().chain(built.keys()).collect();
    keys.sort();
    keys.dedup();
    let differences = keys
        .iter()
        .filter_map(|key| {
            let (s, b) = (store.get(*key), built.get(*key));
            let verdict = match (s, b) {
                (Some(s), Some(b)) if s == b => return None,
                (Some(_), Some(_)) => Verdict::Differs,
                (None, _) => Verdict::Missing,
                (Some(_), None) => Verdict::Extra,
            };
            Some(Difference {
                verdict,
                kind: key.0.clone(),
                name: key.1.clone(),
                store: s.cloned(),
                built: b.cloned(),
            })
        })
        .collect();
    Drift {
        checked: keys.len(),
        differences,
    }
}

/// How many objects the binary was built to find.
#[must_use]
pub fn built_objects() -> usize {
    parse(BUILT).len()
}

impl Store {
    /// Compares every object of the store with the schema this binary was built from, reading as `account` (any
    /// account of the cortex may: the catalogs and the declaration tables are read by all of them). Changes nothing.
    pub async fn drift(&self, account: &Account) -> Result<Drift, StoreError> {
        let found = self
            .read(account, async |tx| {
                let rows = tx.query(QUERY, &[]).await?;
                Ok(rows
                    .iter()
                    .map(|row| {
                        (
                            (row.get::<_, String>(0), row.get::<_, String>(1)),
                            row.get::<_, String>(2),
                        )
                    })
                    .collect::<Objects>())
            })
            .await?;
        Ok(compare(&found, &parse(BUILT)))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn objects(lines: &[(&str, &str, &str)]) -> Objects {
        lines
            .iter()
            .map(|(k, n, d)| (((*k).to_string(), (*n).to_string()), (*d).to_string()))
            .collect()
    }

    #[test]
    fn the_built_inventory_holds_every_kind_of_object_the_query_lists() {
        let built = parse(BUILT);
        for kind in [
            "database",
            "role",
            "schema",
            "table",
            "column",
            "constraint",
            "index",
            "function",
            "trigger",
            "policy",
            "row",
        ] {
            assert!(built.keys().any(|(k, _)| k == kind), "no {kind} in the built inventory");
        }
        assert!(built.contains_key(&("function".to_string(), "cortex.undo(turn uuid)".to_string())));
        assert_eq!(built.len(), built_objects());
    }

    #[test]
    fn the_same_objects_are_clean() {
        let a = objects(&[
            ("table", "cortex.designs", "owner cortex_owner"),
            ("role", "ui_service", "login true"),
        ]);
        let drift = compare(&a, &a.clone());
        assert!(drift.is_clean());
        assert_eq!(drift.checked, 2);
    }

    #[test]
    fn a_changed_a_missing_and_an_extra_object_are_each_named_with_both_sides() {
        let built = objects(&[
            ("function", "cortex.undo(turn uuid)", "definition aaa"),
            ("policy", "ui.layout_pins.everyone", "using true"),
        ]);
        let store = objects(&[
            ("function", "cortex.undo(turn uuid)", "definition bbb"),
            ("grant", "ui.pinned_notes", "cortex_reader=a"),
        ]);
        let drift = compare(&store, &built);
        assert_eq!(drift.checked, 3);
        let found: Vec<(Verdict, &str)> = drift.differences.iter().map(|d| (d.verdict, d.name.as_str())).collect();
        assert_eq!(
            found,
            vec![
                (Verdict::Differs, "cortex.undo(turn uuid)"),
                (Verdict::Extra, "ui.pinned_notes"),
                (Verdict::Missing, "ui.layout_pins.everyone"),
            ]
        );
        assert_eq!(drift.differences[0].store.as_deref(), Some("definition bbb"));
        assert_eq!(drift.differences[0].built.as_deref(), Some("definition aaa"));
    }
}
