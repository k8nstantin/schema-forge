// Impact (task SF-158, step 10; decision insight-layer): one object in the middle, what it reaches to its right and
// what reaches it to its left, a column per step, each line named by its verb, a line reached by the pattern of a name
// built while it runs drawn dashed and named so (never by colour alone). A name the design does not hold (a read left
// it out, task SF-88) is drawn at the walk's edge, its outline dashed and its words saying so, its link's verb on it.
// The direction and the depth are chosen; a node clicked becomes the middle; the walk is the server's
// (GET /api/designs/{design}/impact/{object}).
import { useEffect, useMemo, useState } from "react";

import type { Context } from "./canvas_context.ts";
import type { Direction, Impact } from "./server_client.ts";

const COLUMN = 330;
const NODE_W = 230;
/** About how wide one character of a node's text is, for cutting a name to fit beside its kind. */
const CHAR_W = 6.6;

/** A name cut to the room its node leaves beside its kind. */
function fitted(name: string, kind: string): string {
  const room = Math.floor((NODE_W - 24 - kind.length * 5.6) / CHAR_W);
  return name.length > room ? `${name.slice(0, Math.max(4, room - 1))}…` : name;
}

/** A point on the cubic curve from (x1, y1) to (x2, y2) bent by `bend`, at `t` from its start. */
function along(x1: number, y1: number, x2: number, y2: number, bend: number, t: number): [number, number] {
  const u = 1 - t;
  const x = u * u * u * x1 + 3 * u * u * t * (x1 + bend) + 3 * u * t * t * (x2 - bend) + t * t * t * x2;
  const y = u * u * u * y1 + 3 * u * u * t * y1 + 3 * u * t * t * y2 + t * t * t * y2;
  return [x, y];
}
const NODE_H = 30;
const GAP = 8;
const TOP = 36;
/** The most nodes a column draws; the rest are counted. */
const SHOWN = 60;

export function ImpactView({ ctx, object }: { ctx: Context; object?: string }) {
  const first = ctx.ix.view.objects.find((o) => (ctx.relationsOut.get(o.id)?.length ?? 0) > 0)?.id ?? ctx.ix.view.objects[0]?.id;
  const id = object && ctx.ix.objects.has(object) ? object : first;
  const [direction, setDirection] = useState<Direction>("both");
  const [depth, setDepth] = useState(2);
  const [impact, setImpact] = useState<Impact | null>(null);
  const [error, setError] = useState<string | null>(null);
  const seq = ctx.links?.seq ?? -1;

  useEffect(() => {
    if (!id) return;
    setImpact(null);
    ctx.client
      .impact(ctx.design, id, direction, depth)
      .then((i) => {
        setImpact(i);
        setError(null);
      })
      .catch((e: unknown) => setError(String(e)));
  }, [id, direction, depth, seq, ctx.client, ctx.design]);

  const drawing = useMemo(() => {
    if (!impact) return null;
    const steps = impact.nodes.map((n) => n.step);
    const low = Math.min(0, ...steps);
    const high = Math.max(0, ...steps);
    const columns = new Map<number, string[]>();
    for (const n of impact.nodes) columns.set(n.step, [...(columns.get(n.step) ?? []), n.object]);
    const name = (o: string) => ctx.ix.objects.get(o)?.name ?? o;
    const kind = (o: string) => ctx.ix.objects.get(o)?.kind ?? "";
    const place = new Map<string, { x: number; y: number }>();
    const more: { step: number; x: number; y: number; count: number }[] = [];
    let tallest = 1;
    for (const [step, objects] of columns) {
      objects.sort((a, b) => kind(a).localeCompare(kind(b)) || name(a).localeCompare(name(b)));
      const x = (step - low) * COLUMN + 16;
      objects.slice(0, SHOWN).forEach((o, i) => place.set(o, { x, y: TOP + i * (NODE_H + GAP) }));
      if (objects.length > SHOWN) more.push({ step, x, y: TOP + SHOWN * (NODE_H + GAP), count: objects.length - SHOWN });
      tallest = Math.max(tallest, Math.min(objects.length, SHOWN) + (objects.length > SHOWN ? 1 : 0));
    }
    // the names outside the design, where the walk ends: a column of their own after the last step out
    const outsideX = (high - low + 1) * COLUMN + 16;
    const outside = impact.outside.slice(0, SHOWN).map((x, i) => ({ ...x, x: outsideX, y: TOP + i * (NODE_H + GAP) }));
    if (impact.outside.length > SHOWN) {
      more.push({ step: high + 1, x: outsideX, y: TOP + SHOWN * (NODE_H + GAP), count: impact.outside.length - SHOWN });
    }
    tallest = Math.max(tallest, Math.min(impact.outside.length, SHOWN) + (impact.outside.length > SHOWN ? 1 : 0));
    const width = (high - low + 1 + (impact.outside.length > 0 ? 1 : 0)) * COLUMN + 16;
    const height = TOP + tallest * (NODE_H + GAP) + 16;
    return { low, high, place, more, outside, outsideX, width, height, name, kind };
  }, [impact, ctx.ix]);

  if (!id) return <section className="perspective">This design has no object yet.</section>;
  const o = ctx.ix.objects.get(id);

  return (
    <section className="perspective impact">
      <div className="toolbar">
        <h1 data-testid="impact-root">{o?.name}</h1>
        <span className="badge">{o?.kind}</span>
        <button type="button" className="link-button" onClick={() => ctx.navigate("table", id)}>
          open it
        </button>
        <fieldset className="choice" aria-label="Direction">
          {(
            [
              ["in", "what reaches it"],
              ["both", "both"],
              ["out", "what it reaches"],
            ] as const
          ).map(([d, label]) => (
            <label key={d}>
              <input type="radio" name="direction" value={d} checked={direction === d} onChange={() => setDirection(d)} /> {label}
            </label>
          ))}
        </fieldset>
        <label>
          Depth{" "}
          <select value={depth} onChange={(e) => setDepth(Number(e.target.value))} aria-label="Depth">
            {[1, 2, 3, 4, 5, 6].map((d) => (
              <option key={d} value={d}>
                {d}
              </option>
            ))}
          </select>
        </label>
        {impact ? (
          <span className="muted" data-testid="impact-count">
            {impact.nodes.length - 1} objects, {impact.edges.length} links{impact.truncated ? " (stopped at the most a chart draws)" : ""}
          </span>
        ) : null}
      </div>
      {error ? <p className="error">{error}</p> : null}
      {ctx.links === null ? <p className="muted">Working out what calls, reads and writes what…</p> : null}
      {impact && drawing ? (
        <div className="impact-scroll">
          <svg
            className="impact-chart"
            width={drawing.width}
            height={drawing.height}
            role="img"
            aria-label={`What ${o?.name ?? "the object"} reaches and what reaches it`}
          >
            <defs>
              <marker id="impact-arrow" viewBox="0 0 10 10" refX="10" refY="5" markerWidth="7" markerHeight="7" orient="auto-start-reverse">
                <path d="M 0 0 L 10 5 L 0 10 z" className="impact-arrowhead" />
              </marker>
            </defs>
            {Array.from({ length: drawing.high - drawing.low + 1 }, (_, i) => drawing.low + i).map((step) => (
              <text key={step} x={(step - drawing.low) * COLUMN + 16} y={20} className="impact-step">
                {step === 0 ? "this object" : step < 0 ? `${-step} ${-step === 1 ? "step" : "steps"} in` : `${step} ${step === 1 ? "step" : "steps"} out`}
              </text>
            ))}
            {impact.edges.map((e) => {
              const a = drawing.place.get(e.from);
              const b = drawing.place.get(e.to);
              if (!a || !b) return null;
              const forward = a.x < b.x;
              const x1 = forward ? a.x + NODE_W : a.x;
              const x2 = forward ? b.x : b.x + NODE_W;
              const y1 = a.y + NODE_H / 2;
              const y2 = b.y + NODE_H / 2;
              const bend = forward ? 60 : -60;
              const label = e.by_pattern ? `${e.verb} (pattern)` : e.verb;
              // the verb near the line's start, where lines meeting one node are still apart
              const [lx, ly] = along(x1, y1, x2, y2, bend, 0.22);
              return (
                <g
                  key={`${e.link}:${e.to}`}
                  className={e.by_pattern ? "impact-edge by-pattern" : "impact-edge"}
                  data-impact-edge={`${drawing.name(e.from)}->${drawing.name(e.to)}`}
                  data-verb={e.verb}
                >
                  <path d={`M ${x1} ${y1} C ${x1 + bend} ${y1}, ${x2 - bend} ${y2}, ${x2} ${y2}`} markerEnd="url(#impact-arrow)" />
                  <text x={lx} y={ly - 4} className="impact-verb">
                    {label}
                  </text>
                </g>
              );
            })}
            {impact.nodes.map((n) => {
              const p = drawing.place.get(n.object);
              if (!p) return null;
              const name = drawing.name(n.object);
              return (
                <g
                  key={n.object}
                  className={n.step === 0 ? "impact-node root" : "impact-node"}
                  transform={`translate(${p.x}, ${p.y})`}
                  data-impact-node={name}
                  data-step={n.step}
                  role="button"
                  tabIndex={0}
                  aria-label={`${drawing.kind(n.object)} ${name}`}
                  onClick={() => ctx.navigate("impact", n.object)}
                  onKeyDown={(ev) => {
                    if (ev.key === "Enter") ctx.navigate("impact", n.object);
                  }}
                  onPointerEnter={() => ctx.point(n.object)}
                >
                  <rect width={NODE_W} height={NODE_H} rx={6} />
                  <text x={8} y={19} className="impact-name">
                    {fitted(name, drawing.kind(n.object))}
                  </text>
                  <text x={NODE_W - 8} y={19} className="impact-kind" textAnchor="end">
                    {drawing.kind(n.object)}
                  </text>
                  <title>{`${drawing.kind(n.object)} ${name}`}</title>
                </g>
              );
            })}
            {drawing.outside.length > 0 ? (
              <text x={drawing.outsideX} y={20} className="impact-step">
                not in the design
              </text>
            ) : null}
            {drawing.outside.map((x) => {
              const a = drawing.place.get(x.from);
              if (!a) return null;
              const x1 = a.x + NODE_W;
              const y1 = a.y + NODE_H / 2;
              const y2 = x.y + NODE_H / 2;
              const [lx, ly] = along(x1, y1, x.x, y2, 60, 0.22);
              const named = `${x.namespace ? `${x.namespace}.` : ""}${x.name}`;
              return (
                <g key={`${x.link}:${named}`}>
                  <g className="impact-edge to-outside" data-impact-edge={`${drawing.name(x.from)}->${named}`} data-verb={x.verb}>
                    <path d={`M ${x1} ${y1} C ${x1 + 60} ${y1}, ${x.x - 60} ${y2}, ${x.x} ${y2}`} markerEnd="url(#impact-arrow)" />
                    <text x={lx} y={ly - 4} className="impact-verb">
                      {x.verb}
                    </text>
                  </g>
                  <g className="impact-outside" transform={`translate(${x.x}, ${x.y})`} data-impact-outside={named} aria-label={`${named}, not in the design`}>
                    <rect width={NODE_W} height={NODE_H} rx={6} />
                    <text x={8} y={19} className="impact-name">
                      {fitted(named, "not in the design")}
                    </text>
                    <text x={NODE_W - 8} y={19} className="impact-kind" textAnchor="end">
                      not in the design
                    </text>
                    <title>{`${named}: not in the design, named as the server holds it`}</title>
                  </g>
                </g>
              );
            })}
            {drawing.more.map((m) => (
              <text key={m.step} x={m.x + 8} y={m.y + 19} className="impact-more">
                and {m.count} more
              </text>
            ))}
          </svg>
        </div>
      ) : null}
      {impact && impact.nodes.length === 1 ? (
        <p className="muted impact-none">
          {direction === "in" ? "Nothing in the design reaches it." : direction === "out" ? "It reaches nothing in the design." : "Nothing reaches it, and it reaches nothing."}
        </p>
      ) : null}
    </section>
  );
}
