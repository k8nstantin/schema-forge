#!/usr/bin/env python3
"""Plugs insight (schema/insight, the links worked out from each design, a derived feature) into a fresh store holding
the cortex and two engines, and proves it (task SF-158, step 10):

  what it is      every table of schema/insight/owner.toml made, a plug in cortex.plugin_tables, commented, fenced, and
                  with no history (cortex.plugins.logged false, cortex version 5); insight_owner (no login) owns it,
                  insight_service (login) is its writer
  its rights      insight_service writes its rows for a design of either engine with no turn, reads the model, writes
                  none of it nor an engine's table; nothing it writes is logged; cortex_reader reads its rows
  its rows        a link goes with the object that states it; the object it names going leaves the link with its name
                  and no target

check(store, card) is what the installer runs after every install and upgrade (tools/local/schema_forge_install.py).

  python3 tools/insight/insight_plugin_load.py
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
from sf.cortex_test_fixture import as_role, in_turn, installed, new_design  # noqa: E402
from sf.plugin_installer import plug_folder  # noqa: E402
from sf.store_container import Failed  # noqa: E402

MODEL = ("namespaces", "objects", "columns", "indexes", "index_parts", "constraints", "constraint_columns", "dependencies")


def check(store, card):
    """What the database holds of insight once it is plugged in: (findings, lines)."""
    bad, lines = [], []
    ns = card["namespace"]
    tables = store.value(f"SELECT string_agg(relname, ' ' ORDER BY relname) FROM pg_class WHERE relnamespace = '{ns}'::regnamespace AND relkind = 'r'").split()
    # what insight is at its card's version: its version-1 files and every table its migrations added, each a plug
    plugs = store.value(f"SELECT coalesce(string_agg(name, ' ' ORDER BY name), '') FROM cortex.plugin_tables WHERE plugin = '{card['id']}'").split()
    lines.append(f"tables: {len(tables)} made, {len(card['tables'])} in owner.toml's version 1, {len(plugs)} plugs")
    if not set(card["tables"]) <= set(tables):
        bad.append(f"version 1's tables missing: {sorted(set(card['tables']) - set(tables))}")
    if sorted(tables) != sorted(plugs):
        bad.append(f"tables and plugs differ: not plugs {sorted(set(tables) - set(plugs))}, plugs with no table {sorted(set(plugs) - set(tables))}")
    nocomment = store.value(f"""SELECT coalesce(string_agg(c.relname || coalesce('.' || a.attname, ''), ' '), '')
        FROM pg_class c LEFT JOIN pg_attribute a ON a.attrelid = c.oid AND a.attnum > 0 AND NOT a.attisdropped
        WHERE c.relnamespace = '{ns}'::regnamespace AND c.relkind = 'r'
          AND (obj_description(c.oid, 'pg_class') IS NULL OR (a.attnum IS NOT NULL AND col_description(c.oid, a.attnum) IS NULL))""")
    lines.append("columns: every one commented" if not nocomment else f"columns without a comment: {nocomment}")
    if nocomment:
        bad.append(f"without a comment: {nocomment}")
    logged = store.value(f"SELECT logged::text FROM cortex.plugins WHERE id = '{card['id']}'")
    history = store.value(f"SELECT count(*) FROM pg_trigger WHERE tgname = 'log_row' AND tgrelid::regclass::text LIKE '{ns}.%'")
    fenced = store.value(f"SELECT count(*) FROM pg_class WHERE relnamespace = '{ns}'::regnamespace AND relkind = 'r' AND relrowsecurity")
    lines.append(f"plugged in, derived (logged {logged}): history on {history} tables, the fence on {fenced}")
    if logged != "false" or history != "0" or fenced != str(len(tables)):
        bad.append(f"a derived plugin is fenced and never logged: logged {logged}, history on {history}, fence on {fenced}, of {len(tables)}")
    roles = store.value(f"SELECT string_agg(rolname || ':' || rolcanlogin, ' ' ORDER BY rolname) FROM pg_roles WHERE rolname IN ('{ns}_owner', '{ns}_service')")
    owner = store.value(f"SELECT nspowner::regrole FROM pg_namespace WHERE nspname = '{ns}'")
    lines.append(f"roles: {roles}; {ns} owned by {owner}")
    if roles != f"{ns}_owner:false {ns}_service:true" or owner != f"{ns}_owner":
        bad.append(f"roles or owner wrong: {roles}, owned by {owner}")
    writes = store.value(f"""SELECT coalesce(string_agg(t, ' '), '') FROM unnest(ARRAY{list(MODEL)}) t
        WHERE has_table_privilege('{ns}_service', 'cortex.' || t, 'INSERT') OR has_table_privilege('{ns}_service', 'cortex.' || t, 'UPDATE')
           OR has_table_privilege('{ns}_service', 'cortex.' || t, 'DELETE') OR NOT has_table_privilege('{ns}_service', 'cortex.' || t, 'SELECT')""")
    lines.append("rights on the model: read, never written" if not writes else f"rights on the model wrong for: {writes}")
    if writes:
        bad.append(f"{ns}_service may write or may not read the model's {writes}")
    own = store.value(f"""SELECT count(*) FROM pg_class c WHERE c.relnamespace = '{ns}'::regnamespace AND c.relkind = 'r'
        AND has_table_privilege('{ns}_service', c.oid, 'SELECT, INSERT, UPDATE, DELETE')""")
    if own != str(len(tables)):
        bad.append(f"{ns}_service writes {own} of its {len(tables)} tables")
    return bad, lines


def main():
    bad = []

    def ok(cond, what):
        print(f"  {'pass' if cond else 'FAIL'}  {what}")
        if not cond:
            bad.append(what)

    store = installed("sf-insight-load")
    try:
        try:
            card = plug_folder(store, "schema/insight")
        except Failed as e:
            print(f"FAIL  insight does not plug in: {e}")
            return 1
        found, lines = check(store, card)
        for line in lines:
            print(f"  {line}")
        for f in found:
            ok(False, f)
        d, b = new_design(store, "links_mysql", "mysql", "8.4", "mysql")
        q, qb = new_design(store, "links_pg", "postgresql", "18", "postgresql")
        store.sql(in_turn(d, b, f"""
            INSERT INTO cortex.namespaces (design, name, position) VALUES ('{d}', 'shop', 1);
            INSERT INTO cortex.objects (design, engine, namespace, kind, name, position)
              SELECT '{d}', 'mysql', n.id, t.kind, t.name, t.pos FROM cortex.namespaces n,
                     (VALUES ('table', 'orders', 1), ('table', 'audit', 2), ('procedure', 'place_order', 3)) t(kind, name, pos)
               WHERE n.design = '{d}';""", kind="import"))
        store.sql(in_turn(q, qb, f"""
            INSERT INTO cortex.namespaces (design, name, position) VALUES ('{q}', 'public', 1);
            INSERT INTO cortex.objects (design, engine, namespace, kind, name, position)
              SELECT '{q}', 'postgresql', id, 'table', 'items', 1 FROM cortex.namespaces WHERE design = '{q}';""", kind="import"))
        logged_before = store.value("SELECT count(*) FROM cortex.row_changes")
        # the links of a procedure, written as insight_service in a plain transaction: no turn is open
        rows = f"""
            INSERT INTO insight.links (design, object, verb, target, target_namespace, target_name, source, line, statement, position)
              SELECT '{d}', p.id, v.verb, t.id, 'shop', v.name, 'body', v.line, v.stmt, v.pos
                FROM cortex.objects p, (VALUES ('writes', 'orders', 2, 'INSERT INTO orders VALUES (1)', 1),
                                               ('writes', 'audit', 3, 'INSERT INTO audit VALUES (1)', 2)) v(verb, name, line, stmt, pos)
                JOIN cortex.objects t ON t.design = '{d}' AND t.name = v.name
               WHERE p.design = '{d}' AND p.name = 'place_order';
            INSERT INTO insight.links (design, object, verb, target_namespace, pattern, source, line, statement, position)
              SELECT '{d}', id, 'writes', 'shop', 'log\\_%', 'body', 4, 'EXECUTE s', 3 FROM cortex.objects WHERE design = '{d}' AND name = 'place_order';
            INSERT INTO insight.link_builds (design, seq, links) VALUES ('{d}', 1, 3);"""
        rc, _, err = store.sql(as_role("insight_service", rows), check=False)
        ok(rc == 0, "insight_service writes a design's links and its build for a MySQL design, with no turn open" + ("" if rc == 0 else f" ({err.strip()[:200]})"))
        rc, _, err = store.sql(as_role("insight_service", f"INSERT INTO insight.link_builds (design, seq, links) VALUES ('{q}', 1, 0);"), check=False)
        ok(rc == 0, "insight_service writes for a PostgreSQL design too" + ("" if rc == 0 else f" ({err.strip()[:200]})"))
        ok(store.value("SELECT count(*) FROM cortex.row_changes") == logged_before, "nothing insight_service wrote is logged")
        ok(store.value(f"SELECT count(*) FROM insight.links WHERE design = '{d}'", ) == "3", "insight's rows are its own, and there")
        reader = store.sql(as_role("cortex_reader", f"SELECT count(*) FROM insight.links WHERE design = '{d}';"))[1].split()[-1]
        ok(reader == "3", f"cortex_reader reads the links ({reader} of 3)")
        for what, sql in (("a cortex table", f"INSERT INTO cortex.namespaces (design, name, position) VALUES ('{d}', 'by_insight', 9);"),
                          ("an engine's table", f"INSERT INTO engine_mysql.tables (id, design, note) SELECT id, '{d}', 'x' FROM cortex.objects WHERE design = '{d}' LIMIT 1;"),
                          ("the model's objects", f"INSERT INTO cortex.objects (design, engine, namespace, kind, name, position) SELECT '{d}', 'mysql', id, 'table', 'x', 9 FROM cortex.namespaces WHERE design = '{d}';")):
            rc, _, _ = store.sql(as_role("insight_service", sql), check=False)
            ok(rc != 0, f"insight_service may not write {what}")
        rc, _, _ = store.sql(as_role("insight_service", f"INSERT INTO insight.links (design, object, verb, target_name, source, position) "
                                                        f"SELECT '{d}', id, 'reads', 'orders', 'body', 9 FROM cortex.objects WHERE design = '{d}' AND name = 'place_order';"), check=False)
        ok(rc != 0, "a fact read from a body without its line and statement is refused by the database")
        # the object it names going: the link stays, with its name and no target
        store.sql(in_turn(d, b, f"DELETE FROM cortex.objects WHERE design = '{d}' AND name = 'audit';"))
        left = store.value(f"SELECT coalesce(target::text, 'none') || ' ' || target_name FROM insight.links WHERE design = '{d}' AND position = 2")
        ok(left == "none audit", f"the object a link names going leaves the link with its name and no target ({left})")
        store.sql(in_turn(d, b, f"DELETE FROM cortex.objects WHERE design = '{d}' AND name = 'place_order';"))
        ok(store.value(f"SELECT count(*) FROM insight.links WHERE design = '{d}'") == "0", "a link goes with the object that states it")
    finally:
        store.__exit__(None, None, None)
    print(f"{'pass' if not bad else 'FAIL'}  insight load: {len(bad)} findings")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
