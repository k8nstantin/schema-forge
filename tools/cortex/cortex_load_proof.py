#!/usr/bin/env python3
"""Installs the source into a fresh PostgreSQL 18 store and checks what the database holds of the cortex: a table for
every file of schema/cortex/tables and no other, a function for every file of schema/cortex/functions, every table and
column commented, history on the model and the fence on every table of a design and on the workspace's connections.

  python3 tools/cortex/cortex_load_proof.py
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
from sf.source_loader import SCHEMA, install_all  # noqa: E402
from sf.store_container import Failed, Store  # noqa: E402

# the fenced tables: every table of a design, fenced by design; the workspace's connections, fenced by engine
FENCED = {"designs", "branches", "turns", "operations", "row_changes", "locked_versions", "namespaces", "objects", "columns", "indexes",
          "index_parts", "constraints", "constraint_columns", "dependencies",
          "workspace_design_connections", "source_reads", "source_read_steps", "source_read_counts", "workspace_connections",
          "source_read_statements", "live_changes", "live_change_statements", "object_sizes", "object_activity", "index_activity",
          "statement_digests", "instance_settings"}
# the logged tables: the model, an instance's settings among it
LOGGED = 9


def files(kind):
    return sorted(f[:-4] for f in os.listdir(os.path.join(SCHEMA, "cortex", kind)) if f.endswith(".sql"))


def check(store):
    """(findings, lines): what the installed cortex lacks against its source."""
    bad, lines = [], []
    tables = store.value("SELECT string_agg(relname, ' ' ORDER BY relname) FROM pg_class WHERE relnamespace = 'cortex'::regnamespace AND relkind = 'r'").split()
    want = files("tables")
    lines.append(f"tables: {len(tables)} made, {len(want)} files in schema/cortex/tables")
    if tables != want:
        bad.append(f"tables differ: missing {sorted(set(want) - set(tables))}, extra {sorted(set(tables) - set(want))}")
    nocomment = store.value("""SELECT coalesce(string_agg(c.relname || coalesce('.' || a.attname, ''), ' '), '')
        FROM pg_class c LEFT JOIN pg_attribute a ON a.attrelid = c.oid AND a.attnum > 0 AND NOT a.attisdropped
        WHERE c.relnamespace = 'cortex'::regnamespace AND c.relkind = 'r'
          AND (obj_description(c.oid, 'pg_class') IS NULL OR (a.attnum IS NOT NULL AND col_description(c.oid, a.attnum) IS NULL))""")
    cols = store.value("SELECT count(*) FROM pg_attribute a JOIN pg_class c ON c.oid = a.attrelid WHERE c.relnamespace = 'cortex'::regnamespace AND c.relkind = 'r' AND a.attnum > 0 AND NOT a.attisdropped")
    lines.append(f"columns: {cols}, every one commented" if not nocomment else f"columns: {cols}")
    if nocomment:
        bad.append(f"without a comment: {nocomment}")
    fns = store.value("SELECT string_agg(DISTINCT proname, ' ' ORDER BY proname) FROM pg_proc WHERE pronamespace = 'cortex'::regnamespace").split()
    lines.append(f"functions: {len(fns)} made, {len(files('functions'))} files in schema/cortex/functions")
    if fns != files("functions"):
        bad.append(f"functions differ: missing {sorted(set(files('functions')) - set(fns))}, extra {sorted(set(fns) - set(files('functions')))}")
    logged = store.value("SELECT count(*) FROM pg_trigger WHERE tgname = 'log_row' AND tgrelid::regclass::text LIKE 'cortex.%'")
    fenced = set(store.value("SELECT string_agg(relname, ' ') FROM pg_class WHERE relnamespace = 'cortex'::regnamespace AND relrowsecurity").split())
    lines.append(f"history on {logged} tables (the model), the fence on {len(fenced)} (the design's tables and the workspace's connections)")
    if logged != str(LOGGED) or fenced != FENCED:
        bad.append(f"history on {logged} of {LOGGED}; fenced {sorted(fenced)}, wanted {sorted(FENCED)}")
    return bad, lines


def main():
    with Store("sf-cortex-load") as store:
        try:
            install_all(store)
        except Failed as e:
            print(f"FAIL  the source does not install: {e}")
            return 1
        bad, lines = check(store)
    for line in lines:
        print(f"  {line}")
    for b in bad:
        print(f"  FAIL  {b}")
    print(f"{'pass' if not bad else 'FAIL'}  cortex load: {len(bad)} findings")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
