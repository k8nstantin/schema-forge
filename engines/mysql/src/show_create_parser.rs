//! What only `SHOW CREATE` says, read from the server's own text: a table's clauses (the escaped quotes of 8.0's catalog
//! are taken from here as written), its partitions' own options, a view's definition, a routine's parameter list and
//! body, an account's settings and its password's hash.
//!
//! Every parser works on two copies of the text of the same length: the text with its version comments (`/*!80023 ... */`)
//! unwrapped, and a mask of it with the inside of every quoted run blanked. Structure is found in the mask (so a string
//! that holds `DEFAULT (` or a comma is never mistaken for syntax) and values are cut from the text.

use std::collections::HashMap;
use std::sync::LazyLock;

use regex::{Captures, Regex};

type Parsed<T> = Result<T, String>;

/// A pattern written in the source, compiled once.
macro_rules! re {
    ($pattern:expr) => {{
        static RE: LazyLock<Regex> = LazyLock::new(|| Regex::new($pattern).expect("a pattern written in the source"));
        &*RE
    }};
}

// --- what was asked, by object --------------------------------------------------------------------------------------------

/// A table, view or program of a database, by its names.
#[derive(Clone, Debug, PartialEq, Eq, Hash, PartialOrd, Ord)]
pub(crate) struct Name {
    pub database: String,
    pub name: String,
}

/// A procedure or a function.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub(crate) enum RoutineKind {
    Procedure,
    Function,
}

impl RoutineKind {
    /// As `ROUTINE_TYPE` says it.
    pub(crate) fn parse(text: &str) -> Option<RoutineKind> {
        match text {
            "PROCEDURE" => Some(RoutineKind::Procedure),
            "FUNCTION" => Some(RoutineKind::Function),
            _ => None,
        }
    }

    /// As the statements write it.
    pub(crate) fn keyword(self) -> &'static str {
        match self {
            RoutineKind::Procedure => "PROCEDURE",
            RoutineKind::Function => "FUNCTION",
        }
    }
}

/// A procedure or function of a database.
#[derive(Clone, Debug, PartialEq, Eq, Hash)]
pub(crate) struct RoutineName {
    pub database: String,
    pub kind: RoutineKind,
    pub name: String,
}

/// An account or role: `user`@`host`.
#[derive(Clone, Debug, PartialEq, Eq, Hash)]
pub(crate) struct UserName {
    pub user: String,
    pub host: String,
}

/// What `SHOW CREATE` said, by object.
#[derive(Debug, Default)]
pub(crate) struct Shows {
    pub tables: HashMap<Name, TableShow>,
    pub views: HashMap<Name, ViewShow>,
    pub routines: HashMap<RoutineName, RoutineShow>,
    pub accounts: HashMap<UserName, AccountShow>,
}

// --- the text and its mask -----------------------------------------------------------------------------------------------

/// The index after the quoted run that starts at `i`. A backslash escapes the next byte in a string unless the
/// session's SQL mode says otherwise; a doubled quote is one quote.
fn skip_quoted(b: &[u8], i: usize, backslash: bool) -> usize {
    let quote = b[i];
    let mut j = i + 1;
    while j < b.len() {
        if b[j] == b'\\' && backslash && quote != b'`' {
            j += 2;
            continue;
        }
        if b[j] == quote {
            if b.get(j + 1) == Some(&quote) {
                j += 2;
                continue;
            }
            return j + 1;
        }
        j += 1;
    }
    b.len()
}

/// The text with every version comment unwrapped to its content, spaces around it.
fn unwrap_version_comments(text: &str, backslash: bool) -> String {
    let b = text.as_bytes();
    let mut out: Vec<u8> = Vec::with_capacity(b.len());
    let mut i = 0;
    while i < b.len() {
        match b[i] {
            b'\'' | b'"' | b'`' => {
                let end = skip_quoted(b, i, backslash);
                out.extend_from_slice(&b[i..end.min(b.len())]);
                i = end;
            }
            b'/' if b.get(i + 1) == Some(&b'*') => {
                let mut j = i + 2;
                let versioned = b.get(j) == Some(&b'!');
                if versioned {
                    j += 1;
                    while j < b.len() && b[j].is_ascii_digit() {
                        j += 1;
                    }
                }
                let start = j;
                let mut k = j;
                while k < b.len() {
                    match b[k] {
                        b'\'' | b'"' | b'`' => k = skip_quoted(b, k, backslash),
                        b'*' if b.get(k + 1) == Some(&b'/') => break,
                        _ => k += 1,
                    }
                }
                let k = k.min(b.len());
                if versioned {
                    out.push(b' ');
                    out.extend_from_slice(&b[start..k]);
                    out.push(b' ');
                } else {
                    out.extend_from_slice(&b[i..(k + 2).min(b.len())]);
                }
                i = (k + 2).min(b.len());
            }
            c => {
                out.push(c);
                i += 1;
            }
        }
    }
    String::from_utf8(out).unwrap_or_else(|e| String::from_utf8_lossy(e.as_bytes()).into_owned())
}

/// The same text with the inside of every quoted run, and every comment, blanked: same length, so an offset in one is
/// an offset in the other.
fn mask(text: &str, backslash: bool) -> String {
    let b = text.as_bytes();
    let mut out = b.to_vec();
    let mut i = 0;
    while i < b.len() {
        match b[i] {
            b'\'' | b'"' | b'`' => {
                let end = skip_quoted(b, i, backslash);
                let closed = end > i + 1 && b[end - 1] == b[i] && end <= b.len();
                let last = if closed { end - 1 } else { end };
                for byte in &mut out[i + 1..last.max(i + 1)] {
                    *byte = b'x';
                }
                i = end;
            }
            b'/' if b.get(i + 1) == Some(&b'*') => {
                let mut k = i + 2;
                while k + 1 < b.len() && !(b[k] == b'*' && b[k + 1] == b'/') {
                    k += 1;
                }
                let end = (k + 2).min(b.len());
                for byte in &mut out[i..end] {
                    *byte = b' ';
                }
                i = end;
            }
            _ => i += 1,
        }
    }
    String::from_utf8(out).unwrap_or_else(|e| String::from_utf8_lossy(e.as_bytes()).into_owned())
}

/// A text and its mask.
struct Text {
    s: String,
    m: String,
    backslash: bool,
}

impl Text {
    fn new(raw: &str, backslash: bool) -> Text {
        let s = unwrap_version_comments(raw, backslash);
        let m = mask(&s, backslash);
        Text { s, m, backslash }
    }

    /// The text between two offsets.
    fn cut(&self, from: usize, to: usize) -> &str {
        &self.s[from..to]
    }

    /// The offset of the parenthesis that closes the one at `open`.
    fn close(&self, open: usize) -> Option<usize> {
        let mut depth = 0usize;
        for (k, &c) in self.m.as_bytes().iter().enumerate().skip(open) {
            match c {
                b'(' => depth += 1,
                b')' => {
                    depth = depth.checked_sub(1)?;
                    if depth == 0 {
                        return Some(k);
                    }
                }
                _ => {}
            }
        }
        None
    }

    /// The ranges between the commas at depth zero of `from..to`.
    fn split(&self, from: usize, to: usize) -> Vec<(usize, usize)> {
        let mut out = Vec::new();
        let (mut depth, mut start) = (0usize, from);
        for (k, &c) in self.m.as_bytes()[from..to].iter().enumerate() {
            match c {
                b'(' => depth += 1,
                b')' => depth = depth.saturating_sub(1),
                b',' if depth == 0 => {
                    out.push((start, from + k));
                    start = from + k + 1;
                }
                _ => {}
            }
        }
        out.push((start, to));
        out
    }

    /// A capture group of a match of `re` on `from..to` of the mask, as the text says it.
    fn group<'a>(&'a self, caps: &Captures<'_>, i: usize, base: usize) -> Option<&'a str> {
        caps.get(i).map(|m| &self.s[base + m.start()..base + m.end()])
    }

    /// The string literal that starts at the quote at `at`: its value, and the offset after it.
    fn string_at(&self, at: usize) -> Parsed<(String, usize)> {
        read_string(&self.s, at, self.backslash)
    }

    /// The identifier at `at`: quoted with backticks, or bare. Its value, and the offset after it.
    fn ident_at(&self, at: usize) -> Parsed<(String, usize)> {
        let b = self.s.as_bytes();
        if b.get(at) == Some(&b'`') {
            let end = skip_quoted(b, at, false);
            let inner = &self.s[at + 1..end.saturating_sub(1).max(at + 1)];
            Ok((inner.replace("``", "`"), end))
        } else {
            let mut j = at;
            while j < b.len() && (b[j].is_ascii_alphanumeric() || b[j] == b'_' || b[j] == b'$' || b[j] >= 0x80) {
                j += 1;
            }
            if j == at {
                return Err(format!(
                    "an identifier was expected at {:?}",
                    &self.s[at..self.s.len().min(at + 20)]
                ));
            }
            Ok((self.s[at..j].to_string(), j))
        }
    }
}

/// A string literal as the server writes it: `'it''s'`, `'it\'s'`, `'C:\\tmp'`. Its value, and the offset after it.
fn read_string(text: &str, at: usize, backslash: bool) -> Parsed<(String, usize)> {
    let b = text.as_bytes();
    if b.get(at) != Some(&b'\'') {
        return Err(format!(
            "a string was expected at {:?}",
            &text[at..text.len().min(at + 20)]
        ));
    }
    let mut out: Vec<u8> = Vec::new();
    let mut j = at + 1;
    while j < b.len() {
        match b[j] {
            b'\\' if backslash && j + 1 < b.len() => {
                match b[j + 1] {
                    b'0' => out.push(0),
                    b'b' => out.push(8),
                    b'n' => out.push(b'\n'),
                    b'r' => out.push(b'\r'),
                    b't' => out.push(b'\t'),
                    b'Z' => out.push(26),
                    // \% and \_ keep their backslash: they are LIKE's escapes
                    b'%' => out.extend_from_slice(b"\\%"),
                    b'_' => out.extend_from_slice(b"\\_"),
                    other => out.push(other),
                }
                j += 2;
            }
            b'\'' if b.get(j + 1) == Some(&b'\'') => {
                out.push(b'\'');
                j += 2;
            }
            b'\'' => {
                let value = String::from_utf8(out).map_err(|_| "a string that is not UTF-8".to_string())?;
                return Ok((value, j + 1));
            }
            c => {
                out.push(c);
                j += 1;
            }
        }
    }
    Err("a string that is not closed".into())
}

// --- tables --------------------------------------------------------------------------------------------------------------

/// What `SHOW CREATE TABLE` says of a table.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub(crate) struct TableShow {
    pub columns: Vec<ColumnShow>,
    /// In the order the statement lists them.
    pub indexes: Vec<IndexShow>,
    /// The foreign keys' names, in the order the statement lists them.
    pub foreign_keys: Vec<String>,
    /// The checks, in the order the statement lists them.
    pub checks: Vec<CheckShow>,
    pub options: TableOptions,
    pub partitioning: Option<PartitioningShow>,
}

/// What a column's line says that the catalog does not.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub(crate) struct ColumnShow {
    pub name: String,
    /// The expression of `GENERATED ALWAYS AS (...)`, as written (quirk generated-escaped).
    pub generated_expression: Option<String>,
    /// The expression of `DEFAULT (...)`, as written (quirk catalog-escapes).
    pub default_expression: Option<String>,
    pub column_format: Option<String>,
    pub storage: Option<String>,
    pub compression_dictionary: Option<String>,
    pub engine_attribute: Option<String>,
    pub secondary_engine_attribute: Option<String>,
}

/// What an index's line says that the catalog does not.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub(crate) struct IndexShow {
    pub name: String,
    pub method: Option<String>,
    pub key_block_size: Option<i32>,
    pub parser: Option<String>,
    pub engine_attribute: Option<String>,
    pub secondary_engine_attribute: Option<String>,
}

/// A check's name and its expression between `CHECK (` and the parenthesis that closes it, as written.
#[derive(Clone, Debug, PartialEq, Eq)]
pub(crate) struct CheckShow {
    pub name: String,
    pub expression: String,
}

/// A table of a MERGE table's `UNION`.
#[derive(Clone, Debug, PartialEq, Eq)]
pub(crate) struct UnionTable {
    /// The database it is named in; none where it is named bare (the MERGE table's own).
    pub database: Option<String>,
    pub name: String,
}

/// The table options only the statement writes.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub(crate) struct TableOptions {
    pub auto_increment: Option<i64>,
    pub tablespace: Option<String>,
    pub union: Vec<UnionTable>,
    pub insert_method: Option<String>,
    pub connection: Option<String>,
    pub data_directory: Option<String>,
    pub index_directory: Option<String>,
    pub storage: Option<String>,
    pub engine_attribute: Option<String>,
    pub secondary_engine: Option<String>,
    pub secondary_engine_attribute: Option<String>,
}

/// The clauses of `PARTITION BY` the catalog does not give.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub(crate) struct PartitioningShow {
    pub key_algorithm: Option<i32>,
    pub sub_key_algorithm: Option<i32>,
    /// `PARTITIONS n`, where the statement counts its partitions and does not list them.
    pub partition_count: Option<i32>,
    /// `SUBPARTITIONS n`, where the statement counts a partition's subpartitions and does not list them.
    pub subpartition_count: Option<i32>,
    /// Each listed partition, in order.
    pub partitions: Vec<PartitionShow>,
}

/// A listed partition and its own options.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub(crate) struct PartitionShow {
    pub name: String,
    pub options: PartitionOptions,
    /// Its listed subpartitions, in order.
    pub subpartitions: Vec<SubpartitionShow>,
}

/// A listed subpartition and its own options.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub(crate) struct SubpartitionShow {
    pub name: String,
    pub options: PartitionOptions,
}

/// The options a partition or subpartition's clause writes.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub(crate) struct PartitionOptions {
    pub comment: Option<String>,
    pub engine: Option<String>,
    pub data_directory: Option<String>,
    pub index_directory: Option<String>,
    pub max_rows: Option<i64>,
    pub min_rows: Option<i64>,
    pub tablespace: Option<String>,
}

/// Reads `SHOW CREATE TABLE`'s text. The session reads strings with backslash escapes (its SQL mode is empty).
pub(crate) fn parse_table(create: &str) -> Parsed<TableShow> {
    let t = Text::new(create, true);
    let open = t.m.find('(').ok_or("no column list")?;
    let close = t.close(open).ok_or("the column list is not closed")?;
    let mut show = TableShow::default();
    for (from, to) in t.split(open + 1, close) {
        let item = t.cut(from, to);
        let lead = item.len() - item.trim_start().len();
        let (start, end) = (from + lead, to - (item.len() - item.trim_end().len()));
        if start >= end {
            continue;
        }
        let item_mask = &t.m[start..end];
        if item_mask.starts_with('`') {
            show.columns.push(parse_column(&t, start, end)?);
        } else if item_mask.starts_with("CONSTRAINT ") {
            parse_constraint(&t, start, end, &mut show)?;
        } else {
            show.indexes.push(parse_index(&t, start, end)?);
        }
    }
    let rest_from = close + 1;
    let partition_at = re!(r"(?:^|\s)PARTITION BY ")
        .find(&t.m[rest_from..])
        .map(|m| rest_from + m.start());
    let options_to = partition_at.unwrap_or(t.s.len());
    show.options = parse_table_options(&t, rest_from, options_to)?;
    if let Some(at) = partition_at {
        show.partitioning = Some(parse_partitioning(&t, at, t.s.len())?);
    }
    Ok(show)
}

fn parse_column(t: &Text, start: usize, end: usize) -> Parsed<ColumnShow> {
    let (name, after) = t.ident_at(start)?;
    let mut column = ColumnShow {
        name,
        ..ColumnShow::default()
    };
    let m = &t.m[after..end];
    if let Some(found) = m.find(" GENERATED ALWAYS AS (") {
        let open = after + found + " GENERATED ALWAYS AS ".len();
        let close = t.close(open).ok_or("a generated column's expression is not closed")?;
        column.generated_expression = Some(t.cut(open + 1, close).to_string());
    }
    if let Some(found) = m.find(" DEFAULT (") {
        let open = after + found + " DEFAULT ".len();
        let close = t.close(open).ok_or("a default's expression is not closed")?;
        column.default_expression = Some(t.cut(open + 1, close).to_string());
    }
    if let Some(c) = re!(r"\bCOLUMN_FORMAT (FIXED|DYNAMIC|COMPRESSED|DEFAULT)\b").captures(m) {
        column.column_format = t.group(&c, 1, after).map(str::to_string);
    }
    if let Some(c) = re!(r"\bSTORAGE (DISK|MEMORY)\b").captures(m) {
        column.storage = t.group(&c, 1, after).map(str::to_string);
    }
    if let Some(c) = re!(r"\bWITH COMPRESSION_DICTIONARY (`[^`]*`|\w+)").captures(m)
        && let Some(whole) = c.get(1)
    {
        column.compression_dictionary = Some(t.ident_at(after + whole.start())?.0);
    }
    column.engine_attribute = attribute(t, m, after, r"(?:^|\s)ENGINE_ATTRIBUTE\s*=?\s*'")?;
    column.secondary_engine_attribute = attribute(t, m, after, r"(?:^|\s)SECONDARY_ENGINE_ATTRIBUTE\s*=?\s*'")?;
    Ok(column)
}

/// The string after a clause such as `ENGINE_ATTRIBUTE='...'`, found by `pattern` (which ends at the opening quote).
fn attribute(t: &Text, mask_part: &str, base: usize, pattern: &str) -> Parsed<Option<String>> {
    let Ok(re) = Regex::new(pattern) else {
        return Err(format!("a pattern that does not compile: {pattern}"));
    };
    match re.find(mask_part) {
        Some(found) => Ok(Some(t.string_at(base + found.end() - 1)?.0)),
        None => Ok(None),
    }
}

fn parse_index(t: &Text, start: usize, end: usize) -> Parsed<IndexShow> {
    let m = &t.m[start..end];
    let (name, after_name) = if m.starts_with("PRIMARY KEY") {
        ("PRIMARY".to_string(), start + "PRIMARY KEY".len())
    } else {
        let key = re!(r"^(?:UNIQUE |FULLTEXT |SPATIAL )?KEY ").find(m).ok_or_else(|| {
            format!("a line of the column list that is neither a column, a key nor a constraint: {m}")
        })?;
        t.ident_at(start + key.end())?
    };
    let open = after_name + t.m[after_name..end].find('(').ok_or("an index without its parts")?;
    let close = t.close(open).ok_or("an index's parts are not closed")?;
    let m = &t.m[close + 1..end];
    let mut index = IndexShow {
        name,
        ..IndexShow::default()
    };
    if let Some(c) = re!(r"\bUSING (BTREE|HASH)\b").captures(m) {
        index.method = t.group(&c, 1, close + 1).map(str::to_string);
    }
    if let Some(c) = re!(r"\bKEY_BLOCK_SIZE\s*=\s*(\d+)").captures(m) {
        index.key_block_size = t.group(&c, 1, close + 1).and_then(|n| n.parse().ok());
    }
    if let Some(c) = re!(r"\bWITH PARSER (`[^`]*`|\w+)").captures(m)
        && let Some(whole) = c.get(1)
    {
        index.parser = Some(t.ident_at(close + 1 + whole.start())?.0);
    }
    index.engine_attribute = attribute(t, m, close + 1, r"(?:^|\s)ENGINE_ATTRIBUTE\s*=?\s*'")?;
    index.secondary_engine_attribute = attribute(t, m, close + 1, r"(?:^|\s)SECONDARY_ENGINE_ATTRIBUTE\s*=?\s*'")?;
    Ok(index)
}

fn parse_constraint(t: &Text, start: usize, end: usize, show: &mut TableShow) -> Parsed<()> {
    let (name, after) = t.ident_at(start + "CONSTRAINT ".len())?;
    let m = &t.m[after..end];
    if m.trim_start().starts_with("FOREIGN KEY") {
        show.foreign_keys.push(name);
    } else if m.trim_start().starts_with("CHECK") {
        let open = after + m.find('(').ok_or("a check without its expression")?;
        let close = t.close(open).ok_or("a check's expression is not closed")?;
        show.checks.push(CheckShow {
            name,
            expression: t.cut(open + 1, close).to_string(),
        });
    } else {
        return Err(format!(
            "a constraint that is neither a foreign key nor a check: {name}"
        ));
    }
    Ok(())
}

fn parse_table_options(t: &Text, from: usize, to: usize) -> Parsed<TableOptions> {
    let m = &t.m[from..to];
    let mut options = TableOptions::default();
    if let Some(c) = re!(r"(?:^|\s)AUTO_INCREMENT\s*=\s*(\d+)").captures(m) {
        options.auto_increment = t.group(&c, 1, from).and_then(|n| n.parse().ok());
    }
    if let Some(found) = re!(r"(?:^|\s)TABLESPACE\s+`").find(m) {
        options.tablespace = Some(t.ident_at(from + found.end() - 1)?.0);
    }
    if let Some(found) = re!(r"(?:^|\s)UNION\s*=\s*\(").find(m) {
        let open = from + found.end() - 1;
        let close = t.close(open).ok_or("a UNION is not closed")?;
        for (a, b) in t.split(open + 1, close) {
            let lead = a + (t.cut(a, b).len() - t.cut(a, b).trim_start().len());
            let (first, after) = t.ident_at(lead)?;
            if t.s.as_bytes().get(after) == Some(&b'.') {
                options.union.push(UnionTable {
                    database: Some(first),
                    name: t.ident_at(after + 1)?.0,
                });
            } else {
                options.union.push(UnionTable {
                    database: None,
                    name: first,
                });
            }
        }
    }
    if let Some(c) = re!(r"(?:^|\s)INSERT_METHOD\s*=\s*(\w+)").captures(m) {
        options.insert_method = t.group(&c, 1, from).map(str::to_string);
    }
    options.connection = attribute(t, m, from, r"(?:^|\s)CONNECTION\s*=\s*'")?;
    options.data_directory = attribute(t, m, from, r"(?:^|\s)DATA DIRECTORY\s*=\s*'")?;
    options.index_directory = attribute(t, m, from, r"(?:^|\s)INDEX DIRECTORY\s*=\s*'")?;
    if let Some(c) = re!(r"(?:^|\s)STORAGE (DISK|MEMORY)\b").captures(m) {
        options.storage = t.group(&c, 1, from).map(str::to_string);
    }
    options.engine_attribute = attribute(t, m, from, r"(?:^|\s)ENGINE_ATTRIBUTE\s*=\s*'")?;
    if let Some(c) = re!(r"(?:^|\s)SECONDARY_ENGINE\s*=\s*(\w+)").captures(m) {
        options.secondary_engine = t.group(&c, 1, from).map(str::to_string);
    }
    options.secondary_engine_attribute = attribute(t, m, from, r"(?:^|\s)SECONDARY_ENGINE_ATTRIBUTE\s*=\s*'")?;
    Ok(options)
}

fn parse_partitioning(t: &Text, from: usize, to: usize) -> Parsed<PartitioningShow> {
    let m = &t.m[from..to];
    let mut show = PartitioningShow::default();
    if let Some(c) = re!(r"(?:^|\s)PARTITION BY (?:LINEAR )?KEY ALGORITHM\s*=\s*(\d)").captures(m) {
        show.key_algorithm = t.group(&c, 1, from).and_then(|n| n.parse().ok());
    }
    if let Some(c) = re!(r"\bSUBPARTITION BY (?:LINEAR )?KEY ALGORITHM\s*=\s*(\d)").captures(m) {
        show.sub_key_algorithm = t.group(&c, 1, from).and_then(|n| n.parse().ok());
    }
    // the listed partitions: the first parenthesis at depth zero whose content starts with PARTITION
    let mut list = None;
    let mut depth = 0usize;
    for (k, c) in m.bytes().enumerate() {
        match c {
            b'(' => {
                if depth == 0 && re!(r"^\(\s*PARTITION\s").is_match(&m[k..]) {
                    list = Some(from + k);
                    break;
                }
                depth += 1;
            }
            b')' => depth = depth.saturating_sub(1),
            _ => {}
        }
    }
    let header_to = list.map_or(to, |open| open);
    let header = &t.m[from..header_to];
    if let Some(c) = re!(r"(?:^|\s)PARTITIONS\s+(\d+)").captures(header) {
        show.partition_count = t.group(&c, 1, from).and_then(|n| n.parse().ok());
    }
    if let Some(c) = re!(r"\bSUBPARTITIONS\s+(\d+)").captures(header) {
        show.subpartition_count = t.group(&c, 1, from).and_then(|n| n.parse().ok());
    }
    if let Some(open) = list {
        let close = t.close(open).ok_or("the list of partitions is not closed")?;
        for (a, b) in t.split(open + 1, close) {
            show.partitions.push(parse_partition(t, a, b)?);
        }
    }
    Ok(show)
}

/// One `PARTITION name VALUES ... options (SUBPARTITION ...)`. A partition's name is written bare or in backticks.
fn parse_partition(t: &Text, from: usize, to: usize) -> Parsed<PartitionShow> {
    let m = &t.m[from..to];
    let head = re!(r"^\s*PARTITION\s+").find(m).ok_or("a partition without its name")?;
    let (name, mut at) = t.ident_at(from + head.end())?;
    // VALUES LESS THAN MAXVALUE | VALUES LESS THAN (...) | VALUES IN (...)
    if let Some(values) = re!(r"^\s*VALUES\s+(?:LESS THAN\s+MAXVALUE|LESS THAN\s*\(|IN\s*\()").find(&t.m[at..to]) {
        at += values.end();
        if t.m.as_bytes()[at - 1] == b'(' {
            at = t.close(at - 1).ok_or("a VALUES list is not closed")? + 1;
        }
    }
    // the subpartitions: a parenthesis that starts with SUBPARTITION
    let sub_open = {
        let mut found = None;
        let mut depth = 0usize;
        for (k, c) in t.m[at..to].bytes().enumerate() {
            match c {
                b'(' => {
                    if depth == 0 && re!(r"^\(\s*SUBPARTITION\s").is_match(&t.m[at + k..to]) {
                        found = Some(at + k);
                        break;
                    }
                    depth += 1;
                }
                b')' => depth = depth.saturating_sub(1),
                _ => {}
            }
        }
        found
    };
    let options_to = sub_open.unwrap_or(to);
    let mut part = PartitionShow {
        name,
        options: partition_options(t, at, options_to)?,
        subpartitions: Vec::new(),
    };
    if let Some(open) = sub_open {
        let close = t.close(open).ok_or("the list of subpartitions is not closed")?;
        for (a, b) in t.split(open + 1, close) {
            let m = &t.m[a..b];
            let head = re!(r"^\s*SUBPARTITION\s+")
                .find(m)
                .ok_or("a subpartition without its name")?;
            let (name, after) = t.ident_at(a + head.end())?;
            part.subpartitions.push(SubpartitionShow {
                name,
                options: partition_options(t, after, b)?,
            });
        }
    }
    Ok(part)
}

fn partition_options(t: &Text, from: usize, to: usize) -> Parsed<PartitionOptions> {
    let m = &t.m[from..to];
    let mut o = PartitionOptions {
        comment: attribute(t, m, from, r"(?:^|\s)COMMENT\s*=?\s*'")?,
        data_directory: attribute(t, m, from, r"(?:^|\s)DATA DIRECTORY\s*=?\s*'")?,
        index_directory: attribute(t, m, from, r"(?:^|\s)INDEX DIRECTORY\s*=?\s*'")?,
        ..PartitionOptions::default()
    };
    if let Some(c) = re!(r"(?:^|\s)ENGINE\s*=?\s*(\w+)").captures(m) {
        o.engine = t.group(&c, 1, from).map(str::to_string);
    }
    if let Some(c) = re!(r"(?:^|\s)MAX_ROWS\s*=?\s*(\d+)").captures(m) {
        o.max_rows = t.group(&c, 1, from).and_then(|n| n.parse().ok());
    }
    if let Some(c) = re!(r"(?:^|\s)MIN_ROWS\s*=?\s*(\d+)").captures(m) {
        o.min_rows = t.group(&c, 1, from).and_then(|n| n.parse().ok());
    }
    if let Some(c) = re!(r"(?:^|\s)TABLESPACE\s*=?\s*(`[^`]*`|\w+)").captures(m)
        && let Some(whole) = c.get(1)
    {
        o.tablespace = Some(t.ident_at(from + whole.start())?.0);
    }
    Ok(o)
}

// --- views ---------------------------------------------------------------------------------------------------------------

/// What `SHOW CREATE VIEW` says of a view.
#[derive(Clone, Debug, PartialEq, Eq)]
pub(crate) struct ViewShow {
    pub algorithm: String,
    /// The query after `AS`, without its `WITH ... CHECK OPTION`, and with the view's own database left out of every
    /// name (quirk view-qualified), so it is the query as written from inside the database.
    pub definition: String,
    /// The same query as the server wrote it, read from outside its database: every name qualified by its database. On
    /// 5.7, which has no `VIEW_TABLE_USAGE`, what the view reads is found here, its own database's names among them.
    pub qualified: String,
}

/// Reads `SHOW CREATE VIEW`'s text of a view of `database`.
pub(crate) fn parse_view(create: &str, database: &str) -> Parsed<ViewShow> {
    let t = Text::new(create, true);
    let head = re!(r"^CREATE\s+(?:ALGORITHM=(\w+)\s+)?(?:DEFINER=\S+\s+)?(?:SQL SECURITY \w+\s+)?VIEW\s+(?:`[^`]*`\.)?`[^`]*`\s+AS\s+")
        .captures(&t.m)
        .ok_or("a view's statement that does not start as one")?;
    let end = head.get(0).map_or(0, |m| m.end());
    let algorithm = t.group(&head, 1, 0).unwrap_or("UNDEFINED").to_string();
    let mut definition = t.cut(end, t.s.len());
    for option in [" WITH CASCADED CHECK OPTION", " WITH LOCAL CHECK OPTION"] {
        if let Some(stripped) = definition.strip_suffix(option) {
            definition = stripped;
        }
    }
    Ok(ViewShow {
        algorithm,
        definition: unqualify(definition, database),
        qualified: definition.to_string(),
    })
}

/// A query with its own database's name left out of every dotted name: only the first name of a dotted run can be the
/// database, so `other`.`shop` keeps `shop`, a table of another database that is named like this one.
pub(crate) fn unqualify(definition: &str, database: &str) -> String {
    let b = definition.as_bytes();
    let mut out: Vec<u8> = Vec::with_capacity(b.len());
    let mut i = 0;
    let mut after_dot = false;
    while i < b.len() {
        match b[i] {
            b'\'' | b'"' => {
                let end = skip_quoted(b, i, true).min(b.len());
                out.extend_from_slice(&b[i..end]);
                i = end;
                after_dot = false;
            }
            b'`' => {
                let end = skip_quoted(b, i, false).min(b.len());
                let name = definition[i + 1..end.saturating_sub(1).max(i + 1)].replace("``", "`");
                if !after_dot && name == database && b.get(end) == Some(&b'.') {
                    // the database and its dot are left out; what follows is the second name of the run, never a database
                    i = end + 1;
                    after_dot = true;
                } else {
                    out.extend_from_slice(&b[i..end]);
                    i = end;
                    after_dot = false;
                }
            }
            b'.' => {
                out.push(b'.');
                i += 1;
                after_dot = true;
            }
            c if c.is_ascii_alphanumeric() || c == b'_' || c == b'$' || c >= 0x80 => {
                let start = i;
                while i < b.len() && (b[i].is_ascii_alphanumeric() || b[i] == b'_' || b[i] == b'$' || b[i] >= 0x80) {
                    i += 1;
                }
                out.extend_from_slice(&b[start..i]);
                after_dot = false;
            }
            c => {
                out.push(c);
                i += 1;
                after_dot = false;
            }
        }
    }
    String::from_utf8(out).unwrap_or_else(|e| String::from_utf8_lossy(e.as_bytes()).into_owned())
}

// --- routines ------------------------------------------------------------------------------------------------------------

/// What `SHOW CREATE PROCEDURE` or `FUNCTION` says of a routine.
#[derive(Clone, Debug, PartialEq, Eq)]
pub(crate) struct RoutineShow {
    /// The text between the parentheses after its name, as written.
    pub parameter_list: String,
    /// A function's `RETURNS` type, as written.
    pub returns: Option<String>,
    /// What follows its characteristics lines, as the server writes it.
    pub body: String,
}

/// Reads `SHOW CREATE PROCEDURE` or `FUNCTION`'s text. `sql_mode` is the routine's own: under `NO_BACKSLASH_ESCAPES`
/// a backslash in its comment is a backslash.
pub(crate) fn parse_routine(create: &str, kind: RoutineKind, sql_mode: &str) -> Parsed<RoutineShow> {
    let t = Text::new(create, !sql_mode.split(',').any(|m| m == "NO_BACKSLASH_ESCAPES"));
    let head = match kind {
        RoutineKind::Procedure => re!(r"\bPROCEDURE\s+(?:`[^`]*`\.)?`[^`]*`\("),
        RoutineKind::Function => re!(r"\bFUNCTION\s+(?:`[^`]*`\.)?`[^`]*`\("),
    }
    .find(&t.m)
    .ok_or("a routine's statement that does not name it")?;
    let open = head.end() - 1;
    let close = t.close(open).ok_or("a parameter list is not closed")?;
    let parameter_list = t.cut(open + 1, close).to_string();
    let mut at = close + 1;
    let mut returns = None;
    if kind == RoutineKind::Function {
        let found = re!(r"^\s*RETURNS ")
            .find(&t.m[at..])
            .ok_or("a function without its RETURNS")?;
        let line_end = t.m[at..].find('\n').map_or(t.s.len(), |n| at + n);
        returns = Some(t.cut(at + found.end(), line_end).trim_end().to_string());
        at = line_end;
    }
    // the characteristics, one to a line, then the body
    if t.m.as_bytes().get(at) == Some(&b'\n') {
        at += 1;
    }
    loop {
        let m = &t.m[at..];
        if let Some(found) = re!(r"^    (?:DETERMINISTIC|NOT DETERMINISTIC|CONTAINS SQL|NO SQL|READS SQL DATA|MODIFIES SQL DATA|SQL SECURITY (?:DEFINER|INVOKER)|LANGUAGE \w+)\n").find(m) {
            at += found.end();
        } else if let Some(found) = re!(r"^    COMMENT ").find(m) {
            let (_, after) = t.string_at(at + found.end())?;
            at = after;
            if t.m.as_bytes().get(at) == Some(&b'\n') {
                at += 1;
            }
        } else {
            break;
        }
    }
    Ok(RoutineShow {
        parameter_list,
        returns,
        body: t.cut(at, t.s.len()).to_string(),
    })
}

// --- accounts ------------------------------------------------------------------------------------------------------------

/// What `SHOW CREATE USER` says of an account or role. The password's hash is the server's own, exactly: the value of
/// its quoted string, or the `0x` hex literal the session asked for with `print_identified_with_as_hex`.
#[derive(Clone, Debug, PartialEq, Eq)]
pub(crate) struct AccountShow {
    pub auth_plugin: Option<String>,
    pub auth_string: Option<String>,
    pub ssl_type: String,
    pub ssl_cipher: Option<String>,
    pub x509_issuer: Option<String>,
    pub x509_subject: Option<String>,
    pub max_queries_per_hour: i32,
    pub max_updates_per_hour: i32,
    pub max_connections_per_hour: i32,
    pub max_user_connections: i32,
    /// `DEFAULT`, `NEVER`, `INTERVAL n DAY`; empty when written bare; none when not written.
    pub password_expire: Option<String>,
    pub password_history: Option<String>,
    pub password_reuse_interval: Option<String>,
    /// `DEFAULT`, `OPTIONAL`; empty when written bare (required).
    pub password_require_current: Option<String>,
    pub failed_login_attempts: Option<i32>,
    pub password_lock_time: Option<String>,
    pub locked: bool,
    /// `ATTRIBUTE '...'`'s JSON text.
    pub attributes: Option<String>,
}

impl AccountShow {
    /// What `CREATE ROLE` makes: locked, expired and with no hash.
    pub(crate) fn is_role(&self) -> bool {
        self.locked && self.password_expire.as_deref() == Some("") && self.auth_string.is_none()
    }
}

/// Reads `SHOW CREATE USER`'s text. A fact the account has that this reader does not know (a second factor, a
/// comment) is an error, never dropped.
pub(crate) fn parse_account(create: &str) -> Parsed<AccountShow> {
    let t = Text::new(create, true);
    let m = t.m.as_str();
    if re!(r"\bAND IDENTIFIED\b|\bINITIAL AUTHENTICATION\b|\bFACTOR\b").is_match(m) {
        return Err("an account with more than one authentication factor".into());
    }
    if re!(r"(?:^|\s)COMMENT\s+'").is_match(m) {
        return Err("an account with a COMMENT, which the mapping does not hold".into());
    }
    let mut a = AccountShow {
        auth_plugin: None,
        auth_string: None,
        ssl_type: "NONE".into(),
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
    };
    if let Some(found) = re!(r"\bIDENTIFIED WITH\s+'").find(m) {
        let (plugin, after) = t.string_at(found.end() - 1)?;
        a.auth_plugin = Some(plugin);
        if let Some(as_at) = re!(r"^\s+AS\s+").find(&m[after..]) {
            let value_at = after + as_at.end();
            if let Some(hex) = re!(r"^0x[0-9A-Fa-f]*").find(&m[value_at..]) {
                a.auth_string = Some(t.cut(value_at, value_at + hex.end()).to_string());
            } else {
                a.auth_string = Some(t.string_at(value_at)?.0);
            }
        }
    }
    if let Some(c) = re!(r"(?:^|\s)REQUIRE (NONE|SSL|X509)\b").captures(m) {
        a.ssl_type = t.group(&c, 1, 0).unwrap_or("NONE").to_string();
    } else if re!(r"(?:^|\s)REQUIRE\s+(?:ISSUER|SUBJECT|CIPHER)\s+'").is_match(m) {
        a.ssl_type = "SPECIFIED".into();
        for (word, slot) in [
            ("ISSUER", &mut a.x509_issuer),
            ("SUBJECT", &mut a.x509_subject),
            ("CIPHER", &mut a.ssl_cipher),
        ] {
            let Ok(re) = Regex::new(&format!(r"(?:^|\s){word}\s+'")) else {
                continue;
            };
            if let Some(found) = re.find(m) {
                *slot = Some(t.string_at(found.end() - 1)?.0);
            }
        }
    }
    for (word, slot) in [
        ("MAX_QUERIES_PER_HOUR", &mut a.max_queries_per_hour),
        ("MAX_UPDATES_PER_HOUR", &mut a.max_updates_per_hour),
        ("MAX_CONNECTIONS_PER_HOUR", &mut a.max_connections_per_hour),
        ("MAX_USER_CONNECTIONS", &mut a.max_user_connections),
    ] {
        let Ok(re) = Regex::new(&format!(r"\b{word}\s+(\d+)")) else {
            continue;
        };
        if let Some(c) = re.captures(m) {
            *slot = t.group(&c, 1, 0).and_then(|n| n.parse().ok()).unwrap_or(0);
        }
    }
    if let Some(c) = re!(r"(?:^|\s)PASSWORD EXPIRE(?:\s+(DEFAULT|NEVER|INTERVAL\s+\d+\s+DAY))?").captures(m) {
        a.password_expire = Some(t.group(&c, 1, 0).unwrap_or("").to_string());
    }
    if let Some(c) = re!(r"(?:^|\s)PASSWORD HISTORY\s+(DEFAULT|\d+)").captures(m) {
        a.password_history = t.group(&c, 1, 0).map(str::to_string);
    }
    if let Some(c) = re!(r"(?:^|\s)PASSWORD REUSE INTERVAL\s+(DEFAULT|\d+\s+DAY)").captures(m) {
        a.password_reuse_interval = t.group(&c, 1, 0).map(str::to_string);
    }
    if let Some(c) = re!(r"(?:^|\s)PASSWORD REQUIRE CURRENT(?:\s+(DEFAULT|OPTIONAL))?").captures(m) {
        a.password_require_current = Some(t.group(&c, 1, 0).unwrap_or("").to_string());
    }
    if let Some(c) = re!(r"(?:^|\s)FAILED_LOGIN_ATTEMPTS\s+(\d+)").captures(m) {
        a.failed_login_attempts = t.group(&c, 1, 0).and_then(|n| n.parse().ok());
    }
    if let Some(c) = re!(r"(?:^|\s)PASSWORD_LOCK_TIME\s+(\d+|UNBOUNDED)").captures(m) {
        a.password_lock_time = t.group(&c, 1, 0).map(str::to_string);
    }
    a.locked = re!(r"(?:^|\s)ACCOUNT LOCK\b").is_match(m);
    if let Some(found) = re!(r"(?:^|\s)ATTRIBUTE\s+'").find(m) {
        a.attributes = Some(t.string_at(found.end() - 1)?.0);
    }
    Ok(a)
}

#[cfg(test)]
mod tests {
    use super::*;

    // Every fixture is text a live server gave (tools/mysql/show_server_output.py, 2026-11-28), pasted as it came, with the server
    // beside it: rule no-invented-fixture. `mysql -B` prints a backslash as two, so a backslash here is the server's own.

    /// MySQL 5.7.44: SHOW CREATE USER 'app'@'%' (the hash is text, quoted).
    const USER_57: &str = r#"CREATE USER 'app'@'%' IDENTIFIED WITH 'mysql_native_password' AS '*9DC251FAD1B8F4FF61C82DDF149351CE221960DC' REQUIRE SSL WITH MAX_QUERIES_PER_HOUR 5000 MAX_USER_CONNECTIONS 20 PASSWORD EXPIRE INTERVAL 90 DAY ACCOUNT UNLOCK"#;

    /// MySQL 8.0.46: SET SESSION print_identified_with_as_hex = ON; SHOW CREATE USER 'app'@'%' (the hash is binary).
    const USER_80_HEX: &str = r#"CREATE USER `app`@`%` IDENTIFIED WITH 'caching_sha2_password' AS 0x24412430303524615C5750355B0F7221084E5960180C5507444E4E7966674D35342F2F2F2F786C6D526467526B56656A3065684F6361312F48553269672E474F48484A77642E DEFAULT ROLE `reader`@`%` REQUIRE SSL WITH MAX_QUERIES_PER_HOUR 5000 MAX_USER_CONNECTIONS 20 PASSWORD EXPIRE INTERVAL 90 DAY ACCOUNT UNLOCK PASSWORD HISTORY DEFAULT PASSWORD REUSE INTERVAL DEFAULT PASSWORD REQUIRE CURRENT DEFAULT"#;

    /// MySQL 8.0.46: the same statement for an account whose hash holds a quote byte (0x27, in "I'3"): the account was
    /// made from a hash another 8.0.46 server had made for one of 400 accounts (one in about thirteen holds a quote byte).
    const USER_80_QUOTE: &str = r#"CREATE USER `q_quote`@`%` IDENTIFIED WITH 'caching_sha2_password' AS 0x2441243030352426572D2329596D3C1D091F5050676160492733237A544C543632722F335A6F6544416A5250462F6467623631464D4876505770444C4E5452726B3669466C2F REQUIRE NONE PASSWORD EXPIRE DEFAULT ACCOUNT UNLOCK PASSWORD HISTORY DEFAULT PASSWORD REUSE INTERVAL DEFAULT PASSWORD REQUIRE CURRENT DEFAULT"#;

    /// MySQL 8.0.46: an account made with PASSWORD REQUIRE CURRENT written bare (hex hash).
    const USER_80_REQUIRE_CURRENT: &str = r#"CREATE USER `auditor`@`%` IDENTIFIED WITH 'caching_sha2_password' AS 0x2441243030352465214E0A19366E3001444A715F03091A05036C28704A31682E4E774D66583447564A4B616A7A3958654B4744564D784E475254506261496C52336F55576B33 REQUIRE NONE PASSWORD EXPIRE DEFAULT ACCOUNT UNLOCK PASSWORD HISTORY DEFAULT PASSWORD REUSE INTERVAL DEFAULT PASSWORD REQUIRE CURRENT"#;

    /// MySQL 8.0.46: SHOW CREATE TABLE shop.sales: its subpartitions are counted (SUBPARTITIONS 2), not listed.
    const SALES: &str = r#"CREATE TABLE `sales` (
  `id` int NOT NULL,
  `sold` date NOT NULL,
  `region` varchar(8) COLLATE utf8mb4_unicode_ci NOT NULL,
  `amount` decimal(10,2) DEFAULT NULL,
  PRIMARY KEY (`id`,`sold`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci
/*!50100 PARTITION BY RANGE (year(`sold`))
SUBPARTITION BY HASH (`id`)
SUBPARTITIONS 2
(PARTITION p2023 VALUES LESS THAN (2024) COMMENT = 'last year' ENGINE = InnoDB,
 PARTITION p2024 VALUES LESS THAN (2025) ENGINE = InnoDB,
 PARTITION pmax VALUES LESS THAN MAXVALUE ENGINE = InnoDB) */"#;

    /// MySQL 8.0.46: SHOW CREATE TABLE shop.sales_named: its subpartitions are named one by one, and the server writes
    /// every name bare.
    const SALES_NAMED: &str = r#"CREATE TABLE `sales_named` (
  `id` int NOT NULL,
  `sold` date NOT NULL,
  PRIMARY KEY (`id`,`sold`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci
/*!50100 PARTITION BY RANGE (year(`sold`))
SUBPARTITION BY HASH (`id`)
(PARTITION p_old VALUES LESS THAN (2024)
 (SUBPARTITION s_old_a COMMENT = 'old' ENGINE = InnoDB,
  SUBPARTITION s_old_b COMMENT = 'second' ENGINE = InnoDB),
 PARTITION p_new VALUES LESS THAN MAXVALUE
 (SUBPARTITION s_new_a ENGINE = InnoDB,
  SUBPARTITION s_new_b ENGINE = InnoDB)) */"#;

    /// MySQL 8.0.46: SHOW CREATE TABLE shop.labels: a default and a check holding strings.
    const LABELS: &str = r#"CREATE TABLE `labels` (
  `id` int NOT NULL,
  `state` varchar(8) NOT NULL DEFAULT 'live',
  `tag` varchar(10) NOT NULL DEFAULT (concat(_utf8mb4'x',_utf8mb4'-',_utf8mb4'y')),
  PRIMARY KEY (`id`),
  CONSTRAINT `chk_state` CHECK ((`state` in (_utf8mb4'live',_utf8mb4'gone',_utf8mb4'it\'s')))
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci"#;

    /// MySQL 8.0.46: SHOW CREATE VIEW shop.v_dotted, of a view of database `shop` that reads `shop`.`shop`, a table named
    /// like its own database, and `other`.`shop`, a table of another database named the same.
    const VIEW_DOTTED: &str = r#"CREATE ALGORITHM=UNDEFINED DEFINER=`root`@`localhost` SQL SECURITY DEFINER VIEW `shop`.`v_dotted` AS select `shop`.`shop`.`id` AS `a`,`other`.`shop`.`id` AS `b` from (`shop`.`shop` join `other`.`shop` on((1 = 1)))"#;

    #[test]
    fn an_account_s_hash_is_kept_exactly_as_the_server_writes_it_a_quoted_one_a_binary_one_in_hex_and_one_holding_a_doubled_quote()
     {
        // a quoted one
        let text = parse_account(USER_57).expect("5.7's account");
        assert_eq!(text.auth_plugin.as_deref(), Some("mysql_native_password"));
        assert_eq!(
            text.auth_string.as_deref(),
            Some("*9DC251FAD1B8F4FF61C82DDF149351CE221960DC")
        );
        // a binary one, in hex: the literal as the server wrote it, unquoted
        let binary = parse_account(USER_80_HEX).expect("8.0's account");
        assert_eq!(binary.auth_plugin.as_deref(), Some("caching_sha2_password"));
        assert_eq!(
            binary.auth_string.as_deref(),
            Some(
                "0x24412430303524615C5750355B0F7221084E5960180C5507444E4E7966674D35342F2F2F2F786C6D526467526B56656A3065684F6361312F48553269672E474F48484A77642E"
            )
        );
        // one holding a quote: its bytes are kept whole, the quote byte (27) among them, not cut where a quote would end
        // a string
        let quote = parse_account(USER_80_QUOTE).expect("an account whose hash holds a quote");
        let hash = quote.auth_string.expect("its hash");
        assert!(
            hash.starts_with("0x2441243030352426572D2329596D3C1D091F50506761604927"),
            "{hash}"
        );
        assert!(
            hash.as_bytes()["0x".len()..].chunks(2).any(|byte| byte == b"27"),
            "{hash}"
        );
        // and a quoted string reads an escaped quote and a doubled one as one quote, a doubled backslash as one
        assert_eq!(read_string(r"'it\'s'", 0, true).map(|(v, _)| v), Ok("it's".to_string()));
        assert_eq!(read_string("'it''s'", 0, true).map(|(v, _)| v), Ok("it's".to_string()));
        assert_eq!(
            read_string(r"'C:\\ops'", 0, true).map(|(v, _)| v),
            Ok(r"C:\ops".to_string())
        );
    }

    #[test]
    fn partition_and_subpartition_names_written_bare_are_read_with_their_own_options_and_a_subpartition_count_is_not_a_listed_subpartition()
     {
        // counted subpartitions: the partitions are listed, the subpartitions are only a count
        let counted = parse_table(SALES).expect("sales").partitioning.expect("partitioned");
        assert_eq!(counted.subpartition_count, Some(2));
        assert_eq!(counted.partition_count, None);
        let names: Vec<&str> = counted.partitions.iter().map(|p| p.name.as_str()).collect();
        assert_eq!(names, ["p2023", "p2024", "pmax"]);
        assert_eq!(counted.partitions[0].options.comment.as_deref(), Some("last year"));
        assert_eq!(counted.partitions[0].options.engine.as_deref(), Some("InnoDB"));
        assert!(counted.partitions.iter().all(|p| p.subpartitions.is_empty()));
        // listed subpartitions: each keeps its own options, and the partition has none of theirs
        let listed = parse_table(SALES_NAMED)
            .expect("sales_named")
            .partitioning
            .expect("partitioned");
        assert_eq!(listed.subpartition_count, None);
        let old = &listed.partitions[0];
        assert_eq!(old.name, "p_old");
        assert_eq!(old.options.comment, None);
        let subs: Vec<(&str, Option<&str>, Option<&str>)> = old
            .subpartitions
            .iter()
            .map(|s| {
                (
                    s.name.as_str(),
                    s.options.comment.as_deref(),
                    s.options.engine.as_deref(),
                )
            })
            .collect();
        assert_eq!(
            subs,
            [
                ("s_old_a", Some("old"), Some("InnoDB")),
                ("s_old_b", Some("second"), Some("InnoDB"))
            ]
        );
        let new: Vec<&str> = listed.partitions[1]
            .subpartitions
            .iter()
            .map(|s| s.name.as_str())
            .collect();
        assert_eq!(new, ["s_new_a", "s_new_b"]);
    }

    #[test]
    fn a_check_and_an_expression_default_are_read_as_show_create_table_writes_them_not_as_the_catalog_escapes_them() {
        let table = parse_table(LABELS).expect("labels");
        // the catalog gives the default as concat(_utf8mb4\'x\',...) and the check with \' escaped again: the statement's
        // text is the one the server loads
        assert_eq!(
            table.columns[2].default_expression.as_deref(),
            Some("concat(_utf8mb4'x',_utf8mb4'-',_utf8mb4'y')")
        );
        assert_eq!(table.columns[1].default_expression, None);
        assert_eq!(table.checks.len(), 1);
        assert_eq!(table.checks[0].name, "chk_state");
        assert_eq!(
            table.checks[0].expression,
            r"(`state` in (_utf8mb4'live',_utf8mb4'gone',_utf8mb4'it\'s'))"
        );
    }

    #[test]
    fn only_the_first_name_of_a_dotted_run_is_a_view_s_own_database_when_its_definition_is_unqualified() {
        let view = parse_view(VIEW_DOTTED, "shop").expect("v_dotted");
        assert_eq!(view.algorithm, "UNDEFINED");
        // `shop`.`shop`.`id` is database, table, column: only the database goes; `other`.`shop`.`id` is another
        // database's table named like this one, and keeps both its names
        assert_eq!(
            view.definition,
            "select `shop`.`id` AS `a`,`other`.`shop`.`id` AS `b` from (`shop` join `other`.`shop` on((1 = 1)))"
        );
    }

    #[test]
    fn a_bare_password_require_current_is_kept_as_required() {
        let bare = parse_account(USER_80_REQUIRE_CURRENT).expect("auditor");
        assert_eq!(bare.password_require_current.as_deref(), Some(""));
        // written with its option it is the option
        let written = parse_account(USER_80_HEX).expect("app");
        assert_eq!(written.password_require_current.as_deref(), Some("DEFAULT"));
    }
}
