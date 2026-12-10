#!/usr/bin/env python3
"""Everything that must pass before a change is called done, in one command: the same here and in CI (specs/build_rules.xml
one-check). Each part runs when what it checks exists, so a part an objective adds joins on its own. The container
proofs of each objective are their own tool (tools/cortex/cortex_proofs.py), run by CI beside this one.

  python3 tools/repository_rules_check.py
"""
import glob
import os
import re
import subprocess
import sys
import xml.etree.ElementTree as ET
from html.parser import HTMLParser

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PRIVATE = r"core_manager|core_services|gdx_services|mq_services|sec_testdb|cr_debug|piaalcm|piaclws|GDXClients|ClientKey"
NAMED_MD = {"README.md", "CONTRIBUTING.md", "CODE_OF_CONDUCT.md", "AGENTS.md", "CLAUDE.md", ".github/copilot-instructions.md"}
GENERATED = ["site", "AGENTS.md", "CLAUDE.md", ".github/copilot-instructions.md"]
# rule descriptive-names: a file's name says what it holds, never a bare generic word
GENERIC = {"sql", "show", "build", "read", "load", "rows", "store", "types", "quote", "utils", "util", "common", "all",
           "rules", "root", "model", "error", "errors", "brief", "lock", "lessons", "docs", "home", "template", "landing",
           "reader", "writer", "roundtrip", "stored", "survey", "flavors", "dump", "ids", "history", "refusals", "samples",
           "install", "qa", "cleanup", "containers", "licences", "objectives", "servers", "bell", "endpoint", "versions",
           "connections", "engines", "market", "perspectives", "cdc", "mysql", "postgresql", "plugin", "fixture", "schema",
           "catalog", "helpers", "misc", "data", "config", "index", "main", "lib", "check", "test", "tests", "mod", "owner"}
# the names a tool or a hook finds by name, kept as they are
NAMED_BY_TOOLS = {"lib.rs", "main.rs", "mod.rs", "__init__.py", "README.md", "README.xml"}
NAMED_PATHS = {".github/ISSUE_TEMPLATE/config.yml", "ui/index.html"}  # ui/index.html: the page Vite builds the UI from, by that name


def brief_problems():
    """The brief (site/agents.xml) lists, under ready, queued and ahead, exactly the sequence's tasks not done."""
    sequence = ET.parse(os.path.join(ROOT, "specs", "spec_root.xml")).getroot().find("sequence").findall("task")
    open_tasks = {t.get("id") for t in sequence if t.get("state") != "done"}
    brief = ET.parse(os.path.join(ROOT, "site", "agents.xml")).getroot()
    listed = {t.get("id") for part in ("ready", "queued", "ahead") for el in brief.iter(part) for t in el.findall("task")}
    out = [f"the brief does not list {t}, which the sequence has not done" for t in sorted(open_tasks - listed)]
    out += [f"the brief lists {t}, which the sequence says is done" for t in sorted(listed - open_tasks)]
    return out


def decision_paths():
    """Every path a decision's where names exists, unless it is written as planned: (not built yet) or parked: (kept
    off main, as the rules' lab is). A bare file name after a path is in that path's folder (schema/cortex/branches.sql;
    turns.sql); a pattern (engines/<engine>, engines/*/README.xml) names no one path and is not checked."""
    out = []
    root = ET.parse(os.path.join(ROOT, "specs", "spec_root.xml")).getroot()
    for d in root.iter("decision"):
        folder = ""
        for part in (d.get("where") or "").split(";"):
            part = part.strip()
            if part.startswith(("planned:", "parked:")):
                continue
            for word in part.split():
                word = word.strip(",()")
                if "<" in word or "*" in word:
                    continue
                if "/" in word:
                    path = word.rstrip("/").replace("/**", "").replace("/*", "")
                    folder = os.path.dirname(path) if "." in os.path.basename(path) else path
                elif re.fullmatch(r"[\w-]+\.(sql|rs|py|xml|toml|json)", word) and folder:
                    path = os.path.join(folder, word)
                else:
                    continue
                if not os.path.exists(os.path.join(ROOT, path)):
                    out.append(f"decision {d.get('id')}: {path} does not exist (write it as planned: if it is not built yet)")
    return out


def generic_names(files):
    """Tracked files named with a bare generic word. Kept: the names tools find (Cargo, Python, README), GitHub's
    issue template config, the generated site, and a schema folder's table files, each named exactly as the table it
    makes."""
    out = []
    for f in files:
        name = os.path.basename(f)
        stem = name.split(".")[0].lower()
        if not f or f.startswith("site/") or name in NAMED_BY_TOOLS or f in NAMED_PATHS:
            continue
        if f.endswith(".sql") and "/schema/" in f"/{f}":
            continue
        if stem in GENERIC:
            out.append(f)
    return out


def git(*args):
    return subprocess.run(["git", *args], cwd=ROOT, capture_output=True, text=True).stdout


def step(name):
    print(f"\n== {name}", flush=True)


def fail(msg):
    print(msg)
    print("\nFAIL  tools/repository_rules_check.py")
    sys.exit(1)


class Page(HTMLParser):
    """A page's ids, its links to #anchors, and its links to the site's own pages that open a new tab."""

    def __init__(self):
        super().__init__()
        self.ids, self.anchors, self.new_tab = [], [], []

    def handle_starttag(self, tag, attrs):
        a = dict(attrs)
        if a.get("id"):
            self.ids.append(a["id"])
        href = a.get("href") or ""
        if tag == "a" and href.startswith("#") and len(href) > 1:
            self.anchors.append(href[1:])
        if tag == "a" and a.get("target") == "_blank" and (href.endswith(".html") or href.startswith("#")) and not href.startswith("http"):
            self.new_tab.append(href)


def site_problems():
    out = []
    for path in sorted(glob.glob(os.path.join(ROOT, "site", "*.html"))):
        p = Page()
        p.feed(open(path, encoding="utf-8").read())
        name = os.path.relpath(path, ROOT)
        seen = set()
        for i in p.ids:
            if i in seen:
                out.append(f"{name}: the id {i} is used twice")
            seen.add(i)
        out += [f"{name}: #{a} names no id on the page" for a in sorted(set(p.anchors)) if a not in seen]
        out += [f"{name}: {h} opens a page of the site in a new tab" for h in sorted(set(p.new_tab))]
    return out


def main():
    step("No private name in any tracked file")
    hits = git("grep", "-nIiE", PRIVATE, "--", ".", ":!site", ":!tools/repository_rules_check.py")
    if hits:
        fail(hits + "a private name is in a tracked file")
    print("none")

    step("XML for everything: Markdown only where a tool looks for it by name (specs/spec_root.xml, decision xml-for-agents)")
    files = git("ls-files", "--cached", "--others", "--exclude-standard").split("\n")
    stray = [f for f in files if f.endswith(".md") and f not in NAMED_MD]
    mentions = [m for m in git("grep", "-nIoE", r"[A-Za-z0-9_./-]+\.md([^A-Za-z0-9_]|$)", "--", ".", ":!site", ":!specs/reviews").splitlines()
                if not re.search(r":([A-Za-z0-9_./-]*/)?(README|CONTRIBUTING|CODE_OF_CONDUCT|CHANGELOG|AGENTS|CLAUDE|copilot-instructions)\.md([^A-Za-z0-9_]|$)", m)]
    if stray or mentions:
        fail("\n".join([f"a Markdown file a tool does not look for: {s}" for s in stray] + [f"names a Markdown file: {m}" for m in mentions])
             + "\nwrite it as XML (docs/*.xml, rendered for people by docs/pages/doc_pages.py) and name that")
    for f in files:
        if f.endswith(".xml") and os.path.exists(os.path.join(ROOT, f)):
            try:
                ET.parse(os.path.join(ROOT, f))
            except ET.ParseError as e:
                fail(f"{f}: not XML ({e})")
    print("no stray Markdown; every XML file parses")

    step("Descriptive names: no file named with a bare generic word (specs/build_rules.xml descriptive-names)")
    bad = generic_names(git("ls-files", "--cached", "--others", "--exclude-standard").split("\n"))
    if bad:
        fail("\n".join(f"a generic name: {f}" for f in bad) + "\nname it for what it holds, with tools/rename_files.py")
    print("every file named for what it holds")

    step("The schema's source: every file of schema/schema_load_order.txt there and listed, each a definition with no ALTER but row security's (tools/sf/source_loader.py)")
    sys.path.insert(0, os.path.join(ROOT, "tools"))
    from sf.source_loader import manifest
    print(f"{len(manifest())} files, each listed, each a definition")

    step("The tools against the spec: every tool in specs/spec_root.xml's registry in its own words, every tool the spec names there (tools/spec_tools_check.py)")
    r = subprocess.run([sys.executable, os.path.join(ROOT, "tools", "spec_tools_check.py")], cwd=ROOT, capture_output=True, text=True)
    if r.returncode:
        fail(r.stdout[-1500:] + r.stderr[-500:])
    print(r.stdout.strip().splitlines()[-1])

    step("The SRS follows the code: every table and function of the source named with its group in the spec, and a change of the code changing the spec too (tools/srs_follows_code_check.py, decision srs-follows-code)")
    r = subprocess.run([sys.executable, os.path.join(ROOT, "tools", "srs_follows_code_check.py")], cwd=ROOT, capture_output=True, text=True)
    if r.returncode:
        fail(r.stdout[-2500:] + r.stderr[-500:])
    print(r.stdout.strip().splitlines()[-1])

    step("Every path a decision names exists, or is written as planned:")
    missing = decision_paths()
    if missing:
        fail("\n".join(missing))
    print("every decision's paths exist")

    step("Generated files: the pages, the site and the agent files are what their sources render")
    r = subprocess.run([sys.executable, os.path.join(ROOT, "tools", "build_site.py")], cwd=ROOT, capture_output=True, text=True)
    if r.returncode:
        fail(r.stdout[-800:] + r.stderr[-800:])
    changed = git("status", "--porcelain", "--", *GENERATED)
    if changed:
        fail(changed + "these differ from what specs/, the owners' folders and docs/pages render: run python3 tools/build_site.py and commit them")
    print("every generated file is current")

    step("The resume's files: the PDF measured with known widths and links clean, the JSON dates years, every format with the same roles and addresses (tools/resume_files_check.py)")
    r = subprocess.run([sys.executable, os.path.join(ROOT, "tools", "resume_files_check.py")], cwd=ROOT, capture_output=True, text=True)
    if r.returncode:
        fail(r.stdout[-1500:] + r.stderr[-500:])
    print(r.stdout.strip().splitlines()[-1])

    step("The brief tells agents what is open: it lists exactly the sequence's tasks not done")
    wrong = brief_problems()
    if wrong:
        fail("\n".join(wrong) + "\nthe renderer (docs/pages/agent_brief_page.py) reads the sequence wrong")
    print("the brief lists every open task and no done one")

    step("The site's pages: every id unique, every #anchor found on its page, no page of the site opened in a new tab")
    problems = site_problems()
    if problems:
        fail("\n".join(problems[:20]))
    print(f"{len(glob.glob(os.path.join(ROOT, 'site', '*.html')))} pages: none")

    step("All checks passed")
    return 0


if __name__ == "__main__":
    sys.exit(main())
