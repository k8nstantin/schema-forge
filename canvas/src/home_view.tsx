// Home (task SF-88, step 6; docs/canvas_perspectives.xml, "Entering the app"): the top bar with SchemaForge and
// + New schema; Working on, the designs by when they were last touched, newest first, each with its engine, version
// and flavor, its connection and its last read (a failed one saying where and why, with Read again); All schemas, every
// design, searchable by name and filtered by engine; and the way to Connections. It follows the bell: a ring for a
// design it does not list, or a design deleted, asks for the list again, so a design appears or goes without a reload.
// Standards and Pipelines are not shown until the rules and the pipelines exist.
import { useCallback, useEffect, useMemo, useRef, useState } from "react";

import { goTo } from "./app_pages.ts";
import type { Client, DesignSummary } from "./server_client.ts";

/** How many designs Working on shows. */
const WORKING_ON = 8;

/** A time as people read it. */
export function when(iso: string | null | undefined): string {
  if (!iso) return "";
  const t = new Date(iso);
  return Number.isNaN(t.getTime()) ? iso : t.toLocaleString();
}

function DesignLine({ d }: { d: DesignSummary }) {
  const failed = d.last_read?.outcome === "failed";
  return (
    <li className="design-line" data-design={d.name}>
      <button type="button" className="link-button design-name" onClick={() => goTo(`#/${d.id}/tables`)}>
        {d.name}
      </button>
      <span className="muted">
        {d.engine} {d.version} · {d.flavor}
        {d.connection ? ` · from ${d.connection.name}` : ""}
        {d.touched_at ? ` · ${when(d.touched_at)}` : ""}
      </span>
      {d.last_read?.outcome === "running" ? (
        <span className="state running">
          being read ·{" "}
          <button type="button" className="link-button" onClick={() => goTo(`#/read/${d.last_read?.read}`)}>
            watch it
          </button>
        </span>
      ) : null}
      {failed ? (
        <span className="state failed" data-testid="read-failed">
          <span aria-hidden="true">✕ </span>its read failed: {d.last_read?.error}{" "}
          <button type="button" className="secondary" onClick={() => goTo(`#/new/${d.id}`)}>
            Read again
          </button>
        </span>
      ) : null}
    </li>
  );
}

export function HomeView({ client }: { client: Client }) {
  const [designs, setDesigns] = useState<DesignSummary[] | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [query, setQuery] = useState("");
  const [engine, setEngine] = useState("");
  const listed = useRef<Set<string>>(new Set());

  const load = useCallback(() => {
    client
      .designs()
      .then((d) => {
        listed.current = new Set(d.map((x) => x.id));
        setDesigns(d);
        setError(null);
      })
      .catch((e: unknown) => setError(String(e)));
  }, [client]);

  useEffect(() => {
    load();
    return client.bell(
      (ring) => {
        if (ring.ring === "deleted" || (ring.ring === "committed" && !listed.current.has(ring.design))) load();
      },
      // when the bell connects, or comes back, the list may have changed meanwhile
      load,
    );
  }, [client, load]);

  const working = useMemo(
    () =>
      (designs ?? [])
        .filter((d) => d.touched_at)
        .sort((a, b) => (b.touched_at ?? "").localeCompare(a.touched_at ?? ""))
        .slice(0, WORKING_ON),
    [designs],
  );
  const engines = useMemo(() => [...new Set((designs ?? []).map((d) => d.engine))].sort(), [designs]);
  const all = useMemo(
    () =>
      (designs ?? []).filter(
        (d) => (!engine || d.engine === engine) && d.name.toLowerCase().includes(query.trim().toLowerCase()),
      ),
    [designs, engine, query],
  );

  return (
    <main className="home">
      <header className="topbar">
        <strong>SchemaForge</strong>
        <nav aria-label="The app">
          <button type="button" className="link-button" onClick={() => goTo("#/connections")}>
            Connections
          </button>
        </nav>
        <button type="button" className="primary push-right" onClick={() => goTo("#/new")}>
          + New schema
        </button>
      </header>
      {error ? <p className="error">{error}</p> : null}
      {designs === null ? <p className="muted pad">…</p> : null}
      {designs && designs.length === 0 ? (
        <section className="pad" data-testid="no-design">
          <h1>No schema yet</h1>
          <p className="muted">
            Add a connection to a database server, then make a new schema from it: <strong>+ New schema</strong>.
          </p>
        </section>
      ) : null}
      {designs && designs.length > 0 ? (
        <div className="home-columns">
          <section aria-labelledby="working-on">
            <h2 id="working-on">Working on</h2>
            <ul className="design-list" data-testid="working-on">
              {working.map((d) => (
                <DesignLine key={d.id} d={d} />
              ))}
            </ul>
          </section>
          <section aria-labelledby="all-schemas">
            <h2 id="all-schemas">All schemas</h2>
            <div className="toolbar flush">
              <input type="search" placeholder="search by name" aria-label="Search the schemas by name" value={query} onChange={(e) => setQuery(e.target.value)} />
              <select aria-label="Filter by engine" value={engine} onChange={(e) => setEngine(e.target.value)}>
                <option value="">every engine</option>
                {engines.map((e) => (
                  <option key={e} value={e}>
                    {e}
                  </option>
                ))}
              </select>
            </div>
            <ul className="design-list" data-testid="all-schemas">
              {all.map((d) => (
                <DesignLine key={d.id} d={d} />
              ))}
            </ul>
          </section>
        </div>
      ) : null}
    </main>
  );
}
