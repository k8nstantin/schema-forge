//! What a server holds, for the choice of what to read (decision read-scope; task SF-88, step 3): the read's catalog
//! step (every catalog query, the system databases left out as the read leaves them), so every name the server holds is
//! known, and for each object what it needs, offered with it (the owner, 2026-11-30: "always offer it as an option").
//!
//! A need the model keeps by its name when it is left out (`keeps_by_name`): a foreign key's table; a view's tables and
//! views (`VIEW_TABLE_USAGE`, or on 5.7 the `db`.`name` pairs of `VIEWS.VIEW_DEFINITION`, which qualifies every name,
//! seen on a live 5.7); a routine's libraries (9.7); a MERGE table's tables (its UNION, which only `SHOW CREATE TABLE`
//! gives, asked of the MERGE tables alone); a compressed column's dictionary (Percona); an account's roles and the
//! account a proxy grant names. A need only a body names, which the model does not keep (`keeps_by_name` false): the
//! routines, tables and views a routine's, trigger's, event's or view's body names, read as the design's bodies are
//! ([`crate::body_links`]). A trigger's table is not a need but its owner: a trigger is chosen with its table.

use std::collections::{BTreeMap, BTreeSet, HashMap};
use std::sync::LazyLock;

use mysql_async::Pool;
use mysql_async::prelude::Queryable;
use regex::Regex;
use schema_forge_engine::{EngineError, Inventory, InventoryObject, LinkVerb, Need, NoProgress};
use schema_forge_store::{Account, Store};
use uuid::Uuid;

use crate::body_links::{Group, Names, read_body};
use crate::catalog_rows::{Catalog, CompressedColumn, Sources};
use crate::read_choice::{is_role, kind_id};
use crate::server_reader::{self, Identity, Job, Shown, Told};
use crate::show_create_parser::Name;
use crate::store_rows_builder::Kind;

/// What a server holds, and what each object needs.
pub(crate) async fn inventory(store: &Store, source: &schema_forge_engine::Source) -> Result<Inventory, EngineError> {
    let (opts, _) = server_reader::opts(store, source, source.connections.max(1)).await?;
    let pool = Pool::new(opts);
    let result = inventory_with(store, &pool).await;
    let _ = pool.disconnect().await;
    result
}

async fn inventory_with(store: &Store, pool: &Pool) -> Result<Inventory, EngineError> {
    let (identity, sources, catalog) = server_reader::read_catalog(pool, &NoProgress).await?;
    let version = identity.version.design();
    let (declared, kinds) = kinds_of(store, &version).await?;
    if !declared {
        return Err(EngineError::Source(format!(
            "the server is MySQL {} (version {version}), which engine mysql does not declare",
            identity.info.version
        )));
    }
    let unions = merge_unions(pool, &catalog).await?;
    let compressed = compressed_columns(pool, &sources).await?;
    Ok(Inventory {
        version,
        flavor: identity.flavor.clone(),
        kinds,
        namespaces: catalog.schemata.iter().map(|s| s.schema_name.clone()).collect(),
        objects: objects(&catalog, &identity, &unions, &compressed),
    })
}

/// Whether the cortex declares the version, and the kinds it has (`cortex.object_kinds`, `since` and `until` taken by
/// the versions' positions).
async fn kinds_of(store: &Store, version: &str) -> Result<(bool, Vec<String>), EngineError> {
    let version = version.to_string();
    Ok(store
        .read(&Account::Reader, async move |tx| {
            let declared: bool = tx
                .query_one(
                    "SELECT EXISTS (SELECT 1 FROM cortex.engine_versions WHERE engine = 'mysql' AND version = $1)",
                    &[&version],
                )
                .await?
                .get(0);
            let kinds = tx
                .query(
                    "SELECT k.id FROM cortex.object_kinds k \
                     JOIN cortex.engine_versions v ON v.engine = k.engine AND v.version = $1 \
                     LEFT JOIN cortex.engine_versions s ON s.engine = k.engine AND s.version = k.since \
                     LEFT JOIN cortex.engine_versions u ON u.engine = k.engine AND u.version = k.\"until\" \
                     WHERE k.engine = 'mysql' AND (s.position IS NULL OR s.position <= v.position) \
                       AND (u.position IS NULL OR v.position <= u.position) \
                     ORDER BY k.position",
                    &[&version],
                )
                .await?
                .iter()
                .map(|r| r.get::<_, String>(0))
                .collect();
            Ok((declared, kinds))
        })
        .await?)
}

/// Each MERGE table's UNION, from `SHOW CREATE TABLE` of the MERGE tables alone (ENGINE MRG_MYISAM in TABLES).
async fn merge_unions(pool: &Pool, catalog: &Catalog) -> Result<BTreeMap<Name, Vec<Name>>, EngineError> {
    let mut unions = BTreeMap::new();
    for t in catalog.tables.iter().filter(|t| {
        t.engine
            .as_deref()
            .is_some_and(|e| e.eq_ignore_ascii_case("MRG_MYISAM"))
    }) {
        let name = Name {
            database: t.table_schema.clone(),
            name: t.table_name.clone(),
        };
        let told = Told::start(&NoProgress, server_reader::INVENTORY);
        if let Shown::Table(_, show) = server_reader::show_one(pool, Job::Table(name.clone()), &told).await? {
            let members = show
                .options
                .union
                .iter()
                .map(|u| Name {
                    database: u.database.clone().unwrap_or_else(|| t.table_schema.clone()),
                    name: u.name.clone(),
                })
                .collect();
            unions.insert(name, members);
        }
    }
    Ok(unions)
}

/// The compressed columns and their dictionaries, where the server keeps them (Percona).
async fn compressed_columns(pool: &Pool, sources: &Sources) -> Result<Vec<CompressedColumn>, EngineError> {
    let Some(sql) = sources.compressed_columns() else {
        return Ok(Vec::new());
    };
    let mut conn = pool.get_conn().await.map_err(server_reader::source)?;
    conn.query(sql).await.map_err(server_reader::source)
}

/// An object of a database.
fn key(database: &str, name: &str) -> (String, String) {
    (database.to_string(), name.to_string())
}

fn need(namespace: Option<&str>, name: &str, kind: Kind, why: String, keeps_by_name: bool) -> Need {
    Need {
        namespace: namespace.map(str::to_string),
        name: name.to_string(),
        kind: kind_id(kind),
        why,
        keeps_by_name,
    }
}

/// Every object, in the order of its namespace, its kind's place and its name, with what it needs.
fn objects(
    catalog: &Catalog,
    identity: &Identity,
    unions: &BTreeMap<Name, Vec<Name>>,
    compressed: &[CompressedColumn],
) -> Vec<InventoryObject> {
    static DOTTED: LazyLock<Regex> =
        LazyLock::new(|| Regex::new(r"`((?:[^`]|``)*)`\.`((?:[^`]|``)*)`").expect("a pattern written in the source"));
    let major = identity.version.major;
    let tables: BTreeSet<(String, String)> = catalog
        .tables
        .iter()
        .map(|t| key(&t.table_schema, &t.table_name))
        .collect();
    let views: BTreeSet<(String, String)> = catalog
        .views
        .iter()
        .map(|v| key(&v.table_schema, &v.table_name))
        .collect();
    let relation_kind = |database: &str, name: &str| {
        let k = key(database, name);
        if tables.contains(&k) {
            Some(Kind::Table)
        } else if views.contains(&k) {
            Some(Kind::View)
        } else {
            None
        }
    };
    // the names a body may name, each given an id of its own for the reader, and what each id is
    let mut list: Vec<(String, Group, String, Uuid)> = Vec::new();
    let mut named: HashMap<Uuid, (String, String, Kind)> = HashMap::new();
    let mut add = |database: &str, group: Group, name: &str, kind: Kind| {
        let id = Uuid::now_v7();
        list.push((database.to_string(), group, name.to_string(), id));
        named.insert(id, (database.to_string(), name.to_string(), kind));
    };
    for t in &catalog.tables {
        add(&t.table_schema, Group::Relation, &t.table_name, Kind::Table);
    }
    for v in &catalog.views {
        add(&v.table_schema, Group::Relation, &v.table_name, Kind::View);
    }
    for r in &catalog.routines {
        if r.routine_type == "PROCEDURE" {
            add(&r.routine_schema, Group::Procedure, &r.routine_name, Kind::Procedure);
        } else {
            add(&r.routine_schema, Group::Function, &r.routine_name, Kind::Function);
        }
    }
    let borrowed: Vec<(&str, Group, &str, Uuid)> = list
        .iter()
        .map(|(d, g, n, id)| (d.as_str(), *g, n.as_str(), *id))
        .collect();
    let names = Names::from_list(&borrowed, identity.info.lower_case_table_names != 0);
    let ansi = |mode: &str| mode.split(',').any(|m| m == "ANSI_QUOTES" || m == "ANSI");
    let body_needs = |body: &str, ansi_quotes: bool, own: &str, own_name: &str| -> Vec<Need> {
        let mut out: Vec<Need> = Vec::new();
        for link in read_body(body, ansi_quotes, Uuid::nil(), own, &names) {
            let Some((database, name, kind)) = link.target.and_then(|t| named.get(&t)) else {
                continue;
            };
            if database == own && name == own_name {
                continue;
            }
            let verb = match link.verb {
                LinkVerb::Calls => "calls",
                LinkVerb::Reads => "reads",
                LinkVerb::Writes => "writes",
                LinkVerb::Creates => "makes",
                LinkVerb::Alters => "changes",
                LinkVerb::Drops => "drops",
                LinkVerb::References => "references",
                LinkVerb::Uses => "uses",
                LinkVerb::On => continue,
            };
            let why = format!("its body {verb} {database}.{name}, by name only");
            if !out
                .iter()
                .any(|n| n.name == *name && n.namespace.as_deref() == Some(database.as_str()) && n.why == why)
            {
                out.push(need(Some(database), name, *kind, why, false));
            }
        }
        out
    };

    let mut out: Vec<(String, Kind, String, InventoryObject)> = Vec::new();
    let mut push = |namespace: Option<&str>, kind: Kind, name: &str, needs: Vec<Need>| {
        out.push((
            namespace.unwrap_or("").to_string(),
            kind,
            name.to_string(),
            InventoryObject {
                namespace: namespace.map(str::to_string),
                name: name.to_string(),
                kind: kind_id(kind),
                needs,
                parent: None,
            },
        ));
    };

    // tables: their foreign keys' tables, a MERGE table's tables, their compressed columns' dictionaries
    for t in &catalog.tables {
        let mut needs: Vec<Need> = Vec::new();
        let mut seen: BTreeSet<&str> = BTreeSet::new();
        for f in catalog
            .foreign_key_columns
            .iter()
            .filter(|f| f.table_schema == t.table_schema && f.table_name == t.table_name)
        {
            let to_self = f.unique_constraint_schema == t.table_schema && f.referenced_table_name == t.table_name;
            if to_self || !seen.insert(f.constraint_name.as_str()) {
                continue;
            }
            needs.push(need(
                Some(&f.unique_constraint_schema),
                &f.referenced_table_name,
                Kind::Table,
                format!(
                    "its foreign key {} refers to {}.{}",
                    f.constraint_name, f.unique_constraint_schema, f.referenced_table_name
                ),
                true,
            ));
        }
        let name = Name {
            database: t.table_schema.clone(),
            name: t.table_name.clone(),
        };
        for member in unions.get(&name).into_iter().flatten() {
            needs.push(need(
                Some(&member.database),
                &member.name,
                Kind::Table,
                format!("its MERGE union holds {}.{}", member.database, member.name),
                true,
            ));
        }
        for c in compressed
            .iter()
            .filter(|c| c.table_schema == t.table_schema && c.table_name == t.table_name)
        {
            needs.push(need(
                None,
                &c.dict_name,
                Kind::CompressionDictionary,
                format!(
                    "its column {} is compressed with the dictionary {}",
                    c.column_name, c.dict_name
                ),
                true,
            ));
        }
        push(Some(&t.table_schema), Kind::Table, &t.table_name, needs);
    }

    // views: the tables and views they read, and what their bodies call
    for v in &catalog.views {
        let mut reads: BTreeSet<(String, String)> = BTreeSet::new();
        if catalog.has_view_table_usage {
            for u in catalog
                .view_table_usage
                .iter()
                .filter(|u| u.view_schema == v.table_schema && u.view_name == v.table_name)
            {
                reads.insert(key(&u.table_schema, &u.table_name));
            }
        } else if let Some(definition) = &v.view_definition {
            for found in DOTTED.captures_iter(definition) {
                reads.insert((found[1].replace("``", "`"), found[2].replace("``", "`")));
            }
        }
        let mut needs: Vec<Need> = Vec::new();
        for (database, name) in &reads {
            if *database == v.table_schema && *name == v.table_name {
                continue;
            }
            if let Some(kind) = relation_kind(database, name) {
                needs.push(need(
                    Some(database),
                    name,
                    kind,
                    format!("it reads {database}.{name}"),
                    true,
                ));
            }
        }
        if let Some(definition) = &v.view_definition {
            needs.extend(
                body_needs(definition, false, &v.table_schema, &v.table_name)
                    .into_iter()
                    .filter(|n| n.kind == kind_id(Kind::Function) || n.kind == kind_id(Kind::Procedure)),
            );
        }
        push(Some(&v.table_schema), Kind::View, &v.table_name, needs);
    }

    // routines: their libraries, and what their bodies name
    for r in &catalog.routines {
        let kind = if r.routine_type == "PROCEDURE" {
            Kind::Procedure
        } else {
            Kind::Function
        };
        let mut needs: Vec<Need> = Vec::new();
        for l in catalog.routine_libraries.iter().filter(|l| {
            l.routine_schema == r.routine_schema && l.routine_name == r.routine_name && l.routine_type == r.routine_type
        }) {
            needs.push(need(
                Some(&l.library_schema),
                &l.library_name,
                Kind::Library,
                format!("it uses the library {}.{}", l.library_schema, l.library_name),
                true,
            ));
        }
        if let Some(body) = &r.routine_definition {
            needs.extend(body_needs(body, ansi(&r.sql_mode), &r.routine_schema, &r.routine_name));
        }
        push(Some(&r.routine_schema), kind, &r.routine_name, needs);
    }

    // triggers: what their bodies name; a trigger's table is its owner, never a need, given as its parent below
    let mut owners: HashMap<(String, String), String> = HashMap::new();
    for t in &catalog.triggers {
        owners.insert(key(&t.trigger_schema, &t.trigger_name), t.event_object_table.clone());
        let needs = body_needs(
            &t.action_statement,
            ansi(&t.sql_mode),
            &t.trigger_schema,
            &t.event_object_table,
        );
        push(Some(&t.trigger_schema), Kind::Trigger, &t.trigger_name, needs);
    }
    for e in &catalog.events {
        let needs = body_needs(&e.event_definition, ansi(&e.sql_mode), &e.event_schema, &e.event_name);
        push(Some(&e.event_schema), Kind::Event, &e.event_name, needs);
    }
    for l in &catalog.libraries {
        push(Some(&l.library_schema), Kind::Library, &l.library_name, Vec::new());
    }

    // accounts and roles: the roles granted them, and the accounts their proxy grants name
    let role_of: HashMap<(String, String), bool> = catalog
        .accounts
        .iter()
        .map(|a| (key(&a.user, &a.host), is_role(major, a.role_like)))
        .collect();
    let account_kind = |user: &str, host: &str| {
        if role_of.get(&key(user, host)).copied().unwrap_or(false) {
            Kind::Role
        } else {
            Kind::Account
        }
    };
    for a in &catalog.accounts {
        let mut needs: Vec<Need> = Vec::new();
        for e in catalog.role_edges.iter().filter(|e| {
            e.to_user == a.user && e.to_host == a.host && role_of.contains_key(&key(&e.from_user, &e.from_host))
        }) {
            needs.push(need(
                None,
                &format!("{}@{}", e.from_user, e.from_host),
                account_kind(&e.from_user, &e.from_host),
                format!("it is granted the role {}@{}", e.from_user, e.from_host),
                true,
            ));
        }
        for p in catalog.proxy_privs.iter().filter(|p| {
            p.user == a.user && p.host == a.host && role_of.contains_key(&key(&p.proxied_user, &p.proxied_host))
        }) {
            needs.push(need(
                None,
                &format!("{}@{}", p.proxied_user, p.proxied_host),
                account_kind(&p.proxied_user, &p.proxied_host),
                format!("its proxy grant lets it act as {}@{}", p.proxied_user, p.proxied_host),
                true,
            ));
        }
        let kind = account_kind(&a.user, &a.host);
        push(None, kind, &format!("{}@{}", a.user, a.host), needs);
    }

    // the server's own objects
    for s in &catalog.servers {
        push(None, Kind::Server, &s.server_name, Vec::new());
    }
    for f in &catalog.loadable_functions {
        push(None, Kind::LoadableFunction, &f.name, Vec::new());
    }
    for c in &catalog.components {
        push(None, Kind::Component, &c.component_urn, Vec::new());
    }
    for g in &catalog.resource_groups {
        push(None, Kind::ResourceGroup, &g.resource_group_name, Vec::new());
    }
    for s in &catalog.spatial_reference_systems {
        push(None, Kind::SpatialReferenceSystem, &s.srs_name, Vec::new());
    }
    for t in &catalog.tablespaces {
        push(None, Kind::Tablespace, &t.name, Vec::new());
    }
    for d in &catalog.compression_dictionaries {
        push(None, Kind::CompressionDictionary, &d.name, Vec::new());
    }
    for (namespace, kind, name, object) in &mut out {
        if matches!(kind, Kind::Trigger) {
            object.parent = owners.remove(&key(namespace, name));
        }
    }
    out.sort_by(|a, b| {
        a.0.cmp(&b.0)
            .then(a.1.position().cmp(&b.1.position()))
            .then(a.2.cmp(&b.2))
    });
    out.into_iter().map(|(_, _, _, o)| o).collect()
}
