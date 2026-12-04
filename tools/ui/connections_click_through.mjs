// Drives Connections (the first cut's screens 11, 12, 13) as a person would, in the browser Playwright keeps: Add
// connection, the engine's form filled field by field, its password named as an environment variable, ⚡ Test
// connection, the five steps read off the test page, the new row read off the list, then the same name added again
// and the page's refusal read. Prints what it saw as JSON; tools/app/connections_proof.py runs it and judges it.
//   node tools/ui/connections_click_through.mjs <ui address> <server port> <user> <variable name> <connection name>
import { createRequire } from "node:module";
const require = createRequire(new URL("../../ui/package.json", import.meta.url));
const { chromium } = require("playwright-core");

const [base, port, user, variable, name] = process.argv.slice(2);
const seen = { console_errors: [] };
const browser = await chromium.launch();
const page = await browser.newPage({ viewport: { width: 1400, height: 900 } });
page.on("console", (m) => m.type() === "error" && seen.console_errors.push(m.text()));
page.on("pageerror", (e) => seen.console_errors.push(String(e)));

const field = (label) => page.locator(".field", { has: page.locator("label", { hasText: label }) });

async function addConnection() {
  await page.goto(`${base}/#/connections`, { waitUntil: "networkidle" });
  await page.getByText("+ Add connection").first().click();
  await field(/^Connection Name$/).locator("input").waitFor();
  await field(/^Connection Name$/).locator("input").fill(name);
  await field(/^Host/).locator("input").fill("127.0.0.1");
  await field(/^Port/).locator("input").fill(port);
  await field(/^User/).locator("input").fill(user);
  await field(/^Password kept in$/).locator("select").selectOption("env");
  await field(/^Variable name$/).locator("input").fill(variable);
  await page.getByRole("button", { name: "⚡ Test connection" }).click();
}

await addConnection();
await page.waitForURL(/#\/connections\/[0-9a-f-]+\/test$/, { timeout: 15000 });
seen.test_address = page.url().replace(base, "");
await page.locator(".banner.ok, .banner.crit").first().waitFor({ timeout: 60000 });
seen.banner = (await page.locator(".banner").first().innerText()).replace(/\s+/g, " ").trim();
seen.steps = await page.locator(".card > div > div").evaluateAll((rows) =>
  rows.map((r) => [r.querySelector("span")?.textContent ?? "", r.querySelector(".badge")?.textContent ?? ""]));

await page.getByText("Back to Connections").click();
await page.locator("table.list").waitFor();
const row = page.locator("table.list tbody tr", { hasText: name });
seen.row = (await row.innerText()).replace(/\s+/g, " ").trim();

// the refusal is axon's 400, which the browser logs as an error: what the console says from here is kept apart
const before = seen.console_errors.length;
await addConnection();
await page.locator(".banner.crit").waitFor({ timeout: 15000 });
seen.console_errors_on_refusal = seen.console_errors.splice(before);
seen.second_refusal = (await page.locator(".banner.crit").innerText()).trim();
seen.address_after_refusal = page.url().replace(base, "");

await browser.close();
console.log(JSON.stringify(seen));
