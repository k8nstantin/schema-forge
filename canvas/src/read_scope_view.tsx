// The choice (task SF-88, step 7; docs/live-mysql.xml, "What to read: the person chooses"; decision read-scope):
// Everything, or Choose. Choose opens the kinds (the engine's for the server's version, all ticked) and the objects (by
// database, then by object, from the inventory, searchable, or a name or a pattern), each all until changed. A trigger
// ticked ticks its table. For each chosen object, what it needs, listed with why, each with a tick and one for all, all
// ticked to start; one left out says what that means; a table left out says its triggers go with it. How many
// connections at once (four by default, the gentle read). Read starts it and goes to the read screen.
import { useEffect, useMemo, useState } from "react";

import { goTo } from "./app_pages.ts";
import type { Client, Inventory, InventoryObject, NewRead } from "./server_client.ts";

type Need = InventoryObject["needs"][number];

/** An object's key in the choice: its kind, namespace and name. */
function keyOf(o: { kind: string; namespace?: string | null; name: string }): string {
  return `${o.kind}\u0000${o.namespace ?? ""}\u0000${o.name}`;
}

/** The part of a kind's id after its engine (`mysql/table` is a table), for words. */
function kindWord(kind: string): string {
  return kind.split("/").pop() ?? kind;
}

/** A pattern added by hand: a LIKE pattern of names in a namespace (or the source itself). */
interface Pattern {
  namespace: string;
  pattern: string;
}

export function ReadScopeView({
  client,
  connection,
  designName,
  design,
}: {
  client: Client;
  connection: string;
  /** A new design's name; or `design`, a design that holds nothing, read again. */
  designName?: string;
  design?: string;
}) {
  const [inventory, setInventory] = useState<Inventory | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [everything, setEverything] = useState(true);
  const [kinds, setKinds] = useState<Set<string>>(new Set());
  const [chosen, setChosen] = useState<Set<string>>(new Set());
  const [leftOut, setLeftOut] = useState<Set<string>>(new Set());
  const [patterns, setPatterns] = useState<Pattern[]>([]);
  const [patternDraft, setPatternDraft] = useState<Pattern>({ namespace: "", pattern: "" });
  const [query, setQuery] = useState("");
  const [connections, setConnections] = useState(4);
  const [starting, setStarting] = useState(false);

  useEffect(() => {
    client
      .inventory(connection)
      .then((inv) => {
        setInventory(inv);
        setKinds(new Set(inv.kinds.map((k) => k.id)));
      })
      .catch((e: unknown) => setError(String(e)));
  }, [client, connection]);

  const objects = useMemo(() => new Map((inventory?.objects ?? []).map((o) => [keyOf(o), o])), [inventory]);
  const byNamespace = useMemo(() => {
    const groups = new Map<string, InventoryObject[]>();
    const q = query.trim().toLowerCase();
    for (const o of inventory?.objects ?? []) {
      if (!kinds.has(o.kind) || (q && !o.name.toLowerCase().includes(q))) continue;
      const ns = o.namespace ?? "";
      groups.set(ns, [...(groups.get(ns) ?? []), o]);
    }
    return groups;
  }, [inventory, kinds, query]);
  const kindName = useMemo(() => new Map((inventory?.kinds ?? []).map((k) => [k.id, k.name])), [inventory]);

  /** The table that owns a trigger, by its key. */
  const parentKey = (o: InventoryObject): string | null => {
    if (!o.parent) return null;
    const parent = [...objects.values()].find((p) => p.namespace === o.namespace && p.name === o.parent && !p.parent);
    return parent ? keyOf(parent) : null;
  };

  const toggle = (o: InventoryObject, on: boolean) =>
    setChosen((s) => {
      const next = new Set(s);
      if (on) {
        next.add(keyOf(o));
        const p = parentKey(o);
        if (p) next.add(p);
      } else next.delete(keyOf(o));
      return next;
    });

  /** The needs of every chosen object, each once, with the objects that need it. */
  const needs = useMemo(() => {
    const all = new Map<string, { need: Need; by: string[] }>();
    for (const k of chosen) {
      const o = objects.get(k);
      for (const n of o?.needs ?? []) {
        const nk = keyOf(n);
        if (chosen.has(nk)) continue;
        const entry = all.get(nk) ?? { need: n, by: [] };
        entry.by.push(`${o?.name}: ${n.why}`);
        all.set(nk, entry);
      }
    }
    return all;
  }, [chosen, objects]);

  /** How many triggers each table owns, by the table's namespace and name: a table left out takes them out too. Worked
   * out once per inventory, never per object drawn. */
  const triggerCounts = useMemo(() => {
    const counts = new Map<string, number>();
    for (const t of inventory?.objects ?? []) {
      if (!t.parent) continue;
      const k = `${t.namespace ?? ""}\u0000${t.parent}`;
      counts.set(k, (counts.get(k) ?? 0) + 1);
    }
    return counts;
  }, [inventory]);
  const triggersOf = (table: InventoryObject) => triggerCounts.get(`${table.namespace ?? ""}\u0000${table.name}`) ?? 0;

  const read = async () => {
    setStarting(true);
    setError(null);
    try {
      const picked: NewRead["objects"] = [];
      const kindsSent = new Set(kinds);
      if (!everything) {
        for (const k of chosen) {
          const o = objects.get(k);
          if (o) picked.push({ kind: o.kind, namespace: o.namespace ?? null, name: o.name, pattern: null });
        }
        for (const [nk, { need }] of needs) {
          if (leftOut.has(nk)) continue;
          picked.push({ kind: need.kind, namespace: need.namespace ?? null, name: need.name, pattern: null });
          kindsSent.add(need.kind);
        }
        for (const p of patterns) picked.push({ kind: null, namespace: p.namespace || null, name: null, pattern: p.pattern });
      }
      const allKinds = inventory ? inventory.kinds.every((k) => kindsSent.has(k.id)) : true;
      const started = await client.startRead({
        design_name: design ? null : (designName ?? null),
        design: design ?? null,
        connection,
        everything,
        kinds: everything || allKinds ? [] : [...kindsSent],
        objects: everything ? [] : picked,
        connections,
      });
      goTo(`#/read/${started.read}`);
    } catch (e) {
      setError(e instanceof Error ? e.message : String(e));
      setStarting(false);
    }
  };

  if (error && !inventory) return <p className="error">{error}</p>;
  if (!inventory) return <p className="muted">Reading what the server holds…</p>;

  return (
    <section className="read-choice" aria-label="What to read">
      <fieldset className="choice">
        <legend>What to read</legend>
        <label>
          <input type="radio" name="what" checked={everything} onChange={() => setEverything(true)} /> Everything:{" "}
          {inventory.objects.length} objects of {inventory.namespaces.length} databases
        </label>
        <label>
          <input type="radio" name="what" checked={!everything} onChange={() => setEverything(false)} /> Choose
        </label>
      </fieldset>
      {!everything ? (
        <>
          <fieldset className="kinds">
            <legend>Kinds</legend>
            {inventory.kinds.map((k) => (
              <label key={k.id}>
                <input
                  type="checkbox"
                  checked={kinds.has(k.id)}
                  onChange={(e) =>
                    setKinds((s) => {
                      const next = new Set(s);
                      if (e.target.checked) next.add(k.id);
                      else next.delete(k.id);
                      return next;
                    })
                  }
                />{" "}
                {k.name}
              </label>
            ))}
          </fieldset>
          <div className="toolbar flush">
            <input type="search" placeholder="search the objects" aria-label="Search the objects" value={query} onChange={(e) => setQuery(e.target.value)} />
            <span className="muted">{chosen.size === 0 && patterns.length === 0 ? "every object of the kinds ticked, until you tick some" : `${chosen.size} ticked`}</span>
          </div>
          <div className="objects" data-testid="objects">
            {[...byNamespace.entries()].map(([ns, list]) => (
              <details key={ns} open={byNamespace.size <= 3 || query !== ""}>
                <summary>
                  <strong>{ns || "the server itself"}</strong> <span className="muted">{list.length}</span>
                </summary>
                <ul>
                  {list.map((o) => {
                    const triggers = o.parent ? 0 : triggersOf(o);
                    return (
                      <li key={keyOf(o)} data-object={o.name} data-kind={kindWord(o.kind)}>
                        <label>
                          <input type="checkbox" checked={chosen.has(keyOf(o))} onChange={(e) => toggle(o, e.target.checked)} /> {o.name}{" "}
                          <span className="badge">{kindName.get(o.kind) ?? kindWord(o.kind)}</span>
                        </label>
                        {o.parent ? <span className="muted"> on {o.parent}, ticked with it</span> : null}
                        {triggers > 0 && chosen.size > 0 && !chosen.has(keyOf(o)) ? (
                          <span className="muted"> left out: its {triggers} trigger{triggers === 1 ? "" : "s"} go with it</span>
                        ) : null}
                      </li>
                    );
                  })}
                </ul>
              </details>
            ))}
          </div>
          <div className="toolbar flush" aria-label="A name or a pattern">
            <select aria-label="The database of the pattern" value={patternDraft.namespace} onChange={(e) => setPatternDraft({ ...patternDraft, namespace: e.target.value })}>
              <option value="">the server itself</option>
              {inventory.namespaces.map((n) => (
                <option key={n} value={n}>
                  {n}
                </option>
              ))}
            </select>
            <input aria-label="A name or a pattern" placeholder="orders, or order_% (a whole database: %)" value={patternDraft.pattern} onChange={(e) => setPatternDraft({ ...patternDraft, pattern: e.target.value })} />
            <button
              type="button"
              className="secondary"
              disabled={patternDraft.pattern.trim() === ""}
              onClick={() => {
                setPatterns((p) => [...p, { namespace: patternDraft.namespace, pattern: patternDraft.pattern.trim() }]);
                setPatternDraft({ ...patternDraft, pattern: "" });
              }}
            >
              Add
            </button>
            {patterns.map((p, i) => (
              <span key={`${p.namespace}.${p.pattern}.${i}`} className="badge">
                {p.namespace || "server"} · {p.pattern}{" "}
                <button type="button" className="link-button" aria-label="Remove the pattern" onClick={() => setPatterns((all) => all.filter((_, j) => j !== i))}>
                  ✕
                </button>
              </span>
            ))}
          </div>
          {needs.size > 0 ? (
            <section className="needs" aria-label="What the chosen objects need" data-testid="needs">
              <h3>
                What they need{" "}
                <label className="muted">
                  <input
                    type="checkbox"
                    checked={leftOut.size === 0}
                    onChange={(e) => setLeftOut(e.target.checked ? new Set() : new Set(needs.keys()))}
                  />{" "}
                  all
                </label>
              </h3>
              <ul>
                {[...needs.entries()].map(([nk, { need, by }]) => (
                  <li key={nk} data-need={need.name}>
                    <label>
                      <input
                        type="checkbox"
                        checked={!leftOut.has(nk)}
                        onChange={(e) =>
                          setLeftOut((s) => {
                            const next = new Set(s);
                            if (e.target.checked) next.delete(nk);
                            else next.add(nk);
                            return next;
                          })
                        }
                      />{" "}
                      {need.namespace ? `${need.namespace}.` : ""}
                      {need.name} <span className="badge">{kindName.get(need.kind) ?? kindWord(need.kind)}</span>
                    </label>
                    <span className="muted"> {by.join("; ")}</span>
                    {leftOut.has(nk) ? (
                      <span className="left-out">
                        {need.keeps_by_name
                          ? " left out: kept by its name, not in the design"
                          : " left out: its body names it, and it is shown by name as it already is"}
                      </span>
                    ) : null}
                  </li>
                ))}
              </ul>
            </section>
          ) : null}
        </>
      ) : null}
      <div className="actions">
        <label>
          Connections at once{" "}
          <input type="number" min={1} max={16} aria-label="Connections at once" value={connections} onChange={(e) => setConnections(Math.max(1, Number(e.target.value) || 1))} />
        </label>
        <span className="muted">four by default; one is the gentlest on the server</span>
        <button type="button" className="primary" disabled={starting} onClick={() => void read()}>
          Read
        </button>
      </div>
      {error ? <p className="error">{error}</p> : null}
    </section>
  );
}
