#!/usr/bin/env python3
"""Removes objects from the schema's source: each named file of schema/ (a table's, a function's) and every line of
schema/schema_load_order.txt that names it, so the source and its load order stay one (tools/sf/source_loader.py refuses a
load order naming a file that is not there, and a file it does not name). Then rewrite the lock from a fresh install (tools/local/installed_schema_lock.py
--write) and read its difference.

  python3 tools/local/schema_source_remove.py cortex/functions/register_table.sql [more files of schema/ ...]
"""
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SCHEMA = os.path.join(ROOT, "schema")


def main():
    files = sys.argv[1:]
    if not files:
        print(__doc__)
        return 1
    missing = [f for f in files if not os.path.exists(os.path.join(SCHEMA, f))]
    if missing:
        raise SystemExit(f"FAIL  not files of schema/: {', '.join(missing)}: nothing removed")
    path = os.path.join(SCHEMA, "schema_load_order.txt")
    lines = open(path, encoding="utf-8").read().splitlines()
    keep = [l for l in lines if l.split("\t", 1)[0] not in files]
    open(path, "w", encoding="utf-8").write("\n".join(keep) + "\n")
    for f in files:
        os.remove(os.path.join(SCHEMA, f))
    print(f"pass  removed {len(files)} files and their {len(lines) - len(keep)} parts from schema/schema_load_order.txt")
    return 0


if __name__ == "__main__":
    sys.exit(main())
