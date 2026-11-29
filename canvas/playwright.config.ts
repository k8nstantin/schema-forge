// The canvas's browser proofs (task SF-158, step 8), run by python3 tools/ui/canvas_proofs.py, which starts the store,
// imports the designs, serves them and names everything in SF_CANVAS_*.
import { defineConfig, devices } from "@playwright/test";

export default defineConfig({
  testDir: "tests",
  outputDir: "test-results",
  timeout: 90_000,
  workers: 1,
  reporter: [["list"]],
  use: { ...devices["Desktop Chrome"], viewport: { width: 1440, height: 900 } },
  projects: [{ name: "chromium", use: { browserName: "chromium" } }],
});
