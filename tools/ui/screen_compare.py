#!/usr/bin/env python3
"""The builder's comparison before the owner sees a screen (specs/tasks/SF-208-ui-phases.xml, rule builder-compares-first):
the app's screen, as the running app draws it on the owner's store, and the same screen of the design, each captured as
an image by the browser Playwright keeps, then set side by side in one page. The design is a copy of "SchemaForge,
redrawn" kept outside the repository (it holds the owner's private schema's names): --design, by default the newest
copy tools/ui/design_snapshot.py kept in ~/schema-forge-lab-private/ui-design/. The images and the page go to
~/schema-forge-lab-private/ui-compare/, never into the repository. The app must be running (tools/app/app_preview.py).

  python3 tools/ui/screen_compare.py --screen 1 --app http://127.0.0.1:5173/#/ [--theme light|dark] [--design FILE]
                                     [--click TEXT]   (the app's first link or button holding TEXT clicked before capturing)
                                     [--design docs/prototypes/ui_first_cut_screens_v2.html#home --design-selector "#s-home .frame"]
                                                      (the first cut: its screen by the address, the part to capture)
"""
import datetime
import glob
import html
import os
import shutil
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
ARGS = sys.argv[1:]


def arg(name, default):
    return ARGS[ARGS.index(name) + 1] if name in ARGS and ARGS.index(name) + 1 < len(ARGS) else default


def main():
    screen, app = arg("--screen", None), arg("--app", None)
    if not screen or not app:
        print(__doc__)
        return 1
    theme = arg("--theme", "light")
    if theme not in ("light", "dark"):
        raise SystemExit(f"FAIL  --theme is light or dark, not {theme!r}")
    # the newest copy tools/ui/design_snapshot.py kept of the design's artifact (7y6Jqt6ziLAsJTy4wwncFF, file artifact-386bc107-*)
    kept = sorted(glob.glob(os.path.expanduser("~/schema-forge-lab-private/ui-design/*/artifact-386bc107-*.html")))
    # --design FILE[#screen] (the first cut picks its screen by the address); --design-selector the part to capture
    design, _, anchor = os.path.expanduser(arg("--design", kept[-1] if kept else "")).partition("#")
    design = os.path.abspath(design)
    if not os.path.exists(design):
        raise SystemExit(f"FAIL  no copy of the design at {design}")
    selector = arg("--design-selector", f"s{screen}")
    out = os.path.expanduser(f"~/schema-forge-lab-private/ui-compare/{datetime.datetime.now():%Y%m%dT%H%M%S}-screen{screen}-{theme}")
    os.makedirs(out, mode=0o700, exist_ok=True)
    node = shutil.which("node")
    script = os.path.join(ROOT, "tools", "ui", "screen_capture.mjs")
    shots = {}
    click = arg("--click", "")
    for name, url, section in (("app", app, ""), ("design", f"file://{design}" + (f"#{anchor}" if anchor else ""), selector)):
        path = os.path.join(out, f"{name}.png")
        r = subprocess.run([node, script, url, path, section, theme] + ([click] if click and name == "app" else []), capture_output=True, text=True)
        if r.returncode:
            raise SystemExit(f"FAIL  capturing the {name}: {r.stderr.strip()[-800:]}")
        shots[name] = path
        print(f"  captured  the {name}: {path}")
    page = os.path.join(out, "side_by_side.html")
    with open(page, "w", encoding="utf-8") as f:
        f.write(f"<!doctype html><meta charset=utf-8><title>screen {html.escape(screen)}</title>"
                "<style>body{margin:0;font:14px system-ui;display:grid;grid-template-columns:1fr 1fr;gap:12px;padding:12px}"
                "figure{margin:0}img{width:100%;border:1px solid #ccc}</style>"
                f"<figure><figcaption>the app, screen {html.escape(screen)} ({theme})</figcaption><img src=app.png></figure>"
                f"<figure><figcaption>the design, screen {html.escape(screen)} ({theme})</figcaption><img src=design.png></figure>")
    print(f"pass  screen {screen}: both captured, side by side at {page}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
