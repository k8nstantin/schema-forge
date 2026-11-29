// A table drawn as a card: its name, its namespace, and its columns with their cues (the key's letters, a faint ring
// for nullable, the joining columns marked), as the link diagram and the Map draw it.
import type { Context } from "./canvas_context.ts";
import type { CardRow, DiagramCard } from "./link_diagram.tsx";

/** A table's card; `joins` names the columns its lines in this drawing land on. */
export function tableCard(ctx: Context, object: string, opts: { middle?: boolean; joins?: Set<string>; pinned?: boolean } = {}): DiagramCard {
  const o = ctx.ix.objects.get(object);
  const keys = ctx.ix.keyColumns.get(object);
  const rows: CardRow[] = (ctx.ix.columnsOf.get(object) ?? []).map((c) => {
    const key = keys?.primary.has(c.id) ? "PK" : keys?.foreign.has(c.id) ? "FK" : keys?.unique.has(c.id) ? "UQ" : undefined;
    return {
      id: c.id,
      text: c.name,
      detail: c.type,
      ...(key ? { key } : {}),
      joins: opts.joins?.has(c.id) ?? false,
      nullable: c.nullable,
    };
  });
  // the key and the joining columns first, as the link diagram shows them
  rows.sort((a, b) => Number(Boolean(b.key) || Boolean(b.joins)) - Number(Boolean(a.key) || Boolean(a.joins)));
  return {
    id: object,
    title: o?.name ?? object,
    subtitle: ctx.ix.namespaces.get(o?.namespace ?? "")?.name ?? "",
    rows,
    middle: opts.middle ?? false,
    tint: ctx.tint(object),
    pinned: opts.pinned ?? false,
  };
}
