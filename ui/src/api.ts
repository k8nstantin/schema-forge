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

export async function get<T>(path: string): Promise<T> {
  const r = await fetch(path, { headers: { Accept: "application/json" } });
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
