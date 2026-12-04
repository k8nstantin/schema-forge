#!/usr/bin/env python3
"""Checks engines/mysql/catalog_map.toml against MySQL's own catalog (rule structures-first): every table of
information_schema, mysql, performance_schema and sys on every kept harvest (the folder SF_HARVESTS names,
~/schema-forge-harvests by default) is
classed (design, knowledge, live or derived); every entry names a table some harvest has; every design or knowledge
entry names where it goes; every table it goes to, and every table its other sources (a statement, a variable, a
probe, the server's binary) go to, is in the installed schema (schema/dump/schema_forge.sql); and every installed
engine_mysql table is reached by one of them (no orphan). The
tables it goes to that the schema lacks are the gap the design must close: listed, with engine_mysql's one total as
installed and as the map needs it. Exit 1 on an unclassed table, a stray entry or a gap.

  python3 tools/mysql/catalog_map_check.py [--per-table]
"""
import fnmatch
import json
import os
import re
import sys
import tomllib
from collections import Counter

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
FOLDER = os.path.expanduser(os.environ.get("SF_HARVESTS") or "~/schema-forge-harvests")


def main(argv):
    entries = tomllib.load(open(os.path.join(ROOT, "engines", "mysql", "catalog_map.toml"), "rb"))["tables"]
    exact = {e["t"]: e for e in entries if "*" not in e["t"]}
    patterns = [e for e in entries if "*" in e["t"]]
    versions = {}
    for root, _, files in os.walk(os.path.join(FOLDER, "engine=mysql")):
        for f in files:
            if f.endswith(".json"):
                h = json.load(open(os.path.join(root, f)))
                tables = {".".join(k.split(".")[:2]) for k in h["kinds"]["catalog_column"]["rows"]}
                versions.setdefault(h["version"][0], set()).update(tables)
    if not versions:
        print(f"FAIL  no kept harvest of mysql in {FOLDER}")
        return 1
    every = set().union(*versions.values())
    installed = set(re.findall(r"^CREATE TABLE (\w+\.\w+) ", open(os.path.join(ROOT, "schema", "dump", "schema_forge.sql")).read(), re.M))
    bad, classes, needed, where = [], Counter(), set(), {}
    for t in sorted(every):
        e = exact.get(t) or next((p for p in patterns if fnmatch.fnmatchcase(t, p["t"])), None)
        if e is None:
            bad.append(f"unclassed: {t} (on {', '.join(v for v in sorted(versions) if t in versions[v])})")
            continue
        classes[e["class"]] += 1
        if e["class"] not in ("design", "knowledge", "live", "derived", "layer"):
            bad.append(f"{t}: no such class {e['class']}")
        if e["class"] in ("design", "knowledge", "layer") and not e.get("to"):
            bad.append(f"{t}: {e['class']} with no table it goes to")
        if e["class"] in ("live", "derived") and not e.get("why"):
            bad.append(f"{t}: {e['class']} with no reason")
        for x in e.get("to", []):
            needed.add(x)
            where.setdefault(x, []).append(t)
        if "--per-table" in argv:
            print(f"  {e['class']:9} {t}  -> {', '.join(e.get('to', [])) or e.get('why', '')}")
    for s in tomllib.load(open(os.path.join(ROOT, "engines", "mysql", "catalog_map.toml"), "rb")).get("sources", []):
        classes[f"{s['class']} (other source)"] += 1
        for x in s.get("to", []):
            needed.add(x)
            where.setdefault(x, []).append(s["s"])
    stray = sorted(t for t in exact if t not in every)
    bad += [f"stray entry, on no harvested version: {t}" for t in stray]
    gap = sorted(x for x in needed if x not in installed)
    em_installed = sorted(x for x in installed if x.startswith("engine_mysql."))
    em_needed = sorted(set(em_installed) | {x for x in needed if x.startswith("engine_mysql.")})
    # the declaration's names, against the installed schema: every kind's facts table, every trait's table and column
    dec = tomllib.load(open(os.path.join(ROOT, "engines", "mysql", "knowledge_declaration.toml"), "rb"))
    columns = {}
    # a table ends at its closing parenthesis, a partitioned one's followed by its PARTITION BY
    for m in re.finditer(r"^CREATE TABLE (\w+\.\w+) \(\n(.*?)\n\)(?:\s+PARTITION BY [^;\n]+)?;", open(os.path.join(ROOT, "schema", "dump", "schema_forge.sql")).read(), re.M | re.S):
        columns[m.group(1)] = {c.group(1) for c in re.finditer(r'^\s+"?(\w+)"? ', m.group(2), re.M)}
    bad += [f"kind {k['key']}: its facts table {k['facts']} is not installed" for k in dec["kinds"] if k["facts"] not in installed]
    bad += [f"trait {t['key']}: {t['table']}.{t['column']} is not installed" for t in dec["traits"] if t["column"] not in columns.get(t["table"], set())]
    # the other way: an installed engine_mysql table no source reaches holds what MySQL never says
    bad += [f"orphan: {x} is installed and no catalog table or source of the map reaches it" for x in em_installed if x not in needed]
    print(f"versions: {', '.join(sorted(versions))}; catalog tables: {len(every)}; classed: "
          + ", ".join(f"{c} {n}" for c, n in sorted(classes.items())))
    for line in bad:
        print(f"FAIL  {line}")
    for x in gap:
        print(f"GAP   {x}: the schema has no such table; from {', '.join(where[x])}")
    print(f"engine_mysql: {len(em_installed)} tables installed; {len(em_needed)} with every table the map needs")
    ok = not bad and not gap
    print(f"{'pass' if ok else 'FAIL'}  catalog map: {len(bad)} findings, {len(gap)} tables missing from the schema")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
