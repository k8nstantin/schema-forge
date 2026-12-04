#!/usr/bin/env python3
"""Every design Home has had, oldest first, set on one page for the owner to choose from: each as an image (or its text
where only text was kept), with its date, where it lives and what Home offered in it. The images and the page go to
~/schema-forge-lab-private/ui-compare/<time>-home-history/, never into the repository (the redrawn design holds the
owner's private schema's names).

  python3 tools/ui/home_design_history.py
"""
import datetime
import glob
import html
import os
import re
import shutil
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
CAPTURE = os.path.join(ROOT, "tools", "ui", "screen_capture.mjs")


def capture(url, out, selector):
    r = subprocess.run([shutil.which("node"), CAPTURE, url, out, selector, "light"], capture_output=True, text=True)
    if r.returncode:
        raise SystemExit(f"FAIL  capturing {url} {selector}: {r.stderr.strip()[-600:]}")
    print(f"  captured  {out}")


def main():
    out = os.path.expanduser(f"~/schema-forge-lab-private/ui-compare/{datetime.datetime.now():%Y%m%dT%H%M%S}-home-history")
    os.makedirs(out, mode=0o700, exist_ok=True)
    shutil.copy(os.path.join(ROOT, "docs", "screenshots", "home_screen.jpg"), os.path.join(out, "1-built-2026-11-21.jpg"))
    text = open(os.path.join(ROOT, "docs", "canvas_perspectives.xml"), encoding="utf-8").read()
    sketch = re.search(r'<section title="Entering the app: Home">.*?<!\[CDATA\[(.*?)\]\]>', text, re.S).group(1)
    proto = "file://" + os.path.join(ROOT, "docs", "prototypes", "ui_first_cut_screens_v2.html")
    # the first-cut page shows one screen at a time, chosen by its address
    capture(proto + "#home", os.path.join(out, "3a-first-cut-home.png"), "#s-home .frame")
    capture(proto + "#new", os.path.join(out, "3b-first-cut-new-schema.png"), "#s-new .frame")
    kept = sorted(glob.glob(os.path.expanduser("~/schema-forge-lab-private/ui-design/*/artifact-386bc107-*.html")))
    if kept:
        capture("file://" + kept[-1], os.path.join(out, "5-redrawn-screen-1.png"), "#s1 .win")
    capture("http://127.0.0.1:5173/#/", os.path.join(out, "6-built-today.png"), "#root .app")
    steps = [
        ("1 · 2026-11-21 · the built app, \"What do you want to work on?\"", "docs/screenshots/home_screen.jpg (commit 7dbbb8e); code at tag ui-2026-11-22",
         "New schema (Create a schema) · Open a schema (the list, Open a file or folder…) · Rules (Manage rules)", ["1-built-2026-11-21.jpg"], None),
        ("2 · 2026-11-24 · a text sketch in the design doc", "docs/canvas_perspectives.xml, Entering the app: Home",
         "+ New schema · Working on · All schemas · Standards · Pipelines", [], sketch),
        ("3 · 2026-12-02 · the first-cut mockups", "docs/prototypes/ui_first_cut_screens_v2.html, screens 01 and 04",
         "schema cards opened with a click, each with SQL, Map, Delete · + New schema: How do you want to start? From a database / From scratch",
         ["3a-first-cut-home.png", "3b-first-cut-new-schema.png"], None),
        ("4 · 2026-12-02 · the SF-88 built app, removed the same day", "commit 4f54ea3, canvas/src/home_view.tsx: no picture was kept",
         "No schema yet · Working on · All schemas · + New schema", [], None),
        ("5 · 2026-12-03 · \"SchemaForge, redrawn\", screen 1", "artifact 7y6Jqt6ziLAsJTy4wwncFF (a private copy)",
         "Your schemas with make-up bars · Continue your walk · Sources · Running", ["5-redrawn-screen-1.png"] if kept else [], None),
        ("6 · today · built from 5", "ui/src/home_screen.tsx at http://127.0.0.1:5173/", "the same as 5, on your store", ["6-built-today.png"], None),
    ]
    page = os.path.join(out, "home_history.html")
    with open(page, "w", encoding="utf-8") as f:
        f.write("<!doctype html><meta charset=utf-8><title>Home, every design</title><style>body{margin:0;padding:16px;font:14px system-ui;"
                "max-width:1500px}section{margin:0 0 36px}h2{margin:0 0 4px}p{margin:2px 0;color:#555}img{max-width:100%;border:1px solid #ccc;"
                "margin-top:8px}pre{background:#f4f4f4;padding:10px;overflow:auto}</style>")
        for title, where, offers, images, pre in steps:
            f.write(f"<section><h2>{html.escape(title)}</h2><p>{html.escape(where)}</p><p><b>Offers:</b> {html.escape(offers)}</p>")
            f.writelines(f"<img src='{i}'>" for i in images)
            if pre:
                f.write(f"<pre>{html.escape(pre)}</pre>")
            f.write("</section>")
    print(f"pass  Home's designs, oldest first: {page}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
