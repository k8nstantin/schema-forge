// The canvas's entry: mounts the app into canvas/index.html's root.
import { StrictMode } from "react";
import { createRoot } from "react-dom/client";

import { CanvasApp } from "./canvas_app.tsx";
import "./canvas_theme.css";

const root = document.getElementById("root");
if (root) {
  createRoot(root).render(
    <StrictMode>
      <CanvasApp />
    </StrictMode>,
  );
}
