// The app as the first cut draws it (docs/prototypes/ui_first_cut_screens_v2.html): one frame, its top bar (the SF
// mark, where you are, each screen's own actions), the screen below. Places by the address: #/ (Schemas, screen 01),
// #/new (New schema, screen 04), #/schema/<id> (a schema opened), #/connections (screen 11), #/connections/new
// (screen 12), #/connections/<id>/test (screen 13), #/source (screen 06), #/source/<connection> (screens 07 and 10);
// the extract itself (screens 08 and 09) is Sonar's and comes with it. A place not built yet says so plainly
// (specs/tasks/SF-208-ui-phases.xml, rule no-fake-data).
import { useEffect, useState } from "react";
import { AddConnectionScreen, ConnectionsScreen, TestConnectionScreen } from "./connections_screen";
import { ChooseScreen, SourceScreen } from "./extract_screens";
import { HomeScreen } from "./home_screen";
import { NewSchemaScreen } from "./new_schema_screen";
import { CommandPalette, DeleteScreen, WorkspaceScreen } from "./workspace_screens";
import { Topbar } from "./topbar";

// what each place not built yet is, and what it waits for
const NOT_BUILT: Record<string, string> = {
  edit: "Editing a connection comes with step 9 of the plan.",
  scratch: "A schema from scratch, its tables built by hand, comes with step 9 of the plan (the engine's writer).",
  sql: "A schema's SQL comes with step 7 of the plan (the engine's writer).",
  map: "A schema's map comes with step 6 of the plan.",
  table: "A table's links and columns come with step 6 of the plan.",
  category: "Views, routines, triggers and events, each with what the engine keeps of it, come with step 5 of the plan.",
  refresh: "Refreshing a schema from its source comes with step 8 of the plan.",
  build: "Building a table comes with step 9 of the plan.",
  sonar: "Extracting a schema from a database is Sonar's: probe, list, a paced read, populate and the check against the source (docs/reading_a_source.xml). Sonar is being built.",
};

function NotBuilt({ what }: { what: string }) {
  return (
    <div className="frame">
      <Topbar crumbs={[{ label: "Schemas", href: "#/" }, { label: "Not built yet" }]} />
      <div className="body">
        <div className="banner">{NOT_BUILT[what] ?? "This screen comes in its own step of the plan."}</div>
        <a className="btn" href="#/" style={{ alignSelf: "flex-start" }}>Back to Schemas</a>
      </div>
    </div>
  );
}

function route(): string[] {
  return window.location.hash.replace(/^#\/?/, "").split("/").filter(Boolean);
}

export function App() {
  const [path, setPath] = useState<string[]>(route);

  useEffect(() => {
    const onHash = () => setPath(route());
    window.addEventListener("hashchange", onHash);
    return () => window.removeEventListener("hashchange", onHash);
  }, []);

  return (
    <main className="page">
      {screen(path)}
      <CommandPalette />
    </main>
  );
}

function screen([place, id, sub]: string[]) {
  if (!place) return <HomeScreen />;
  if (place === "new") return <NewSchemaScreen />;
  if (place === "schema" && id && !sub) return <WorkspaceScreen key={id} id={id} />;
  if (place === "schema" && id && sub === "delete") return <DeleteScreen key={id} id={id} />;
  if (place === "connections" && !id) return <ConnectionsScreen />;
  if (place === "connections" && id === "new") return <AddConnectionScreen />;
  if (place === "connections" && id && sub === "test") return <TestConnectionScreen key={id} id={id} />;
  if (place === "source" && !id) return <SourceScreen />;
  if (place === "source" && id && !sub) return <ChooseScreen key={id} id={id} />;
  return <NotBuilt what={place === "schema" || place === "connections" ? sub ?? "" : place} />;
}
