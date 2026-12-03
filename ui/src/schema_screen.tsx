// A schema opened from Home: its databases, and every object in each by kind (in the engine's order) with its columns
// counted, filtered by name; all from axon's /api/designs/{id}/objects (specs/tasks/SF-208-ui-phases.xml, step 1).
// A table's own page (its dossier) comes in step 3.
import { useEffect, useMemo, useState } from "react";
import { Design, Engine, ObjectRow, get } from "./api";
import { MakeUp, colourOf } from "./home_screen";

const n = (v: number) => v.toLocaleString("en-US");

export function SchemaScreen({ id }: { id: string }) {
  const [engines, setEngines] = useState<Engine[]>([]);
  const [design, setDesign] = useState<Design | null>(null);
  const [objects, setObjects] = useState<ObjectRow[] | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [filter, setFilter] = useState("");

  useEffect(() => {
    let live = true;
    setObjects(null);
    setError(null);
    Promise.all([get<Engine[]>("/api/engines"), get<Design[]>("/api/designs"), get<ObjectRow[]>(`/api/designs/${encodeURIComponent(id)}/objects`)])
      .then(([e, ds, objs]) => {
        if (live) {
          setEngines(e);
          setDesign(ds.find((d) => d.id === id) ?? null);
          setObjects(objs);
        }
      })
      .catch((err: Error) => live && setError(err.message));
    return () => {
      live = false;
    };
  }, [id]);

  // the server's order kept (namespace, kind, name): grouped by namespace as it comes
  const groups = useMemo(() => {
    const f = filter.trim().toLowerCase();
    const out: { namespace: string; rows: ObjectRow[] }[] = [];
    for (const o of objects ?? []) {
      if (f && !o.name.toLowerCase().includes(f)) continue;
      const last = out[out.length - 1];
      if (last && last.namespace === o.namespace) last.rows.push(o);
      else out.push({ namespace: o.namespace, rows: [o] });
    }
    return out;
  }, [objects, filter]);

  if (error) return <div className="err">This schema could not be opened: {error}</div>;
  if (!objects || !design) return <span className="small muted">Opening the schema…</span>;
  const shown = groups.reduce((s, g) => s + g.rows.length, 0);

  return (
    <div className="col" style={{ gap: 16 }}>
      <div className="row" style={{ justifyContent: "space-between", alignItems: "center" }}>
        <div className="row" style={{ gap: 10 }}>
          <h2 className="mono" style={{ fontSize: 26 }}>{design.name}</h2>
          <span className="kindtag">{design.version.name} · {n(design.namespaces)} {design.namespaces === 1 ? "database" : "databases"}</span>
        </div>
        <input className="filter" placeholder="Filter by name" value={filter} onChange={(e) => setFilter(e.target.value)} aria-label="Filter objects by name" />
      </div>
      <div className="col" style={{ gap: 6 }}>
        <MakeUp d={design} engines={engines} height={10} />
        <div className="legend">
          {design.kinds.map((k) => (
            <span key={k.kind}><span className="sw" style={{ background: colourOf(engines, design.engine.id, k.kind) }} />{k.name} <b className="mono" style={{ color: "var(--ink)" }}>{n(k.count)}</b></span>
          ))}
          <span style={{ marginLeft: "auto" }}>{filter ? `${n(shown)} of ${n(objects.length)} shown` : `${n(objects.length)} objects`}</span>
        </div>
      </div>
      {groups.length === 0 && <span className="small muted">No object's name holds “{filter}”.</span>}
      {groups.map((g) => (
        <div key={g.namespace} className="col" style={{ gap: 6 }}>
          <h3><span className="mono">{g.namespace}</span> <span className="xs muted">{n(g.rows.length)}</span></h3>
          <div className="list">
            {g.rows.map((o) => (
              <div key={`${o.kind}/${o.name}`} className="li" style={{ gridTemplateColumns: "12px minmax(0,1fr) auto auto" }}>
                <span className="sw" style={{ background: colourOf(engines, design.engine.id, o.kind) }} />
                <span className="mono">{o.name}</span>
                <span className="xs muted">{o.kind_name}</span>
                <span className="xs muted">{n(o.columns)} {o.columns === 1 ? "column" : "columns"}</span>
              </div>
            ))}
          </div>
        </div>
      ))}
    </div>
  );
}
