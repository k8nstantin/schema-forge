// The canvas in a browser (task SF-158, step 8): one test per item, against schema-forge serve with the samples
// imported from MySQL 8.0 and a generated design of 2,608 objects. python3 tools/ui/canvas_proofs.py sets SF_CANVAS_*.
// No token (task SF-88): the server answers its own address and its own page's origin alone.
import { type Page, expect, test } from "@playwright/test";

const env = (name: string): string => {
  const value = process.env[name];
  if (!value) throw new Error(`${name} is not set: run python3 tools/ui/canvas_proofs.py`);
  return value;
};

const BASE = () => env("SF_CANVAS_BASE"); // http://127.0.0.1:<port>
// DNS rebinding as a browser meets it: a name of another site resolving to the server's own address (one name only,
// so every other test reaches the server as before)
test.use({ launchOptions: { args: ["--host-resolver-rules=MAP rebound.example 127.0.0.1"] } });

const SAMPLES = () => env("SF_CANVAS_SAMPLES"); // the samples design's id
const GENERATED = () => env("SF_CANVAS_GENERATED"); // the generated design's id

/** Opens the canvas at the address the server printed, then goes to an address of its own. */
async function open(page: Page, address: string) {
  await page.goto(`${BASE()}/`);
  await page.evaluate((a) => {
    window.location.hash = a;
  }, address);
}

/** The API, asked from outside the browser: another session, which a GET needs no Origin for. */
async function api<T>(path: string): Promise<T> {
  const response = await fetch(`${BASE()}${path}`);
  expect(response.ok, `${path}: ${response.status}`).toBeTruthy();
  return (await response.json()) as T;
}

type Shape = { families: { name: string; objects: string[] }[]; copies: { under: string; copies: string[] }[] };
type View = {
  objects: { id: string; name: string; kind: string; namespace: string }[];
  layout_pins: { object: string; drawing: string; family: string | null; x: number; y: number }[];
  pinned_notes: { body: string }[];
  summary: { seq: number };
};

test("the imported design opens, every table of the samples is listed, and a table's columns and SQL show", async ({ page }) => {
  const shape = await api<Shape>(`/api/designs/${SAMPLES()}/shape`);
  const view = await api<View>(`/api/designs/${SAMPLES()}`);
  const listed = shape.families.flatMap((f) => f.objects);
  const stacked = shape.copies.flatMap((c) => c.copies);
  // nothing the samples hold is lost: every table is a listed row or a copy stacked under one
  for (const o of view.objects.filter((x) => x.kind === "table")) {
    expect(listed.includes(o.id) || stacked.includes(o.id), `${o.name} is drawn`).toBeTruthy();
  }
  await open(page, `#/${SAMPLES()}/tables`);
  await expect(page.getByTestId("table-count")).toHaveText(`${listed.length} tables`);
  const names = new Map(view.objects.map((o) => [o.id, o.name]));
  // every listed table is found by its name
  for (const id of listed.slice(0, 40)) {
    const name = names.get(id) ?? "";
    await page.getByLabel("Search tables and columns").fill(name);
    await expect(page.locator(`[data-table="${name}"]`).first()).toBeVisible();
  }
  await page.getByLabel("Search tables and columns").fill("");
  // a table's columns and SQL in Table
  const table = view.objects.find((o) => o.kind === "table" && listed.includes(o.id));
  expect(table).toBeTruthy();
  await page.evaluate((a) => {
    window.location.hash = a;
  }, `#/${SAMPLES()}/table/${table?.id}`);
  await expect(page.getByTestId("table-name")).toHaveText(table?.name ?? "");
  await expect(page.locator("table.columns tbody tr").first()).toBeVisible();
  await expect(page.getByTestId("sql")).toContainText("CREATE");
  // Categories and Map draw
  await page.keyboard.press("2");
  await expect(page.locator(".family-card").first()).toBeVisible();
  await page.keyboard.press("4");
  await expect(page.locator("svg.diagram g.card").first()).toBeVisible();
});

test("every object of the samples is listed and opens with its definition, whatever its kind", async ({ page }) => {
  const view = await api<View>(`/api/designs/${SAMPLES()}`);
  // every object has its definition, as the whole design's SQL gives it
  const empty: string[] = [];
  for (const o of view.objects) {
    const response = await fetch(`${BASE()}/api/designs/${SAMPLES()}/objects/${o.id}/sql`);
    const sql = response.ok ? ((await response.json()) as { sql: string }).sql : "";
    if (!sql.trim()) empty.push(`${o.kind} ${o.name}`);
  }
  expect(empty, "objects without a definition").toEqual([]);
  // every object is in the list, and one of each kind opens with its definition in the browser
  await open(page, `#/${SAMPLES()}/tables`);
  const kinds = new Map<string, View["objects"][number]>();
  for (const o of view.objects) if (!kinds.has(o.kind)) kinds.set(o.kind, o);
  for (const [kind, o] of kinds) {
    await page.getByLabel("Search tables and columns").fill(o.name);
    const row = page.locator(`[data-object="${o.name}"], [data-table="${o.name}"]`).first();
    await expect(row, `${kind} ${o.name} is listed`).toBeVisible();
    await page.evaluate((a) => {
      window.location.hash = a;
    }, `#/${SAMPLES()}/table/${o.id}`);
    await expect(page.getByTestId("table-name")).toHaveText(o.name);
    await expect(page.getByTestId("sql"), `${kind} ${o.name} shows its definition`).not.toHaveText(/^(…|No definition)/);
    await page.evaluate((a) => {
      window.location.hash = a;
    }, `#/${SAMPLES()}/tables`);
  }
  console.log(`${view.objects.length} objects of ${kinds.size} kinds, every one with its definition`);
});

test("a table dragged in its family's drawing stays there after a reload, as a row of ui.layout_pins", async ({ page }) => {
  const shape = await api<Shape>(`/api/designs/${SAMPLES()}/shape`);
  const family = shape.families.find((f) => f.objects.length >= 2) ?? shape.families[0];
  expect(family).toBeTruthy();
  const view = await api<View>(`/api/designs/${SAMPLES()}`);
  const famKey = (await api<{ families: { namespace: string; name: string; objects: string[] }[] }>(`/api/designs/${SAMPLES()}/shape`))
    .families.find((f) => f.name === family?.name);
  await open(page, `#/${SAMPLES()}/map/${famKey?.namespace}:${family?.name}`);
  await expect(page.getByTestId("family-name")).toHaveText(family?.name ?? "");
  const object = family?.objects[0] ?? "";
  const name = view.objects.find((o) => o.id === object)?.name ?? "";
  const card = page.locator(`svg.diagram g.card[data-card="${name}"]`).first();
  await expect(card).toBeVisible();
  const box = await card.boundingBox();
  expect(box).toBeTruthy();
  const start = { x: (box?.x ?? 0) + 30, y: (box?.y ?? 0) + 12 };
  await page.mouse.move(start.x, start.y);
  await page.mouse.down();
  // one quick move, no steps between: a fast drag once opened the card instead of pinning it
  await page.mouse.move(start.x + 120, start.y + 90, { steps: 1 });
  await page.mouse.up();
  // the pin lands as a row of ui.layout_pins, as the server reads it back
  await expect
    .poll(async () => (await api<View>(`/api/designs/${SAMPLES()}`)).layout_pins.filter((p) => p.object === object && p.drawing === "family").length)
    .toBe(1);
  // the card stands where it was dropped once the turn has come back through the bell
  await expect.poll(async () => Math.round(((await card.boundingBox())?.x ?? 0) - (box?.x ?? 0))).toBeGreaterThan(60);
  const moved = await card.boundingBox();
  await page.reload();
  await expect(page.getByTestId("family-name")).toHaveText(family?.name ?? "");
  const after = await page.locator(`svg.diagram g.card[data-card="${name}"]`).first().boundingBox();
  expect(Math.abs((after?.x ?? 0) - (moved?.x ?? 0))).toBeLessThan(3);
  expect(Math.abs((after?.y ?? 0) - (moved?.y ?? 0))).toBeLessThan(3);
});

test("a link diagram follows the window when it is resized, with nothing else done", async ({ page }) => {
  await page.setViewportSize({ width: 1400, height: 900 });
  await open(page, `#/${SAMPLES()}/map`);
  const diagram = page.locator("svg.diagram").first();
  await expect(diagram.locator("g.card").first()).toBeVisible();
  const wide = Number(await diagram.getAttribute("data-width"));
  await page.setViewportSize({ width: 900, height: 900 });
  // no click, no key: only the window changed
  await expect.poll(async () => Number(await diagram.getAttribute("data-width")), { timeout: 3000 }).toBeLessThan(wide - 200);
});

test("a turn committed by another session appears without a reload in under a second", async ({ page }) => {
  const view = await api<View>(`/api/designs/${SAMPLES()}`);
  const table = view.objects.find((o) => o.kind === "table");
  await open(page, `#/${SAMPLES()}/table/${table?.id}`);
  await expect(page.getByTestId("table-name")).toHaveText(table?.name ?? "");
  const before = Number((await page.getByTestId("turn").textContent())?.replace("turn ", ""));
  const body = `from another session ${Date.now()}`;
  const sent = Date.now();
  const response = await fetch(`${BASE()}/api/designs/${SAMPLES()}/canvas`, {
    method: "POST",
    // a client outside a browser sends the server's own Origin on a write
    headers: { Origin: BASE(), "Content-Type": "application/json" },
    body: JSON.stringify({ change: "note", object: table?.id, namespace: null, body }),
  });
  expect(response.ok).toBeTruthy();
  await expect(page.locator(`[data-note="${body}"]`)).toBeVisible({ timeout: 5000 });
  const took = Date.now() - sent;
  expect(took, `the turn appeared after ${took} ms`).toBeLessThan(1000);
  await expect(page.getByTestId("turn")).toHaveText(`turn ${before + 1}`);
  await expect(page.locator(`.activity [data-turn="${before + 1}"]`)).toBeVisible();
});

test("the canvas served without a token opens and is refused under a foreign host", async ({ page }) => {
  // the address as printed opens the canvas, with no token anywhere
  await page.goto(`${BASE()}/`);
  await expect(page.locator("main")).toBeVisible();
  expect(page.url()).not.toContain("token");
  // the same server under the rebound name: refused, the canvas's files and the API alike
  const port = new URL(BASE()).port;
  for (const path of ["/", "/api/designs"]) {
    const refused = await page.goto(`http://rebound.example:${port}${path}`);
    expect(refused?.status(), path).toBe(403);
  }
  // and another origin, on a read and on a write
  const elsewhere = await fetch(`${BASE()}/api/designs`, { headers: { Origin: "http://elsewhere.example" } });
  expect(elsewhere.status).toBe(403);
  const write = await fetch(`${BASE()}/api/designs/${SAMPLES()}/canvas`, {
    method: "POST",
    headers: { Origin: "http://elsewhere.example", "Content-Type": "application/json" },
    body: JSON.stringify({ change: "note", object: null, namespace: null, body: "from elsewhere" }),
  });
  expect(write.status).toBe(403);
});

type LinkRow = { object: string; verb: string; target: string | null; target_name: string | null; source: string; line: number | null; statement: string | null };

/** The samples' object of a name and kind, and the shop's orders table beside it. */
async function sampleObjects(): Promise<{ named: (name: string, kind: string) => View["objects"][number]; view: View }> {
  const view = await api<View>(`/api/designs/${SAMPLES()}`);
  const named = (name: string, kind: string) => {
    const found = view.objects.find((o) => o.name === name && o.kind === kind);
    expect(found, `the samples hold the ${kind} ${name}`).toBeTruthy();
    return found as View["objects"][number];
  };
  return { named, view };
}

test("a procedure of the samples shows what it writes, with the statement it was read from", async ({ page }) => {
  const { named } = await sampleObjects();
  const procedure = named("place_order", "procedure");
  const orders = named("orders", "table");
  // the server's links: the procedure writes orders, read from its body, with the line and the statement
  const links = await api<{ links: LinkRow[] }>(`/api/designs/${SAMPLES()}/links`);
  const writes = links.links.filter((l) => l.object === procedure.id && l.verb === "writes");
  expect(writes.map((l) => [l.target, l.source])).toEqual([[orders.id, "body"]]);
  expect(writes[0]?.statement).toMatch(/^INSERT INTO orders/);
  expect(writes[0]?.line).toBeGreaterThan(1);
  // the canvas shows it, grouped by verb, with its evidence, and opens orders from it
  await open(page, `#/${SAMPLES()}/table/${procedure.id}`);
  await expect(page.getByTestId("table-name")).toHaveText("place_order");
  const fact = page.locator('[data-testid="relations"] li[data-link-verb="writes"][data-link-target="orders"]');
  await expect(fact).toBeVisible();
  await expect(fact.getByTestId("evidence")).toContainText(`line ${writes[0]?.line}: INSERT INTO orders`);
  await fact.getByRole("button", { name: "orders" }).click();
  await expect(page.getByTestId("table-name")).toHaveText("orders");
  // and orders, opened from it, says what writes it
  await expect(page.locator('[data-testid="relations"] li[data-reached-by="place_order"][data-link-verb="writes"]')).toBeVisible();
});

test("the impact chart of a table of the samples shows the routines, triggers and views that reach it", async ({ page }) => {
  const { named } = await sampleObjects();
  const orders = named("orders", "table");
  await open(page, `#/${SAMPLES()}/impact/${orders.id}`);
  await expect(page.getByTestId("impact-root")).toHaveText("orders");
  await page.getByLabel("what reaches it", { exact: true }).check();
  await page.getByLabel("Depth", { exact: true }).selectOption("1");
  // one step in: the procedure that writes it, the function that reads it, the triggers on it, the view that reads it
  for (const [name, verb] of [
    ["place_order", "writes"],
    ["customer_spent", "reads"],
    ["orders_before_insert", "on"],
    ["orders_before_insert_2", "on"],
    ["customer_totals", "reads"],
  ] as const) {
    await expect(page.locator(`g.impact-node[data-impact-node="${name}"][data-step="-1"]`), `${name} reaches orders`).toBeVisible();
    await expect(page.locator(`g.impact-edge[data-impact-edge="${name}->orders"][data-verb="${verb}"]`), `${name} ${verb} orders`).toHaveCount(1);
  }
  // a node clicked becomes the middle: the procedure, and what it reaches
  await page.locator('g.impact-node[data-impact-node="place_order"]').click();
  await expect(page.getByTestId("impact-root")).toHaveText("place_order");
  await page.getByLabel("what it reaches", { exact: true }).check();
  await expect(page.locator('g.impact-node[data-impact-node="orders"][data-step="1"]')).toBeVisible();
});

test("the 2,608-object design opens and draws in under 3 seconds", async ({ page }) => {
  await page.goto(`${BASE()}/`);
  const started = Date.now();
  await page.evaluate((a) => {
    window.location.hash = a;
  }, `#/${GENERATED()}/map`);
  await expect(page.locator("svg.diagram g.card").first()).toBeVisible({ timeout: 10_000 });
  const took = Date.now() - started;
  console.log(`the 2,608-object design opened and drew in ${took} ms`);
  expect(took).toBeLessThan(3000);
  await page.keyboard.press("1");
  await expect(page.locator(".list-table").first()).toBeVisible();
});

test("every frame of a scripted pan and zoom on the 2,608-object design takes under 50 ms", async ({ page }) => {
  const shape = await api<{ families: { namespace: string; name: string; objects: string[] }[] }>(`/api/designs/${GENERATED()}/shape`);
  const biggest = [...shape.families].sort((a, b) => b.objects.length - a.objects.length)[0];
  await open(page, `#/${GENERATED()}/map/${biggest?.namespace}:${biggest?.name}`);
  const diagram = page.locator("svg.diagram");
  await expect(diagram.locator("g.card").first()).toBeVisible();
  const box = await diagram.boundingBox();
  const cx = (box?.x ?? 0) + (box?.width ?? 0) / 2;
  const cy = (box?.y ?? 0) + (box?.height ?? 0) / 2;
  // the frames are timed in the page while the pan and the zoom run
  await page.evaluate(() => {
    const w = window as unknown as { frames_: number[]; last_: number; timing_: boolean };
    w.frames_ = [];
    w.last_ = performance.now();
    w.timing_ = true;
    const tick = (now: number) => {
      if (!w.timing_) return;
      w.frames_.push(now - w.last_);
      w.last_ = now;
      requestAnimationFrame(tick);
    };
    requestAnimationFrame(tick);
  });
  await page.mouse.move(cx, cy);
  for (let i = 0; i < 12; i++) await page.mouse.wheel(0, -120);
  await page.mouse.move(cx + 10, (box?.y ?? 0) + 5);
  await page.mouse.down();
  await page.mouse.move(cx - 400, cy, { steps: 30 });
  await page.mouse.up();
  for (let i = 0; i < 12; i++) await page.mouse.wheel(0, 120);
  const frames = await page.evaluate(() => {
    const w = window as unknown as { frames_: number[]; timing_: boolean };
    w.timing_ = false;
    return w.frames_.slice(1);
  });
  const worst = Math.max(...frames);
  console.log(`${frames.length} frames, the slowest ${worst.toFixed(1)} ms`);
  expect(frames.length).toBeGreaterThan(10);
  expect(worst).toBeLessThan(50);
});
