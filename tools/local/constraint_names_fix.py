#!/usr/bin/env python3
"""Renames in the source every constraint not named as PostgreSQL names its own (schema QA check 25): a check
<table>_<the first column it reads>_check, numbered when two on the table would take one name (as PostgreSQL does), a numbered one (constraints_check2) or one named by hand (constraint_columns_target)
alike. The source is installed into a container made for the run to read each check's columns; each rename is made in
its table's file only (schema/<schema>/tables/<table>.sql: its CONSTRAINT clause in the CREATE TABLE, a comment on it),
refused when a new name would be taken twice or cut at 63 characters. Every other file of the repository naming an
old name is listed: a reader to change with it (rule no-unread-reader). Then rewrite the lock
(tools/local/installed_schema_lock.py --write) and run the circle of trust.

  python3 tools/local/constraint_names_fix.py [--dry-run]
"""
import os
import re
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.dirname(HERE))
from sf import source_loader  # noqa: E402
from sf.store_container import Store  # noqa: E402

ARGS = sys.argv[1:]
SCHEMA_DIR = source_loader.SCHEMA
ROOT = os.path.dirname(SCHEMA_DIR)

FIND = """
SELECT n.nspname, c.relname, k.conname,
       coalesce((SELECT a.attname FROM pg_attribute a WHERE a.attrelid = k.conrelid AND a.attnum = k.conkey[1]), '')
FROM pg_constraint k JOIN pg_class c ON c.oid = k.conrelid JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE k.contype = 'c' AND n.nspname IN ({schemas}) AND NOT (k.conname LIKE c.relname || '\\_%' AND k.conname ~ '_check[0-9]*$')
ORDER BY 1, 2, 3;
"""
TAKEN = """SELECT n.nspname, c.relname, k.conname FROM pg_constraint k JOIN pg_class c ON c.oid = k.conrelid
JOIN pg_namespace n ON n.oid = c.relnamespace WHERE n.nspname IN ({schemas});"""


def new_name(table, old, cols):
    """<table>_<columns>_check; a check named by hand keeps its words, ended in _check."""
    if re.fullmatch(rf"{re.escape(table)}_check\d*", old):
        return f"{table}_{cols}_check" if cols else f"{table}_row_check"
    return f"{old}_check" if old.startswith(f"{table}_") else f"{table}_{old}_check"


def main():
    schemas = sorted(d for d in os.listdir(SCHEMA_DIR) if os.path.isdir(os.path.join(SCHEMA_DIR, d, "tables")))
    quoted = ", ".join(f"'{s}'" for s in schemas)
    with Store("sf-constraint-names") as store:
        source_loader.install_all(store)
        found = [l.split("|") for l in store.sql(FIND.format(schemas=quoted))[1].splitlines() if l]
        taken = {tuple(l.split("|")) for l in store.sql(TAKEN.format(schemas=quoted))[1].splitlines() if l}
    renames, names = [], {(ns, t, k) for ns, t, k in taken}
    for ns, table, old, cols in found:
        name = new_name(table, old, cols)
        base, i = name, 2
        while (ns, table, name) in names:  # two checks on the same columns: the second takes a number, as PostgreSQL does
            name = re.sub(r"_check$", f"_check{i}", base) if i > 1 else base
            i += 1
        if len(name) > 63:
            raise SystemExit(f"FAIL  {ns}.{table} {old} -> {name}: longer than 63, PostgreSQL would cut it; name it by hand")
        names.discard((ns, table, old))
        names.add((ns, table, name))
        renames.append((ns, table, old, name))
    for ns, table, old, name in renames:
        path = os.path.join(SCHEMA_DIR, ns, "tables", f"{table}.sql")
        text = open(path, encoding="utf-8").read()
        changed = re.sub(rf"(?<![\w$]){re.escape(old)}(?![\w$])", name, text)
        if changed == text:
            raise SystemExit(f"FAIL  {old} is not in {os.path.relpath(path, ROOT)}: nothing renamed")
        print(f"  {'would rename' if '--dry-run' in ARGS else 'renamed'}  {ns}.{table} {old} -> {name}")
        if "--dry-run" not in ARGS:
            with open(path, "w", encoding="utf-8") as f:
                f.write(changed)
    readers = []
    for ns, table, old, name in renames:
        r = subprocess.run(["git", "grep", "-n", "-w", old, "--", ".", ":!schema", ":!site"], cwd=ROOT, capture_output=True, text=True)
        readers += [f"{l}   (now {name})" for l in r.stdout.splitlines()]
    print(f"  other files naming an old name: {len(readers)}")
    for l in readers:
        print(f"    {l[:220]}")
    print(f"pass  {len(renames)} constraints {'to rename' if '--dry-run' in ARGS else 'renamed'}; next: python3 tools/local/installed_schema_lock.py --write")
    return 0


if __name__ == "__main__":
    sys.exit(main())
