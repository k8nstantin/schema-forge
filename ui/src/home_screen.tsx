// Schemas (Home), the first cut's screen 01, exactly (docs/prototypes/ui_first_cut_screens_v2.html, #s-home): the top
// bar with Schemas and their count, Filter schemas…, Connections and + New schema; every schema a card clicked to open,
// with its engine's version, its counts by kind, when it was made, and SQL, Map, Delete. Every schema and number is
// the store's, through axon. The design's telemetry parts (a schema's size, its storage bar, a source's TLS) show only
// under its telemetry lens, which needs the engine's reader: they are not drawn. No engine is named here.
import { useEffect, useState } from "react";
import { Design, Engine, get } from "./api";
import { Topbar } from "./topbar";

const n = (v: number) => v.toLocaleString("en-US");

/** A kind's colour: its place in its engine's own list of kinds. */
export function colourOf(engines: Engine[], engine: string, kind: string): string {
  const i = engines.find((e) => e.id === engine)?.kinds.findIndex((k) => k.id === kind) ?? -1;
  return i < 0 ? "var(--muted)" : `var(--k${i % 6})`;
}

/** The word after a count, as the design writes it ("8 tables", "1 event"): the store's kind name in lower case, with
 *  an s when the count is not exactly one. */
export function counted(count: number, name: string): string {
  const word = name.toLowerCase();
  return count === 1 ? word : `${word}s`;
}

function made(iso: string): string {
  const d = new Date(iso);
  return isNaN(d.getTime()) ? iso : `Made ${d.toLocaleDateString("en-US", { month: "short", day: "numeric", year: "numeric" })}`;
}

export function HomeScreen() {
  const [designs, setDesigns] = useState<Design[] | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [filter, setFilter] = useState("");

  useEffect(() => {
    let live = true;
    get<Design[]>("/api/designs")
      .then((d) => live && setDesigns(d))
      .catch((err: Error) => live && setError(err.message));
    return () => {
      live = false;
    };
  }, []);

  const f = filter.trim().toLowerCase();
  const shown = (designs ?? []).filter((d) => !f || d.name.toLowerCase().includes(f));

  return (
    <div className="frame">
      <Topbar crumbs={[{ label: <>Schemas <span className="badge" title="Schemas in your store">{designs ? designs.length : "…"}</span></> }]}>
        <div className="input" style={{ minWidth: 210 }}>
          <span aria-hidden="true">🔎</span>
          <input type="text" placeholder="Filter schemas..." value={filter} onChange={(e) => setFilter(e.target.value)} aria-label="Filter schemas" />
        </div>
        <a className="btn" href="#/connections">🔌 Connections</a>
        <a className="btn primary" href="#/new">+ New schema</a>
      </Topbar>
      <div className="body">
        {error && <div className="banner crit">The store did not answer: {error}</div>}
        {designs === null && !error && <span className="muted">Reading your schemas…</span>}
        {designs?.length === 0 && (
          <div className="banner">No schema yet. Start one with <a className="btn primary sm" href="#/new">+ New schema</a></div>
        )}
        {designs && designs.length > 0 && shown.length === 0 && <span className="muted">No schema's name holds “{filter}”.</span>}
        <div className="cards">
          {shown.map((d) => (
            <div key={d.id} className="card clickable" role="link" tabIndex={0}
                 onClick={() => (window.location.hash = `#/schema/${d.id}`)}
                 onKeyDown={(e) => e.key === "Enter" && e.target === e.currentTarget && (window.location.hash = `#/schema/${d.id}`)}>
              <div className="meta">
                <span className="chip engine"><span className="dot" />{d.version.name}</span>
                {d.first_turn === "import" ? <span className="chip">imported</span> : d.first_turn ? <span className="chip">Built here</span> : <span className="chip">empty</span>}
              </div>
              <h3><span>{d.name}</span></h3>
              <div className="counts">
                {d.kinds.map((k) => (
                  <span key={k.kind}><b>{n(k.count)}</b> {counted(k.count, k.name)}</span>
                ))}
                <span><b>{n(d.namespaces)}</b> {d.namespaces === 1 ? "database" : "databases"}</span>
              </div>
              <div className="foot" onClick={(e) => e.stopPropagation()}>
                <span>{made(d.created_at)}</span>
                <span style={{ display: "flex", gap: 6 }}>
                  <a className="btn sm" href={`#/schema/${d.id}/sql`}>SQL</a>
                  <a className="btn sm" href={`#/schema/${d.id}/map`}>Map</a>
                  <a className="btn sm" href={`#/schema/${d.id}/delete`}>Delete</a>
                </span>
              </div>
            </div>
          ))}
        </div>
      </div>
    </div>
  );
}
