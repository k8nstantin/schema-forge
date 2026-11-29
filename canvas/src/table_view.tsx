// Table: everything about one table (docs/canvas_perspectives.xml). A picker by namespace; the table's link diagram,
// what refers to it on the left and what it refers to on the right, each line landing on the column it joins by; every
// column with its type, null or not null, and comment; its SQL; its copies; its notes. Dragging a table in the drawing
// pins it there; a note is pinned to the table and can be removed.
import { useEffect, useMemo, useState } from "react";

import type { Context } from "./canvas_context.ts";
import type { LinkRow } from "./server_client.ts";
import { type Card, cardHeight, linkLayout } from "./diagram_layout.ts";
import { type DiagramLine, LinkDiagram } from "./link_diagram.tsx";
import { tableCard } from "./table_cards.ts";

export function TableView({ ctx, table }: { ctx: Context; table?: string }) {
  const first = ctx.shape.families[0]?.objects[0];
  const id = table && ctx.ix.objects.has(table) ? table : first;
  const [namespace, setNamespace] = useState(() => ctx.ix.objects.get(id ?? "")?.namespace ?? "");
  const [sql, setSql] = useState<string | null>(null);
  const [note, setNote] = useState("");
  const [error, setError] = useState<string | null>(null);
  const seq = ctx.ix.view.summary.seq;

  useEffect(() => {
    if (!id) return;
    setNamespace(ctx.ix.objects.get(id)?.namespace ?? "");
    setSql(null);
    ctx.client
      .sql(ctx.design, id)
      .then(setSql)
      .catch(() => setSql(""));
  }, [id, seq, ctx.client, ctx.design, ctx.ix]);

  const drawing = useMemo(() => {
    if (!id) return null;
    const into = ctx.linksTo.get(id) ?? [];
    const out = ctx.linksFrom.get(id) ?? [];
    const joins = new Set<string>();
    for (const l of out) for (const c of l.columns) joins.add(c);
    const lines: DiagramLine[] = [];
    const leftJoins = new Map<string, Set<string>>();
    for (const l of into) {
      const cols = leftJoins.get(l.from) ?? new Set<string>();
      for (const c of l.columns) cols.add(c);
      leftJoins.set(l.from, cols);
      const line: DiagramLine = { from: l.from, to: id, label: l.source === "declared" ? "" : l.source };
      if (l.columns[0]) line.fromRow = l.columns[0];
      lines.push(line);
    }
    for (const l of out) {
      const line: DiagramLine = { from: id, to: l.to, label: l.source === "declared" ? "" : l.source };
      if (l.columns[0]) line.fromRow = l.columns[0];
      lines.push(line);
    }
    const pins = new Map<string, { x: number; y: number }>();
    for (const p of ctx.ix.view.layout_pins) {
      if (p.drawing === "table" && p.centre === id) pins.set(p.object, { x: p.x, y: p.y });
    }
    const card = (o: string, opts: Parameters<typeof tableCard>[2] = {}) =>
      tableCard(ctx, o, { ...opts, pinned: pins.has(o) });
    const cards = new Map<string, ReturnType<typeof tableCard>>();
    cards.set(id, card(id, { middle: true, joins }));
    for (const l of into) if (!cards.has(l.from)) cards.set(l.from, card(l.from, { joins: leftJoins.get(l.from) ?? new Set() }));
    for (const l of out) if (!cards.has(l.to)) cards.set(l.to, card(l.to));
    const asCard = (o: string): Card => ({ id: o, name: ctx.ix.objects.get(o)?.name ?? o, rows: ctx.ix.columnsOf.get(o)?.length ?? 0 });
    const boxes = linkLayout(
      [...new Set(into.map((l) => l.from))].map(asCard),
      [asCard(id)],
      [...new Set(out.map((l) => l.to))].map(asCard),
      pins,
    );
    return { cards: [...cards.values()], boxes, lines };
  }, [id, ctx]);

  if (!id || !drawing) return <section className="perspective">This design has no table yet.</section>;
  const o = ctx.ix.objects.get(id);
  // an object with no columns to draw (a routine, a trigger, an event, an account): its definition and what it is tied to
  const drawn = ctx.familyOf.has(id) || ctx.shape.copies.some((c) => c.copies.includes(id));
  if (!drawn) return <ObjectView ctx={ctx} id={id} sql={sql} />;
  const tables = ctx.shape.families.filter((f) => f.namespace === namespace).flatMap((f) => f.objects);
  const notes = ctx.ix.notesOf.get(id) ?? [];
  const copies = ctx.copiesUnder.get(id) ?? [];
  const act = (p: Promise<number>) => p.then(() => setError(null)).catch((e: unknown) => setError(String(e)));

  return (
    <section className="perspective table">
      <div className="toolbar">
        <label>
          Namespace{" "}
          <select value={namespace} onChange={(e) => setNamespace(e.target.value)}>
            {[...ctx.ix.view.namespaces].sort((a, b) => a.position - b.position).map((n) => (
              <option key={n.id} value={n.id}>
                {n.name}
              </option>
            ))}
          </select>
        </label>
        <label>
          Table{" "}
          <select value={tables.includes(id) ? id : ""} onChange={(e) => ctx.navigate("table", e.target.value)}>
            {tables.includes(id) ? null : <option value="">choose a table</option>}
            {tables
              .map((t) => [t, ctx.ix.objects.get(t)?.name ?? t] as const)
              .sort((a, b) => a[1].localeCompare(b[1]))
              .map(([t, name]) => (
                <option key={t} value={t}>
                  {name}
                </option>
              ))}
          </select>
        </label>
        <h1 data-testid="table-name">{o?.name}</h1>
        <span className="muted">{ctx.familyOf.get(id)?.name}</span>
      </div>
      {error ? <p className="error">{error}</p> : null}
      <div className="table-drawing" style={{ minHeight: Math.min(560, cardHeight(40) + 40) }}>
        <LinkDiagram
          label={`The link diagram of ${o?.name ?? "the table"}`}
          cards={drawing.cards}
          boxes={drawing.boxes}
          lines={drawing.lines}
          onOpen={(t) => ctx.navigate("table", t)}
          onPoint={(t, c) => ctx.point(t, c)}
          onPin={(t, x, y) => act(ctx.client.change(ctx.design, { change: "pin", object: t, drawing: "table", family: null, centre: id, x, y }))}
        />
      </div>
      <div className="table-details">
        <div>
          <h2>Columns</h2>
          <table className="columns">
            <thead>
              <tr>
                <th>Column</th>
                <th>Type</th>
                <th>Null</th>
                <th>Comment</th>
              </tr>
            </thead>
            <tbody>
              {(ctx.ix.columnsOf.get(id) ?? []).map((c) => (
                <tr key={c.id} onPointerEnter={() => ctx.point(id, c.id)} data-column={c.name}>
                  <td>{c.name}</td>
                  <td>{c.type}</td>
                  <td>{c.nullable ? "null" : "not null"}</td>
                  <td>{c.comment ?? ""}</td>
                </tr>
              ))}
            </tbody>
          </table>
          <Relations ctx={ctx} id={id} />
          {copies.length ? (
            <>
              <h2>Copies</h2>
              <p className="muted" data-testid="copies">
                {copies.map((c) => ctx.ix.objects.get(c)?.name).join(", ")}
              </p>
            </>
          ) : null}
          <h2>Notes</h2>
          <ul className="notes">
            {notes.map((n) => (
              <li key={n.id} data-note={n.body}>
                {n.body} <span className="muted">· {n.author}</span>{" "}
                <button type="button" onClick={() => act(ctx.client.change(ctx.design, { change: "remove_note", note: n.id }))}>
                  Remove
                </button>
              </li>
            ))}
          </ul>
          <form
            onSubmit={(e) => {
              e.preventDefault();
              if (!note.trim()) return;
              act(ctx.client.change(ctx.design, { change: "note", object: id, namespace: null, body: note.trim() }));
              setNote("");
            }}
          >
            <input aria-label="A note on this table" placeholder="Pin a note to this table" value={note} onChange={(e) => setNote(e.target.value)} />
            <button type="submit">Pin note</button>
          </form>
        </div>
        <div>
          <h2>Definition</h2>
          <pre className="sql" data-testid="sql">
            {sql === null ? "…" : sql || "No SQL for this table."}
          </pre>
        </div>
      </div>
    </section>
  );
}

/** The order verbs are listed in, and how each reads when an object is reached by it. */
const VERBS: [string, string][] = [
  ["calls", "called by"],
  ["reads", "read by"],
  ["writes", "written by"],
  ["creates", "made by"],
  ["alters", "changed by"],
  ["drops", "dropped by"],
  ["on", "has on it"],
  ["references", "referenced by"],
  ["uses", "used by"],
];

/** A fact's evidence: the line of the body it was read on and the statement, or that the model states it. */
function Evidence({ link }: { link: LinkRow }) {
  if (link.source !== "body") return <span className="muted"> · from the model</span>;
  return (
    <code className="evidence" data-testid="evidence">
      line {link.line}: {link.statement}
    </code>
  );
}

/** An object's relations, both ways (task SF-158, step 10): what it calls, reads, writes, makes, changes, drops, is on,
 * references or uses, and what does any of that to it, grouped by verb, each with its evidence and a link to open; a
 * name that resolves to nothing, or one built while it runs (a pattern), shown as it is. */
function Relations({ ctx, id }: { ctx: Context; id: string }) {
  const on = ctx.ix.view.objects.filter((x) => x.parent === id);
  const out = ctx.relationsOut.get(id) ?? [];
  const into = ctx.relationsIn.get(id) ?? [];
  const open = (target: string) => (
    <button type="button" className="link-button" onClick={() => ctx.navigate("table", target)} onPointerEnter={() => ctx.point(target)}>
      {ctx.ix.objects.get(target)?.name ?? target}
    </button>
  );
  const named = (l: LinkRow) => {
    if (l.target && ctx.ix.objects.has(l.target)) return open(l.target);
    if (l.pattern) return <code title="a name built while it runs: every table whose name matches">{l.pattern} <span className="muted">(pattern)</span></code>;
    return (
      <span title="a name the design has no object of">
        {l.target_namespace && l.target_namespace !== ctx.ix.namespaces.get(ctx.ix.objects.get(id)?.namespace ?? "")?.name ? `${l.target_namespace}.` : ""}
        {l.target_name} <span className="muted">(not in the design)</span>
      </span>
    );
  };
  return (
    <div className="relations" data-testid="relations">
      <div className="relations-head">
        <h2>Relations</h2>
        <button type="button" onClick={() => ctx.navigate("impact", id)}>
          Impact chart
        </button>
      </div>
      {ctx.links === null ? <p className="muted">Working out what calls, reads and writes what…</p> : null}
      {on.length ? (
        <>
          <h3>On it</h3>
          <ul>
            {on.map((x) => (
              <li key={x.id}>
                {open(x.id)} <span className="muted">{x.kind}</span>
              </li>
            ))}
          </ul>
        </>
      ) : null}
      {ctx.links && out.length === 0 && into.length === 0 && on.length === 0 ? (
        <p className="muted">Nothing in the design calls, reads or writes it, and it names nothing.</p>
      ) : null}
      {out.length ? (
        <>
          <h3>What it does</h3>
          {VERBS.map(([verb]) => {
            const these = out.filter((l) => l.verb === verb);
            if (these.length === 0) return null;
            return (
              <div key={verb} className="verb-group">
                <h4>{verb}</h4>
                <ul>
                  {these.map((l) => (
                    <li key={l.id} data-link-verb={l.verb} data-link-target={l.target_name ?? l.pattern ?? ""}>
                      {named(l)}
                      <Evidence link={l} />
                    </li>
                  ))}
                </ul>
              </div>
            );
          })}
        </>
      ) : null}
      {into.length ? (
        <>
          <h3>What reaches it</h3>
          {VERBS.map(([verb, by]) => {
            const these = into.filter((r) => r.link.verb === verb);
            if (these.length === 0) return null;
            return (
              <div key={verb} className="verb-group">
                <h4>{by}</h4>
                <ul>
                  {these.map((r) => (
                    <li key={r.link.id} data-reached-by={ctx.ix.objects.get(r.link.object)?.name ?? ""} data-link-verb={r.link.verb}>
                      {open(r.link.object)}
                      {r.byPattern ? <span className="muted"> (by the pattern {r.link.pattern})</span> : null}
                      <Evidence link={r.link} />
                    </li>
                  ))}
                </ul>
              </div>
            );
          })}
        </>
      ) : null}
    </div>
  );
}

/** Any object that has no columns to draw: its kind, namespace and comment, what it is on, its ties, its definition. */
function ObjectView({ ctx, id, sql }: { ctx: Context; id: string; sql: string | null }) {
  const o = ctx.ix.objects.get(id);
  const parent = o?.parent ? ctx.ix.objects.get(o.parent) : undefined;
  return (
    <section className="perspective table object">
      <div className="toolbar">
        <h1 data-testid="table-name">{o?.name}</h1>
        <span className="badge" data-testid="object-kind">
          {o?.kind}
        </span>
        <span className="muted">{ctx.ix.namespaces.get(o?.namespace ?? "")?.name}</span>
        {parent ? (
          <span className="muted">
            on{" "}
            <button type="button" className="link-button" onClick={() => ctx.navigate("table", parent.id)}>
              {parent.name}
            </button>
          </span>
        ) : null}
      </div>
      <div className="table-details">
        <div>
          {o?.comment ? <p data-testid="object-comment">{o.comment}</p> : null}
          {o?.signature ? <p className="muted">{o.signature}</p> : null}
          <Relations ctx={ctx} id={id} />
        </div>
        <div>
          <h2>Definition</h2>
          <pre className="sql" data-testid="sql">
            {sql === null ? "…" : sql || "No definition for this object."}
          </pre>
        </div>
      </div>
    </section>
  );
}
