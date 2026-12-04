// The workspace, the first cut's screens 14 (Workspace: Tables), 21 (Empty schema) and 02 (Delete schema), and its
// command palette (⌘K), as docs/prototypes/ui_first_cut_screens_v2.html draws them (specs/tasks/SF-208-ui-phases.xml,
// step 4). Everything shown is the store's, from axon: the groups of kinds are the engine's (cortex.object_kinds), the
// notes are worked out from the keys the store holds. The telemetry parts (rows, storage, heat) are not drawn.
import { useEffect, useMemo, useRef, useState } from "react";
import { Connection, Found, Workspace, WorkspaceRow, del, get, saidOf } from "./api";
import { Topbar } from "./topbar";

const title = (group: string) => group.charAt(0).toUpperCase() + group.slice(1).replace(/_/g, " ");

function ago(iso: string): string {
  const s = Math.max(0, (Date.now() - new Date(iso).getTime()) / 1000);
  if (s < 60) return "just now";
  if (s < 3600) return `${Math.round(s / 60)}m ago`;
  if (s < 86400) return `${Math.round(s / 3600)}h ago`;
  return `${Math.round(s / 86400)}d ago`;
}

function keysOf(r: WorkspaceRow): string {
  const parts = [
    r.primary ? "PK" : "",
    r.foreign ? `${r.foreign} FK` : "",
    r.unique ? `${r.unique} UQ` : "",
    r.check ? `${r.check} CK` : "",
  ].filter(Boolean);
  return parts.length ? parts.join(" · ") : "no keys";
}

/** The row's structural notes, from the keys the store holds: a copy, a link outside, a cascade, who reaches it. */
function notesOf(r: WorkspaceRow): { text: string; cls: string } | null {
  if (r.copies.length) return { text: `❐ Identical structure copy of ${r.copies.join(", ")}`, cls: "badge warn" };
  const out = r.foreign_keys.find((k) => k.outside);
  if (out) return { text: `Links to ${out.to} (external schema)`, cls: "badge" };
  const cascade = r.foreign_keys.find((k) => k.on_delete === "cascade");
  if (cascade) return { text: `Cascades from ${cascade.to}.${cascade.to_columns} (ON DELETE CASCADE)`, cls: "badge" };
  if (r.referenced_by.length) return { text: `Referenced by ${r.referenced_by.join(", ")}`, cls: "badge" };
  if (r.triggers) return { text: `${r.triggers} trigger${r.triggers === 1 ? "" : "s"}`, cls: "badge" };
  return null;
}

function useWorkspace(id: string, group?: string) {
  const [w, setW] = useState<Workspace | null>(null);
  const [error, setError] = useState<string | null>(null);
  useEffect(() => {
    let live = true;
    get<Workspace>(`/api/designs/${encodeURIComponent(id)}/workspace${group ? `?group=${encodeURIComponent(group)}` : ""}`)
      .then((r) => live && setW(r))
      .catch((e: Error) => live && setError(saidOf(e)));
    return () => {
      live = false;
    };
  }, [id, group]);
  return { w, error };
}

/** The top bar every workspace screen shares: the schema, its version, its last read, and the schema's actions. */
function WorkspaceTopbar({ w, here }: { w: Workspace; here?: string }) {
  const id = w.design.id;
  const read = w.last_read;
  return (
    <Topbar
      crumbs={here ? [{ label: "Schemas", href: "#/" }, { label: w.design.name, href: `#/schema/${id}` }, { label: here }] : [{ label: "Schemas", href: "#/" }, { label: w.design.name }]}
      beside={
        <>
          <span className="chip engine"><span className="dot" />{w.design.engine} {read?.source_version ?? w.design.version}</span>
          {read?.connection && read.outcome === "stored" && (
            <a className="chip live" href={`#/schema/${id}/refresh`} title="Read it again from its source"><span className="dot" />{read.connection.name} · synced {ago(read.at)} · ↻ Refresh</a>
          )}
          {read && read.outcome === "failed" && <a className="chip crit" href={`#/read/${read.id}`}>Last read failed</a>}
        </>
      }
    >
      <a className="btn" href={`#/schema/${id}/map`}>🗺️ Schema Map</a>
      <a className="btn" href={`#/schema/${id}/sql`}>{"{ }"} Schema SQL</a>
      <a className="btn primary" href={`#/schema/${id}/build`}>+ New table</a>
    </Topbar>
  );
}

/** Screen 14, what a schema opens to; screen 21 when it holds nothing. */
export function WorkspaceScreen({ id }: { id: string }) {
  const { w, error } = useWorkspace(id);
  const [q, setQ] = useState("");
  const [filter, setFilter] = useState<"all" | "copy">("all");

  const rows = useMemo(() => {
    const needle = q.trim().toLowerCase();
    return (w?.rows ?? []).filter((r) => {
      if (filter === "copy" && r.copies.length === 0) return false;
      if (!needle) return true;
      return r.name.toLowerCase().includes(needle) || (notesOf(r)?.text.toLowerCase().includes(needle) ?? false);
    });
  }, [w, q, filter]);

  if (error) return <Frame><div className="banner crit">{error}</div></Frame>;
  if (!w) return <Frame><span className="muted">Opening the schema…</span></Frame>;
  const total = w.groups.reduce((n, g) => n + g.count, 0);
  if (total === 0) return <EmptyScreen w={w} />;
  const namespaces = new Set(w.rows.map((r) => r.namespace)).size;
  const copies = w.rows.filter((r) => r.copies.length).length;
  const noun = title(w.group).toLowerCase();
  return (
    <div className="frame">
      <WorkspaceTopbar w={w} />
      <div className="subbar">
        <div className="tabs">
          {w.groups.filter((g) => g.count > 0 || g.id === w.group).map((g) => (
            <a key={g.id} className={g.id === w.group ? "tab on" : "tab"} href={g.id === w.group ? `#/schema/${id}` : `#/schema/${id}/category/${g.id}`}>
              {title(g.id)} <span className="badge">{g.count}</span>
            </a>
          ))}
        </div>
        <div style={{ flex: 1 }} />
        <div className="input"><span>🔎</span><input type="text" value={q} onChange={(e) => setQ(e.target.value)} placeholder={`Filter ${w.rows.length} ${noun} by name or note…`} aria-label={`Filter ${noun}`} /></div>
        <div className="tabs">
          <button className={filter === "all" ? "tab on" : "tab"} onClick={() => setFilter("all")}>All ({w.rows.length})</button>
          {copies > 0 && <button className={filter === "copy" ? "tab on" : "tab"} onClick={() => setFilter("copy")}>Copies ({copies})</button>}
        </div>
      </div>
      <div className="body">
        <table className="list">
          <thead>
            <tr><th>{title(w.group).replace(/s$/, "")}</th><th>Engine &amp; Collation</th><th className="num">Cols</th><th>Keys &amp; Links</th><th>Structural Notes</th></tr>
          </thead>
          <tbody>
            {rows.map((r) => {
              const note = notesOf(r);
              return (
                <tr key={r.id} style={{ cursor: "pointer" }} onClick={() => (window.location.hash = `#/schema/${id}/table/${r.id}`)}>
                  <td className="mono"><b>{namespaces > 1 ? `${r.namespace}.${r.name}` : r.name}</b></td>
                  <td className="mono muted" style={{ fontSize: 12 }} title="the table's storage engine and collation are kept with the engine's details (plan step 5)">not read yet</td>
                  <td className="num">{r.columns}</td>
                  <td><span className="badge fk">{keysOf(r)}</span></td>
                  <td>{note && <span className={note.cls}>{note.text}</span>}</td>
                </tr>
              );
            })}
          </tbody>
        </table>
        {rows.length === 0 && <span className="muted">No {noun} match “{q}”.</span>}
      </div>
    </div>
  );
}

function Frame({ children }: { children: React.ReactNode }) {
  return (
    <div className="frame">
      <Topbar crumbs={[{ label: "Schemas", href: "#/" }, { label: "…" }]} />
      <div className="body">{children}</div>
    </div>
  );
}

/** Screen 21: a schema that holds nothing yet. */
function EmptyScreen({ w }: { w: Workspace }) {
  const id = w.design.id;
  return (
    <div className="frame">
      <WorkspaceTopbar w={w} />
      <div className="body" style={{ alignItems: "center", justifyContent: "center", textAlign: "center", minHeight: 440 }}>
        <div style={{ width: 64, height: 64, borderRadius: 16, background: "var(--accent-soft)", color: "var(--accent)", display: "flex", alignItems: "center", justifyContent: "center", fontSize: 28 }}>✨</div>
        <h2><code>{w.design.name}</code> has no tables yet</h2>
        <p style={{ maxWidth: 460, color: "var(--muted)", margin: 0 }}>
          Create your first table using the visual column &amp; constraint grid, with live <code>CREATE TABLE</code> SQL preview as you type.
        </p>
        <div style={{ display: "flex", gap: 10, marginTop: 8 }}>
          <a className="btn primary" href={`#/schema/${id}/build`}>+ Create first table</a>
          <a className="btn" href={`#/schema/${id}/sql`}>Preview empty DDL</a>
        </div>
      </div>
    </div>
  );
}

/** Screen 02: the schema removed from the store; the live server is never touched. */
export function DeleteScreen({ id }: { id: string }) {
  const { w, error } = useWorkspace(id);
  const [conn, setConn] = useState<Connection | null>(null);
  const [busy, setBusy] = useState(false);
  const [failed, setFailed] = useState<string | null>(null);

  useEffect(() => {
    let live = true;
    const cid = w?.last_read?.connection?.id;
    if (cid) {
      get<Connection[]>("/api/connections")
        .then((all) => live && setConn(all.find((c) => c.id === cid) ?? null))
        .catch(() => undefined);
    }
    return () => {
      live = false;
    };
  }, [w]);

  async function remove() {
    setBusy(true);
    setFailed(null);
    try {
      await del(`/api/designs/${encodeURIComponent(id)}`);
      window.location.hash = "#/";
    } catch (e) {
      setFailed(saidOf(e as Error));
      setBusy(false);
    }
  }

  const name = w?.design.name ?? "…";
  const holds = (w?.groups ?? []).filter((g) => g.count > 0).map((g) => `${g.count} ${g.count === 1 ? g.id.replace(/s$/, "") : g.id}`.replace(/_/g, " "));
  return (
    <div className="frame">
      <Topbar crumbs={[{ label: "Schemas", href: "#/" }, { label: `Delete ${name}` }]} />
      <div className="modal-scrim">
        <div className="modal" role="dialog" aria-label={`Delete ${name}`}>
          <div style={{ display: "flex", alignItems: "center", gap: 10 }}>
            <span className="badge crit" style={{ padding: "5px 9px", fontSize: 12 }}>🗑️ Local Store Removal</span>
            <h2>Delete local schema “{name}”?</h2>
          </div>
          {error && <div className="banner crit">{error}</div>}
          <p style={{ margin: 0, color: "var(--ink-2)" }}>
            This removes the {w?.last_read ? "extracted snapshot" : "schema"} of <b>{name}</b>{holds.length ? ` (${holds.join(", ")})` : ""} from your local SchemaForge workspace.
          </p>
          <div className="banner ok">
            <span>🛡️</span>
            <div>
              {conn ? (
                <><b>Live database is 100% safe:</b> The source database on <code>{conn.name} ({conn.points_to})</code> is <b>never modified</b> by SchemaForge. You can re-extract it at any time.</>
              ) : (
                <><b>No live database is touched:</b> SchemaForge reads its sources and never modifies them.</>
              )}
            </div>
          </div>
          {failed && <div className="banner crit">{failed}</div>}
          <div style={{ display: "flex", justifyContent: "flex-end", gap: 8, paddingTop: 6 }}>
            <a className="btn" href="#/">Cancel</a>
            <button className="btn danger" disabled={busy || !w} onClick={() => void remove()}>Delete from SchemaForge</button>
          </div>
        </div>
      </div>
    </div>
  );
}

type Item = { label: string; badge: string; where: string; go: string };

const ACTIONS: Item[] = [
  { label: "Schemas", badge: "Screen", where: "", go: "#/" },
  { label: "New schema", badge: "Action", where: "", go: "#/new" },
  { label: "Connections", badge: "Screen", where: "", go: "#/connections" },
  { label: "Add connection", badge: "Action", where: "", go: "#/connections/new" },
];

/** The command palette: ⌘K (or Ctrl+K) anywhere, any schema, object or column by name, Enter opens it. */
export function CommandPalette() {
  const [open, setOpen] = useState(false);
  const [q, setQ] = useState("");
  const [found, setFound] = useState<Found[]>([]);
  const [at, setAt] = useState(0);
  const input = useRef<HTMLInputElement>(null);

  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if ((e.metaKey || e.ctrlKey) && e.key.toLowerCase() === "k") {
        e.preventDefault();
        setOpen(true);
        setQ("");
        setAt(0);
      } else if (e.key === "Escape") {
        setOpen(false);
      }
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, []);

  useEffect(() => {
    if (open) window.setTimeout(() => input.current?.focus(), 20);
  }, [open]);

  useEffect(() => {
    if (!open || !q.trim()) {
      setFound([]);
      return;
    }
    let live = true;
    const t = window.setTimeout(() => {
      get<Found[]>(`/api/find?q=${encodeURIComponent(q.trim())}`)
        .then((r) => live && setFound(r))
        .catch(() => live && setFound([]));
    }, 150);
    return () => {
      live = false;
      window.clearTimeout(t);
    };
  }, [q, open]);

  const needle = q.trim().toLowerCase();
  const items: Item[] = [
    ...ACTIONS.filter((a) => !needle || a.label.toLowerCase().includes(needle)),
    ...found.map((f) => ({
      label: f.label,
      badge: f.kind_name,
      where: f.kind === "schema" ? "" : f.design.name,
      // an object with columns (a column's own) opens its page; one without, its group's
      go: !f.object ? `#/schema/${f.design.id}` : f.has_columns ? `#/schema/${f.design.id}/table/${f.object}` : `#/schema/${f.design.id}/category/${f.group}`,
    })),
  ].slice(0, 14);

  function run(i: Item | undefined) {
    if (!i) return;
    setOpen(false);
    window.location.hash = i.go;
  }

  if (!open) return null;
  return (
    <div className="cmd-backdrop" onClick={(e) => e.target === e.currentTarget && setOpen(false)}>
      <div className="cmd-box" role="dialog" aria-label="Find">
        <div className="cmd-input-wrap">
          <span>🔎</span>
          <input
            ref={input}
            type="text"
            value={q}
            placeholder="Jump to any schema, table (orders, sales), column, or action…"
            onChange={(e) => {
              setQ(e.target.value);
              setAt(0);
            }}
            onKeyDown={(e) => {
              if (e.key === "ArrowDown") { e.preventDefault(); setAt((a) => Math.min(a + 1, items.length - 1)); }
              else if (e.key === "ArrowUp") { e.preventDefault(); setAt((a) => Math.max(a - 1, 0)); }
              else if (e.key === "Enter") { e.preventDefault(); run(items[at]); }
            }}
          />
          <kbd>ESC</kbd>
        </div>
        <div className="cmd-list">
          {items.map((i, n) => (
            <div key={`${i.go}-${n}`} className={n === at ? "cmd-item selected" : "cmd-item"} onMouseEnter={() => setAt(n)} onClick={() => run(i)}>
              <span>{i.label}{i.where && <span className="muted"> · {i.where}</span>}</span>
              <span className="badge">{i.badge}</span>
            </div>
          ))}
          {needle && items.length === 0 && <div className="cmd-item">Nothing named “{q}”</div>}
        </div>
      </div>
    </div>
  );
}
