// The canvas's build (task SF-158, step 7): plain Vite, no plugin; JSX is compiled as tsconfig.json says (react-jsx).
// The built files go to canvas/dist, which schema-forge embeds (crates/server/src/canvas_files.rs).
import { defineConfig } from "vite";

export default defineConfig({
  build: { outDir: "dist", emptyOutDir: true, sourcemap: false },
});
