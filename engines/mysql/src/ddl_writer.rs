//! From a design to SQL: the SQL a MySQL server of the design's version loads, in an order that follows what the server
//! checks when each statement runs (lesson order-by-real-dependencies):
//!
//! 1. the session: `SET NAMES utf8mb4`, foreign key and unique checks off, a plain SQL mode;
//! 2. every database, then the server's objects tables need (tablespaces, spatial reference systems, compression
//!    dictionaries, servers, loadable functions, resource groups);
//! 3. every table (a MERGE table after the tables it unites), each preceded by `USE` of its database, then foreign key
//!    checks on;
//! 4. under `DELIMITER $sf_end$`: libraries, procedures and functions, each preceded by `USE` and its own session;
//! 5. views in dependency order, after the routines, because `CREATE VIEW` checks that every function it calls exists
//!    while a routine's body is not checked until it runs;
//! 6. under `DELIMITER $sf_end$` again: triggers (each `FOLLOWS` the one before it in its group) and events;
//! 7. accounts and roles with their hashes, role grants, privileges, default roles, components (a component may hold
//!    accounts to rules an account made without a password breaks);
//! 8. `ALTER DATABASE ... READ ONLY = 1` where so, last, since a read-only database refuses every `CREATE` in it.
//!
//! A string written inside a program's own session is written as that session's SQL mode reads it. A value a statement
//! needs that the design lacks is an error naming the object, never a placeholder.

use std::cell::RefCell;
use std::collections::{BTreeMap, HashMap, HashSet};
use std::fmt::Write as _;
use std::sync::LazyLock;

use regex::Regex;
use schema_forge_engine::EngineError;
use uuid::Uuid;

use crate::design_loader::Design;
use crate::sql_quoting;
use crate::store_rows::{MysqlAccountRow, MysqlColumnRow, MysqlPartitionRow, ObjectRow};

/// The statement delimiter of the blocks that hold programs: a program's body holds `;`, and may hold `$$`.
const END: &str = "$sf_end$";

/// The SQL mode of the script, between programs.
const SCRIPT_SQL_MODE: &str = "NO_ENGINE_SUBSTITUTION";

fn fail(message: impl Into<String>) -> EngineError {
    EngineError::Source(message.into())
}

/// A hex literal as MySQL writes a binary value: `0x6162`.
fn is_hex_literal(text: &str) -> bool {
    static HEX: LazyLock<Regex> =
        LazyLock::new(|| Regex::new(r"^0x[0-9A-Fa-f]+$").expect("a pattern written in the source"));
    HEX.is_match(text)
}

/// Whether the session's SQL mode makes a backslash an ordinary character.
fn no_backslash_escapes(sql_mode: &str) -> bool {
    sql_mode.split(',').any(|m| m.trim() == "NO_BACKSLASH_ESCAPES")
}

/// A string literal as a session of this SQL mode reads it.
fn literal_in(value: &str, sql_mode: &str) -> String {
    if no_backslash_escapes(sql_mode) {
        sql_quoting::string_no_backslash(value)
    } else {
        sql_quoting::string(value)
    }
}

/// The character set of a collation: the part of its name before the first underscore.
fn character_set_of(collation: &str) -> &str {
    collation.split('_').next().unwrap_or(collation)
}

/// The SQL of a design.
pub(crate) fn write(design: &Design) -> Result<String, EngineError> {
    Ok(write_tagged(design)?.0)
}

/// One object's statements, word for word as the whole write gives them, in their order there: the same writer, its
/// output cut at the places it marked as that object's (with the `USE` and session settings each statement is
/// written under). A grant and a default role are its grantee's. Empty for an object the write gives nothing.
pub(crate) fn write_object(design: &Design, object: Uuid) -> Result<String, EngineError> {
    let (sql, spans) = write_tagged(design)?;
    Ok(spans
        .iter()
        .filter(|s| s.object == object)
        .map(|s| &sql[s.start..s.end])
        .collect())
}

/// A stretch of the whole write that belongs to one object.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) struct Span {
    /// The object.
    pub object: Uuid,
    /// Where it starts in the write.
    pub start: usize,
    /// Where it ends.
    pub end: usize,
}

/// The SQL of a design, and every stretch of it that belongs to one object, in order. What no span covers is the
/// design's own: the session's settings, the databases, the delimiters, a read-only database closed last.
pub(crate) fn write_tagged(design: &Design) -> Result<(String, Vec<Span>), EngineError> {
    let w = Writer::new(design);
    let mut out = String::new();
    out.push_str("SET NAMES utf8mb4;\nSET FOREIGN_KEY_CHECKS = 0;\nSET UNIQUE_CHECKS = 0;\n");
    let _ = writeln!(out, "SET sql_mode = '{SCRIPT_SQL_MODE}';");
    w.databases(&mut out)?;
    w.server_objects(&mut out)?;
    w.tables(&mut out)?;
    out.push_str("SET FOREIGN_KEY_CHECKS = 1;\n");
    w.routines(&mut out)?;
    w.views(&mut out)?;
    w.triggers_and_events(&mut out)?;
    w.accounts(&mut out)?;
    w.components(&mut out)?;
    w.read_only(&mut out);
    out.push_str("SET UNIQUE_CHECKS = 1;\n");
    Ok((out, w.spans.into_inner()))
}

struct Writer<'a> {
    d: &'a Design,
    /// A database's name, by its namespace's id.
    database: HashMap<Uuid, &'a str>,
    /// The stretches of the output written for each object, in order (`write_object`).
    spans: RefCell<Vec<Span>>,
}

impl<'a> Writer<'a> {
    fn new(d: &'a Design) -> Writer<'a> {
        let database = d
            .maps
            .databases
            .iter()
            .map(|&i| (d.rows.namespaces[i].id, d.rows.namespaces[i].name.as_str()))
            .collect();
        Writer {
            d,
            database,
            spans: RefCell::new(Vec::new()),
        }
    }

    /// Marks what was written since `start` as the object's.
    fn tag(&self, object: Uuid, start: usize, out: &str) {
        if out.len() > start {
            self.spans.borrow_mut().push(Span {
                object,
                start,
                end: out.len(),
            });
        }
    }

    /// The objects of a kind, database by database in their order, then the server's own.
    fn objects_of(&self, kind: &str) -> Vec<&'a ObjectRow> {
        let mut out = Vec::new();
        let namespaces: Vec<Uuid> = self
            .d
            .maps
            .databases
            .iter()
            .map(|&i| self.d.rows.namespaces[i].id)
            .chain(self.d.maps.server.map(|s| self.d.rows.namespaces[s].id))
            .collect();
        for ns in namespaces {
            if let Some(list) = self.d.maps.objects_in.get(&ns) {
                out.extend(list.iter().map(|&i| &self.d.rows.objects[i]).filter(|o| o.kind == kind));
            }
        }
        out
    }

    fn database_of(&self, o: &ObjectRow) -> Result<&'a str, EngineError> {
        self.database
            .get(&o.namespace)
            .copied()
            .ok_or_else(|| fail(format!("{} {}: not in a database", o.kind, o.name)))
    }

    fn object(&self, id: Uuid) -> Option<&'a ObjectRow> {
        self.d.maps.object.get(&id).map(|&i| &self.d.rows.objects[i])
    }

    /// `` `db`.`name` `` for a table or view.
    fn qualified(&self, o: &ObjectRow) -> Result<String, EngineError> {
        Ok(format!(
            "{}.{}",
            sql_quoting::ident(self.database_of(o)?),
            sql_quoting::ident(&o.name)
        ))
    }

    // --- databases and the server's own objects ------------------------------------------------------------------

    fn databases(&self, out: &mut String) -> Result<(), EngineError> {
        for &i in &self.d.maps.databases {
            let ns = &self.d.rows.namespaces[i];
            let row = self
                .d
                .maps
                .mysql_database
                .get(&ns.id)
                .map(|&j| &self.d.rows.mysql_databases[j])
                .ok_or_else(|| fail(format!("database {}: no engine_mysql.databases row", ns.name)))?;
            let _ = write!(
                out,
                "CREATE DATABASE {} CHARACTER SET {} COLLATE {}",
                sql_quoting::ident(&ns.name),
                row.character_set,
                row.collation
            );
            if let Some(encryption) = row.encryption {
                let _ = write!(out, " DEFAULT ENCRYPTION = '{}'", if encryption { "Y" } else { "N" });
            }
            out.push_str(";\n");
        }
        Ok(())
    }

    fn server_objects(&self, out: &mut String) -> Result<(), EngineError> {
        let r = &self.d.rows;
        let m = &self.d.maps;
        for o in self.objects_of("tablespace") {
            let start = out.len();
            let t = m
                .mysql_tablespace
                .get(&o.id)
                .map(|&j| &r.mysql_tablespaces[j])
                .ok_or_else(|| fail(format!("tablespace {}: no row of its own", o.name)))?;
            let _ = write!(
                out,
                "CREATE TABLESPACE {} ADD DATAFILE {}",
                sql_quoting::ident(&o.name),
                sql_quoting::string(&t.file_name)
            );
            if let Some(size) = &t.autoextend_size {
                let _ = write!(out, " AUTOEXTEND_SIZE = {size}");
            }
            if let Some(encryption) = t.encryption {
                let _ = write!(out, " ENCRYPTION = '{}'", if encryption { "Y" } else { "N" });
            }
            let _ = writeln!(out, " ENGINE = {};", t.engine);
            self.tag(o.id, start, out);
        }
        for o in self.objects_of("spatial_reference_system") {
            let start = out.len();
            let s = m
                .mysql_spatial_reference_system
                .get(&o.id)
                .map(|&j| &r.mysql_spatial_reference_systems[j])
                .ok_or_else(|| fail(format!("spatial reference system {}: no row of its own", o.name)))?;
            let _ = write!(
                out,
                "CREATE SPATIAL REFERENCE SYSTEM {} NAME {}",
                s.srs_id,
                sql_quoting::string(&o.name)
            );
            if let Some(organization) = &s.organization {
                let _ = write!(out, " ORGANIZATION {}", sql_quoting::string(organization));
                if let Some(id) = s.organization_coordsys_id {
                    let _ = write!(out, " IDENTIFIED BY {id}");
                }
            }
            let _ = write!(out, " DEFINITION {}", sql_quoting::string(&s.definition));
            if let Some(description) = &s.description {
                let _ = write!(out, " DESCRIPTION {}", sql_quoting::string(description));
            }
            out.push_str(";\n");
            self.tag(o.id, start, out);
        }
        for o in self.objects_of("compression_dictionary") {
            let start = out.len();
            let c = m
                .mysql_compression_dictionary
                .get(&o.id)
                .map(|&j| &r.mysql_compression_dictionaries[j])
                .ok_or_else(|| fail(format!("compression dictionary {}: no row of its own", o.name)))?;
            let _ = writeln!(
                out,
                "CREATE COMPRESSION_DICTIONARY {} ({});",
                sql_quoting::ident(&o.name),
                sql_quoting::string(&c.data)
            );
            self.tag(o.id, start, out);
        }
        for o in self.objects_of("server") {
            let start = out.len();
            let s = m
                .mysql_server
                .get(&o.id)
                .map(|&j| &r.mysql_servers[j])
                .ok_or_else(|| fail(format!("server {}: no row of its own", o.name)))?;
            let mut options = Vec::new();
            if let Some(host) = &s.host {
                options.push(format!("HOST {}", sql_quoting::string(host)));
            }
            if let Some(database) = &s.database_name {
                options.push(format!("DATABASE {}", sql_quoting::string(database)));
            }
            if let Some(user) = &s.user_name {
                options.push(format!("USER {}", sql_quoting::string(user)));
            }
            if let Some(port) = s.port {
                options.push(format!("PORT {port}"));
            }
            if let Some(socket) = &s.socket {
                options.push(format!("SOCKET {}", sql_quoting::string(socket)));
            }
            if let Some(owner) = &s.owner {
                options.push(format!("OWNER {}", sql_quoting::string(owner)));
            }
            if options.is_empty() {
                return Err(fail(format!(
                    "server {}: no host, database, user, port, socket or owner: CREATE SERVER needs one",
                    o.name
                )));
            }
            let _ = writeln!(
                out,
                "CREATE SERVER {} FOREIGN DATA WRAPPER {} OPTIONS ({});",
                sql_quoting::ident(&o.name),
                s.wrapper,
                options.join(", ")
            );
            self.tag(o.id, start, out);
        }
        for o in self.objects_of("loadable_function") {
            let start = out.len();
            let f = m
                .mysql_loadable_function
                .get(&o.id)
                .map(|&j| &r.mysql_loadable_functions[j])
                .ok_or_else(|| fail(format!("loadable function {}: no row of its own", o.name)))?;
            let _ = writeln!(
                out,
                "CREATE {}FUNCTION {} RETURNS {} SONAME {};",
                if f.aggregate { "AGGREGATE " } else { "" },
                sql_quoting::ident(&o.name),
                f.returns,
                sql_quoting::string(&f.library)
            );
            self.tag(o.id, start, out);
        }
        for o in self.objects_of("resource_group") {
            let start = out.len();
            let g = m
                .mysql_resource_group
                .get(&o.id)
                .map(|&j| &r.mysql_resource_groups[j])
                .ok_or_else(|| fail(format!("resource group {}: no row of its own", o.name)))?;
            let _ = write!(
                out,
                "CREATE RESOURCE GROUP {} TYPE = {}",
                sql_quoting::ident(&o.name),
                g.r#type
            );
            if let Some(vcpus) = &g.vcpus {
                let _ = write!(out, " VCPU = {vcpus}");
            }
            let _ = writeln!(
                out,
                " THREAD_PRIORITY = {} {};",
                g.thread_priority,
                if g.enabled { "ENABLE" } else { "DISABLE" }
            );
            self.tag(o.id, start, out);
        }
        Ok(())
    }

    // --- tables --------------------------------------------------------------------------------------------------

    fn tables(&self, out: &mut String) -> Result<(), EngineError> {
        let tables = self.objects_of("table");
        // a MERGE table is made after the tables it unites
        let (merge, plain): (Vec<&ObjectRow>, Vec<&ObjectRow>) = tables.into_iter().partition(|o| {
            self.d
                .maps
                .dependencies_of
                .get(&o.id)
                .is_some_and(|l| l.iter().any(|&i| self.d.rows.dependencies[i].r#as == "union"))
        });
        for o in plain.into_iter().chain(merge) {
            let start = out.len();
            let _ = writeln!(out, "USE {};", sql_quoting::ident(self.database_of(o)?));
            out.push_str(&self.table(o)?);
            out.push_str(";\n");
            self.tag(o.id, start, out);
        }
        Ok(())
    }

    fn table(&self, o: &ObjectRow) -> Result<String, EngineError> {
        let r = &self.d.rows;
        let m = &self.d.maps;
        let what = format!("table {}.{}", self.database_of(o)?, o.name);
        let t = m
            .mysql_table
            .get(&o.id)
            .map(|&j| &r.mysql_tables[j])
            .ok_or_else(|| fail(format!("{what}: no engine_mysql.tables row")))?;
        let mut items: Vec<String> = Vec::new();
        for &c in m.columns_of.get(&o.id).map_or(&[][..], Vec::as_slice) {
            items.push(self.column(&what, &r.columns[c])?);
        }
        for &i in m.indexes_of.get(&o.id).map_or(&[][..], Vec::as_slice) {
            items.push(self.index(&what, i)?);
        }
        for &k in m.constraints_of.get(&o.id).map_or(&[][..], Vec::as_slice) {
            let c = &r.constraints[k];
            match c.kind.as_str() {
                "foreign" => items.push(self.foreign_key(&what, k)?),
                "check" => {
                    let name = c
                        .name
                        .as_deref()
                        .ok_or_else(|| fail(format!("{what}: a check without its name")))?;
                    let expression = c
                        .expression
                        .as_deref()
                        .ok_or_else(|| fail(format!("{what}: the check {name} has no expression")))?;
                    items.push(format!(
                        "  CONSTRAINT {} CHECK ({expression}){}",
                        sql_quoting::ident(name),
                        if c.enforced { "" } else { " NOT ENFORCED" }
                    ));
                }
                _ => {}
            }
        }
        let mut sql = format!(
            "CREATE TABLE {} (\n{}\n)",
            sql_quoting::ident(&o.name),
            items.join(",\n")
        );
        // the options
        let mut options: Vec<String> = vec![format!("ENGINE={}", t.engine)];
        if let Some(n) = t.auto_increment {
            options.push(format!("AUTO_INCREMENT={n}"));
        }
        options.push(format!("DEFAULT CHARSET={}", character_set_of(&t.collation)));
        options.push(format!("COLLATE={}", t.collation));
        if let Some(v) = &t.row_format {
            options.push(format!("ROW_FORMAT={v}"));
        }
        for (name, value) in [
            ("AVG_ROW_LENGTH", t.avg_row_length),
            ("MIN_ROWS", t.min_rows),
            ("MAX_ROWS", t.max_rows),
        ] {
            if let Some(n) = value {
                options.push(format!("{name}={n}"));
            }
        }
        if let Some(v) = &t.pack_keys {
            options.push(format!("PACK_KEYS={v}"));
        }
        for (name, value) in [("CHECKSUM", t.checksum), ("DELAY_KEY_WRITE", t.delay_key_write)] {
            if let Some(b) = value {
                options.push(format!("{name}={}", i32::from(b)));
            }
        }
        if let Some(n) = t.key_block_size {
            options.push(format!("KEY_BLOCK_SIZE={n}"));
        }
        for (name, value) in [
            ("STATS_PERSISTENT", &t.stats_persistent),
            ("STATS_AUTO_RECALC", &t.stats_auto_recalc),
            ("STATS_SAMPLE_PAGES", &t.stats_sample_pages),
        ] {
            if let Some(v) = value {
                options.push(format!("{name}={v}"));
            }
        }
        if let Some(v) = &t.compression {
            options.push(format!("COMPRESSION={}", sql_quoting::string(v)));
        }
        if let Some(b) = t.encryption {
            options.push(format!("ENCRYPTION={}", sql_quoting::string(if b { "Y" } else { "N" })));
        }
        if let Some(v) = &t.tablespace {
            options.push(format!("TABLESPACE {}", sql_quoting::ident(v)));
        }
        if let Some(v) = &t.storage {
            options.push(format!("STORAGE {v}"));
        }
        if let Some(v) = &t.data_directory {
            options.push(format!("DATA DIRECTORY={}", sql_quoting::string(v)));
        }
        if let Some(v) = &t.index_directory {
            options.push(format!("INDEX DIRECTORY={}", sql_quoting::string(v)));
        }
        if let Some(v) = &t.autoextend_size {
            options.push(format!("AUTOEXTEND_SIZE={v}"));
        }
        if let Some(v) = &t.engine_attribute {
            options.push(format!("ENGINE_ATTRIBUTE={}", sql_quoting::string(v)));
        }
        if let Some(v) = &t.secondary_engine {
            options.push(format!("SECONDARY_ENGINE={v}"));
        }
        if let Some(v) = &t.secondary_engine_attribute {
            options.push(format!("SECONDARY_ENGINE_ATTRIBUTE={}", sql_quoting::string(v)));
        }
        if let Some(v) = &t.insert_method {
            options.push(format!("INSERT_METHOD={v}"));
        }
        let union: Vec<&crate::store_rows::DependencyRow> = m
            .dependencies_of
            .get(&o.id)
            .map_or(&[][..], Vec::as_slice)
            .iter()
            .map(|&i| &r.dependencies[i])
            .filter(|d| d.r#as == "union")
            .collect();
        if !union.is_empty() {
            let mut names = Vec::new();
            let own = self.database_of(o)?;
            for d in union {
                // a table of the MERGE table's own database is named bare: the table is made after USE of its database
                match (d.uses, &d.uses_name) {
                    (Some(uses), _) => {
                        let target = self
                            .object(uses)
                            .ok_or_else(|| fail(format!("{what}: a UNION names a table the design lacks")))?;
                        names.push(if target.namespace == o.namespace {
                            sql_quoting::ident(&target.name)
                        } else {
                            self.qualified(target)?
                        });
                    }
                    // a table the read left out, by its name, as the server holds it
                    (None, Some(name)) => names.push(match d.uses_namespace.as_deref() {
                        Some(namespace) if namespace != own => {
                            format!("{}.{}", sql_quoting::ident(namespace), sql_quoting::ident(name))
                        }
                        _ => sql_quoting::ident(name),
                    }),
                    (None, None) => return Err(fail(format!("{what}: a UNION names no table"))),
                }
            }
            options.push(format!("UNION=({})", names.join(",")));
        }
        if let Some(v) = &t.connection {
            options.push(format!("CONNECTION={}", sql_quoting::string(v)));
        }
        if let Some(v) = &o.comment {
            options.push(format!("COMMENT={}", sql_quoting::string(v)));
        }
        sql.push(' ');
        sql.push_str(&options.join(" "));
        if let Some(p) = m.mysql_partitioning.get(&o.id) {
            sql.push('\n');
            sql.push_str(&self.partitioning(&what, o.id, *p)?);
        }
        Ok(sql)
    }

    fn column(&self, what: &str, c: &crate::store_rows::ColumnRow) -> Result<String, EngineError> {
        let m = self
            .d
            .maps
            .mysql_column
            .get(&c.id)
            .map(|&j| &self.d.rows.mysql_columns[j])
            .ok_or_else(|| fail(format!("{what}: the column {} has no engine_mysql.columns row", c.name)))?;
        let mut sql = format!("  {} {}", sql_quoting::ident(&c.name), c.r#type);
        if let Some(collation) = &c.collation {
            let character_set = m
                .character_set
                .as_deref()
                .unwrap_or_else(|| character_set_of(collation));
            let _ = write!(sql, " CHARACTER SET {character_set} COLLATE {collation}");
        }
        if let Some(expression) = &c.generated_expression {
            let stored = c.generated_stored.ok_or_else(|| {
                fail(format!(
                    "{what}: the generated column {} is neither stored nor virtual",
                    c.name
                ))
            })?;
            let _ = write!(
                sql,
                " GENERATED ALWAYS AS ({expression}) {}",
                if stored { "STORED" } else { "VIRTUAL" }
            );
        }
        sql.push_str(if c.nullable { " NULL" } else { " NOT NULL" });
        if c.generated_expression.is_none()
            && let Some(default) = &c.default_value
        {
            sql.push_str(&default_clause(default, m, &c.r#type));
        }
        if m.auto_increment {
            sql.push_str(" AUTO_INCREMENT");
        }
        if let Some(on_update) = &m.on_update {
            let _ = write!(sql, " ON UPDATE {on_update}");
        }
        if let Some(comment) = &c.comment {
            let _ = write!(sql, " COMMENT {}", sql_quoting::string(comment));
        }
        if m.invisible {
            sql.push_str(" INVISIBLE");
        }
        if let Some(srid) = m.srid {
            let _ = write!(sql, " SRID {srid}");
        }
        if let Some(format) = &m.column_format {
            let _ = write!(sql, " COLUMN_FORMAT {format}");
            // the dictionary by id, or, one the read left out, by its name
            let dictionary = match (m.compression_dictionary, &m.compression_dictionary_name) {
                (Some(dictionary), _) => Some(self.object(dictionary).map(|o| o.name.as_str()).ok_or_else(|| {
                    fail(format!(
                        "{what}: the column {} names a compression dictionary the design lacks",
                        c.name
                    ))
                })?),
                (None, Some(name)) => Some(name.as_str()),
                (None, None) => None,
            };
            if let Some(name) = dictionary {
                let _ = write!(sql, " WITH COMPRESSION_DICTIONARY {}", sql_quoting::ident(name));
            }
        }
        if let Some(storage) = &m.storage {
            let _ = write!(sql, " STORAGE {storage}");
        }
        if let Some(v) = &m.engine_attribute {
            let _ = write!(sql, " ENGINE_ATTRIBUTE={}", sql_quoting::string(v));
        }
        if let Some(v) = &m.secondary_engine_attribute {
            let _ = write!(sql, " SECONDARY_ENGINE_ATTRIBUTE={}", sql_quoting::string(v));
        }
        Ok(sql)
    }

    fn index(&self, what: &str, i: usize) -> Result<String, EngineError> {
        let r = &self.d.rows;
        let index = &r.indexes[i];
        let m = self
            .d
            .maps
            .mysql_index
            .get(&index.id)
            .map(|&j| &r.mysql_indexes[j])
            .ok_or_else(|| {
                fail(format!(
                    "{what}: the index {} has no engine_mysql.indexes row",
                    index.name
                ))
            })?;
        let head = if index.name == "PRIMARY" {
            "PRIMARY KEY".to_string()
        } else {
            let kind = match m.kind.as_str() {
                "fulltext" => "FULLTEXT KEY",
                "spatial" => "SPATIAL KEY",
                _ if index.unique => "UNIQUE KEY",
                _ => "KEY",
            };
            format!("{kind} {}", sql_quoting::ident(&index.name))
        };
        let mut parts = Vec::new();
        for &p in self.d.maps.parts_of.get(&index.id).map_or(&[][..], Vec::as_slice) {
            let part = &r.index_parts[p];
            let mut text = match (&part.column, &part.expression) {
                (Some(column), _) => {
                    let name = self
                        .d
                        .maps
                        .column
                        .get(column)
                        .map(|&j| r.columns[j].name.as_str())
                        .ok_or_else(|| {
                            fail(format!(
                                "{what}: the index {} names a column the design lacks",
                                index.name
                            ))
                        })?;
                    sql_quoting::ident(name)
                }
                (None, Some(expression)) => format!("({expression})"),
                (None, None) => {
                    return Err(fail(format!(
                        "{what}: a part of the index {} is neither a column nor an expression",
                        index.name
                    )));
                }
            };
            if let Some(&j) = self.d.maps.mysql_index_part.get(&part.id) {
                let _ = write!(text, "({})", r.mysql_index_parts[j].prefix_length);
            }
            if part.descending {
                text.push_str(" DESC");
            }
            parts.push(text);
        }
        let mut sql = format!("  {head} ({})", parts.join(","));
        if let Some(method) = &index.method {
            let _ = write!(sql, " USING {method}");
        }
        if let Some(n) = m.key_block_size {
            let _ = write!(sql, " KEY_BLOCK_SIZE={n}");
        }
        if let Some(parser) = &m.parser {
            let _ = write!(sql, " WITH PARSER {}", sql_quoting::ident(parser));
        }
        if let Some(comment) = &index.comment {
            let _ = write!(sql, " COMMENT {}", sql_quoting::string(comment));
        }
        if m.invisible {
            sql.push_str(" INVISIBLE");
        }
        if let Some(v) = &m.engine_attribute {
            let _ = write!(sql, " ENGINE_ATTRIBUTE={}", sql_quoting::string(v));
        }
        if let Some(v) = &m.secondary_engine_attribute {
            let _ = write!(sql, " SECONDARY_ENGINE_ATTRIBUTE={}", sql_quoting::string(v));
        }
        Ok(sql)
    }

    fn foreign_key(&self, what: &str, k: usize) -> Result<String, EngineError> {
        let r = &self.d.rows;
        let c = &r.constraints[k];
        let name = c
            .name
            .as_deref()
            .ok_or_else(|| fail(format!("{what}: a foreign key without its name")))?;
        // the table it refers to: one of the design, or one the read left out, by its name, written alike
        let target = match (c.to_object, &c.to_name) {
            (Some(t), _) => self.qualified(self.object(t).ok_or_else(|| {
                fail(format!(
                    "{what}: the foreign key {name} refers to a table the design lacks"
                ))
            })?)?,
            (None, Some(table)) => match &c.to_namespace {
                Some(namespace) => format!("{}.{}", sql_quoting::ident(namespace), sql_quoting::ident(table)),
                None => sql_quoting::ident(table),
            },
            (None, None) => return Err(fail(format!("{what}: the foreign key {name} refers to no table"))),
        };
        let (mut columns, mut referenced) = (Vec::new(), Vec::new());
        for &i in self
            .d
            .maps
            .constraint_columns_of
            .get(&c.id)
            .map_or(&[][..], Vec::as_slice)
        {
            let cc = &r.constraint_columns[i];
            let column = |id: Uuid| {
                self.d
                    .maps
                    .column
                    .get(&id)
                    .map(|&j| sql_quoting::ident(&r.columns[j].name))
                    .ok_or_else(|| {
                        fail(format!(
                            "{what}: the foreign key {name} names a column the design lacks"
                        ))
                    })
            };
            columns.push(column(cc.column)?);
            referenced.push(match (cc.to_column, &cc.to_column_name) {
                (Some(to), _) => column(to)?,
                (None, Some(to)) => sql_quoting::ident(to),
                (None, None) => {
                    return Err(fail(format!(
                        "{what}: the foreign key {name} has a column that refers to no column"
                    )));
                }
            });
        }
        let mut sql = format!(
            "  CONSTRAINT {} FOREIGN KEY ({}) REFERENCES {} ({})",
            sql_quoting::ident(name),
            columns.join(","),
            target,
            referenced.join(",")
        );
        // a rule not written reads back as RESTRICT on 5.7 and NO ACTION on 8.0 and later: NO ACTION is never written
        // (quirk fk-rules)
        for (clause, rule) in [("ON DELETE", &c.on_delete), ("ON UPDATE", &c.on_update)] {
            match rule.as_deref() {
                None | Some("no_action") => {}
                Some("restrict") => sql.push_str(&format!(" {clause} RESTRICT")),
                Some("cascade") => sql.push_str(&format!(" {clause} CASCADE")),
                Some("set_null") => sql.push_str(&format!(" {clause} SET NULL")),
                Some("set_default") => sql.push_str(&format!(" {clause} SET DEFAULT")),
                Some(other) => {
                    return Err(fail(format!(
                        "{what}: the foreign key {name} has a rule not known: {other}"
                    )));
                }
            }
        }
        Ok(sql)
    }

    fn partitioning(&self, what: &str, table: Uuid, p: usize) -> Result<String, EngineError> {
        let r = &self.d.rows;
        let pt = &r.mysql_partitionings[p];
        let algorithm = |n: Option<i32>| n.map_or(String::new(), |n| format!(" ALGORITHM = {n}"));
        let mut sql = format!(
            "PARTITION BY {}{} ({})",
            pt.method,
            algorithm(pt.key_algorithm),
            pt.expression.as_deref().unwrap_or("")
        );
        if let Some(method) = &pt.sub_method {
            let _ = write!(
                sql,
                "\nSUBPARTITION BY {method}{} ({})",
                algorithm(pt.sub_key_algorithm),
                pt.sub_expression.as_deref().unwrap_or("")
            );
        }
        if let Some(n) = pt.partition_count {
            let _ = write!(sql, "\nPARTITIONS {n}");
        }
        if let Some(n) = pt.subpartition_count {
            let _ = write!(sql, "\nSUBPARTITIONS {n}");
        }
        let top = self.d.maps.partitions_of.get(&table).map_or(&[][..], Vec::as_slice);
        if !top.is_empty() {
            let mut listed = Vec::new();
            for &i in top {
                let part = &r.mysql_partitions[i];
                let mut text = format!("PARTITION {}", sql_quoting::ident(&part.name));
                if let Some(values) = &part.values {
                    let _ = write!(text, " VALUES {values}");
                }
                text.push_str(&partition_options(part));
                let subs = self
                    .d
                    .maps
                    .subpartitions_of
                    .get(&part.id)
                    .map_or(&[][..], Vec::as_slice);
                if !subs.is_empty() {
                    let items: Vec<String> = subs
                        .iter()
                        .map(|&j| {
                            let sub = &r.mysql_partitions[j];
                            format!(
                                "SUBPARTITION {}{}",
                                sql_quoting::ident(&sub.name),
                                partition_options(sub)
                            )
                        })
                        .collect();
                    let _ = write!(text, " ({})", items.join(", "));
                }
                listed.push(text);
            }
            let _ = write!(sql, "\n({})", listed.join(",\n "));
        } else if pt.partition_count.is_none() {
            return Err(fail(format!(
                "{what}: partitioned, and the design neither lists nor counts the partitions"
            )));
        }
        Ok(sql)
    }

    // --- routines, libraries -------------------------------------------------------------------------------------

    fn routines(&self, out: &mut String) -> Result<(), EngineError> {
        let r = &self.d.rows;
        let m = &self.d.maps;
        let libraries = self.objects_of("library");
        let procedures = self.objects_of("procedure");
        let functions = self.objects_of("function");
        if libraries.is_empty() && procedures.is_empty() && functions.is_empty() {
            return Ok(());
        }
        let _ = writeln!(out, "DELIMITER {END}");
        for o in libraries {
            let start = out.len();
            let l = m
                .mysql_library
                .get(&o.id)
                .map(|&j| &r.mysql_libraries[j])
                .ok_or_else(|| fail(format!("library {}: no row of its own", o.name)))?;
            let db = self.database_of(o)?;
            let _ = writeln!(out, "USE {}{END}", sql_quoting::ident(db));
            let _ = writeln!(out, "SET sql_mode = {}{END}", sql_quoting::string(&l.sql_mode));
            let comment = o.comment.as_ref().map_or(String::new(), |c| {
                format!("\n    COMMENT {}", literal_in(c, &l.sql_mode))
            });
            let _ = writeln!(
                out,
                "CREATE LIBRARY {}\n    LANGUAGE {}{comment}\nAS $${}$${END}",
                sql_quoting::ident(&o.name),
                l.language,
                l.source
            );
            self.tag(o.id, start, out);
        }
        for (kind, list) in [("PROCEDURE", procedures), ("FUNCTION", functions)] {
            for o in list {
                let start = out.len();
                let rt = m
                    .mysql_routine
                    .get(&o.id)
                    .map(|&j| &r.mysql_routines[j])
                    .ok_or_else(|| fail(format!("{} {}: no row of its own", kind.to_lowercase(), o.name)))?;
                let db = self.database_of(o)?;
                let what = format!("{} {db}.{}", kind.to_lowercase(), o.name);
                let _ = writeln!(out, "USE {}{END}", sql_quoting::ident(db));
                let _ = writeln!(
                    out,
                    "SET sql_mode = {}, character_set_client = {}, collation_connection = {}{END}",
                    sql_quoting::string(&rt.sql_mode),
                    rt.character_set_client,
                    rt.collation_connection
                );
                let _ = write!(
                    out,
                    "CREATE DEFINER={} {kind} {}({})",
                    rt.definer,
                    sql_quoting::ident(&o.name),
                    rt.parameter_list
                );
                if kind == "FUNCTION" {
                    let returns = rt
                        .returns
                        .as_deref()
                        .ok_or_else(|| fail(format!("{what}: a function without its return type")))?;
                    let _ = write!(out, " RETURNS {returns}");
                }
                let _ = write!(
                    out,
                    "\n    {}\n    {}\n    SQL SECURITY {}",
                    if rt.deterministic {
                        "DETERMINISTIC"
                    } else {
                        "NOT DETERMINISTIC"
                    },
                    rt.data_access,
                    rt.security
                );
                if let Some(comment) = &o.comment {
                    let _ = write!(out, "\n    COMMENT {}", literal_in(comment, &rt.sql_mode));
                }
                if rt.language != "SQL" {
                    let _ = write!(out, "\n    LANGUAGE {}", rt.language);
                }
                let _ = writeln!(out, "\n{}{END}", rt.body);
                self.tag(o.id, start, out);
            }
        }
        let _ = writeln!(
            out,
            "DELIMITER ;\nSET NAMES utf8mb4;\nSET sql_mode = '{SCRIPT_SQL_MODE}';"
        );
        Ok(())
    }

    // --- views ---------------------------------------------------------------------------------------------------

    fn views(&self, out: &mut String) -> Result<(), EngineError> {
        let r = &self.d.rows;
        let views = self.objects_of("view");
        if views.is_empty() {
            return Ok(());
        }
        // a view comes after every view it reads (a topological sort); a cycle is an error naming its views
        let ids: HashSet<Uuid> = views.iter().map(|o| o.id).collect();
        let mut reads: HashMap<Uuid, Vec<Uuid>> = HashMap::new();
        for o in &views {
            let deps = self.d.maps.dependencies_of.get(&o.id).map_or(&[][..], Vec::as_slice);
            reads.insert(
                o.id,
                deps.iter()
                    .map(|&i| &r.dependencies[i])
                    // only the views of the design it reads: one the read left out, by its name, is none of them
                    .filter(|d| d.r#as == "reads")
                    .filter_map(|d| d.uses.filter(|u| ids.contains(u)))
                    .collect(),
            );
        }
        let mut order: Vec<&ObjectRow> = Vec::new();
        let mut done: HashSet<Uuid> = HashSet::new();
        let mut pending: Vec<&ObjectRow> = views;
        while !pending.is_empty() {
            let (ready, blocked): (Vec<&ObjectRow>, Vec<&ObjectRow>) = pending
                .into_iter()
                .partition(|o| reads[&o.id].iter().all(|u| done.contains(u)));
            if ready.is_empty() {
                let mut names: Vec<String> = blocked
                    .iter()
                    .map(|o| format!("{}.{}", self.database_of(o).unwrap_or("?"), o.name))
                    .collect();
                names.sort();
                return Err(fail(format!(
                    "views that read each other in a cycle: {}",
                    names.join(", ")
                )));
            }
            for o in ready {
                done.insert(o.id);
                order.push(o);
            }
            pending = blocked;
        }
        for o in order {
            let start = out.len();
            let v = self
                .d
                .maps
                .mysql_view
                .get(&o.id)
                .map(|&j| &r.mysql_views[j])
                .ok_or_else(|| fail(format!("view {}: no row of its own", o.name)))?;
            let _ = writeln!(out, "USE {};", sql_quoting::ident(self.database_of(o)?));
            let _ = writeln!(
                out,
                "SET character_set_client = {}, collation_connection = {};",
                v.character_set_client, v.collation_connection
            );
            let _ = write!(
                out,
                "CREATE ALGORITHM={} DEFINER={} SQL SECURITY {} VIEW {} AS {}",
                v.algorithm,
                v.definer,
                v.security,
                sql_quoting::ident(&o.name),
                v.definition
            );
            if let Some(option) = &v.check_option {
                let _ = write!(out, " WITH {option} CHECK OPTION");
            }
            out.push_str(";\n");
            self.tag(o.id, start, out);
        }
        out.push_str("SET NAMES utf8mb4;\n");
        Ok(())
    }

    // --- triggers and events -------------------------------------------------------------------------------------

    fn triggers_and_events(&self, out: &mut String) -> Result<(), EngineError> {
        let r = &self.d.rows;
        let m = &self.d.maps;
        let triggers = self.objects_of("trigger");
        let events = self.objects_of("event");
        if triggers.is_empty() && events.is_empty() {
            return Ok(());
        }
        // ordered by table, timing, event and action order; each follows the one before it in its group
        let mut ordered: Vec<(String, &ObjectRow, &crate::store_rows::MysqlTriggerRow)> = Vec::new();
        for o in &triggers {
            let t = m
                .mysql_trigger
                .get(&o.id)
                .map(|&j| &r.mysql_triggers[j])
                .ok_or_else(|| fail(format!("trigger {}: no row of its own", o.name)))?;
            let table = o
                .parent
                .and_then(|p| self.object(p))
                .ok_or_else(|| fail(format!("trigger {}: no table", o.name)))?;
            ordered.push((self.qualified(table)?, o, t));
        }
        ordered.sort_by(|a, b| {
            (&a.0, &a.2.timing, &a.2.event, a.2.action_order).cmp(&(&b.0, &b.2.timing, &b.2.event, b.2.action_order))
        });
        let _ = writeln!(out, "DELIMITER {END}");
        let mut previous: Option<(&str, &str, &str, &str)> = None;
        for (table_name, o, t) in &ordered {
            let start = out.len();
            let table = o
                .parent
                .and_then(|p| self.object(p))
                .ok_or_else(|| fail(format!("trigger {}: no table", o.name)))?;
            let db = self.database_of(o)?;
            let _ = writeln!(out, "USE {}{END}", sql_quoting::ident(db));
            let _ = writeln!(
                out,
                "SET sql_mode = {}, character_set_client = {}, collation_connection = {}{END}",
                sql_quoting::string(&t.sql_mode),
                t.character_set_client,
                t.collation_connection
            );
            let follows = match previous {
                Some((table_of, timing, event, name))
                    if table_of == table_name && timing == t.timing && event == t.event =>
                {
                    format!(" FOLLOWS {}", sql_quoting::ident(name))
                }
                _ => String::new(),
            };
            let _ = writeln!(
                out,
                "CREATE DEFINER={} TRIGGER {} {} {} ON {} FOR EACH ROW{follows} {}{END}",
                t.definer,
                sql_quoting::ident(&o.name),
                t.timing,
                t.event,
                sql_quoting::ident(&table.name),
                t.body
            );
            previous = Some((
                table_name.as_str(),
                t.timing.as_str(),
                t.event.as_str(),
                o.name.as_str(),
            ));
            self.tag(o.id, start, out);
        }
        for o in &events {
            let start = out.len();
            let e = m
                .mysql_event
                .get(&o.id)
                .map(|&j| &r.mysql_events[j])
                .ok_or_else(|| fail(format!("event {}: no row of its own", o.name)))?;
            let db = self.database_of(o)?;
            let what = format!("event {db}.{}", o.name);
            let _ = writeln!(out, "USE {}{END}", sql_quoting::ident(db));
            let _ = writeln!(
                out,
                "SET sql_mode = {}, character_set_client = {}, collation_connection = {}, time_zone = {}{END}",
                sql_quoting::string(&e.sql_mode),
                e.character_set_client,
                e.collation_connection,
                sql_quoting::string(&e.time_zone)
            );
            let schedule = match (&e.execute_at, &e.interval_value, &e.interval_field) {
                (Some(at), _, _) => format!("AT {}", sql_quoting::string(at)),
                (None, Some(value), Some(field)) => {
                    let mut s = format!("EVERY {value} {field}");
                    if let Some(starts) = &e.starts {
                        let _ = write!(s, " STARTS {}", sql_quoting::string(starts));
                    }
                    if let Some(ends) = &e.ends {
                        let _ = write!(s, " ENDS {}", sql_quoting::string(ends));
                    }
                    s
                }
                _ => return Err(fail(format!("{what}: neither an AT nor an EVERY"))),
            };
            let comment = o
                .comment
                .as_ref()
                .map_or(String::new(), |c| format!(" COMMENT {}", literal_in(c, &e.sql_mode)));
            let _ = writeln!(
                out,
                "CREATE DEFINER={} EVENT {} ON SCHEDULE {schedule} ON COMPLETION {} {}{comment} DO {}{END}",
                e.definer,
                sql_quoting::ident(&o.name),
                e.on_completion,
                e.status,
                e.body
            );
            self.tag(o.id, start, out);
        }
        let _ = writeln!(
            out,
            "DELIMITER ;\nSET NAMES utf8mb4;\nSET time_zone = DEFAULT;\nSET sql_mode = '{SCRIPT_SQL_MODE}';"
        );
        Ok(())
    }

    // --- accounts, roles, privileges, components -------------------------------------------------------------------

    fn accounts(&self, out: &mut String) -> Result<(), EngineError> {
        let r = &self.d.rows;
        let m = &self.d.maps;
        let who = |id: Uuid| -> Result<String, EngineError> {
            m.mysql_account
                .get(&id)
                .map(|&j| sql_quoting::account(&r.mysql_accounts[j].user_name, &r.mysql_accounts[j].host))
                .ok_or_else(|| fail("a grant names an account or role the design lacks"))
        };
        // roles first, so a grant of one to an account finds it
        for o in self.objects_of("role") {
            let start = out.len();
            let a = m
                .mysql_account
                .get(&o.id)
                .map(|&j| &r.mysql_accounts[j])
                .ok_or_else(|| fail(format!("role {}: no row of its own", o.name)))?;
            // what CREATE ROLE makes, then every setting the role was given after it, so none is lost: a role is an
            // account to the server, locked and expired, and holds an account's settings
            // the plugin too: CREATE ROLE takes the server's default, and the role may hold another; no password policy
            // refuses it here, since components (validate_password among them) are installed after the accounts
            let name = sql_quoting::account(&a.user_name, &a.host);
            let plugin = a.auth_plugin.as_ref().map_or(String::new(), |p| {
                format!(" IDENTIFIED WITH {}", sql_quoting::string(p))
            });
            let _ = writeln!(out, "CREATE ROLE {name};");
            let _ = writeln!(out, "ALTER USER {name}{plugin}{};", settings(a));
            self.tag(o.id, start, out);
        }
        for o in self.objects_of("account") {
            let start = out.len();
            let a = m
                .mysql_account
                .get(&o.id)
                .map(|&j| &r.mysql_accounts[j])
                .ok_or_else(|| fail(format!("account {}: no row of its own", o.name)))?;
            let mut sql = format!("CREATE USER {}", sql_quoting::account(&a.user_name, &a.host));
            if let Some(plugin) = &a.auth_plugin {
                let _ = write!(sql, " IDENTIFIED WITH {}", sql_quoting::string(plugin));
                // the hash exactly as the server held it: a 0x hex literal is unquoted, a text hash is a string
                if let Some(hash) = &a.auth_string {
                    if is_hex_literal(hash) {
                        let _ = write!(sql, " AS {hash}");
                    } else {
                        let _ = write!(sql, " AS {}", sql_quoting::string(hash));
                    }
                }
            } else if a.auth_string.is_some() {
                return Err(fail(format!("account {}: a hash and no authentication plugin", o.name)));
            }
            sql.push_str(&settings(a));
            let _ = writeln!(out, "{sql};");
            self.tag(o.id, start, out);
        }
        // role grants, and the default roles; each is its grantee's (write_object)
        // an account or role by id, or, one the read left out, by its user and host
        let named = |id: Option<Uuid>, user: &Option<String>, host: &Option<String>, what: &str| match (id, user, host)
        {
            (Some(id), _, _) => who(id),
            (None, Some(user), Some(host)) => Ok(sql_quoting::account(user, host)),
            _ => Err(fail(format!("{what} names no account"))),
        };
        let mut defaults: BTreeMap<String, (Uuid, Vec<String>)> = BTreeMap::new();
        for g in &r.mysql_role_grants {
            let start = out.len();
            let role = named(g.role, &g.role_user, &g.role_host, "a role grant")?;
            let _ = writeln!(
                out,
                "GRANT {} TO {}{};",
                role,
                who(g.grantee)?,
                if g.admin_option { " WITH ADMIN OPTION" } else { "" }
            );
            self.tag(g.grantee, start, out);
            if g.is_default {
                defaults
                    .entry(who(g.grantee)?)
                    .or_insert_with(|| (g.grantee, Vec::new()))
                    .1
                    .push(role);
            }
        }
        // privileges, grouped by grantee, target and grant option, each group with its grantee's id
        let mut grants: BTreeMap<(String, String, bool), (Uuid, Vec<String>)> = BTreeMap::new();
        for p in &r.mysql_privileges {
            let grantee = who(p.grantee)?;
            let what = format!("a privilege of {grantee}");
            let table_target = || -> Result<String, EngineError> {
                let database = p
                    .database_name
                    .as_deref()
                    .ok_or_else(|| fail(format!("{what}: no database")))?;
                let name = p
                    .object_name
                    .as_deref()
                    .ok_or_else(|| fail(format!("{what}: no table")))?;
                Ok(format!("{}.{}", sql_quoting::ident(database), sql_quoting::ident(name)))
            };
            let (target, privilege) = match p.level.as_str() {
                "global" => ("*.*".to_string(), p.privilege.clone()),
                "database" => (
                    format!(
                        "{}.*",
                        sql_quoting::ident(
                            p.database_name
                                .as_deref()
                                .ok_or_else(|| fail(format!("{what}: no database")))?
                        )
                    ),
                    p.privilege.clone(),
                ),
                "table" => (table_target()?, p.privilege.clone()),
                "column" => (
                    table_target()?,
                    format!(
                        "{} ({})",
                        p.privilege,
                        sql_quoting::ident(
                            p.column_name
                                .as_deref()
                                .ok_or_else(|| fail(format!("{what}: no column")))?
                        )
                    ),
                ),
                "routine" => (
                    format!(
                        "{} {}.{}",
                        p.routine_kind
                            .as_deref()
                            .ok_or_else(|| fail(format!("{what}: no routine kind")))?,
                        sql_quoting::ident(
                            p.database_name
                                .as_deref()
                                .ok_or_else(|| fail(format!("{what}: no database")))?
                        ),
                        sql_quoting::ident(
                            p.object_name
                                .as_deref()
                                .ok_or_else(|| fail(format!("{what}: no routine")))?
                        )
                    ),
                    p.privilege.clone(),
                ),
                "proxy" => (
                    named(
                        p.proxied,
                        &p.proxied_user,
                        &p.proxied_host,
                        &format!("{what}: its proxied account"),
                    )?,
                    p.privilege.clone(),
                ),
                other => return Err(fail(format!("{what}: a level not known: {other}"))),
            };
            grants
                .entry((grantee, target, p.grant_option))
                .or_insert_with(|| (p.grantee, Vec::new()))
                .1
                .push(privilege);
        }
        for ((grantee, target, grant_option), (grantee_id, privileges)) in grants {
            let start = out.len();
            // a column privilege is written once per privilege, with its columns: SELECT (a, b)
            let mut merged: Vec<String> = Vec::new();
            for privilege in privileges {
                match privilege.split_once(" (") {
                    Some((name, column)) => {
                        let column = column.trim_end_matches(')');
                        if let Some(existing) = merged.iter_mut().find(|m| m.starts_with(&format!("{name} ("))) {
                            existing.pop();
                            existing.push_str(&format!(", {column})"));
                        } else {
                            merged.push(format!("{name} ({column})"));
                        }
                    }
                    None => merged.push(privilege),
                }
            }
            let _ = writeln!(
                out,
                "GRANT {} ON {target} TO {grantee}{};",
                merged.join(", "),
                if grant_option { " WITH GRANT OPTION" } else { "" }
            );
            self.tag(grantee_id, start, out);
        }
        for (grantee, (grantee_id, roles)) in defaults {
            let start = out.len();
            let _ = writeln!(out, "SET DEFAULT ROLE {} TO {grantee};", roles.join(", "));
            self.tag(grantee_id, start, out);
        }
        Ok(())
    }

    fn components(&self, out: &mut String) -> Result<(), EngineError> {
        for o in self.objects_of("component") {
            let start = out.len();
            let c = self
                .d
                .maps
                .mysql_component
                .get(&o.id)
                .map(|&j| &self.d.rows.mysql_components[j])
                .ok_or_else(|| fail(format!("component {}: no row of its own", o.name)))?;
            let _ = writeln!(out, "INSTALL COMPONENT {};", sql_quoting::string(&c.urn));
            self.tag(o.id, start, out);
        }
        Ok(())
    }

    /// A read-only database refuses every `CREATE` in it: it is closed last.
    fn read_only(&self, out: &mut String) {
        for &i in &self.d.maps.databases {
            let ns = &self.d.rows.namespaces[i];
            let read_only = self
                .d
                .maps
                .mysql_database
                .get(&ns.id)
                .is_some_and(|&j| self.d.rows.mysql_databases[j].read_only == Some(true));
            if read_only {
                let _ = writeln!(out, "ALTER DATABASE {} READ ONLY = 1;", sql_quoting::ident(&ns.name));
            }
        }
    }
}

/// Every setting of an account or a role after its authentication, as `CREATE USER` and `ALTER USER` take them: what
/// it requires of a connection, its limits, its password policies, its lock and its attributes. A value stored empty was
/// written bare (`PASSWORD EXPIRE`, `PASSWORD REQUIRE CURRENT`).
fn settings(a: &MysqlAccountRow) -> String {
    let mut sql = String::new();
    match a.ssl_type.as_deref() {
        Some("SPECIFIED") => {
            let mut parts = Vec::new();
            for (word, value) in [
                ("ISSUER", &a.x509_issuer),
                ("SUBJECT", &a.x509_subject),
                ("CIPHER", &a.ssl_cipher),
            ] {
                if let Some(v) = value {
                    parts.push(format!("{word} {}", sql_quoting::string(v)));
                }
            }
            let _ = write!(sql, " REQUIRE {}", parts.join(" AND "));
        }
        Some(kind) => {
            let _ = write!(sql, " REQUIRE {kind}");
        }
        None => {}
    }
    let mut limits = Vec::new();
    for (word, n) in [
        ("MAX_QUERIES_PER_HOUR", a.max_queries_per_hour),
        ("MAX_UPDATES_PER_HOUR", a.max_updates_per_hour),
        ("MAX_CONNECTIONS_PER_HOUR", a.max_connections_per_hour),
        ("MAX_USER_CONNECTIONS", a.max_user_connections),
    ] {
        if n != 0 {
            limits.push(format!("{word} {n}"));
        }
    }
    if !limits.is_empty() {
        let _ = write!(sql, " WITH {}", limits.join(" "));
    }
    let clause = |word: &str, value: &Option<String>| -> String {
        match value {
            None => String::new(),
            Some(v) if v.is_empty() => format!(" {word}"),
            Some(v) => format!(" {word} {v}"),
        }
    };
    sql.push_str(&clause("PASSWORD EXPIRE", &a.password_expire));
    sql.push_str(&clause("PASSWORD HISTORY", &a.password_history));
    sql.push_str(&clause("PASSWORD REUSE INTERVAL", &a.password_reuse_interval));
    sql.push_str(&clause("PASSWORD REQUIRE CURRENT", &a.password_require_current));
    if let Some(n) = a.failed_login_attempts {
        let _ = write!(sql, " FAILED_LOGIN_ATTEMPTS {n}");
    }
    sql.push_str(&clause("PASSWORD_LOCK_TIME", &a.password_lock_time));
    if a.locked {
        sql.push_str(" ACCOUNT LOCK");
    }
    if let Some(attributes) = &a.attributes {
        let _ = write!(sql, " ATTRIBUTE {}", sql_quoting::string(attributes));
    }
    sql
}

/// A column's default: a literal is quoted, but a BIT column's `b'..'` and a binary column's `0x..` hex are written as
/// they are (quirk binary-default-hex); an expression is parenthesized, but `CURRENT_TIMESTAMP` is not one.
fn default_clause(default: &str, column: &MysqlColumnRow, column_type: &str) -> String {
    static NOW: LazyLock<Regex> = LazyLock::new(|| {
        Regex::new(r"(?i)^(current_timestamp|now)(\(\d*\))?$").expect("a pattern written in the source")
    });
    let lower = column_type.to_ascii_lowercase();
    if column.default_is_expression {
        if NOW.is_match(default) {
            format!(" DEFAULT {default}")
        } else {
            format!(" DEFAULT ({default})")
        }
    } else if (lower.starts_with("bit") && default.starts_with("b'"))
        || ((lower.starts_with("binary") || lower.starts_with("varbinary")) && is_hex_literal(default))
    {
        format!(" DEFAULT {default}")
    } else {
        format!(" DEFAULT {}", sql_quoting::string(default))
    }
}

/// The options a partition or subpartition's clause writes.
fn partition_options(p: &MysqlPartitionRow) -> String {
    let mut out = String::new();
    if let Some(comment) = &p.comment {
        let _ = write!(out, " COMMENT = {}", sql_quoting::string(comment));
    }
    if let Some(engine) = &p.engine {
        let _ = write!(out, " ENGINE = {engine}");
    }
    if let Some(v) = &p.data_directory {
        let _ = write!(out, " DATA DIRECTORY = {}", sql_quoting::string(v));
    }
    if let Some(v) = &p.index_directory {
        let _ = write!(out, " INDEX DIRECTORY = {}", sql_quoting::string(v));
    }
    if let Some(n) = p.max_rows {
        let _ = write!(out, " MAX_ROWS = {n}");
    }
    if let Some(n) = p.min_rows {
        let _ = write!(out, " MIN_ROWS = {n}");
    }
    if let Some(v) = &p.tablespace {
        let _ = write!(out, " TABLESPACE = {}", sql_quoting::ident(v));
    }
    out
}

#[cfg(test)]
mod tests {
    use std::collections::BTreeSet;

    use super::*;
    use crate::design_loader::Maps;
    use crate::store_rows::{
        ColumnRow, DependencyRow, Loaded, MysqlAccountRow, MysqlDatabaseRow, MysqlRoutineRow, MysqlTableRow,
        MysqlTriggerRow, MysqlViewRow, NamespaceRow,
    };

    /// A design under construction: its rows, and the ids every test needs.
    struct Fixture {
        l: Loaded,
        design: Uuid,
        server: Uuid,
        next: f64,
    }

    impl Fixture {
        fn new() -> Fixture {
            let mut l = Loaded::default();
            let design = Uuid::now_v7();
            let server = Uuid::now_v7();
            l.namespaces.push(NamespaceRow {
                id: server,
                design,
                parent: None,
                name: "server".into(),
                position: 1.0,
            });
            Fixture {
                l,
                design,
                server,
                next: 1.0,
            }
        }

        fn database(&mut self, name: &str, read_only: bool) -> Uuid {
            let id = Uuid::now_v7();
            self.next += 1.0;
            self.l.namespaces.push(NamespaceRow {
                id,
                design: self.design,
                parent: Some(self.server),
                name: name.into(),
                position: self.next,
            });
            self.l.mysql_databases.push(MysqlDatabaseRow {
                id,
                design: self.design,
                character_set: "utf8mb4".into(),
                collation: "utf8mb4_unicode_ci".into(),
                encryption: None,
                read_only: Some(read_only),
            });
            id
        }

        fn object(
            &mut self,
            namespace: Uuid,
            kind: &str,
            name: &str,
            parent: Option<Uuid>,
            comment: Option<&str>,
        ) -> Uuid {
            let id = Uuid::now_v7();
            self.next += 1.0;
            self.l.objects.push(ObjectRow {
                id,
                design: self.design,
                engine: "mysql".into(),
                namespace,
                kind: kind.into(),
                name: name.into(),
                parent,
                position: self.next,
                comment: comment.map(String::from),
            });
            id
        }

        fn view(&mut self, db: Uuid, name: &str) -> Uuid {
            let id = self.object(db, "view", name, None, None);
            self.l.mysql_views.push(MysqlViewRow {
                id,
                design: self.design,
                definition: "select 1 AS `a`".into(),
                algorithm: "UNDEFINED".into(),
                definer: "`root`@`localhost`".into(),
                security: "DEFINER".into(),
                check_option: None,
                character_set_client: "utf8mb4".into(),
                collation_connection: "utf8mb4_0900_ai_ci".into(),
            });
            id
        }

        fn reads(&mut self, object: Uuid, uses: Uuid) {
            self.l.dependencies.push(DependencyRow {
                id: Uuid::now_v7(),
                design: self.design,
                object,
                uses: Some(uses),
                r#as: "reads".into(),
                position: 1,
                uses_namespace: None,
                uses_name: None,
                uses_kind: None,
            });
        }

        fn routine(
            &mut self,
            db: Uuid,
            kind: &str,
            name: &str,
            returns: Option<&str>,
            sql_mode: &str,
            comment: Option<&str>,
        ) -> Uuid {
            let id = self.object(db, kind, name, None, comment);
            self.l.mysql_routines.push(MysqlRoutineRow {
                id,
                design: self.design,
                parameter_list: String::new(),
                returns: returns.map(String::from),
                deterministic: false,
                data_access: "CONTAINS SQL".into(),
                security: "DEFINER".into(),
                definer: "`root`@`localhost`".into(),
                language: "SQL".into(),
                body: "BEGIN\n  RETURN 1;\nEND".into(),
                sql_mode: sql_mode.into(),
                character_set_client: "utf8mb4".into(),
                collation_connection: "utf8mb4_0900_ai_ci".into(),
                database_collation: "utf8mb4_unicode_ci".into(),
            });
            id
        }

        fn table(&mut self, db: Uuid, name: &str) -> Uuid {
            let id = self.object(db, "table", name, None, None);
            self.l.mysql_tables.push(MysqlTableRow {
                id,
                design: self.design,
                engine: "InnoDB".into(),
                collation: "utf8mb4_unicode_ci".into(),
                row_format: None,
                auto_increment: None,
                avg_row_length: None,
                min_rows: None,
                max_rows: None,
                pack_keys: None,
                checksum: None,
                delay_key_write: None,
                key_block_size: None,
                stats_persistent: None,
                stats_auto_recalc: None,
                stats_sample_pages: None,
                compression: None,
                encryption: None,
                tablespace: None,
                storage: None,
                data_directory: None,
                index_directory: None,
                autoextend_size: None,
                engine_attribute: None,
                secondary_engine: None,
                secondary_engine_attribute: None,
                insert_method: None,
                connection: None,
            });
            id
        }

        fn column(&mut self, table: Uuid, position: i32, name: &str, column_type: &str, default: Option<&str>) {
            let id = Uuid::now_v7();
            self.l.columns.push(ColumnRow {
                id,
                design: self.design,
                object: table,
                position,
                name: name.into(),
                r#type: column_type.into(),
                nullable: false,
                default_value: default.map(String::from),
                generated_expression: None,
                generated_stored: None,
                collation: None,
                comment: None,
            });
            self.l.mysql_columns.push(crate::store_rows::MysqlColumnRow {
                id,
                design: self.design,
                character_set: None,
                default_is_expression: false,
                on_update: None,
                auto_increment: false,
                invisible: false,
                srid: None,
                column_format: None,
                storage: None,
                compression_dictionary: None,
                engine_attribute: None,
                secondary_engine_attribute: None,
                compression_dictionary_name: None,
            });
        }

        fn trigger(&mut self, db: Uuid, table: Uuid, name: &str, timing: &str, event: &str, order: i32) {
            let id = self.object(db, "trigger", name, Some(table), None);
            self.l.mysql_triggers.push(MysqlTriggerRow {
                id,
                design: self.design,
                timing: timing.into(),
                event: event.into(),
                action_order: order,
                body: "SET NEW.a = 1".into(),
                definer: "`root`@`localhost`".into(),
                sql_mode: String::new(),
                character_set_client: "utf8mb4".into(),
                collation_connection: "utf8mb4_0900_ai_ci".into(),
                database_collation: "utf8mb4_unicode_ci".into(),
            });
        }

        fn account(&mut self, user: &str, hash: Option<&str>) {
            let id = self.object(self.server, "account", &format!("{user}@%"), None, None);
            self.l.mysql_accounts.push(MysqlAccountRow {
                id,
                design: self.design,
                user_name: user.into(),
                host: "%".into(),
                auth_plugin: Some("caching_sha2_password".into()),
                auth_string: hash.map(String::from),
                ssl_type: Some("NONE".into()),
                ssl_cipher: None,
                x509_issuer: None,
                x509_subject: None,
                max_queries_per_hour: 0,
                max_updates_per_hour: 0,
                max_connections_per_hour: 0,
                max_user_connections: 0,
                password_expire: None,
                password_history: None,
                password_reuse_interval: None,
                password_require_current: None,
                failed_login_attempts: None,
                password_lock_time: None,
                locked: false,
                attributes: None,
            });
        }

        fn write(self) -> Result<String, EngineError> {
            let maps = Maps::of(&self.l);
            write(&Design { rows: self.l, maps })
        }
    }

    fn at(sql: &str, text: &str) -> usize {
        sql.find(text).unwrap_or_else(|| panic!("{text:?} is not in\n{sql}"))
    }

    #[test]
    fn a_foreign_key_a_merge_table_a_role_grant_and_a_compression_dictionary_by_name_are_written_as_the_server_writes_them()
     {
        // a read that left out what each of these names: archive.customers, the MERGE table's tables, the dictionary
        // words, the role reporting@% and the account admin@localhost are held by the server and not by the design
        let mut f = Fixture::new();
        let db = f.database("shop", false);
        let orders = f.table(db, "orders");
        f.column(orders, 1, "customer_id", "int", None);
        let customer_id = f.l.columns[f.l.columns.len() - 1].id;
        let key = Uuid::now_v7();
        f.l.constraints.push(crate::store_rows::ConstraintRow {
            id: key,
            design: f.design,
            object: orders,
            position: 1,
            name: Some("fk_orders_customers".into()),
            kind: "foreign".into(),
            expression: None,
            to_object: None,
            on_delete: Some("restrict".into()),
            on_update: Some("cascade".into()),
            enforced: true,
            to_namespace: Some("archive".into()),
            to_name: Some("customers".into()),
        });
        f.l.constraint_columns.push(crate::store_rows::ConstraintColumnRow {
            id: Uuid::now_v7(),
            design: f.design,
            constraint: key,
            position: 1,
            column: customer_id,
            to_column: None,
            to_column_name: Some("id".into()),
        });
        f.column(orders, 2, "notes", "blob", None);
        let notes = f.l.mysql_columns.len() - 1;
        f.l.mysql_columns[notes].column_format = Some("COMPRESSED".into());
        f.l.mysql_columns[notes].compression_dictionary_name = Some("words".into());
        let logs = f.table(db, "logs");
        let merge = f.l.mysql_tables.len() - 1;
        f.l.mysql_tables[merge].engine = "MRG_MYISAM".into();
        f.column(logs, 1, "line", "text", None);
        for (position, namespace, name) in [(1, "shop", "log_2025"), (2, "old", "log_2024")] {
            f.l.dependencies.push(DependencyRow {
                id: Uuid::now_v7(),
                design: f.design,
                object: logs,
                uses: None,
                r#as: "union".into(),
                position,
                uses_namespace: Some(namespace.into()),
                uses_name: Some(name.into()),
                uses_kind: Some("mysql/table".into()),
            });
        }
        f.account("app", None);
        let app = f.l.objects[f.l.objects.len() - 1].id;
        f.l.mysql_role_grants.push(crate::store_rows::MysqlRoleGrantRow {
            id: Uuid::now_v7(),
            design: f.design,
            grantee: app,
            role: None,
            admin_option: false,
            is_default: true,
            role_user: Some("reporting".into()),
            role_host: Some("%".into()),
        });
        f.l.mysql_privileges.push(crate::store_rows::MysqlPrivilegeRow {
            id: Uuid::now_v7(),
            design: f.design,
            grantee: app,
            privilege: "PROXY".into(),
            level: "proxy".into(),
            database_name: None,
            object: None,
            object_name: None,
            routine_kind: None,
            column_name: None,
            proxied: None,
            grant_option: false,
            proxied_user: Some("admin".into()),
            proxied_host: Some("localhost".into()),
        });
        let sql = f.write().expect("references by name are written");
        at(
            &sql,
            "CONSTRAINT `fk_orders_customers` FOREIGN KEY (`customer_id`) REFERENCES `archive`.`customers` (`id`) ON DELETE RESTRICT ON UPDATE CASCADE",
        );
        at(&sql, "COLUMN_FORMAT COMPRESSED WITH COMPRESSION_DICTIONARY `words`");
        at(&sql, "UNION=(`log_2025`,`old`.`log_2024`)");
        at(&sql, "GRANT 'reporting'@'%' TO 'app'@'%';");
        at(&sql, "SET DEFAULT ROLE 'reporting'@'%' TO 'app'@'%';");
        at(&sql, "GRANT PROXY ON 'admin'@'localhost' TO 'app'@'%';");
    }

    #[test]
    fn views_in_a_cycle_are_an_error_naming_them() {
        let mut f = Fixture::new();
        let db = f.database("shop", false);
        let (v1, v2) = (f.view(db, "v1"), f.view(db, "v2"));
        f.reads(v1, v2);
        f.reads(v2, v1);
        let refused = f.write().expect_err("a cycle of views");
        let message = refused.to_string();
        assert!(message.contains("shop.v1") && message.contains("shop.v2"), "{message}");
        assert!(message.contains("cycle"), "{message}");
    }

    #[test]
    fn a_function_without_its_return_type_is_an_error() {
        let mut f = Fixture::new();
        let db = f.database("shop", false);
        f.routine(db, "function", "price", None, "", None);
        let refused = f.write().expect_err("a function without RETURNS");
        let message = refused.to_string();
        assert!(
            message.contains("shop.price") && message.contains("return type"),
            "{message}"
        );
    }

    #[test]
    fn triggers_on_one_table_timing_and_event_follow_each_other_in_action_order() {
        let mut f = Fixture::new();
        let db = f.database("shop", false);
        let t = f.table(db, "orders");
        // made out of order: the second of a group before the first
        f.trigger(db, t, "ins_second", "BEFORE", "INSERT", 2);
        f.trigger(db, t, "ins_first", "BEFORE", "INSERT", 1);
        f.trigger(db, t, "ins_after", "AFTER", "INSERT", 1);
        f.trigger(db, t, "upd_first", "BEFORE", "UPDATE", 1);
        let sql = f.write().expect("the SQL");
        let line = |name: &str| -> String {
            sql.lines()
                .find(|l| l.starts_with("CREATE DEFINER") && l.contains(&format!("TRIGGER `{name}`")))
                .unwrap_or_else(|| panic!("no trigger {name}"))
                .to_string()
        };
        assert!(at(&sql, "TRIGGER `ins_first`") < at(&sql, "TRIGGER `ins_second`"));
        assert!(
            line("ins_second").contains("FOLLOWS `ins_first`"),
            "{}",
            line("ins_second")
        );
        // the first of a group, and every other group's, follow nothing
        for name in ["ins_first", "ins_after", "upd_first"] {
            assert!(!line(name).contains("FOLLOWS"), "{}", line(name));
        }
    }

    #[test]
    fn a_view_comes_after_the_functions_it_may_call_and_a_read_only_database_is_closed_after_everything_made_in_it() {
        let mut f = Fixture::new();
        let db = f.database("frozen", true);
        let table = f.table(db, "items");
        f.column(table, 1, "id", "int", None);
        f.routine(db, "function", "double_it", Some("int"), "", None);
        f.view(db, "doubled");
        f.account("app", Some("0x2441"));
        let sql = f.write().expect("the SQL");
        // CREATE VIEW checks that the function it calls exists, so the function is made first
        assert!(at(&sql, "FUNCTION `double_it`") < at(&sql, "VIEW `doubled`"), "{sql}");
        // a read-only database refuses every CREATE in it: it is closed after the last statement that makes anything
        let closed = at(&sql, "ALTER DATABASE `frozen` READ ONLY = 1;");
        let last_create = sql.rfind("CREATE ").expect("a CREATE");
        assert!(last_create < closed, "{sql}");
        assert!(closed < at(&sql, "SET UNIQUE_CHECKS = 1;"), "{sql}");
    }

    #[test]
    fn a_literal_written_under_no_backslash_escapes_keeps_its_backslashes_single() {
        let mut f = Fixture::new();
        let db = f.database("shop", false);
        f.routine(db, "procedure", "plain", None, "NO_BACKSLASH_ESCAPES", Some(r"C:\tmp"));
        f.routine(db, "procedure", "escaped", None, "STRICT_TRANS_TABLES", Some(r"C:\tmp"));
        let sql = f.write().expect("the SQL");
        // under NO_BACKSLASH_ESCAPES a backslash is a backslash; otherwise it is doubled
        assert!(sql.contains(r"PROCEDURE `plain`()"), "{sql}");
        let plain = &sql[at(&sql, "PROCEDURE `plain`")..at(&sql, "PROCEDURE `escaped`")];
        assert!(plain.contains(r"COMMENT 'C:\tmp'"), "{plain}");
        let escaped = &sql[at(&sql, "PROCEDURE `escaped`")..];
        assert!(escaped.contains(r"COMMENT 'C:\\tmp'"), "{escaped}");
        // and the quote of a string is doubled in both
        assert_eq!(literal_in("it's", "NO_BACKSLASH_ESCAPES"), "'it''s'");
        assert_eq!(literal_in("it's", ""), "'it''s'");
    }

    #[test]
    fn an_account_is_written_with_its_hash_and_a_binary_column_s_hex_default_as_hex() {
        let mut f = Fixture::new();
        let db = f.database("shop", false);
        let table = f.table(db, "codes");
        f.column(table, 1, "flag", "binary(2)", Some("0x6162"));
        f.column(table, 2, "note", "varchar(10)", Some("0x41"));
        f.column(table, 3, "bits", "bit(1)", Some("b'1'"));
        // a binary hash in hex is unquoted; a text hash is a string
        f.account("hashed", Some("0x24412430303524615C57"));
        f.account("native", Some("*9DC251FAD1B8F4FF61C82DDF149351CE221960DC"));
        let sql = f.write().expect("the SQL");
        assert!(sql.contains("`flag` binary(2) NOT NULL DEFAULT 0x6162"), "{sql}");
        // a varchar's default that looks like hex is a string
        assert!(sql.contains("`note` varchar(10) NOT NULL DEFAULT '0x41'"), "{sql}");
        assert!(sql.contains("`bits` bit(1) NOT NULL DEFAULT b'1'"), "{sql}");
        assert!(
            sql.contains("CREATE USER 'hashed'@'%' IDENTIFIED WITH 'caching_sha2_password' AS 0x24412430303524615C57"),
            "{sql}"
        );
        assert!(
            sql.contains("CREATE USER 'native'@'%' IDENTIFIED WITH 'caching_sha2_password' AS '*9DC251FAD1B8F4FF61C82DDF149351CE221960DC'"),
            "{sql}"
        );
    }

    #[test]
    fn write_object_gives_each_kind_of_object_s_statements_as_the_whole_write_gives_them() {
        // one object of every kind: the import's own fixture, and the function and library it leaves out
        let design = Uuid::now_v7();
        let mut l = crate::store_writer::tests::rows(design, 0).loaded();
        let db = l
            .namespaces
            .iter()
            .find(|n| n.name == "shop")
            .map(|n| n.id)
            .expect("the database");
        let (function, library) = (Uuid::now_v7(), Uuid::now_v7());
        for (id, kind, name) in [(function, "function", "price"), (library, "library", "lib")] {
            l.objects.push(ObjectRow {
                id,
                design,
                engine: "mysql".into(),
                namespace: db,
                kind: kind.into(),
                name: name.into(),
                parent: None,
                position: 10.0,
                comment: None,
            });
        }
        l.mysql_routines.push(MysqlRoutineRow {
            id: function,
            design,
            parameter_list: String::new(),
            returns: Some("int".into()),
            deterministic: true,
            data_access: "CONTAINS SQL".into(),
            security: "DEFINER".into(),
            definer: "`root`@`localhost`".into(),
            language: "SQL".into(),
            body: "RETURN 1".into(),
            sql_mode: String::new(),
            character_set_client: "utf8mb4".into(),
            collation_connection: "utf8mb4_0900_ai_ci".into(),
            database_collation: "utf8mb4_unicode_ci".into(),
        });
        l.mysql_libraries.push(crate::store_rows::MysqlLibraryRow {
            id: library,
            design,
            language: "JAVASCRIPT".into(),
            source: "export function f() { return 1; }".into(),
            sql_mode: String::new(),
        });
        let maps = Maps::of(&l);
        let design = Design { rows: l, maps };
        let (sql, spans) = write_tagged(&design).expect("the SQL");
        assert_eq!(
            write(&design).expect("the SQL"),
            sql,
            "the whole write is unchanged by its marks"
        );
        // each kind's own statement, which its stretch of the write must hold
        let made_by = BTreeMap::from([
            ("table", "CREATE TABLE"),
            ("view", " VIEW "),
            ("procedure", " PROCEDURE "),
            ("function", " FUNCTION "),
            ("library", "CREATE LIBRARY"),
            ("trigger", " TRIGGER "),
            ("event", " EVENT "),
            ("tablespace", "CREATE TABLESPACE"),
            ("spatial_reference_system", "CREATE SPATIAL REFERENCE SYSTEM"),
            ("compression_dictionary", "CREATE COMPRESSION_DICTIONARY"),
            ("server", "CREATE SERVER"),
            ("loadable_function", " SONAME "),
            ("resource_group", "CREATE RESOURCE GROUP"),
            ("account", "CREATE USER"),
            ("role", "CREATE ROLE"),
            ("component", "INSTALL COMPONENT"),
        ]);
        let kinds: BTreeSet<&str> = design.rows.objects.iter().map(|o| o.kind.as_str()).collect();
        assert_eq!(kinds, made_by.keys().copied().collect(), "the fixture holds every kind");
        for o in &design.rows.objects {
            let one = write_object(&design, o.id).expect("one object's SQL");
            let marked: String = spans
                .iter()
                .filter(|s| s.object == o.id)
                .map(|s| &sql[s.start..s.end])
                .collect();
            assert_eq!(
                one, marked,
                "{} {}: word for word, its stretches of the whole write",
                o.kind, o.name
            );
            assert!(one.contains(made_by[o.kind.as_str()]), "{} {}: {one}", o.kind, o.name);
            for other in design.rows.objects.iter().filter(|x| x.id != o.id && x.kind == o.kind) {
                let mine = &one;
                assert_ne!(
                    mine,
                    &write_object(&design, other.id).expect("its SQL"),
                    "{} {}",
                    o.kind,
                    o.name
                );
            }
        }
        // the stretches lie in order and never overlap; outside them is the design's own, which makes no object
        let mut sorted = spans.clone();
        sorted.sort_by_key(|s| s.start);
        assert_eq!(sorted, spans, "in the write's order");
        assert!(spans.windows(2).all(|w| w[0].end <= w[1].start), "no overlap");
        let mut outside = String::new();
        let mut at = 0;
        for s in &spans {
            outside.push_str(&sql[at..s.start]);
            at = s.end;
        }
        outside.push_str(&sql[at..]);
        for statement in [
            "CREATE TABLE",
            "CREATE USER",
            "GRANT ",
            "INSTALL COMPONENT",
            " TRIGGER ",
            " VIEW ",
        ] {
            assert!(
                !outside.contains(statement),
                "{statement} outside every object's stretch:\n{outside}"
            );
        }
        // a grant is its grantee's
        let account = design
            .rows
            .objects
            .iter()
            .find(|o| o.kind == "account")
            .expect("an account");
        assert!(write_object(&design, account.id).expect("its SQL").contains("GRANT "));
    }
}
