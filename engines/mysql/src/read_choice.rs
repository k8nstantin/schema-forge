//! A read's choice applied to what the server holds (decision read-scope; task SF-88, step 3): the catalog read whole
//! (the inventory), then only the chosen objects' rows kept, so only they are asked `SHOW CREATE` and only they are
//! stored; and the names of everything the server holds, so a reference to an object left out is kept by its name
//! (step 1's columns) and one to an object the server does not hold is treated as today.
//!
//! A trigger is its table's: it is read when its table is, never alone. A grant is its grantee's: it is read with the
//! account or role it is granted to. The databases read are those of the chosen objects, and a whole database chosen
//! (its namespace with the pattern `%`), even an empty one.

use std::collections::HashSet;

use schema_forge_engine::ReadScope;

use crate::catalog_rows::Catalog;
use crate::store_rows_builder::{Kind, parse_grantee};

/// A kind's id in `cortex.object_kinds`: `mysql/<kind>`.
pub(crate) fn kind_id(kind: Kind) -> String {
    format!("mysql/{}", kind.id())
}

/// Whether an account of the catalog is a role, before `SHOW CREATE USER` is asked: only from 8.0, where roles are.
pub(crate) fn is_role(major: u32, role_like: bool) -> bool {
    major >= 8 && role_like
}

/// The names of everything the server holds that a reference may name.
#[derive(Clone, Debug, Default)]
pub(crate) struct Held {
    /// (database, name) of each table.
    pub tables: HashSet<(String, String)>,
    /// (database, name) of each view.
    pub views: HashSet<(String, String)>,
    /// (database, name) of each library.
    pub libraries: HashSet<(String, String)>,
    /// (user, host) of each account and role.
    pub accounts: HashSet<(String, String)>,
    /// The name of each compression dictionary.
    pub compression_dictionaries: HashSet<String>,
}

impl Held {
    /// Everything a catalog holds.
    pub(crate) fn of(catalog: &Catalog) -> Held {
        Held {
            tables: catalog
                .tables
                .iter()
                .map(|t| (t.table_schema.clone(), t.table_name.clone()))
                .collect(),
            views: catalog
                .views
                .iter()
                .map(|v| (v.table_schema.clone(), v.table_name.clone()))
                .collect(),
            libraries: catalog
                .libraries
                .iter()
                .map(|l| (l.library_schema.clone(), l.library_name.clone()))
                .collect(),
            accounts: catalog
                .accounts
                .iter()
                .map(|a| (a.user.clone(), a.host.clone()))
                .collect(),
            compression_dictionaries: catalog
                .compression_dictionaries
                .iter()
                .map(|d| d.name.clone())
                .collect(),
        }
    }

    pub(crate) fn table(&self, database: &str, name: &str) -> bool {
        self.tables.contains(&(database.to_string(), name.to_string()))
    }

    pub(crate) fn view(&self, database: &str, name: &str) -> bool {
        self.views.contains(&(database.to_string(), name.to_string()))
    }

    pub(crate) fn library(&self, database: &str, name: &str) -> bool {
        self.libraries.contains(&(database.to_string(), name.to_string()))
    }

    pub(crate) fn account(&self, user: &str, host: &str) -> bool {
        self.accounts.contains(&(user.to_string(), host.to_string()))
    }
}

/// The catalog of the chosen objects alone, and the names of everything the server holds. A scope of everything keeps
/// the catalog as it is.
pub(crate) fn choose(mut catalog: Catalog, scope: &ReadScope, major: u32) -> (Catalog, Held) {
    let held = Held::of(&catalog);
    if scope.everything {
        return (catalog, held);
    }
    let pair = |a: &str, b: &str| (a.to_string(), b.to_string());
    let db = |kind: Kind, database: &str, name: &str| scope.chooses(&kind_id(kind), Some(database), name);
    let server = |kind: Kind, name: &str| scope.chooses(&kind_id(kind), None, name);

    catalog
        .tables
        .retain(|t| db(Kind::Table, &t.table_schema, &t.table_name));
    catalog.views.retain(|v| db(Kind::View, &v.table_schema, &v.table_name));
    let tables: HashSet<(String, String)> = catalog
        .tables
        .iter()
        .map(|t| pair(&t.table_schema, &t.table_name))
        .collect();
    let views: HashSet<(String, String)> = catalog
        .views
        .iter()
        .map(|v| pair(&v.table_schema, &v.table_name))
        .collect();
    catalog.routines.retain(|r| {
        let kind = if r.routine_type == "PROCEDURE" {
            Kind::Procedure
        } else {
            Kind::Function
        };
        db(kind, &r.routine_schema, &r.routine_name)
    });
    let routines: HashSet<(String, String, String)> = catalog
        .routines
        .iter()
        .map(|r| (r.routine_schema.clone(), r.routine_type.clone(), r.routine_name.clone()))
        .collect();
    // a trigger goes with its table, and only with it
    catalog
        .triggers
        .retain(|t| tables.contains(&pair(&t.trigger_schema, &t.event_object_table)));
    catalog
        .events
        .retain(|e| db(Kind::Event, &e.event_schema, &e.event_name));
    catalog
        .libraries
        .retain(|l| db(Kind::Library, &l.library_schema, &l.library_name));
    catalog.accounts.retain(|a| {
        let kind = if is_role(major, a.role_like) {
            Kind::Role
        } else {
            Kind::Account
        };
        server(kind, &format!("{}@{}", a.user, a.host))
    });
    let accounts: HashSet<(String, String)> = catalog.accounts.iter().map(|a| pair(&a.user, &a.host)).collect();
    catalog.servers.retain(|s| server(Kind::Server, &s.server_name));
    catalog
        .loadable_functions
        .retain(|f| server(Kind::LoadableFunction, &f.name));
    catalog.components.retain(|c| server(Kind::Component, &c.component_urn));
    catalog
        .resource_groups
        .retain(|g| server(Kind::ResourceGroup, &g.resource_group_name));
    catalog
        .spatial_reference_systems
        .retain(|s| server(Kind::SpatialReferenceSystem, &s.srs_name));
    catalog.tablespaces.retain(|t| server(Kind::Tablespace, &t.name));
    catalog
        .compression_dictionaries
        .retain(|d| server(Kind::CompressionDictionary, &d.name));

    // what belongs to an object read
    let relation = |database: &str, name: &str| {
        let key = pair(database, name);
        tables.contains(&key) || views.contains(&key)
    };
    catalog.columns.retain(|c| relation(&c.table_schema, &c.table_name));
    catalog
        .statistics
        .retain(|s| tables.contains(&pair(&s.table_schema, &s.table_name)));
    catalog
        .foreign_key_columns
        .retain(|f| tables.contains(&pair(&f.table_schema, &f.table_name)));
    catalog
        .check_constraints
        .retain(|c| tables.contains(&pair(&c.table_schema, &c.table_name)));
    catalog
        .partitions
        .retain(|p| tables.contains(&pair(&p.table_schema, &p.table_name)));
    catalog
        .view_table_usage
        .retain(|u| views.contains(&pair(&u.view_schema, &u.view_name)));
    catalog.parameters.retain(|p| {
        routines.contains(&(
            p.specific_schema.clone(),
            p.routine_type.clone(),
            p.specific_name.clone(),
        ))
    });
    catalog
        .routine_libraries
        .retain(|l| routines.contains(&(l.routine_schema.clone(), l.routine_type.clone(), l.routine_name.clone())));

    // a grant is its grantee's
    let grantee = |text: &str| parse_grantee(text).is_some_and(|w| accounts.contains(&(w.user, w.host)));
    catalog.user_privileges.retain(|p| grantee(&p.grantee));
    catalog.schema_privileges.retain(|p| grantee(&p.grantee));
    catalog.table_privileges.retain(|p| grantee(&p.grantee));
    catalog.column_privileges.retain(|p| grantee(&p.grantee));
    catalog
        .proc_privs
        .retain(|p| accounts.contains(&pair(&p.user, &p.host)));
    catalog
        .proxy_privs
        .retain(|p| accounts.contains(&pair(&p.user, &p.host)));
    catalog
        .role_edges
        .retain(|e| accounts.contains(&pair(&e.to_user, &e.to_host)));
    catalog
        .default_roles
        .retain(|d| accounts.contains(&pair(&d.user, &d.host)));

    // the databases read: those of the objects read, and those chosen whole
    let mut databases: HashSet<String> = scope.whole_namespaces().into_iter().map(str::to_string).collect();
    databases.extend(tables.iter().map(|(d, _)| d.clone()));
    databases.extend(views.iter().map(|(d, _)| d.clone()));
    databases.extend(routines.iter().map(|(d, _, _)| d.clone()));
    databases.extend(catalog.events.iter().map(|e| e.event_schema.clone()));
    databases.extend(catalog.libraries.iter().map(|l| l.library_schema.clone()));
    catalog.schemata.retain(|s| databases.contains(&s.schema_name));
    catalog
        .schemata_extensions
        .retain(|s| databases.contains(&s.schema_name));
    (catalog, held)
}
