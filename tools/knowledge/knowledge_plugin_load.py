#!/usr/bin/env python3
"""The knowledge owner's load check, run by tools/local/schema_forge_install.py at the end of every install and
upgrade (as each plugin's tools/<id>/<id>_plugin_load.py is): every table of its owner.toml made, registered and global
(decision knowledge-global-tables), none logged or fenced, every table and column commented, its two roles named after
its namespace and its namespace owned by its owner. check(store, card) returns (findings, lines).

  imported by tools/local/schema_forge_install.py; not run on its own
"""


def check(store, card):
    ns, bad, lines = card["namespace"], [], []
    tables = store.value(f"SELECT coalesce(string_agg(relname, ' ' ORDER BY relname), '') FROM pg_class WHERE relnamespace = '{ns}'::regnamespace AND relkind = 'r'").split()
    lines.append(f"tables: {len(tables)} made, {len(card['tables'])} in owner.toml")
    if sorted(tables) != sorted(card["tables"]):
        bad.append(f"tables differ: missing {sorted(set(card['tables']) - set(tables))}, extra {sorted(set(tables) - set(card['tables']))}")
    not_global = store.value(f"SELECT coalesce(string_agg(name, ' ' ORDER BY name), '') FROM cortex.plugin_tables WHERE plugin = '{card['id']}' AND NOT global")
    if not_global:
        bad.append(f"registered but not global: {not_global}")
    logged = store.value(f"SELECT count(*) FROM pg_trigger WHERE tgname = 'log_row' AND tgrelid::regclass::text LIKE '{ns}.%'")
    fenced = store.value(f"SELECT count(*) FROM pg_class WHERE relnamespace = '{ns}'::regnamespace AND relkind = 'r' AND relrowsecurity")
    lines.append(f"plugged in: {len(tables)} global tables, history on {logged}, the fence on {fenced}")
    if logged != "0" or fenced != "0":
        bad.append(f"a global table logged or fenced: history on {logged}, fence on {fenced}")
    nocomment = store.value(f"""SELECT coalesce(string_agg(c.relname || coalesce('.' || a.attname, ''), ' '), '')
        FROM pg_class c LEFT JOIN pg_attribute a ON a.attrelid = c.oid AND a.attnum > 0 AND NOT a.attisdropped
        WHERE c.relnamespace = '{ns}'::regnamespace AND c.relkind = 'r'
          AND (obj_description(c.oid, 'pg_class') IS NULL OR (a.attnum IS NOT NULL AND col_description(c.oid, a.attnum) IS NULL))""")
    if nocomment:
        bad.append(f"without a comment: {nocomment}")
    roles = store.value(f"SELECT string_agg(rolname || ':' || rolcanlogin, ' ' ORDER BY rolname) FROM pg_roles WHERE rolname IN ('{ns}_owner', '{ns}_service')")
    lines.append(f"roles: {roles}")
    if roles != f"{ns}_owner:false {ns}_service:true":
        bad.append(f"roles not named after the namespace: {roles}")
    owner = store.value(f"SELECT nspowner::regrole FROM pg_namespace WHERE nspname = '{ns}'")
    if owner != f"{ns}_owner":
        bad.append(f"{ns} owned by {owner}, not {ns}_owner")
    return bad, lines
