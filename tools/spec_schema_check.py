#!/usr/bin/env python3
"""The last link of the chain (spec → schema → container → local → container → spec): what the spec says of the schema
against what the source installs (schema/dump/schema_forge_inventory.tsv, a fresh install of the source).

  1. every object the spec names: a name schema.object of an installed schema (cortex, engine_mysql, knowledge,
     insight, ui, workspace, sonar), written in specs/, docs/ or README.md, is a table, view, function or column the source installs;
     a name in a part marked planned: (a decision's where, a sentence saying planned) is left out
  2. every count the README states of the store: its tables and objects in all, and each schema's tables

  python3 tools/spec_schema_check.py
"""
import glob
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SCHEMAS = ("cortex", "engine_mysql", "knowledge", "insight", "ui", "workspace", "sonar")
NAME = re.compile(r"\b(" + "|".join(SCHEMAS) + r")\.([a-z_][a-z0-9_]*)(?:\.([a-z_][a-z0-9_]*))?\b")


def installed():
    """{(schema, object)} and {(schema, table, column)} the source installs, and the counts."""
    objects, columns, tables, total = set(), set(), {}, 0
    for line in open(os.path.join(ROOT, "schema", "dump", "schema_forge_inventory.tsv"), encoding="utf-8"):
        if line.startswith("#") or not line.strip():
            continue
        total += 1
        kind, name, _ = line.split("\t", 2)
        if kind in ("table", "view", "materialized-view"):
            s, t = name.split(".", 1)
            objects.add((s, t))
            if kind == "table":
                tables[s] = tables.get(s, 0) + 1
        elif kind == "function":
            s, rest = name.split(".", 1)
            objects.add((s, rest.split("(")[0]))
        elif kind == "column":
            s, t, c = name.split(".", 2)
            columns.add((s, t, c))
    return objects, columns, tables, total


def planned(text, at):
    """True when the name at this place stands in a part marked planned: the clause of a where attribute after
    planned:, or the sentence it is in saying planned, later, next or removed."""
    start = max(text.rfind(";", 0, at), text.rfind('"', 0, at), text.rfind(". ", 0, at), text.rfind("\n", 0, at))
    clause = text[start:at]
    sentence = text[max(text.rfind(". ", 0, at), text.rfind("\n", 0, at)):text.find(". ", at) if text.find(". ", at) > 0 else len(text)]
    return "planned:" in clause or re.search(r"\b(planned|later|next|removed|replaced|dropped|was|were|once|old|not built|until|after objective|comes with)\b",
                                             sentence) is not None


def replaced_decisions(text):
    """The spans of decisions the spec marks replaced: what they name is history, not the spec of what is built."""
    return [(m.start(), m.end()) for m in re.finditer(r'<decision [^>]*status="replaced"[^>]*>.*?</decision>', text, re.S)]


def main():
    objects, columns, tables, total = installed()
    files = sorted(glob.glob(os.path.join(ROOT, "specs", "**", "*.xml"), recursive=True) + glob.glob(os.path.join(ROOT, "docs", "*.xml"))
                   + [os.path.join(ROOT, "README.md")])
    bad = []
    named = 0
    for f in files:
        text = open(f, encoding="utf-8").read()
        rel = os.path.relpath(f, ROOT)
        if rel.startswith("specs/tasks/") or "incident_" in rel:
            continue  # a task file and an incident report are records of their time, not the spec of what is built
        history = replaced_decisions(text)
        for m in NAME.finditer(text):
            s, o, c = m.groups()
            named += 1
            if any(a <= m.start() < b for a, b in history):
                continue
            if (s, o) in objects or (c and (s, o, c) in columns) or planned(text, m.start()):
                continue
            # a column named by table.column, or a file name (cortex.sql), is not an object
            if o in ("sql", "rs", "py", "xml", "toml"):
                continue
            bad.append(f"{rel}: {m.group(0)} is not installed by the source")
    print(f"  1. names of the schema in the spec: {named} read, {len(bad)} not installed")
    readme = open(os.path.join(ROOT, "README.md"), encoding="utf-8").read()
    counts = []
    m = re.search(r"([\d,]+)\s+tables and ([\d,]+) objects", readme.replace("\n  ", " "))
    if m:
        counts.append(("tables in all", int(m.group(1).replace(",", "")), sum(tables.values())))
        counts.append(("objects in all", int(m.group(2).replace(",", "")), total))
    else:
        bad.append("README.md: states no count of the store's tables and objects")
    for s in SCHEMAS:
        for m in re.finditer(r"`" + s + r"` \((\d+) tables", readme):
            counts.append((f"{s}'s tables", int(m.group(1)), tables.get(s, 0)))
    for what, said, have in counts:
        print(f"  {'pass' if said == have else 'FAIL'}  2. {what}: the README says {said}, the source installs {have}")
        if said != have:
            bad.append(f"README.md: {what} {said}, the source installs {have}")
    for b in bad:
        print(f"  FAIL  {b}")
    print(f"{'pass' if not bad else 'FAIL'}  the spec against the schema: {len(bad)} findings")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
