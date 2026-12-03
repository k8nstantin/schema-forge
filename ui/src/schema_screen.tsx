// A schema opened from Schemas, in the first cut's frame, top bar and list (docs/prototypes/ui_first_cut_screens_v2.html):
// its databases, and every object in each by kind (in the engine's order) with its columns counted, filtered by name;
// all from axon's /api/designs/{id}/objects. A table's own page (its dossier) comes in its own step.
import { useEffect, useMemo, useState } from "react";
import { Design, Engine, ObjectRow, get } from "./api";
import { colourOf, counted } from "./home_screen";
import { Topbar } from "./topbar";

const n = (v: number) => v.toLocaleString("en-US");

export function SchemaScreen({ id }: { id: string }) {
  const [engines, setEngines] = useState<Engine[]>([]);
  const [design, setDesign] = useState<Design | null>(null);
  const [objects, setObjects] = useState<ObjectRow[] | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [filter, setFilter] = useState("");

  useEffect(() => {
    let live = true;
    setDesign(null);
    setObjects(null);
    setError(null);
    Promise.all([get<Engine[]>("/api/engines"), get<Design[]>("/api/designs"), get<ObjectRow[]>(`/api/designs/${encodeURIComponent(id)}/objects`)])
      .then(([e, ds, objs]) => {
        if (!live) return;
        const d = ds.find((x) => x.id === id);
        if (!d) {
          setError("this schema is no longer in the store");
          return;
        }
        setEngines(e);
        setDesign(d);
        setObjects(objs);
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

  const shown = groups.reduce((s, g) => s + g.rows.length, 0);

  return (
    <div className="frame">
      <Topbar crumbs={[{ label: "Schemas", href: "#/" }, { label: design?.name ?? "…" }]}>
        {design && <span className="chip engine"><span className="dot" />{design.version.name}</span>}
      </Topbar>
      {design && objects && (
        <div className="subbar">
          <div className="input">
            <span aria-hidden="true">🔎</span>
            <input type="text" placeholder="Filter by name..." value={filter} onChange={(e) => setFilter(e.target.value)} aria-label="Filter objects by name" />
          </div>
          <span className="muted" style={{ fontSize: 12.5 }}>
            {design.kinds.map((k) => `${n(k.count)} ${counted(k.count, k.name)}`).join(" · ")} · {n(design.namespaces)} {design.namespaces === 1 ? "database" : "databases"}
            {filter ? ` · ${n(shown)} of ${n(objects.length)} shown` : ""}
          </span>
        </div>
      )}
      <div className="body">
        {error && <div className="banner crit">This schema could not be opened: {error}</div>}
        {!error && (!design || !objects) && <span className="muted">Opening the schema…</span>}
        {design && objects && groups.length === 0 && <span className="muted">No object's name holds “{filter}”.</span>}
        {design && groups.map((g) => (
          <div key={g.namespace} style={{ display: "flex", flexDirection: "column", gap: 8 }}>
            <h3 style={{ fontSize: 15 }}><span className="mono" style={{ fontSize: 14 }}>{g.namespace}</span> <span className="badge">{n(g.rows.length)}</span></h3>
            <table className="list">
              <colgroup><col style={{ width: "60%" }} /><col style={{ width: "25%" }} /><col style={{ width: "15%" }} /></colgroup>
              <thead><tr><th>Name</th><th>Kind</th><th className="num">Columns</th></tr></thead>
              <tbody>
                {g.rows.map((o) => (
                  <tr key={`${o.kind}/${o.name}`}>
                    <td className="mono"><span className="sw" style={{ background: colourOf(engines, design.engine.id, o.kind), marginRight: 8 }} />{o.name}</td>
                    <td>{o.kind_name}</td>
                    <td className="num">{n(o.columns)}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        ))}
      </div>
    </div>
  );
}
