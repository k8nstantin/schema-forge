// Home, screen 1 of the design "SchemaForge, redrawn": your schemas with their make-up, the way back to your walk, and
// the three ways to start, one primary (+ New schema; Extract from a source; open a schema with a click). Every number
// is the store's, through axon; a layer whose source is not built yet (findings, sources, running) is drawn as absent
// and says when it comes (specs/tasks/SF-208-ui-phases.xml, rule no-fake-data). No engine is named here: a kind's
// colour is its place in its engine's own list.
import { useEffect, useState } from "react";
import { Design, Engine, get } from "./api";

type Walk = { at: string; steps: string[] };

/** The viewer's own trail, kept by the screens that walk, in this browser alone; none until one is built. */
function readWalk(): Walk | null {
  try {
    const raw = window.localStorage.getItem("sf.walk");
    if (!raw) return null;
    const w = JSON.parse(raw) as Walk;
    return Array.isArray(w.steps) && w.steps.length ? w : null;
  } catch {
    return null;
  }
}

const n = (v: number) => v.toLocaleString("en-US");

function colourOf(engines: Engine[], engine: string, kind: string): string {
  const i = engines.find((e) => e.id === engine)?.kinds.findIndex((k) => k.id === kind) ?? -1;
  return i < 0 ? "var(--muted)" : `var(--k${i % 6})`;
}

function MakeUp({ d, engines, height }: { d: Design; engines: Engine[]; height: number }) {
  return (
    <div className="track" style={{ height, borderRadius: height / 2 }} role="img"
         aria-label={d.kinds.map((k) => `${k.count} ${k.name}`).join(", ")}>
      {d.kinds.map((k) => (
        <i key={k.kind} style={{ width: `${(k.count / Math.max(d.objects, 1)) * 100}%`, background: colourOf(engines, d.engine.id, k.kind) }} />
      ))}
    </div>
  );
}

function open(d: Design) {
  window.location.hash = `#/schema/${d.id}`;
}

function MainCard({ d, engines }: { d: Design; engines: Engine[] }) {
  return (
    <button type="button" className="card col pick" style={{ gap: 12, borderColor: "var(--act)" }} onClick={() => open(d)}>
      <div className="row" style={{ justifyContent: "space-between" }}>
        <div className="row" style={{ gap: 8 }}>
          <h3 className="mono" style={{ fontSize: 17 }}>{d.name}</h3>
          <span className="kindtag">{d.engine.name} {d.version.name} · {n(d.namespaces)} {d.namespaces === 1 ? "database" : "databases"}</span>
        </div>
        <span className="flag f-off">findings come with insight</span>
      </div>
      <div className="col" style={{ gap: 6 }}>
        <MakeUp d={d} engines={engines} height={14} />
        <div className="legend">
          {d.kinds.map((k) => (
            <span key={k.kind}><span className="sw" style={{ background: colourOf(engines, d.engine.id, k.kind) }} />{k.name} <b className="mono" style={{ color: "var(--ink)" }}>{n(k.count)}</b></span>
          ))}
        </div>
      </div>
      <div className="row small" style={{ gap: 18 }}>
        <span><b className="mono">{n(d.objects)}</b> <span className="muted">objects</span></span>
        <span><b className="mono">{n(d.foreign_keys)}</b> <span className="muted">declared foreign keys</span></span>
        <span className="muted">imported {d.created_at.slice(0, 10)} · definitions only</span>
        <span className="fact" style={{ marginLeft: "auto" }}>fact</span>
      </div>
    </button>
  );
}

function SmallCard({ d, engines }: { d: Design; engines: Engine[] }) {
  return (
    <button type="button" className="card col pick" style={{ gap: 10 }} onClick={() => open(d)}>
      <div className="row" style={{ justifyContent: "space-between" }}>
        <h3 className="mono">{d.name}</h3>
        <span className="kindtag">{d.engine.name} {d.version.name}</span>
      </div>
      <MakeUp d={d} engines={engines} height={10} />
      <span className="xs muted">{d.kinds.map((k) => `${n(k.count)} ${k.name}`).join(" · ")}</span>
    </button>
  );
}

function ContinueWalk() {
  const walk = readWalk();
  return (
    <div className="card col" style={{ gap: 10 }}>
      <div className="row" style={{ justifyContent: "space-between" }}>
        <h3>Continue your walk</h3>
        {walk && <span className="xs muted">{walk.at}</span>}
      </div>
      {walk ? (
        <div className="row xs" style={{ gap: 6 }}>
          {walk.steps.map((s, i) => (
            <span key={i} className="row" style={{ gap: 6 }}>
              {i > 0 && <span className="muted">→</span>}
              <span className="mono step">{s}</span>
            </span>
          ))}
        </div>
      ) : (
        <span className="small muted">No walk yet. Open a schema and follow it, table to table: your trail is kept here, in this browser, to pick up where you left off.</span>
      )}
    </div>
  );
}

export function HomeScreen() {
  const [engines, setEngines] = useState<Engine[]>([]);
  const [designs, setDesigns] = useState<Design[] | null>(null);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    let live = true;
    Promise.all([get<Engine[]>("/api/engines"), get<Design[]>("/api/designs")])
      .then(([e, d]) => {
        if (live) {
          setEngines(e);
          setDesigns(d);
        }
      })
      .catch((err: Error) => live && setError(err.message));
    return () => {
      live = false;
    };
  }, []);

  // the largest schema leads, as the design draws one schema large and the rest beside it
  const ordered = designs ? [...designs].sort((a, b) => b.objects - a.objects || a.name.localeCompare(b.name)) : [];
  const [first, ...rest] = ordered;

  return (
    <div className="col" style={{ gap: 16 }}>
      <div className="row" style={{ justifyContent: "space-between", alignItems: "center" }}>
        <h2 style={{ fontSize: 30 }}>Your schemas</h2>
        <div className="row">
          <a className="btn" href="#/new">+ New schema</a>
          <a className="btn q" href="#/extract">Extract from a source</a>
        </div>
      </div>
      {error && <div className="err">The store did not answer: {error}</div>}
      {designs === null && !error && <span className="small muted">Reading your schemas from the store…</span>}
      {designs !== null && first === undefined && (
        <div className="empty">
          <h3>No schema yet</h3>
          <p className="small muted">Start one from scratch with + New schema, or extract one from a live server with Extract from a source.</p>
        </div>
      )}
      {first && (
        <div style={{ display: "grid", gridTemplateColumns: "minmax(0,1.5fr) minmax(0,1fr)", gap: 14, alignItems: "start" }}>
          <MainCard d={first} engines={engines} />
          <div className="col" style={{ gap: 14 }}>
            <ContinueWalk />
            {rest.map((d) => <SmallCard key={d.id} d={d} engines={engines} />)}
          </div>
        </div>
      )}
      <div className="g2">
        <div className="col">
          <h3>Sources</h3>
          <div className="empty slim"><span className="small muted">Your live servers, each with its tests, come with the engine's reader.</span></div>
        </div>
        <div className="col">
          <h3>Running</h3>
          <div className="empty slim"><span className="small muted">Extracts at work, each with its gears turning, come with the engine's reader.</span></div>
        </div>
      </div>
    </div>
  );
}
