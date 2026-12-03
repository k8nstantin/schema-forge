// Home, as the owner chose it on 2026-12-03: the built app's welcome of 2026-11-21, "What do you want to work on?"
// (docs/screenshots/home_screen.jpg; its code at tag ui-2026-11-22), in the redrawn design's tokens. Two cards: New
// schema and Open a schema; the welcome's third, Rules, is out of this cut. Every schema and number is the store's,
// through axon; no engine is named here (specs/tasks/SF-208-ui-phases.xml, step 1).
import { useEffect, useState } from "react";
import { Design, Engine, get } from "./api";

const n = (v: number) => v.toLocaleString("en-US");

/** A kind's colour: its place in its engine's own list of kinds. */
export function colourOf(engines: Engine[], engine: string, kind: string): string {
  const i = engines.find((e) => e.id === engine)?.kinds.findIndex((k) => k.id === kind) ?? -1;
  return i < 0 ? "var(--muted)" : `var(--k${i % 6})`;
}

export function MakeUp({ d, engines, height }: { d: Design; engines: Engine[]; height: number }) {
  return (
    <div className="track" style={{ height, borderRadius: height / 2 }} role="img"
         aria-label={d.kinds.map((k) => `${k.name} ${k.count}`).join(", ")}>
      {d.kinds.map((k) => (
        <i key={k.kind} style={{ width: `${(k.count / Math.max(d.objects, 1)) * 100}%`, background: colourOf(engines, d.engine.id, k.kind) }} />
      ))}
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

  const engineNames = engines.map((e) => e.name).join(", ");

  return (
    <div className="welcome">
      <div className="col" style={{ gap: 8 }}>
        <h1 className="wh1">What do you want to work on?</h1>
        <p className="lead">Start a schema, or open one you have. Everything here is read from your store.</p>
      </div>
      <div className="wgrid">
        <a className="wcard" href="#/new">
          <span className="wicon on" aria-hidden="true">
            <svg width="24" height="24" viewBox="0 0 24 24" fill="none" stroke="#ffffff" strokeWidth="2" strokeLinecap="round"><path d="M12 5v14M5 12h14" /></svg>
          </span>
          <span className="col" style={{ gap: 6 }}>
            <span className="wtitle">New schema</span>
            <span className="soft">Start a schema from scratch, or extract one from a live server.</span>
          </span>
          <ol className="steps">
            <li><span className="num">1</span>Name it</li>
            <li><span className="num">2</span>Pick its engine{engineNames ? `: ${engineNames}` : ""}, and its version</li>
            <li><span className="num">3</span>Start it empty, or extract it from a live server</li>
          </ol>
          <span className="btn" style={{ marginTop: "auto", alignSelf: "flex-start" }}>Create a schema</span>
        </a>

        <div className="wcard">
          <span className="wicon" aria-hidden="true">
            <svg width="24" height="24" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round"><path d="M3 7h6l2 2h10v10H3z" /></svg>
          </span>
          <span className="col" style={{ gap: 6 }}>
            <span className="wtitle">Open a schema</span>
            <span className="soft">Pick up where you left off.</span>
          </span>
          <div className="col" style={{ gap: 8 }}>
            {error && <span className="err">The store did not answer: {error}</span>}
            {designs === null && !error && <span className="soft small">Reading your schemas…</span>}
            {designs?.length === 0 && <span className="soft small">No schema yet. Create one with New schema.</span>}
            {designs?.map((d) => (
              <a key={d.id} className="witem" href={`#/schema/${d.id}`}>
                <span className="row" style={{ justifyContent: "space-between", gap: 8 }}>
                  <span className="mono" style={{ fontWeight: 600, fontSize: 16 }}>{d.name}</span>
                  <span className="kindtag">{d.version.name}</span>
                </span>
                <MakeUp d={d} engines={engines} height={6} />
                <span className="soft xs">
                  {d.kinds.map((k) => `${k.name} ${n(k.count)}`).join(" · ")} · {n(d.namespaces)} {d.namespaces === 1 ? "database" : "databases"} · made {d.created_at.slice(0, 10)}
                </span>
                <span className="open">Open →</span>
              </a>
            ))}
          </div>
          {designs && designs.length > 0 && (
            <span className="soft small" style={{ marginTop: "auto" }}>
              {designs.length === 1 ? "The schema is" : `All ${designs.length} schemas are`} in your store.
            </span>
          )}
        </div>
      </div>
    </div>
  );
}
