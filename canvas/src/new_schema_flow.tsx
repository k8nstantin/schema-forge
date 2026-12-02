// New schema (task SF-88, step 7; docs/canvas_perspectives.xml, "Starting a schema"): one short flow. Name; Type (the
// engines with a live part); Rules (the type's defaults, named: nothing to choose until the rules exist); Start from a
// connection (picked, or added here); Summary; Create, which goes on to the choice. #/new/<design> reads again into a
// design that holds nothing (a failed read's): its name, type and connection are the design's.
import { useCallback, useEffect, useMemo, useState } from "react";

import { goTo } from "./app_pages.ts";
import { ConnectionForm } from "./connections_view.tsx";
import { ReadScopeView } from "./read_scope_view.tsx";
import type { Client, ConnectionSummary, DesignSummary, EngineSummary } from "./server_client.ts";

export function NewSchemaFlow({ client, design, connection }: { client: Client; design?: string; connection?: string }) {
  const [engines, setEngines] = useState<EngineSummary[] | null>(null);
  const [connections, setConnections] = useState<ConnectionSummary[] | null>(null);
  const [again, setAgain] = useState<DesignSummary | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [name, setName] = useState("");
  const [engine, setEngine] = useState("");
  const [picked, setPicked] = useState(connection ?? "");
  const [adding, setAdding] = useState(false);
  const [created, setCreated] = useState(false);

  const load = useCallback(() => {
    Promise.all([client.engines(), client.connections(), design ? client.designs() : Promise.resolve([])])
      .then(([e, c, d]) => {
        setEngines(e);
        setConnections(c);
        const from = c.find((x) => x.id === connection);
        if (from) setEngine(from.engine);
        else if (e.length === 1 && e[0]) setEngine(e[0].id);
        if (design) {
          const found = d.find((x) => x.id === design) ?? null;
          setAgain(found);
          if (found) {
            setName(found.name);
            setEngine(found.engine);
            if (found.connection) setPicked(found.connection.id);
          }
        }
      })
      .catch((e: unknown) => setError(String(e)));
  }, [client, connection, design]);
  useEffect(load, [load]);

  const type = useMemo(() => engines?.find((e) => e.id === engine) ?? null, [engines, engine]);
  const choices = useMemo(() => (connections ?? []).filter((c) => c.engine === engine), [connections, engine]);
  const from = choices.find((c) => c.id === picked) ?? null;
  const ready = name.trim() !== "" && type !== null && from !== null;

  return (
    <main className="new-schema">
      <header className="topbar">
        <button type="button" className="link-button" onClick={() => goTo("#/")}>
          SchemaForge
        </button>
        <strong>{again ? `Read ${again.name} again` : "New schema"}</strong>
        <button type="button" className="link-button push-right" onClick={() => goTo("#/connections")}>
          Connections
        </button>
      </header>
      <div className="pad flow">
        {error ? <p className="error">{error}</p> : null}
        {design && engines && !again ? <p className="error">There is no design {design}.</p> : null}
        <ol className="flow-steps">
          <li>
            <label className="field">
              <span>Name</span>
              <input aria-label="The schema's name" value={name} disabled={created || again !== null} onChange={(e) => setName(e.target.value)} placeholder="orders" />
            </label>
          </li>
          <li>
            <fieldset className="choice" disabled={created || again !== null}>
              <legend>Type</legend>
              {(engines ?? []).map((e) => (
                <label key={e.id}>
                  <input type="radio" name="type" checked={engine === e.id} onChange={() => setEngine(e.id)} /> {e.name}
                </label>
              ))}
              {engines && engines.length === 0 ? <span className="muted">no engine of this app can connect</span> : null}
            </fieldset>
          </li>
          <li>
            <p>
              <strong>Rules</strong>{" "}
              <span className="muted">{type ? `${type.name}'s defaults: there are no rules to choose yet` : "the type's defaults"}</span>
            </p>
          </li>
          <li>
            <fieldset className="choice" disabled={created}>
              <legend>Start from a connection</legend>
              {choices.map((c) => (
                <label key={c.id} data-connection={c.name}>
                  <input type="radio" name="from" checked={picked === c.id} onChange={() => setPicked(c.id)} /> {c.name}{" "}
                  <code className="muted">{c.points_to}</code>
                </label>
              ))}
              {type && choices.length === 0 && !adding ? <span className="muted">no {type.name} connection yet</span> : null}
              {type && !adding ? (
                <button type="button" className="secondary" onClick={() => setAdding(true)}>
                  Add one
                </button>
              ) : null}
            </fieldset>
            {adding && type ? (
              <ConnectionForm
                client={client}
                engine={type}
                onSaved={(id, w) => {
                  setAdding(false);
                  setPicked(id);
                  if (w) setError(w);
                  load();
                }}
                onCancel={() => setAdding(false)}
              />
            ) : null}
          </li>
          <li>
            <p data-testid="summary">
              <strong>Summary</strong>{" "}
              {name.trim() || "(a name)"} · {type?.name ?? "(a type)"} · {type ? `${type.name}'s defaults` : "defaults"} · from{" "}
              {from?.name ?? "(a connection)"}
            </p>
          </li>
        </ol>
        {created && from ? (
          <ReadScopeView client={client} connection={from.id} {...(again ? { design: again.id } : { designName: name.trim() })} />
        ) : (
          <div className="actions">
            <button type="button" className="primary" disabled={!ready} onClick={() => setCreated(true)}>
              {again ? "Choose what to read" : "Create"}
            </button>
          </div>
        )}
      </div>
    </main>
  );
}
