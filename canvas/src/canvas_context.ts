// What every perspective draws from: the design indexed, its shape, and what is worked out from both once per turn
// (each table's family, its links in and out, its colour), with the actions every perspective shares.
import type { Client, Shape } from "./server_client.ts";
import { type Indexed, reference } from "./design_state.ts";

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
  client: Client,
  point: (reference: string) => void,
  navigate: (perspective: string, item?: string) => void,
): Context {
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
    tint: (object) => {
      const f = familyOf.get(object);
      if (byFamily && f) return familyIndex.get(familyKey(f)) ?? 0;
      return namespaceIndex.get(ix.objects.get(object)?.namespace ?? "") ?? 0;
    },
    point: (object, column) => point(reference(ix, object, column)),
    navigate,
  };
}
