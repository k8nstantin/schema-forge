// What every perspective draws from: the design indexed, its shape, its relations, and what is worked out from them once
// per turn (each table's family, its links in and out, its colour, what each object does to others and what reaches
// it), with the actions every perspective shares.
import type { Client, LinkRow, Links, Shape } from "./server_client.ts";
import { type Indexed, reference } from "./design_state.ts";

/** A relation reaching an object: the link, and whether it reaches it by the pattern of a name built while it runs. */
export interface Reaching {
  link: LinkRow;
  byPattern: boolean;
}

/** Whether a LIKE pattern (`\` escaping) matches a name, as the server's walk matches it. */
export function likeMatches(pattern: string, name: string): boolean {
  return likeRegExp(pattern).test(name);
}

/** A LIKE pattern as a regular expression, made once per pattern. */
function likeRegExp(pattern: string): RegExp {
  let source = "";
  for (let i = 0; i < pattern.length; i++) {
    const c = pattern[i] ?? "";
    if (c === "\\") {
      i += 1;
      source += (pattern[i] ?? "\\").replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
    } else if (c === "%") source += "[\\s\\S]*";
    else if (c === "_") source += "[\\s\\S]";
    else source += c.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
  }
  return new RegExp(`^${source}$`);
}

/** Appends to a map's list, made when first needed. */
function push<T>(map: Map<string, T[]>, key: string, item: T) {
  const list = map.get(key);
  if (list) list.push(item);
  else map.set(key, [item]);
}

/** What each object does to others (out), and what reaches each object (into), from a design's links. */
function relations(ix: Indexed, links: Links | null): { out: Map<string, LinkRow[]>; into: Map<string, Reaching[]> } {
  const out = new Map<string, LinkRow[]>();
  const into = new Map<string, Reaching[]>();
  if (!links) return { out, into };
  const relationsIn = new Map<string, { id: string; name: string }[]>();
  for (const o of ix.view.objects) {
    if (o.kind !== "table" && o.kind !== "view") continue;
    push(relationsIn, ix.namespaces.get(o.namespace)?.name ?? "", { id: o.id, name: o.name });
  }
  const compiled = new Map<string, RegExp>();
  for (const l of links.links) {
    push(out, l.object, l);
    if (l.target) {
      push(into, l.target, { link: l, byPattern: false });
    } else if (l.pattern && /[^%]/.test(l.pattern)) {
      let re = compiled.get(l.pattern);
      if (!re) {
        re = likeRegExp(l.pattern);
        compiled.set(l.pattern, re);
      }
      const candidates = l.target_namespace ? (relationsIn.get(l.target_namespace) ?? []) : [...relationsIn.values()].flat();
      for (const c of candidates) {
        if (c.id !== l.object && re.test(c.name)) push(into, c.id, { link: l, byPattern: true });
      }
    }
  }
  return { out, into };
}

export type Family = Shape["families"][number];
export type Link = Shape["links"][number];

/** A family's key: its namespace and name, unique in the design. */
export function familyKey(f: Family): string {
  return `${f.namespace}:${f.name}`;
}

export interface Context {
  design: string;
  ix: Indexed;
  shape: Shape;
  client: Client;
  familyOf: Map<string, Family>;
  families: Map<string, Family>;
  linksFrom: Map<string, Link[]>;
  linksTo: Map<string, Link[]>;
  copiesUnder: Map<string, string[]>;
  /** The design's links, once the server has worked them out; null until then. */
  links: Links | null;
  /** What each object calls, reads, writes, makes, changes, drops, is on, references or uses, in its body's order. */
  relationsOut: Map<string, LinkRow[]>;
  /** What reaches each object: the links naming it, and those whose pattern matches its name. */
  relationsIn: Map<string, Reaching[]>;
  /** The colour of a table's card: its family's when the design has six families or fewer, else its namespace's. */
  tint: (object: string) => number;
  /** Points at a table or a column: shown in the top bar as its reference, which C copies. */
  point: (object: string, column?: string) => void;
  navigate: (perspective: string, item?: string) => void;
}

export function context(
  design: string,
  ix: Indexed,
  shape: Shape,
  links: Links | null,
  client: Client,
  point: (reference: string) => void,
  navigate: (perspective: string, item?: string) => void,
): Context {
  const related = relations(ix, links);
  const familyOf = new Map<string, Family>();
  const families = new Map<string, Family>();
  for (const f of shape.families) {
    families.set(familyKey(f), f);
    for (const o of f.objects) familyOf.set(o, f);
  }
  const linksFrom = new Map<string, Link[]>();
  const linksTo = new Map<string, Link[]>();
  for (const l of shape.links) {
    linksFrom.set(l.from, [...(linksFrom.get(l.from) ?? []), l]);
    linksTo.set(l.to, [...(linksTo.get(l.to) ?? []), l]);
  }
  const copiesUnder = new Map(shape.copies.map((c) => [c.under, c.copies]));
  const byFamily = shape.families.length <= 6;
  const familyIndex = new Map(shape.families.map((f, i) => [familyKey(f), i]));
  const namespaceIndex = new Map(ix.view.namespaces.map((n, i) => [n.id, i]));
  return {
    design,
    ix,
    shape,
    client,
    familyOf,
    families,
    linksFrom,
    linksTo,
    copiesUnder,
    links,
    relationsOut: related.out,
    relationsIn: related.into,
    tint: (object) => {
      const f = familyOf.get(object);
      if (byFamily && f) return familyIndex.get(familyKey(f)) ?? 0;
      return namespaceIndex.get(ix.objects.get(object)?.namespace ?? "") ?? 0;
    },
    point: (object, column) => point(reference(ix, object, column)),
    navigate,
  };
}
