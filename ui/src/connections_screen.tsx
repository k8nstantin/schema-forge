// Connections, the first cut's screens 11, 12 and 13 (docs/prototypes/ui_first_cut_screens_v2.html): the saved
// connections; adding one through its engine's form; its test, each of the five steps with what the server said.
// Every field of a form is its engine's (GET /api/engines/{engine}/form): this page draws them and reads none. The
// password is asked for here and sent once; axon keeps it in the keychain or takes an environment variable's name.
import { useEffect, useRef, useState } from "react";
import { Connection, Engine, Form, Test, TestStep, get, post } from "./api";
import { Topbar } from "./topbar";

function ago(iso: string): string {
  const s = Math.max(0, (Date.now() - new Date(iso).getTime()) / 1000);
  if (s < 60) return "just now";
  if (s < 3600) return `${Math.round(s / 60)}m ago`;
  if (s < 86400) return `${Math.round(s / 3600)}h ago`;
  return new Date(iso).toLocaleDateString("en-US", { month: "short", day: "numeric" });
}

const badgeOf: Record<TestStep["outcome"], string> = { passed: "badge ok", warned: "badge warn", failed: "badge crit", skipped: "badge" };

/** Screen 11: every saved connection. */
export function ConnectionsScreen() {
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

  return (
    <div className="frame">
      <Topbar crumbs={[{ label: "Schemas", href: "#/" }, { label: "Connections" }]}>
        <a className="btn" href="#/">← Back to Schemas</a>
        <a className="btn primary" href="#/connections/new">+ Add connection</a>
      </Topbar>
      <div className="body">
        {error && <div className="banner crit">The store did not answer: {error}</div>}
        {rows === null && !error && <span className="muted">Reading your connections…</span>}
        {rows?.length === 0 && (
          <div className="banner">No connection yet. Add one to a live server with <a className="btn primary sm" href="#/connections/new">+ Add connection</a></div>
        )}
        {rows && rows.length > 0 && (
          <table className="list">
            <thead>
              <tr><th>Name</th><th>Engine &amp; Version</th><th>Host : Port</th><th>User</th><th>Security</th><th>Last Verified</th><th></th></tr>
            </thead>
            <tbody>
              {rows.map((c) => (
                <tr key={c.id}>
                  <td><b>{c.name}</b></td>
                  <td><span className="chip engine"><span className="dot" />{c.engine.name}{c.last_test?.source_version ? ` ${c.last_test.source_version}` : ""}</span></td>
                  <td className="mono">{c.points_to}</td>
                  <td className="mono">{c.user}</td>
                  <td><span className={c.security.startsWith("TLS verified") ? "badge ok" : c.security === "TLS off" ? "badge crit" : "badge warn"}>{c.security}</span></td>
                  <td>{c.last_test ? <>{ago(c.last_test.tested_at)} · <span className={c.last_test.passed ? "badge ok" : "badge crit"}>{c.last_test.passed ? "passed" : "failed"}</span></> : <span className="muted">never tested</span>}</td>
                  <td className="num">
                    <a className="btn sm" href={`#/connections/${c.id}/test`}>Test</a>{" "}
                    <a className="btn sm" href={`#/connections/${c.id}/edit`}>Edit</a>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        )}
      </div>
    </div>
  );
}

/** Screen 12: a connection added through its engine's form; Save keeps it, Test connection keeps it and tests it. */
export function AddConnectionScreen() {
  const [engines, setEngines] = useState<{ engine: Engine; form: Form }[] | null>(null);
  const [engine, setEngine] = useState("");
  const [name, setName] = useState("");
  const [values, setValues] = useState<Record<string, string>>({});
  const [keptIn, setKeptIn] = useState<"keychain" | "env">("keychain");
  const [secret, setSecret] = useState("");
  const [secretEnv, setSecretEnv] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  useEffect(() => {
    let live = true;
    // the engines that can connect: those whose engine declares a form
    get<Engine[]>("/api/engines")
      .then((all) => Promise.all(all.map((e) => get<Form>(`/api/engines/${encodeURIComponent(e.id)}/form`).then((form) => ({ engine: e, form })).catch(() => null))))
      .then((found) => {
        if (!live) return;
        const usable = found.filter((x): x is { engine: Engine; form: Form } => x !== null);
        setEngines(usable);
        if (usable.length > 0) choose(usable[0]);
      })
      .catch((e: Error) => live && setError(e.message));
    return () => {
      live = false;
    };
  }, []);

  function choose(x: { engine: Engine; form: Form }) {
    setEngine(x.engine.id);
    setValues(Object.fromEntries(x.form.fields.map((f) => [f.key, f.default ?? ""])));
  }

  const current = engines?.find((x) => x.engine.id === engine);

  async function save(thenTest: boolean) {
    setBusy(true);
    setError(null);
    try {
      const made = await post<{ id: string }>("/api/connections", {
        engine, name, values,
        ...(keptIn === "keychain" ? { secret } : { secret_env: secretEnv }),
      });
      setSecret("");
      window.location.hash = thenTest ? `#/connections/${made.id}/test` : "#/connections";
    } catch (e) {
      setError((e as Error).message.replace(/^\/api\/connections: \d+ /, ""));
    } finally {
      setBusy(false);
    }
  }

  return (
    <div className="frame">
      <Topbar crumbs={[{ label: "Schemas", href: "#/" }, { label: "Connections", href: "#/connections" }, { label: name ? `Add ${name}` : "Add connection" }]} />
      <div className="body" style={{ maxWidth: 600, margin: "14px auto", width: "100%" }}>
        {engines === null && !error && <span className="muted">Reading the engines that can connect…</span>}
        {engines?.length === 0 && <div className="banner">No installed engine can connect yet.</div>}
        {current && (
          <>
            <h2>{current.engine.name} {current.form.title}</h2>
            <div className="grid-2">
              <div className="field"><label>Connection Name</label><div className="ctl mono"><input value={name} onChange={(e) => setName(e.target.value)} placeholder="prod-ro" /></div></div>
              <div className="field"><label>Engine</label>
                <div className="ctl">
                  <select value={engine} onChange={(e) => { const x = engines?.find((y) => y.engine.id === e.target.value); if (x) choose(x); }}>
                    {engines?.map((x) => <option key={x.engine.id} value={x.engine.id}>{x.engine.name}</option>)}
                  </select>
                </div>
              </div>
            </div>
            <div className="grid-2">
              {current.form.fields.map((f) => (
                <div key={f.key} className="field">
                  <label>{f.label}{f.required ? "" : " (optional)"}</label>
                  <div className={f.kind === "choice" ? "ctl" : "ctl mono"}>
                    {f.kind === "choice" ? (
                      <select value={values[f.key] ?? ""} onChange={(e) => setValues({ ...values, [f.key]: e.target.value })}>
                        {f.choices.map((c) => <option key={c.id} value={c.id}>{c.label}</option>)}
                      </select>
                    ) : (
                      <input inputMode={f.kind === "number" ? "numeric" : undefined} value={values[f.key] ?? ""} onChange={(e) => setValues({ ...values, [f.key]: e.target.value })} />
                    )}
                  </div>
                  {f.hint && <span className="hint">{f.hint}</span>}
                </div>
              ))}
            </div>
            <div className="grid-2">
              <div className="field"><label>Password kept in</label>
                <div className="ctl">
                  <select value={keptIn} onChange={(e) => setKeptIn(e.target.value as "keychain" | "env")}>
                    <option value="keychain">OS Keychain</option>
                    <option value="env">An environment variable</option>
                  </select>
                </div>
              </div>
              {keptIn === "keychain" ? (
                <div className="field"><label>Password</label><div className="ctl mono"><input type="password" autoComplete="new-password" value={secret} onChange={(e) => setSecret(e.target.value)} /><span className="badge">OS Keychain</span></div><span className="hint">kept in the keychain, never in the store</span></div>
              ) : (
                <div className="field"><label>Variable name</label><div className="ctl mono"><input value={secretEnv} onChange={(e) => setSecretEnv(e.target.value)} placeholder="MYSQL_PASSWORD" /></div><span className="hint">axon reads it from the environment it was started with</span></div>
              )}
            </div>
            {error && <div className="banner crit">{error}</div>}
            <div style={{ display: "flex", justifyContent: "space-between", paddingTop: 10 }}>
              <a className="btn" href="#/connections">Cancel</a>
              <div style={{ display: "flex", gap: 8 }}>
                <button className="btn" disabled={busy} onClick={() => save(true)}>⚡ Test connection</button>
                <button className="btn primary" disabled={busy} onClick={() => save(false)}>Save connection</button>
              </div>
            </div>
          </>
        )}
        {error && !current && <div className="banner crit">{error}</div>}
      </div>
    </div>
  );
}

/** Screen 13: the connection's test, run when the page opens, each step as the server answered it. */
export function TestConnectionScreen({ id }: { id: string }) {
  const [conn, setConn] = useState<Connection | null>(null);
  const [test, setTest] = useState<Test | null>(null);
  const [error, setError] = useState<string | null>(null);
  // a test is a write (it is kept): run once per page, though React's checks mount it twice in development; the page
  // is keyed by the connection's id, so another connection is a new page
  const started = useRef(false);
  const mounted = useRef(true);

  useEffect(() => {
    mounted.current = true;
    if (!started.current) {
      started.current = true;
      get<Connection[]>("/api/connections")
        .then((all) => {
          const c = all.find((x) => x.id === id) ?? null;
          if (mounted.current) setConn(c);
          if (!c) throw new Error("no such connection");
          return post<Test>(`/api/connections/${encodeURIComponent(id)}/test`);
        })
        .then((t) => mounted.current && setTest(t))
        .catch((e: Error) => mounted.current && setError(e.message));
    }
    return () => {
      mounted.current = false;
    };
  }, [id]);

  const failed = test?.steps.find((s) => s.outcome === "failed");
  return (
    <div className="frame">
      <Topbar crumbs={[{ label: "Schemas", href: "#/" }, { label: "Connections", href: "#/connections" }, { label: `Test ${conn?.name ?? ""}` }]} />
      <div className="body" style={{ maxWidth: 620, margin: "14px auto", width: "100%" }}>
        {error && <div className="banner crit">{error}</div>}
        {!test && !error && <div className="banner">Testing {conn?.name ?? "the connection"}: reach, secure, sign in, version, rights…</div>}
        {test && (
          <>
            <div className={`banner ${test.passed ? "ok" : "crit"}`}>
              <span style={{ fontSize: 20 }}>{test.passed ? "✅" : "⛔"}</span>
              <div>
                <b>{test.passed ? `Connected to ${conn?.engine.name ?? ""} ${test.source_version ?? ""}` : `Stopped at ${failed?.step.replace("_", " ")}`}</b>
                <div style={{ marginTop: 4, color: "var(--ink-2)" }}>{test.passed ? test.steps[4]?.said : failed?.said}</div>
              </div>
            </div>
            <div className="card">
              <h3>Handshake &amp; Privilege Verification</h3>
              <div style={{ display: "grid", gap: 8, fontSize: 13 }}>
                {test.steps.map((s, i) => (
                  <div key={s.step} style={{ display: "flex", justifyContent: "space-between", gap: 12 }}>
                    <span>{i + 1}. {s.step.replace("_", " ")}: <span className="muted">{s.said}</span></span>
                    <span className={badgeOf[s.outcome]}>{s.outcome}</span>
                  </div>
                ))}
              </div>
            </div>
          </>
        )}
        <div style={{ display: "flex", justifyContent: "flex-end", gap: 8 }}>
          <a className="btn" href="#/connections">Back to Connections</a>
          {test?.passed && <a className="btn primary" href={`#/source/${id}`}>Extract a schema from {conn?.name} →</a>}
        </div>
      </div>
    </div>
  );
}
