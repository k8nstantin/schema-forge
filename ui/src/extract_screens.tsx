// From a database, the first cut's screens 06, 07 and 10 (docs/prototypes/ui_first_cut_screens_v2.html;
// specs/tasks/SF-208-ui-phases.xml, step 3): pick a saved connection; pick one of its databases; the server not
// reached, with a test's steps as the checklist. The extract itself, screens 08 and 09, is Sonar's
// (docs/reading_a_source.xml) and comes with it. Everything shown is axon's, and nothing here names an engine.
import { useEffect, useRef, useState } from "react";
import { Connection, Namespaces, Test, get, post, saidOf, statusOf } from "./api";
import { Topbar } from "./topbar";

/** Screen 06: the saved connections, each a card to use. */
export function SourceScreen() {
  const [rows, setRows] = useState<Connection[] | null>(null);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    let live = true;
    get<Connection[]>("/api/connections")
      .then((r) => live && setRows(r))
      .catch((e: Error) => live && setError(e.message));
    return () => {
      live = false;
    };
  }, []);

  // the design asks for one engine's connections by its name; with several engines, any connection
  const engines = [...new Set((rows ?? []).map((c) => c.engine.name))];
  return (
    <div className="frame">
      <Topbar crumbs={[{ label: "Schemas", href: "#/" }, { label: "New schema", href: "#/new" }, { label: "1. Source connection" }]}>
        <span className="chip accent">Step 1 of 3 · Connection</span>
      </Topbar>
      <div className="body" style={{ maxWidth: 740, margin: "16px auto", width: "100%" }}>
        <h2>{engines.length === 1 ? `Pick a ${engines[0]} connection` : "Pick a connection"}</h2>
        {error && <div className="banner crit">The store did not answer: {error}</div>}
        {rows === null && !error && <span className="muted">Reading your connections…</span>}
        {rows?.length === 0 && <div className="banner">No connection yet: add one to the server to read from.</div>}
        {rows?.map((c, i) => (
          <a
            key={c.id}
            className="card clickable"
            href={`#/source/${c.id}`}
            style={i === 0 ? { borderColor: "var(--accent)", background: "var(--accent-soft)" } : undefined}
          >
            <div style={{ display: "flex", alignItems: "center", justifyContent: "space-between" }}>
              <div>
                <h3 style={{ marginBottom: 4 }}>
                  {c.name}{" "}
                  <span className={c.security.startsWith("TLS verified") ? "badge ok" : c.security === "TLS off" ? "badge crit" : "badge warn"}>{c.security}</span>
                </h3>
                <div className="meta mono">
                  {c.user} @ {c.points_to} · {c.engine.name}{c.last_test?.source_version ? ` ${c.last_test.source_version}` : ""}
                </div>
              </div>
              <span className={i === 0 ? "btn primary" : "btn"}>Use connection →</span>
            </div>
          </a>
        ))}
        <div style={{ display: "flex", justifyContent: "space-between", alignItems: "center", paddingTop: 8 }}>
          <a className="btn" href="#/connections/new">+ New connection…</a>
          <a className="btn" href="#/new">← Back</a>
        </div>
      </div>
    </div>
  );
}

/** Screen 07: the connection's databases, one chosen and extracted; screen 10 when the server is not reached. */
export function ChooseScreen({ id }: { id: string }) {
  const [conn, setConn] = useState<Connection | null>(null);
  const [list, setList] = useState<Namespaces | null>(null);
  const [unreached, setUnreached] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [chosen, setChosen] = useState<string | null>(null);
  const [attempt, setAttempt] = useState(0);

  useEffect(() => {
    let live = true;
    setList(null);
    setUnreached(null);
    get<Connection[]>("/api/connections")
      .then((all) => live && setConn(all.find((c) => c.id === id) ?? null))
      .catch((e: Error) => live && setError(e.message));
    get<Namespaces>(`/api/connections/${encodeURIComponent(id)}/namespaces`)
      .then((n) => {
        if (!live) return;
        setList(n);
        setChosen((c) => c ?? n.shown[0]?.name ?? null);
      })
      .catch((e: Error) => live && (statusOf(e) === 422 ? setUnreached(saidOf(e)) : setError(saidOf(e))));
    return () => {
      live = false;
    };
  }, [id, attempt]);

  // the extract itself is Sonar's (docs/reading_a_source.xml), built next: until then the page says so
  function extract() {
    if (!chosen) return;
    window.location.hash = "#/sonar";
  }

  if (unreached !== null) {
    return <RefusedScreen conn={conn} id={id} said={unreached} retry={() => setAttempt((a) => a + 1)} />;
  }
  const name = conn?.name ?? "the connection";
  return (
    <div className="frame">
      <Topbar crumbs={[{ label: "Schemas", href: "#/" }, { label: name, href: "#/source" }, { label: "2. Choose database" }]}>
        <span className="chip accent">Step 2 of 3 · Database</span>
      </Topbar>
      <div className="body" style={{ maxWidth: 740, margin: "12px auto", width: "100%" }}>
        <div style={{ display: "flex", alignItems: "center", justifyContent: "space-between", gap: 12, flexWrap: "wrap" }}>
          <h2>Databases on <span className="mono">{name}</span></h2>
          {list && list.hidden.length > 0 && (
            <span className="chip"><span className="dot" />{list.hidden.length} system schemas hidden ({list.hidden.map((h) => `\`${h}\``).join(", ")})</span>
          )}
        </div>
        {error && <div className="banner crit">{error}</div>}
        {list === null && !error && <span className="muted">Asking {name} for its databases…</span>}
        {list?.shown.length === 0 && <div className="banner">The account sees no database here but the server's own.</div>}
        {list && list.shown.length > 0 && (
          <table className="list">
            <thead>
              <tr><th>Database</th><th>Charset</th><th className="num">Tables</th><th></th></tr>
            </thead>
            <tbody>
              {list.shown.map((n) => {
                const on = n.name === chosen;
                return (
                  <tr key={n.name} style={on ? { background: "var(--accent-soft)", cursor: "pointer" } : { cursor: "pointer" }} onClick={() => setChosen(n.name)}>
                    <td><b>{n.name}</b>{on && <> <span className="badge ok">Selected</span></>}</td>
                    <td className="mono">{n.charset ?? ""}</td>
                    <td className="num">{n.tables}</td>
                    <td className="num">
                      {on ? (
                        <button className="btn primary sm" onClick={(e) => { e.stopPropagation(); extract(); }}>Extract →</button>
                      ) : (
                        <button className="btn sm" onClick={(e) => { e.stopPropagation(); setChosen(n.name); }}>Select</button>
                      )}
                    </td>
                  </tr>
                );
              })}
            </tbody>
          </table>
        )}
        <div style={{ display: "flex", justifyContent: "space-between" }}>
          <a className="btn" href="#/source">← Back</a>
          <button className="btn primary" disabled={!chosen} onClick={() => extract()}>Extract {chosen ?? ""} →</button>
        </div>
      </div>
    </div>
  );
}

const MARK: Record<string, string> = { passed: "✅", warned: "✅", failed: "❌", skipped: "⏸️" };

/** Screen 10: the server not reached or not signed in to; a test's steps as the checklist. */
function RefusedScreen({ conn, id, said, retry }: { conn: Connection | null; id: string; said: string; retry: () => void }) {
  const [test, setTest] = useState<Test | null>(null);
  // a test is a write (it is kept): run once per page, though React's checks mount it twice in development
  const started = useRef(false);
  const mounted = useRef(true);

  useEffect(() => {
    mounted.current = true;
    if (!started.current) {
      started.current = true;
      post<Test>(`/api/connections/${encodeURIComponent(id)}/test`)
        .then((t) => mounted.current && setTest(t))
        .catch(() => undefined);
    }
    return () => {
      mounted.current = false;
    };
  }, [id]);

  const reach = test?.steps.find((s) => s.step === "reach");
  return (
    <div className="frame">
      <Topbar crumbs={[{ label: "Schemas", href: "#/" }, { label: "New schema", href: "#/source" }, { label: "Connection refused" }]} />
      <div className="body" style={{ maxWidth: 680, margin: "20px auto", width: "100%" }}>
        <div className="banner crit">
          <span style={{ fontSize: 18 }}>🔌</span>
          <div>
            <b>Could not reach <code>{conn?.points_to ?? "the server"}</code> — {said}</b>
            {reach && <div style={{ marginTop: 4, color: "var(--ink-2)" }}>{reach.said}</div>}
          </div>
        </div>
        <div className="card">
          <h3>Quick Diagnostics Checklist</h3>
          <div style={{ display: "grid", gap: 8, fontSize: 13, color: "var(--ink-2)" }}>
            {!test && <div className="muted">Testing the connection…</div>}
            {test?.steps.filter((s) => ["reach", "secure", "sign_in"].includes(s.step)).map((s) => (
              <div key={s.step}>{MARK[s.outcome]} <b>{s.step.replace("_", " ")}:</b> {s.outcome === "skipped" ? "Not reached" : s.said}</div>
            ))}
          </div>
        </div>
        <div style={{ display: "flex", justifyContent: "flex-end", gap: 8 }}>
          <a className="btn" href={`#/connections/${id}/edit`}>Edit host / port</a>
          <button className="btn primary" onClick={retry}>Retry connection</button>
        </div>
      </div>
    </div>
  );
}
