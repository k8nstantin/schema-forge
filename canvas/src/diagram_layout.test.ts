// The canvas's unit tests (task SF-158, step 7), on Node's own test runner: python3 tools/ui/canvas_build.py --test.
import assert from "node:assert/strict";
import { test } from "node:test";

import { applyChanges } from "./design_state.ts";
import { type Card, inView, linkLayout, mapColumns, mapLayout } from "./diagram_layout.ts";

const cards = (names: string[], rows = 3): Card[] => names.map((name, i) => ({ id: `id-${name}`, name, rows: rows + i }));

test("the same design gives the same picture", () => {
  const left = cards(["orders", "invoices", "refunds"]);
  const middle = cards(["customers"]);
  const right = cards(["countries", "segments"]);
  const once = linkLayout(left, middle, right, new Map());
  const again = linkLayout([...left].reverse(), middle, [...right].reverse(), new Map());
  assert.deepEqual([...once.entries()].sort(), [...again.entries()].sort(), "the order the rows came in changes nothing");
  const families = cards(["sales", "billing", "people", "audit"]);
  const links = [
    { from: "id-sales", to: "id-people" },
    { from: "id-billing", to: "id-sales" },
    { from: "id-audit", to: "id-people" },
  ];
  assert.deepEqual([...mapLayout(families, links).entries()].sort(), [...mapLayout([...families].reverse(), [...links].reverse()).entries()].sort());
});

test("a pin moves only its table", () => {
  const left = cards(["orders", "invoices"]);
  const middle = cards(["customers"]);
  const right = cards(["countries"]);
  const free = linkLayout(left, middle, right, new Map());
  const pinned = linkLayout(left, middle, right, new Map([["id-orders", { x: 900, y: 450 }]]));
  for (const [id, box] of free) {
    if (id === "id-orders") assert.deepEqual(pinned.get(id), { ...box, x: 900, y: 450 });
    else assert.deepEqual(pinned.get(id), box, `${id} stays where it was`);
  }
});

test("families stand right of every family that refers to them, a cycle ignored", () => {
  const columns = mapColumns(["a", "b", "c", "d"], [
    { from: "a", to: "b" },
    { from: "b", to: "c" },
    { from: "c", to: "a" },
    { from: "d", to: "c" },
  ]);
  assert.equal(columns.get("a"), 0);
  assert.equal(columns.get("b"), 1);
  assert.equal(columns.get("c"), 2);
  assert.equal(columns.get("d"), 0);
});

test("only what is in view is drawn", () => {
  const view = { x: 0, y: 0, w: 500, h: 400 };
  assert.ok(inView({ x: 100, y: 100, w: 240, h: 90 }, view));
  assert.ok(!inView({ x: 900, y: 100, w: 240, h: 90 }, view));
  assert.ok(inView({ x: -200, y: -50, w: 240, h: 90 }, view), "a card crossing the edge is drawn");
});

test("a turn's changes put rows in place by id and copy only the tables they touch", () => {
  const view = {
    summary: { id: "d", name: "shop", engine: "e", version: "1", flavor: "f", seq: 1 },
    namespaces: [{ id: "n", design: "d", name: "shop", position: 1 }],
    objects: [],
    columns: [],
    indexes: [],
    index_parts: [],
    constraints: [],
    constraint_columns: [],
    dependencies: [],
    subject_areas: [],
    object_places: [],
    layout_pins: [],
    pinned_notes: [],
    custom_perspectives: [],
    perspective_members: [],
  };
  const pin = { id: "p", design: "d", object: "o", drawing: "family", family: "shop", x: 1, y: 2 };
  const once = applyChanges(view, [{ turn_seq: 2, action: "insert", row: { table: "layout_pin", row: pin } }]);
  assert.equal(once.layout_pins.length, 1);
  assert.equal(once.namespaces, view.namespaces, "an untouched table keeps its identity");
  const moved = applyChanges(once, [{ turn_seq: 3, action: "update", row: { table: "layout_pin", row: { ...pin, x: 5 } } }]);
  assert.equal(moved.layout_pins[0]?.x, 5);
  const gone = applyChanges(moved, [{ turn_seq: 4, action: "delete", row: { table: "layout_pin", row: pin } }]);
  assert.equal(gone.layout_pins.length, 0);
});
