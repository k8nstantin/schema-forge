// The shell, as the design draws it: the rail (Home, Schema, Map, Sources, Find, Running) and the top bar (where you
// are, the search with ⌘K). A place not built yet says so plainly (specs/tasks/SF-208-ui-phases.xml, rule
// no-fake-data); each screen arrives in its own step.
import { useEffect, useState } from "react";
import { HomeScreen } from "./home_screen";
import { Icons } from "./icons";
import { NewSchemaScreen } from "./new_schema_screen";
import { SchemaScreen } from "./schema_screen";

// light or dark follows the viewer's system, as the design's app does (it has no switch of its own)
type Place = "home" | "schema" | "map" | "conn" | "search" | "bell" | "new" | "extract";

// what each place not built yet is, and what it waits for (specs/tasks/SF-208-ui-phases.xml)
const COMES: Partial<Record<Place, string>> = {
  schema: "Open a schema from Home: each one there opens on its own page.",
  extract: "Extracting a schema from a live server, choosing what to take and watching the gears, comes with the engine's reader.",
};

/** The part of the address after the place: a schema's id in #/schema/<id>. */
function idFromHash(): string {
  return window.location.hash.replace(/^#\/?/, "").split("/")[1] ?? "";
}

const RAIL: { id: Place; icon: string; label: string }[] = [
  { id: "home", icon: "i-home", label: "Home" },
  { id: "schema", icon: "i-grid", label: "Schema" },
  { id: "map", icon: "i-map", label: "Map" },
  { id: "conn", icon: "i-plug", label: "Sources" },
  { id: "search", icon: "i-search", label: "Find" },
];

const TITLES: Record<Place, string> = {
  home: "Home", schema: "Schema", map: "Map", conn: "Sources", search: "Find", bell: "Running",
  new: "New schema", extract: "Extract from a source",
};

function placeFromHash(): Place {
  const p = window.location.hash.replace(/^#\/?/, "").split("/")[0];
  return (["schema", "map", "conn", "search", "bell", "new", "extract"] as string[]).includes(p) ? (p as Place) : "home";
}

export function App() {
  const [place, setPlace] = useState<Place>(placeFromHash);
  const [id, setId] = useState<string>(idFromHash);

  useEffect(() => {
    const onHash = () => {
      setPlace(placeFromHash());
      setId(idFromHash());
    };
    window.addEventListener("hashchange", onHash);
    return () => window.removeEventListener("hashchange", onHash);
  }, []);

  const go = (p: Place) => {
    window.location.hash = p === "home" ? "#/" : `#/${p}`;
  };

  return (
    <div className="app">
      <Icons />
      <nav className="rail" aria-label="SchemaForge">
        <svg width="32" height="32" style={{ marginBottom: 8 }} aria-hidden="true"><use href="#i-mark" /></svg>
        {RAIL.map((r) => (
          <button key={r.id} className={`r${place === r.id ? " on" : ""}`} onClick={() => go(r.id)} aria-current={place === r.id ? "page" : undefined}>
            <svg width="20" height="20" aria-hidden="true"><use href={`#${r.icon}`} /></svg>
            {r.label}
          </button>
        ))}
        <span className="sp" />
        <button className={`r${place === "bell" ? " on" : ""}`} onClick={() => go("bell")} aria-current={place === "bell" ? "page" : undefined}>
          <svg width="20" height="20" aria-hidden="true"><use href="#i-bell" /></svg>
          Running
        </button>
      </nav>
      <div className="shell">
        <header className="top">
          <span className="crumbs">
            {place !== "home" && <><a href="#/" style={{ color: "inherit" }}>Home</a><span>/</span></>}
            <b>{TITLES[place]}</b>
          </span>
          <span className="search" style={{ marginLeft: "auto" }}>
            <svg width="16" height="16" aria-hidden="true"><use href="#i-search" /></svg>
            Find any object or column
            <span className="kbd" style={{ marginLeft: "auto" }}>⌘K</span>
          </span>
        </header>
        <main className="body">
          {place === "home" ? (
            <HomeScreen />
          ) : place === "new" ? (
            <NewSchemaScreen />
          ) : place === "schema" && id ? (
            <SchemaScreen id={id} />
          ) : (
            <div className="empty">
              <h3>{TITLES[place]}</h3>
              <p className="muted small">{COMES[place] ?? "Not built yet: this screen comes in its own step of the plan (specs/tasks/SF-208-ui-phases.xml)."}</p>
              <a className="btn q s" href="#/">Back to Home</a>
            </div>
          )}
        </main>
      </div>
    </div>
  );
}
