// From a database, the first cut's screens 06 to 10 (docs/prototypes/ui_first_cut_screens_v2.html;
// specs/tasks/SF-208-ui-phases.xml, step 3): pick a saved connection; pick one of its databases; the read as it runs,
// its steps a gear train, the statement running in the ticker; the read refused, with what the server said and the
// engine's grant; the server not reached, with a test's steps as the checklist. Everything shown is axon's: the
// engine's steps, words and grant come from it, and nothing here names an engine.
import { useEffect, useRef, useState } from "react";
import { Connection, Namespaces, Read, Test, get, post, saidOf, statusOf } from "./api";
import { Gear, GearTrain } from "./gear_train";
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
  const [busy, setBusy] = useState(false);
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

  async function extract() {
    if (!chosen) return;
    setBusy(true);
    setError(null);
    try {
      const r = await post<{ read: string; design: string }>("/api/reads", { connection: id, namespace: chosen });
      window.location.hash = `#/read/${r.read}`;
    } catch (e) {
      const err = e as Error;
      if (statusOf(err) === 422) setUnreached(saidOf(err));
      else setError(saidOf(err));
    } finally {
      setBusy(false);
    }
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
                        <button className="btn primary sm" disabled={busy} onClick={(e) => { e.stopPropagation(); void extract(); }}>Extract →</button>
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
          <button className="btn primary" disabled={!chosen || busy} onClick={() => void extract()}>Extract {chosen ?? ""} →</button>
        </div>
      </div>
    </div>
  );
}

function countsOf(counts: { label: string; value: number }[]): string {
  return counts.map((c) => `${c.value} ${c.label}`).join(", ");
}

/** Screen 08: the read as it runs, asked for every half second; a failed read breaks its gear, then screen 09. */
export function ExtractScreen({ id }: { id: string }) {
  const [read, setRead] = useState<Read | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [angle, setAngle] = useState(0);
  // a read found failed when the page opens goes straight to screen 09; one seen failing shows its broken gear first
  const [showFailed, setShowFailed] = useState(false);
  const seenRunning = useRef(false);

  useEffect(() => {
    let live = true;
    let timer: number | undefined;
    const ask = () =>
      get<Read>(`/api/reads/${encodeURIComponent(id)}`)
        .then((r) => {
          if (!live) return;
          setRead(r);
          if (r.outcome === "running") {
            seenRunning.current = true;
            timer = window.setTimeout(ask, 500);
          } else if (r.outcome === "failed" && !seenRunning.current) {
            setShowFailed(true);
          }
        })
        .catch((e: Error) => live && setError(saidOf(e)));
    void ask();
    return () => {
      live = false;
      window.clearTimeout(timer);
    };
  }, [id]);

  const running = read?.outcome === "running";
  useEffect(() => {
    if (!running) return;
    const t = window.setInterval(() => setAngle((a) => a + 6), 55);
    return () => window.clearInterval(t);
  }, [running]);

  // stored: the schema opens; failed while watched: the broken gear stays a moment, then screen 09
  useEffect(() => {
    if (read?.outcome === "stored") {
      const t = window.setTimeout(() => (window.location.hash = `#/schema/${read.design.id}`), 1200);
      return () => window.clearTimeout(t);
    }
    if (read?.outcome === "failed" && !showFailed) {
      const t = window.setTimeout(() => setShowFailed(true), 2200);
      return () => window.clearTimeout(t);
    }
  }, [read, showFailed]);

  if (read && showFailed) return <FailedScreen read={read} />;
  const conn = read?.connection?.name ?? "the connection";
  const plan = read?.plan ?? [];
  const byStep = new Map((read?.steps ?? []).map((s) => [s.step, s]));
  const gears: Gear[] = plan.map((p, i) => {
    const s = byStep.get(p.step);
    const state = !s ? "pending" : s.state === "failed" ? "failed" : s.state === "running" ? "running" : "done";
    const sub = !s ? "pending" : s.state === "failed" ? "broke here" : s.counts.length ? countsOf(s.counts.slice(0, 1)) : `${s.statements} statements`;
    return { label: `${i + 1}. ${p.short}`, sub, state };
  });
  const current = (read?.steps ?? []).at(-1);
  const at = current ? plan.findIndex((p) => p.step === current.step) : -1;
  const done = (read?.steps ?? []).filter((s) => s.state === "done").length;
  const pct = read?.outcome === "stored" ? 100 : plan.length ? Math.round(((done + (running ? 0.5 : 0)) / plan.length) * 100) : 0;
  const failedStep = (read?.steps ?? []).find((s) => s.state === "failed");
  const headline = !read
    ? "Starting the read…"
    : read.outcome === "stored"
      ? `Done! ${read.objects ?? 0} objects read from ${read.namespace ?? ""}`
      : read.outcome === "failed"
        ? `Stopped at ${failedStep?.name ?? "the read"} (${at + 1} / ${plan.length})`
        : `Extracting ${current?.name.toLowerCase() ?? ""}… (${at + 1} / ${plan.length})`;

  async function cancel() {
    try {
      await post(`/api/reads/${encodeURIComponent(id)}/cancel`);
    } catch {
      // it had ended already: what it ended as is shown below
    }
    window.location.hash = read?.connection ? `#/source/${read.connection.id}` : "#/source";
  }

  return (
    <div className="frame">
      <Topbar crumbs={[{ label: "Schemas", href: "#/" }, { label: conn, href: "#/source" }, { label: `3. Extracting ${read?.namespace ?? ""}` }]} />
      <div className="body" style={{ alignItems: "center", justifyContent: "center", textAlign: "center", maxWidth: 860, margin: "0 auto", width: "100%" }}>
        {error && <div className="banner crit">{error}</div>}
        <GearTrain gears={gears} angle={angle} />
        <h2>{headline}</h2>
        <div
          className="mono"
          style={{
            color: read?.outcome === "failed" ? "var(--crit)" : "var(--engine)", background: "var(--raised)", padding: "6px 14px",
            borderRadius: 8, border: `1px solid ${read?.outcome === "failed" ? "var(--crit)" : "var(--border)"}`, maxWidth: "100%", overflowWrap: "anywhere",
          }}
        >
          {read?.outcome === "failed"
            ? read.refused
              ? `${read.engine.name} Error ${read.refused.errno} (${read.refused.sqlstate}): ${read.refused.message}`
              : read.error
            : (current?.last_statement ?? "…")}
        </div>
        <div style={{ width: "100%", maxWidth: 520, height: 10, background: "var(--raised)", borderRadius: 999, overflow: "hidden", border: "1px solid var(--border)" }}>
          <div style={{ width: `${pct}%`, height: "100%", background: read?.outcome === "failed" ? "var(--crit)" : "linear-gradient(90deg,var(--accent),var(--engine))", transition: "width 0.25s ease" }} />
        </div>
        <div style={{ display: "flex", gap: 8, flexWrap: "wrap", justifyContent: "center" }}>
          {plan.map((p, i) => {
            const s = byStep.get(p.step);
            const cls = !s ? "chip" : s.state === "done" ? "chip accent" : s.state === "failed" ? "chip crit" : "chip engine";
            const tail = !s ? "" : s.state === "done" ? " ✓" : s.state === "failed" ? " ✕" : s.counts.length ? ` (${countsOf(s.counts)})` : "";
            return <span key={p.step} className={cls}>⚙️ {i + 1}. {p.name}{tail}</span>;
          })}
        </div>
        <div style={{ display: "flex", gap: 10, paddingTop: 6 }}>
          <button className="btn" disabled={!running} onClick={() => void cancel()}>Cancel</button>
          <a className={read?.outcome === "stored" ? "btn primary" : "btn primary disabled"} aria-disabled={read?.outcome !== "stored"}
             href={read?.outcome === "stored" ? `#/schema/${read.design.id}` : undefined}>Skip to Finished Workspace →</a>
        </div>
      </div>
    </div>
  );
}

/** Screen 09: the read stopped; what the server refused and said, and the grant the engine writes for it. */
function FailedScreen({ read }: { read: Read }) {
  const [copied, setCopied] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const r = read.refused;
  const done = read.steps.filter((s) => s.state === "done" && s.counts.length > 0);
  const failedStep = read.steps.find((s) => s.state === "failed");

  async function retry() {
    if (!read.connection || !read.namespace) return;
    setBusy(true);
    setError(null);
    try {
      const again = await post<{ read: string }>("/api/reads", { connection: read.connection.id, namespace: read.namespace, into: read.design.id });
      window.location.hash = `#/read/${again.read}`;
    } catch (e) {
      setError(saidOf(e as Error));
    } finally {
      setBusy(false);
    }
  }

  return (
    <div className="frame">
      <Topbar crumbs={[{ label: "Schemas", href: "#/" }, { label: read.connection?.name ?? "the connection", href: "#/source" }, { label: "Extraction failed" }]} />
      <div className="body" style={{ maxWidth: 740, margin: "18px auto", width: "100%" }}>
        <div className="banner crit">
          <span style={{ fontSize: 18 }}>⛔</span>
          <div>
            <b>{r ? `${read.engine.name} Error ${r.errno} (${r.sqlstate}): ${r.message}` : read.error}</b>
            <div style={{ marginTop: 4, color: "var(--ink-2)" }}>
              {done.length > 0 ? `${done.map((s) => `${s.name} (${countsOf(s.counts)})`).join(", ")} succeeded, but ` : ""}
              the read stopped at {failedStep?.name ?? "a step"}{read.namespace ? <> of <code>{read.namespace}</code></> : null}; nothing of it was stored.
            </div>
          </div>
        </div>
        {r && (
          <div className="field">
            <label>Statement that failed</label>
            <pre className="code">{r.statement}</pre>
          </div>
        )}
        {r?.remedy && (
          <div className="field">
            <label>Recommended DBA Fix (Copy &amp; run as administrative user)</label>
            <pre className="code">{r.remedy}</pre>
          </div>
        )}
        {error && <div className="banner crit">{error}</div>}
        <div style={{ display: "flex", justifyContent: "space-between", alignItems: "center", paddingTop: 8, gap: 8, flexWrap: "wrap" }}>
          {r?.remedy ? (
            <button className="btn" onClick={() => void navigator.clipboard.writeText(r.remedy ?? "").then(() => setCopied(true))}>
              {copied ? "✓ Copied" : "📋 Copy GRANT Fix SQL"}
            </button>
          ) : <span />}
          <div style={{ display: "flex", gap: 8 }}>
            {read.connection && <a className="btn" href={`#/connections/${read.connection.id}/edit`}>Edit connection</a>}
            <button className="btn primary" disabled={busy || !read.connection} onClick={() => void retry()}>Retry extraction</button>
          </div>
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
