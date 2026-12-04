#!/usr/bin/env python3
"""Checks ui/screen_map.toml against the installed schema (rule structures-first): every table and table.column a
screen element reads or keeps must be in schema/dump/schema_forge.sql. One that is not is a gap the schema's design
closes before the lock: each listed with the screens that need it. Also lists every installed ui table no screen
reads or keeps (an orphan of an old design). Exit 1 on a gap or an orphan.

  python3 tools/ui/screen_map_check.py [--per-screen]
"""
import os
import re
import sys
import tomllib

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))


def installed():
    """Every installed table and its columns, from the committed dump of a fresh install."""
    text = open(os.path.join(ROOT, "schema", "dump", "schema_forge.sql"), encoding="utf-8").read()
    tables = {}
    # a table ends at its closing parenthesis, a partitioned one's followed by its PARTITION BY
    for m in re.finditer(r"^CREATE TABLE ([\w.]+) \(\n(.*?)\n\)(?:\s+PARTITION BY [^;\n]+)?;", text, re.M | re.S):
        cols = set()
        for line in m.group(2).splitlines():
            c = re.match(r'\s+"?(\w+)"? ', line)
            if c and c.group(1) != "CONSTRAINT":
                cols.add(c.group(1))
        tables[m.group(1)] = cols
    return tables


def main(argv):
    screens = tomllib.load(open(os.path.join(ROOT, "ui", "screen_map.toml"), "rb"))["screens"]
    have = installed()
    gaps, used, elements = {}, set(), 0
    for s in screens:
        for el in s["elements"]:
            elements += 1
            for ref in el.get("reads", []) + el.get("keeps", []):
                parts = ref.split(".")
                table, col = ".".join(parts[:2]), (parts[2] if len(parts) == 3 else None)
                used.add(table)
                if table not in have:
                    gaps.setdefault(f"table {table}", set()).add(s["n"])
                elif col and col not in have[table]:
                    gaps.setdefault(f"column {ref}", set()).add(s["n"])
            if not (el.get("reads") or el.get("keeps") or el.get("computed") or el.get("client")):
                gaps.setdefault(f"element with no source: {s['n']} {el['e']}", set()).add(s["n"])
            if "--per-screen" in argv:
                print(f"  {s['n']:2} {el['e']}: {', '.join(el.get('reads', []) + el.get('keeps', [])) or el.get('computed') or 'client: ' + el.get('client', '')}")
    orphans = sorted(t for t in have if t.startswith("ui.") and t not in used)
    print(f"screens: {len(screens)}; elements: {elements}; tables named: {len(used)}")
    for g, ns in sorted(gaps.items()):
        print(f"GAP     {g}: screens {', '.join(str(n) for n in sorted(ns))}")
    for t in orphans:
        print(f"ORPHAN  {t}: installed, and no screen reads or keeps it")
    ok = not gaps and not orphans
    print(f"{'pass' if ok else 'FAIL'}  screen map: {len(gaps)} gaps, {len(orphans)} orphan ui tables")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
