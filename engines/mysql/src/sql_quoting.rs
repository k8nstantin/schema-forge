//! Names and strings as MySQL statements write them.

/// An identifier in backticks.
pub(crate) fn ident(name: &str) -> String {
    format!("`{}`", name.replace('`', "``"))
}

/// A string literal under the session's default SQL mode, where a backslash escapes: a backslash is doubled and a
/// quote is doubled.
pub(crate) fn string(value: &str) -> String {
    format!("'{}'", value.replace('\\', "\\\\").replace('\'', "''"))
}

/// A string literal under `NO_BACKSLASH_ESCAPES`, where only a quote is doubled.
pub(crate) fn string_no_backslash(value: &str) -> String {
    format!("'{}'", value.replace('\'', "''"))
}

/// An account's name as `SHOW CREATE USER` and `GRANT` take it: `'user'@'host'`.
pub(crate) fn account(user: &str, host: &str) -> String {
    format!("{}@{}", string(user), string(host))
}
