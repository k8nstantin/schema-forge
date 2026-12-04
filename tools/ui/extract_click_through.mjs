// Drives From a database (the first cut's screens 04, 06, 07, 08, 09, 10) as a person would, in the browser
// Playwright keeps: New schema, From a database, a saved connection, a database chosen and extracted, the schema it
// opens; a read refused by the server, its gear broken and the server's error in the ticker, then Extraction failed
// with the statement and the grant; a server not reached, Connection refused with the test's checklist. Prints what it
// saw as JSON; tools/app/extract_proof.py runs it and judges it.
//   node tools/ui/extract_click_through.mjs <ui address> '<json: {"extract": {"connection", "database"},
//        "fail": {"id", "database"}, "refused": {"id"}}>'
import { createRequire } from "node:module";
const require = createRequire(new URL("../../ui/package.json", import.meta.url));
const { chromium } = require("playwright-core");

const [base, plan] = process.argv.slice(2);
const { extract, fail, refused } = JSON.parse(plan);
const seen = {};
const browser = await chromium.launch();
const page = await browser.newPage({ viewport: { width: 1400, height: 900 } });
let errors = [];
page.on("console", (m) => m.type() === "error" && errors.push(m.text()));
page.on("pageerror", (e) => errors.push(String(e)));
const flat = async (loc) => (await loc.innerText()).replace(/\s+/g, " ").trim();
// SF_SHOTS, when set: a folder each screen is captured into as it is seen, to compare with the design
const shot = async (name) => process.env.SF_SHOTS && (await page.screenshot({ path: `${process.env.SF_SHOTS}/${name}.png` }));

// 04 → 06 → 07 → 08 → the schema
await page.goto(`${base}/#/new`, { waitUntil: "networkidle" });
await page.getByText("From a database").first().click();
await page.waitForURL(/#\/source$/);
await page.locator("a.card", { hasText: extract.connection }).waitFor();
seen.source_heading = await flat(page.locator("h2").first());
await shot("06_source");
await page.locator("a.card", { hasText: extract.connection }).click();
await page.waitForURL(/#\/source\/[0-9a-f-]+$/);
await page.locator("table.list").waitFor();
seen.databases = await page.locator("table.list tbody tr td:first-child b").allInnerTexts();
await shot("07_choose");
seen.hidden_chip = await flat(page.locator(".chip", { hasText: "system schemas hidden" }));
await page.locator("table.list tbody tr", { hasText: extract.database }).click();
await page.getByRole("button", { name: `Extract ${extract.database} →` }).click();
await page.waitForURL(/#\/read\/[0-9a-f-]+$/, { timeout: 15000 });
// the gears are drawn from the read's first answer; the schema opens 1.2 s after the read is stored
await page.locator("svg[aria-label] > g").first().waitFor({ timeout: 5000 });
seen.gears = await page.locator("svg[aria-label] > g").count();
await shot("08_extract");
await page.waitForURL(/#\/schema\/[0-9a-f-]+$/, { timeout: 120000 });
await page.locator(".crumbs", { hasText: extract.database }).first().waitFor();
seen.schema_crumb = await flat(page.locator(".crumbs").first());
seen.extract_errors = errors;
errors = [];

// a read refused: the broken gear and the error in red, then 09
await page.goto(`${base}/#/source/${fail.id}`, { waitUntil: "networkidle" });
await page.locator("table.list tbody tr", { hasText: fail.database }).click();
await page.getByRole("button", { name: `Extract ${fail.database} →` }).click();
await page.locator(".chip.crit").waitFor({ timeout: 60000 });
seen.broken_gear = await page.locator("svg[aria-label] text", { hasText: "broke here" }).count();
await shot("08_broken");
seen.red_ticker = await flat(page.locator("div.mono").filter({ hasText: "Error" }).first());
await page.getByText("Statement that failed").waitFor({ timeout: 15000 });
seen.failed_banner = await flat(page.locator(".banner.crit").first());
await shot("09_failed");
seen.failed_code = await page.locator("pre.code").allInnerTexts();
seen.failed_buttons = await page.locator(".body button, .body a.btn").allInnerTexts();
seen.fail_errors = errors;
errors = [];

// a server not reached: 10
await page.goto(`${base}/#/source/${refused.id}`, { waitUntil: "networkidle" });
await page.getByText("Quick Diagnostics Checklist").waitFor({ timeout: 30000 });
await page.locator(".card div div", { hasText: "reach" }).first().waitFor({ timeout: 30000 });
seen.refused_banner = await flat(page.locator(".banner.crit").first());
await shot("10_refused");
seen.checklist = (await page.locator(".card div > div").allInnerTexts()).map((t) => t.replace(/\s+/g, " ").trim());
seen.refused_errors = errors;

await browser.close();
console.log(JSON.stringify(seen));
