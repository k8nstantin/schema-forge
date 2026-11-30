// The canvas (task SF-158, steps 7 and 10; docs/canvas_perspectives.xml): the designs, then one design in its
// perspectives. The address #/<design>/<perspective>/<object or family> survives a reload. The top bar holds the
// design's name and engine, the perspectives on keys 1 to 5, and what is pointed at as its reference, which C copies.
// The Activity bar lists every turn as it lands: on each ring the canvas asks for the changes after the number it holds
// and applies them, and a gap reads the design again; the design's links are asked for again after each turn.
import { useCallback, useEffect, useMemo, useRef, useState } from "react";

import { CategoriesView } from "./categories_view.tsx";
import { context } from "./canvas_context.ts";
import { applyChanges, index } from "./design_state.ts";
import { ImpactView } from "./impact_view.tsx";
import { MapView } from "./map_view.tsx";
import { type Client, type DesignSummary, type DesignView, type Links, type Shape, takeToken } from "./server_client.ts";
import { Client as ServerClient } from "./server_client.ts";
import { TableView } from "./table_view.tsx";
import { TablesView } from "./tables_view.tsx";

const PERSPECTIVES = [
  { id: "tables", name: "Objects", key: "1" },
  { id: "categories", name: "Categories", key: "2" },
  { id: "table", name: "Object", key: "3" },
  { id: "map", name: "Map", key: "4" },
  { id: "impact", name: "Impact", key: "5" },
] as const;

interface Route {
  design?: string;
  perspective: string;
  item?: string;
}

function route(): Route {
  const [design, perspective, ...rest] = window.location.hash.replace(/^#\/?/, "").split("/");
  const item = rest.join("/");
  return {
    ...(design ? { design: decodeURIComponent(design) } : {}),
    perspective: perspective || "tables",
    ...(item ? { item: decodeURIComponent(item) } : {}),
  };
}

function go(r: Route) {
  window.location.hash = `#/${r.design ? encodeURIComponent(r.design) : ""}${r.design ? `/${r.perspective}` : ""}${r.item ? `/${encodeURIComponent(r.item)}` : ""}`;
}

export function CanvasApp() {
  const [token] = useState(takeToken);
  const client = useMemo(() => (token ? new ServerClient(token) : null), [token]);
  const [where, setWhere] = useState(route);
  useEffect(() => {
    const changed = () => setWhere(route());
    window.addEventListener("hashchange", changed);
    return () => window.removeEventListener("hashchange", changed);
  }, []);
  if (!client) {
    return (
      <main className="empty">
        <h1>SchemaForge</h1>
        <p>Open the address schema-forge serve printed: it carries this launch's token.</p>
      </main>
    );
  }
  return where.design ? <Workspace client={client} where={where as Route & { design: string }} /> : <Designs client={client} />;
}

function Designs({ client }: { client: Client }) {
  const [designs, setDesigns] = useState<DesignSummary[] | null>(null);
  const [error, setError] = useState<string | null>(null);
  useEffect(() => {
    client.designs().then(setDesigns).catch((e: unknown) => setError(String(e)));
  }, [client]);
  return (
    <main className="designs">
      <header className="topbar">
        <strong>SchemaForge</strong>
      </header>
      <h1>Designs</h1>
      {error ? <p className="error">{error}</p> : null}
      {designs === null ? <p className="muted">…</p> : null}
      <ul>
        {(designs ?? []).map((d) => (
          <li key={d.id}>
            <button type="button" className="link-button" data-design={d.name} onClick={() => go({ design: d.id, perspective: "tables" })}>
              {d.name}
            </button>{" "}
            <span className="muted">
              {d.engine} {d.version} · {d.flavor} · turn {d.seq}
            </span>
          </li>
        ))}
      </ul>
    </main>
  );
}

interface Landed {
  seq: number;
  inserted: number;
  updated: number;
  deleted: number;
}

function Workspace({ client, where }: { client: Client; where: Route & { design: string } }) {
  const [view, setView] = useState<DesignView | null>(null);
  const [shape, setShape] = useState<Shape | null>(null);
  const [links, setLinks] = useState<Links | null>(null);
  const [linksError, setLinksError] = useState<string | null>(null);
  const [activity, setActivity] = useState<Landed[]>([]);
  const [pointed, setPointed] = useState("");
  const [copied, setCopied] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const held = useRef<DesignView | null>(null);
  const queue = useRef<Promise<void>>(Promise.resolve());
  const design = where.design;

  // the links are worked out by the server the first time they are asked for: the design opens without waiting for them
  const loadLinks = useCallback(() => {
    client
      .links(design)
      .then((l) => {
        setLinks(l);
        setLinksError(null);
      })
      .catch((e: unknown) => setLinksError(String(e)));
  }, [client, design]);

  const load = useCallback(async () => {
    const [v, s] = await Promise.all([client.design(design), client.shape(design)]);
    held.current = v;
    setView(v);
    setShape(s);
    loadLinks();
  }, [client, design, loadLinks]);

  // each ring, in turn: the changes after the number held, applied; a gap reads the design again
  const follow = useCallback(async () => {
    const current = held.current;
    if (!current) return;
    const answer = await client.changes(design, current.summary.seq);
    if (answer.answer === "gap") {
      await load();
      return;
    }
    if (answer.changes.length === 0 && answer.seq === current.summary.seq) return;
    const next = { ...applyChanges(current, answer.changes), summary: { ...current.summary, seq: answer.seq } };
    held.current = next;
    setView(next);
    setShape(await client.shape(design));
    loadLinks();
    const byTurn = new Map<number, Landed>();
    for (const c of answer.changes) {
      const landed = byTurn.get(c.turn_seq) ?? { seq: c.turn_seq, inserted: 0, updated: 0, deleted: 0 };
      landed[c.action === "insert" ? "inserted" : c.action === "update" ? "updated" : "deleted"] += 1;
      byTurn.set(c.turn_seq, landed);
    }
    setActivity((a) => [...[...byTurn.values()].reverse(), ...a].slice(0, 200));
  }, [client, design, load, loadLinks]);

  useEffect(() => {
    setView(null);
    setShape(null);
    setLinks(null);
    setActivity([]);
    load().catch((e: unknown) => setError(String(e)));
    return client.bell(
      (ring) => {
        if (ring.design !== design) return;
        queue.current = queue.current.then(follow).catch((e: unknown) => setError(String(e)));
      },
      // when the bell connects, or comes back, catch up on whatever landed meanwhile
      () => {
        queue.current = queue.current.then(follow).catch((e: unknown) => setError(String(e)));
      },
    );
  }, [client, design, load, follow]);

  const navigate = useCallback((perspective: string, item?: string) => go({ design, perspective, ...(item ? { item } : {}) }), [design]);

  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      const target = e.target as HTMLElement | null;
      if (target && (target.tagName === "INPUT" || target.tagName === "TEXTAREA" || target.tagName === "SELECT")) return;
      if (e.metaKey || e.ctrlKey || e.altKey) return;
      const p = PERSPECTIVES.find((x) => x.key === e.key);
      if (p) navigate(p.id);
      if ((e.key === "c" || e.key === "C") && pointed) {
        void navigator.clipboard?.writeText(pointed).then(() => {
          setCopied(true);
          window.setTimeout(() => setCopied(false), 1200);
        });
      }
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [navigate, pointed]);

  const ctx = useMemo(
    () => (view && shape ? context(design, index(view), shape, links, client, setPointed, navigate) : null),
    [view, shape, links, design, client, navigate],
  );

  if (error && !ctx) return <main className="empty"><p className="error">{error}</p></main>;
  if (!view || !ctx) return <main className="empty"><p className="muted">Opening the design…</p></main>;

  return (
    <div className="workspace">
      <header className="topbar">
        <button type="button" className="link-button" onClick={() => go({ perspective: "tables" })}>
          SchemaForge
        </button>
        <strong data-testid="design-name">{view.summary.name}</strong>
        <span className="muted">
          {view.summary.engine} {view.summary.version} · {view.summary.flavor}
        </span>
        <nav aria-label="Perspectives">
          {PERSPECTIVES.map((p) => (
            <button
              type="button"
              key={p.id}
              className={where.perspective === p.id ? "tab active" : "tab"}
              aria-current={where.perspective === p.id ? "page" : undefined}
              onClick={() => navigate(p.id)}
            >
              <kbd>{p.key}</kbd> {p.name}
            </button>
          ))}
        </nav>
        <code className="pointed" data-testid="pointed" title="C copies it">
          {pointed || "point at a table or a column"}
          {copied ? " · copied" : ""}
        </code>
        <span className="muted" data-testid="turn">turn {view.summary.seq}</span>
      </header>
      <div className="body">
        <main>
          {error ? <p className="error">{error}</p> : null}
          {linksError ? <p className="error">The relations could not be worked out: {linksError}</p> : null}
          {where.perspective === "impact" ? (
            <ImpactView ctx={ctx} {...(where.item ? { object: where.item } : {})} />
          ) : where.perspective === "categories" ? (
            <CategoriesView ctx={ctx} />
          ) : where.perspective === "table" ? (
            <TableView ctx={ctx} {...(where.item ? { table: where.item } : {})} />
          ) : where.perspective === "map" ? (
            <MapView ctx={ctx} {...(where.item ? { family: where.item } : {})} />
          ) : (
            <TablesView ctx={ctx} />
          )}
        </main>
        <aside className="activity" aria-label="Activity">
          <h2>Activity</h2>
          {activity.length === 0 ? <p className="muted">Turns appear here as they land.</p> : null}
          <ul>
            {activity.map((a) => (
              <li key={a.seq} data-turn={a.seq}>
                <strong>turn {a.seq}</strong>
                <span className="muted">
                  {a.inserted ? ` +${a.inserted}` : ""}
                  {a.updated ? ` ~${a.updated}` : ""}
                  {a.deleted ? ` −${a.deleted}` : ""}
                </span>
              </li>
            ))}
          </ul>
        </aside>
      </div>
    </div>
  );
}
