//! The rows the canvas draws, typed (rule no-untyped): one struct per table of the shared model and of `ui`, a field
//! per column, each column's name and type as `schema/cortex` and `schema/ui` give it. A design is read once, one
//! query per table by its design column (rule no-query-per-screen), and kept current from the log: a row change's
//! image (`cortex.row_changes`, `to_jsonb` of the row) is read back into the same struct.

use schema_forge_store::{Row, StoreError, Transaction};
use serde::{Deserialize, Serialize};
use serde_json::Value;
use utoipa::ToSchema;
use uuid::Uuid;

/// A design as the canvas lists it.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize, ToSchema)]
pub struct DesignSummary {
    /// Its id.
    pub id: Uuid,
    /// As people call it.
    pub name: String,
    /// Its engine (as the cortex names it; the canvas shows it, never branches on it).
    pub engine: String,
    /// Its engine's version.
    pub version: String,
    /// Its engine's flavor.
    pub flavor: String,
    /// Its newest committed turn's number; 0 before the first.
    pub seq: i32,
    /// When it was last touched: its newest turn's end, or its start while it is open (ISO 8601); none before its first
    /// turn.
    pub touched_at: Option<String>,
    /// The connection it is read from, if it is read from one.
    pub connection: Option<DesignConnection>,
    /// Its newest read, if it was read from a source.
    pub last_read: Option<DesignLastRead>,
}

/// The connection a design is read from.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize, ToSchema)]
pub struct DesignConnection {
    /// The connection.
    pub id: Uuid,
    /// As people call it.
    pub name: String,
}

/// A design's newest read.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize, ToSchema)]
pub struct DesignLastRead {
    /// The read.
    pub read: Uuid,
    /// running, stored or failed.
    pub outcome: String,
    /// When it ended (ISO 8601); none while it runs.
    pub ended_at: Option<String>,
    /// Where and why it failed, in words; none unless it failed.
    pub error: Option<String>,
}

/// The select list and joins of a design's summary, every field in one query with the design (rule
/// no-query-per-screen): its turns' newest number and time, its connection, its newest read.
pub(crate) const SUMMARY_SELECT: &str = "SELECT d.id, d.name, d.engine, d.engine_version, d.flavor, \
     coalesce((SELECT max(t.seq) FROM cortex.turns t WHERE t.design = d.id), 0), \
     (SELECT to_json(coalesce(t.ended_at, t.started_at)) #>> '{}' FROM cortex.turns t WHERE t.design = d.id \
      ORDER BY t.started_at DESC LIMIT 1), \
     c.id, c.name, r.id, r.outcome, to_json(r.ended_at) #>> '{}', r.error \
     FROM cortex.designs d \
     LEFT JOIN cortex.workspace_design_connections w ON w.design = d.id \
     LEFT JOIN cortex.workspace_connections c ON c.id = w.connection \
     LEFT JOIN LATERAL (SELECT s.id, s.outcome, s.ended_at, s.error FROM cortex.source_reads s WHERE s.design = d.id \
       ORDER BY s.started_at DESC, s.id DESC LIMIT 1) r ON true";

impl DesignSummary {
    /// A row of [`SUMMARY_SELECT`].
    pub(crate) fn from_row(row: &Row) -> DesignSummary {
        let connection = row
            .get::<_, Option<Uuid>>(7)
            .map(|id| DesignConnection { id, name: row.get(8) });
        let last_read = row.get::<_, Option<Uuid>>(9).map(|read| DesignLastRead {
            read,
            outcome: row.get(10),
            ended_at: row.get(11),
            error: row.get(12),
        });
        DesignSummary {
            id: row.get(0),
            name: row.get(1),
            engine: row.get(2),
            version: row.get(3),
            flavor: row.get(4),
            seq: row.get(5),
            touched_at: row.get(6),
            connection,
            last_read,
        }
    }
}

/// What a row change did.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize, ToSchema)]
#[serde(rename_all = "snake_case")]
pub enum ChangeAction {
    /// The row was made.
    Insert,
    /// The row was changed; the row is as it is after.
    Update,
    /// The row was removed; the row is as it was before.
    Delete,
}

/// One row changed by a committed turn.
#[derive(Clone, Debug, PartialEq, Serialize, ToSchema)]
pub struct Change {
    /// The number of the turn that changed it.
    pub turn_seq: i32,
    /// What it did.
    pub action: ChangeAction,
    /// The row: after an insert or an update, before a delete.
    pub row: DesignRow,
}

macro_rules! tables {
    ($(
        $variant:ident / $field:ident : $row:ident = $table:literal ($doc:literal) {
            $( $col:ident : $ty:ty $( => $select:literal )? ),+ $(,)?
        }
    )+) => {
        $(
            #[doc = concat!("A row of `", $table, "`: ", $doc)]
            #[derive(Clone, Debug, PartialEq, Serialize, Deserialize, ToSchema)]
            pub struct $row {
                $( #[allow(missing_docs)] pub $col: $ty, )+
            }

            impl $row {
                /// The select list: every column, a NUMERIC one read as float8.
                fn select() -> String {
                    let columns: Vec<String> = vec![ $( {
                        let column = stringify!($col).trim_start_matches("r#");
                        let select: Option<&str> = None $( .or(Some($select)) )?;
                        select.map_or_else(|| format!("\"{column}\""), |s| format!("{s} AS \"{column}\""))
                    } ),+ ];
                    columns.join(", ")
                }

                fn from_row(row: &Row) -> $row {
                    $row { $( $col: row.get(stringify!($col).trim_start_matches("r#")) ),+ }
                }
            }
        )+

        /// A design whole, as the canvas draws it: its summary and every row of its shared model and of `ui`, the
        /// design's own rows only.
        #[derive(Clone, Debug, PartialEq, Serialize, ToSchema)]
        pub struct DesignView {
            /// The design.
            pub summary: DesignSummary,
            $( #[doc = concat!("The rows of `", $table, "`.")] pub $field: Vec<$row>, )+
        }

        /// A row of any table of [`DesignView`], named by its table.
        #[derive(Clone, Debug, PartialEq, Serialize, ToSchema)]
        #[serde(tag = "table", content = "row", rename_all = "snake_case")]
        pub enum DesignRow {
            $( #[doc = concat!("A row of `", $table, "`.")] $variant($row), )+
        }

        impl DesignRow {
            /// The row's id.
            #[must_use]
            pub fn id(&self) -> Uuid {
                match self { $( DesignRow::$variant(r) => r.id, )+ }
            }

            /// A logged image of a row of `table` (`cortex.objects`), read back into its struct; `None` for a table the
            /// canvas does not draw (an engine's own).
            pub(crate) fn from_image(table: &str, image: Value) -> Option<Result<DesignRow, serde_json::Error>> {
                match table {
                    $( $table => Some(serde_json::from_value::<$row>(image).map(DesignRow::$variant)), )+
                    _ => None,
                }
            }
        }

        impl DesignView {
            /// Every table's rows of a design, one query each by its design column.
            pub(crate) async fn read(tx: &Transaction<'_>, summary: DesignSummary) -> Result<DesignView, StoreError> {
                let design = summary.id;
                $(
                    let $field = tx
                        .query(&format!("SELECT {} FROM {} WHERE design = $1 ORDER BY id", $row::select(), $table), &[&design])
                        .await?
                        .iter()
                        .map($row::from_row)
                        .collect();
                )+
                Ok(DesignView { summary, $( $field, )+ })
            }

            /// Applies one change: an insert or an update puts the row in its place by id; a delete takes it out.
            pub(crate) fn apply(&mut self, action: ChangeAction, row: &DesignRow) {
                match row {
                    $( DesignRow::$variant(r) => place(&mut self.$field, action, r, |x| x.id), )+
                }
            }

            /// The rows as a core [`schema_forge_core::Model`], each table under its name, for the shape.
            pub(crate) fn model(&self) -> schema_forge_core::Model {
                let mut tables = std::collections::BTreeMap::new();
                $(
                    tables.insert(
                        $table.to_string(),
                        self.$field.iter().filter_map(|r| serde_json::to_value(r).ok()).collect(),
                    );
                )+
                schema_forge_core::Model { tables }
            }
        }
    };
}

/// Puts a row in a vector kept in id order, or takes it out.
fn place<T: Clone>(rows: &mut Vec<T>, action: ChangeAction, row: &T, id: impl Fn(&T) -> Uuid) {
    let key = id(row);
    let at = rows.binary_search_by(|r| id(r).cmp(&key));
    match (action, at) {
        (ChangeAction::Delete, Ok(i)) => {
            rows.remove(i);
        }
        (ChangeAction::Delete, Err(_)) => {}
        (_, Ok(i)) => rows[i] = row.clone(),
        (_, Err(i)) => rows.insert(i, row.clone()),
    }
}

tables! {
    Namespace / namespaces: NamespaceRow = "cortex.namespaces" ("a namespace (a database, a schema)") {
        id: Uuid, design: Uuid, parent: Option<Uuid>, name: String, position: f64 => "position::float8", comment: Option<String>,
    }
    Object / objects: ObjectRow = "cortex.objects" ("an object (a table, a view, a routine)") {
        id: Uuid, design: Uuid, engine: String, namespace: Uuid, kind: String, name: String, signature: String,
        parent: Option<Uuid>, position: f64 => "position::float8", comment: Option<String>, notes: Option<String>,
    }
    Column / columns: ColumnRow = "cortex.columns" ("a column of a table or a view") {
        id: Uuid, design: Uuid, object: Uuid, position: i32, name: String, r#type: String, nullable: bool,
        default_value: Option<String>, generated_expression: Option<String>, generated_stored: Option<bool>,
        collation: Option<String>, comment: Option<String>,
    }
    Index / indexes: IndexRow = "cortex.indexes" ("an index") {
        id: Uuid, design: Uuid, object: Uuid, position: i32, name: String, unique: bool, method: Option<String>,
        condition: Option<String>, comment: Option<String>,
    }
    IndexPart / index_parts: IndexPartRow = "cortex.index_parts" ("a part of an index") {
        id: Uuid, design: Uuid, index: Uuid, position: i32, column: Option<Uuid>, expression: Option<String>,
        descending: bool, included: bool,
    }
    Constraint / constraints: ConstraintRow = "cortex.constraints" ("a key or a check; a foreign key's table by id, or by its name when the design does not hold it") {
        id: Uuid, design: Uuid, object: Uuid, position: i32, name: Option<String>, kind: String,
        expression: Option<String>, to_object: Option<Uuid>, on_delete: Option<String>, on_update: Option<String>,
        enforced: bool, deferrable: bool, initially_deferred: bool, to_namespace: Option<String>, to_name: Option<String>,
    }
    ConstraintColumn / constraint_columns: ConstraintColumnRow = "cortex.constraint_columns" ("a column of a key; a foreign key's column by id, or by its name when the design does not hold its table") {
        id: Uuid, design: Uuid, constraint: Uuid, position: i32, column: Uuid, to_column: Option<Uuid>, to_column_name: Option<String>,
    }
    Dependency / dependencies: DependencyRow = "cortex.dependencies" ("an object using another, by id, or by its name when the design does not hold it") {
        id: Uuid, design: Uuid, object: Uuid, uses: Option<Uuid>, r#as: String, position: i32,
        uses_namespace: Option<String>, uses_name: Option<String>, uses_kind: Option<String>,
    }
    SubjectArea / subject_areas: SubjectAreaRow = "ui.subject_areas" ("an area someone made in a namespace") {
        id: Uuid, design: Uuid, namespace: Uuid, name: String, colour: Option<String>, position: f64 => "position::float8",
    }
    ObjectPlace / object_places: ObjectPlaceRow = "ui.object_places" ("an object put in an area by hand") {
        id: Uuid, design: Uuid, namespace: Uuid, subject_area: Uuid,
    }
    LayoutPin / layout_pins: LayoutPinRow = "ui.layout_pins" ("a table's place pinned in a drawing") {
        id: Uuid, design: Uuid, object: Uuid, drawing: String, family: Option<String>, centre: Option<Uuid>,
        x: f64 => "x::float8", y: f64 => "y::float8",
    }
    PinnedNote / pinned_notes: PinnedNoteRow = "ui.pinned_notes" ("a note pinned to an object or a namespace") {
        id: Uuid, design: Uuid, namespace: Option<Uuid>, object: Option<Uuid>, body: String, author: String,
        position: f64 => "position::float8",
    }
    CustomPerspective / custom_perspectives: CustomPerspectiveRow = "ui.custom_perspectives" ("a perspective of one's own") {
        id: Uuid, design: Uuid, name: String, description: Option<String>, position: f64 => "position::float8",
    }
    PerspectiveMember / perspective_members: PerspectiveMemberRow = "ui.perspective_members" ("an object in a perspective of one's own") {
        id: Uuid, design: Uuid, perspective: Uuid, object: Uuid, position: f64 => "position::float8", colour: Option<String>,
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn an_image_logged_before_the_upgrade_reads_back_with_the_new_columns_none() {
        // images as the log kept them at the cortex's version 5, before to_namespace, to_name, to_column_name and
        // uses_namespace, uses_name, uses_kind were columns
        let id = Uuid::now_v7();
        let constraint = json!({"id": id, "design": id, "object": id, "position": 1, "name": "fk", "kind": "foreign",
            "expression": null, "to_object": id, "on_delete": "restrict", "on_update": "restrict", "enforced": true,
            "deferrable": false, "initially_deferred": false});
        let Some(Ok(DesignRow::Constraint(c))) = DesignRow::from_image("cortex.constraints", constraint) else {
            panic!("a constraint's image reads back");
        };
        assert_eq!((c.to_object, c.to_namespace, c.to_name), (Some(id), None, None));
        let column = json!({"id": id, "design": id, "constraint": id, "position": 1, "column": id, "to_column": id});
        let Some(Ok(DesignRow::ConstraintColumn(k))) = DesignRow::from_image("cortex.constraint_columns", column)
        else {
            panic!("a key's column's image reads back");
        };
        assert_eq!((k.to_column, k.to_column_name), (Some(id), None));
        let dependency = json!({"id": id, "design": id, "object": id, "uses": id, "as": "reads", "position": 1});
        let Some(Ok(DesignRow::Dependency(d))) = DesignRow::from_image("cortex.dependencies", dependency) else {
            panic!("a dependency's image reads back");
        };
        assert_eq!(
            (d.uses, d.uses_namespace, d.uses_name, d.uses_kind),
            (Some(id), None, None, None)
        );
    }
}
