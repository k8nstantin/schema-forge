// What axon answers (crates/axon/src/routes.rs), typed as it sends it. The UI reads /api alone and names no engine:
// engines, versions, flavours and kinds are the store's rows.

export type Named = { id: string; name: string };

export type Engine = { id: string; name: string; versions: Named[]; flavors: Named[]; kinds: Named[] };

export type KindCount = { kind: string; name: string; count: number };

export type Design = {
  id: string;
  name: string;
  engine: Named;
  version: Named;
  flavor: Named;
  comment: string | null;
  created_at: string;
  objects: number;
  kinds: KindCount[];
  namespaces: number;
  foreign_keys: number;
  first_turn: string | null;
};

export type ObjectRow = { namespace: string; kind: string; kind_name: string; name: string; columns: number };

export type Field = { key: string; label: string; kind: "text" | "number" | "choice"; required: boolean; default: string | null; hint: string | null; choices: { id: string; label: string }[] };
export type Form = { title: string; fields: Field[] };
export type TestStep = { step: string; outcome: "passed" | "warned" | "failed" | "skipped"; said: string };
export type Test = { id: string; tested_at: string; passed: boolean; source_version: string | null; steps: TestStep[]; rights?: string[] };
export type Connection = {
  id: string; name: string; engine: Named; comment: string | null;
  points_to: string; user: string; security: string; last_test: Test | null;
};

export type Namespaces = { shown: { name: string; charset: string | null; tables: number }[]; hidden: string[] };
export type ReadStep = {
  step: string; name: string; state: "running" | "done" | "skipped" | "failed"; why: string | null;
  statements: number; last_statement: string | null; counts: { label: string; value: number }[];
};
export type Read = {
  id: string; design: Named; engine: Named; plan: { step: string; name: string; short: string }[];
  connection: { id: string; name: string | null } | null; namespace: string | null;
  outcome: "running" | "stored" | "failed"; error: string | null; source_version: string | null; flavor: string | null;
  account: string | null; statements: number; objects: number | null; steps: ReadStep[];
  refused: { statement: string; errno: number; sqlstate: string; message: string; remedy: string | null } | null;
};

export type ForeignKey = { name: string; columns: string; to: string; to_columns: string; outside: boolean; on_delete: string | null };
export type WorkspaceRow = {
  id: string; namespace: string; name: string; kind: string; columns: number; primary: number; unique: number; foreign: number;
  check: number; indexes: number; triggers: number; foreign_keys: ForeignKey[]; referenced_by: string[]; copies: string[];
};
export type Workspace = {
  design: { id: string; name: string; engine: string; version: string };
  last_read: { id: string; outcome: string; source_version: string | null; connection: { id: string; name: string | null } | null; at: string } | null;
  groups: { id: string; count: number }[]; group: string; rows: WorkspaceRow[];
};
export type Found = { kind: string; kind_name: string; design: Named; object: string | null; label: string; group: string | null; has_columns: boolean };

/** The HTTP status of a failed call, as call() writes it into its error; 0 when it never got one. */
export function statusOf(e: Error): number {
  const m = / (\d{3}) /.exec(e.message);
  return m ? Number(m[1]) : 0;
}

/** What axon said, without the path and status call() put before it. */
export function saidOf(e: Error): string {
  return e.message.replace(/^\S+: \d{3} /, "");
}

/** A DELETE to axon; answers what axon answered, or throws with what it said. */
export async function del<T>(path: string): Promise<T> {
  return call<T>(path, { method: "DELETE", headers: { Accept: "application/json" } });
}

export async function get<T>(path: string): Promise<T> {
  return call<T>(path, { headers: { Accept: "application/json" } });
}

/** A JSON post to axon (axon takes JSON alone); answers what axon answered, or throws with what it said. */
export async function post<T>(path: string, body?: unknown): Promise<T> {
  return call<T>(path, { method: "POST", headers: { Accept: "application/json", "Content-Type": "application/json" }, body: JSON.stringify(body ?? {}) });
}

async function call<T>(path: string, init: RequestInit): Promise<T> {
  const r = await fetch(path, init);
  const body = await r.text();
  if (!r.ok) {
    let said = body;
    try {
      said = (JSON.parse(body) as { error?: string }).error ?? body;
    } catch {
      // the answer was not JSON: its text is what axon said
    }
    throw new Error(`${path}: ${r.status} ${said}`);
  }
  return JSON.parse(body) as T;
}
