#!/usr/bin/env python3
"""schema/schema_load_order.txt kept as the list of the source's files, each run whole in its order
(tools/sf/source_loader.py): the files it lists that still exist, in its order; then every file of a schema's folder
it does not list yet, in name order (a new table's, a new function's). A new table's file must come after every table
it references: where the name order does not give that, the install fails naming it, and
tools/local/schema_source_rebuild.py --plan prints the order. Run it after adding or removing a file.

  python3 tools/local/schema_load_order_update.py
"""
import glob
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SCHEMA = os.path.join(ROOT, "schema")
HEAD = ("# the files of the schema's source, each run whole, in this order, in one transaction (tools/sf/source_loader.py):\n"
        "# schemas, extensions, functions, then the tables, each after every table it references, so every key is\n"
        "# written inline in its CREATE TABLE; kept by tools/local/schema_load_order_update.py\n")


def main():
    path = os.path.join(SCHEMA, "schema_load_order.txt")
    old = [l.split("\t", 1)[0].strip() for l in open(path, encoding="utf-8")] if os.path.exists(path) else []
    held = sorted(os.path.relpath(f, SCHEMA) for f in glob.glob(os.path.join(SCHEMA, "*", "**", "*.sql"), recursive=True)
                  if not os.path.relpath(f, SCHEMA).startswith("dump/"))
    order = []
    for f in old:
        if f and not f.startswith("#") and f in held and f not in order:
            order.append(f)
    added = [f for f in held if f not in order]
    open(path, "w", encoding="utf-8").write(HEAD + "\n".join(order + added) + "\n")
    print(f"pass  schema/schema_load_order.txt: {len(order) + len(added)} files ({len(added)} added)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
