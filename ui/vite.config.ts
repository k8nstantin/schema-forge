// The UI's build. The server never serves the UI (docs/ui_screens.xml, the module): in development Vite serves it and
// passes /api to the server, naming the server's own Host (changeOrigin), which the server's Host check requires.
import { defineConfig } from "vite";
import react from "@vitejs/plugin-react";

const api = process.env.SF_API ?? "http://127.0.0.1:7878";

export default defineConfig({
  plugins: [react()],
  server: { proxy: { "/api": { target: api, changeOrigin: true } } },
  preview: { proxy: { "/api": { target: api, changeOrigin: true } } },
});
