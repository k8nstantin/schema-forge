// Map: how the families fit (docs/canvas_perspectives.xml). The whole schema: families as cards in columns, left to
// right by who refers to whom, each line carrying its count. One family: its tables in the middle, the families that
// refer to it on the left, the ones it refers to on the right. Dragging a table in a family's drawing pins it there.
import { useMemo, useState } from "react";

import { type Context, familyKey } from "./canvas_context.ts";
import { type Card, linkLayout, mapLayout } from "./diagram_layout.ts";
import { type DiagramCard, type DiagramLine, LinkDiagram } from "./link_diagram.tsx";
import { tableCard } from "./table_cards.ts";

export function MapView({ ctx, family }: { ctx: Context; family?: string }) {
  const [error, setError] = useState<string | null>(null);
  const chosen = family ? ctx.families.get(family) : undefined;

  // links between families, with their counts
  const between = useMemo(() => {
    const counts = new Map<string, number>();
    for (const l of ctx.shape.links) {
      const a = ctx.familyOf.get(l.from);
      const b = ctx.familyOf.get(l.to);
      if (!a || !b) continue;
      const ka = familyKey(a);
      const kb = familyKey(b);
      if (ka === kb) continue;
      counts.set(`${ka}\u0000${kb}`, (counts.get(`${ka}\u0000${kb}`) ?? 0) + 1);
    }
    return [...counts].map(([k, count]) => {
      const [from, to] = k.split("\u0000") as [string, string];
      return { from, to, count };
    });
  }, [ctx]);

  const whole = useMemo(() => {
    const families = ctx.shape.families;
    const cards: DiagramCard[] = families.map((f, i) => ({
      id: familyKey(f),
      title: f.name,
      subtitle: `${f.objects.length} tables`,
      rows: f.objects.map((o) => ({ id: o, text: ctx.ix.objects.get(o)?.name ?? o })),
      tint: families.length <= 6 ? i : ctx.tint(f.objects[0] ?? ""),
    }));
    const boxes = mapLayout(
      families.map((f) => ({ id: familyKey(f), name: f.name, rows: f.objects.length })),
      between,
    );
    const lines: DiagramLine[] = between.map((b) => ({ from: b.from, to: b.to, label: String(b.count) }));
    return { cards, boxes, lines };
  }, [ctx, between]);

  const one = useMemo(() => {
    if (!chosen) return null;
    const key = familyKey(chosen);
    const pins = new Map<string, { x: number; y: number }>();
    for (const p of ctx.ix.view.layout_pins) {
      // a family's pin names the family; its table's namespace tells families of the same name apart
      if (p.drawing === "family" && p.family === chosen.name && chosen.objects.includes(p.object)) pins.set(p.object, { x: p.x, y: p.y });
    }
    const inside = new Set(chosen.objects);
    const referring = between.filter((b) => b.to === key).map((b) => b.from);
    const referred = between.filter((b) => b.from === key).map((b) => b.to);
    // the tables that link across first, as the doc gives it
    const crossing = (o: string) =>
      (ctx.linksFrom.get(o) ?? []).some((l) => !inside.has(l.to)) || (ctx.linksTo.get(o) ?? []).some((l) => !inside.has(l.from));
    const middle: Card[] = chosen.objects.map((o) => ({
      id: o,
      name: `${crossing(o) ? "0" : "1"}${ctx.ix.objects.get(o)?.name ?? o}`,
      rows: ctx.ix.columnsOf.get(o)?.length ?? 0,
    }));
    const familyCard = (k: string): Card => ({ id: k, name: ctx.families.get(k)?.name ?? k, rows: ctx.families.get(k)?.objects.length ?? 0 });
    const boxes = linkLayout(referring.map(familyCard), middle, referred.map(familyCard), pins);
    const cards: DiagramCard[] = [
      ...chosen.objects.map((o) => tableCard(ctx, o, { middle: true, pinned: pins.has(o) })),
      ...[...new Set([...referring, ...referred])].map((k) => {
        const f = ctx.families.get(k);
        return {
          id: k,
          title: f?.name ?? k,
          subtitle: `${f?.objects.length ?? 0} tables`,
          rows: (f?.objects ?? []).map((o) => ({ id: o, text: ctx.ix.objects.get(o)?.name ?? o })),
          tint: ctx.tint(f?.objects[0] ?? ""),
        };
      }),
    ];
    const lines: DiagramLine[] = [];
    for (const l of ctx.shape.links) {
      const from = inside.has(l.from) ? l.from : ctx.familyOf.get(l.from) ? familyKey(ctx.familyOf.get(l.from)!) : null;
      const to = inside.has(l.to) ? l.to : ctx.familyOf.get(l.to) ? familyKey(ctx.familyOf.get(l.to)!) : null;
      if (!from || !to || from === to || (!inside.has(l.from) && !inside.has(l.to))) continue;
      lines.push({ from, to });
    }
    return { cards, boxes, lines, key };
  }, [chosen, ctx, between]);

  return (
    <section className="perspective map">
      <div className="toolbar">
        {one ? (
          <>
            <button type="button" onClick={() => ctx.navigate("map")}>
              The whole schema
            </button>
            <h1 data-testid="family-name">{chosen?.name}</h1>
            <span className="muted">{chosen?.objects.length} tables · drag a table to pin it</span>
          </>
        ) : (
          <>
            <h1>The whole schema</h1>
            <span className="muted">
              {ctx.shape.families.length} families · {between.length} links between them
            </span>
          </>
        )}
      </div>
      {error ? <p className="error">{error}</p> : null}
      {one ? (
        <LinkDiagram
          label={`The drawing of the family ${chosen?.name ?? ""}`}
          cards={one.cards}
          boxes={one.boxes}
          lines={one.lines}
          onOpen={(id) => (ctx.families.has(id) ? ctx.navigate("map", id) : ctx.navigate("table", id))}
          onPoint={(id, row) => (ctx.ix.objects.has(id) ? ctx.point(id, row) : undefined)}
          onPin={(id, x, y) => {
            if (!ctx.ix.objects.has(id)) return;
            ctx.client
              .change(ctx.design, { change: "pin", object: id, drawing: "family", family: chosen?.name ?? null, centre: null, x, y })
              .then(() => setError(null))
              .catch((e: unknown) => setError(String(e)));
          }}
        />
      ) : (
        <LinkDiagram
          label="The whole schema's families"
          cards={whole.cards}
          boxes={whole.boxes}
          lines={whole.lines}
          onOpen={(id) => ctx.navigate("map", id)}
        />
      )}
      {!one ? (
        <p className="muted unlinked">
          Families with no links across:{" "}
          {ctx.shape.families
            .filter((f) => !between.some((b) => b.from === familyKey(f) || b.to === familyKey(f)))
            .map((f) => f.name)
            .join(", ") || "none"}
        </p>
      ) : null}
    </section>
  );
}
