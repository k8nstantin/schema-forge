//! What each body of a design states about the design's objects (task SF-158, step 10; decision insight-layer): which
//! procedures it calls, which stored functions, which tables it reads, writes, makes, changes or drops, each fact with
//! the line and the statement it was read from; and the table each trigger is on.
//!
//! A body is read as MySQL reads it, by a tokenizer of its own ([`tokens`]): comments say nothing, except a version
//! comment (`/*!80000 ... */`), whose text is code; strings and quoted names are kept whole, so nothing inside a string
//! is taken for SQL. The facts are then found by the statements that state them ([`Reader`]); names resolve in the
//! namespace they are qualified by, or in the object's own. A body that prepares SQL has its strings read as SQL too,
//! and a name `CONCAT` builds from fixed parts and values becomes a LIKE pattern of the fixed parts.

use std::collections::{BTreeSet, HashMap, HashSet};

use schema_forge_engine::{BodyLink, Evidence, LinkVerb};
use uuid::Uuid;

use crate::design_loader::Design;

/// Every fact of every body of the design, in the order of the design's objects and, within one, of its body.
pub(crate) fn read(design: &Design) -> Vec<BodyLink> {
    let names = Names::of(design);
    let r = &design.rows;
    let mut out = Vec::new();
    for o in &r.objects {
        let ansi = |mode: &str| mode.split(',').any(|m| m == "ANSI_QUOTES" || m == "ANSI");
        let (body, ansi_quotes) = match o.kind.as_str() {
            "procedure" | "function" => match design.maps.mysql_routine.get(&o.id) {
                Some(&i) => (r.mysql_routines[i].body.as_str(), ansi(&r.mysql_routines[i].sql_mode)),
                None => continue,
            },
            "trigger" => {
                if let Some(table) = o.parent {
                    out.push(BodyLink {
                        object: o.id,
                        verb: LinkVerb::On,
                        target: Some(table),
                        target_namespace: names.namespace_of(o.namespace).map(str::to_owned),
                        target_name: design.maps.object.get(&table).map(|&t| r.objects[t].name.clone()),
                        pattern: None,
                        evidence: None,
                    });
                }
                match design.maps.mysql_trigger.get(&o.id) {
                    Some(&i) => (r.mysql_triggers[i].body.as_str(), ansi(&r.mysql_triggers[i].sql_mode)),
                    None => continue,
                }
            }
            "event" => match design.maps.mysql_event.get(&o.id) {
                Some(&i) => (r.mysql_events[i].body.as_str(), ansi(&r.mysql_events[i].sql_mode)),
                None => continue,
            },
            "view" => match design.maps.mysql_view.get(&o.id) {
                Some(&i) => (r.mysql_views[i].definition.as_str(), false),
                None => continue,
            },
            _ => continue,
        };
        let Some(own) = names.namespace_of(o.namespace) else {
            continue;
        };
        out.extend(read_body(body, ansi_quotes, o.id, own, &names));
    }
    out
}

/// The facts one body states. `own` is the namespace a bare name is in.
pub(crate) fn read_body(body: &str, ansi_quotes: bool, object: Uuid, own: &str, names: &Names) -> Vec<BodyLink> {
    let toks = tokens(body, ansi_quotes, false);
    let statements = statements(&toks);
    let mut reader = Reader {
        toks: &toks,
        body,
        object,
        own,
        names,
        made_here: made_here(&toks),
        found: Vec::new(),
        statement_of: &statements,
        template: None,
    };
    reader.scan();
    if toks.iter().any(|t| t.is_word("PREPARE")) {
        for (template, at) in prepared_strings(&toks) {
            let inner = tokens(&template, ansi_quotes, true);
            let mut sub = Reader {
                toks: &inner,
                body: &template,
                object,
                own,
                names,
                made_here: made_here(&inner),
                found: Vec::new(),
                statement_of: &[],
                template: Some(at),
            };
            sub.scan();
            let line = toks[at].line;
            let statement = statement_text(body, &toks, &statements, at);
            for (_, mut f) in sub.found {
                f.evidence = Some(Evidence {
                    line,
                    statement: statement.clone(),
                });
                reader.found.push((at, f));
            }
        }
    }
    // in the order the body states them; one fact per statement
    reader.found.sort_by_key(|(at, _)| *at);
    let mut seen: HashSet<FactKey> = HashSet::new();
    let mut out = Vec::new();
    for (at, f) in reader.found {
        let statement = statement_index(&statements, at);
        let key = (
            f.verb,
            f.target,
            f.target_namespace.clone(),
            f.target_name.clone(),
            f.pattern.clone(),
            statement,
        );
        if seen.insert(key) {
            out.push(f);
        }
    }
    out
}

/// What makes two facts one: the verb, what is named (resolved, its namespace, its name, its pattern) and the
/// statement it is in.
type FactKey = (
    LinkVerb,
    Option<Uuid>,
    Option<String>,
    Option<String>,
    Option<String>,
    usize,
);

// --- names ------------------------------------------------------------------------------------------------------------

/// The design's names, for resolving what a body names: by namespace, each kind's objects by name.
pub(crate) struct Names {
    /// A namespace's name, by its id.
    namespaces: HashMap<Uuid, String>,
    /// (namespace, kind group, name) to the object; and the same with the name lowered, when it is the only one.
    exact: HashMap<(String, Group, String), Uuid>,
    folded: HashMap<(String, Group, String), Option<Uuid>>,
    /// Whether a table's name is found whatever its case (the server's lower_case_table_names is not 0).
    tables_fold: bool,
}

/// What a name can be, by where it is written.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub(crate) enum Group {
    /// A table or a view: what is read, written, made, changed or dropped.
    Relation,
    /// A procedure: what CALL calls.
    Procedure,
    /// A stored function: what an expression calls.
    Function,
}

impl Names {
    pub(crate) fn of(design: &Design) -> Names {
        let r = &design.rows;
        let namespaces: HashMap<Uuid, String> = r.namespaces.iter().map(|n| (n.id, n.name.clone())).collect();
        let tables_fold = r.mysql_instances.first().is_some_and(|i| i.lower_case_table_names != 0);
        let mut names = Names {
            namespaces,
            exact: HashMap::new(),
            folded: HashMap::new(),
            tables_fold,
        };
        for o in &r.objects {
            let group = match o.kind.as_str() {
                "table" | "view" => Group::Relation,
                "procedure" => Group::Procedure,
                "function" => Group::Function,
                _ => continue,
            };
            if let Some(ns) = names.namespaces.get(&o.namespace).cloned() {
                names.add(&ns, group, &o.name, o.id);
            }
        }
        names
    }

    /// Names from a list, (namespace, group, name, id): a test's own, or a server's inventory before any design holds
    /// them (task SF-88, step 3: what a body names, offered as a need).
    pub(crate) fn from_list(list: &[(&str, Group, &str, Uuid)], tables_fold: bool) -> Names {
        let mut names = Names {
            namespaces: HashMap::new(),
            exact: HashMap::new(),
            folded: HashMap::new(),
            tables_fold,
        };
        for &(ns, group, name, id) in list {
            names.add(ns, group, name, id);
        }
        names
    }

    fn add(&mut self, ns: &str, group: Group, name: &str, id: Uuid) {
        self.exact.insert((ns.to_owned(), group, name.to_owned()), id);
        let key = (ns.to_lowercase(), group, name.to_lowercase());
        let entry = self.folded.entry(key).or_insert(Some(id));
        if *entry != Some(id) {
            *entry = None;
        }
    }

    fn namespace_of(&self, id: Uuid) -> Option<&str> {
        self.namespaces.get(&id).map(String::as_str)
    }

    /// The object a name is, when it resolves: exactly, else whatever its case where the server folds it (routines
    /// always; tables when lower_case_table_names is not 0) and only one object has it.
    fn resolve(&self, ns: &str, group: Group, name: &str) -> Option<Uuid> {
        if let Some(&id) = self.exact.get(&(ns.to_owned(), group, name.to_owned())) {
            return Some(id);
        }
        if group == Group::Relation && !self.tables_fold {
            return None;
        }
        self.folded
            .get(&(ns.to_lowercase(), group, name.to_lowercase()))
            .copied()
            .flatten()
    }
}

// --- tokens -----------------------------------------------------------------------------------------------------------

/// The placeholder a value takes in a string built by CONCAT: a character no SQL name or keyword has.
const HOLE: char = '\u{1}';

#[derive(Clone, Debug, PartialEq, Eq)]
enum Tok {
    /// An unquoted word: a keyword or a name (in a template, it may hold [`HOLE`]).
    Word(String),
    /// A name quoted with backticks, or with double quotes under ANSI_QUOTES: never a keyword.
    Quoted(String),
    /// A string's text, its quotes and escapes undone.
    Str(String),
    /// A number.
    Number,
    /// A user or system variable (`@total`, `@@sql_mode`).
    Variable,
    /// Any other character that matters: ( ) , ; . and the rest.
    Punct(char),
}

#[derive(Clone, Debug)]
struct Token {
    tok: Tok,
    /// The line it starts on, from 1.
    line: i32,
    /// Its bytes in the text.
    start: usize,
    end: usize,
}

impl Token {
    fn is_word(&self, keyword: &str) -> bool {
        matches!(&self.tok, Tok::Word(w) if w.eq_ignore_ascii_case(keyword))
    }

    fn is_punct(&self, c: char) -> bool {
        self.tok == Tok::Punct(c)
    }

    fn word(&self) -> Option<&str> {
        match &self.tok {
            Tok::Word(w) => Some(w),
            _ => None,
        }
    }
}

fn is_word_char(c: char, template: bool) -> bool {
    c.is_alphanumeric() || c == '_' || c == '$' || (c as u32) >= 0x80 || (template && c == HOLE)
}

/// The tokens of a text, as MySQL reads it: comments dropped (a version comment's text kept as code), strings and
/// quoted names whole. `template` lets a word hold [`HOLE`].
fn tokens(text: &str, ansi_quotes: bool, template: bool) -> Vec<Token> {
    let chars: Vec<(usize, char)> = text.char_indices().collect();
    let n = chars.len();
    let at = |i: usize| chars.get(i).map(|&(_, c)| c);
    let byte = |i: usize| chars.get(i).map_or(text.len(), |&(b, _)| b);
    let mut out = Vec::new();
    let (mut i, mut line) = (0usize, 1i32);
    // inside a version comment, whose closing */ is dropped
    let mut versioned = 0usize;
    while i < n {
        let c = chars[i].1;
        if c == '\n' {
            line += 1;
            i += 1;
            continue;
        }
        if c.is_whitespace() {
            i += 1;
            continue;
        }
        // comments
        if c == '#' || (c == '-' && at(i + 1) == Some('-') && at(i + 2).is_none_or(char::is_whitespace)) {
            while i < n && chars[i].1 != '\n' {
                i += 1;
            }
            continue;
        }
        if c == '/' && at(i + 1) == Some('*') {
            if at(i + 2) == Some('!') {
                i += 3;
                while at(i).is_some_and(|d| d.is_ascii_digit()) {
                    i += 1;
                }
                versioned += 1;
                continue;
            }
            i += 2;
            while i < n && !(chars[i].1 == '*' && at(i + 1) == Some('/')) {
                if chars[i].1 == '\n' {
                    line += 1;
                }
                i += 1;
            }
            i = (i + 2).min(n);
            continue;
        }
        if c == '*' && at(i + 1) == Some('/') && versioned > 0 {
            versioned -= 1;
            i += 2;
            continue;
        }
        let (start, start_line) = (i, line);
        // strings and quoted names
        let quote = match c {
            '\'' => Some(false),
            '"' => Some(ansi_quotes),
            '`' => Some(true),
            _ => None,
        };
        if let Some(is_name) = quote {
            let mut text_out = String::new();
            i += 1;
            while i < n {
                let d = chars[i].1;
                if d == '\n' {
                    line += 1;
                }
                if d == c {
                    if at(i + 1) == Some(c) {
                        text_out.push(c);
                        i += 2;
                        continue;
                    }
                    i += 1;
                    break;
                }
                if d == '\\'
                    && c != '`'
                    && !is_name
                    && let Some(e) = at(i + 1)
                {
                    text_out.push(match e {
                        'n' => '\n',
                        't' => '\t',
                        'r' => '\r',
                        '0' => '\0',
                        other => other,
                    });
                    i += 2;
                    continue;
                }
                text_out.push(d);
                i += 1;
            }
            let tok = if is_name {
                Tok::Quoted(text_out)
            } else {
                Tok::Str(text_out)
            };
            out.push(Token {
                tok,
                line: start_line,
                start: byte(start),
                end: byte(i),
            });
            continue;
        }
        if c == '@' {
            i += 1;
            while at(i).is_some_and(|d| d == '@' || is_word_char(d, false) || d == '.') {
                i += 1;
            }
            // @`quoted` and @'quoted'
            if matches!(at(i), Some('`' | '\'' | '"')) {
                let q = chars[i].1;
                i += 1;
                while i < n && chars[i].1 != q {
                    i += 1;
                }
                i = (i + 1).min(n);
            }
            out.push(Token {
                tok: Tok::Variable,
                line: start_line,
                start: byte(start),
                end: byte(i),
            });
            continue;
        }
        if is_word_char(c, template) {
            while at(i).is_some_and(|d| is_word_char(d, template)) {
                i += 1;
            }
            let word: String = chars[start..i].iter().map(|&(_, d)| d).collect();
            let numeric = word.chars().all(|d| d.is_ascii_digit())
                || (word.starts_with(|d: char| d.is_ascii_digit())
                    && word
                        .chars()
                        .all(|d| d.is_ascii_hexdigit() || d == 'x' || d == 'X' || d == 'e' || d == 'E'));
            out.push(Token {
                tok: if numeric { Tok::Number } else { Tok::Word(word) },
                line: start_line,
                start: byte(start),
                end: byte(i),
            });
            continue;
        }
        out.push(Token {
            tok: Tok::Punct(c),
            line: start_line,
            start: byte(start),
            end: byte(i + 1),
        });
        i += 1;
    }
    out
}

/// Each statement's tokens, as (first, last) indexes: split at every `;`, its leading block words (BEGIN, a label)
/// left out.
fn statements(toks: &[Token]) -> Vec<(usize, usize)> {
    let mut out = Vec::new();
    let mut first = 0usize;
    for (i, t) in toks.iter().enumerate() {
        if t.is_punct(';') {
            if i > first {
                out.push((first, i - 1));
            }
            first = i + 1;
        }
    }
    if first < toks.len() {
        out.push((first, toks.len() - 1));
    }
    out.into_iter()
        .map(|(mut a, b)| {
            loop {
                if a < b && (toks[a].is_word("BEGIN") || toks[a].is_word("NOT") || toks[a].is_word("ATOMIC")) {
                    a += 1;
                } else if a + 1 < b && toks[a + 1].is_punct(':') && matches!(toks[a].tok, Tok::Word(_) | Tok::Quoted(_))
                {
                    a += 2;
                } else {
                    break;
                }
            }
            (a, b)
        })
        .collect()
}

fn statement_index(statements: &[(usize, usize)], at: usize) -> usize {
    statements.partition_point(|&(_, last)| last < at)
}

/// The statement a token is in, as written, its runs of white space made one space; at most 600 characters.
fn statement_text(body: &str, toks: &[Token], statements: &[(usize, usize)], at: usize) -> String {
    statements
        .get(statement_index(statements, at))
        .map(|&(first, last)| squeeze_text(&body[toks[first].start..toks[last].end]))
        .unwrap_or_default()
}

// --- what a body makes, so its own temporary tables and common table expressions are not taken for the design's --------

fn made_here(toks: &[Token]) -> HashSet<String> {
    let mut out = HashSet::new();
    for i in 0..toks.len() {
        // CREATE TEMPORARY TABLE [IF NOT EXISTS] name
        if toks[i].is_word("CREATE") && toks.get(i + 1).is_some_and(|t| t.is_word("TEMPORARY")) {
            let mut j = i + 2;
            if toks.get(j).is_some_and(|t| t.is_word("TABLE")) {
                j += 1;
                if toks.get(j).is_some_and(|t| t.is_word("IF")) {
                    j += 3;
                }
                if let Some((_, name, _)) = name_at(toks, j) {
                    out.insert(name.to_lowercase());
                }
            }
        }
        // WITH [RECURSIVE] name [(columns)] AS ( ... ) [, name ...]
        if toks[i].is_word("WITH") {
            let mut j = i + 1;
            if toks.get(j).is_some_and(|t| t.is_word("RECURSIVE")) {
                j += 1;
            }
            while let Some(name) = toks.get(j).and_then(|t| match &t.tok {
                Tok::Word(w) if !is_reserved(w) => Some(w.clone()),
                Tok::Quoted(q) => Some(q.clone()),
                _ => None,
            }) {
                let mut k = j + 1;
                if toks.get(k).is_some_and(|t| t.is_punct('(')) {
                    k = closing(toks, k) + 1;
                }
                if !toks.get(k).is_some_and(|t| t.is_word("AS")) || !toks.get(k + 1).is_some_and(|t| t.is_punct('(')) {
                    break;
                }
                out.insert(name.to_lowercase());
                let end = closing(toks, k + 1);
                if toks.get(end + 1).is_some_and(|t| t.is_punct(',')) {
                    j = end + 2;
                } else {
                    break;
                }
            }
        }
    }
    out
}

/// The index of the `)` closing the `(` at `open`, or the last token's.
fn closing(toks: &[Token], open: usize) -> usize {
    let mut depth = 0i32;
    for (k, t) in toks.iter().enumerate().skip(open) {
        if t.is_punct('(') {
            depth += 1;
        } else if t.is_punct(')') {
            depth -= 1;
            if depth == 0 {
                return k;
            }
        }
    }
    toks.len().saturating_sub(1)
}

/// Words MySQL reserves that can follow where a table's name may stand, so are never one unquoted.
fn is_reserved(word: &str) -> bool {
    const RESERVED: &[&str] = &[
        "SELECT",
        "WHERE",
        "SET",
        "VALUES",
        "VALUE",
        "ON",
        "USING",
        "JOIN",
        "LEFT",
        "RIGHT",
        "INNER",
        "OUTER",
        "CROSS",
        "NATURAL",
        "STRAIGHT_JOIN",
        "GROUP",
        "ORDER",
        "HAVING",
        "LIMIT",
        "UNION",
        "AS",
        "WITH",
        "DUAL",
        "LATERAL",
        "PARTITION",
        "FOR",
        "LOCK",
        "INTO",
        "FROM",
        "AND",
        "OR",
        "NOT",
        "IGNORE",
        "LOW_PRIORITY",
        "HIGH_PRIORITY",
        "DELAYED",
        "QUICK",
        "TABLE",
        "IF",
        "EXISTS",
        "USE",
        "FORCE",
        "INDEX",
        "KEY",
        "WINDOW",
        "TEMPORARY",
        "IN",
        "BEGIN",
        "END",
        "THEN",
        "ELSE",
        "DO",
        "RETURN",
        "CASE",
        "WHEN",
        "DUPLICATE",
        "EXCEPT",
        "INTERSECT",
    ];
    RESERVED.iter().any(|r| r.eq_ignore_ascii_case(word))
}

/// A name at a token: `name`, `ns.name`, quoted or not; (namespace, name, the index after it).
fn name_at(toks: &[Token], i: usize) -> Option<(Option<String>, String, usize)> {
    let part = |k: usize| -> Option<String> {
        match &toks.get(k)?.tok {
            Tok::Word(w) if !is_reserved(w) => Some(w.clone()),
            Tok::Quoted(q) => Some(q.clone()),
            _ => None,
        }
    };
    let first = part(i)?;
    if toks.get(i + 1).is_some_and(|t| t.is_punct('.'))
        && let Some(second) = part(i + 2)
    {
        return Some((Some(first), second, i + 3));
    }
    Some((None, first, i + 1))
}

// --- the reader -------------------------------------------------------------------------------------------------------

struct Reader<'a> {
    toks: &'a [Token],
    body: &'a str,
    object: Uuid,
    own: &'a str,
    names: &'a Names,
    /// The temporary tables and common table expressions the body makes, lowered.
    made_here: HashSet<String>,
    /// The facts found, each with the index of the token it was read at.
    found: Vec<(usize, BodyLink)>,
    /// The body's statements; empty for a template, whose evidence is the statement that builds it.
    statement_of: &'a [(usize, usize)],
    /// For a template, the outer body's token it was built at.
    template: Option<usize>,
}

/// What a `(` opens, for knowing whether a FROM inside it names a table.
#[derive(Clone, Copy, PartialEq, Eq)]
enum Paren {
    /// A subquery: its FROM is a table's.
    Query,
    /// A function whose arguments take FROM (EXTRACT, TRIM, SUBSTRING, POSITION): its FROM is not a table's.
    Function,
    /// Anything else.
    Other,
}

impl Reader<'_> {
    fn scan(&mut self) {
        let toks = self.toks;
        let mut parens: Vec<Paren> = Vec::new();
        // the FROM tokens a DELETE already read, so the plain FROM rule does not read them again
        let mut taken: BTreeSet<usize> = BTreeSet::new();
        for i in 0..toks.len() {
            let t = &toks[i];
            if t.is_punct('(') {
                let before = i.checked_sub(1).and_then(|k| toks[k].word());
                let kind = if toks
                    .get(i + 1)
                    .is_some_and(|n| n.is_word("SELECT") || n.is_word("WITH"))
                {
                    Paren::Query
                } else if before.is_some_and(|w| {
                    ["EXTRACT", "TRIM", "SUBSTRING", "SUBSTR", "POSITION", "MID"]
                        .iter()
                        .any(|f| f.eq_ignore_ascii_case(w))
                }) {
                    Paren::Function
                } else {
                    Paren::Other
                };
                parens.push(kind);
                self.function_call(i);
                continue;
            }
            if t.is_punct(')') {
                parens.pop();
                continue;
            }
            let prev = i.checked_sub(1).map(|k| &toks[k]);
            let next_is_paren = toks.get(i + 1).is_some_and(|n| n.is_punct('('));
            let Some(word) = t.word() else {
                continue;
            };
            let w = word.to_ascii_uppercase();
            match w.as_str() {
                "CALL" => {
                    if let Some((ns, name, _)) = name_at(toks, i + 1) {
                        self.fact(i + 1, LinkVerb::Calls, Group::Procedure, ns, name);
                    }
                }
                "INSERT" | "REPLACE" if !next_is_paren => {
                    let mut j = i + 1;
                    while toks.get(j).is_some_and(|n| {
                        ["LOW_PRIORITY", "DELAYED", "HIGH_PRIORITY", "IGNORE", "INTO"]
                            .iter()
                            .any(|k| n.is_word(k))
                    }) {
                        j += 1;
                    }
                    if let Some((ns, name, _)) = name_at(toks, j) {
                        self.fact(j, LinkVerb::Writes, Group::Relation, ns, name);
                    }
                }
                "UPDATE"
                    if !next_is_paren
                        && !prev.is_some_and(|p| p.is_word("KEY") || p.is_word("FOR") || p.is_word("ON")) =>
                {
                    let mut j = i + 1;
                    while toks
                        .get(j)
                        .is_some_and(|n| n.is_word("LOW_PRIORITY") || n.is_word("IGNORE"))
                    {
                        j += 1;
                    }
                    let refs = self.table_refs(j, &["SET"]);
                    // of several tables, those SET assigns a column of are written, the others read; with no
                    // qualified column, every one is written
                    let assigned = if refs.tables.len() > 1 && toks.get(refs.end).is_some_and(|n| n.is_word("SET")) {
                        assigned_tables(toks, refs.end + 1)
                    } else {
                        HashSet::new()
                    };
                    for r in refs.tables {
                        let named = r.alias.clone().unwrap_or_else(|| r.name.to_lowercase());
                        let verb = if assigned.is_empty()
                            || assigned.contains(&named)
                            || assigned.contains(&r.name.to_lowercase())
                        {
                            LinkVerb::Writes
                        } else {
                            LinkVerb::Reads
                        };
                        self.fact(r.at, verb, Group::Relation, r.ns, r.name);
                    }
                }
                "DELETE" if !next_is_paren && !prev.is_some_and(|p| p.is_word("ON")) => {
                    self.delete(i, &mut taken);
                }
                "TRUNCATE" => {
                    let j = if toks.get(i + 1).is_some_and(|n| n.is_word("TABLE")) {
                        i + 2
                    } else {
                        i + 1
                    };
                    if let Some((ns, name, _)) = name_at(toks, j) {
                        self.fact(j, LinkVerb::Writes, Group::Relation, ns, name);
                    }
                }
                "LOAD" if toks.get(i + 1).is_some_and(|n| n.is_word("DATA") || n.is_word("XML")) => {
                    let mut j = i + 2;
                    while j + 2 < toks.len() && !toks[j].is_punct(';') {
                        if toks[j].is_word("INTO") && toks[j + 1].is_word("TABLE") {
                            if let Some((ns, name, _)) = name_at(toks, j + 2) {
                                self.fact(j + 2, LinkVerb::Writes, Group::Relation, ns, name);
                            }
                            break;
                        }
                        j += 1;
                    }
                }
                "FROM" if !taken.contains(&i) && parens.last().is_none_or(|p| *p == Paren::Query) => {
                    let refs = self.table_refs(i + 1, &[]);
                    for r in refs.tables {
                        self.fact(r.at, LinkVerb::Reads, Group::Relation, r.ns, r.name);
                    }
                }
                "CREATE" => self.create(i),
                "DROP" => self.drop(i),
                "ALTER" => {
                    let mut j = i + 1;
                    while toks.get(j).is_some_and(|n| n.is_word("ONLINE") || n.is_word("IGNORE")) {
                        j += 1;
                    }
                    if toks.get(j).is_some_and(|n| n.is_word("TABLE"))
                        && let Some((ns, name, _)) = name_at(toks, j + 1)
                    {
                        self.fact(j + 1, LinkVerb::Alters, Group::Relation, ns, name);
                    }
                }
                "RENAME" if toks.get(i + 1).is_some_and(|n| n.is_word("TABLE")) => {
                    let mut j = i + 2;
                    while let Some((ns, name, after)) = name_at(toks, j) {
                        self.fact(j, LinkVerb::Alters, Group::Relation, ns, name);
                        // TO new_name, then perhaps another pair
                        let Some((_, _, after_new)) = toks
                            .get(after)
                            .filter(|n| n.is_word("TO"))
                            .and_then(|_| name_at(toks, after + 1))
                        else {
                            break;
                        };
                        if toks.get(after_new).is_some_and(|n| n.is_punct(',')) {
                            j = after_new + 1;
                        } else {
                            break;
                        }
                    }
                }
                _ => {}
            }
        }
    }

    /// A stored function of the design called by name: `name(` or `ns.name(`, the `(` at `open`.
    fn function_call(&mut self, open: usize) {
        let toks = self.toks;
        let (start, ns, name) = match open {
            0 => return,
            o if o >= 3 && toks[o - 2].is_punct('.') => {
                let part = |t: &Token| match &t.tok {
                    Tok::Word(w) => Some(w.clone()),
                    Tok::Quoted(q) => Some(q.clone()),
                    _ => None,
                };
                match (part(&toks[o - 3]), part(&toks[o - 1])) {
                    (Some(ns), Some(name)) => (o - 3, Some(ns), name),
                    _ => return,
                }
            }
            o => match &toks[o - 1].tok {
                Tok::Word(w) => (o - 1, None, w.clone()),
                Tok::Quoted(q) => (o - 1, None, q.clone()),
                _ => return,
            },
        };
        // a table's name before its column list is not a call
        if start > 0
            && [
                "INTO",
                "TABLE",
                "JOIN",
                "FROM",
                "UPDATE",
                "REPLACE",
                "INSERT",
                "REFERENCES",
                "ON",
                "EXISTS",
            ]
            .iter()
            .any(|k| toks[start - 1].is_word(k))
        {
            return;
        }
        let ns_name = ns.clone().unwrap_or_else(|| self.own.to_owned());
        if name.contains(HOLE) || ns_name.contains(HOLE) {
            return;
        }
        if let Some(id) = self.names.resolve(&ns_name, Group::Function, &name)
            && id != self.object
        {
            self.push(start, LinkVerb::Calls, Some(id), Some(ns_name), Some(name), None);
        }
    }

    /// DELETE: its tables are written; the others its FROM or USING names are read.
    fn delete(&mut self, i: usize, taken: &mut BTreeSet<usize>) {
        let toks = self.toks;
        let mut j = i + 1;
        while toks
            .get(j)
            .is_some_and(|n| n.is_word("LOW_PRIORITY") || n.is_word("QUICK") || n.is_word("IGNORE"))
        {
            j += 1;
        }
        if toks.get(j).is_some_and(|n| n.is_word("FROM")) {
            taken.insert(j);
            let from = self.table_refs(j + 1, &["USING"]);
            if toks.get(from.end).is_some_and(|n| n.is_word("USING")) {
                // DELETE FROM t1, t2 USING refs: the FROM list is written, by its names or aliases in the refs
                let using = self.table_refs(from.end + 1, &[]);
                for t in &from.tables {
                    let real = using
                        .aliases
                        .get(&t.name.to_lowercase())
                        .cloned()
                        .unwrap_or_else(|| t.clone());
                    self.fact(t.at, LinkVerb::Writes, Group::Relation, real.ns, real.name);
                }
                let written: HashSet<String> = from.tables.iter().map(|t| t.name.to_lowercase()).collect();
                for r in using.tables {
                    if !written.contains(&r.alias.clone().unwrap_or_else(|| r.name.to_lowercase())) {
                        self.fact(r.at, LinkVerb::Reads, Group::Relation, r.ns, r.name);
                    }
                }
            } else {
                for t in from.tables {
                    self.fact(t.at, LinkVerb::Writes, Group::Relation, t.ns, t.name);
                }
            }
            return;
        }
        // DELETE t1[.*], t2 FROM refs: the names before FROM are written, an alias resolved in the refs
        let mut targets: Vec<(usize, Option<String>, String)> = Vec::new();
        while let Some((ns, name, after)) = name_at(toks, j) {
            targets.push((j, ns, name));
            j = after;
            if toks.get(j).is_some_and(|n| n.is_punct('.')) && toks.get(j + 1).is_some_and(|n| n.is_punct('*')) {
                j += 2;
            }
            if toks.get(j).is_some_and(|n| n.is_punct(',')) {
                j += 1;
            } else {
                break;
            }
        }
        if !toks.get(j).is_some_and(|n| n.is_word("FROM")) || targets.is_empty() {
            return;
        }
        taken.insert(j);
        let refs = self.table_refs(j + 1, &[]);
        let mut written: HashSet<String> = HashSet::new();
        for (at, ns, name) in targets {
            written.insert(name.to_lowercase());
            match (ns, refs.aliases.get(&name.to_lowercase())) {
                (None, Some(real)) => {
                    let real = real.clone();
                    self.fact(at, LinkVerb::Writes, Group::Relation, real.ns, real.name);
                }
                (ns, _) => self.fact(at, LinkVerb::Writes, Group::Relation, ns, name),
            }
        }
        for r in refs.tables {
            let as_named = r.alias.clone().unwrap_or_else(|| r.name.to_lowercase());
            if !written.contains(&as_named) {
                self.fact(r.at, LinkVerb::Reads, Group::Relation, r.ns, r.name);
            }
        }
    }

    /// CREATE [TEMPORARY] TABLE name; CREATE [UNIQUE|FULLTEXT|SPATIAL] INDEX i ON t.
    fn create(&mut self, i: usize) {
        let toks = self.toks;
        let mut j = i + 1;
        if toks.get(j).is_some_and(|n| n.is_word("TEMPORARY")) {
            j += 1;
        }
        if toks.get(j).is_some_and(|n| n.is_word("TABLE")) {
            j += 1;
            if toks.get(j).is_some_and(|n| n.is_word("IF")) {
                j += 3;
            }
            if let Some((ns, name, _)) = name_at(toks, j) {
                self.push_named(j, LinkVerb::Creates, Group::Relation, ns, name, true);
            }
            return;
        }
        while toks
            .get(j)
            .is_some_and(|n| n.is_word("UNIQUE") || n.is_word("FULLTEXT") || n.is_word("SPATIAL"))
        {
            j += 1;
        }
        if toks.get(j).is_some_and(|n| n.is_word("INDEX")) {
            self.index_on(j + 1);
        }
    }

    /// DROP [TEMPORARY] TABLE [IF EXISTS] a[, b]; DROP INDEX i ON t.
    fn drop(&mut self, i: usize) {
        let toks = self.toks;
        let mut j = i + 1;
        if toks.get(j).is_some_and(|n| n.is_word("TEMPORARY")) {
            j += 1;
        }
        if toks.get(j).is_some_and(|n| n.is_word("TABLE") || n.is_word("TABLES")) {
            j += 1;
            if toks.get(j).is_some_and(|n| n.is_word("IF")) {
                j += 2;
            }
            while let Some((ns, name, after)) = name_at(toks, j) {
                self.fact(j, LinkVerb::Drops, Group::Relation, ns, name);
                if toks.get(after).is_some_and(|n| n.is_punct(',')) {
                    j = after + 1;
                } else {
                    break;
                }
            }
            return;
        }
        if toks.get(j).is_some_and(|n| n.is_word("INDEX")) {
            self.index_on(j + 1);
        }
    }

    /// `index_name ON table`: the table is changed.
    fn index_on(&mut self, j: usize) {
        let toks = self.toks;
        if let Some((_, _, after)) = name_at(toks, j)
            && toks.get(after).is_some_and(|n| n.is_word("ON"))
            && let Some((ns, name, _)) = name_at(toks, after + 1)
        {
            self.fact(after + 1, LinkVerb::Alters, Group::Relation, ns, name);
        }
    }

    /// The tables a list of table references names (after FROM, UPDATE or USING): each factor's name and alias,
    /// joined tables among them; subqueries and parenthesised joins are read where the scan reaches them. Stops at a
    /// word that ends the list, or at a `)` closing what it started in.
    fn table_refs(&self, start: usize, stop: &[&str]) -> Refs {
        const ENDS: &[&str] = &[
            "WHERE",
            "GROUP",
            "HAVING",
            "ORDER",
            "LIMIT",
            "UNION",
            "INTO",
            "FOR",
            "LOCK",
            "WINDOW",
            "THEN",
            "DO",
            "ELSE",
            "END",
            "ELSEIF",
            "WHEN",
            "LOOP",
            "RETURN",
            "EXCEPT",
            "INTERSECT",
            "VALUES",
            "SELECT",
            "PROCEDURE",
        ];
        let toks = self.toks;
        let mut refs = Refs::default();
        let mut j = start;
        let mut depth = 0i32;
        // whether a table factor may start at j
        let mut expect = true;
        while j < toks.len() {
            let t = &toks[j];
            if t.is_punct(';') {
                break;
            }
            if t.is_punct('(') {
                // a subquery or a parenthesised join: its own tokens are read by the scan (a subquery's FROM) or here
                if toks
                    .get(j + 1)
                    .is_some_and(|n| n.is_word("SELECT") || n.is_word("WITH"))
                {
                    j = closing(toks, j) + 1;
                    // its alias
                    if toks.get(j).is_some_and(|n| n.is_word("AS")) {
                        j += 1;
                    }
                    if name_at(toks, j).is_some() {
                        j += 1;
                    }
                    expect = false;
                    continue;
                }
                depth += 1;
                j += 1;
                continue;
            }
            if t.is_punct(')') {
                if depth == 0 {
                    break;
                }
                depth -= 1;
                j += 1;
                continue;
            }
            if depth == 0
                && t.word()
                    .is_some_and(|w| ENDS.iter().chain(stop).any(|e| e.eq_ignore_ascii_case(w)))
            {
                break;
            }
            if t.is_punct(',') || t.is_word("JOIN") || t.is_word("STRAIGHT_JOIN") {
                expect = true;
                j += 1;
                continue;
            }
            if t.is_word("ON") || t.is_word("USING") {
                // the join's condition: up to the next join or the end of the list
                expect = false;
                j += 1;
                let mut d = 0i32;
                while j < toks.len() {
                    let u = &toks[j];
                    if u.is_punct('(') {
                        d += 1;
                    } else if u.is_punct(')') {
                        if d == 0 {
                            break;
                        }
                        d -= 1;
                    } else if d == 0
                        && (u.is_punct(',')
                            || u.is_punct(';')
                            || ["JOIN", "STRAIGHT_JOIN", "LEFT", "RIGHT", "INNER", "CROSS", "NATURAL"]
                                .iter()
                                .chain(ENDS)
                                .chain(stop)
                                .any(|k| u.is_word(k)))
                    {
                        break;
                    }
                    j += 1;
                }
                continue;
            }
            if expect {
                if t.is_word("LATERAL") || t.is_word("DUAL") {
                    expect = false;
                    j += 1;
                    continue;
                }
                if let Some((ns, name, after)) = name_at(toks, j) {
                    // JSON_TABLE(...) and other table functions are not names
                    if toks.get(after).is_some_and(|n| n.is_punct('(')) && ns.is_none() {
                        expect = false;
                        j = after;
                        continue;
                    }
                    let mut k = after;
                    if toks.get(k).is_some_and(|n| n.is_word("PARTITION"))
                        && toks.get(k + 1).is_some_and(|n| n.is_punct('('))
                    {
                        k = closing(toks, k + 1) + 1;
                    }
                    let mut alias = None;
                    if toks.get(k).is_some_and(|n| n.is_word("AS")) {
                        k += 1;
                    }
                    if let Some((None, a, after_alias)) = name_at(toks, k) {
                        alias = Some(a.to_lowercase());
                        k = after_alias;
                    }
                    let r = Ref {
                        at: j,
                        ns,
                        name,
                        alias: alias.clone(),
                    };
                    if let Some(a) = alias {
                        refs.aliases.insert(a, r.clone());
                    }
                    refs.tables.push(r);
                    expect = false;
                    j = k;
                    continue;
                }
            }
            j += 1;
        }
        refs.end = j;
        refs
    }

    /// A fact about a name, resolved in the namespace it is qualified by or in the object's own.
    fn fact(&mut self, at: usize, verb: LinkVerb, group: Group, ns: Option<String>, name: String) {
        self.push_named(at, verb, group, ns, name, false);
    }

    fn push_named(
        &mut self,
        at: usize,
        verb: LinkVerb,
        group: Group,
        ns: Option<String>,
        name: String,
        creating: bool,
    ) {
        // the body's own temporary tables and common table expressions name nothing of the design, beyond their making
        if ns.is_none() && !creating && self.made_here.contains(&name.to_lowercase()) {
            return;
        }
        let ns_name = ns.unwrap_or_else(|| self.own.to_owned());
        let built = name.contains(HOLE) || ns_name.contains(HOLE);
        if built {
            let namespace = (!ns_name.contains(HOLE)).then_some(ns_name);
            self.push(at, verb, None, namespace, None, Some(like_pattern(&name)));
            return;
        }
        let target = self
            .names
            .resolve(&ns_name, group, &name)
            .filter(|id| *id != self.object || verb != LinkVerb::Calls);
        self.push(at, verb, target, Some(ns_name), Some(name), None);
    }

    fn push(
        &mut self,
        at: usize,
        verb: LinkVerb,
        target: Option<Uuid>,
        target_namespace: Option<String>,
        target_name: Option<String>,
        pattern: Option<String>,
    ) {
        let evidence = if self.template.is_some() {
            None
        } else {
            Some(Evidence {
                line: self.toks[at].line,
                statement: self.statement(at),
            })
        };
        self.found.push((
            at,
            BodyLink {
                object: self.object,
                verb,
                target,
                target_namespace,
                target_name,
                pattern,
                evidence,
            },
        ));
    }

    /// The statement a token is in.
    fn statement(&self, at: usize) -> String {
        statement_text(self.body, self.toks, self.statement_of, at)
    }
}

/// The tables (as qualified, lowered) whose columns an UPDATE's SET list, starting at `start`, assigns: `t.col =`.
fn assigned_tables(toks: &[Token], start: usize) -> HashSet<String> {
    let mut out = HashSet::new();
    let mut depth = 0i32;
    let mut k = start;
    while k < toks.len() {
        let t = &toks[k];
        if t.is_punct('(') {
            depth += 1;
        } else if t.is_punct(')') {
            if depth == 0 {
                break;
            }
            depth -= 1;
        } else if depth == 0 && (t.is_punct(';') || t.is_word("WHERE") || t.is_word("ORDER") || t.is_word("LIMIT")) {
            break;
        } else if depth == 0
            && toks.get(k + 1).is_some_and(|n| n.is_punct('.'))
            && toks.get(k + 3).is_some_and(|n| n.is_punct('='))
            && (k == start || toks[k - 1].is_punct(','))
            && let Tok::Word(w) | Tok::Quoted(w) = &t.tok
        {
            out.insert(w.to_lowercase());
        }
        k += 1;
    }
    out
}

/// A text's runs of white space made one space, at most 600 characters.
fn squeeze_text(text: &str) -> String {
    let squeezed = text.split_whitespace().collect::<Vec<_>>().join(" ");
    if squeezed.chars().count() > 600 {
        squeezed.chars().take(599).collect::<String>() + "…"
    } else {
        squeezed
    }
}

/// A name built while it runs as a LIKE pattern: its fixed parts with LIKE's own characters escaped, each value `%`.
fn like_pattern(name: &str) -> String {
    let mut out = String::new();
    let mut hole = false;
    for c in name.chars() {
        if c == HOLE {
            if !hole {
                out.push('%');
            }
            hole = true;
            continue;
        }
        hole = false;
        if matches!(c, '%' | '_' | '\\') {
            out.push('\\');
        }
        out.push(c);
    }
    out
}

#[derive(Clone, Debug)]
struct Ref {
    at: usize,
    ns: Option<String>,
    name: String,
    alias: Option<String>,
}

#[derive(Default)]
struct Refs {
    tables: Vec<Ref>,
    /// A lowered alias, to the table it stands for.
    aliases: HashMap<String, Ref>,
    /// The index the list ended at.
    end: usize,
}

// --- strings a body runs as SQL -----------------------------------------------------------------------------------------

/// The SQL a body prepares, as templates: each CONCAT whose parts make SQL, its strings kept and every other part a
/// [`HOLE`]; and each string outside a CONCAT that is SQL. With the token each was built at.
fn prepared_strings(toks: &[Token]) -> Vec<(String, usize)> {
    let mut out = Vec::new();
    let mut i = 0usize;
    while i < toks.len() {
        if toks[i].is_word("CONCAT") && toks.get(i + 1).is_some_and(|t| t.is_punct('(')) {
            // a CONCAT's strings are parts of its template, never SQL of their own
            let end = closing(toks, i + 1);
            let template = concat_template(toks, i + 1, end);
            if starts_sql(&template) {
                out.push((template, i));
            }
            i = end + 1;
            continue;
        }
        if let Tok::Str(s) = &toks[i].tok
            && starts_sql(s)
        {
            out.push((s.clone(), i));
        }
        i += 1;
    }
    out
}

/// The template of the CONCAT whose `(` is at `open` and `)` at `close`: strings kept, a nested CONCAT flattened,
/// anything else one [`HOLE`] per part.
fn concat_template(toks: &[Token], open: usize, close: usize) -> String {
    let mut out = String::new();
    let mut j = open + 1;
    while j < close {
        // one part: up to the next comma at this depth
        let mut end = j;
        let mut depth = 0i32;
        while end < close {
            if toks[end].is_punct('(') {
                depth += 1;
            } else if toks[end].is_punct(')') {
                depth -= 1;
            } else if depth == 0 && toks[end].is_punct(',') {
                break;
            }
            end += 1;
        }
        match (&toks[j].tok, end - j) {
            (Tok::Str(s), 1) => out.push_str(s),
            (Tok::Word(w), _)
                if w.eq_ignore_ascii_case("CONCAT") && toks.get(j + 1).is_some_and(|t| t.is_punct('(')) =>
            {
                let inner_close = closing(toks, j + 1);
                out.push_str(&concat_template(toks, j + 1, inner_close));
            }
            _ => out.push(HOLE),
        }
        j = end + 1;
    }
    out
}

/// Whether a text begins as a statement that can name a table or a routine.
fn starts_sql(text: &str) -> bool {
    const FIRST: &[&str] = &[
        "SELECT", "INSERT", "UPDATE", "DELETE", "REPLACE", "CALL", "TRUNCATE", "CREATE", "DROP", "ALTER", "RENAME",
        "WITH", "LOAD",
    ];
    let first: String = text
        .trim_start()
        .chars()
        .take_while(|c| c.is_ascii_alphabetic())
        .collect();
    FIRST.iter().any(|f| f.eq_ignore_ascii_case(&first))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn id(n: u128) -> Uuid {
        Uuid::from_u128(n)
    }

    const ME: u128 = 1;

    /// shop: orders (10), audit (11), customers (12), log_jan (13), a view totals (14), the procedure place_order (20),
    /// the function spent (21), the procedure me (1); billing: invoices (30), the function tax (31)
    fn names() -> Names {
        Names::from_list(
            &[
                ("shop", Group::Relation, "orders", id(10)),
                ("shop", Group::Relation, "audit", id(11)),
                ("shop", Group::Relation, "customers", id(12)),
                ("shop", Group::Relation, "log_jan", id(13)),
                ("shop", Group::Relation, "totals", id(14)),
                ("shop", Group::Procedure, "place_order", id(20)),
                ("shop", Group::Function, "spent", id(21)),
                ("shop", Group::Procedure, "me", id(ME)),
                ("billing", Group::Relation, "invoices", id(30)),
                ("billing", Group::Function, "tax", id(31)),
            ],
            false,
        )
    }

    fn read(body: &str) -> Vec<BodyLink> {
        read_body(body, false, id(ME), "shop", &names())
    }

    /// (verb, target name or pattern, resolved) for each fact, in order.
    fn facts(body: &str) -> Vec<(String, String, bool)> {
        read(body)
            .into_iter()
            .map(|f| {
                (
                    f.verb.as_str().to_owned(),
                    f.target_name.clone().or(f.pattern.clone()).unwrap_or_default(),
                    f.target.is_some(),
                )
            })
            .collect()
    }

    fn fact(verb: &str, name: &str, resolved: bool) -> (String, String, bool) {
        (verb.to_owned(), name.to_owned(), resolved)
    }

    #[test]
    fn a_call_of_a_procedure_and_of_a_stored_function_are_calls() {
        let got = facts(
            "BEGIN\n  CALL place_order(1, 2, @id);\n  SET @x = spent(1) + billing.tax(2) + COALESCE(1, 2) + NOW();\n  CALL nowhere();\nEND",
        );
        assert_eq!(
            got,
            vec![
                fact("calls", "place_order", true),
                fact("calls", "spent", true),
                fact("calls", "tax", true),
                fact("calls", "nowhere", false),
            ]
        );
        let f = read("SET @x = billing.tax(2)");
        assert_eq!(f[0].target, Some(id(31)));
        assert_eq!(f[0].target_namespace.as_deref(), Some("billing"));
    }

    #[test]
    fn insert_replace_update_delete_truncate_and_load_data_write_their_tables_an_alias_resolved() {
        let got = facts(
            "BEGIN
               INSERT INTO orders (id) VALUES (1);
               INSERT IGNORE audit SET id = 2;
               REPLACE LOW_PRIORITY INTO `customers` VALUES (1);
               SET @s = REPLACE('a', 'b', 'c');
               UPDATE orders o JOIN customers c ON c.id = o.customer_id SET o.total = 0;
               DELETE FROM audit WHERE id = 1;
               DELETE o FROM orders AS o JOIN customers c ON c.id = o.customer_id;
               DELETE FROM a USING log_jan AS a JOIN totals t ON t.id = a.id;
               TRUNCATE TABLE log_jan;
               TRUNCATE billing.invoices;
               LOAD DATA INFILE '/tmp/x' INTO TABLE audit;
               INSERT INTO orders (id) VALUES (1) ON DUPLICATE KEY UPDATE id = 2;
             END",
        );
        assert_eq!(
            got,
            vec![
                fact("writes", "orders", true),
                fact("writes", "audit", true),
                fact("writes", "customers", true),
                fact("writes", "orders", true),
                fact("reads", "customers", true),
                fact("writes", "audit", true),
                fact("writes", "orders", true),
                fact("reads", "customers", true),
                fact("writes", "log_jan", true),
                fact("reads", "totals", true),
                fact("writes", "log_jan", true),
                fact("writes", "invoices", true),
                fact("writes", "audit", true),
                fact("writes", "orders", true),
            ]
        );
    }

    #[test]
    fn from_and_join_read_and_the_from_of_extract_trim_substring_and_position_reads_nothing() {
        let got = facts(
            "SELECT EXTRACT(YEAR FROM o.placed), TRIM(LEADING 'x' FROM c.name), SUBSTRING(c.name FROM 2), POSITION('a' IN c.name)
               FROM orders o LEFT OUTER JOIN customers c ON c.id = o.customer_id, billing.invoices i
              WHERE o.id IN (SELECT id FROM audit) AND EXISTS (SELECT 1 FROM totals)",
        );
        assert_eq!(
            got,
            vec![
                fact("reads", "orders", true),
                fact("reads", "customers", true),
                fact("reads", "invoices", true),
                fact("reads", "audit", true),
                fact("reads", "totals", true),
            ]
        );
        assert!(facts("SELECT 1 FROM DUAL").is_empty());
    }

    #[test]
    fn create_alter_rename_and_drop_of_a_table_are_facts_of_their_own() {
        let got = facts(
            "BEGIN
               CREATE TABLE IF NOT EXISTS archive (id INT);
               ALTER TABLE orders ADD COLUMN x INT;
               RENAME TABLE audit TO audit_old, log_jan TO log_old;
               CREATE INDEX i ON customers (name);
               DROP INDEX i ON customers;
               DROP TABLE IF EXISTS archive, billing.invoices;
             END",
        );
        assert_eq!(
            got,
            vec![
                fact("creates", "archive", false),
                fact("alters", "orders", true),
                fact("alters", "audit", true),
                fact("alters", "log_jan", true),
                fact("alters", "customers", true),
                fact("alters", "customers", true),
                fact("drops", "archive", false),
                fact("drops", "invoices", true),
            ]
        );
    }

    #[test]
    fn a_qualified_name_resolves_in_its_database_and_a_bare_one_in_the_object_s_own() {
        let f = read("SELECT * FROM billing.invoices JOIN `shop`.`orders` JOIN invoices");
        assert_eq!(f.len(), 3);
        assert_eq!(
            (f[0].target, f[0].target_namespace.as_deref()),
            (Some(id(30)), Some("billing"))
        );
        assert_eq!(
            (f[1].target, f[1].target_namespace.as_deref()),
            (Some(id(10)), Some("shop"))
        );
        // a bare name is in the object's own namespace, where there is no invoices
        assert_eq!((f[2].target, f[2].target_namespace.as_deref()), (None, Some("shop")));
        // a table's case matters where the server keeps it; a routine's never does
        assert_eq!(read("SELECT * FROM Orders")[0].target, None);
        let folding = Names::from_list(&[("shop", Group::Relation, "orders", id(10))], true);
        assert_eq!(
            read_body("SELECT * FROM Orders", false, id(ME), "shop", &folding)[0].target,
            Some(id(10))
        );
        assert_eq!(read("CALL PLACE_ORDER()")[0].target, Some(id(20)));
    }

    #[test]
    fn comments_and_strings_state_nothing_and_a_version_comment_is_read_as_code() {
        let got = facts(
            "BEGIN
               -- DELETE FROM orders;
               # UPDATE audit SET x = 1;
               /* INSERT INTO customers VALUES (1); */
               SET @msg = 'DELETE FROM orders failed';
               SELECT \"FROM audit\" INTO @x;
               /*!50001 INSERT INTO log_jan VALUES (1) */;
               SELECT 1 FROM orders /*+ hint FROM customers */;
             END",
        );
        assert_eq!(
            got,
            vec![fact("writes", "log_jan", true), fact("reads", "orders", true)]
        );
        // under ANSI_QUOTES a double-quoted word is a name
        let f = read_body("SELECT 1 FROM \"orders\"", true, id(ME), "shop", &names());
        assert_eq!(f[0].target, Some(id(10)));
    }

    #[test]
    fn a_common_table_expression_and_a_temporary_table_the_body_makes_are_not_facts_beyond_its_creation() {
        let got = facts(
            "BEGIN
               CREATE TEMPORARY TABLE IF NOT EXISTS work (id INT);
               INSERT INTO work SELECT id FROM orders;
               WITH recent (id) AS (SELECT id FROM audit), more AS (SELECT 1)
                 SELECT * FROM recent JOIN more JOIN customers;
               DROP TEMPORARY TABLE work;
             END",
        );
        assert_eq!(
            got,
            vec![
                fact("creates", "work", false),
                fact("reads", "orders", true),
                fact("reads", "audit", true),
                fact("reads", "customers", true),
            ]
        );
    }

    #[test]
    fn a_string_a_body_prepares_is_read_as_sql_and_a_name_concat_builds_is_a_pattern_of_its_fixed_parts() {
        let body = "BEGIN
               SET @s = CONCAT('INSERT INTO log_', DATE_FORMAT(NOW(), '%b'), ' SELECT * FROM ', 'orders');
               PREPARE st FROM @s;
               EXECUTE st;
               SET @t = 'DELETE FROM audit';
               PREPARE st2 FROM @t;
               SET @u = CONCAT('UPDATE ', v_table, ' SET x = 1');
               PREPARE st3 FROM @u;
             END";
        let f = read(body);
        let got: Vec<_> = f
            .iter()
            .map(|l| {
                (
                    l.verb.as_str(),
                    l.target_name.clone(),
                    l.pattern.clone(),
                    l.target.is_some(),
                )
            })
            .collect();
        assert_eq!(
            got,
            vec![
                ("writes", None, Some("log\\_%".to_owned()), false),
                ("reads", Some("orders".to_owned()), None, true),
                ("writes", Some("audit".to_owned()), None, true),
                ("writes", None, Some("%".to_owned()), false),
            ]
        );
        // its evidence is the statement that builds it
        assert_eq!(f[0].evidence.as_ref().map(|e| e.line), Some(2));
        assert!(
            f[0].evidence
                .as_ref()
                .is_some_and(|e| e.statement.starts_with("SET @s = CONCAT('INSERT INTO log_'"))
        );
        // without PREPARE a string stays a string
        assert!(facts("BEGIN SET @t = 'DELETE FROM audit'; END").is_empty());
    }

    #[test]
    fn every_fact_read_from_a_body_carries_its_line_and_its_statement() {
        let f = read(
            "BEGIN\n  DECLARE x INT;\n  INSERT INTO orders\n    (id)   VALUES (1);\n  label1: BEGIN\n    DELETE FROM audit;\n  END;\nEND",
        );
        assert_eq!(f.len(), 2);
        let e: Vec<_> = f
            .iter()
            .map(|l| l.evidence.clone().map(|e| (e.line, e.statement)))
            .collect();
        assert_eq!(
            e,
            vec![
                Some((3, "INSERT INTO orders (id) VALUES (1)".to_owned())),
                Some((6, "DELETE FROM audit".to_owned())),
            ]
        );
    }

    #[test]
    fn one_statement_naming_a_table_twice_is_one_fact_and_a_function_does_not_call_itself() {
        assert_eq!(
            facts("SELECT * FROM orders WHERE id IN (SELECT id FROM orders)"),
            vec![fact("reads", "orders", true)]
        );
        let me_calling = read_body("RETURN spent(1)", false, id(21), "shop", &names());
        assert!(me_calling.is_empty());
    }
}
