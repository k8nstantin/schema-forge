// Tables: what is here (docs/canvas_perspectives.xml). Every table under its namespace, searchable by table or column
// name, sortable by family, columns or links. The list draws only the rows in view, so thousands of tables scroll as
// smoothly as ten.
import { useMemo, useState } from "react";

import type { Context } from "./canvas_context.ts";

const ROW = 30;

type Line = { kind: "namespace"; id: string; name: string; count: number } | { kind: "table"; id: string };

export function TablesView({ ctx }: { ctx: Context }) {
  const [search, setSearch] = useState("");
  const [sort, setSort] = useState<"name" | "family" | "columns" | "links">("name");
  const [scroll, setScroll] = useState(0);
  const [height, setHeight] = useState(800);

  // every drawn table: what the shape groups (copies stack under their table and are listed with it)
  const tables = useMemo(() => ctx.shape.families.flatMap((f) => f.objects), [ctx.shape]);
  const haystack = useMemo(() => {
    const out = new Map<string, string>();
    for (const id of tables) {
      const o = ctx.ix.objects.get(id);
      const columns = (ctx.ix.columnsOf.get(id) ?? []).map((c) => c.name).join(" ");
      out.set(id, `${o?.name ?? ""} ${columns}`.toLowerCase());
    }
    return out;
  }, [tables, ctx.ix]);

  const lines = useMemo(() => {
    const words = search.toLowerCase().split(/\s+/).filter(Boolean);
    const found = tables.filter((id) => words.every((w) => haystack.get(id)?.includes(w)));
    const links = (id: string) => (ctx.linksFrom.get(id)?.length ?? 0) + (ctx.linksTo.get(id)?.length ?? 0);
    const key = (id: string): [string | number, string] => {
      const name = ctx.ix.objects.get(id)?.name ?? "";
      if (sort === "family") return [ctx.familyOf.get(id)?.name ?? "", name];
      if (sort === "columns") return [-(ctx.ix.columnsOf.get(id)?.length ?? 0), name];
      if (sort === "links") return [-links(id), name];
      return [name, name];
    };
    const byNamespace = new Map<string, string[]>();
    for (const id of found) {
      const ns = ctx.ix.objects.get(id)?.namespace ?? "";
      byNamespace.set(ns, [...(byNamespace.get(ns) ?? []), id]);
    }
    const out: Line[] = [];
    const namespaces = [...ctx.ix.view.namespaces].sort((a, b) => a.position - b.position);
    for (const ns of namespaces) {
      const ids = byNamespace.get(ns.id);
      if (!ids) continue;
      ids.sort((a, b) => {
        const [ka, na] = key(a);
        const [kb, nb] = key(b);
        return ka < kb ? -1 : ka > kb ? 1 : na.localeCompare(nb);
      });
      out.push({ kind: "namespace", id: ns.id, name: ns.name, count: ids.length });
      for (const id of ids) out.push({ kind: "table", id });
    }
    return out;
  }, [tables, haystack, search, sort, ctx]);

  const first = Math.max(0, Math.floor(scroll / ROW) - 10);
  const last = Math.min(lines.length, Math.ceil((scroll + height) / ROW) + 10);

  return (
    <section className="perspective tables">
      <div className="toolbar">
        <input
          type="search"
          placeholder="Search tables and columns"
          aria-label="Search tables and columns"
          value={search}
          onChange={(e) => setSearch(e.target.value)}
        />
        <label>
          Sort by{" "}
          <select value={sort} onChange={(e) => setSort(e.target.value as typeof sort)}>
            <option value="name">name</option>
            <option value="family">family</option>
            <option value="columns">columns</option>
            <option value="links">links</option>
          </select>
        </label>
        <span className="count" data-testid="table-count">
          {lines.filter((l) => l.kind === "table").length} tables
        </span>
      </div>
      <div
        className="scroller"
        ref={(el) => {
          if (el && Math.abs(el.clientHeight - height) > 1) setHeight(el.clientHeight);
        }}
        onScroll={(e) => setScroll(e.currentTarget.scrollTop)}
      >
        <div style={{ height: lines.length * ROW, position: "relative" }}>
          {lines.slice(first, last).map((line, i) => {
            const top = (first + i) * ROW;
            if (line.kind === "namespace") {
              return (
                <div key={`ns-${line.id}`} className="list-namespace" style={{ top }}>
                  {line.name} <span className="muted">· {line.count} tables</span>
                </div>
              );
            }
            const o = ctx.ix.objects.get(line.id);
            const copies = ctx.copiesUnder.get(line.id)?.length ?? 0;
            return (
              <button
                type="button"
                key={line.id}
                className={`list-table tint-${ctx.tint(line.id) % 6}`}
                style={{ top }}
                data-table={o?.name}
                onPointerEnter={() => ctx.point(line.id)}
                onClick={() => ctx.navigate("table", line.id)}
              >
                <span className="name">{o?.name}</span>
                <span className="muted">{ctx.familyOf.get(line.id)?.name}</span>
                <span className="muted">{ctx.ix.columnsOf.get(line.id)?.length ?? 0} columns</span>
                <span className="muted">{(ctx.linksFrom.get(line.id)?.length ?? 0) + (ctx.linksTo.get(line.id)?.length ?? 0)} links</span>
                {copies ? <span className="badge">+{copies} copies</span> : <span />}
              </button>
            );
          })}
        </div>
      </div>
    </section>
  );
}
