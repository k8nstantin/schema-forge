// A design as the canvas holds it: the server's view, indexed once for drawing, and the changes of each turn applied
// as they land, so a ring redraws only what its rows touch (task SF-158, step 7). Plain functions, tested on their own.
import type { Schemas } from "./server_client.ts";

type View = Schemas["DesignView"];
type Row = Schemas["DesignRow"];
type Change = Schemas["Change"];

/** The field of the view each row's table fills. */
const FIELD = {
  namespace: "namespaces",
  object: "objects",
  column: "columns",
  index: "indexes",
  index_part: "index_parts",
  constraint: "constraints",
  constraint_column: "constraint_columns",
  dependency: "dependencies",
  subject_area: "subject_areas",
  object_place: "object_places",
  layout_pin: "layout_pins",
  pinned_note: "pinned_notes",
  custom_perspective: "custom_perspectives",
  perspective_member: "perspective_members",
} as const satisfies Record<Row["table"], keyof View>;

/** The view with the changes applied, in order: an insert or an update puts its row in place by id, a delete takes it
 * out. Only the tables a change touches are copied, so what did not change keeps its identity and is not redrawn. */
export function applyChanges(view: View, changes: Change[]): View {
  if (changes.length === 0) return view;
  const next: View = { ...view };
  const copied = new Set<string>();
  for (const change of changes) {
    const field = FIELD[change.row.table];
    if (!copied.has(field)) {
      (next as Record<string, unknown>)[field] = [...(view[field] as { id: string }[])];
      copied.add(field);
    }
    const rows = next[field] as { id: string }[];
    const row = change.row.row as { id: string };
    const at = rows.findIndex((r) => r.id === row.id);
    if (change.action === "delete") {
      if (at >= 0) rows.splice(at, 1);
    } else if (at >= 0) {
      rows[at] = row;
    } else {
      // in its place by id, as the server keeps every table (ORDER BY id): a UUID's text, lower-case hex of a fixed
      // length, sorts as its bytes do, and a row an undo puts back is older than the rows after it
      let lo = 0;
      let hi = rows.length;
      while (lo < hi) {
        const mid = (lo + hi) >> 1;
        if ((rows[mid] as { id: string }).id < row.id) lo = mid + 1;
        else hi = mid;
      }
      rows.splice(lo, 0, row);
    }
  }
  return next;
}

export type ObjectRow = Schemas["ObjectRow"];
export type ColumnRow = Schemas["ColumnRow"];
export type NamespaceRow = Schemas["NamespaceRow"];

/** What the perspectives look things up by. */
export interface Indexed {
  view: View;
  objects: Map<string, ObjectRow>;
  namespaces: Map<string, NamespaceRow>;
  columnsOf: Map<string, ColumnRow[]>;
  columns: Map<string, ColumnRow>;
  /** The key columns of each object: primary and unique keys, and the columns of its foreign keys. */
  keyColumns: Map<string, { primary: Set<string>; unique: Set<string>; foreign: Set<string> }>;
  pinsOf: Map<string, Schemas["LayoutPinRow"][]>;
  notesOf: Map<string, Schemas["PinnedNoteRow"][]>;
}

function group<T>(rows: T[], key: (row: T) => string | null | undefined): Map<string, T[]> {
  const out = new Map<string, T[]>();
  for (const row of rows) {
    const k = key(row);
    if (k == null) continue;
    const list = out.get(k);
    if (list) list.push(row);
    else out.set(k, [row]);
  }
  return out;
}

export function index(view: View): Indexed {
  const columnsOf = group(view.columns, (c) => c.object);
  for (const list of columnsOf.values()) list.sort((a, b) => a.position - b.position);
  const notesOf = group(view.pinned_notes, (n) => n.object);
  for (const list of notesOf.values()) list.sort((a, b) => a.position - b.position);
  const constraintColumns = group(view.constraint_columns, (c) => c.constraint);
  const keyColumns = new Map<string, { primary: Set<string>; unique: Set<string>; foreign: Set<string> }>();
  for (const k of view.constraints) {
    let keys = keyColumns.get(k.object);
    if (!keys) {
      keys = { primary: new Set(), unique: new Set(), foreign: new Set() };
      keyColumns.set(k.object, keys);
    }
    const into = k.kind === "primary" ? keys.primary : k.kind === "unique" ? keys.unique : k.kind === "foreign" ? keys.foreign : null;
    for (const c of constraintColumns.get(k.id) ?? []) into?.add(c.column);
  }
  return {
    view,
    objects: new Map(view.objects.map((o) => [o.id, o])),
    namespaces: new Map(view.namespaces.map((n) => [n.id, n])),
    columnsOf,
    columns: new Map(view.columns.map((c) => [c.id, c])),
    keyColumns,
    pinsOf: group(view.layout_pins, (p) => p.object),
    notesOf,
  };
}

/** The reference of an object or a column, as the agent resolves it: @namespace.table or @namespace.table.column. */
export function reference(ix: Indexed, object: string, column?: string): string {
  const o = ix.objects.get(object);
  if (!o) return "";
  const ns = ix.namespaces.get(o.namespace)?.name ?? "";
  const c = column ? ix.columns.get(column)?.name : undefined;
  return `@${ns}.${o.name}${c ? `.${c}` : ""}`;
}
