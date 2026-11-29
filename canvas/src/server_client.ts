// The canvas's link to schema-forge serve (task SF-158, step 5): every request carries this launch's token, given in
// the address's fragment (#token=...), which a browser never sends to a server; the bell's websocket carries it in its
// subprotocol. Every type comes from src/api.ts, generated from the server's OpenAPI (rule no-untyped).
import type { components } from "./api.ts";

export type Schemas = components["schemas"];
export type DesignView = Schemas["DesignView"];
export type DesignSummary = Schemas["DesignSummary"];
export type Shape = Schemas["Shape"];
export type Changes = Schemas["Changes"];
export type CanvasChange = Schemas["CanvasChange"];
export type Ring = Schemas["Ring"];
export type Links = Schemas["Links"];
export type LinkRow = Schemas["LinkRow"];
export type Impact = Schemas["Impact"];
export type Direction = Schemas["Direction"];

const KEPT = "schema-forge-token";

/** The token: taken from the fragment the server printed, and kept for this tab so a reload keeps it. */
export function takeToken(): string | null {
  const found = /token=([0-9a-f]+)/.exec(window.location.hash)?.[1] ?? null;
  if (found) {
    try {
      window.sessionStorage.setItem(KEPT, found);
    } catch {
      // a browser that keeps nothing still has the token for this page
    }
    window.history.replaceState(null, "", `${window.location.pathname}#/`);
    return found;
  }
  try {
    return window.sessionStorage.getItem(KEPT);
  } catch {
    return null;
  }
}

/** A refusal, as the server said it. */
export class Refused extends Error {
  status: number;
  constructor(status: number, message: string) {
    super(message);
    this.status = status;
  }
}

export class Client {
  token: string;
  constructor(token: string) {
    this.token = token;
  }

  async get<T>(path: string): Promise<T> {
    const response = await fetch(path, { headers: { "X-Schema-Forge-Token": this.token } });
    if (!response.ok) {
      throw new Refused(response.status, await response.text());
    }
    return (await response.json()) as T;
  }

  designs(): Promise<DesignSummary[]> {
    return this.get("/api/designs");
  }

  design(id: string): Promise<DesignView> {
    return this.get(`/api/designs/${id}`);
  }

  changes(id: string, after: number): Promise<Changes> {
    return this.get(`/api/designs/${id}/changes?after=${after}`);
  }

  shape(id: string): Promise<Shape> {
    return this.get(`/api/designs/${id}/shape`);
  }

  async sql(id: string, object: string): Promise<string> {
    return (await this.get<Schemas["ObjectSql"]>(`/api/designs/${id}/objects/${object}/sql`)).sql;
  }

  /** Every link of a design: what each object calls, reads, writes, makes, changes or drops, with its evidence. */
  links(id: string): Promise<Links> {
    return this.get(`/api/designs/${id}/links`);
  }

  /** The impact walk from one object: what it reaches, what reaches it, or both, `depth` links away. */
  impact(id: string, object: string, direction: Direction, depth: number): Promise<Impact> {
    return this.get(`/api/designs/${id}/impact/${object}?direction=${direction}&depth=${depth}`);
  }

  /** The canvas's one write: answers the turn's number. */
  async change(id: string, change: CanvasChange): Promise<number> {
    const response = await fetch(`/api/designs/${id}/canvas`, {
      method: "POST",
      headers: { "X-Schema-Forge-Token": this.token, "Content-Type": "application/json" },
      body: JSON.stringify(change),
    });
    if (!response.ok) {
      throw new Refused(response.status, await response.text());
    }
    return ((await response.json()) as Schemas["Committed"]).seq;
  }

  /** The bell: every committed turn, as it lands; it connects again after a break. Returns a way to stop it. */
  bell(onRing: (ring: Ring) => void, onOpen: () => void): () => void {
    let socket: WebSocket | null = null;
    let stopped = false;
    const scheme = window.location.protocol === "https:" ? "wss" : "ws";
    const open = () => {
      if (stopped) return;
      socket = new WebSocket(`${scheme}://${window.location.host}/api/bell`, [`schema-forge.${this.token}`]);
      socket.onopen = onOpen;
      socket.onmessage = (event) => onRing(JSON.parse(String(event.data)) as Ring);
      socket.onclose = () => {
        if (!stopped) window.setTimeout(open, 1000);
      };
    };
    open();
    return () => {
      stopped = true;
      socket?.close();
    };
  }
}
