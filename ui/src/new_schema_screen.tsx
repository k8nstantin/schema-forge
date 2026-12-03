// New schema: "How do you want to start?", as the first cut's screen 04 draws it (docs/prototypes/
// ui_first_cut_screens_v2.html): from a live server, or from scratch. Each says what it does and what it waits for:
// extracting needs the engine's reader, building by hand the engine's writer (specs/tasks/SF-208-ui-phases.xml, later).
export function NewSchemaScreen() {
  return (
    <div className="welcome" style={{ maxWidth: 900 }}>
      <div className="col" style={{ gap: 6, alignItems: "center", textAlign: "center" }}>
        <h1 className="wh1" style={{ fontSize: 28 }}>How do you want to start?</h1>
        <p className="lead">Extract a schema from a live server, or start a clean one and build it by hand.</p>
      </div>
      <div className="wgrid two">
        <div className="wcard">
          <span className="wtitle">From a live server</span>
          <span className="soft">Connect to a running server and extract its schema: its databases, tables, views, keys and indexes. Read only: nothing on the server is changed.</span>
          <span className="flag f-off" style={{ marginTop: "auto", alignSelf: "flex-start" }}>comes with the engine's reader</span>
        </div>
        <div className="wcard">
          <span className="wtitle">From scratch</span>
          <span className="soft">Name an empty schema, pick its engine and version, and build its tables: columns, keys, foreign keys, indexes.</span>
          <span className="flag f-off" style={{ marginTop: "auto", alignSelf: "flex-start" }}>comes with the engine's writer</span>
        </div>
      </div>
      <a className="btn q s" href="#/" style={{ alignSelf: "center" }}>Back to Home</a>
    </div>
  );
}
