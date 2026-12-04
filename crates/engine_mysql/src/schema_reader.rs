//! MySQL's reader (docs/live_database_connections.xml, the flow's fourth step): the databases a connection can read,
//! and one database read whole into the model every engine shares, step by step, every statement reported as it is
//! sent and as the server answered it. The session is set as the reader SF-88 built set it (its server_reader.rs,
//! removed in 6ee6552): read only, a short wait for a lock, a time limit on every statement, no SQL mode (so every
//! statement is written plainly and a string literal escapes as below), utf8mb4 on the wire.

use std::collections::{BTreeMap, HashMap};
use std::time::Duration;

use deadpool_postgres::Pool;
use engine_live::model::{Column, Constraint, Index, IndexPart, Model, Object};
use engine_live::{Namespace, Namespaces, Probe, ReadEvent, ReadFailure};
use mysql_async::{Conn, Row as MyRow, prelude::Queryable};
use tokio::sync::mpsc::Sender;

use crate::{ENGINE, shows_routines, sign_in};

/// The databases every server keeps for itself, hidden from the person and never read.
pub const SYSTEM: [&str; 4] = ["mysql", "sys", "information_schema", "performance_schema"];
const STATEMENT_WAIT: Duration = Duration::from_secs(120);

/// A read's steps in order, each its id, its name in words and its short name (the design's gear labels), as the
/// page draws them before they run.
pub const STEPS: [(&str, &str, &str); 5] = [
    ("settings", "Connect & Settings", "Connect"),
    ("tables", "Tables", "Tables"),
    ("views_routines", "Views & Routines", "Views/Proc"),
    ("triggers_events", "Triggers & Events", "Triggers"),
    ("keys", "Keys & Cross-Links", "Keys"),
];

fn step((step, name, _): (&'static str, &'static str, &'static str)) -> ReadEvent {
    ReadEvent::Step { step, name }
}

/// A read's session, set before anything is read; each statement is reported as the others are.
pub const SESSION: [&str; 5] = [
    "SET SESSION TRANSACTION READ ONLY",
    "SET SESSION lock_wait_timeout = 5",
    "SET SESSION max_execution_time = 10000",
    "SET SESSION sql_mode = ''",
    "SET NAMES utf8mb4",
];

/// Signs in and names what a design read from the server is made for: its version as cortex.engine_versions
/// declares it (a server of a version the cortex does not declare is refused), and its flavour.
pub async fn probe(reader: &Pool, id: &str) -> Result<Probe, String> {
    let (mut conn, _) = sign_in(reader, id).await?;
    let (full, comment, account): (String, String, String) =
        conn.query_first("SELECT VERSION(), @@version_comment, CURRENT_USER()").await.map_err(|e| format!("the server: {e}"))?.unwrap_or_default();
    let _ = conn.disconnect().await;
    let major_minor = major_minor(&full);
    let declared: Option<String> = reader
        .get()
        .await
        .map_err(|e| format!("the store: {e}"))?
        .query_opt("SELECT version FROM cortex.engine_versions WHERE engine = $1 AND version = $2", &[&ENGINE, &major_minor])
        .await
        .map_err(|e| format!("the store: {e}"))?
        .map(|r| r.get(0));
    let version = declared.ok_or_else(|| format!("the server is {full}; the cortex declares no version {major_minor} of this engine"))?;
    Ok(Probe { version, flavor: flavor_of(&comment).into(), source_version: full, account })
}

/// The flavour the server's version comment names. Percona Server says so; RDS, Aurora and Cloud SQL do not, and are
/// taken as MySQL until the engine reads what tells them apart.
fn flavor_of(comment: &str) -> &'static str {
    if comment.to_lowercase().contains("percona") { "percona" } else { "mysql" }
}

fn major_minor(full: &str) -> String {
    full.split('.').take(2).collect::<Vec<_>>().join(".")
}

/// The databases the account can see, each with its character set and its tables counted; the system ones hidden.
pub async fn namespaces(reader: &Pool, id: &str) -> Result<Namespaces, String> {
    let (mut conn, _) = sign_in(reader, id).await?;
    let rows: Vec<(String, Option<String>, i64)> = conn
        .query(
            "SELECT s.SCHEMA_NAME, s.DEFAULT_CHARACTER_SET_NAME, COUNT(t.TABLE_NAME)
             FROM information_schema.SCHEMATA s
             LEFT JOIN information_schema.TABLES t ON t.TABLE_SCHEMA = s.SCHEMA_NAME AND t.TABLE_TYPE = 'BASE TABLE'
             GROUP BY s.SCHEMA_NAME, s.DEFAULT_CHARACTER_SET_NAME ORDER BY s.SCHEMA_NAME",
        )
        .await
        .map_err(|e| format!("the server: {e}"))?;
    let _ = conn.disconnect().await;
    let (hidden, shown): (Vec<_>, Vec<_>) = rows.into_iter().partition(|(n, _, _)| SYSTEM.contains(&n.as_str()));
    Ok(Namespaces {
        shown: shown.into_iter().map(|(name, charset, tables)| Namespace { name, charset, tables }).collect(),
        hidden: hidden.into_iter().map(|(n, _, _)| n).collect(),
    })
}

/// The grant that lets `account` (as CURRENT_USER() gave it, user@host) read every definition in `namespace`, for
/// the person to give: what the server refused with errno, when it is a missing privilege.
pub fn remedy(account: &str, namespace: &str, errno: u16, server_version: &str) -> Option<String> {
    // 1142 table, 1143 column, 1044 database access denied; 1227 a privilege needed; 1370 a routine denied
    if ![1142, 1143, 1044, 1227, 1370].contains(&errno) {
        return None;
    }
    let (user, host) = account.rsplit_once('@').unwrap_or((account, "%"));
    let to = format!("'{}'@'{}'", user.replace('\'', "''"), host.replace('\'', "''"));
    let mut grant = format!("GRANT SELECT, SHOW VIEW, TRIGGER, EVENT ON {}.* TO {to};", ident(namespace));
    if shows_routines(server_version) {
        grant.push_str(&format!("\nGRANT SHOW_ROUTINE ON *.* TO {to};"));
    }
    Some(grant)
}

/// A session reading for one read: every statement reported before it is sent and as it was answered.
struct Session<'a> {
    conn: Conn,
    events: &'a Sender<ReadEvent>,
}

impl Session<'_> {
    async fn say(&self, e: ReadEvent) -> Result<(), ReadFailure> {
        // the app stopped listening (the read was cancelled): stop reading
        self.events.send(e).await.map_err(|_| ReadFailure { why: "the read was stopped".into(), refused: false })
    }

    async fn rows(&mut self, statement: String) -> Result<Vec<MyRow>, ReadFailure> {
        self.say(ReadEvent::Sent { statement: statement.clone() }).await?;
        match tokio::time::timeout(STATEMENT_WAIT, self.conn.query::<MyRow, _>(statement.as_str())).await {
            Ok(Ok(rows)) => {
                self.say(ReadEvent::Answered { rows: rows.len() as u64 }).await?;
                Ok(rows)
            }
            Ok(Err(mysql_async::Error::Server(e))) => {
                self.say(ReadEvent::Refused { errno: e.code, sqlstate: e.state.clone(), message: e.message.clone() }).await?;
                Err(ReadFailure { why: format!("the server refused {statement}: {} (error {})", e.message, e.code), refused: true })
            }
            Ok(Err(e)) => Err(ReadFailure { why: format!("the server did not answer {statement}: {e}"), refused: false }),
            Err(_) => Err(ReadFailure { why: format!("no answer within {} s to {statement}", STATEMENT_WAIT.as_secs()), refused: false }),
        }
    }

}

/// A string literal under the read's session (no SQL mode, where a backslash escapes): a backslash doubled, a quote
/// doubled.
fn lit(s: &str) -> String {
    format!("'{}'", s.replace('\\', "\\\\").replace('\'', "''"))
}

/// An identifier in backticks, a backtick in it doubled: read the same under every sql_mode.
fn ident(name: &str) -> String {
    format!("`{}`", name.replace('`', "``"))
}

fn text(r: &MyRow, i: usize) -> Option<String> {
    r.get_opt::<Option<String>, usize>(i).and_then(|v| v.ok()).flatten()
}

fn num(r: &MyRow, i: usize) -> i64 {
    r.get_opt::<Option<i64>, usize>(i).and_then(|v| v.ok()).flatten().unwrap_or_default()
}

fn rule(r: Option<String>) -> Option<String> {
    let r = r?;
    Some(
        match r.as_str() {
            "NO ACTION" => "no_action",
            "RESTRICT" => "restrict",
            "CASCADE" => "cascade",
            "SET NULL" => "set_null",
            "SET DEFAULT" => "set_default",
            _ => return None,
        }
        .into(),
    )
}

/// Reads `namespace` whole, as the connection's account, into the shared model; every step and statement reported
/// on `events`. Stops at the first statement the server refuses, saying which.
pub async fn read(reader: &Pool, id: &str, namespace: &str, events: &Sender<ReadEvent>) -> Result<Model, ReadFailure> {
    let fail = |why: String| ReadFailure { why, refused: false };
    let [settings, tables_step, views_step, triggers_step, keys_step] = STEPS;
    events.send(step(settings)).await.map_err(|_| fail("the read was stopped".into()))?;
    let (conn, _) = sign_in(reader, id).await.map_err(fail)?;
    let mut s = Session { conn, events };

    // 1. the session set, then the server: who it is
    for set in SESSION {
        s.rows(set.into()).await?;
    }
    let r = s.rows("SELECT VERSION(), @@version_comment, @@server_uuid, CURRENT_USER()".into()).await?;
    let r = r.first().ok_or_else(|| fail("the server answered nothing about itself".into()))?;
    let version = text(r, 0).unwrap_or_default();
    s.say(ReadEvent::Source {
        version: version.clone(),
        flavor: flavor_of(&text(r, 1).unwrap_or_default()).into(),
        identity: text(r, 2),
        account: text(r, 3).unwrap_or_default(),
    })
    .await?;
    let db = lit(namespace);
    // a database the server does not have, or the account cannot see, is not read as an empty one
    let found = s.rows(format!("SELECT COUNT(*) FROM information_schema.SCHEMATA WHERE SCHEMA_NAME = {db}")).await?;
    if found.first().map(|r| num(r, 0)).unwrap_or_default() == 0 {
        return Err(fail(format!("the server has no database {namespace} this account can see")));
    }
    s.say(ReadEvent::StepDone).await?;
    let mut objects: BTreeMap<(String, String), Object> = BTreeMap::new();
    let object = |kind: &str, name: String, comment: Option<String>, parent: Option<(String, String)>| Object {
        namespace: namespace.to_string(),
        kind: kind.into(),
        name,
        parent,
        comment,
        ..Default::default()
    };

    // 2. tables and their columns (a view's columns are read with the tables)
    s.say(step(tables_step)).await?;
    let mut views = vec![];
    for r in s.rows(format!("SELECT TABLE_NAME, TABLE_TYPE, TABLE_COMMENT FROM information_schema.TABLES WHERE TABLE_SCHEMA = {db} ORDER BY TABLE_NAME")).await? {
        let name = text(&r, 0).unwrap_or_default();
        let kind = if text(&r, 1).as_deref() == Some("VIEW") { "view" } else { "table" };
        let comment = if kind == "table" { text(&r, 2).filter(|c| !c.is_empty()) } else { None };
        if kind == "view" {
            views.push(name.clone());
        }
        objects.insert((kind.into(), name.clone()), object(kind, name, comment, None));
    }
    let kind_of: HashMap<String, String> = objects.keys().map(|(k, n)| (n.clone(), k.clone())).collect();
    s.say(ReadEvent::Counted { label: "tables", value: (objects.len() - views.len()) as i64 }).await?;
    s.say(ReadEvent::Counted { label: "views", value: views.len() as i64 }).await?;
    let mut columns = 0;
    for r in s
        .rows(format!(
            "SELECT TABLE_NAME, ORDINAL_POSITION, COLUMN_NAME, CAST(COLUMN_TYPE AS CHAR), IS_NULLABLE, COLUMN_DEFAULT, GENERATION_EXPRESSION, EXTRA, \
             COLLATION_NAME, COLUMN_COMMENT FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = {db} ORDER BY TABLE_NAME, ORDINAL_POSITION"
        ))
        .await?
    {
        let table = text(&r, 0).unwrap_or_default();
        // a column of a table not listed a moment before (made between the two statements) waits for the next read
        let Some(kind) = kind_of.get(&table) else { continue };
        let Some(o) = objects.get_mut(&(kind.clone(), table)) else { continue };
        let generated = text(&r, 6).filter(|g| !g.is_empty());
        let stored = generated.as_ref().map(|_| text(&r, 7).unwrap_or_default().contains("STORED GENERATED"));
        o.columns.push(Column {
            position: num(&r, 1) as i32,
            name: text(&r, 2).unwrap_or_default(),
            r#type: text(&r, 3).unwrap_or_default(),
            nullable: text(&r, 4).as_deref() == Some("YES"),
            default: text(&r, 5),
            generated,
            stored,
            collation: text(&r, 8),
            comment: text(&r, 9).filter(|c| !c.is_empty()),
        });
        columns += 1;
    }
    s.say(ReadEvent::Counted { label: "columns", value: columns }).await?;
    s.say(ReadEvent::StepDone).await?;

    // 3. views and routines, each definition asked for as the server shows it (a view's needs SHOW VIEW)
    s.say(step(views_step)).await?;
    for v in &views {
        s.rows(format!("SHOW CREATE VIEW {}.{}", ident(namespace), ident(v))).await?;
    }
    let mut routines = 0;
    for r in s
        .rows(format!("SELECT ROUTINE_NAME, ROUTINE_TYPE, ROUTINE_COMMENT FROM information_schema.ROUTINES WHERE ROUTINE_SCHEMA = {db} ORDER BY ROUTINE_TYPE, ROUTINE_NAME"))
        .await?
    {
        let name = text(&r, 0).unwrap_or_default();
        let kind = if text(&r, 1).as_deref() == Some("FUNCTION") { "function" } else { "procedure" };
        s.rows(format!("SHOW CREATE {} {}.{}", kind.to_uppercase(), ident(namespace), ident(&name))).await?;
        objects.insert((kind.into(), name.clone()), object(kind, name, text(&r, 2).filter(|c| !c.is_empty()), None));
        routines += 1;
    }
    s.say(ReadEvent::Counted { label: "routines", value: routines }).await?;
    s.say(ReadEvent::StepDone).await?;

    // 4. triggers (each its table's) and events
    s.say(step(triggers_step)).await?;
    let mut triggers = 0;
    for r in s
        .rows(format!("SELECT TRIGGER_NAME, EVENT_OBJECT_TABLE FROM information_schema.TRIGGERS WHERE TRIGGER_SCHEMA = {db} ORDER BY TRIGGER_NAME"))
        .await?
    {
        let name = text(&r, 0).unwrap_or_default();
        s.rows(format!("SHOW CREATE TRIGGER {}.{}", ident(namespace), ident(&name))).await?;
        let parent = text(&r, 1).map(|t| ("table".to_string(), t));
        objects.insert(("trigger".into(), name.clone()), object("trigger", name, None, parent));
        triggers += 1;
    }
    let mut events_read = 0;
    for r in s.rows(format!("SELECT EVENT_NAME, EVENT_COMMENT FROM information_schema.EVENTS WHERE EVENT_SCHEMA = {db} ORDER BY EVENT_NAME")).await? {
        let name = text(&r, 0).unwrap_or_default();
        s.rows(format!("SHOW CREATE EVENT {}.{}", ident(namespace), ident(&name))).await?;
        objects.insert(("event".into(), name.clone()), object("event", name, text(&r, 1).filter(|c| !c.is_empty()), None));
        events_read += 1;
    }
    s.say(ReadEvent::Counted { label: "triggers", value: triggers }).await?;
    s.say(ReadEvent::Counted { label: "events", value: events_read }).await?;
    s.say(ReadEvent::StepDone).await?;

    // 5. keys and indexes: primary, unique, foreign (a table outside this database kept by its name) and check keys
    s.say(step(keys_step)).await?;
    struct Key {
        kind: String,
        cols: Vec<(i64, String, Option<String>)>,
        to: Option<(String, String)>,
        del: Option<String>,
        upd: Option<String>,
    }
    let mut keys: BTreeMap<(String, String), Key> = BTreeMap::new();
    for r in s
        .rows(format!(
            "SELECT k.TABLE_NAME, k.CONSTRAINT_NAME, k.CONSTRAINT_TYPE, u.COLUMN_NAME, u.ORDINAL_POSITION, u.REFERENCED_TABLE_SCHEMA, \
             u.REFERENCED_TABLE_NAME, u.REFERENCED_COLUMN_NAME, r.DELETE_RULE, r.UPDATE_RULE \
             FROM information_schema.TABLE_CONSTRAINTS k \
             JOIN information_schema.KEY_COLUMN_USAGE u ON u.CONSTRAINT_SCHEMA = k.CONSTRAINT_SCHEMA AND u.CONSTRAINT_NAME = k.CONSTRAINT_NAME AND u.TABLE_NAME = k.TABLE_NAME \
             LEFT JOIN information_schema.REFERENTIAL_CONSTRAINTS r ON r.CONSTRAINT_SCHEMA = k.CONSTRAINT_SCHEMA AND r.CONSTRAINT_NAME = k.CONSTRAINT_NAME AND r.TABLE_NAME = k.TABLE_NAME \
             WHERE k.TABLE_SCHEMA = {db} AND k.CONSTRAINT_TYPE IN ('PRIMARY KEY', 'UNIQUE', 'FOREIGN KEY')"
        ))
        .await?
    {
        let kind = match text(&r, 2).as_deref() {
            Some("PRIMARY KEY") => "primary",
            Some("UNIQUE") => "unique",
            _ => "foreign",
        };
        let to = text(&r, 6).map(|t| (text(&r, 5).unwrap_or_default(), t));
        let key = keys.entry((text(&r, 0).unwrap_or_default(), text(&r, 1).unwrap_or_default())).or_insert_with(|| Key {
            kind: kind.into(),
            cols: vec![],
            to,
            del: rule(text(&r, 8)),
            upd: rule(text(&r, 9)),
        });
        key.cols.push((num(&r, 4), text(&r, 3).unwrap_or_default(), text(&r, 7)));
    }
    let mut checks: Vec<(String, String, String, bool)> = vec![];
    {
        // CHECK constraints are kept from MySQL 8.0.16 (information_schema.CHECK_CONSTRAINTS): asked, not guessed
        let has_checks: Vec<MyRow> = s
            .rows("SELECT COUNT(*) FROM information_schema.TABLES WHERE TABLE_SCHEMA = 'information_schema' AND TABLE_NAME = 'CHECK_CONSTRAINTS'".into())
            .await?;
        if has_checks.first().map(|r| num(r, 0)).unwrap_or_default() > 0 {
            for r in s
                .rows(format!(
                    "SELECT k.TABLE_NAME, k.CONSTRAINT_NAME, c.CHECK_CLAUSE, k.ENFORCED FROM information_schema.TABLE_CONSTRAINTS k \
                     JOIN information_schema.CHECK_CONSTRAINTS c ON c.CONSTRAINT_SCHEMA = k.CONSTRAINT_SCHEMA AND c.CONSTRAINT_NAME = k.CONSTRAINT_NAME \
                     WHERE k.TABLE_SCHEMA = {db} AND k.CONSTRAINT_TYPE = 'CHECK' ORDER BY k.TABLE_NAME, k.CONSTRAINT_NAME"
                ))
                .await?
            {
                checks.push((text(&r, 0).unwrap_or_default(), text(&r, 1).unwrap_or_default(), text(&r, 2).unwrap_or_default(), text(&r, 3).as_deref() != Some("NO")));
            }
        }
    }
    let mut key_count = 0;
    for ((table, name), mut k) in keys {
        let Some(o) = objects.get_mut(&("table".to_string(), table)) else { continue };
        k.cols.sort();
        o.constraints.push(Constraint {
            name,
            kind: k.kind,
            expression: None,
            columns: k.cols.iter().map(|(_, c, _)| c.clone()).collect(),
            to_columns: if k.to.is_some() { k.cols.iter().map(|(_, _, t)| t.clone().unwrap_or_default()).collect() } else { vec![] },
            to: k.to,
            on_delete: k.del,
            on_update: k.upd,
            enforced: true,
        });
        key_count += 1;
    }
    for (table, name, clause, enforced) in checks {
        let Some(o) = objects.get_mut(&("table".to_string(), table)) else { continue };
        o.constraints.push(Constraint { name, kind: "check".into(), expression: Some(clause), enforced, ..Default::default() });
        key_count += 1;
    }
    // an index part's expression is kept from MySQL 8.0.13 (information_schema.STATISTICS.EXPRESSION): asked, not guessed
    let has_expression: Vec<MyRow> = s
        .rows(
            "SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = 'information_schema' AND TABLE_NAME = 'STATISTICS' \
             AND COLUMN_NAME = 'EXPRESSION'"
                .into(),
        )
        .await?;
    let expression = if has_expression.first().map(|r| num(r, 0)).unwrap_or_default() > 0 { "EXPRESSION" } else { "NULL" };
    struct Idx {
        unique: bool,
        method: Option<String>,
        parts: Vec<(i64, IndexPart)>,
    }
    let mut idx: BTreeMap<(String, String), Idx> = BTreeMap::new();
    for r in s
        .rows(format!(
            "SELECT TABLE_NAME, INDEX_NAME, NON_UNIQUE, SEQ_IN_INDEX, COLUMN_NAME, COLLATION, INDEX_TYPE, {expression} \
             FROM information_schema.STATISTICS WHERE TABLE_SCHEMA = {db} ORDER BY TABLE_NAME, INDEX_NAME, SEQ_IN_INDEX"
        ))
        .await?
    {
        let i = idx.entry((text(&r, 0).unwrap_or_default(), text(&r, 1).unwrap_or_default())).or_insert_with(|| Idx {
            unique: num(&r, 2) == 0,
            method: text(&r, 6),
            parts: vec![],
        });
        let column = text(&r, 4);
        let expression = if column.is_some() { None } else { Some(text(&r, 7).unwrap_or_else(|| "(expression)".into())) };
        i.parts.push((num(&r, 3), IndexPart { column, expression, descending: text(&r, 5).as_deref() == Some("D") }));
    }
    let mut index_count = 0;
    for ((table, name), mut i) in idx {
        let Some(o) = objects.get_mut(&("table".to_string(), table)) else { continue };
        i.parts.sort_by_key(|(seq, _)| *seq);
        o.indexes.push(Index { name, unique: i.unique, method: i.method, parts: i.parts.into_iter().map(|(_, p)| p).collect() });
        index_count += 1;
    }
    s.say(ReadEvent::Counted { label: "keys", value: key_count }).await?;
    s.say(ReadEvent::Counted { label: "indexes", value: index_count }).await?;
    s.say(ReadEvent::StepDone).await?;
    let _ = s.conn.disconnect().await;

    for o in objects.values_mut() {
        // constraints in name order as the source names them (checks among them), as the shared model keeps them
        o.constraints.sort_by(|a, b| a.name.cmp(&b.name));
    }
    let mut objects: Vec<Object> = objects.into_values().collect();
    objects.sort_by(|a, b| (&a.kind, &a.name).cmp(&(&b.kind, &b.name)));
    Ok(Model { namespaces: vec![namespace.to_string()], objects })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_grant_for_a_missing_privilege_alone() {
        let g = remedy("readonly@10.0.4.12", "billing_prod", 1142, "8.0.36").unwrap();
        assert_eq!(g, "GRANT SELECT, SHOW VIEW, TRIGGER, EVENT ON `billing_prod`.* TO 'readonly'@'10.0.4.12';\nGRANT SHOW_ROUTINE ON *.* TO 'readonly'@'10.0.4.12';");
        assert_eq!(remedy("r@%", "a`b", 1142, "5.7.44").unwrap(), "GRANT SELECT, SHOW VIEW, TRIGGER, EVENT ON `a``b`.* TO 'r'@'%';");
        assert!(remedy("r@%", "x", 1146, "8.0.36").is_none());
    }

    #[test]
    fn identifiers_and_flavours() {
        assert_eq!(ident("we`ird"), "`we``ird`");
        assert_eq!(flavor_of("Percona Server (GPL), Release 30"), "percona");
        assert_eq!(flavor_of("MySQL Community Server - GPL"), "mysql");
        assert_eq!(major_minor("8.0.46"), "8.0");
    }
}
