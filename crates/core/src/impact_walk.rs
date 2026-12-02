//! The impact walk (task SF-158, step 10; decision insight-layer): from one object, what it reaches by the links its
//! design's objects state (what it calls, reads, writes, makes, changes, drops, is on, references or uses), what
//! reaches it, or both, step by step to the depth asked. A link whose name was built while it runs reaches every table
//! and view of its namespace whose name its pattern matches; a pattern with no fixed part reaches nothing. It never
//! names an engine: the links and objects are the cortex's and insight's rows.

use std::collections::{BTreeMap, BTreeSet, HashMap, VecDeque};

use serde::{Deserialize, Serialize};
use uuid::Uuid;

/// An object as the walk knows it.
#[derive(Clone, Debug)]
pub struct WalkObject {
    /// Its id.
    pub id: Uuid,
    /// Its namespace's name.
    pub namespace: String,
    /// Its name.
    pub name: String,
    /// Its kind (`table`, `view`, `procedure`).
    pub kind: String,
}

/// A link as the walk knows it: one row of `insight.links`.
#[derive(Clone, Debug)]
pub struct WalkLink {
    /// The link's id.
    pub id: Uuid,
    /// The object that states it.
    pub object: Uuid,
    /// What it does to the other.
    pub verb: String,
    /// The object it names, when it resolved.
    pub target: Option<Uuid>,
    /// The namespace of the name, as written or implied.
    pub target_namespace: Option<String>,
    /// The name as written, when it did not resolve: an object the design does not hold (a read left it out); none
    /// for a name built while it runs.
    pub target_name: Option<String>,
    /// For a name built while it runs, the LIKE pattern of its fixed parts.
    pub pattern: Option<String>,
}

/// Which way to walk.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Deserialize, Serialize)]
#[cfg_attr(feature = "openapi", derive(utoipa::ToSchema))]
#[serde(rename_all = "snake_case")]
pub enum Direction {
    /// What reaches the object.
    In,
    /// What the object reaches.
    Out,
    /// Both.
    Both,
}

/// The walk's answer.
#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
#[cfg_attr(feature = "openapi", derive(utoipa::ToSchema))]
pub struct Impact {
    /// The object walked from.
    pub root: Uuid,
    /// Every object reached, the root first, then by step.
    pub nodes: Vec<ImpactNode>,
    /// Every link the walk followed.
    pub edges: Vec<ImpactEdge>,
    /// True when the walk stopped at [`MAX_NODES`] objects before the depth asked.
    pub truncated: bool,
    /// Every link from an object the walk reached to a name the design does not hold, where the walk ends: filled only
    /// on a walk out (out or both), from the objects it reached short of the depth asked.
    pub outside: Vec<ImpactOutside>,
}

/// A link from an object the walk reached to an object the design does not hold, named as the server holds it (a read
/// left it out, decision exact-migration).
#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
#[cfg_attr(feature = "openapi", derive(utoipa::ToSchema))]
pub struct ImpactOutside {
    /// The link (`insight.links.id`).
    pub link: Uuid,
    /// The object that states it.
    pub from: Uuid,
    /// What it does to the name.
    pub verb: String,
    /// The namespace of the name, as written or implied; none for an object of the server itself.
    pub namespace: Option<String>,
    /// The name, as the server holds it.
    pub name: String,
}

/// An object the walk reached.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize)]
#[cfg_attr(feature = "openapi", derive(utoipa::ToSchema))]
pub struct ImpactNode {
    /// The object.
    pub object: Uuid,
    /// How many links away: positive for what the root reaches, negative for what reaches it, 0 for the root.
    pub step: i32,
}

/// A link the walk followed.
#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
#[cfg_attr(feature = "openapi", derive(utoipa::ToSchema))]
pub struct ImpactEdge {
    /// The link (`insight.links.id`).
    pub link: Uuid,
    /// The object that states it.
    pub from: Uuid,
    /// The object it reaches.
    pub to: Uuid,
    /// What it does to it.
    pub verb: String,
    /// True when it reaches `to` by a pattern of a name built while it runs.
    pub by_pattern: bool,
}

/// The most objects a walk returns: a canvas draws no more, and an agent asks again nearer.
pub const MAX_NODES: usize = 2000;

/// Whether a LIKE pattern (`\` escaping) matches a name.
fn like(pattern: &str, name: &str) -> bool {
    // the pattern's parts: a literal character, any one character (_), or any run (%)
    #[derive(Clone, Copy)]
    enum P {
        Char(char),
        One,
        Run,
    }
    let mut parts = Vec::new();
    let mut chars = pattern.chars();
    while let Some(c) = chars.next() {
        parts.push(match c {
            '\\' => P::Char(chars.next().unwrap_or('\\')),
            '_' => P::One,
            '%' => P::Run,
            other => P::Char(other),
        });
    }
    let name: Vec<char> = name.chars().collect();
    // dynamic programming over (part, character)
    let mut can = vec![false; name.len() + 1];
    can[0] = true;
    for p in &parts {
        let mut next = vec![false; name.len() + 1];
        for i in 0..=name.len() {
            if !can[i] {
                continue;
            }
            match p {
                P::Run => {
                    for slot in next.iter_mut().skip(i) {
                        *slot = true;
                    }
                }
                P::One => {
                    if i < name.len() {
                        next[i + 1] = true;
                    }
                }
                P::Char(c) => {
                    if i < name.len() && name[i] == *c {
                        next[i + 1] = true;
                    }
                }
            }
        }
        can = next;
    }
    can[name.len()]
}

/// Whether a pattern has a fixed part: one without reaches nothing.
fn has_fixed_part(pattern: &str) -> bool {
    pattern.chars().any(|c| c != '%')
}

/// The walk from `root`, `depth` steps (1 to 6) in `direction`.
#[must_use]
pub fn walk(objects: &[WalkObject], links: &[WalkLink], root: Uuid, direction: Direction, depth: u8) -> Impact {
    let depth = i32::from(depth.clamp(1, 6));
    // what a pattern can reach: the tables and views, by namespace
    let relations: Vec<&WalkObject> = objects
        .iter()
        .filter(|o| o.kind == "table" || o.kind == "view")
        .collect();
    let reached_by = |l: &WalkLink| -> Vec<(Uuid, bool)> {
        match (&l.target, &l.pattern) {
            (Some(t), _) => vec![(*t, false)],
            (None, Some(p)) if has_fixed_part(p) => relations
                .iter()
                .filter(|o| l.target_namespace.as_ref().is_none_or(|ns| *ns == o.namespace) && like(p, &o.name))
                .map(|o| (o.id, true))
                .collect(),
            _ => Vec::new(),
        }
    };
    // the links out of each object, and into each object, each with what it reaches and how
    let mut out_of: HashMap<Uuid, Vec<(&WalkLink, Uuid, bool)>> = HashMap::new();
    let mut into: HashMap<Uuid, Vec<(&WalkLink, Uuid, bool)>> = HashMap::new();
    // the links out of each object to a name the design does not hold: the walk ends there
    let mut out_of_design: HashMap<Uuid, Vec<&WalkLink>> = HashMap::new();
    for l in links {
        if l.target.is_none() && l.pattern.is_none() && l.target_name.is_some() {
            out_of_design.entry(l.object).or_default().push(l);
        }
        for (to, by_pattern) in reached_by(l) {
            if to == l.object {
                continue;
            }
            out_of.entry(l.object).or_default().push((l, to, by_pattern));
            into.entry(to).or_default().push((l, to, by_pattern));
        }
    }
    let mut steps: BTreeMap<Uuid, i32> = BTreeMap::new();
    steps.insert(root, 0);
    let mut edges: BTreeSet<(Uuid, Uuid, Uuid, String, bool)> = BTreeSet::new();
    let mut outside: BTreeSet<(Uuid, Uuid, String, Option<String>, String)> = BTreeSet::new();
    let mut truncated = false;
    for sign in [1i32, -1] {
        if (sign == 1 && direction == Direction::In) || (sign == -1 && direction == Direction::Out) {
            continue;
        }
        let mut queue: VecDeque<(Uuid, i32)> = VecDeque::from([(root, 0)]);
        let mut seen: BTreeSet<Uuid> = BTreeSet::from([root]);
        while let Some((at, step)) = queue.pop_front() {
            if step.abs() >= depth {
                continue;
            }
            if sign == 1 {
                for l in out_of_design.get(&at).into_iter().flatten() {
                    if let Some(name) = &l.target_name {
                        outside.insert((l.id, l.object, l.verb.clone(), l.target_namespace.clone(), name.clone()));
                    }
                }
            }
            let next: Vec<(Uuid, Uuid, Uuid, String, bool)> = if sign == 1 {
                out_of.get(&at).map_or_else(Vec::new, |v| {
                    v.iter()
                        .map(|(l, to, p)| (l.id, l.object, *to, l.verb.clone(), *p))
                        .collect()
                })
            } else {
                into.get(&at).map_or_else(Vec::new, |v| {
                    v.iter()
                        .map(|(l, to, p)| (l.id, l.object, *to, l.verb.clone(), *p))
                        .collect()
                })
            };
            for (link, from, to, verb, p) in next {
                let other = if sign == 1 { to } else { from };
                if !seen.contains(&other) {
                    if steps.len() >= MAX_NODES && !steps.contains_key(&other) {
                        truncated = true;
                        continue;
                    }
                    seen.insert(other);
                    steps.entry(other).or_insert(sign * (step.abs() + 1));
                    queue.push_back((other, sign * (step.abs() + 1)));
                }
                edges.insert((link, from, to, verb, p));
            }
        }
    }
    let mut nodes: Vec<ImpactNode> = steps
        .into_iter()
        .map(|(object, step)| ImpactNode { object, step })
        .collect();
    nodes.sort_by_key(|n| (n.step.abs(), n.step, n.object));
    Impact {
        root,
        nodes,
        edges: edges
            .into_iter()
            .map(|(link, from, to, verb, by_pattern)| ImpactEdge {
                link,
                from,
                to,
                verb,
                by_pattern,
            })
            .collect(),
        truncated,
        outside: outside
            .into_iter()
            .map(|(link, from, verb, namespace, name)| ImpactOutside {
                link,
                from,
                verb,
                namespace,
                name,
            })
            .collect(),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn id(n: u128) -> Uuid {
        Uuid::from_u128(n)
    }

    fn object(n: u128, name: &str, kind: &str) -> WalkObject {
        WalkObject {
            id: id(n),
            namespace: "shop".into(),
            name: name.into(),
            kind: kind.into(),
        }
    }

    fn link(n: u128, from: u128, verb: &str, to: Option<u128>, pattern: Option<&str>) -> WalkLink {
        WalkLink {
            id: id(100 + n),
            object: id(from),
            verb: verb.into(),
            target: to.map(id),
            target_namespace: Some("shop".into()),
            target_name: None,
            pattern: pattern.map(Into::into),
        }
    }

    /// job (1) calls load (2); load writes orders (3) and reads customers (4); the view totals (5) reads orders; the
    /// trigger t (6) is on orders and writes audit (7); purge (8) writes log_% (log_jan 9, log_feb 10), and a name
    /// built of nothing (%)
    fn design() -> (Vec<WalkObject>, Vec<WalkLink>) {
        let objects = vec![
            object(1, "job", "event"),
            object(2, "load", "procedure"),
            object(3, "orders", "table"),
            object(4, "customers", "table"),
            object(5, "totals", "view"),
            object(6, "t", "trigger"),
            object(7, "audit", "table"),
            object(8, "purge", "procedure"),
            object(9, "log_jan", "table"),
            object(10, "log_feb", "table"),
            object(11, "logXjan", "table"),
        ];
        let links = vec![
            link(1, 1, "calls", Some(2), None),
            link(2, 2, "writes", Some(3), None),
            link(3, 2, "reads", Some(4), None),
            link(4, 5, "reads", Some(3), None),
            link(5, 6, "on", Some(3), None),
            link(6, 6, "writes", Some(7), None),
            link(7, 8, "writes", None, Some("log\\_%")),
            link(8, 8, "writes", None, Some("%")),
        ];
        (objects, links)
    }

    fn steps(i: &Impact) -> Vec<(u128, i32)> {
        i.nodes.iter().map(|n| (n.object.as_u128(), n.step)).collect()
    }

    #[test]
    fn the_impact_walk_goes_in_out_or_both_to_the_depth_asked_and_a_pattern_reaches_every_table_whose_name_matches() {
        let (objects, links) = design();
        // out from the event, two steps: it calls load, which writes orders and reads customers
        let out = walk(&objects, &links, id(1), Direction::Out, 2);
        assert_eq!(steps(&out), vec![(1, 0), (2, 1), (3, 2), (4, 2)]);
        assert_eq!(walk(&objects, &links, id(1), Direction::Out, 1).nodes.len(), 2);
        // in to orders, two steps: load, totals and the trigger reach it; the event reaches load
        let into = walk(&objects, &links, id(3), Direction::In, 2);
        assert_eq!(steps(&into), vec![(3, 0), (2, -1), (5, -1), (6, -1), (1, -2)]);
        assert!(
            into.edges
                .iter()
                .any(|e| e.verb == "on" && e.from == id(6) && e.to == id(3))
        );
        // both, one step: what orders reaches (nothing) and what reaches it
        let both = walk(&objects, &links, id(6), Direction::Both, 1);
        assert_eq!(steps(&both), vec![(6, 0), (3, 1), (7, 1)]);
        // a pattern reaches every table whose name matches, its _ a character of its own; % alone reaches nothing
        let purge = walk(&objects, &links, id(8), Direction::Out, 1);
        assert_eq!(steps(&purge), vec![(8, 0), (9, 1), (10, 1)]);
        assert!(purge.edges.iter().all(|e| e.by_pattern));
        let log = walk(&objects, &links, id(9), Direction::In, 1);
        assert_eq!(steps(&log), vec![(9, 0), (8, -1)]);
        assert!(!log.truncated);
    }

    #[test]
    fn the_impact_walk_out_ends_at_a_name_not_in_the_design_and_a_walk_in_has_none() {
        let (objects, mut links) = design();
        // orders (3) references archive.customers, a table the read left out, by its name
        links.push(WalkLink {
            id: id(120),
            object: id(3),
            verb: "references".into(),
            target: None,
            target_namespace: Some("archive".into()),
            target_name: Some("customers".into()),
            pattern: None,
        });
        // out from load (2), two steps: load writes orders, and orders' reference ends at the name
        let out = walk(&objects, &links, id(2), Direction::Out, 2);
        assert_eq!(
            out.outside,
            vec![ImpactOutside {
                link: id(120),
                from: id(3),
                verb: "references".into(),
                namespace: Some("archive".into()),
                name: "customers".into(),
            }]
        );
        assert!(out.nodes.iter().all(|n| n.object != id(120)));
        // one step reaches orders, but not past it
        assert!(walk(&objects, &links, id(2), Direction::Out, 1).outside.is_empty());
        // from orders itself, out or both, one step: its own reference
        assert_eq!(walk(&objects, &links, id(3), Direction::Out, 1).outside.len(), 1);
        assert_eq!(walk(&objects, &links, id(3), Direction::Both, 1).outside.len(), 1);
        // a walk in has none: a name outside the design is only the far end of a link going out
        assert!(walk(&objects, &links, id(3), Direction::In, 6).outside.is_empty());
    }

    #[test]
    fn like_reads_its_escapes() {
        assert!(like("log\\_%", "log_jan"));
        assert!(!like("log\\_%", "logXjan"));
        assert!(like("a_c", "abc"));
        assert!(like("%", ""));
        assert!(!like("a%b", "ac"));
        assert!(like("a%b", "a-x-b"));
    }
}
