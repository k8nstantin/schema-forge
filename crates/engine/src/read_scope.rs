//! What a read takes from its source (decision read-scope): everything, or the kinds and objects a person chose, each
//! all when empty, as the cortex's rows give them (`cortex.read_scopes`, `read_scope_kinds`, `read_scope_objects`).
//! An engine reads exactly the objects its scope gives, and keeps every reference to an object the source holds and the
//! scope leaves out by its name (task SF-88, steps 1 and 2).

/// One object chosen: by its name (with its kind, since a table and a procedure may share one) or by a LIKE pattern of
/// names, which matches every kind chosen. Exactly one of `name` and `pattern`.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct ScopeObject {
    /// Its kind, as `cortex.object_kinds.id` names it (`<engine>/<kind>`); set with a name, None with a pattern.
    pub kind: Option<String>,
    /// The namespace that holds it; None for an object of the server itself, which no namespace holds (an account).
    pub namespace: Option<String>,
    /// Its name as the source holds it.
    pub name: Option<String>,
    /// A LIKE pattern of names: `%` any run of characters, `_` any one, `\` before either taking it as itself.
    pub pattern: Option<String>,
}

/// A read's choice.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct ReadScope {
    /// Every object the engine reads at the source's version; then `kinds` and `objects` are empty.
    pub everything: bool,
    /// The kinds read (`cortex.object_kinds.id`); none: every kind.
    pub kinds: Vec<String>,
    /// The objects read; none: every object of the kinds read.
    pub objects: Vec<ScopeObject>,
}

/// How a reference from an object read to another object is kept.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Referred {
    /// The other object is read too: the reference is kept by its id.
    Read,
    /// The source holds it and the scope leaves it out: the reference is kept by its name.
    ByName,
    /// The source holds no such object: the reference is not one (a name in a body that names nothing).
    NotHeld,
}

impl ReadScope {
    /// The scope of everything.
    #[must_use]
    pub fn everything() -> ReadScope {
        ReadScope {
            everything: true,
            ..ReadScope::default()
        }
    }

    /// Whether an object of this kind, namespace and name is read.
    #[must_use]
    pub fn chooses(&self, kind: &str, namespace: Option<&str>, name: &str) -> bool {
        if self.everything {
            return true;
        }
        if !self.kinds.is_empty() && !self.kinds.iter().any(|k| k == kind) {
            return false;
        }
        self.objects.is_empty()
            || self.objects.iter().any(|o| {
                o.namespace.as_deref() == namespace
                    && match (&o.name, &o.pattern) {
                        (Some(n), None) => n == name && o.kind.as_deref() == Some(kind),
                        (None, Some(p)) => like(name, p),
                        _ => false,
                    }
            })
    }

    /// How a reference to an object is kept: by its id when it is read, by its name when the source holds it and the
    /// scope leaves it out, and not at all when the source holds nothing of that name.
    #[must_use]
    pub fn referred(&self, held: bool, kind: &str, namespace: Option<&str>, name: &str) -> Referred {
        match (held, self.chooses(kind, namespace, name)) {
            (false, _) => Referred::NotHeld,
            (true, true) => Referred::Read,
            (true, false) => Referred::ByName,
        }
    }

    /// The namespaces chosen whole (the pattern `%`), read even when they hold nothing.
    #[must_use]
    pub fn whole_namespaces(&self) -> Vec<&str> {
        self.objects
            .iter()
            .filter(|o| o.pattern.as_deref() == Some("%"))
            .filter_map(|o| o.namespace.as_deref())
            .collect()
    }
}

/// Whether `name` matches the LIKE `pattern`, case-sensitive as PostgreSQL's LIKE is.
#[must_use]
pub fn like(name: &str, pattern: &str) -> bool {
    /// One part of a pattern.
    #[derive(Clone, Copy)]
    enum Part {
        Any,
        One,
        Char(char),
    }
    let mut parts = Vec::new();
    let mut chars = pattern.chars();
    while let Some(c) = chars.next() {
        parts.push(match c {
            '%' => Part::Any,
            '_' => Part::One,
            '\\' => Part::Char(chars.next().unwrap_or('\\')),
            c => Part::Char(c),
        });
    }
    let text: Vec<char> = name.chars().collect();
    // the classic match with one point to go back to: the last %, and where in the text it was tried from
    let (mut p, mut t) = (0, 0);
    let mut back: Option<(usize, usize)> = None;
    while t < text.len() {
        match parts.get(p) {
            Some(Part::Any) => {
                back = Some((p, t));
                p += 1;
            }
            Some(Part::One) => {
                p += 1;
                t += 1;
            }
            Some(Part::Char(c)) if *c == text[t] => {
                p += 1;
                t += 1;
            }
            _ => match back {
                Some((bp, bt)) => {
                    p = bp + 1;
                    t = bt + 1;
                    back = Some((bp, bt + 1));
                }
                None => return false,
            },
        }
    }
    parts[p..].iter().all(|part| matches!(part, Part::Any))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn by_name(kind: &str, namespace: &str, name: &str) -> ScopeObject {
        ScopeObject {
            kind: Some(kind.into()),
            namespace: Some(namespace.into()),
            name: Some(name.into()),
            pattern: None,
        }
    }

    fn by_pattern(namespace: Option<&str>, pattern: &str) -> ScopeObject {
        ScopeObject {
            kind: None,
            namespace: namespace.map(Into::into),
            name: None,
            pattern: Some(pattern.into()),
        }
    }

    #[test]
    fn a_scope_of_kinds_or_objects_leaves_every_other_object_out() {
        // kinds alone: every object of those kinds, none of another
        let kinds = ReadScope {
            everything: false,
            kinds: vec!["t/table".into(), "t/view".into()],
            objects: vec![],
        };
        assert!(kinds.chooses("t/table", Some("shop"), "orders"));
        assert!(kinds.chooses("t/view", Some("crm"), "leads"));
        assert!(!kinds.chooses("t/procedure", Some("shop"), "orders"));
        assert!(!kinds.chooses("t/account", None, "app@%"));
        // objects by name: that kind, namespace and name only, a routine of the same name left out
        let named = ReadScope {
            everything: false,
            kinds: vec![],
            objects: vec![by_name("t/table", "shop", "orders")],
        };
        assert!(named.chooses("t/table", Some("shop"), "orders"));
        assert!(!named.chooses("t/procedure", Some("shop"), "orders"));
        assert!(!named.chooses("t/table", Some("crm"), "orders"));
        assert!(!named.chooses("t/table", Some("shop"), "customers"));
        // objects by pattern, of the kinds chosen; an account by a pattern with no namespace
        let patterned = ReadScope {
            everything: false,
            kinds: vec!["t/table".into(), "t/account".into()],
            objects: vec![by_pattern(Some("shop"), "order\\_%"), by_pattern(None, "app%")],
        };
        assert!(patterned.chooses("t/table", Some("shop"), "order_lines"));
        assert!(
            !patterned.chooses("t/table", Some("shop"), "orders"),
            "the escaped _ is itself"
        );
        assert!(
            !patterned.chooses("t/view", Some("shop"), "order_lines"),
            "a kind not chosen"
        );
        assert!(
            !patterned.chooses("t/table", Some("crm"), "order_lines"),
            "another namespace"
        );
        assert!(patterned.chooses("t/account", None, "app@%"));
        assert!(!patterned.chooses("t/account", None, "root@localhost"));
        // a whole namespace: the pattern %, named as one even when it holds nothing
        let whole = ReadScope {
            everything: false,
            kinds: vec![],
            objects: vec![by_pattern(Some("empty"), "%")],
        };
        assert!(whole.chooses("t/table", Some("empty"), "anything"));
        assert!(!whole.chooses("t/table", Some("shop"), "orders"));
        assert_eq!(whole.whole_namespaces(), vec!["empty"]);
        // everything
        assert!(ReadScope::everything().chooses("t/event", Some("x"), "y"));
        // a pattern matches as PostgreSQL's LIKE does, case and all
        for (name, pattern, matched) in [
            ("orders", "orders", true),
            ("orders", "Orders", false),
            ("orders", "ord%", true),
            ("orders", "%ers", true),
            ("orders", "%d%r%", true),
            ("orders", "o_ders", true),
            ("orders", "o_ers", false),
            ("", "%", true),
            ("", "_", false),
            ("a%b", "a\\%b", true),
            ("axb", "a\\%b", false),
            ("aaa", "%a%a%a%", true),
            ("aa", "%a%a%a%", false),
        ] {
            assert_eq!(like(name, pattern), matched, "{name} LIKE {pattern}");
        }
    }

    #[test]
    fn a_reference_to_an_object_not_chosen_is_kept_by_its_name() {
        let scope = ReadScope {
            everything: false,
            kinds: vec![],
            objects: vec![by_name("t/table", "shop", "orders")],
        };
        // orders is read: by id; customers, held and left out: by name; a name the source holds nowhere: none
        assert_eq!(scope.referred(true, "t/table", Some("shop"), "orders"), Referred::Read);
        assert_eq!(
            scope.referred(true, "t/table", Some("shop"), "customers"),
            Referred::ByName
        );
        assert_eq!(
            scope.referred(false, "t/table", Some("shop"), "ghost"),
            Referred::NotHeld
        );
        // a scope of everything keeps every held reference by id
        assert_eq!(
            ReadScope::everything().referred(true, "t/table", Some("shop"), "customers"),
            Referred::Read
        );
    }
}
