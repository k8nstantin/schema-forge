#!/usr/bin/env python3
"""Installs the source into a fresh store and checks what the database holds of engine_mysql: a table for every file
of schema/engine_mysql/tables and each a plug of cortex.plugin_tables, every table and column commented, every id a
UUIDv7 or its cortex row's, history and the fence on every table, its roles named after its namespace, its rows declared
(versions, flavors with their sources, kinds with their tables).

  python3 tools/mysql/mysql_plugin_load.py
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
from sf.source_loader import install_all, plugin  # noqa: E402
from sf.store_container import Failed, Store  # noqa: E402


def check(store, card):
    bad, lines = [], []
    ns = card["namespace"]
    tables = store.value(f"SELECT string_agg(relname, ' ' ORDER BY relname) FROM pg_class WHERE relnamespace = '{ns}'::regnamespace AND relkind = 'r'").split()
    # every table a file of the source and a plug; a connection's table (extending cortex.workspace_connections) is
    # never logged
    plugs = store.value(f"SELECT coalesce(string_agg(name, ' ' ORDER BY name), '') FROM cortex.plugin_tables WHERE plugin = '{card['id']}'").split()
    connection_tables = store.value(f"SELECT count(*) FROM cortex.plugin_tables WHERE plugin = '{card['id']}' AND extends = 'workspace_connections'")
    lines.append(f"tables: {len(tables)} made, {len(card['tables'])} files of schema/{ns}/tables, {len(plugs)} plugs")
    if sorted(tables) != card["tables"] or sorted(tables) != sorted(plugs):
        bad.append(f"tables, files and plugs differ: missing {sorted(set(card['tables']) - set(tables))}, extra {sorted(set(tables) - set(card['tables']))}, "
                   f"not plugs {sorted(set(tables) - set(plugs))}")
    nocomment = store.value(f"""SELECT coalesce(string_agg(c.relname || coalesce('.' || a.attname, ''), ' '), '')
        FROM pg_class c LEFT JOIN pg_attribute a ON a.attrelid = c.oid AND a.attnum > 0 AND NOT a.attisdropped
        WHERE c.relnamespace = '{ns}'::regnamespace AND c.relkind = 'r'
          AND (obj_description(c.oid, 'pg_class') IS NULL OR (a.attnum IS NOT NULL AND col_description(c.oid, a.attnum) IS NULL))""")
    cols = store.value(f"SELECT count(*) FROM pg_attribute a JOIN pg_class c ON c.oid = a.attrelid WHERE c.relnamespace = '{ns}'::regnamespace AND c.relkind = 'r' AND a.attnum > 0 AND NOT a.attisdropped")
    lines.append(f"columns: {cols}" + (", every one commented" if not nocomment else ""))
    if nocomment:
        bad.append(f"without a comment: {nocomment}")
    wide = store.value(f"""SELECT coalesce(string_agg(c.relname || '.' || a.attname, ' '), '') FROM pg_attribute a JOIN pg_class c ON c.oid = a.attrelid
        WHERE c.relnamespace = '{ns}'::regnamespace AND c.relkind = 'r' AND a.attname IN ('id', 'design') AND a.atttypid <> 'uuid'::regtype""")
    if wide:
        bad.append(f"ids not UUID: {wide}")
    logged = store.value(f"SELECT count(*) FROM pg_trigger WHERE tgname = 'log_row' AND tgrelid::regclass::text LIKE '{ns}.%'")
    fenced = store.value(f"SELECT count(*) FROM pg_class WHERE relnamespace = '{ns}'::regnamespace AND relkind = 'r' AND relrowsecurity")
    # a global table (the engine's knowledge, decision knowledge-global-tables) is of no design: neither logged nor fenced
    global_tables = int(store.value(f"SELECT count(*) FROM cortex.plugin_tables WHERE plugin = '{card['id']}' AND global") or 0)
    of_design, fenceable = len(tables) - int(connection_tables) - global_tables, len(tables) - global_tables
    lines.append(f"plugged in: history on {logged} tables (every table of a design), the fence on {fenced} (every table but the {global_tables} global)")
    if logged != str(of_design) or fenced != str(fenceable):
        bad.append(f"plug-in incomplete: history on {logged} of {of_design} tables of a design, fence on {fenced} of {fenceable}")
    roles = store.value(f"SELECT string_agg(rolname || ':' || rolcanlogin, ' ' ORDER BY rolname) FROM pg_roles WHERE rolname IN ('{ns}_owner', '{ns}_service')")
    lines.append(f"roles: {roles}")
    if roles != f"{ns}_owner:false {ns}_service:true":
        bad.append(f"roles not named after the namespace: {roles}")
    owner = store.value(f"SELECT nspowner::regrole FROM pg_namespace WHERE nspname = '{ns}'")
    if owner != f"{ns}_owner":
        bad.append(f"{ns} is owned by {owner}")
    seeds = store.value(f"""SELECT (SELECT count(*) FROM cortex.engine_versions WHERE engine = '{card['id']}') || ' versions, '
        || (SELECT count(*) FROM cortex.engine_flavors WHERE engine = '{card['id']}') || ' flavors ('
        || (SELECT count(*) FROM cortex.engine_flavors WHERE engine = '{card['id']}' AND jsonb_array_length(sources) > 0) || ' with their sources), '
        || (SELECT count(*) FROM cortex.object_kinds WHERE engine = '{card['id']}') || ' kinds ('
        || (SELECT count(*) FROM cortex.object_kinds WHERE engine = '{card['id']}' AND details IS NOT NULL) || ' with their table)'""")
    lines.append(f"declared: {seeds}")
    return bad, lines


def main():
    with Store("sf-mysql-load") as store:
        try:
            install_all(store)
        except Failed as e:
            print(f"FAIL  the source does not install: {e}")
            return 1
        bad, lines = check(store, plugin("engine_mysql"))
    for line in lines:
        print(f"  {line}")
    for b in bad:
        print(f"  FAIL  {b}")
    print(f"{'pass' if not bad else 'FAIL'}  engine_mysql load: {len(bad)} findings")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
