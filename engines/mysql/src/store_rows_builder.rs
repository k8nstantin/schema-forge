//! From the catalog to the store's rows: every column is filled as the task's mapping says, from the source it names, and
//! the columns of `unfilled` as it says; nothing else.
//!
//! Each object is given its UUIDv7 once (`Uuid::now_v7`), in a map keyed by a typed key. Every reference (a column's
//! table, an index's columns, a key's referenced table and columns, a view's uses, a routine's libraries, a privilege's
//! object, a grant's role) is resolved through that map to an id; a reference to nothing in the catalog is left out for a
//! view's uses and is an error anywhere else. The server is the namespace `server` (position 1), each database a
//! namespace under it; the server's own objects (accounts, roles, tablespaces, servers, loadable functions, components,
//! resource groups, spatial reference systems, compression dictionaries) are objects of the server's namespace.

use std::collections::{BTreeMap, HashMap};
use std::sync::LazyLock;

use regex::Regex;
use schema_forge_engine::EngineError;
use uuid::Uuid;

use crate::catalog_rows::{self, Catalog};
use crate::read_choice::{Held, kind_id};
use crate::server_reader::Identity;
use crate::show_create_parser::{
    AccountShow, ColumnShow, IndexShow, Name, PartitionOptions, RoutineKind, RoutineName, TableShow, UserName,
};
use crate::sql_quoting;
use crate::store_rows::{
    ColumnRow, ConstraintColumnRow, ConstraintRow, DependencyRow, IndexPartRow, IndexRow, MysqlAccountRow,
    MysqlColumnRow, MysqlComponentRow, MysqlCompressionDictionaryRow, MysqlDatabaseRow, MysqlEventRow,
    MysqlIndexPartRow, MysqlIndexRow, MysqlInstanceRow, MysqlLibraryRow, MysqlLoadableFunctionRow, MysqlPartitionRow,
    MysqlPartitioningRow, MysqlPrivilegeRow, MysqlResourceGroupRow, MysqlRoleGrantRow, MysqlRoutineParameterRow,
    MysqlRoutineRow, MysqlServerRow, MysqlSpatialReferenceSystemRow, MysqlTableRow, MysqlTablespaceRow,
    MysqlTriggerRow, MysqlViewRow, NamespaceRow, ObjectRow, Rows,
};

/// The engine's id in `cortex.engines`.
const ENGINE: &str = "mysql";

/// A name's place: the server, or one of its databases.
#[derive(Clone, Debug, PartialEq, Eq, Hash)]
pub(crate) enum Scope {
    /// What the server itself holds: its accounts, roles, tablespaces and the rest.
    Server,
    /// A database of the server.
    Database(String),
}

/// The 16 kinds of object engine_mysql declares (`engines/mysql/seeds/engine.sql`).
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub(crate) enum Kind {
    Table,
    View,
    Procedure,
    Function,
    Trigger,
    Event,
    Library,
    Tablespace,
    SpatialReferenceSystem,
    Account,
    Role,
    Server,
    ResourceGroup,
    Component,
    LoadableFunction,
    CompressionDictionary,
}

impl Kind {
    /// The kind's id in `cortex.object_kinds`.
    pub(crate) fn id(self) -> &'static str {
        match self {
            Kind::Table => "table",
            Kind::View => "view",
            Kind::Procedure => "procedure",
            Kind::Function => "function",
            Kind::Trigger => "trigger",
            Kind::Event => "event",
            Kind::Library => "library",
            Kind::Tablespace => "tablespace",
            Kind::SpatialReferenceSystem => "spatial_reference_system",
            Kind::Account => "account",
            Kind::Role => "role",
            Kind::Server => "server",
            Kind::ResourceGroup => "resource_group",
            Kind::Component => "component",
            Kind::LoadableFunction => "loadable_function",
            Kind::CompressionDictionary => "compression_dictionary",
        }
    }

    /// The kind's place among the kinds, as the seeds order them.
    pub(crate) fn position(self) -> i32 {
        match self {
            Kind::Table => 1,
            Kind::View => 2,
            Kind::Procedure => 3,
            Kind::Function => 4,
            Kind::Trigger => 5,
            Kind::Event => 6,
            Kind::Library => 7,
            Kind::Tablespace => 8,
            Kind::SpatialReferenceSystem => 9,
            Kind::Account => 10,
            Kind::Role => 11,
            Kind::Server => 12,
            Kind::ResourceGroup => 13,
            Kind::Component => 14,
            Kind::LoadableFunction => 15,
            Kind::CompressionDictionary => 16,
        }
    }
}

/// An object, by where it is, what it is and what it is called.
#[derive(Clone, Debug, PartialEq, Eq, Hash)]
pub(crate) struct ObjectKey {
    pub scope: Scope,
    pub kind: Kind,
    pub name: String,
}

impl ObjectKey {
    fn database(database: &str, kind: Kind, name: &str) -> ObjectKey {
        ObjectKey {
            scope: Scope::Database(database.to_string()),
            kind,
            name: name.to_string(),
        }
    }

    fn server(kind: Kind, name: &str) -> ObjectKey {
        ObjectKey {
            scope: Scope::Server,
            kind,
            name: name.to_string(),
        }
    }

    /// For a message: where it is and what it is called.
    fn describe(&self) -> String {
        match &self.scope {
            Scope::Server => format!("{} {} of the server", self.kind.id(), self.name),
            Scope::Database(d) => format!("{} {d}.{}", self.kind.id(), self.name),
        }
    }
}

/// A column of an object, by its name.
#[derive(Clone, Debug, PartialEq, Eq, Hash)]
struct ColumnKey {
    object: Uuid,
    name: String,
}

fn fail(message: impl Into<String>) -> EngineError {
    EngineError::Source(message.into())
}

fn number<T: TryFrom<i64>>(value: i64, what: &str) -> Result<T, EngineError> {
    T::try_from(value).map_err(|_| fail(format!("{what}: {value} is out of range")))
}

/// Empty text the server gives for "none" is stored as NULL.
fn none_if_empty(text: &str) -> Option<String> {
    (!text.is_empty()).then(|| text.to_string())
}

/// `root@localhost` as the statements write a definer: `root`@`localhost`.
fn definer(text: &str) -> String {
    let (user, host) = text.rsplit_once('@').unwrap_or((text, ""));
    format!("{}@{}", sql_quoting::ident(user), sql_quoting::ident(host))
}

/// A grantee as the privilege tables write it: `'user'@'host'`, a quote doubled.
pub(crate) fn parse_grantee(text: &str) -> Option<UserName> {
    fn quoted(text: &str) -> Option<(String, &str)> {
        let rest = text.strip_prefix('\'')?;
        let mut out = String::new();
        let mut chars = rest.char_indices().peekable();
        while let Some((i, c)) = chars.next() {
            if c == '\'' {
                if matches!(chars.peek(), Some(&(_, '\''))) {
                    out.push('\'');
                    chars.next();
                } else {
                    return Some((out, &rest[i + 1..]));
                }
            } else {
                out.push(c);
            }
        }
        None
    }
    let (user, rest) = quoted(text)?;
    let (host, rest) = quoted(rest.strip_prefix('@')?)?;
    rest.is_empty().then_some(UserName { user, host })
}

/// An account of the server's own, never a design's (quirk server-accounts).
fn is_system_account(user: &str) -> bool {
    user == "root" || user.starts_with("mysql.") || user.starts_with("percona.")
}

/// The table options `CREATE_OPTIONS` writes.
#[derive(Default)]
struct CreateOptions {
    row_format: Option<String>,
    avg_row_length: Option<i64>,
    min_rows: Option<i64>,
    max_rows: Option<i64>,
    pack_keys: Option<String>,
    checksum: Option<bool>,
    delay_key_write: Option<bool>,
    key_block_size: Option<i32>,
    stats_persistent: Option<String>,
    stats_auto_recalc: Option<String>,
    stats_sample_pages: Option<String>,
    compression: Option<String>,
    encryption: Option<bool>,
    autoextend_size: Option<String>,
}

fn create_options(text: &str) -> Result<CreateOptions, EngineError> {
    static PAIR: LazyLock<Regex> =
        LazyLock::new(|| Regex::new(r#"(\w+)=("[^"]*"|\S+)"#).expect("a pattern written in the source"));
    let mut options = CreateOptions::default();
    for found in PAIR.captures_iter(text) {
        let key = found[1].to_ascii_lowercase();
        let value = found[2].trim_matches('"').to_string();
        let integer = |what: &str| -> Result<i64, EngineError> {
            value
                .parse::<i64>()
                .map_err(|_| fail(format!("a table option {what} that is not a number: {value}")))
        };
        match key.as_str() {
            "row_format" => options.row_format = Some(value),
            "avg_row_length" => options.avg_row_length = Some(integer("avg_row_length")?),
            "min_rows" => options.min_rows = Some(integer("min_rows")?),
            "max_rows" => options.max_rows = Some(integer("max_rows")?),
            "pack_keys" => options.pack_keys = Some(value),
            "checksum" => options.checksum = Some(value == "1"),
            "delay_key_write" => options.delay_key_write = Some(value == "1"),
            "key_block_size" => options.key_block_size = Some(number(integer("key_block_size")?, "key_block_size")?),
            "stats_persistent" => options.stats_persistent = Some(value),
            "stats_auto_recalc" => options.stats_auto_recalc = Some(value),
            "stats_sample_pages" => options.stats_sample_pages = Some(value),
            "compression" => options.compression = Some(value),
            "encryption" => options.encryption = Some(value.eq_ignore_ascii_case("Y")),
            "autoextend_size" => options.autoextend_size = Some(value),
            _ => {}
        }
    }
    Ok(options)
}

/// A foreign key rule as the cortex names it (quirk fk-rules).
fn rule(text: &str, table: &str) -> Result<&'static str, EngineError> {
    Ok(match text {
        "CASCADE" => "cascade",
        "SET NULL" => "set_null",
        "SET DEFAULT" => "set_default",
        "RESTRICT" => "restrict",
        "NO ACTION" => "no_action",
        other => return Err(fail(format!("table {table}: a foreign key rule not known: {other}"))),
    })
}

/// What a reference from an object read names.
#[derive(Clone, Debug, PartialEq, Eq)]
enum Target {
    /// An object read, by its id.
    Id(Uuid),
    /// An object the server holds and the read left out, by its namespace, name and kind (`mysql/table`).
    Named {
        namespace: String,
        name: String,
        kind: String,
    },
}

/// What a role or proxy grant names.
enum AccountRef {
    /// An account or role read.
    Id(Uuid),
    /// One the server holds and the read left out, by its user and host.
    Named(String, String),
    /// One of the server's own, never a design's.
    System,
}

/// The rows of an import, built from the catalog of the objects read; `held` names everything the server holds, so a
/// reference to an object left out is kept by its name (task SF-88, step 1's columns). Read whole, every reference
/// resolves to an id.
pub(crate) fn build(catalog: &Catalog, held: &Held, identity: &Identity, design: Uuid) -> Result<Rows, EngineError> {
    let mut b = Builder {
        design,
        rows: Rows::default(),
        server: Uuid::now_v7(),
        namespaces: HashMap::new(),
        objects: HashMap::new(),
        columns: HashMap::new(),
        accounts: HashMap::new(),
        held: held.clone(),
    };
    b.namespaces(catalog, identity)?;
    b.plan_objects(catalog, identity)?;
    b.tables(catalog)?;
    b.views(catalog)?;
    b.routines(catalog)?;
    b.triggers(catalog)?;
    b.events(catalog)?;
    b.libraries(catalog)?;
    b.accounts(catalog)?;
    b.role_grants(catalog)?;
    b.privileges(catalog)?;
    b.server_objects(catalog)?;
    b.dependencies(catalog)?;
    Ok(b.rows)
}

struct Builder {
    design: Uuid,
    rows: Rows,
    /// The server's own namespace.
    server: Uuid,
    /// A database's namespace, by name.
    namespaces: HashMap<String, Uuid>,
    /// Every object's id, by its key.
    objects: HashMap<ObjectKey, Uuid>,
    /// Every column's id, by its object and name.
    columns: HashMap<ColumnKey, Uuid>,
    /// Every account and role's object id, by its name.
    accounts: HashMap<UserName, Uuid>,
    /// Everything the server holds, read or not.
    held: Held,
}

/// An object to make: where it goes and what is said of it.
struct Planned {
    key: ObjectKey,
    comment: Option<String>,
    parent: Option<ObjectKey>,
}

impl Builder {
    fn object(&self, key: &ObjectKey) -> Result<Uuid, EngineError> {
        self.objects
            .get(key)
            .copied()
            .ok_or_else(|| fail(format!("the catalog has no {}", key.describe())))
    }

    /// A table or a view of a database, when the catalog has one.
    fn table_or_view(&self, database: &str, name: &str) -> Option<Uuid> {
        [Kind::Table, Kind::View]
            .into_iter()
            .find_map(|kind| self.objects.get(&ObjectKey::database(database, kind, name)).copied())
    }

    /// A table or a view: read, by its id; held and left out, by its name; held by nobody, none.
    fn relation_target(&self, database: &str, name: &str) -> Option<Target> {
        if let Some(id) = self.table_or_view(database, name) {
            return Some(Target::Id(id));
        }
        let kind = if self.held.table(database, name) {
            Kind::Table
        } else if self.held.view(database, name) {
            Kind::View
        } else {
            return None;
        };
        Some(Target::Named {
            namespace: database.to_string(),
            name: name.to_string(),
            kind: kind_id(kind),
        })
    }

    /// An object of a kind the server must hold: read, by its id; held and left out, by its name; else an error naming
    /// it, as when the catalog lacks it.
    fn target(&self, key: &ObjectKey, held: bool) -> Result<Target, EngineError> {
        if let Some(id) = self.objects.get(key) {
            return Ok(Target::Id(*id));
        }
        match (&key.scope, held) {
            (Scope::Database(database), true) => Ok(Target::Named {
                namespace: database.clone(),
                name: key.name.clone(),
                kind: kind_id(key.kind),
            }),
            _ => Err(fail(format!("the catalog has no {}", key.describe()))),
        }
    }

    /// An account or role a grant names: read, by its id; held and left out, by its user and host; the server's own,
    /// none; else an error.
    fn account_ref(&self, user: &str, host: &str, what: &str) -> Result<AccountRef, EngineError> {
        if let Some(id) = self.accounts.get(&UserName {
            user: user.to_string(),
            host: host.to_string(),
        }) {
            return Ok(AccountRef::Id(*id));
        }
        if is_system_account(user) {
            return Ok(AccountRef::System);
        }
        if self.held.account(user, host) {
            return Ok(AccountRef::Named(user.to_string(), host.to_string()));
        }
        Err(fail(format!("{what}: the catalog has no account {user}@{host}")))
    }

    fn column(&self, object: Uuid, name: &str, what: &str) -> Result<Uuid, EngineError> {
        self.columns
            .get(&ColumnKey {
                object,
                name: name.to_string(),
            })
            .copied()
            .ok_or_else(|| fail(format!("{what}: the catalog has no column {name}")))
    }

    // --- namespaces -----------------------------------------------------------------------------------------------

    fn namespaces(&mut self, catalog: &Catalog, identity: &Identity) -> Result<(), EngineError> {
        let design = self.design;
        self.rows.namespaces.push(NamespaceRow {
            id: self.server,
            design,
            parent: None,
            name: "server".into(),
            position: 1.0,
        });
        let info = &identity.info;
        self.rows.mysql_instances.push(MysqlInstanceRow {
            id: self.server,
            design,
            version: info.version.clone(),
            character_set: info.character_set_server.clone(),
            collation: info.collation_server.clone(),
            lower_case_table_names: number(info.lower_case_table_names, "lower_case_table_names")?,
            sql_mode: info.sql_mode.clone(),
        });
        let mut databases: Vec<&catalog_rows::Schemata> = catalog.schemata.iter().collect();
        databases.sort_by(|a, b| a.schema_name.cmp(&b.schema_name));
        for (n, d) in databases.into_iter().enumerate() {
            let id = Uuid::now_v7();
            self.namespaces.insert(d.schema_name.clone(), id);
            self.rows.namespaces.push(NamespaceRow {
                id,
                design,
                parent: Some(self.server),
                name: d.schema_name.clone(),
                position: f64::from(number::<i32>(
                    i64::try_from(n + 1).unwrap_or(i64::MAX),
                    "a database's position",
                )?),
            });
            let read_only = catalog
                .schemata_extensions
                .iter()
                .find(|e| e.schema_name == d.schema_name)
                .map(|e| e.options.as_deref().is_some_and(|o| o.contains("READ ONLY=1")));
            self.rows.mysql_databases.push(MysqlDatabaseRow {
                id,
                design,
                character_set: d.default_character_set_name.clone(),
                collation: d.default_collation_name.clone(),
                encryption: d.default_encryption.as_deref().map(|e| e == "YES"),
                read_only,
            });
        }
        Ok(())
    }

    // --- objects --------------------------------------------------------------------------------------------------

    /// Gives every object its id, once, and its place: in the order of its kind's position in the seeds, then its name.
    fn plan_objects(&mut self, catalog: &Catalog, identity: &Identity) -> Result<(), EngineError> {
        let mut planned: Vec<Planned> = Vec::new();
        for t in &catalog.tables {
            planned.push(Planned {
                key: ObjectKey::database(&t.table_schema, Kind::Table, &t.table_name),
                comment: none_if_empty(&t.table_comment),
                parent: None,
            });
        }
        for v in &catalog.views {
            planned.push(Planned {
                key: ObjectKey::database(&v.table_schema, Kind::View, &v.table_name),
                comment: None,
                parent: None,
            });
        }
        for r in &catalog.routines {
            let kind = match RoutineKind::parse(&r.routine_type) {
                Some(RoutineKind::Procedure) => Kind::Procedure,
                Some(RoutineKind::Function) => Kind::Function,
                None => return Err(fail(format!("a routine of a kind not known: {}", r.routine_type))),
            };
            planned.push(Planned {
                key: ObjectKey::database(&r.routine_schema, kind, &r.routine_name),
                comment: none_if_empty(&r.routine_comment),
                parent: None,
            });
        }
        for t in &catalog.triggers {
            planned.push(Planned {
                key: ObjectKey::database(&t.trigger_schema, Kind::Trigger, &t.trigger_name),
                comment: None,
                parent: Some(ObjectKey::database(
                    &t.trigger_schema,
                    Kind::Table,
                    &t.event_object_table,
                )),
            });
        }
        for e in &catalog.events {
            planned.push(Planned {
                key: ObjectKey::database(&e.event_schema, Kind::Event, &e.event_name),
                comment: none_if_empty(&e.event_comment),
                parent: None,
            });
        }
        for l in &catalog.libraries {
            planned.push(Planned {
                key: ObjectKey::database(&l.library_schema, Kind::Library, &l.library_name),
                comment: l.library_comment.as_deref().and_then(none_if_empty),
                parent: None,
            });
        }
        for a in &catalog.accounts {
            let show = catalog.shows.accounts.get(&UserName {
                user: a.user.clone(),
                host: a.host.clone(),
            });
            let role = identity.version.major >= 8 && show.is_some_and(AccountShow::is_role);
            planned.push(Planned {
                key: ObjectKey::server(
                    if role { Kind::Role } else { Kind::Account },
                    &format!("{}@{}", a.user, a.host),
                ),
                comment: None,
                parent: None,
            });
        }
        for s in &catalog.servers {
            planned.push(Planned {
                key: ObjectKey::server(Kind::Server, &s.server_name),
                comment: None,
                parent: None,
            });
        }
        for f in &catalog.loadable_functions {
            planned.push(Planned {
                key: ObjectKey::server(Kind::LoadableFunction, &f.name),
                comment: None,
                parent: None,
            });
        }
        for c in &catalog.components {
            planned.push(Planned {
                key: ObjectKey::server(Kind::Component, &c.component_urn),
                comment: None,
                parent: None,
            });
        }
        for g in &catalog.resource_groups {
            planned.push(Planned {
                key: ObjectKey::server(Kind::ResourceGroup, &g.resource_group_name),
                comment: None,
                parent: None,
            });
        }
        for s in &catalog.spatial_reference_systems {
            planned.push(Planned {
                key: ObjectKey::server(Kind::SpatialReferenceSystem, &s.srs_name),
                comment: None,
                parent: None,
            });
        }
        for t in &catalog.tablespaces {
            planned.push(Planned {
                key: ObjectKey::server(Kind::Tablespace, &t.name),
                comment: None,
                parent: None,
            });
        }
        for d in &catalog.compression_dictionaries {
            planned.push(Planned {
                key: ObjectKey::server(Kind::CompressionDictionary, &d.name),
                comment: None,
                parent: None,
            });
        }
        // a place for each, within its namespace: its kind's place in the seeds, then its name
        let scope_name = |scope: &Scope| match scope {
            Scope::Server => String::new(),
            Scope::Database(d) => d.clone(),
        };
        planned.sort_by(|a, b| {
            scope_name(&a.key.scope)
                .cmp(&scope_name(&b.key.scope))
                .then(a.key.kind.position().cmp(&b.key.kind.position()))
                .then(a.key.name.cmp(&b.key.name))
        });
        let mut next: HashMap<Scope, i32> = HashMap::new();
        let mut ids: Vec<(Uuid, i32)> = Vec::with_capacity(planned.len());
        for p in &planned {
            let id = Uuid::now_v7();
            if self.objects.insert(p.key.clone(), id).is_some() {
                return Err(fail(format!("the catalog names {} twice", p.key.describe())));
            }
            let place = next.entry(p.key.scope.clone()).or_insert(0);
            *place += 1;
            ids.push((id, *place));
        }
        for (p, (id, position)) in planned.iter().zip(ids) {
            let namespace = match &p.key.scope {
                Scope::Server => self.server,
                Scope::Database(d) => *self.namespaces.get(d).ok_or_else(|| {
                    fail(format!(
                        "the catalog has no database {d}, which holds {}",
                        p.key.describe()
                    ))
                })?,
            };
            let parent = p.parent.as_ref().map(|k| self.object(k)).transpose()?;
            self.rows.objects.push(ObjectRow {
                id,
                design: self.design,
                engine: ENGINE.into(),
                namespace,
                kind: p.key.kind.id().into(),
                name: p.key.name.clone(),
                parent,
                position: f64::from(position),
                comment: p.comment.clone(),
            });
        }
        Ok(())
    }

    // --- tables, their columns, keys and partitions -----------------------------------------------------------------

    fn tables(&mut self, catalog: &Catalog) -> Result<(), EngineError> {
        // the columns of every table and view, by object
        let mut by_object: BTreeMap<Name, Vec<&catalog_rows::Column>> = BTreeMap::new();
        for c in &catalog.columns {
            by_object
                .entry(Name {
                    database: c.table_schema.clone(),
                    name: c.table_name.clone(),
                })
                .or_default()
                .push(c);
        }
        let mut statistics: BTreeMap<Name, Vec<&catalog_rows::Statistic>> = BTreeMap::new();
        for s in &catalog.statistics {
            statistics
                .entry(Name {
                    database: s.table_schema.clone(),
                    name: s.table_name.clone(),
                })
                .or_default()
                .push(s);
        }
        let mut foreign_keys: BTreeMap<Name, Vec<&catalog_rows::ForeignKeyColumn>> = BTreeMap::new();
        for f in &catalog.foreign_key_columns {
            foreign_keys
                .entry(Name {
                    database: f.table_schema.clone(),
                    name: f.table_name.clone(),
                })
                .or_default()
                .push(f);
        }
        let mut partitions: BTreeMap<Name, Vec<&catalog_rows::Partition>> = BTreeMap::new();
        for p in &catalog.partitions {
            partitions
                .entry(Name {
                    database: p.table_schema.clone(),
                    name: p.table_name.clone(),
                })
                .or_default()
                .push(p);
        }
        // every column of a table or a view needs its object: made before any key refers to a column of another table
        for (name, columns) in &by_object {
            let table = catalog
                .tables
                .iter()
                .find(|t| t.table_schema == name.database && t.table_name == name.name);
            let object = self.table_or_view(&name.database, &name.name).ok_or_else(|| {
                fail(format!(
                    "the catalog has columns of {}.{}, which it does not list",
                    name.database, name.name
                ))
            })?;
            let show = catalog.shows.tables.get(name);
            self.make_columns(object, name, columns, table, show)?;
        }
        for t in &catalog.tables {
            let name = Name {
                database: t.table_schema.clone(),
                name: t.table_name.clone(),
            };
            let id = self.object(&ObjectKey::database(&t.table_schema, Kind::Table, &t.table_name))?;
            let show = catalog
                .shows
                .tables
                .get(&name)
                .ok_or_else(|| fail(format!("no SHOW CREATE TABLE of {}.{}", name.database, name.name)))?;
            self.make_table(id, &name, t, show)?;
            let no_statistics = Vec::new();
            let no_foreign_keys = Vec::new();
            self.make_keys(
                id,
                &name,
                show,
                statistics.get(&name).unwrap_or(&no_statistics),
                foreign_keys.get(&name).unwrap_or(&no_foreign_keys),
                catalog,
            )?;
            if let Some(rows) = partitions.get(&name) {
                self.make_partitions(id, &name, rows, show)?;
            }
        }
        Ok(())
    }

    fn make_columns(
        &mut self,
        object: Uuid,
        name: &Name,
        columns: &[&catalog_rows::Column],
        table: Option<&catalog_rows::Table>,
        show: Option<&TableShow>,
    ) -> Result<(), EngineError> {
        static ON_UPDATE: LazyLock<Regex> = LazyLock::new(|| {
            Regex::new(r"(?i)on update (current_timestamp(?:\(\d*\))?)").expect("a pattern written in the source")
        });
        static NOW_DEFAULT: LazyLock<Regex> = LazyLock::new(|| {
            Regex::new(r"(?i)^(current_timestamp|now)(\(\d*\))?$").expect("a pattern written in the source")
        });
        let mut ordered: Vec<&&catalog_rows::Column> = columns.iter().collect();
        ordered.sort_by_key(|c| c.ordinal_position);
        for c in ordered {
            let what = format!("column {}.{}.{}", name.database, name.name, c.column_name);
            let shown: Option<&ColumnShow> = show.and_then(|s| s.columns.iter().find(|x| x.name == c.column_name));
            let extra = c.extra.to_ascii_lowercase();
            let generated = extra.contains("virtual generated") || extra.contains("stored generated");
            let (generated_expression, generated_stored) = if generated {
                let expression = shown.and_then(|s| s.generated_expression.clone()).ok_or_else(|| {
                    fail(format!(
                        "{what}: a generated column whose expression SHOW CREATE TABLE does not give"
                    ))
                })?;
                (Some(expression), Some(extra.contains("stored generated")))
            } else {
                (None, None)
            };
            let expression_default = shown.and_then(|s| s.default_expression.clone());
            let default_value = if generated {
                None
            } else {
                expression_default.clone().or_else(|| c.column_default.clone())
            };
            let default_is_expression = !generated
                && (extra.contains("default_generated")
                    || expression_default.is_some()
                    || c.column_default.as_deref().is_some_and(|d| NOW_DEFAULT.is_match(d)));
            // a collation stored only where it is not the table's (a view's column: where it has one)
            let collation = match table {
                Some(t) => c
                    .collation_name
                    .clone()
                    .filter(|n| t.table_collation.as_deref() != Some(n.as_str())),
                None => c.collation_name.clone(),
            };
            let character_set = collation.as_ref().and(c.character_set_name.clone());
            let id = Uuid::now_v7();
            self.columns.insert(
                ColumnKey {
                    object,
                    name: c.column_name.clone(),
                },
                id,
            );
            // the dictionary read, by its id; held and left out, by its name
            let (dictionary, dictionary_name) = match shown.and_then(|s| s.compression_dictionary.as_ref()) {
                Some(d) => match self.objects.get(&ObjectKey::server(Kind::CompressionDictionary, d)) {
                    Some(id) => (Some(*id), None),
                    None if self.held.compression_dictionaries.contains(d) => (None, Some(d.clone())),
                    None => {
                        return Err(fail(format!("{what}: the catalog has no compression dictionary {d}")));
                    }
                },
                None => (None, None),
            };
            self.rows.columns.push(ColumnRow {
                id,
                design: self.design,
                object,
                position: number(c.ordinal_position, &what)?,
                name: c.column_name.clone(),
                r#type: c.column_type.clone(),
                nullable: c.is_nullable,
                default_value,
                generated_expression,
                generated_stored,
                collation,
                comment: none_if_empty(&c.column_comment),
            });
            self.rows.mysql_columns.push(MysqlColumnRow {
                id,
                design: self.design,
                character_set,
                default_is_expression,
                on_update: ON_UPDATE.captures(&c.extra).map(|m| m[1].to_ascii_uppercase()),
                auto_increment: extra.contains("auto_increment"),
                invisible: extra.contains("invisible"),
                srid: c.srs_id.map(|s| number(s, &what)).transpose()?,
                column_format: shown.and_then(|s| s.column_format.clone()),
                storage: shown.and_then(|s| s.storage.clone()),
                compression_dictionary: dictionary,
                engine_attribute: shown.and_then(|s| s.engine_attribute.clone()),
                secondary_engine_attribute: shown.and_then(|s| s.secondary_engine_attribute.clone()),
                compression_dictionary_name: dictionary_name,
            });
        }
        Ok(())
    }

    fn make_table(
        &mut self,
        id: Uuid,
        name: &Name,
        t: &catalog_rows::Table,
        show: &TableShow,
    ) -> Result<(), EngineError> {
        let what = format!("table {}.{}", name.database, name.name);
        let options = create_options(t.create_options.as_deref().unwrap_or(""))?;
        let shown = &show.options;
        if let Some(connection) = &shown.connection
            && connection.contains("://")
        {
            return Err(fail(format!(
                "{what}: its CONNECTION is a connection string, which may carry a password: it is refused, not kept"
            )));
        }
        self.rows.mysql_tables.push(MysqlTableRow {
            id,
            design: self.design,
            engine: t
                .engine
                .clone()
                .ok_or_else(|| fail(format!("{what}: no storage engine")))?,
            collation: t
                .table_collation
                .clone()
                .ok_or_else(|| fail(format!("{what}: no collation")))?,
            row_format: options.row_format,
            auto_increment: shown.auto_increment,
            avg_row_length: options.avg_row_length,
            min_rows: options.min_rows,
            max_rows: options.max_rows,
            pack_keys: options.pack_keys,
            checksum: options.checksum,
            delay_key_write: options.delay_key_write,
            key_block_size: options.key_block_size,
            stats_persistent: options.stats_persistent,
            stats_auto_recalc: options.stats_auto_recalc,
            stats_sample_pages: options.stats_sample_pages,
            compression: options.compression,
            encryption: options.encryption,
            tablespace: shown.tablespace.clone(),
            storage: shown.storage.clone(),
            data_directory: shown.data_directory.clone(),
            index_directory: shown.index_directory.clone(),
            autoextend_size: options.autoextend_size,
            engine_attribute: shown.engine_attribute.clone(),
            secondary_engine: shown.secondary_engine.clone(),
            secondary_engine_attribute: shown.secondary_engine_attribute.clone(),
            insert_method: shown.insert_method.clone(),
            connection: shown.connection.clone(),
        });
        Ok(())
    }

    /// The table's indexes, in the order SHOW CREATE TABLE lists them, then its constraints: primary and unique keys in
    /// index order, foreign keys and checks in their order in SHOW CREATE TABLE.
    fn make_keys(
        &mut self,
        table: Uuid,
        name: &Name,
        show: &TableShow,
        statistics: &[&catalog_rows::Statistic],
        foreign_keys: &[&catalog_rows::ForeignKeyColumn],
        catalog: &Catalog,
    ) -> Result<(), EngineError> {
        let what = format!("table {}.{}", name.database, name.name);
        // each index's parts, by its name
        let mut parts: BTreeMap<&str, Vec<&catalog_rows::Statistic>> = BTreeMap::new();
        for s in statistics {
            parts.entry(s.index_name.as_str()).or_default().push(s);
        }
        for list in parts.values_mut() {
            list.sort_by_key(|s| s.seq_in_index);
        }
        let mut indexes: Vec<(i32, &IndexShow, &Vec<&catalog_rows::Statistic>)> = Vec::new();
        for (index_name, list) in &parts {
            let position = show.indexes.iter().position(|i| i.name == *index_name).ok_or_else(|| {
                fail(format!(
                    "{what}: the catalog has the index {index_name}, SHOW CREATE TABLE does not"
                ))
            })?;
            indexes.push((
                number(i64::try_from(position + 1).unwrap_or(i64::MAX), &what)?,
                &show.indexes[position],
                list,
            ));
        }
        indexes.sort_by_key(|&(position, _, _)| position);
        let mut constraint_position = 0i32;
        for (position, shown, list) in indexes {
            let first = list[0];
            let id = Uuid::now_v7();
            let kind = match first.index_type.as_str() {
                "FULLTEXT" => "fulltext",
                "SPATIAL" => "spatial",
                _ => "index",
            };
            self.rows.indexes.push(IndexRow {
                id,
                design: self.design,
                object: table,
                position,
                name: first.index_name.clone(),
                unique: first.non_unique == 0,
                method: shown.method.clone(),
                comment: none_if_empty(&first.index_comment),
            });
            self.rows.mysql_indexes.push(MysqlIndexRow {
                id,
                design: self.design,
                kind: kind.into(),
                parser: shown.parser.clone(),
                key_block_size: shown.key_block_size,
                invisible: first.is_visible.as_deref() == Some("NO"),
                engine_attribute: shown.engine_attribute.clone(),
                secondary_engine_attribute: shown.secondary_engine_attribute.clone(),
            });
            let mut columns_only = true;
            let mut part_columns: Vec<Uuid> = Vec::new();
            for (n, s) in list.iter().enumerate() {
                let part = Uuid::now_v7();
                let column = match &s.column_name {
                    Some(c) => Some(self.column(table, c, &format!("{what}, index {}", first.index_name))?),
                    None => None,
                };
                if column.is_none() {
                    columns_only = false;
                }
                part_columns.extend(column);
                self.rows.index_parts.push(IndexPartRow {
                    id: part,
                    design: self.design,
                    index: id,
                    position: number(i64::try_from(n + 1).unwrap_or(i64::MAX), &what)?,
                    column,
                    expression: if column.is_some() { None } else { s.expression.clone() },
                    descending: s.collation.as_deref() == Some("D"),
                });
                // information_schema gives a SPATIAL index's part an internal prefix of 32 the statement never writes
                // (quirk spatial-prefix)
                if let Some(prefix) = s.sub_part
                    && kind != "spatial"
                {
                    self.rows.mysql_index_parts.push(MysqlIndexPartRow {
                        id: part,
                        design: self.design,
                        prefix_length: number(prefix, &what)?,
                    });
                }
            }
            if columns_only && (first.index_name == "PRIMARY" || first.non_unique == 0) {
                constraint_position += 1;
                let constraint = Uuid::now_v7();
                self.rows.constraints.push(ConstraintRow {
                    id: constraint,
                    design: self.design,
                    object: table,
                    position: constraint_position,
                    name: Some(first.index_name.clone()),
                    kind: if first.index_name == "PRIMARY" {
                        "primary"
                    } else {
                        "unique"
                    }
                    .into(),
                    expression: None,
                    to_object: None,
                    on_delete: None,
                    on_update: None,
                    enforced: true,
                    to_namespace: None,
                    to_name: None,
                });
                for (n, column) in part_columns.into_iter().enumerate() {
                    self.rows.constraint_columns.push(ConstraintColumnRow {
                        id: Uuid::now_v7(),
                        design: self.design,
                        constraint,
                        position: number(i64::try_from(n + 1).unwrap_or(i64::MAX), &what)?,
                        column,
                        to_column: None,
                        to_column_name: None,
                    });
                }
            }
        }
        // foreign keys, in their order in SHOW CREATE TABLE
        let mut by_name: BTreeMap<&str, Vec<&catalog_rows::ForeignKeyColumn>> = BTreeMap::new();
        for f in foreign_keys {
            by_name.entry(f.constraint_name.as_str()).or_default().push(f);
        }
        for fk_name in &show.foreign_keys {
            let mut list = by_name.get(fk_name.as_str()).cloned().ok_or_else(|| {
                fail(format!(
                    "{what}: SHOW CREATE TABLE has the foreign key {fk_name}, the catalog does not"
                ))
            })?;
            list.sort_by_key(|f| f.ordinal_position);
            let first = list[0];
            // the referenced table read, by its id; held and left out, by its name, its columns by theirs
            let target = self.target(
                &ObjectKey::database(
                    &first.unique_constraint_schema,
                    Kind::Table,
                    &first.referenced_table_name,
                ),
                self.held
                    .table(&first.unique_constraint_schema, &first.referenced_table_name),
            )?;
            let (to_object, to_namespace, to_name) = match &target {
                Target::Id(id) => (Some(*id), None, None),
                Target::Named { namespace, name, .. } => (None, Some(namespace.clone()), Some(name.clone())),
            };
            constraint_position += 1;
            let constraint = Uuid::now_v7();
            self.rows.constraints.push(ConstraintRow {
                id: constraint,
                design: self.design,
                object: table,
                position: constraint_position,
                name: Some(fk_name.clone()),
                kind: "foreign".into(),
                expression: None,
                to_object,
                on_delete: Some(rule(&first.delete_rule, &what)?.into()),
                on_update: Some(rule(&first.update_rule, &what)?.into()),
                enforced: true,
                to_namespace,
                to_name,
            });
            for (n, f) in list.iter().enumerate() {
                let column = self.column(table, &f.column_name, &format!("{what}, foreign key {fk_name}"))?;
                let (to_column, to_column_name) = match to_object {
                    Some(target) => (
                        Some(self.column(
                            target,
                            &f.referenced_column_name,
                            &format!(
                                "{what}, foreign key {fk_name}, referenced table {}",
                                f.referenced_table_name
                            ),
                        )?),
                        None,
                    ),
                    None => (None, Some(f.referenced_column_name.clone())),
                };
                self.rows.constraint_columns.push(ConstraintColumnRow {
                    id: Uuid::now_v7(),
                    design: self.design,
                    constraint,
                    position: number(i64::try_from(n + 1).unwrap_or(i64::MAX), &what)?,
                    column,
                    to_column,
                    to_column_name,
                });
            }
        }
        // checks, in their order in SHOW CREATE TABLE
        for check in &show.checks {
            let enforced = catalog
                .check_constraints
                .iter()
                .find(|c| {
                    c.table_schema == name.database && c.table_name == name.name && c.constraint_name == check.name
                })
                .map(|c| c.enforced)
                .ok_or_else(|| {
                    fail(format!(
                        "{what}: SHOW CREATE TABLE has the check {}, the catalog does not",
                        check.name
                    ))
                })?;
            constraint_position += 1;
            self.rows.constraints.push(ConstraintRow {
                id: Uuid::now_v7(),
                design: self.design,
                object: table,
                position: constraint_position,
                name: Some(check.name.clone()),
                kind: "check".into(),
                expression: Some(check.expression.clone()),
                to_object: None,
                on_delete: None,
                on_update: None,
                enforced,
                to_namespace: None,
                to_name: None,
            });
        }
        Ok(())
    }

    /// A partitioned table's partitionings and, where SHOW CREATE TABLE lists them one by one, its partitions and
    /// subpartitions. Where it counts them (`PARTITIONS n`), only the count is kept.
    fn make_partitions(
        &mut self,
        table: Uuid,
        name: &Name,
        rows: &[&catalog_rows::Partition],
        show: &TableShow,
    ) -> Result<(), EngineError> {
        let what = format!("table {}.{}", name.database, name.name);
        let shown = show.partitioning.as_ref().ok_or_else(|| {
            fail(format!(
                "{what}: the catalog has partitions, SHOW CREATE TABLE has none"
            ))
        })?;
        let first = rows[0];
        let listed = !shown.partitions.is_empty();
        let sub_listed = shown.partitions.iter().any(|p| !p.subpartitions.is_empty());
        let sub_method = first.subpartition_method.clone();
        let subpartition_count = if sub_method.is_some() && !sub_listed {
            Some(shown.subpartition_count.ok_or_else(|| {
                fail(format!(
                    "{what}: subpartitioned, and SHOW CREATE TABLE neither lists nor counts the subpartitions"
                ))
            })?)
        } else {
            None
        };
        let partition_count = if listed {
            None
        } else {
            Some(shown.partition_count.ok_or_else(|| {
                fail(format!(
                    "{what}: partitioned, and SHOW CREATE TABLE neither lists nor counts the partitions"
                ))
            })?)
        };
        self.rows.mysql_partitionings.push(MysqlPartitioningRow {
            id: table,
            design: self.design,
            method: first.partition_method.clone(),
            expression: first.partition_expression.clone(),
            key_algorithm: shown.key_algorithm,
            partition_count,
            sub_method,
            sub_expression: first.subpartition_expression.clone(),
            sub_key_algorithm: shown.sub_key_algorithm,
            subpartition_count,
        });
        if !listed {
            return Ok(());
        }
        // each partition of the catalog, in order, with its subpartitions
        let mut order: Vec<&str> = Vec::new();
        for r in rows {
            if !order.contains(&r.partition_name.as_str()) {
                order.push(r.partition_name.as_str());
            }
        }
        if order.len() != shown.partitions.len() {
            return Err(fail(format!(
                "{what}: the catalog has {} partitions, SHOW CREATE TABLE lists {}",
                order.len(),
                shown.partitions.len()
            )));
        }
        for partition_name in order {
            let mine: Vec<&&catalog_rows::Partition> =
                rows.iter().filter(|r| r.partition_name == partition_name).collect();
            let head = mine[0];
            let listed_here = shown
                .partitions
                .iter()
                .find(|p| p.name == partition_name)
                .ok_or_else(|| {
                    fail(format!(
                        "{what}: the catalog has the partition {partition_name}, SHOW CREATE TABLE does not"
                    ))
                })?;
            let values = if head.partition_method.starts_with("RANGE") {
                Some(match head.partition_description.as_deref() {
                    Some("MAXVALUE") => "LESS THAN MAXVALUE".to_string(),
                    Some(d) => format!("LESS THAN ({d})"),
                    None => {
                        return Err(fail(format!(
                            "{what}: the partition {partition_name} has no description"
                        )));
                    }
                })
            } else if head.partition_method.starts_with("LIST") {
                Some(format!(
                    "IN ({})",
                    head.partition_description
                        .as_deref()
                        .ok_or_else(|| fail(format!("{what}: the partition {partition_name} has no description")))?
                ))
            } else {
                None
            };
            let id = Uuid::now_v7();
            // quirk subpartition-comments: listed, each subpartition keeps its own comment and the partition has none;
            // counted, the partition keeps it
            let comment = if listed_here.subpartitions.is_empty() {
                none_if_empty(&head.partition_comment)
            } else {
                None
            };
            self.push_partition(
                id,
                table,
                None,
                i32_of(head.partition_ordinal_position, &what)?,
                partition_name,
                values,
                &listed_here.options,
                comment,
            )?;
            for sub in &listed_here.subpartitions {
                let row = mine
                    .iter()
                    .find(|r| r.subpartition_name.as_deref() == Some(sub.name.as_str()))
                    .ok_or_else(|| {
                        fail(format!(
                            "{what}: the catalog has no subpartition {} of {partition_name}",
                            sub.name
                        ))
                    })?;
                self.push_partition(
                    Uuid::now_v7(),
                    table,
                    Some(id),
                    i32_of(row.subpartition_ordinal_position.unwrap_or(1), &what)?,
                    &sub.name,
                    None,
                    &sub.options,
                    none_if_empty(&row.partition_comment),
                )?;
            }
        }
        Ok(())
    }

    #[allow(clippy::too_many_arguments)]
    fn push_partition(
        &mut self,
        id: Uuid,
        table: Uuid,
        parent: Option<Uuid>,
        position: i32,
        name: &str,
        values: Option<String>,
        options: &PartitionOptions,
        comment: Option<String>,
    ) -> Result<(), EngineError> {
        self.rows.mysql_partitions.push(MysqlPartitionRow {
            id,
            design: self.design,
            partitioning: table,
            parent,
            position,
            name: name.to_string(),
            values,
            engine: options.engine.clone(),
            comment,
            data_directory: options.data_directory.clone(),
            index_directory: options.index_directory.clone(),
            max_rows: options.max_rows,
            min_rows: options.min_rows,
            tablespace: options.tablespace.clone(),
        });
        Ok(())
    }

    // --- views, routines, triggers, events, libraries -------------------------------------------------------------

    fn views(&mut self, catalog: &Catalog) -> Result<(), EngineError> {
        for v in &catalog.views {
            let name = Name {
                database: v.table_schema.clone(),
                name: v.table_name.clone(),
            };
            let id = self.object(&ObjectKey::database(&v.table_schema, Kind::View, &v.table_name))?;
            let show = catalog
                .shows
                .views
                .get(&name)
                .ok_or_else(|| fail(format!("no SHOW CREATE VIEW of {}.{}", name.database, name.name)))?;
            self.rows.mysql_views.push(MysqlViewRow {
                id,
                design: self.design,
                definition: show.definition.clone(),
                algorithm: show.algorithm.clone(),
                definer: definer(&v.definer),
                security: v.security_type.clone(),
                check_option: (v.check_option != "NONE").then(|| v.check_option.clone()),
                character_set_client: v.character_set_client.clone(),
                collation_connection: v.collation_connection.clone(),
            });
        }
        Ok(())
    }

    fn routines(&mut self, catalog: &Catalog) -> Result<(), EngineError> {
        for r in &catalog.routines {
            let kind = RoutineKind::parse(&r.routine_type)
                .ok_or_else(|| fail(format!("a routine of a kind not known: {}", r.routine_type)))?;
            let key = ObjectKey::database(
                &r.routine_schema,
                if kind == RoutineKind::Procedure {
                    Kind::Procedure
                } else {
                    Kind::Function
                },
                &r.routine_name,
            );
            let id = self.object(&key)?;
            let show = catalog
                .shows
                .routines
                .get(&RoutineName {
                    database: r.routine_schema.clone(),
                    kind,
                    name: r.routine_name.clone(),
                })
                .ok_or_else(|| fail(format!("no SHOW CREATE {} of {}", kind.keyword(), key.describe())))?;
            self.rows.mysql_routines.push(MysqlRoutineRow {
                id,
                design: self.design,
                parameter_list: show.parameter_list.clone(),
                returns: show.returns.clone(),
                deterministic: r.is_deterministic,
                data_access: r.sql_data_access.clone(),
                security: r.security_type.clone(),
                definer: definer(&r.definer),
                language: r.external_language.clone().unwrap_or_else(|| "SQL".into()),
                body: show.body.clone(),
                sql_mode: r.sql_mode.clone(),
                character_set_client: r.character_set_client.clone(),
                collation_connection: r.collation_connection.clone(),
                database_collation: r.database_collation.clone(),
            });
            for p in catalog.parameters.iter().filter(|p| {
                p.specific_schema == r.routine_schema
                    && p.specific_name == r.routine_name
                    && p.routine_type == r.routine_type
            }) {
                self.rows.mysql_routine_parameters.push(MysqlRoutineParameterRow {
                    id: Uuid::now_v7(),
                    design: self.design,
                    routine: id,
                    position: number(p.ordinal_position, &key.describe())?,
                    mode: p.parameter_mode.clone(),
                    name: p
                        .parameter_name
                        .clone()
                        .ok_or_else(|| fail(format!("{}: a parameter without a name", key.describe())))?,
                    r#type: p.dtd_identifier.clone(),
                });
            }
        }
        Ok(())
    }

    fn triggers(&mut self, catalog: &Catalog) -> Result<(), EngineError> {
        for t in &catalog.triggers {
            let id = self.object(&ObjectKey::database(&t.trigger_schema, Kind::Trigger, &t.trigger_name))?;
            self.rows.mysql_triggers.push(MysqlTriggerRow {
                id,
                design: self.design,
                timing: t.action_timing.clone(),
                event: t.event_manipulation.clone(),
                action_order: number(t.action_order, &format!("trigger {}", t.trigger_name))?,
                body: t.action_statement.clone(),
                definer: definer(&t.definer),
                sql_mode: t.sql_mode.clone(),
                character_set_client: t.character_set_client.clone(),
                collation_connection: t.collation_connection.clone(),
                database_collation: t.database_collation.clone(),
            });
        }
        Ok(())
    }

    fn events(&mut self, catalog: &Catalog) -> Result<(), EngineError> {
        for e in &catalog.events {
            let id = self.object(&ObjectKey::database(&e.event_schema, Kind::Event, &e.event_name))?;
            let status = match e.status.as_str() {
                "ENABLED" => "ENABLE",
                "DISABLED" => "DISABLE",
                "SLAVESIDE_DISABLED" => "DISABLE ON SLAVE",
                "REPLICA_SIDE_DISABLED" => "DISABLE ON REPLICA",
                other => return Err(fail(format!("event {}: a status not known: {other}", e.event_name))),
            };
            self.rows.mysql_events.push(MysqlEventRow {
                id,
                design: self.design,
                execute_at: e.execute_at.clone(),
                interval_value: e.interval_value.clone(),
                interval_field: e.interval_field.clone(),
                starts: e.starts.clone(),
                ends: e.ends.clone(),
                on_completion: e.on_completion.clone(),
                status: status.into(),
                body: e.event_definition.clone(),
                definer: definer(&e.definer),
                time_zone: e.time_zone.clone(),
                sql_mode: e.sql_mode.clone(),
                character_set_client: e.character_set_client.clone(),
                collation_connection: e.collation_connection.clone(),
                database_collation: e.database_collation.clone(),
            });
        }
        Ok(())
    }

    fn libraries(&mut self, catalog: &Catalog) -> Result<(), EngineError> {
        for l in &catalog.libraries {
            let id = self.object(&ObjectKey::database(&l.library_schema, Kind::Library, &l.library_name))?;
            self.rows.mysql_libraries.push(MysqlLibraryRow {
                id,
                design: self.design,
                language: l.language.clone(),
                source: l.library_definition.clone(),
                sql_mode: l.sql_mode.clone(),
            });
        }
        Ok(())
    }

    // --- accounts, roles and privileges ---------------------------------------------------------------------------

    fn accounts(&mut self, catalog: &Catalog) -> Result<(), EngineError> {
        for a in &catalog.accounts {
            let who = UserName {
                user: a.user.clone(),
                host: a.host.clone(),
            };
            let show = catalog
                .shows
                .accounts
                .get(&who)
                .ok_or_else(|| fail(format!("no SHOW CREATE USER of {}@{}", a.user, a.host)))?;
            let name = format!("{}@{}", a.user, a.host);
            let id = self
                .objects
                .get(&ObjectKey::server(Kind::Account, &name))
                .or_else(|| self.objects.get(&ObjectKey::server(Kind::Role, &name)))
                .copied()
                .ok_or_else(|| fail(format!("the catalog has no account {name}")))?;
            self.accounts.insert(who, id);
            self.rows.mysql_accounts.push(MysqlAccountRow {
                id,
                design: self.design,
                user_name: a.user.clone(),
                host: a.host.clone(),
                auth_plugin: show.auth_plugin.clone(),
                auth_string: show.auth_string.clone(),
                ssl_type: Some(show.ssl_type.clone()),
                ssl_cipher: show.ssl_cipher.clone(),
                x509_issuer: show.x509_issuer.clone(),
                x509_subject: show.x509_subject.clone(),
                max_queries_per_hour: show.max_queries_per_hour,
                max_updates_per_hour: show.max_updates_per_hour,
                max_connections_per_hour: show.max_connections_per_hour,
                max_user_connections: show.max_user_connections,
                password_expire: show.password_expire.clone(),
                password_history: show.password_history.clone(),
                password_reuse_interval: show.password_reuse_interval.clone(),
                password_require_current: show.password_require_current.clone(),
                failed_login_attempts: show.failed_login_attempts,
                password_lock_time: show.password_lock_time.clone(),
                locked: show.locked,
                attributes: show.attributes.clone(),
            });
        }
        Ok(())
    }

    /// An account or role by name: none for one of the server's own (never a design's), an error for any other the
    /// catalog lacks.
    fn account(&self, user: &str, host: &str, what: &str) -> Result<Option<Uuid>, EngineError> {
        match self.accounts.get(&UserName {
            user: user.to_string(),
            host: host.to_string(),
        }) {
            Some(id) => Ok(Some(*id)),
            None if is_system_account(user) => Ok(None),
            None => Err(fail(format!("{what}: the catalog has no account {user}@{host}"))),
        }
    }

    fn role_grants(&mut self, catalog: &Catalog) -> Result<(), EngineError> {
        for e in &catalog.role_edges {
            let Some(grantee) = self.account(&e.to_user, &e.to_host, "a role grant")? else {
                continue;
            };
            // the role read, by its id; held and left out, by its user and host
            let (role, role_user, role_host) = match self.account_ref(&e.from_user, &e.from_host, "a role grant")? {
                AccountRef::Id(id) => (Some(id), None, None),
                AccountRef::Named(user, host) => (None, Some(user), Some(host)),
                AccountRef::System => continue,
            };
            let is_default = catalog.default_roles.iter().any(|d| {
                d.user == e.to_user
                    && d.host == e.to_host
                    && d.default_role_user == e.from_user
                    && d.default_role_host == e.from_host
            });
            self.rows.mysql_role_grants.push(MysqlRoleGrantRow {
                id: Uuid::now_v7(),
                design: self.design,
                grantee,
                role,
                admin_option: e.with_admin_option,
                is_default,
                role_user,
                role_host,
            });
        }
        Ok(())
    }

    #[allow(clippy::too_many_arguments)]
    fn push_privilege(
        &mut self,
        grantee: Uuid,
        privilege: &str,
        level: &str,
        database_name: Option<String>,
        object: Option<Uuid>,
        object_name: Option<String>,
        routine_kind: Option<String>,
        column_name: Option<String>,
        proxied: Option<Uuid>,
        grant_option: bool,
    ) {
        self.rows.mysql_privileges.push(MysqlPrivilegeRow {
            id: Uuid::now_v7(),
            design: self.design,
            grantee,
            privilege: privilege.to_string(),
            level: level.to_string(),
            database_name,
            object,
            object_name,
            routine_kind,
            column_name,
            proxied,
            grant_option,
            proxied_user: None,
            proxied_host: None,
        });
    }

    fn privileges(&mut self, catalog: &Catalog) -> Result<(), EngineError> {
        // global
        for p in &catalog.user_privileges {
            if p.privilege_type == "USAGE" {
                continue;
            }
            let Some(who) = parse_grantee(&p.grantee) else {
                return Err(fail(format!("a grantee not read: {}", p.grantee)));
            };
            if let Some(grantee) = self.account(&who.user, &who.host, "a global privilege")? {
                self.push_privilege(
                    grantee,
                    &p.privilege_type,
                    "global",
                    None,
                    None,
                    None,
                    None,
                    None,
                    None,
                    p.is_grantable,
                );
            }
        }
        // database
        for p in &catalog.schema_privileges {
            let Some(who) = parse_grantee(&p.grantee) else {
                return Err(fail(format!("a grantee not read: {}", p.grantee)));
            };
            if let Some(grantee) = self.account(&who.user, &who.host, "a database privilege")? {
                self.push_privilege(
                    grantee,
                    &p.privilege_type,
                    "database",
                    Some(p.table_schema.clone()),
                    None,
                    None,
                    None,
                    None,
                    None,
                    p.is_grantable,
                );
            }
        }
        // table: a grant on a table the catalog does not have, which MySQL allows, keeps its names and no object
        for p in &catalog.table_privileges {
            let Some(who) = parse_grantee(&p.grantee) else {
                return Err(fail(format!("a grantee not read: {}", p.grantee)));
            };
            if let Some(grantee) = self.account(&who.user, &who.host, "a table privilege")? {
                let object = self.table_or_view(&p.table_schema, &p.table_name);
                self.push_privilege(
                    grantee,
                    &p.privilege_type,
                    "table",
                    Some(p.table_schema.clone()),
                    object,
                    Some(p.table_name.clone()),
                    None,
                    None,
                    None,
                    p.is_grantable,
                );
            }
        }
        // column, in the order the server gives them (quirk grant-column-order)
        for p in &catalog.column_privileges {
            let Some(who) = parse_grantee(&p.grantee) else {
                return Err(fail(format!("a grantee not read: {}", p.grantee)));
            };
            if let Some(grantee) = self.account(&who.user, &who.host, "a column privilege")? {
                let object = self.table_or_view(&p.table_schema, &p.table_name);
                self.push_privilege(
                    grantee,
                    &p.privilege_type,
                    "column",
                    Some(p.table_schema.clone()),
                    object,
                    Some(p.table_name.clone()),
                    None,
                    Some(p.column_name.clone()),
                    None,
                    p.is_grantable,
                );
            }
        }
        // routine: one row per privilege of Proc_priv, Grant meaning the grant option
        for p in &catalog.proc_privs {
            let Some(grantee) = self.account(&p.user, &p.host, "a routine privilege")? else {
                continue;
            };
            let kind = RoutineKind::parse(&p.routine_type)
                .ok_or_else(|| fail(format!("a routine privilege on a kind not known: {}", p.routine_type)))?;
            let object = self
                .objects
                .get(&ObjectKey::database(
                    &p.db,
                    if kind == RoutineKind::Procedure {
                        Kind::Procedure
                    } else {
                        Kind::Function
                    },
                    &p.routine_name,
                ))
                .copied();
            let granted: Vec<&str> = p
                .proc_priv
                .split(',')
                .map(str::trim)
                .filter(|s| !s.is_empty())
                .collect();
            let grant_option = granted.contains(&"Grant");
            for privilege in granted.into_iter().filter(|s| *s != "Grant") {
                self.push_privilege(
                    grantee,
                    &privilege.to_ascii_uppercase(),
                    "routine",
                    Some(p.db.clone()),
                    object,
                    Some(p.routine_name.clone()),
                    Some(kind.keyword().to_string()),
                    None,
                    None,
                    grant_option,
                );
            }
        }
        // proxy, never for the server's own accounts
        for p in &catalog.proxy_privs {
            // the server's own accounts are never a design's, and root may proxy the anonymous account, which is not one
            let Some(grantee) = self.account(&p.user, &p.host, "a proxy privilege")? else {
                continue;
            };
            // the account proxied, read, by its id; held and left out, by its user and host
            let named = match self.account_ref(&p.proxied_user, &p.proxied_host, "a proxy privilege")? {
                AccountRef::Id(proxied) => {
                    self.push_privilege(
                        grantee,
                        "PROXY",
                        "proxy",
                        None,
                        None,
                        None,
                        None,
                        None,
                        Some(proxied),
                        p.with_grant,
                    );
                    continue;
                }
                AccountRef::Named(user, host) => (user, host),
                AccountRef::System => continue,
            };
            self.rows.mysql_privileges.push(MysqlPrivilegeRow {
                id: Uuid::now_v7(),
                design: self.design,
                grantee,
                privilege: "PROXY".into(),
                level: "proxy".into(),
                database_name: None,
                object: None,
                object_name: None,
                routine_kind: None,
                column_name: None,
                proxied: None,
                grant_option: p.with_grant,
                proxied_user: Some(named.0),
                proxied_host: Some(named.1),
            });
        }
        Ok(())
    }

    // --- the server's own objects ---------------------------------------------------------------------------------

    fn server_objects(&mut self, catalog: &Catalog) -> Result<(), EngineError> {
        for s in &catalog.servers {
            let id = self.object(&ObjectKey::server(Kind::Server, &s.server_name))?;
            self.rows.mysql_servers.push(MysqlServerRow {
                id,
                design: self.design,
                wrapper: s.wrapper.clone(),
                host: none_if_empty(&s.host),
                port: if s.port == 0 {
                    None
                } else {
                    Some(number(s.port, "a server's port")?)
                },
                socket: none_if_empty(&s.socket),
                database_name: none_if_empty(&s.db),
                user_name: none_if_empty(&s.username),
                owner: none_if_empty(&s.owner),
            });
        }
        for f in &catalog.loadable_functions {
            let id = self.object(&ObjectKey::server(Kind::LoadableFunction, &f.name))?;
            let returns = match f.ret {
                0 => "STRING",
                1 => "REAL",
                2 => "INTEGER",
                4 => "DECIMAL",
                other => {
                    return Err(fail(format!(
                        "loadable function {}: a return type not known: {other}",
                        f.name
                    )));
                }
            };
            self.rows.mysql_loadable_functions.push(MysqlLoadableFunctionRow {
                id,
                design: self.design,
                returns: returns.into(),
                aggregate: f.aggregate,
                library: f.dl.clone(),
            });
        }
        for c in &catalog.components {
            let id = self.object(&ObjectKey::server(Kind::Component, &c.component_urn))?;
            self.rows.mysql_components.push(MysqlComponentRow {
                id,
                design: self.design,
                urn: c.component_urn.clone(),
            });
        }
        for g in &catalog.resource_groups {
            let id = self.object(&ObjectKey::server(Kind::ResourceGroup, &g.resource_group_name))?;
            self.rows.mysql_resource_groups.push(MysqlResourceGroupRow {
                id,
                design: self.design,
                r#type: g.resource_group_type.clone(),
                enabled: g.resource_group_enabled,
                vcpus: g.vcpu_ids.as_deref().and_then(none_if_empty),
                thread_priority: number(g.thread_priority, "a resource group's thread priority")?,
            });
        }
        for s in &catalog.spatial_reference_systems {
            let id = self.object(&ObjectKey::server(Kind::SpatialReferenceSystem, &s.srs_name))?;
            self.rows
                .mysql_spatial_reference_systems
                .push(MysqlSpatialReferenceSystemRow {
                    id,
                    design: self.design,
                    srs_id: s.srs_id,
                    definition: s.definition.clone(),
                    organization: s.organization.clone(),
                    organization_coordsys_id: s.organization_coordsys_id,
                    description: s.description.clone(),
                });
        }
        for t in &catalog.tablespaces {
            let id = self.object(&ObjectKey::server(Kind::Tablespace, &t.name))?;
            self.rows.mysql_tablespaces.push(MysqlTablespaceRow {
                id,
                design: self.design,
                engine: "InnoDB".into(),
                file_name: t.file_name.clone(),
                encryption: t.encryption.as_deref().map(|e| e == "Y"),
                autoextend_size: t.autoextend_size.filter(|n| *n != 0).map(|n| n.to_string()),
            });
        }
        for d in &catalog.compression_dictionaries {
            let id = self.object(&ObjectKey::server(Kind::CompressionDictionary, &d.name))?;
            self.rows
                .mysql_compression_dictionaries
                .push(MysqlCompressionDictionaryRow {
                    id,
                    design: self.design,
                    data: d.data.clone(),
                });
        }
        Ok(())
    }

    // --- what an object uses --------------------------------------------------------------------------------------

    fn dependencies(&mut self, catalog: &Catalog) -> Result<(), EngineError> {
        static DOTTED: LazyLock<Regex> = LazyLock::new(|| {
            Regex::new(r"`((?:[^`]|``)*)`\.`((?:[^`]|``)*)`").expect("a pattern written in the source")
        });
        // a view's reads: each table or view the server holds that it reads, by its id when it is read, by its name
        // when it is left out
        for v in &catalog.views {
            let view = self.object(&ObjectKey::database(&v.table_schema, Kind::View, &v.table_name))?;
            let mut uses: Vec<(Name, Target)> = Vec::new();
            if !catalog.has_view_table_usage {
                // 5.7: the `db`.`name` pairs of the definition read from outside its database (every name qualified,
                // its own database's among them) that name a table or view of the catalog
                let show = catalog.shows.views.get(&Name {
                    database: v.table_schema.clone(),
                    name: v.table_name.clone(),
                });
                if let Some(show) = show {
                    for found in DOTTED.captures_iter(&show.qualified) {
                        let name = Name {
                            database: found[1].replace("``", "`"),
                            name: found[2].replace("``", "`"),
                        };
                        if let Some(target) = self.relation_target(&name.database, &name.name) {
                            uses.push((name, target));
                        }
                    }
                }
            } else {
                for u in catalog
                    .view_table_usage
                    .iter()
                    .filter(|u| u.view_schema == v.table_schema && u.view_name == v.table_name)
                {
                    // a name that is neither a table nor a view the server holds is not a dependency
                    if let Some(target) = self.relation_target(&u.table_schema, &u.table_name) {
                        uses.push((
                            Name {
                                database: u.table_schema.clone(),
                                name: u.table_name.clone(),
                            },
                            target,
                        ));
                    }
                }
            }
            uses.sort_by(|a, b| a.0.cmp(&b.0));
            uses.dedup_by(|a, b| a.1 == b.1);
            self.push_dependencies(
                view,
                "reads",
                uses.into_iter()
                    .map(|(_, target)| target)
                    .filter(|target| *target != Target::Id(view)),
            );
        }
        // a MERGE table's tables, in its UNION's order; a table named bare is in the MERGE table's own database
        for t in &catalog.tables {
            let name = Name {
                database: t.table_schema.clone(),
                name: t.table_name.clone(),
            };
            let Some(show) = catalog.shows.tables.get(&name) else {
                continue;
            };
            if show.options.union.is_empty() {
                continue;
            }
            let table = self.object(&ObjectKey::database(&t.table_schema, Kind::Table, &t.table_name))?;
            let mut targets = Vec::new();
            for u in &show.options.union {
                let database = u.database.as_deref().unwrap_or(&t.table_schema);
                targets.push(self.target(
                    &ObjectKey::database(database, Kind::Table, &u.name),
                    self.held.table(database, &u.name),
                )?);
            }
            self.push_dependencies(table, "union", targets.into_iter());
        }
        // a routine's libraries, in (database, name) order
        for r in &catalog.routines {
            let mut libraries: Vec<(Name, Target)> = Vec::new();
            for l in catalog.routine_libraries.iter().filter(|l| {
                l.routine_schema == r.routine_schema
                    && l.routine_name == r.routine_name
                    && l.routine_type == r.routine_type
            }) {
                let target = self.target(
                    &ObjectKey::database(&l.library_schema, Kind::Library, &l.library_name),
                    self.held.library(&l.library_schema, &l.library_name),
                )?;
                libraries.push((
                    Name {
                        database: l.library_schema.clone(),
                        name: l.library_name.clone(),
                    },
                    target,
                ));
            }
            if libraries.is_empty() {
                continue;
            }
            libraries.sort_by(|a, b| a.0.cmp(&b.0));
            let kind = if r.routine_type == "PROCEDURE" {
                Kind::Procedure
            } else {
                Kind::Function
            };
            let routine = self.object(&ObjectKey::database(&r.routine_schema, kind, &r.routine_name))?;
            self.push_dependencies(routine, "library", libraries.into_iter().map(|(_, target)| target));
        }
        Ok(())
    }

    /// Each target of an object, as one thing, in order from 1: by its id when it is read, by its name when it is left
    /// out.
    fn push_dependencies(&mut self, object: Uuid, as_: &str, targets: impl Iterator<Item = Target>) {
        for (n, target) in targets.enumerate() {
            let (uses, uses_namespace, uses_name, uses_kind) = match target {
                Target::Id(id) => (Some(id), None, None, None),
                Target::Named { namespace, name, kind } => (None, Some(namespace), Some(name), Some(kind)),
            };
            self.rows.dependencies.push(DependencyRow {
                id: Uuid::now_v7(),
                design: self.design,
                object,
                uses,
                r#as: as_.to_string(),
                position: i32::try_from(n + 1).unwrap_or(i32::MAX),
                uses_namespace,
                uses_name,
                uses_kind,
            });
        }
    }
}

fn i32_of(value: i64, what: &str) -> Result<i32, EngineError> {
    number(value, what)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::catalog_rows::{ForeignKeyColumn, Partition, Routine, Schemata, Table, Trigger, Version};
    use crate::server_reader::ServerInfo;
    use crate::show_create_parser::{
        ColumnShow, PartitionShow, PartitioningShow, RoutineShow, SubpartitionShow, UnionTable,
    };

    fn identity() -> Identity {
        Identity {
            info: ServerInfo {
                version: "8.0.46".into(),
                version_comment: "MySQL Community Server - GPL".into(),
                character_set_server: "utf8mb4".into(),
                collation_server: "utf8mb4_0900_ai_ci".into(),
                lower_case_table_names: 0,
                sql_mode: String::new(),
                server_uuid: None,
                signed_in_as: "root@%".into(),
            },
            version: Version {
                major: 8,
                minor: 0,
                patch: 46,
            },
            flavor: "mysql".into(),
        }
    }

    fn schemata(name: &str) -> Schemata {
        Schemata {
            schema_name: name.into(),
            default_character_set_name: "utf8mb4".into(),
            default_collation_name: "utf8mb4_unicode_ci".into(),
            default_encryption: None,
        }
    }

    fn table(database: &str, name: &str, engine: &str) -> Table {
        Table {
            table_schema: database.into(),
            table_name: name.into(),
            engine: Some(engine.into()),
            table_collation: Some("utf8mb4_unicode_ci".into()),
            create_options: Some(String::new()),
            table_comment: String::new(),
        }
    }

    fn routine(database: &str, name: &str, kind: &str) -> Routine {
        Routine {
            routine_schema: database.into(),
            routine_name: name.into(),
            routine_type: kind.into(),
            is_deterministic: false,
            sql_data_access: "CONTAINS SQL".into(),
            security_type: "DEFINER".into(),
            definer: "root@localhost".into(),
            external_language: None,
            sql_mode: String::new(),
            routine_comment: String::new(),
            character_set_client: "utf8mb4".into(),
            collation_connection: "utf8mb4_0900_ai_ci".into(),
            database_collation: "utf8mb4_unicode_ci".into(),
            routine_definition: None,
        }
    }

    fn name(database: &str, name: &str) -> Name {
        Name {
            database: database.into(),
            name: name.into(),
        }
    }

    /// The id of the one object of a name.
    fn id_of(rows: &Rows, object: &str) -> Uuid {
        let at = rows
            .objects
            .name
            .iter()
            .position(|n| n == object)
            .expect("an object of that name");
        rows.objects.id[at]
    }

    #[test]
    fn an_object_s_key_has_a_typed_scope_and_kind() {
        let table_key = ObjectKey::database("shop", Kind::Table, "x");
        assert_ne!(table_key, ObjectKey::database("shop", Kind::Procedure, "x"));
        assert_ne!(table_key, ObjectKey::database("other", Kind::Table, "x"));
        assert_ne!(table_key, ObjectKey::server(Kind::Table, "x"));
        // a table, a procedure and a function of one name in one database are three objects, each found by its own key
        let mut catalog = Catalog {
            schemata: vec![schemata("shop")],
            tables: vec![table("shop", "x", "InnoDB")],
            routines: vec![routine("shop", "x", "PROCEDURE"), routine("shop", "x", "FUNCTION")],
            ..Catalog::default()
        };
        catalog.shows.tables.insert(name("shop", "x"), TableShow::default());
        for (kind, returns) in [
            (RoutineKind::Procedure, None),
            (RoutineKind::Function, Some("int".to_string())),
        ] {
            catalog.shows.routines.insert(
                RoutineName {
                    database: "shop".into(),
                    kind,
                    name: "x".into(),
                },
                RoutineShow {
                    parameter_list: String::new(),
                    returns,
                    body: "BEGIN END".into(),
                },
            );
        }
        let rows = build(&catalog, &Held::of(&catalog), &identity(), Uuid::now_v7()).expect("rows");
        let kinds: Vec<&str> = rows.objects.kind.iter().map(String::as_str).collect();
        assert_eq!(kinds, ["table", "procedure", "function"]);
        let ids = &rows.objects.id;
        assert!(ids[0] != ids[1] && ids[1] != ids[2] && ids[0] != ids[2]);
        // and their places are the kind's place in the seeds, then the name
        assert_eq!(rows.objects.position, [1.0, 2.0, 3.0]);
    }

    #[test]
    fn a_reference_to_an_object_the_catalog_does_not_have_is_an_error_naming_it() {
        // a foreign key to a table the catalog does not list
        let mut catalog = Catalog {
            schemata: vec![schemata("shop")],
            tables: vec![table("shop", "child", "InnoDB")],
            columns: vec![crate::catalog_rows::Column {
                table_schema: "shop".into(),
                table_name: "child".into(),
                ordinal_position: 1,
                column_name: "parent_id".into(),
                column_default: None,
                is_nullable: false,
                column_type: "int".into(),
                character_set_name: None,
                collation_name: None,
                extra: String::new(),
                column_comment: String::new(),
                srs_id: None,
            }],
            foreign_key_columns: vec![ForeignKeyColumn {
                table_schema: "shop".into(),
                table_name: "child".into(),
                constraint_name: "fk_child_parent".into(),
                ordinal_position: 1,
                column_name: "parent_id".into(),
                unique_constraint_schema: "shop".into(),
                referenced_table_name: "ghost".into(),
                referenced_column_name: "id".into(),
                update_rule: "RESTRICT".into(),
                delete_rule: "RESTRICT".into(),
            }],
            ..Catalog::default()
        };
        catalog.shows.tables.insert(
            name("shop", "child"),
            TableShow {
                columns: vec![ColumnShow {
                    name: "parent_id".into(),
                    ..ColumnShow::default()
                }],
                foreign_keys: vec!["fk_child_parent".into()],
                ..TableShow::default()
            },
        );
        let refused =
            build(&catalog, &Held::of(&catalog), &identity(), Uuid::now_v7()).expect_err("a foreign key to nothing");
        assert!(refused.to_string().contains("ghost"), "{refused}");
        // a trigger on a table the catalog does not list
        let catalog = Catalog {
            schemata: vec![schemata("shop")],
            triggers: vec![Trigger {
                trigger_schema: "shop".into(),
                trigger_name: "trg".into(),
                event_object_table: "missing".into(),
                action_timing: "BEFORE".into(),
                event_manipulation: "INSERT".into(),
                action_order: 1,
                action_statement: "SET NEW.a = 1".into(),
                definer: "root@localhost".into(),
                sql_mode: String::new(),
                character_set_client: "utf8mb4".into(),
                collation_connection: "utf8mb4_0900_ai_ci".into(),
                database_collation: "utf8mb4_unicode_ci".into(),
            }],
            ..Catalog::default()
        };
        let refused =
            build(&catalog, &Held::of(&catalog), &identity(), Uuid::now_v7()).expect_err("a trigger on nothing");
        assert!(refused.to_string().contains("missing"), "{refused}");
    }

    #[test]
    fn a_merge_table_s_tables_of_another_database_are_resolved_in_that_database() {
        let mut catalog = Catalog {
            schemata: vec![schemata("legacy"), schemata("shop")],
            tables: vec![
                table("legacy", "archive_2018", "MyISAM"),
                table("shop", "archive_2019", "MyISAM"),
                table("shop", "archive_wide", "MRG_MyISAM"),
            ],
            ..Catalog::default()
        };
        for (database, table_name) in [("legacy", "archive_2018"), ("shop", "archive_2019")] {
            catalog
                .shows
                .tables
                .insert(name(database, table_name), TableShow::default());
        }
        // SHOW CREATE TABLE writes UNION=(`legacy`.`archive_2018`,`archive_2019`): the second is named bare, so it is in
        // the MERGE table's own database
        let mut wide = TableShow::default();
        wide.options.union = vec![
            UnionTable {
                database: Some("legacy".into()),
                name: "archive_2018".into(),
            },
            UnionTable {
                database: None,
                name: "archive_2019".into(),
            },
        ];
        catalog.shows.tables.insert(name("shop", "archive_wide"), wide);
        let rows = build(&catalog, &Held::of(&catalog), &identity(), Uuid::now_v7()).expect("rows");
        let (wide, in_legacy, in_shop) = (
            id_of(&rows, "archive_wide"),
            id_of(&rows, "archive_2018"),
            id_of(&rows, "archive_2019"),
        );
        assert_eq!(rows.dependencies.object, [wide, wide]);
        assert_eq!(rows.dependencies.uses, [Some(in_legacy), Some(in_shop)]);
        assert_eq!(rows.dependencies.r#as, ["union", "union"]);
        assert_eq!(rows.dependencies.position, [1, 2]);
    }

    /// A row of `information_schema.PARTITIONS` for a RANGE partitioning with a HASH subpartitioning (MySQL 8.0.46).
    fn partition_row(
        table_name: &str,
        partition: &str,
        sub: &str,
        at: (i64, i64),
        description: &str,
        comment: &str,
    ) -> Partition {
        Partition {
            table_schema: "shop".into(),
            table_name: table_name.into(),
            partition_name: partition.into(),
            subpartition_name: Some(sub.into()),
            partition_ordinal_position: at.0,
            subpartition_ordinal_position: Some(at.1),
            partition_method: "RANGE".into(),
            subpartition_method: Some("HASH".into()),
            partition_expression: Some("year(`sold`)".into()),
            subpartition_expression: Some("`id`".into()),
            partition_description: Some(description.into()),
            partition_comment: comment.into(),
        }
    }

    #[test]
    fn listed_subpartitions_keep_their_own_comments_and_counted_subpartitions_leave_the_comment_on_their_partition() {
        let innodb = PartitionOptions {
            engine: Some("InnoDB".into()),
            ..PartitionOptions::default()
        };
        let with = |comment: Option<&str>| PartitionOptions {
            comment: comment.map(String::from),
            ..innodb.clone()
        };
        let mut catalog = Catalog {
            schemata: vec![schemata("shop")],
            tables: vec![table("shop", "sales", "InnoDB"), table("shop", "sales_named", "InnoDB")],
            // as MySQL 8.0.46 gives them: a counted partition's comment is repeated on every row of its subpartitions;
            // listed, each subpartition's row has its own
            partitions: vec![
                partition_row("sales", "p2023", "p2023sp0", (1, 1), "2024", "last year"),
                partition_row("sales", "p2023", "p2023sp1", (1, 2), "2024", "last year"),
                partition_row("sales", "p2024", "p2024sp0", (2, 1), "2025", ""),
                partition_row("sales", "p2024", "p2024sp1", (2, 2), "2025", ""),
                partition_row("sales", "pmax", "pmaxsp0", (3, 1), "MAXVALUE", ""),
                partition_row("sales", "pmax", "pmaxsp1", (3, 2), "MAXVALUE", ""),
                partition_row("sales_named", "p_old", "s_old_a", (1, 1), "2024", "old"),
                partition_row("sales_named", "p_old", "s_old_b", (1, 2), "2024", "second"),
                partition_row("sales_named", "p_new", "s_new_a", (2, 1), "MAXVALUE", ""),
                partition_row("sales_named", "p_new", "s_new_b", (2, 2), "MAXVALUE", ""),
            ],
            ..Catalog::default()
        };
        let part = |name: &str, options: PartitionOptions, subs: &[(&str, Option<&str>)]| PartitionShow {
            name: name.into(),
            options,
            subpartitions: subs
                .iter()
                .map(|(n, c)| SubpartitionShow {
                    name: (*n).into(),
                    options: with(*c),
                })
                .collect(),
        };
        catalog.shows.tables.insert(
            name("shop", "sales"),
            TableShow {
                partitioning: Some(PartitioningShow {
                    subpartition_count: Some(2),
                    partitions: vec![
                        part("p2023", with(Some("last year")), &[]),
                        part("p2024", innodb.clone(), &[]),
                        part("pmax", innodb.clone(), &[]),
                    ],
                    ..PartitioningShow::default()
                }),
                ..TableShow::default()
            },
        );
        catalog.shows.tables.insert(
            name("shop", "sales_named"),
            TableShow {
                partitioning: Some(PartitioningShow {
                    partitions: vec![
                        part(
                            "p_old",
                            PartitionOptions::default(),
                            &[("s_old_a", Some("old")), ("s_old_b", Some("second"))],
                        ),
                        part(
                            "p_new",
                            PartitionOptions::default(),
                            &[("s_new_a", None), ("s_new_b", None)],
                        ),
                    ],
                    ..PartitioningShow::default()
                }),
                ..TableShow::default()
            },
        );
        let rows = build(&catalog, &Held::of(&catalog), &identity(), Uuid::now_v7()).expect("rows");
        let (sales, named) = (id_of(&rows, "sales"), id_of(&rows, "sales_named"));
        let of = |table: Uuid| -> Vec<(String, Option<Uuid>, Option<String>)> {
            let p = &rows.mysql_partitions;
            (0..p.id.len())
                .filter(|&i| p.partitioning[i] == table)
                .map(|i| (p.name[i].clone(), p.parent[i], p.comment[i].clone()))
                .collect()
        };
        // counted: the partitions only, the comment stays on its partition, and the count is kept
        let counted = of(sales);
        let counted_names: Vec<&str> = counted.iter().map(|(n, _, _)| n.as_str()).collect();
        assert_eq!(counted_names, ["p2023", "p2024", "pmax"]);
        assert!(counted.iter().all(|(_, parent, _)| parent.is_none()));
        let comments: Vec<Option<&str>> = counted.iter().map(|(_, _, c)| c.as_deref()).collect();
        assert_eq!(comments, [Some("last year"), None, None]);
        let at = rows
            .mysql_partitionings
            .id
            .iter()
            .position(|&i| i == sales)
            .expect("sales' partitioning");
        assert_eq!(rows.mysql_partitionings.subpartition_count[at], Some(2));
        // listed: each subpartition keeps its own comment, and its partition has none
        let listed = of(named);
        let old = listed.iter().find(|(n, _, _)| n == "p_old").expect("p_old");
        assert_eq!(old.2, None);
        let subs: Vec<(&str, Option<&str>)> = listed
            .iter()
            .filter(|(_, parent, _)| {
                *parent
                    == rows
                        .mysql_partitions
                        .id
                        .get(
                            rows.mysql_partitions
                                .name
                                .iter()
                                .position(|n| n == "p_old")
                                .unwrap_or(0),
                        )
                        .copied()
            })
            .map(|(n, _, c)| (n.as_str(), c.as_deref()))
            .collect();
        assert_eq!(subs, [("s_old_a", Some("old")), ("s_old_b", Some("second"))]);
        let at = rows
            .mysql_partitionings
            .id
            .iter()
            .position(|&i| i == named)
            .expect("sales_named's partitioning");
        assert_eq!(rows.mysql_partitionings.subpartition_count[at], None);
        assert_eq!(
            rows.mysql_partitions.values[rows
                .mysql_partitions
                .name
                .iter()
                .position(|n| n == "p_new")
                .expect("p_new")]
            .as_deref(),
            Some("LESS THAN MAXVALUE")
        );
    }
}
