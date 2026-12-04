#!/usr/bin/env python3
"""Every picture of the app the project ever kept, on one page, for the owner to find a design by eye: each image file
in the repository's whole git history (removed ones taken from the last commit that held them), each image in
~/schema-forge-lab-private, and each design page (docs/prototypes/*.html and the private design copies) shown whole in a
frame to scroll. The page and its copies go to ~/schema-forge-lab-private/ui-compare/<time>-gallery/, never into the
repository (the private copies hold the owner's private schema's names).

  python3 tools/ui/design_image_gallery.py
"""
import datetime
import glob
import html
import os
import shutil
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
PRIVATE = os.path.expanduser("~/schema-forge-lab-private")
IMAGE = (".png", ".jpg", ".jpeg", ".gif", ".webp")


def git(*args, raw=False):
    r = subprocess.run(["git", *args], cwd=ROOT, capture_output=True)
    return r.returncode, (r.stdout if raw else r.stdout.decode("utf-8", "replace"))


def history_images():
    """(path, date, commit, bytes) for every image path git ever held, from the newest commit that still holds it."""
    _, names = git("log", "--all", "--name-only", "--format=")
    out = []
    for path in sorted({n for n in names.splitlines() if n.lower().endswith(IMAGE)}):
        _, log = git("log", "--all", "--format=%h %ad", "--date=short", "--", path)
        for line in log.splitlines():
            commit, date = line.split(" ", 1)
            code, blob = git("show", f"{commit}:{path}", raw=True)
            if code == 0:
                out.append((path, date, commit, blob))
                break
    return out


def main():
    out = os.path.expanduser(f"~/schema-forge-lab-private/ui-compare/{datetime.datetime.now():%Y%m%dT%H%M%S}-gallery")
    os.makedirs(out, mode=0o700, exist_ok=True)
    items = []
    for i, (path, date, commit, blob) in enumerate(history_images(), 1):
        name = f"git-{i:02d}-{os.path.basename(path)}"
        with open(os.path.join(out, name), "wb") as f:
            f.write(blob)
        present = os.path.exists(os.path.join(ROOT, path))
        items.append(("img", name, f"{path} · {date} · commit {commit}{'' if present else ' · removed since'}"))
    for path in sorted(p for p in glob.glob(os.path.join(PRIVATE, "**", "*"), recursive=True)
                       if p.lower().endswith(IMAGE) and "/ui-compare/" not in p):
        name = f"private-{len(items) + 1:02d}-{os.path.basename(path)}"
        shutil.copy(path, os.path.join(out, name))
        items.append(("img", name, f"{path.replace(os.path.expanduser('~'), '~')} (private)"))
    pages = sorted(glob.glob(os.path.join(ROOT, "docs", "prototypes", "*.html"))) + \
        sorted(p for p in glob.glob(os.path.join(PRIVATE, "ui-design", "*", "*.html")))
    for path in pages:
        _, date = git("log", "-1", "--format=%ad", "--date=short", "--", path) if path.startswith(ROOT) else (0, "")
        label = path.replace(ROOT + "/", "").replace(os.path.expanduser("~"), "~")
        items.append(("page", "file://" + path, f"{label}{' · ' + date.strip() if date.strip() else ''} (a design page: scroll it)"))
    page = os.path.join(out, "gallery.html")
    with open(page, "w", encoding="utf-8") as f:
        f.write("<!doctype html><meta charset=utf-8><title>Every picture of the app</title><style>body{margin:0;padding:16px;font:14px system-ui}"
                "figure{margin:0 0 32px}figcaption{font-weight:600;margin-bottom:6px}img{max-width:100%;border:1px solid #ccc}"
                "iframe{width:100%;height:900px;border:1px solid #ccc}</style>"
                f"<h1>Every picture of the app: {len(items)}</h1>")
        for n, (kind, src, label) in enumerate(items, 1):
            body = f"<img src='{html.escape(src)}'>" if kind == "img" else f"<iframe src='{html.escape(src)}'></iframe>"
            f.write(f"<figure><figcaption>{n}. {html.escape(label)}</figcaption>{body}</figure>")
    print(f"  {sum(k == 'img' for k, _, _ in items)} images, {sum(k == 'page' for k, _, _ in items)} design pages")
    print(f"pass  every picture of the app on one page: {page}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
