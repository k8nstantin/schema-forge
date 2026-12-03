// New schema, the first cut's screen 04, exactly (docs/prototypes/ui_first_cut_screens_v2.html, #s-new): "How do you
// want to start?", from a database or from scratch. Its words name no engine (the design's "a running MySQL server"
// is "a running server" here: the engines come from the store). Each card goes to its next screen; both are built
// after the engine's reader and writer, and say so.
import { Topbar } from "./topbar";

export function NewSchemaScreen() {
  return (
    <div className="frame">
      <Topbar crumbs={[{ label: "Schemas", href: "#/" }, { label: "New schema" }]}>
        <a className="btn" href="#/">Cancel</a>
      </Topbar>
      <div className="body" style={{ maxWidth: 900, margin: "28px auto", width: "100%" }}>
        <div style={{ textAlign: "center", marginBottom: 10 }}>
          <h2 style={{ fontSize: 24 }}>How do you want to start?</h2>
          <p style={{ color: "var(--muted)", margin: "6px 0 0" }}>Choose a live database to reverse-engineer or start with a clean canvas.</p>
        </div>
        <div className="cards" style={{ gridTemplateColumns: "1fr 1fr" }}>
          <a className="card clickable" href="#/source" style={{ borderWidth: 2 }}>
            <span className="chip engine" style={{ alignSelf: "flex-start" }}><span className="dot" />Reverse Engineer Live DB</span>
            <h3 style={{ fontSize: 19 }}>🔌 From a database</h3>
            <p style={{ margin: 0, color: "var(--ink-2)" }}>Connect to a running server and extract its complete schema graph, definitions, and optional telemetry.</p>
            <div style={{ display: "flex", flexWrap: "wrap", gap: 6, marginTop: 4 }}>
              <span className="badge fk">Tables &amp; FKs</span>
              <span className="badge uq">Views &amp; Routines</span>
              <span className="badge pk">Triggers &amp; Events</span>
            </div>
            <div className="foot"><span>Read-only safe extraction</span><span className="btn primary">Continue →</span></div>
          </a>
          <a className="card clickable" href="#/scratch" style={{ borderWidth: 2 }}>
            <span className="chip accent" style={{ alignSelf: "flex-start" }}>✏️ Greenfield Authoring</span>
            <h3 style={{ fontSize: 19 }}>✨ From scratch</h3>
            <p style={{ margin: 0, color: "var(--ink-2)" }}>Name an empty schema, pick your target dialect &amp; collation, and build tables visually with live SQL DDL preview.</p>
            <div style={{ display: "flex", flexWrap: "wrap", gap: 6, marginTop: 4 }}>
              <span className="badge">Visual Column Grid</span>
              <span className="badge">FK Builder</span>
              <span className="badge">Instant DDL Export</span>
            </div>
            <div className="foot"><span>No database connection needed</span><span className="btn">Start blank →</span></div>
          </a>
        </div>
      </div>
    </div>
  );
}
