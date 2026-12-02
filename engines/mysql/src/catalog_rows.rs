//! What MySQL holds, as MySQL lists it: one typed struct per catalog source, its fields the source's columns by their
//! MySQL names in snake case, read as typed rows and never as JSON. Every column was seen on live servers of 5.7, 8.0,
//! 8.4 and 9.7 and of Percona Server (`tools/mysql/show_server_output.py`, 2026-11-28) before it was written here.
//!
//! Which sources a server has is decided once, from its version and a probe of `information_schema.COLUMNS` ([`Sources`]),
//! never by trying a query and failing. Every source is asked with the system databases left out.

use mysql_async::Conn;
use mysql_async::prelude::{FromRow, Queryable};
use schema_forge_engine::EngineError;

use crate::show_create_parser::Shows;

/// The databases of the server itself, never a design's.
pub(crate) const SYSTEM: &str = "('mysql', 'information_schema', 'performance_schema', 'sys')";

/// The accounts a server ships with, never a design's: root, MySQL's own (`mysql.sys`, `mysql.session`,
/// `mysql.infoschema`) and Percona Server's (`percona.telemetry`) (quirk server-accounts).
pub(crate) const SYSTEM_ACCOUNTS: &str = "(User = 'root' OR User LIKE 'mysql.%' OR User LIKE 'percona.%')";

/// The components a server installs itself, never a design's: Percona Server's telemetry (quirk server-accounts).
const SYSTEM_COMPONENTS: &str = "('file://component_percona_telemetry')";

/// A server's version, `8.0.46` or `8.0.46-37` (Percona).
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub(crate) struct Version {
    /// 5, 8, 9.
    pub major: u32,
    /// The minor: 7, 0, 4.
    pub minor: u32,
    /// The patch.
    pub patch: u32,
}

impl Version {
    /// A version as `VERSION()` gives it: its first three numbers.
    pub(crate) fn parse(full: &str) -> Option<Version> {
        let mut numbers = full.split(|c: char| !c.is_ascii_digit()).filter(|s| !s.is_empty());
        Some(Version {
            major: numbers.next()?.parse().ok()?,
            minor: numbers.next()?.parse().ok()?,
            patch: numbers.next()?.parse().ok()?,
        })
    }

    /// The design's version: the major and the minor (8.0.46 is 8.0).
    pub(crate) fn design(self) -> String {
        format!("{}.{}", self.major, self.minor)
    }
}

/// What the probe saw of the server's own catalog: a table, or a column of one, as it is in `information_schema` or
/// `mysql`. Names are compared in lower case: a server may fold them.
#[derive(Clone, Debug, PartialEq, Eq, FromRow)]
struct Seen {
    table_schema: String,
    table_name: String,
    column_name: String,
}

/// Which catalog sources and columns this server has.
#[derive(Clone, Debug, Default)]
pub(crate) struct Sources {
    seen: Vec<Seen>,
}

impl Sources {
    /// The statement [`Sources::probe`] sends.
    pub(crate) fn statement() -> String {
        const INFORMATION_SCHEMA: &str = "'SCHEMATA', 'COLUMNS', 'STATISTICS', 'ROUTINES', 'TABLE_CONSTRAINTS', \
            'SCHEMATA_EXTENSIONS', 'CHECK_CONSTRAINTS', 'VIEW_TABLE_USAGE', 'LIBRARIES', 'ROUTINE_LIBRARIES', \
            'INNODB_TABLESPACES', 'INNODB_SYS_TABLESPACES', 'ST_SPATIAL_REFERENCE_SYSTEMS', 'RESOURCE_GROUPS', \
            'COMPRESSION_DICTIONARY', 'XTRADB_ZIP_DICT', 'COMPRESSION_DICTIONARY_TABLES', 'XTRADB_ZIP_DICT_COLS'";
        const MYSQL: &str = "'role_edges', 'default_roles', 'component'";
        format!(
            "SELECT TABLE_SCHEMA AS table_schema, TABLE_NAME AS table_name, COLUMN_NAME AS column_name \
             FROM information_schema.COLUMNS \
             WHERE (TABLE_SCHEMA = 'information_schema' AND TABLE_NAME IN ({INFORMATION_SCHEMA})) \
                OR (TABLE_SCHEMA = 'mysql' AND TABLE_NAME IN ({MYSQL}))"
        )
    }

    /// Asks `information_schema.COLUMNS` for every source this reader may use that a version may lack.
    pub(crate) async fn probe(conn: &mut Conn) -> Result<Sources, EngineError> {
        let seen: Vec<Seen> = conn
            .query(Sources::statement())
            .await
            .map_err(crate::server_reader::source)?;
        Ok(Sources {
            seen: seen
                .into_iter()
                .map(|s| Seen {
                    table_schema: s.table_schema.to_ascii_lowercase(),
                    table_name: s.table_name.to_ascii_lowercase(),
                    column_name: s.column_name.to_ascii_lowercase(),
                })
                .collect(),
        })
    }

    fn table(&self, schema: &str, table: &str) -> bool {
        let (schema, table) = (schema.to_ascii_lowercase(), table.to_ascii_lowercase());
        self.seen
            .iter()
            .any(|s| s.table_schema == schema && s.table_name == table)
    }

    fn column(&self, schema: &str, table: &str, column: &str) -> bool {
        let (schema, table, column) = (
            schema.to_ascii_lowercase(),
            table.to_ascii_lowercase(),
            column.to_ascii_lowercase(),
        );
        self.seen
            .iter()
            .any(|s| s.table_schema == schema && s.table_name == table && s.column_name == column)
    }

    /// `SCHEMATA.DEFAULT_ENCRYPTION` (8.0.16 and later).
    fn default_encryption(&self) -> bool {
        self.column("information_schema", "SCHEMATA", "DEFAULT_ENCRYPTION")
    }

    /// `SCHEMATA_EXTENSIONS` (8.0.22 and later).
    pub(crate) fn schemata_extensions(&self) -> bool {
        self.table("information_schema", "SCHEMATA_EXTENSIONS")
    }

    /// `CHECK_CONSTRAINTS` and `TABLE_CONSTRAINTS.ENFORCED` (8.0.16 and later).
    pub(crate) fn check_constraints(&self) -> bool {
        self.table("information_schema", "CHECK_CONSTRAINTS")
            && self.column("information_schema", "TABLE_CONSTRAINTS", "ENFORCED")
    }

    /// `VIEW_TABLE_USAGE` (8.0.13 and later).
    pub(crate) fn view_table_usage(&self) -> bool {
        self.table("information_schema", "VIEW_TABLE_USAGE")
    }

    /// `LIBRARIES` and `ROUTINE_LIBRARIES` (9.7).
    pub(crate) fn libraries(&self) -> bool {
        self.table("information_schema", "LIBRARIES") && self.table("information_schema", "ROUTINE_LIBRARIES")
    }

    /// Roles: `mysql.role_edges` and `mysql.default_roles` (8.0 and later).
    pub(crate) fn roles(&self) -> bool {
        self.table("mysql", "role_edges") && self.table("mysql", "default_roles")
    }

    /// `mysql.component` (8.0 and later).
    fn components(&self) -> bool {
        self.table("mysql", "component")
    }

    /// `ST_SPATIAL_REFERENCE_SYSTEMS` (8.0 and later).
    fn spatial_reference_systems(&self) -> bool {
        self.table("information_schema", "ST_SPATIAL_REFERENCE_SYSTEMS")
    }

    /// `RESOURCE_GROUPS` (8.0 and later).
    fn resource_groups(&self) -> bool {
        self.table("information_schema", "RESOURCE_GROUPS")
    }

    /// The compressed columns and their dictionaries, for the inventory alone (Percona asks SUPER of both sources):
    /// `COMPRESSION_DICTIONARY_TABLES` (Percona 8.0 and later: its schema, table, column and dictionary by name, seen
    /// on a live Percona Server 8.0, 2026-12-01), or `XTRADB_ZIP_DICT_COLS` (Percona 5.7: a table's InnoDB id, a
    /// column's position and a dictionary's id, joined to `INNODB_SYS_TABLES`, whose `NAME` is `database/table`,
    /// `INNODB_SYS_COLUMNS` and `XTRADB_ZIP_DICT`, seen on a live Percona Server 5.7, 2026-12-01).
    pub(crate) fn compressed_columns(&self) -> Option<String> {
        if self.table("information_schema", "COMPRESSION_DICTIONARY_TABLES") {
            Some(
                "SELECT TABLE_SCHEMA AS table_schema, TABLE_NAME AS table_name, COLUMN_NAME AS column_name, \
                 DICT_NAME AS dict_name FROM information_schema.COMPRESSION_DICTIONARY_TABLES \
                 ORDER BY TABLE_SCHEMA, TABLE_NAME, COLUMN_NAME"
                    .to_string(),
            )
        } else if self.table("information_schema", "XTRADB_ZIP_DICT_COLS") {
            Some(
                "SELECT SUBSTRING_INDEX(t.NAME, '/', 1) AS table_schema, \
                 SUBSTRING(t.NAME, LOCATE('/', t.NAME) + 1) AS table_name, col.NAME AS column_name, \
                 d.name AS dict_name FROM information_schema.XTRADB_ZIP_DICT_COLS c \
                 JOIN information_schema.INNODB_SYS_TABLES t ON t.TABLE_ID = c.table_id \
                 JOIN information_schema.INNODB_SYS_COLUMNS col ON col.TABLE_ID = c.table_id AND col.POS = c.column_pos \
                 JOIN information_schema.XTRADB_ZIP_DICT d ON d.id = c.dict_id \
                 ORDER BY table_schema, table_name, column_name"
                    .to_string(),
            )
        } else {
            None
        }
    }
}

/// A compressed column and its dictionary (Percona), for the inventory.
#[derive(Clone, Debug, FromRow)]
pub(crate) struct CompressedColumn {
    pub table_schema: String,
    pub table_name: String,
    pub column_name: String,
    pub dict_name: String,
}

// --- the structs: one per source ----------------------------------------------------------------------------------------

/// `information_schema.SCHEMATA`.
#[derive(Clone, Debug, FromRow)]
pub(crate) struct Schemata {
    pub schema_name: String,
    pub default_character_set_name: String,
    pub default_collation_name: String,
    /// `YES` or `NO` (8.0.16 and later), NULL before.
    pub default_encryption: Option<String>,
}

/// `information_schema.SCHEMATA_EXTENSIONS` (8.0.22 and later).
#[derive(Clone, Debug, FromRow)]
pub(crate) struct SchemataExtension {
    pub schema_name: String,
    /// `READ ONLY=1` where the database is read only.
    pub options: Option<String>,
}

/// `information_schema.TABLES`, base tables.
#[derive(Clone, Debug, FromRow)]
pub(crate) struct Table {
    pub table_schema: String,
    pub table_name: String,
    pub engine: Option<String>,
    pub table_collation: Option<String>,
    pub create_options: Option<String>,
    pub table_comment: String,
}

/// `information_schema.COLUMNS`, of tables and views.
#[derive(Clone, Debug, FromRow)]
pub(crate) struct Column {
    pub table_schema: String,
    pub table_name: String,
    pub ordinal_position: i64,
    pub column_name: String,
    pub column_default: Option<String>,
    pub is_nullable: bool,
    /// `COLUMN_TYPE` cast to a string.
    pub column_type: String,
    pub character_set_name: Option<String>,
    pub collation_name: Option<String>,
    pub extra: String,
    pub column_comment: String,
    /// `SRS_ID` (8.0 and later), NULL before.
    pub srs_id: Option<i64>,
}

/// `information_schema.STATISTICS`: one row per part of an index.
#[derive(Clone, Debug, FromRow)]
pub(crate) struct Statistic {
    pub table_schema: String,
    pub table_name: String,
    pub index_name: String,
    pub seq_in_index: i64,
    pub non_unique: i64,
    pub column_name: Option<String>,
    pub collation: Option<String>,
    pub sub_part: Option<i64>,
    pub index_type: String,
    pub index_comment: String,
    /// `YES` or `NO` (8.0 and later), NULL before.
    pub is_visible: Option<String>,
    /// `EXPRESSION` (8.0.13 and later), NULL before.
    pub expression: Option<String>,
}

/// `information_schema.KEY_COLUMN_USAGE` joined to `REFERENTIAL_CONSTRAINTS`: one row per column of a foreign key.
#[derive(Clone, Debug, FromRow)]
pub(crate) struct ForeignKeyColumn {
    pub table_schema: String,
    pub table_name: String,
    pub constraint_name: String,
    pub ordinal_position: i64,
    pub column_name: String,
    pub unique_constraint_schema: String,
    pub referenced_table_name: String,
    pub referenced_column_name: String,
    pub update_rule: String,
    pub delete_rule: String,
}

/// `information_schema.CHECK_CONSTRAINTS` joined to `TABLE_CONSTRAINTS` (8.0.16 and later).
#[derive(Clone, Debug, FromRow)]
pub(crate) struct CheckConstraint {
    pub table_schema: String,
    pub table_name: String,
    pub constraint_name: String,
    pub enforced: bool,
}

/// `information_schema.PARTITIONS`, of partitioned tables.
#[derive(Clone, Debug, FromRow)]
pub(crate) struct Partition {
    pub table_schema: String,
    pub table_name: String,
    pub partition_name: String,
    pub subpartition_name: Option<String>,
    pub partition_ordinal_position: i64,
    pub subpartition_ordinal_position: Option<i64>,
    pub partition_method: String,
    pub subpartition_method: Option<String>,
    pub partition_expression: Option<String>,
    pub subpartition_expression: Option<String>,
    pub partition_description: Option<String>,
    pub partition_comment: String,
}

/// `information_schema.VIEWS`.
#[derive(Clone, Debug, FromRow)]
pub(crate) struct View {
    pub table_schema: String,
    pub table_name: String,
    pub definer: String,
    pub security_type: String,
    pub check_option: String,
    pub character_set_client: String,
    pub collation_connection: String,
    /// `VIEW_DEFINITION`, every name qualified by its database (seen on a live 5.7, 2026-12-01): for the inventory's
    /// needs, never stored (the definition stored is `SHOW CREATE VIEW`'s).
    pub view_definition: Option<String>,
}

/// `information_schema.VIEW_TABLE_USAGE` (8.0.13 and later).
#[derive(Clone, Debug, FromRow)]
pub(crate) struct ViewTableUsage {
    pub view_schema: String,
    pub view_name: String,
    pub table_schema: String,
    pub table_name: String,
}

/// `information_schema.ROUTINES`.
#[derive(Clone, Debug, FromRow)]
pub(crate) struct Routine {
    pub routine_schema: String,
    pub routine_name: String,
    pub routine_type: String,
    pub is_deterministic: bool,
    pub sql_data_access: String,
    pub security_type: String,
    pub definer: String,
    pub external_language: Option<String>,
    pub sql_mode: String,
    pub routine_comment: String,
    pub character_set_client: String,
    pub collation_connection: String,
    pub database_collation: String,
    /// `ROUTINE_DEFINITION`: NULL where the account may not read it; for the inventory's needs and the rights step,
    /// never stored (the body stored is `SHOW CREATE`'s).
    pub routine_definition: Option<String>,
}

/// `information_schema.PARAMETERS`, of routines' parameters (not a function's return).
#[derive(Clone, Debug, FromRow)]
pub(crate) struct Parameter {
    pub specific_schema: String,
    pub specific_name: String,
    pub routine_type: String,
    pub ordinal_position: i64,
    pub parameter_mode: Option<String>,
    pub parameter_name: Option<String>,
    pub dtd_identifier: String,
}

/// `information_schema.TRIGGERS`.
#[derive(Clone, Debug, FromRow)]
pub(crate) struct Trigger {
    pub trigger_schema: String,
    pub trigger_name: String,
    pub event_object_table: String,
    pub action_timing: String,
    pub event_manipulation: String,
    pub action_order: i64,
    pub action_statement: String,
    pub definer: String,
    pub sql_mode: String,
    pub character_set_client: String,
    pub collation_connection: String,
    pub database_collation: String,
}

/// `information_schema.EVENTS`: its times are the server's text (quirk event-times).
#[derive(Clone, Debug, FromRow)]
pub(crate) struct Event {
    pub event_schema: String,
    pub event_name: String,
    pub execute_at: Option<String>,
    pub interval_value: Option<String>,
    pub interval_field: Option<String>,
    pub starts: Option<String>,
    pub ends: Option<String>,
    pub status: String,
    pub on_completion: String,
    pub event_definition: String,
    pub event_comment: String,
    pub definer: String,
    pub time_zone: String,
    pub sql_mode: String,
    pub character_set_client: String,
    pub collation_connection: String,
    pub database_collation: String,
}

/// `information_schema.LIBRARIES` (9.7).
#[derive(Clone, Debug, FromRow)]
pub(crate) struct Library {
    pub library_schema: String,
    pub library_name: String,
    pub language: String,
    pub library_definition: String,
    pub sql_mode: String,
    pub library_comment: Option<String>,
}

/// `information_schema.ROUTINE_LIBRARIES` (9.7).
#[derive(Clone, Debug, FromRow)]
pub(crate) struct RoutineLibrary {
    pub routine_schema: String,
    pub routine_name: String,
    pub routine_type: String,
    pub library_schema: String,
    pub library_name: String,
}

/// `information_schema.INNODB_TABLESPACES` (8.0) or `INNODB_SYS_TABLESPACES` (5.7) joined to `FILES`: a general
/// tablespace.
#[derive(Clone, Debug, FromRow)]
pub(crate) struct Tablespace {
    pub name: String,
    pub file_name: String,
    /// `Y` or `N` (8.0), NULL before.
    pub encryption: Option<String>,
    /// `AUTOEXTEND_SIZE` (8.0), NULL before.
    pub autoextend_size: Option<i64>,
}

/// `information_schema.ST_SPATIAL_REFERENCE_SYSTEMS` (8.0 and later), made on the server.
#[derive(Clone, Debug, FromRow)]
pub(crate) struct SpatialReferenceSystem {
    pub srs_name: String,
    pub srs_id: i64,
    pub organization: Option<String>,
    pub organization_coordsys_id: Option<i64>,
    pub definition: String,
    pub description: Option<String>,
}

/// `information_schema.RESOURCE_GROUPS` (8.0 and later), made on the server.
#[derive(Clone, Debug, FromRow)]
pub(crate) struct ResourceGroup {
    pub resource_group_name: String,
    pub resource_group_type: String,
    pub resource_group_enabled: bool,
    /// `VCPU_IDS` cast to a string.
    pub vcpu_ids: Option<String>,
    pub thread_priority: i64,
}

/// `information_schema.COMPRESSION_DICTIONARY` (Percona 8.0 and later) or `XTRADB_ZIP_DICT` (Percona 5.7).
#[derive(Clone, Debug, FromRow)]
pub(crate) struct CompressionDictionary {
    pub name: String,
    pub data: String,
}

/// `information_schema.USER_PRIVILEGES`.
#[derive(Clone, Debug, FromRow)]
pub(crate) struct UserPrivilege {
    pub grantee: String,
    pub privilege_type: String,
    pub is_grantable: bool,
}

/// `information_schema.SCHEMA_PRIVILEGES`.
#[derive(Clone, Debug, FromRow)]
pub(crate) struct SchemaPrivilege {
    pub grantee: String,
    pub table_schema: String,
    pub privilege_type: String,
    pub is_grantable: bool,
}

/// `information_schema.TABLE_PRIVILEGES`.
#[derive(Clone, Debug, FromRow)]
pub(crate) struct TablePrivilege {
    pub grantee: String,
    pub table_schema: String,
    pub table_name: String,
    pub privilege_type: String,
    pub is_grantable: bool,
}

/// `information_schema.COLUMN_PRIVILEGES`, in the order the server gives them.
#[derive(Clone, Debug, FromRow)]
pub(crate) struct ColumnPrivilege {
    pub grantee: String,
    pub table_schema: String,
    pub table_name: String,
    pub column_name: String,
    pub privilege_type: String,
    pub is_grantable: bool,
}

/// `mysql.user`: the accounts and roles, by name.
#[derive(Clone, Debug, FromRow)]
pub(crate) struct UserAccount {
    pub user: String,
    pub host: String,
    /// Locked, its password expired and no hash: what `CREATE ROLE` makes, read from the columns `SHOW CREATE USER`
    /// prints those from (`account_locked`, `password_expired`, `authentication_string`: the grant tables of the
    /// manual; seen on a live Percona Server 8.0, 2026-12-01), so a role is told from an account before `SHOW CREATE
    /// USER` is asked, as [`crate::show_create_parser::AccountShow::is_role`] tells it after.
    pub role_like: bool,
}

/// `mysql.role_edges` (8.0 and later).
#[derive(Clone, Debug, FromRow)]
pub(crate) struct RoleEdge {
    pub from_user: String,
    pub from_host: String,
    pub to_user: String,
    pub to_host: String,
    pub with_admin_option: bool,
}

/// `mysql.default_roles` (8.0 and later).
#[derive(Clone, Debug, FromRow)]
pub(crate) struct DefaultRole {
    pub user: String,
    pub host: String,
    pub default_role_user: String,
    pub default_role_host: String,
}

/// `mysql.procs_priv`: its `Proc_priv` is a set such as `Execute,Alter Routine,Grant`.
#[derive(Clone, Debug, FromRow)]
pub(crate) struct ProcPriv {
    pub host: String,
    pub db: String,
    pub user: String,
    pub routine_name: String,
    pub routine_type: String,
    pub proc_priv: String,
}

/// `mysql.proxies_priv`: the account `user`@`host` may act as `proxied_user`@`proxied_host`.
#[derive(Clone, Debug, FromRow)]
pub(crate) struct ProxyPriv {
    pub host: String,
    pub user: String,
    pub proxied_host: String,
    pub proxied_user: String,
    pub with_grant: bool,
}

/// `mysql.servers`, never its password.
#[derive(Clone, Debug, FromRow)]
pub(crate) struct Server {
    pub server_name: String,
    pub host: String,
    pub db: String,
    pub username: String,
    pub port: i64,
    pub socket: String,
    pub wrapper: String,
    pub owner: String,
}

/// `mysql.func`: a loadable function.
#[derive(Clone, Debug, FromRow)]
pub(crate) struct LoadableFunction {
    pub name: String,
    pub ret: i64,
    pub dl: String,
    pub aggregate: bool,
}

/// `mysql.component` (8.0 and later).
#[derive(Clone, Debug, FromRow)]
pub(crate) struct Component {
    pub component_urn: String,
}

/// Everything read from a server: every source of this file, and what only `SHOW CREATE` says.
#[derive(Debug, Default)]
pub(crate) struct Catalog {
    pub schemata: Vec<Schemata>,
    pub schemata_extensions: Vec<SchemataExtension>,
    pub tables: Vec<Table>,
    pub columns: Vec<Column>,
    pub statistics: Vec<Statistic>,
    pub foreign_key_columns: Vec<ForeignKeyColumn>,
    pub check_constraints: Vec<CheckConstraint>,
    pub partitions: Vec<Partition>,
    pub views: Vec<View>,
    pub view_table_usage: Vec<ViewTableUsage>,
    /// Whether the server has `VIEW_TABLE_USAGE` (8.0.13 and later): where it has not, what a view reads is read from
    /// its definition.
    pub has_view_table_usage: bool,
    pub routines: Vec<Routine>,
    pub parameters: Vec<Parameter>,
    pub triggers: Vec<Trigger>,
    pub events: Vec<Event>,
    pub libraries: Vec<Library>,
    pub routine_libraries: Vec<RoutineLibrary>,
    pub tablespaces: Vec<Tablespace>,
    pub spatial_reference_systems: Vec<SpatialReferenceSystem>,
    pub resource_groups: Vec<ResourceGroup>,
    pub compression_dictionaries: Vec<CompressionDictionary>,
    pub user_privileges: Vec<UserPrivilege>,
    pub schema_privileges: Vec<SchemaPrivilege>,
    pub table_privileges: Vec<TablePrivilege>,
    pub column_privileges: Vec<ColumnPrivilege>,
    pub accounts: Vec<UserAccount>,
    pub role_edges: Vec<RoleEdge>,
    pub default_roles: Vec<DefaultRole>,
    pub proc_privs: Vec<ProcPriv>,
    pub proxy_privs: Vec<ProxyPriv>,
    pub servers: Vec<Server>,
    pub loadable_functions: Vec<LoadableFunction>,
    pub components: Vec<Component>,
    /// What only `SHOW CREATE` says, by object.
    pub shows: Shows,
}

// --- the queries: one per source, None where the server lacks it ----------------------------------------------------------

/// The statements that read each source; `None` where this server has no such source.
pub(crate) struct Queries {
    pub schemata: String,
    pub schemata_extensions: Option<String>,
    pub tables: String,
    pub columns: String,
    pub statistics: String,
    pub foreign_key_columns: String,
    pub check_constraints: Option<String>,
    pub partitions: String,
    pub views: String,
    pub view_table_usage: Option<String>,
    pub routines: String,
    pub parameters: String,
    pub triggers: String,
    pub events: String,
    pub libraries: Option<String>,
    pub routine_libraries: Option<String>,
    pub tablespaces: Option<String>,
    pub spatial_reference_systems: Option<String>,
    pub resource_groups: Option<String>,
    pub compression_dictionaries: Option<String>,
    pub user_privileges: String,
    pub schema_privileges: String,
    pub table_privileges: String,
    pub column_privileges: String,
    pub accounts: String,
    pub role_edges: Option<String>,
    pub default_roles: Option<String>,
    pub proc_privs: String,
    pub proxy_privs: String,
    pub servers: String,
    pub loadable_functions: String,
    pub components: Option<String>,
}

impl Queries {
    /// The statements for a server with these sources.
    pub(crate) fn for_sources(sources: &Sources) -> Queries {
        let srs = if sources.column("information_schema", "COLUMNS", "SRS_ID") {
            "SRS_ID"
        } else {
            "NULL"
        };
        let encryption = if sources.default_encryption() {
            "CAST(DEFAULT_ENCRYPTION AS CHAR)"
        } else {
            "NULL"
        };
        let visible = if sources.column("information_schema", "STATISTICS", "IS_VISIBLE") {
            "IS_VISIBLE"
        } else {
            "NULL"
        };
        let expression = if sources.column("information_schema", "STATISTICS", "EXPRESSION") {
            "EXPRESSION"
        } else {
            "NULL"
        };
        let language = if sources.column("information_schema", "ROUTINES", "EXTERNAL_LANGUAGE") {
            "EXTERNAL_LANGUAGE"
        } else {
            "NULL"
        };
        Queries {
            schemata: format!(
                "SELECT SCHEMA_NAME AS schema_name, DEFAULT_CHARACTER_SET_NAME AS default_character_set_name, \
                 DEFAULT_COLLATION_NAME AS default_collation_name, {encryption} AS default_encryption \
                 FROM information_schema.SCHEMATA WHERE SCHEMA_NAME NOT IN {SYSTEM} ORDER BY SCHEMA_NAME"
            ),
            schemata_extensions: sources.schemata_extensions().then(|| {
                format!(
                    "SELECT SCHEMA_NAME AS schema_name, OPTIONS AS options \
                     FROM information_schema.SCHEMATA_EXTENSIONS WHERE SCHEMA_NAME NOT IN {SYSTEM}"
                )
            }),
            tables: format!(
                "SELECT TABLE_SCHEMA AS table_schema, TABLE_NAME AS table_name, ENGINE AS engine, \
                 TABLE_COLLATION AS table_collation, CREATE_OPTIONS AS create_options, TABLE_COMMENT AS table_comment \
                 FROM information_schema.TABLES WHERE TABLE_SCHEMA NOT IN {SYSTEM} AND TABLE_TYPE = 'BASE TABLE' \
                 ORDER BY TABLE_SCHEMA, TABLE_NAME"
            ),
            columns: format!(
                "SELECT TABLE_SCHEMA AS table_schema, TABLE_NAME AS table_name, ORDINAL_POSITION AS ordinal_position, \
                 COLUMN_NAME AS column_name, COLUMN_DEFAULT AS column_default, IS_NULLABLE = 'YES' AS is_nullable, \
                 CAST(COLUMN_TYPE AS CHAR) AS column_type, CHARACTER_SET_NAME AS character_set_name, \
                 COLLATION_NAME AS collation_name, EXTRA AS extra, COLUMN_COMMENT AS column_comment, \
                 {srs} AS srs_id \
                 FROM information_schema.COLUMNS WHERE TABLE_SCHEMA NOT IN {SYSTEM} \
                 ORDER BY TABLE_SCHEMA, TABLE_NAME, ORDINAL_POSITION"
            ),
            statistics: format!(
                "SELECT TABLE_SCHEMA AS table_schema, TABLE_NAME AS table_name, INDEX_NAME AS index_name, \
                 SEQ_IN_INDEX AS seq_in_index, NON_UNIQUE AS non_unique, COLUMN_NAME AS column_name, \
                 COLLATION AS collation, SUB_PART AS sub_part, INDEX_TYPE AS index_type, \
                 INDEX_COMMENT AS index_comment, {visible} AS is_visible, {expression} AS expression \
                 FROM information_schema.STATISTICS WHERE TABLE_SCHEMA NOT IN {SYSTEM} \
                 ORDER BY TABLE_SCHEMA, TABLE_NAME, INDEX_NAME, SEQ_IN_INDEX"
            ),
            // a unique key may share a foreign key's name on the same table: only rows that refer to a table are a
            // foreign key's
            foreign_key_columns: format!(
                "SELECT k.TABLE_SCHEMA AS table_schema, k.TABLE_NAME AS table_name, k.CONSTRAINT_NAME AS constraint_name, \
                 k.ORDINAL_POSITION AS ordinal_position, k.COLUMN_NAME AS column_name, \
                 r.UNIQUE_CONSTRAINT_SCHEMA AS unique_constraint_schema, \
                 k.REFERENCED_TABLE_NAME AS referenced_table_name, k.REFERENCED_COLUMN_NAME AS referenced_column_name, \
                 r.UPDATE_RULE AS update_rule, r.DELETE_RULE AS delete_rule \
                 FROM information_schema.KEY_COLUMN_USAGE k JOIN information_schema.REFERENTIAL_CONSTRAINTS r \
                   ON r.CONSTRAINT_SCHEMA = k.CONSTRAINT_SCHEMA AND r.CONSTRAINT_NAME = k.CONSTRAINT_NAME \
                  AND r.TABLE_NAME = k.TABLE_NAME \
                 WHERE k.REFERENCED_TABLE_NAME IS NOT NULL AND k.TABLE_SCHEMA NOT IN {SYSTEM} \
                 ORDER BY k.TABLE_SCHEMA, k.TABLE_NAME, k.CONSTRAINT_NAME, k.ORDINAL_POSITION"
            ),
            check_constraints: sources.check_constraints().then(|| {
                format!(
                    "SELECT t.TABLE_SCHEMA AS table_schema, t.TABLE_NAME AS table_name, \
                     t.CONSTRAINT_NAME AS constraint_name, t.ENFORCED = 'YES' AS enforced \
                     FROM information_schema.TABLE_CONSTRAINTS t JOIN information_schema.CHECK_CONSTRAINTS c \
                       ON c.CONSTRAINT_SCHEMA = t.CONSTRAINT_SCHEMA AND c.CONSTRAINT_NAME = t.CONSTRAINT_NAME \
                     WHERE t.CONSTRAINT_TYPE = 'CHECK' AND t.TABLE_SCHEMA NOT IN {SYSTEM} \
                     ORDER BY t.TABLE_SCHEMA, t.TABLE_NAME, t.CONSTRAINT_NAME"
                )
            }),
            partitions: format!(
                "SELECT TABLE_SCHEMA AS table_schema, TABLE_NAME AS table_name, PARTITION_NAME AS partition_name, \
                 SUBPARTITION_NAME AS subpartition_name, PARTITION_ORDINAL_POSITION AS partition_ordinal_position, \
                 SUBPARTITION_ORDINAL_POSITION AS subpartition_ordinal_position, PARTITION_METHOD AS partition_method, \
                 SUBPARTITION_METHOD AS subpartition_method, PARTITION_EXPRESSION AS partition_expression, \
                 SUBPARTITION_EXPRESSION AS subpartition_expression, PARTITION_DESCRIPTION AS partition_description, \
                 PARTITION_COMMENT AS partition_comment \
                 FROM information_schema.PARTITIONS WHERE TABLE_SCHEMA NOT IN {SYSTEM} AND PARTITION_NAME IS NOT NULL \
                 ORDER BY TABLE_SCHEMA, TABLE_NAME, PARTITION_ORDINAL_POSITION, SUBPARTITION_ORDINAL_POSITION"
            ),
            views: format!(
                "SELECT TABLE_SCHEMA AS table_schema, TABLE_NAME AS table_name, DEFINER AS definer, \
                 SECURITY_TYPE AS security_type, CHECK_OPTION AS check_option, \
                 CHARACTER_SET_CLIENT AS character_set_client, COLLATION_CONNECTION AS collation_connection, \
                 VIEW_DEFINITION AS view_definition \
                 FROM information_schema.VIEWS WHERE TABLE_SCHEMA NOT IN {SYSTEM} ORDER BY TABLE_SCHEMA, TABLE_NAME"
            ),
            view_table_usage: sources.view_table_usage().then(|| {
                format!(
                    "SELECT VIEW_SCHEMA AS view_schema, VIEW_NAME AS view_name, TABLE_SCHEMA AS table_schema, \
                     TABLE_NAME AS table_name FROM information_schema.VIEW_TABLE_USAGE \
                     WHERE VIEW_SCHEMA NOT IN {SYSTEM} ORDER BY VIEW_SCHEMA, VIEW_NAME, TABLE_SCHEMA, TABLE_NAME"
                )
            }),
            routines: format!(
                "SELECT ROUTINE_SCHEMA AS routine_schema, ROUTINE_NAME AS routine_name, ROUTINE_TYPE AS routine_type, \
                 IS_DETERMINISTIC = 'YES' AS is_deterministic, SQL_DATA_ACCESS AS sql_data_access, \
                 SECURITY_TYPE AS security_type, DEFINER AS definer, {language} AS external_language, \
                 SQL_MODE AS sql_mode, ROUTINE_COMMENT AS routine_comment, \
                 CHARACTER_SET_CLIENT AS character_set_client, COLLATION_CONNECTION AS collation_connection, \
                 DATABASE_COLLATION AS database_collation, ROUTINE_DEFINITION AS routine_definition \
                 FROM information_schema.ROUTINES WHERE ROUTINE_SCHEMA NOT IN {SYSTEM} \
                 ORDER BY ROUTINE_SCHEMA, ROUTINE_TYPE, ROUTINE_NAME"
            ),
            parameters: format!(
                "SELECT SPECIFIC_SCHEMA AS specific_schema, SPECIFIC_NAME AS specific_name, \
                 ROUTINE_TYPE AS routine_type, ORDINAL_POSITION AS ordinal_position, \
                 PARAMETER_MODE AS parameter_mode, PARAMETER_NAME AS parameter_name, \
                 DTD_IDENTIFIER AS dtd_identifier FROM information_schema.PARAMETERS \
                 WHERE SPECIFIC_SCHEMA NOT IN {SYSTEM} AND ORDINAL_POSITION > 0 \
                 ORDER BY SPECIFIC_SCHEMA, ROUTINE_TYPE, SPECIFIC_NAME, ORDINAL_POSITION"
            ),
            triggers: format!(
                "SELECT TRIGGER_SCHEMA AS trigger_schema, TRIGGER_NAME AS trigger_name, \
                 EVENT_OBJECT_TABLE AS event_object_table, ACTION_TIMING AS action_timing, \
                 EVENT_MANIPULATION AS event_manipulation, ACTION_ORDER AS action_order, \
                 ACTION_STATEMENT AS action_statement, DEFINER AS definer, SQL_MODE AS sql_mode, \
                 CHARACTER_SET_CLIENT AS character_set_client, COLLATION_CONNECTION AS collation_connection, \
                 DATABASE_COLLATION AS database_collation FROM information_schema.TRIGGERS \
                 WHERE TRIGGER_SCHEMA NOT IN {SYSTEM} ORDER BY TRIGGER_SCHEMA, TRIGGER_NAME"
            ),
            events: format!(
                "SELECT EVENT_SCHEMA AS event_schema, EVENT_NAME AS event_name, \
                 CAST(EXECUTE_AT AS CHAR) AS execute_at, CAST(INTERVAL_VALUE AS CHAR) AS interval_value, \
                 CAST(INTERVAL_FIELD AS CHAR) AS interval_field, CAST(STARTS AS CHAR) AS starts, \
                 CAST(ENDS AS CHAR) AS ends, CAST(STATUS AS CHAR) AS status, ON_COMPLETION AS on_completion, \
                 EVENT_DEFINITION AS event_definition, EVENT_COMMENT AS event_comment, DEFINER AS definer, \
                 TIME_ZONE AS time_zone, SQL_MODE AS sql_mode, CHARACTER_SET_CLIENT AS character_set_client, \
                 COLLATION_CONNECTION AS collation_connection, DATABASE_COLLATION AS database_collation \
                 FROM information_schema.EVENTS WHERE EVENT_SCHEMA NOT IN {SYSTEM} ORDER BY EVENT_SCHEMA, EVENT_NAME"
            ),
            libraries: sources.libraries().then(|| {
                format!(
                    "SELECT LIBRARY_SCHEMA AS library_schema, LIBRARY_NAME AS library_name, `LANGUAGE` AS language, \
                     LIBRARY_DEFINITION AS library_definition, SQL_MODE AS sql_mode, LIBRARY_COMMENT AS library_comment \
                     FROM information_schema.LIBRARIES WHERE LIBRARY_SCHEMA NOT IN {SYSTEM} \
                     ORDER BY LIBRARY_SCHEMA, LIBRARY_NAME"
                )
            }),
            routine_libraries: sources.libraries().then(|| {
                format!(
                    "SELECT ROUTINE_SCHEMA AS routine_schema, ROUTINE_NAME AS routine_name, \
                     CAST(ROUTINE_TYPE AS CHAR) AS routine_type, LIBRARY_SCHEMA AS library_schema, \
                     LIBRARY_NAME AS library_name FROM information_schema.ROUTINE_LIBRARIES \
                     WHERE ROUTINE_SCHEMA NOT IN {SYSTEM} \
                     ORDER BY ROUTINE_SCHEMA, ROUTINE_NAME, LIBRARY_SCHEMA, LIBRARY_NAME"
                )
            }),
            tablespaces: if sources.table("information_schema", "INNODB_TABLESPACES") {
                Some(
                    "SELECT t.NAME AS name, f.FILE_NAME AS file_name, t.ENCRYPTION AS encryption, \
                     t.AUTOEXTEND_SIZE AS autoextend_size \
                     FROM information_schema.INNODB_TABLESPACES t JOIN information_schema.FILES f \
                       ON f.TABLESPACE_NAME = t.NAME \
                     WHERE t.SPACE_TYPE = 'General' AND t.NAME <> 'mysql' ORDER BY t.NAME"
                        .to_string(),
                )
            } else if sources.table("information_schema", "INNODB_SYS_TABLESPACES") {
                Some(
                    "SELECT t.NAME AS name, f.FILE_NAME AS file_name, NULL AS encryption, NULL AS autoextend_size \
                     FROM information_schema.INNODB_SYS_TABLESPACES t JOIN information_schema.FILES f \
                       ON f.TABLESPACE_NAME = t.NAME \
                     WHERE t.SPACE_TYPE = 'General' ORDER BY t.NAME"
                        .to_string(),
                )
            } else {
                None
            },
            // user-defined systems only: MySQL ships the rest
            spatial_reference_systems: sources.spatial_reference_systems().then(|| {
                "SELECT SRS_NAME AS srs_name, SRS_ID AS srs_id, ORGANIZATION AS organization, \
                 ORGANIZATION_COORDSYS_ID AS organization_coordsys_id, DEFINITION AS definition, \
                 DESCRIPTION AS description FROM information_schema.ST_SPATIAL_REFERENCE_SYSTEMS \
                 WHERE SRS_ID BETWEEN 32768 AND 59999999 OR SRS_ID BETWEEN 70000000 AND 1999999999 \
                    OR SRS_ID >= 2147483648 ORDER BY SRS_ID"
                    .to_string()
            }),
            resource_groups: sources.resource_groups().then(|| {
                "SELECT RESOURCE_GROUP_NAME AS resource_group_name, CAST(RESOURCE_GROUP_TYPE AS CHAR) AS resource_group_type, \
                 RESOURCE_GROUP_ENABLED AS resource_group_enabled, CAST(VCPU_IDS AS CHAR) AS vcpu_ids, \
                 THREAD_PRIORITY AS thread_priority FROM information_schema.RESOURCE_GROUPS \
                 WHERE RESOURCE_GROUP_NAME NOT IN ('USR_default', 'SYS_default') ORDER BY RESOURCE_GROUP_NAME"
                    .to_string()
            }),
            compression_dictionaries: if sources.table("information_schema", "COMPRESSION_DICTIONARY") {
                Some(
                    "SELECT DICT_NAME AS name, CAST(DICT_DATA AS CHAR) AS data \
                     FROM information_schema.COMPRESSION_DICTIONARY ORDER BY DICT_NAME"
                        .to_string(),
                )
            } else if sources.table("information_schema", "XTRADB_ZIP_DICT") {
                Some(
                    "SELECT name AS name, CAST(zip_dict AS CHAR) AS data \
                     FROM information_schema.XTRADB_ZIP_DICT ORDER BY name"
                        .to_string(),
                )
            } else {
                None
            },
            user_privileges: "SELECT GRANTEE AS grantee, PRIVILEGE_TYPE AS privilege_type, \
                IS_GRANTABLE = 'YES' AS is_grantable FROM information_schema.USER_PRIVILEGES \
                ORDER BY GRANTEE, PRIVILEGE_TYPE"
                .to_string(),
            schema_privileges: "SELECT GRANTEE AS grantee, TABLE_SCHEMA AS table_schema, PRIVILEGE_TYPE AS privilege_type, \
                IS_GRANTABLE = 'YES' AS is_grantable FROM information_schema.SCHEMA_PRIVILEGES \
                ORDER BY GRANTEE, TABLE_SCHEMA, PRIVILEGE_TYPE"
                .to_string(),
            table_privileges: "SELECT GRANTEE AS grantee, TABLE_SCHEMA AS table_schema, TABLE_NAME AS table_name, \
                PRIVILEGE_TYPE AS privilege_type, IS_GRANTABLE = 'YES' AS is_grantable \
                FROM information_schema.TABLE_PRIVILEGES ORDER BY GRANTEE, TABLE_SCHEMA, TABLE_NAME, PRIVILEGE_TYPE"
                .to_string(),
            // in the order the server gives them: 5.7 prints a grant's columns in its own order (quirk grant-column-order)
            column_privileges: "SELECT GRANTEE AS grantee, TABLE_SCHEMA AS table_schema, TABLE_NAME AS table_name, \
                COLUMN_NAME AS column_name, PRIVILEGE_TYPE AS privilege_type, IS_GRANTABLE = 'YES' AS is_grantable \
                FROM information_schema.COLUMN_PRIVILEGES"
                .to_string(),
            accounts: format!(
                "SELECT User AS user, Host AS host, \
                 (account_locked = 'Y' AND password_expired = 'Y' AND authentication_string = '') AS role_like \
                 FROM mysql.user WHERE NOT {SYSTEM_ACCOUNTS} ORDER BY User, Host"
            ),
            role_edges: sources.roles().then(|| {
                "SELECT FROM_USER AS from_user, FROM_HOST AS from_host, TO_USER AS to_user, TO_HOST AS to_host, \
                 WITH_ADMIN_OPTION = 'Y' AS with_admin_option FROM mysql.role_edges \
                 ORDER BY TO_USER, TO_HOST, FROM_USER, FROM_HOST"
                    .to_string()
            }),
            default_roles: sources.roles().then(|| {
                "SELECT USER AS user, HOST AS host, DEFAULT_ROLE_USER AS default_role_user, \
                 DEFAULT_ROLE_HOST AS default_role_host FROM mysql.default_roles"
                    .to_string()
            }),
            proc_privs: "SELECT Host AS host, Db AS db, User AS user, Routine_name AS routine_name, \
                CAST(Routine_type AS CHAR) AS routine_type, CAST(Proc_priv AS CHAR) AS proc_priv \
                FROM mysql.procs_priv ORDER BY User, Host, Db, Routine_name"
                .to_string(),
            proxy_privs: "SELECT Host AS host, User AS user, Proxied_host AS proxied_host, Proxied_user AS proxied_user, \
                With_grant AS with_grant FROM mysql.proxies_priv ORDER BY User, Host, Proxied_user, Proxied_host"
                .to_string(),
            servers: "SELECT Server_name AS server_name, Host AS host, Db AS db, Username AS username, Port AS port, \
                Socket AS socket, Wrapper AS wrapper, Owner AS owner FROM mysql.servers ORDER BY Server_name"
                .to_string(),
            loadable_functions: "SELECT name AS name, ret AS ret, dl AS dl, `type` = 'aggregate' AS aggregate \
                FROM mysql.func ORDER BY name"
                .to_string(),
            components: sources.components().then(|| {
                format!(
                    "SELECT component_urn AS component_urn FROM mysql.component \
                     WHERE component_urn NOT IN {SYSTEM_COMPONENTS} ORDER BY component_urn"
                )
            }),
        }
    }
}
