// Drives the workspace (the first cut's screens 14, 21 and 02, and its command palette) as a person would, in the
// browser Playwright keeps: a schema opened, its grid filtered and its copies shown; ⌘K, a name typed, Enter; an empty
// schema; Delete, back to Schemas. Prints what it saw as JSON; tools/app/workspace_proof.py runs it and judges it.
//   node tools/ui/workspace_click_through.mjs <ui address> '<json: {"design", "empty", "tables", "copies", "find"}>'
import { createRequire } from "node:module";
const require = createRequire(new URL("../../ui/package.json", import.meta.url));
const { chromium } = require("playwright-core");

const [base, plan] = process.argv.slice(2);
const p = JSON.parse(plan);
const seen = { errors: [] };
const browser = await chromium.launch();
const page = await browser.newPage({ viewport: { width: 1400, height: 900 } });
page.on("console", (m) => m.type() === "error" && seen.errors.push(m.text()));
page.on("pageerror", (e) => seen.errors.push(String(e)));
const shot = async (name) => process.env.SF_SHOTS && (await page.screenshot({ path: `${process.env.SF_SHOTS}/${name}.png` }));
const flat = (s) => s.replace(/\s+/g, " ").trim();

// 14: the grid, its tabs, the filter, the copies
await page.goto(`${base}/#/schema/${p.design}`, { waitUntil: "networkidle" });
await page.locator("table.list tbody tr").first().waitFor();
seen.rows = await page.locator("table.list tbody tr").count();
seen.tabs = (await page.locator(".subbar .tabs").first().locator(".tab").allInnerTexts()).map(flat);
await shot("14_tables");
await page.getByLabel(/^Filter /).fill(p.find);
seen.filtered = await page.locator("table.list tbody tr td:first-child b").allInnerTexts();
seen.filtered_rows = (await page.locator("table.list tbody tr").allInnerTexts()).map(flat);
await page.getByLabel(/^Filter /).fill("");
await page.getByRole("button", { name: /^Copies/ }).click();
seen.copies = await page.locator("table.list tbody tr td:first-child b").allInnerTexts();

// the command palette: ⌘K, a name, Enter
await page.keyboard.press("ControlOrMeta+k");
await page.locator(".cmd-input-wrap input").fill(p.find);
await page.locator(".cmd-item", { hasText: `shop.${p.find}` }).first().waitFor();
await shot("palette");
// the first object hit is the table (an action may come first when its name matches)
const hit = page.locator(".cmd-item", { hasText: `shop.${p.find}` }).first();
await hit.hover();
await page.keyboard.press("Enter");
await page.waitForURL(/#\/schema\/[0-9a-f-]+\/table\/[0-9a-f-]+$/);
seen.palette_to = page.url();

// 21: an empty schema
await page.goto(`${base}/#/schema/${p.empty}`, { waitUntil: "networkidle" });
await page.locator("h2").first().waitFor();
seen.empty_heading = flat(await page.locator("h2").first().innerText());
await shot("21_empty");

// 02: Delete
await page.goto(`${base}/#/schema/${p.design}/delete`, { waitUntil: "networkidle" });
// the source's line: named when the schema came from a capture, "no live database is touched" when it did not
await page.locator(".modal .banner.ok").waitFor();
await page.locator(".modal h2").filter({ hasText: "Delete local schema" }).waitFor();
await page.waitForLoadState("networkidle");
seen.delete_text = flat(await page.locator(".modal").innerText());
await shot("02_delete");
await page.getByRole("button", { name: "Delete from SchemaForge" }).click();
await page.waitForURL(/#\/$/);
seen.after_delete = page.url();

await browser.close();
console.log(JSON.stringify(seen));
