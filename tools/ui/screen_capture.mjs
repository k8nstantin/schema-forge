// Captures one screen as an image with the browser Playwright keeps (playwright-core, no download): a page of the app, or
// one screen of the design (its section #sN). Run by tools/ui/screen_compare.py, never by hand.
//   node tools/ui/screen_capture.mjs <url> <out.png> [section-id | "css selector" | ""] [theme] [text to click first]
// (a section id captures #id .win, the redrawn design's window; anything with a space is a CSS selector, used as it is)
import { createRequire } from "node:module";
const require = createRequire(new URL("../../ui/package.json", import.meta.url));
const { chromium } = require("playwright-core");

const [url, out, section, theme, click] = process.argv.slice(2);
const browser = await chromium.launch();
const page = await browser.newPage({ viewport: { width: 1400, height: 900 }, deviceScaleFactor: 1, colorScheme: theme === "dark" ? "dark" : "light" });
await page.goto(url, { waitUntil: "networkidle" });
await page.waitForTimeout(600);
if (click) {
  // the first link or button holding this text, clicked as a person would, then the page it leads to
  await page.getByText(click, { exact: false }).first().click();
  await page.waitForLoadState("networkidle");
  await page.waitForTimeout(600);
}
if (section) {
  const el = page.locator(section.includes(" ") ? section : `#${section} .win`).first();
  await el.screenshot({ path: out });
} else {
  await page.screenshot({ path: out, fullPage: false });
}
await browser.close();
