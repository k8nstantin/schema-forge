// The canvas's drawings laid out by rule, never by a layout library (decision app-stack; task SF-158, step 7): the same
// design always gives the same picture, a pin moves only its own table, and only what is in view is drawn.

/** A card's place and size, in the drawing's own units. */
export interface Box {
  x: number;
  y: number;
  w: number;
  h: number;
}

/** A card to place: its id, its name (for the order it is placed in) and how many rows it shows. */
export interface Card {
  id: string;
  name: string;
  rows: number;
}

export const CARD_WIDTH = 240;
export const ROW_HEIGHT = 20;
export const HEAD_HEIGHT = 30;
export const SHOWN_ROWS = 14;
export const GAP_X = 160;
export const GAP_Y = 18;

export function cardHeight(rows: number): number {
  return HEAD_HEIGHT + Math.min(rows, SHOWN_ROWS) * ROW_HEIGHT + (rows > SHOWN_ROWS ? ROW_HEIGHT : 0) + 8;
}

/** Cards stacked in one column, in name order, then id. */
function column(cards: Card[], x: number, out: Map<string, Box>) {
  const sorted = [...cards].sort((a, b) => a.name.localeCompare(b.name) || a.id.localeCompare(b.id));
  let y = 0;
  for (const card of sorted) {
    const h = cardHeight(card.rows);
    out.set(card.id, { x, y, w: CARD_WIDTH, h });
    y += h + GAP_Y;
  }
}

/** The link diagram: what refers to the middle on the left, the middle, what it refers to on the right. A card in more
 * than one column is drawn where it first comes: the middle, then the left. Pins put their tables where they were put
 * and move nothing else. */
export function linkLayout(
  left: Card[],
  middle: Card[],
  right: Card[],
  pins: ReadonlyMap<string, { x: number; y: number }>,
): Map<string, Box> {
  const out = new Map<string, Box>();
  const placed = new Set(middle.map((c) => c.id));
  const leftOnly = left.filter((c) => !placed.has(c.id));
  for (const c of leftOnly) placed.add(c.id);
  const rightOnly = right.filter((c) => !placed.has(c.id));
  column(leftOnly, 0, out);
  column(middle, CARD_WIDTH + GAP_X, out);
  column(rightOnly, 2 * (CARD_WIDTH + GAP_X), out);
  for (const [id, pin] of pins) {
    const box = out.get(id);
    if (box) out.set(id, { ...box, x: pin.x, y: pin.y });
  }
  return out;
}

/** The families of the whole map in columns, left to right by who refers to whom: a family is right of every family
 * that refers to it, a line running back (a cycle) ignored when the columns are worked out. Returns each family's
 * column. */
export function mapColumns(families: string[], links: ReadonlyArray<{ from: string; to: string }>): Map<string, number> {
  const sorted = [...families].sort();
  const out = new Map<string, number>(sorted.map((f) => [f, 0]));
  const refers = new Map<string, string[]>();
  for (const l of links) {
    if (l.from === l.to || !out.has(l.from) || !out.has(l.to)) continue;
    const list = refers.get(l.from);
    if (list) list.push(l.to);
    else refers.set(l.from, [l.to]);
  }
  for (const list of refers.values()) list.sort();
  // a depth-first walk in name order keeps only the lines that run forward, so the columns are well defined
  const forward = new Map<string, string[]>();
  const state = new Map<string, "open" | "done">();
  const walk = (f: string) => {
    state.set(f, "open");
    for (const to of refers.get(f) ?? []) {
      if (state.get(to) === "open") continue;
      const list = forward.get(f);
      if (list) list.push(to);
      else forward.set(f, [to]);
      if (!state.has(to)) walk(to);
    }
    state.set(f, "done");
  };
  for (const f of sorted) if (!state.has(f)) walk(f);
  // longest path from the families no one refers to
  let changed = true;
  for (let pass = 0; changed && pass <= sorted.length; pass++) {
    changed = false;
    for (const [from, tos] of forward) {
      const at = out.get(from) ?? 0;
      for (const to of tos) {
        if ((out.get(to) ?? 0) < at + 1) {
          out.set(to, at + 1);
          changed = true;
        }
      }
    }
  }
  return out;
}

/** The whole map's family cards, each in its column, stacked in name order. */
export function mapLayout(families: Card[], links: ReadonlyArray<{ from: string; to: string }>): Map<string, Box> {
  const columns = mapColumns(families.map((f) => f.id), links);
  const byColumn = new Map<number, Card[]>();
  for (const f of families) {
    const c = columns.get(f.id) ?? 0;
    const list = byColumn.get(c);
    if (list) list.push(f);
    else byColumn.set(c, [f]);
  }
  const out = new Map<string, Box>();
  for (const [c, cards] of byColumn) column(cards, c * (CARD_WIDTH + GAP_X), out);
  return out;
}

/** Whether a box is in the view: the view is the drawing's rectangle on screen, in the drawing's units. */
export function inView(box: Box, view: Box): boolean {
  return box.x + box.w >= view.x && box.x <= view.x + view.w && box.y + box.h >= view.y && box.y <= view.y + view.h;
}
