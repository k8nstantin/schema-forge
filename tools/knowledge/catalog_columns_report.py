#!/usr/bin/env python3
"""Prints catalog tables' columns as every kept harvest of an engine has them (the folder SF_HARVESTS names,
~/schema-forge-harvests by default): each
column in its place, its type, the versions that have it, and its type on each where they differ. For designing a
table from what the engine's own catalog holds (rule structures-first). Changes nothing.

  python3 tools/knowledge/catalog_columns_report.py TABLE[,TABLE...] [--engine mysql]

  e.g. information_schema.PLUGINS,mysql.plugin
"""
import json
import os
import sys

FOLDER = os.path.expanduser(os.environ.get("SF_HARVESTS") or "~/schema-forge-harvests")


def line(version):
    return ".".join(version.split(".")[:2])


def main(argv):
    if not argv or argv[0].startswith("--"):
        print(__doc__)
        return 2
    engine = argv[argv.index("--engine") + 1] if "--engine" in argv else "mysql"
    harvests = []
    for root, _, files in os.walk(os.path.join(FOLDER, f"engine={engine}")):
        for f in sorted(files):
            if f.endswith(".json"):
                h = json.load(open(os.path.join(root, f)))
                harvests.append((h["version"][0], h["kinds"]["catalog_column"]["rows"]))
    if not harvests:
        print(f"no kept harvest of {engine} in {FOLDER}")
        return 1
    harvests.sort(key=lambda x: [int(p) for p in x[0].split(".")])
    for table in argv[0].split(","):
        cols = {}
        for version, rows in harvests:
            for key, rec in rows.items():
                if key.startswith(table + ".") and key.count(".") == 2:
                    c = cols.setdefault(key.split(".")[2], {"pos": int(rec["position"]), "on": {}})
                    c["on"][version] = rec["column_type"]
        have = [line(v) for v, rows in harvests if any(k.startswith(table + ".") for k in rows)]
        print(f"== {table}  [{', '.join(have) or 'on no version harvested'}]")
        for name, c in sorted(cols.items(), key=lambda x: x[1]["pos"]):
            types = sorted(set(c["on"].values()))
            on = ", ".join(line(v) for v in c["on"])
            print(f"   {name}  {types[0] if len(types) == 1 else ' | '.join(f'{line(v)} {t}' for v, t in c['on'].items())}  [{on}]")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
