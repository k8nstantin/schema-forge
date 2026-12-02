// The canvas's link to schema-forge serve (tasks SF-158 and SF-88, step 5). No token: the server answers only its own
// address and its own page's origin (decision local-origin, as revised), which the browser sends by itself. Every type
// comes from src/api.ts, generated from the server's OpenAPI (rule no-untyped).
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

/** A refusal, as the server said it. */
export class Refused extends Error {
  status: number;
  constructor(status: number, message: string) {
    super(message);
    this.status = status;
  }
}

export class Client {
  async get<T>(path: string): Promise<T> {
    const response = await fetch(path);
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
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(change),
    });
    if (!response.ok) {
      throw new Refused(response.status, await response.text());
    }
    return ((await response.json()) as Schemas["Committed"]).seq;
  }

  /** The bell: every ring (a committed turn, a design deleted, a step of a read), as it comes; it connects again after
   * a break. Returns a way to stop it. */
  bell(onRing: (ring: Ring) => void, onOpen: () => void): () => void {
    let socket: WebSocket | null = null;
    let stopped = false;
    const scheme = window.location.protocol === "https:" ? "wss" : "ws";
    const open = () => {
      if (stopped) return;
      socket = new WebSocket(`${scheme}://${window.location.host}/api/bell`);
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
