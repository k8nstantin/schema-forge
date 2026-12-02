// Connections (task SF-88, step 7; docs/live_database_connections.xml): the list (name, engine, where it points, never a
// secret, when it was last tested and how); add, first the engine, from those that can connect, then its form, built
// from its fields and nothing else, saved by the engine; edit, the same form with the saved values; the secret field
// saying where it is kept (the keychain, or an environment variable, which serve sees as it was when serve started);
// Test, showing the five steps, each with what it said; Remove; Read the schema, which starts New schema with it.
// Every key, kind and word of a form is its engine's: this page draws them and never reads one.
import { useCallback, useEffect, useMemo, useState } from "react";

import { goTo } from "./app_pages.ts";
import { when } from "./home_view.tsx";
import {
  type Client,
  type ConnectionField,
  type ConnectionSummary,
  type ConnectionTest,
  type EngineSummary,
  type FieldValue,
  Refused,
} from "./server_client.ts";

/** A step's outcome as a mark and a word, never colour alone. */
export const OUTCOME: Record<string, string> = { passed: "✓ passed", warned: "! warned", failed: "✕ failed", skipped: "– skipped" };

/** A field's value as text, for an input. */
function text(v: FieldValue | undefined): string {
  return v === undefined ? "" : String(v.value);
}

/** Whether a field is shown, given the values: one shown only when another holds a value says so. */
function shown(field: ConnectionField, values: Map<string, FieldValue>): boolean {
  if (!field.shown_when) return true;
  return text(values.get(field.shown_when.key)) === field.shown_when.value;
}

/** A field's value from what was typed or picked, of its kind. */
function valueOf(field: ConnectionField, typed: string): FieldValue | null {
  if (typed.trim() === "") return null;
  switch (field.kind.kind) {
    case "number":
      return Number.isFinite(Number(typed)) ? { type: "number", value: Number(typed) } : { type: "text", value: typed };
    case "one_of":
      return { type: "choice", value: typed };
    default:
      return { type: "text", value: typed };
  }
}

/** A connection's form: the engine's fields, in their order, its secret given here and kept by the app. */
export function ConnectionForm({
  client,
  engine,
  connection,
  onSaved,
  onCancel,
}: {
  client: Client;
  engine: EngineSummary;
  connection?: ConnectionSummary;
  /** Saved; with words when its secret could not be kept, the connection saved all the same. */
  onSaved: (id: string, warning?: string) => void;
  onCancel: () => void;
}) {
  const [name, setName] = useState(connection?.name ?? "");
  const [comment, setComment] = useState(connection?.comment ?? "");
  const [values, setValues] = useState<Map<string, FieldValue>>(() => {
    const start = new Map<string, FieldValue>();
    for (const f of engine.fields) if (f.default) start.set(f.key, f.default);
    for (const v of connection?.values ?? []) start.set(v.key, v.value);
    return start;
  });
  const [secrets, setSecrets] = useState<Map<string, string>>(new Map());
  const [refused, setRefused] = useState<{ field: string | null; message: string } | null>(null);
  const [saving, setSaving] = useState(false);
  const [note, setNote] = useState<string | null>(null);

  const set = (field: ConnectionField, typed: string) =>
    setValues((m) => {
      const next = new Map(m);
      const v = valueOf(field, typed);
      if (v) next.set(field.key, v);
      else next.delete(field.key);
      return next;
    });

  const save = async () => {
    setSaving(true);
    setRefused(null);
    setNote(null);
    try {
      const sent = engine.fields
        .filter((f) => f.kind.kind !== "secret" && shown(f, values) && values.has(f.key))
        .map((f) => ({ key: f.key, value: values.get(f.key) as FieldValue }));
      const id = await client.saveConnection(connection?.id ?? null, {
        name: name.trim(),
        engine: engine.id,
        comment: comment.trim() === "" ? null : comment.trim(),
        values: sent,
      });
      // a secret typed here goes to the keychain, when the connection keeps it there; one kept in an environment
      // variable is read from it, never sent
      const typed = [...secrets.entries()].filter(([, v]) => v !== "");
      let warning: string | undefined;
      if (typed.length > 0) {
        const saved = (await client.connections()).find((c) => c.id === id);
        for (const [secret, value] of typed) {
          const kept = saved?.secrets.find((s) => s.secret === secret)?.kept;
          if (kept !== "keychain") {
            setNote(`This connection reads its ${secret} from an environment variable: what was typed was not kept.`);
            continue;
          }
          try {
            await client.keepSecret(id, secret, value);
          } catch (e) {
            // the connection is saved; only its secret was not kept, and the page says why
            warning = `${name.trim()} is saved, but its ${secret} could not be kept: ${e instanceof Error ? e.message : String(e)}`;
          }
        }
      }
      setSecrets(new Map());
      onSaved(id, warning);
    } catch (e) {
      setRefused(e instanceof Refused ? { field: e.field, message: e.message } : { field: null, message: String(e) });
    } finally {
      setSaving(false);
    }
  };

  const keptFor = (key: string) => connection?.secrets.find((s) => s.secret === key);

  return (
    <form
      className="connection-form"
      aria-label={connection ? `Edit ${connection.name}` : `A new ${engine.name} connection`}
      onSubmit={(e) => {
        e.preventDefault();
        void save();
      }}
    >
      <label className="field">
        <span>Name</span>
        <input required value={name} onChange={(e) => setName(e.target.value)} aria-label="Name" />
      </label>
      {engine.fields.filter((f) => shown(f, values)).map((f) => (
        <label key={f.key} className="field" data-field={f.key}>
          <span>
            {f.label}
            {f.required ? " *" : ""}
          </span>
          {f.kind.kind === "one_of" ? (
            <select aria-label={f.label} value={text(values.get(f.key))} onChange={(e) => set(f, e.target.value)}>
              <option value="">—</option>
              {f.kind.choices.map((c) => (
                <option key={c.value} value={c.value}>
                  {c.label}
                </option>
              ))}
            </select>
          ) : f.kind.kind === "secret" ? (
            <input
              type="password"
              autoComplete="new-password"
              aria-label={f.label}
              value={secrets.get(f.key) ?? ""}
              placeholder={keptFor(f.key)?.has_value ? "kept: type to replace it" : ""}
              onChange={(e) => setSecrets((m) => new Map(m).set(f.key, e.target.value))}
            />
          ) : (
            <input
              type={f.kind.kind === "number" ? "number" : "text"}
              aria-label={f.label}
              value={text(values.get(f.key))}
              onChange={(e) => set(f, e.target.value)}
            />
          )}
          <small className="muted">
            {f.kind.kind === "secret"
              ? keptFor(f.key)?.kept === "env"
                ? "Read from the environment variable this connection names, as schema-forge serve saw it when it started: one set later is seen once serve starts again."
                : "Kept in this computer's keychain, never in a table or a page."
              : f.help}
          </small>
          {refused?.field === f.key ? <small className="error">{refused.message}</small> : null}
        </label>
      ))}
      <label className="field">
        <span>Comment</span>
        <input value={comment} onChange={(e) => setComment(e.target.value)} aria-label="Comment" />
      </label>
      {refused && !engine.fields.some((f) => f.key === refused.field) ? <p className="error">{refused.message}</p> : null}
      {note ? <p className="muted">{note}</p> : null}
      <div className="actions">
        <button type="submit" className="primary" disabled={saving}>
          {connection ? "Save" : "Add the connection"}
        </button>
        <button type="button" className="secondary" onClick={onCancel}>
          Cancel
        </button>
      </div>
    </form>
  );
}

/** A test's five steps, each with its outcome and what it said. */
export function TestSteps({ test }: { test: ConnectionTest }) {
  return (
    <ol className="test-steps" data-testid="test-steps" data-passed={test.passed}>
      {test.steps.map((s) => (
        <li key={s.step} data-step={s.step} data-outcome={s.outcome} className={`outcome-${s.outcome}`}>
          <strong>{s.name}</strong> <span className="outcome">{OUTCOME[s.outcome] ?? s.outcome}</span>
          <span className="said">{s.said}</span>
        </li>
      ))}
    </ol>
  );
}

export function ConnectionsView({ client }: { client: Client }) {
  const [engines, setEngines] = useState<EngineSummary[] | null>(null);
  const [connections, setConnections] = useState<ConnectionSummary[] | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [adding, setAdding] = useState<string | null>(null);
  const [editing, setEditing] = useState<string | null>(null);
  const [tests, setTests] = useState<Map<string, ConnectionTest | "running">>(new Map());
  const [removing, setRemoving] = useState<string | null>(null);
  const [warning, setWarning] = useState<string | null>(null);

  const load = useCallback(() => {
    Promise.all([client.engines(), client.connections()])
      .then(([e, c]) => {
        setEngines(e);
        setConnections(c);
        setError(null);
      })
      .catch((e: unknown) => setError(String(e)));
  }, [client]);
  useEffect(load, [load]);

  const byId = useMemo(() => new Map((engines ?? []).map((e) => [e.id, e])), [engines]);

  const test = async (id: string) => {
    setTests((m) => new Map(m).set(id, "running"));
    try {
      const t = await client.test(id);
      setTests((m) => new Map(m).set(id, t));
      load();
    } catch (e) {
      setTests((m) => {
        const next = new Map(m);
        next.delete(id);
        return next;
      });
      setError(String(e));
    }
  };

  const remove = async (id: string) => {
    try {
      await client.removeConnection(id);
      setRemoving(null);
      load();
    } catch (e) {
      setError(e instanceof Refused ? e.message : String(e));
    }
  };

  return (
    <main className="connections">
      <header className="topbar">
        <button type="button" className="link-button" onClick={() => goTo("#/")}>
          SchemaForge
        </button>
        <strong>Connections</strong>
        <button type="button" className="primary push-right" onClick={() => goTo("#/new")}>
          + New schema
        </button>
      </header>
      <div className="pad">
        {error ? <p className="error">{error}</p> : null}
        {warning ? (
          <p className="error" data-testid="secret-not-kept">
            {warning}
          </p>
        ) : null}
        {connections === null ? <p className="muted">…</p> : null}
        {connections && connections.length === 0 && !adding ? <p className="muted">No connection yet.</p> : null}
        <ul className="connection-list">
          {(connections ?? []).map((c) => {
            const engine = byId.get(c.engine);
            const t = tests.get(c.id);
            return (
              <li key={c.id} className="connection" data-connection={c.name}>
                <div className="connection-head">
                  <strong>{c.name}</strong>
                  <span className="badge">{engine?.name ?? c.engine}</span>
                  <code>{c.points_to ?? "this app cannot connect to it"}</code>
                  <span className="muted" data-testid="last-test">
                    {c.last_test
                      ? `tested ${when(c.last_test.tested_at)}: ${c.last_test.passed ? "✓ passed" : "✕ failed"}`
                      : "never tested"}
                  </span>
                </div>
                <div className="actions">
                  <button type="button" className="secondary" onClick={() => void test(c.id)} disabled={t === "running"}>
                    Test
                  </button>
                  <button type="button" className="secondary" onClick={() => setEditing(editing === c.id ? null : c.id)} disabled={!engine}>
                    Edit
                  </button>
                  <button type="button" className="primary" onClick={() => goTo(`#/new?connection=${c.id}`)}>
                    Read the schema
                  </button>
                  {removing === c.id ? (
                    <>
                      <span>Remove {c.name}?</span>
                      <button type="button" className="danger" onClick={() => void remove(c.id)}>
                        Remove it
                      </button>
                      <button type="button" className="secondary" onClick={() => setRemoving(null)}>
                        Keep it
                      </button>
                    </>
                  ) : (
                    <button type="button" className="secondary" onClick={() => setRemoving(c.id)}>
                      Remove
                    </button>
                  )}
                </div>
                {t === "running" ? <p className="muted">Testing…</p> : t ? <TestSteps test={t} /> : null}
                {editing === c.id && engine ? (
                  <ConnectionForm
                    client={client}
                    engine={engine}
                    connection={c}
                    onSaved={(_, w) => {
                      setEditing(null);
                      setWarning(w ?? null);
                      load();
                    }}
                    onCancel={() => setEditing(null)}
                  />
                ) : null}
              </li>
            );
          })}
        </ul>
        <section className="add-connection" aria-label="Add a connection">
          {adding === null ? (
            <div className="actions">
              <span>Add a connection to</span>
              {(engines ?? []).map((e) => (
                <button key={e.id} type="button" className="secondary" data-engine={e.id} onClick={() => setAdding(e.id)}>
                  {e.name}
                </button>
              ))}
              {engines && engines.length === 0 ? <span className="muted">no engine of this app can connect</span> : null}
            </div>
          ) : byId.get(adding) ? (
            <ConnectionForm
              client={client}
              engine={byId.get(adding) as EngineSummary}
              onSaved={(_, w) => {
                setAdding(null);
                setWarning(w ?? null);
                load();
              }}
              onCancel={() => setAdding(null)}
            />
          ) : null}
        </section>
      </div>
    </main>
  );
}
