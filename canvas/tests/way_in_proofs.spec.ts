// The app's way in, through the UI alone (task SF-88, step 8): one test per item, in order, against schema-forge serve
// started on a store with no design and a MySQL 8.0 server with the samples. python3 tools/ui/canvas_proofs.py starts
// them and names everything in SF_CANVAS_* and SF_WAYIN_*: the server's port, root's password, the password of an
// account the tool made without SHOW VIEW, and the tool's address that gives that account the grant.
import { type Page, expect, test } from "@playwright/test";

const env = (name: string): string => {
  const value = process.env[name];
  if (!value) throw new Error(`${name} is not set: run python3 tools/ui/canvas_proofs.py`);
  return value;
};

const BASE = () => env("SF_CANVAS_BASE");
const PORT = () => env("SF_WAYIN_MYSQL_PORT");
const ROOT_PASSWORD = () => env("SF_WAYIN_ROOT_PASSWORD");
const NOVIEW_PASSWORD = () => env("SF_WAYIN_NOVIEW_PASSWORD");
const GRANT = () => env("SF_WAYIN_GRANT");

test.describe.configure({ mode: "serial" });

/** Adds a MySQL connection on the Connections page, its password given there; to the samples' server unless a port is
 * given. */
async function addConnection(page: Page, name: string, user: string, password: string, port = PORT()) {
  await page.goto(`${BASE()}/#/connections`);
  await page.locator('button[data-engine="mysql"]').click();
  const form = page.locator("form.connection-form");
  await form.getByLabel("Name", { exact: true }).fill(name);
  await form.getByLabel("Host", { exact: true }).fill("127.0.0.1");
  await form.getByLabel("Port", { exact: true }).fill(port);
  await form.getByLabel("User", { exact: true }).fill(user);
  await form.getByLabel("Password", { exact: true }).fill(password);
  await form.getByLabel("TLS", { exact: true }).selectOption("off");
  await form.getByRole("button", { name: "Add the connection" }).click();
  await expect(page.locator(`li[data-connection="${name}"]`)).toBeVisible();
}

/** Tests a connection on the Connections page; its five steps. */
async function testConnection(page: Page, name: string) {
  const row = page.locator(`li[data-connection="${name}"]`);
  await row.getByRole("button", { name: "Test", exact: true }).click();
  const steps = row.getByTestId("test-steps");
  await expect(steps).toBeVisible({ timeout: 30_000 });
  return steps;
}

/** New schema from a connection, through Connections' Read the schema: named, created, everything or a choice. */
async function newSchema(page: Page, connection: string, name: string) {
  await page.goto(`${BASE()}/#/connections`);
  await page.locator(`li[data-connection="${connection}"]`).getByRole("button", { name: "Read the schema" }).click();
  await page.getByLabel("The schema's name").fill(name);
  await expect(page.getByTestId("summary")).toContainText(name);
  await page.getByRole("button", { name: "Create" }).click();
  await expect(page.getByRole("radio", { name: /Everything/ })).toBeVisible({ timeout: 30_000 });
}

/** Starts the read and waits for it to end on the read screen; its outcome. */
async function readAndWait(page: Page, timeout = 120_000): Promise<string> {
  await page.getByRole("button", { name: "Read", exact: true }).click();
  const screen = page.getByTestId("read-screen");
  await expect(screen).toBeVisible();
  await expect(screen).toHaveAttribute("data-outcome", /stored|failed/, { timeout });
  return (await screen.getAttribute("data-outcome")) ?? "";
}

/** The open design's id, from the address. */
function designOf(page: Page): string {
  return new URL(page.url()).hash.replace(/^#\//, "").split("/")[0] ?? "";
}

/** The API, asked from outside the browser. */
async function api<T>(path: string): Promise<T> {
  const response = await fetch(`${BASE()}${path}`);
  expect(response.ok, `${path}: ${response.status}`).toBeTruthy();
  return (await response.json()) as T;
}

type Connection = { id: string; name: string };

test("a connection added through the ui fails its test at sign in with a wrong secret and passes with the right one", async ({ page }) => {
  // the app opens on Home, which holds no design yet
  await page.goto(`${BASE()}/`);
  await expect(page.getByTestId("no-design")).toBeVisible();
  await addConnection(page, "samples-root", "root", `${ROOT_PASSWORD()}-wrong`);
  const wrong = await testConnection(page, "samples-root");
  await expect(wrong.locator('[data-step="reach"]')).toHaveAttribute("data-outcome", "passed");
  await expect(wrong.locator('[data-step="sign_in"]')).toHaveAttribute("data-outcome", "failed");
  for (const after of ["version", "rights"]) {
    await expect(wrong.locator(`[data-step="${after}"]`)).toHaveAttribute("data-outcome", "skipped");
  }
  await expect(wrong).toHaveAttribute("data-passed", "false");
  // fixed: the right secret given on the same page, and the test passes every step
  const row = page.locator('li[data-connection="samples-root"]');
  await row.getByRole("button", { name: "Edit" }).click();
  await row.locator("form.connection-form").getByLabel("Password", { exact: true }).fill(ROOT_PASSWORD());
  await row.locator("form.connection-form").getByRole("button", { name: "Save" }).click();
  const right = await testConnection(page, "samples-root");
  await expect(right).toHaveAttribute("data-passed", "true");
  for (const step of ["reach", "sign_in", "version", "rights"]) {
    await expect(right.locator(`[data-step="${step}"]`)).toHaveAttribute("data-outcome", /passed|warned/);
  }
  await expect(row.getByTestId("last-test")).toContainText("passed");
});

test("a read of everything started through the ui shows each step with its statements and opens the design with every object of the samples", async ({ page }) => {
  await newSchema(page, "samples-root", "everything");
  await page.getByRole("radio", { name: /Everything/ }).check();
  await page.getByRole("button", { name: "Read", exact: true }).click();
  const screen = page.getByTestId("read-screen");
  await expect(screen).toBeVisible();
  // as it runs: the gear train, a step lit and the statements counted
  await expect(page.locator("canvas[role=img]")).toBeVisible();
  await expect(screen).toHaveAttribute("data-outcome", /stored|failed/, { timeout: 120_000 });
  await expect(screen).toHaveAttribute("data-outcome", "stored");
  const steps = page.getByTestId("read-steps").locator("li");
  expect(await steps.count()).toBeGreaterThanOrEqual(5);
  for (const li of await steps.all()) {
    await expect(li).toHaveAttribute("data-state", /done|skipped/);
  }
  const sent = Number(await page.getByTestId("sent").textContent());
  expect(sent).toBeGreaterThan(0);
  const definitions = page.getByTestId("read-steps").locator('li[data-step="definitions"]');
  expect(Number(await definitions.getAttribute("data-statements"))).toBeGreaterThan(0);
  // the design opens with every object the server holds
  await page.getByRole("button", { name: "Open the design" }).click();
  await expect(page.getByTestId("design-name")).toHaveText("everything");
  const design = designOf(page);
  const connections = await api<Connection[]>("/api/connections");
  const root = connections.find((c) => c.name === "samples-root");
  const inventory = await api<{ objects: { kind: string; name: string }[] }>(`/api/connections/${root?.id}/inventory`);
  const view = await api<{ objects: { name: string }[] }>(`/api/designs/${design}`);
  const stored = new Set(view.objects.map((o) => o.name));
  const missing = inventory.objects.filter((o) => !stored.has(o.name)).map((o) => `${o.kind} ${o.name}`);
  expect(missing, "objects of the server not in the design").toEqual([]);
  expect(view.objects.length).toBeGreaterThanOrEqual(inventory.objects.length);

  // the owner's private schema, when the tool was given it, read the same way; counts only, never a name
  const privatePort = process.env.SF_WAYIN_PRIVATE_PORT;
  if (privatePort) {
    test.setTimeout(600_000);
    await addConnection(page, "private-root", "root", ROOT_PASSWORD(), privatePort);
    await newSchema(page, "private-root", "private-everything");
    await page.getByRole("radio", { name: /Everything/ }).check();
    expect(await readAndWait(page, 540_000), "the private schema's read").toBe("stored");
    await page.getByRole("button", { name: "Open the design" }).click();
    const privateDesign = designOf(page);
    const owner = (await api<Connection[]>("/api/connections")).find((c) => c.name === "private-root");
    const held = await api<{ objects: { name: string }[] }>(`/api/connections/${owner?.id}/inventory`);
    const read = await api<{ objects: { name: string }[] }>(`/api/designs/${privateDesign}`);
    const names = new Set(read.objects.map((o) => o.name));
    const notRead = held.objects.filter((o) => !names.has(o.name)).length;
    console.log(`the private schema through the UI: ${held.objects.length} objects held, ${read.objects.length} in the design`);
    expect(notRead, "objects of the private schema not in the design (a count)").toBe(0);
  }
});

/** Chooses shop.orders alone on the choice. */
async function chooseOrders(page: Page) {
  await page.getByRole("radio", { name: "Choose" }).check();
  await page.getByLabel("Search the objects").fill("orders");
  const orders = page.locator('details:has(summary strong:text-is("shop")) li[data-object="orders"][data-kind="table"]');
  await orders.locator('input[type="checkbox"]').check();
}

test("the choice lists what a chosen table needs each and all ticked to start", async ({ page }) => {
  await newSchema(page, "samples-root", "orders-with-needs");
  await chooseOrders(page);
  const needs = page.getByTestId("needs");
  await expect(needs).toBeVisible();
  const customers = needs.locator('li[data-need="customers"]');
  await expect(customers).toContainText("fk_orders_customer");
  for (const tick of await needs.locator('li input[type="checkbox"]').all()) {
    await expect(tick).toBeChecked();
  }
  await expect(needs.getByRole("checkbox", { name: "all" })).toBeChecked();
  expect(await readAndWait(page)).toBe("stored");
  await page.getByRole("button", { name: "Open the design" }).click();
  const design = designOf(page);
  const view = await api<{ objects: { name: string; kind: string }[] }>(`/api/designs/${design}`);
  expect(view.objects.some((o) => o.kind === "table" && o.name === "customers"), "the need taken").toBeTruthy();
});

test("a table read with its needs left out shows its foreign keys by name and its impact ends at them", async ({ page }) => {
  await newSchema(page, "samples-root", "orders-alone");
  await chooseOrders(page);
  const needs = page.getByTestId("needs");
  await needs.getByRole("checkbox", { name: "all" }).uncheck();
  await expect(needs.locator('li[data-need="customers"]')).toContainText("kept by its name, not in the design");
  expect(await readAndWait(page)).toBe("stored");
  await page.getByRole("button", { name: "Open the design" }).click();
  const design = designOf(page);
  const view = await api<{ objects: { id: string; name: string; kind: string }[] }>(`/api/designs/${design}`);
  expect(view.objects.some((o) => o.name === "customers"), "customers was left out").toBeFalsy();
  const orders = view.objects.find((o) => o.kind === "table" && o.name === "orders");
  // Relations: the foreign key to customers, by its name, not in the design
  await page.goto(`${BASE()}/#/${design}/table/${orders?.id}`);
  await expect(page.locator('[data-link-verb="references"][data-link-target="customers"]')).toContainText("(not in the design)", { timeout: 30_000 });
  // Impact: the walk out of orders ends at customers' name
  await page.goto(`${BASE()}/#/${design}/impact/${orders?.id}`);
  await page.getByLabel("what it reaches", { exact: true }).check();
  await expect(page.locator('g.impact-outside[data-impact-outside="shop.customers"]')).toBeVisible({ timeout: 30_000 });
  await expect(page.locator('g.impact-edge[data-impact-edge="orders->shop.customers"]')).toHaveAttribute("data-verb", "references");
});

test("a failed read is read again from home and stored", async ({ page }) => {
  await addConnection(page, "samples-noview", "noview", NOVIEW_PASSWORD());
  // the rights step names the views the account cannot read, and judges nothing else
  const steps = await testConnection(page, "samples-noview");
  await expect(steps.locator('[data-step="sign_in"]')).toHaveAttribute("data-outcome", "passed");
  await expect(steps.locator('[data-step="rights"]')).toHaveAttribute("data-outcome", "warned");
  await expect(steps.locator('[data-step="rights"]')).toContainText(/view/i);
  // read everything: it fails at the definitions step, at its first view
  await newSchema(page, "samples-noview", "no-views");
  expect(await readAndWait(page)).toBe("failed");
  await expect(page.getByTestId("read-error")).toContainText(/definitions/i);
  await expect(page.getByTestId("read-steps").locator('li[data-step="definitions"]')).toHaveAttribute("data-state", "failed");
  // Home shows it, with where and why
  await page.goto(`${BASE()}/`);
  const line = page.getByTestId("working-on").locator('li[data-design="no-views"]');
  await expect(line.getByTestId("read-failed")).toContainText(/definitions/i);
  // the grant given by the tool, and the design read again from Home
  const granted = await fetch(GRANT(), { method: "POST" });
  expect(granted.ok).toBeTruthy();
  await line.getByRole("button", { name: "Read again" }).click();
  await page.getByRole("button", { name: "Choose what to read" }).click();
  await page.getByRole("radio", { name: /Everything/ }).check();
  expect(await readAndWait(page)).toBe("stored");
  await page.getByRole("button", { name: "Open the design" }).click();
  await expect(page.getByTestId("design-name")).toHaveText("no-views");
});

test("home shows every design and opens one with a click", async ({ page }) => {
  await page.goto(`${BASE()}/`);
  const all = page.getByTestId("all-schemas");
  for (const name of ["everything", "orders-with-needs", "orders-alone", "no-views"]) {
    await expect(all.locator(`li[data-design="${name}"]`)).toBeVisible();
    await expect(page.getByTestId("working-on").locator(`li[data-design="${name}"]`)).toBeVisible();
  }
  // the one read again is no longer shown as failed
  await expect(page.getByTestId("working-on").locator('li[data-design="no-views"]').getByTestId("read-failed")).toHaveCount(0);
  await all.locator('li[data-design="orders-alone"]').getByRole("button", { name: "orders-alone" }).click();
  await expect(page.getByTestId("design-name")).toHaveText("orders-alone");
});
