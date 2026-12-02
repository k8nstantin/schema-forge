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
export type EngineSummary = Schemas["EngineSummary"];
export type ConnectionField = Schemas["ConnectionFieldView"];
export type FieldValue = Schemas["FieldValueView"];
export type KeyedValue = Schemas["KeyedValue"];
export type ConnectionSummary = Schemas["ConnectionSummary"];
export type NewConnection = Schemas["NewConnection"];
export type ConnectionTest = Schemas["ConnectionTest"];
export type Inventory = Schemas["InventoryView"];
export type InventoryObject = Schemas["InventoryObjectView"];
export type NewRead = Schemas["NewRead"];
export type ReadView = Schemas["ReadView"];
export type ReadStep = Schemas["ReadStepView"];

/** A refusal, as the server said it: its words, and the field of a connection's form it is about, if any. */
export class Refused extends Error {
  status: number;
  field: string | null;
  constructor(status: number, message: string, field: string | null = null) {
    super(message);
    this.status = status;
    this.field = field;
  }
}

/** A refusal from a response: the server's Refusal when it sent one, else its text. */
async function refused(response: Response): Promise<Refused> {
  const text = await response.text();
  try {
    const r = JSON.parse(text) as Schemas["Refusal"];
    return new Refused(response.status, r.error, r.field ?? null);
  } catch {
    return new Refused(response.status, text);
  }
}

export class Client {
  async get<T>(path: string): Promise<T> {
    const response = await fetch(path);
    if (!response.ok) {
      throw await refused(response);
    }
    return (await response.json()) as T;
  }

  /** A write: its JSON body when it has one; the answer's JSON, or null when it has none. */
  async send<T>(method: "POST" | "PUT" | "DELETE", path: string, body?: unknown): Promise<T | null> {
    const response = await fetch(path, {
      method,
      ...(body === undefined ? {} : { headers: { "Content-Type": "application/json" }, body: JSON.stringify(body) }),
    });
    if (!response.ok) {
      throw await refused(response);
    }
    return response.status === 204 ? null : ((await response.json()) as T);
  }

  /** The engines a person can connect to, each with its form. */
  engines(): Promise<EngineSummary[]> {
    return this.get("/api/engines");
  }

  connections(): Promise<ConnectionSummary[]> {
    return this.get("/api/connections");
  }

  /** Saves a connection through its engine: a new one, or the one given. Answers its id. */
  async saveConnection(connection: string | null, body: NewConnection): Promise<string> {
    const saved = await this.send<Schemas["ConnectionSaved"]>(
      connection ? "PUT" : "POST",
      connection ? `/api/connections/${connection}` : "/api/connections",
      body,
    );
    return saved?.id ?? connection ?? "";
  }

  async removeConnection(connection: string): Promise<void> {
    await this.send("DELETE", `/api/connections/${connection}`);
  }

  /** Gives a connection's secret, which the server keeps in the keychain; nothing ever answers it back. */
  async keepSecret(connection: string, secret: string, value: string): Promise<void> {
    await this.send("PUT", `/api/connections/${connection}/secrets/${encodeURIComponent(secret)}`, { value });
  }

  async test(connection: string): Promise<ConnectionTest> {
    return (await this.send<ConnectionTest>("POST", `/api/connections/${connection}/test`)) as ConnectionTest;
  }

  inventory(connection: string): Promise<Inventory> {
    return this.get(`/api/connections/${connection}/inventory`);
  }

  /** Starts a read; answers it and its design once it is claimed. */
  async startRead(body: NewRead): Promise<Schemas["ReadStarted"]> {
    return (await this.send<Schemas["ReadStarted"]>("POST", "/api/reads", body)) as Schemas["ReadStarted"];
  }

  read(read: string): Promise<ReadView> {
    return this.get(`/api/reads/${read}`);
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
      throw await refused(response);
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
