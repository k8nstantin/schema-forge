//! From the store's rows to a design: as the plugin's account, one query per table of the design's rows, read as typed
//! rows, and assembled into maps by id: a namespace's objects in order, an object's columns, indexes and constraints, an
//! index's parts, a table's partitions, and each object's details in the plugin's table that extends it. No string key is
//! built: every map is keyed by an id.

use std::collections::HashMap;

use schema_forge_engine::EngineError;
use schema_forge_store::{Account, Store};
use uuid::Uuid;

use crate::rows::Loaded;

/// A design as the writer reads it.
#[derive(Debug)]
pub(crate) struct Design {
    /// Every row of every table.
    pub rows: Loaded,
    /// Lookups by id into those rows.
    pub maps: Maps,
}

/// Where a row is in its vector, by id.
type ById = HashMap<Uuid, usize>;

/// Where each of a parent's rows are in their vector, in order.
type Children = HashMap<Uuid, Vec<usize>>;

/// The lookups of a design, each an index into a vector of `Design::rows`.
#[derive(Debug, Default)]
pub(crate) struct Maps {
    /// The server's own namespace, when the design has one.
    pub server: Option<usize>,
    /// The databases (the namespaces under the server), in order.
    pub databases: Vec<usize>,
    /// A namespace's objects, in order.
    pub objects_in: Children,
    /// An object, by id.
    pub object: ById,
    /// An object's columns, in order, and a column by id.
    pub columns_of: Children,
    pub column: ById,
    /// An object's indexes, in order; an index's parts, in order.
    pub indexes_of: Children,
    pub parts_of: Children,
    /// An object's constraints, in order; a constraint's columns, in order.
    pub constraints_of: Children,
    pub constraint_columns_of: Children,
    /// What an object uses, in order.
    pub dependencies_of: Children,
    /// A routine's parameters, in order.
    pub parameters_of: Children,
    /// A partitioning's partitions, in order, and a partition's subpartitions, in order.
    pub partitions_of: Children,
    pub subpartitions_of: Children,
    /// What an account or role is granted, and the roles it is granted.
    pub privileges_of: Children,
    pub role_grants_of: Children,
    /// The plugin's detail rows, by the id of the cortex row each extends.
    pub mysql_instance: ById,
    pub mysql_database: ById,
    pub mysql_table: ById,
    pub mysql_column: ById,
    pub mysql_index: ById,
    pub mysql_index_part: ById,
    pub mysql_partitioning: ById,
    pub mysql_view: ById,
    pub mysql_routine: ById,
    pub mysql_trigger: ById,
    pub mysql_event: ById,
    pub mysql_library: ById,
    pub mysql_account: ById,
    pub mysql_server: ById,
    pub mysql_loadable_function: ById,
    pub mysql_component: ById,
    pub mysql_resource_group: ById,
    pub mysql_spatial_reference_system: ById,
    pub mysql_tablespace: ById,
    pub mysql_compression_dictionary: ById,
}

fn by_id<T>(items: &[T], id: impl Fn(&T) -> Uuid) -> ById {
    items.iter().enumerate().map(|(i, item)| (id(item), i)).collect()
}

/// The rows of a parent, in the order the vector gives them (the store reads them in id order, which is the order they
/// were made in).
fn children<T>(items: &[T], parent: impl Fn(&T) -> Uuid) -> Children {
    let mut out: Children = HashMap::new();
    for (i, item) in items.iter().enumerate() {
        out.entry(parent(item)).or_default().push(i);
    }
    out
}

/// The same, ordered by a place; rows with the same place keep the order they were read in.
fn ordered<T>(items: &[T], parent: impl Fn(&T) -> Uuid, place: impl Fn(&T) -> f64) -> Children {
    let mut out = children(items, parent);
    for list in out.values_mut() {
        list.sort_by(|&a, &b| place(&items[a]).total_cmp(&place(&items[b])));
    }
    out
}

impl Maps {
    /// The lookups of a design's rows.
    pub(crate) fn of(rows: &Loaded) -> Maps {
        let server = rows.namespaces.iter().position(|n| n.parent.is_none());
        let mut databases: Vec<usize> = rows
            .namespaces
            .iter()
            .enumerate()
            .filter(|(_, n)| n.parent.is_some() && n.parent == server.map(|s| rows.namespaces[s].id))
            .map(|(i, _)| i)
            .collect();
        databases.sort_by(|&a, &b| rows.namespaces[a].position.total_cmp(&rows.namespaces[b].position));
        Maps {
            server,
            databases,
            objects_in: ordered(&rows.objects, |o| o.namespace, |o| o.position),
            object: by_id(&rows.objects, |o| o.id),
            columns_of: ordered(&rows.columns, |c| c.object, |c| f64::from(c.position)),
            column: by_id(&rows.columns, |c| c.id),
            indexes_of: ordered(&rows.indexes, |i| i.object, |i| f64::from(i.position)),
            parts_of: ordered(&rows.index_parts, |p| p.index, |p| f64::from(p.position)),
            constraints_of: ordered(&rows.constraints, |c| c.object, |c| f64::from(c.position)),
            constraint_columns_of: ordered(&rows.constraint_columns, |c| c.constraint, |c| f64::from(c.position)),
            dependencies_of: ordered(&rows.dependencies, |d| d.object, |d| f64::from(d.position)),
            parameters_of: ordered(&rows.mysql_routine_parameters, |p| p.routine, |p| f64::from(p.position)),
            // filled by `with_partitions`: they index into the one vector of partitions
            partitions_of: Children::new(),
            subpartitions_of: Children::new(),
            privileges_of: children(&rows.mysql_privileges, |p| p.grantee),
            role_grants_of: children(&rows.mysql_role_grants, |g| g.grantee),
            mysql_instance: by_id(&rows.mysql_instances, |r| r.id),
            mysql_database: by_id(&rows.mysql_databases, |r| r.id),
            mysql_table: by_id(&rows.mysql_tables, |r| r.id),
            mysql_column: by_id(&rows.mysql_columns, |r| r.id),
            mysql_index: by_id(&rows.mysql_indexes, |r| r.id),
            mysql_index_part: by_id(&rows.mysql_index_parts, |r| r.id),
            mysql_partitioning: by_id(&rows.mysql_partitionings, |r| r.id),
            mysql_view: by_id(&rows.mysql_views, |r| r.id),
            mysql_routine: by_id(&rows.mysql_routines, |r| r.id),
            mysql_trigger: by_id(&rows.mysql_triggers, |r| r.id),
            mysql_event: by_id(&rows.mysql_events, |r| r.id),
            mysql_library: by_id(&rows.mysql_libraries, |r| r.id),
            mysql_account: by_id(&rows.mysql_accounts, |r| r.id),
            mysql_server: by_id(&rows.mysql_servers, |r| r.id),
            mysql_loadable_function: by_id(&rows.mysql_loadable_functions, |r| r.id),
            mysql_component: by_id(&rows.mysql_components, |r| r.id),
            mysql_resource_group: by_id(&rows.mysql_resource_groups, |r| r.id),
            mysql_spatial_reference_system: by_id(&rows.mysql_spatial_reference_systems, |r| r.id),
            mysql_tablespace: by_id(&rows.mysql_tablespaces, |r| r.id),
            mysql_compression_dictionary: by_id(&rows.mysql_compression_dictionaries, |r| r.id),
        }
        .with_partitions(rows)
    }

    /// Partitions and subpartitions index into `rows.mysql_partitions`, so they are grouped from it directly.
    fn with_partitions(mut self, rows: &Loaded) -> Maps {
        let all = &rows.mysql_partitions;
        let mut top: Children = HashMap::new();
        let mut sub: Children = HashMap::new();
        for (i, p) in all.iter().enumerate() {
            match p.parent {
                None => top.entry(p.partitioning).or_default().push(i),
                Some(parent) => sub.entry(parent).or_default().push(i),
            }
        }
        for list in top.values_mut().chain(sub.values_mut()) {
            list.sort_by_key(|&i| all[i].position);
        }
        self.partitions_of = top;
        self.subpartitions_of = sub;
        self
    }
}

/// Reads a design's rows as the plugin's account, in one consistent snapshot, and assembles them.
pub(crate) async fn load(store: &Store, account: &Account, design: Uuid) -> Result<Design, EngineError> {
    let rows = store.read(account, async |tx| Loaded::read(tx, design).await).await?;
    let maps = Maps::of(&rows);
    Ok(Design { rows, maps })
}
