#!/usr/bin/env python3
"""Plugs ui (schema/ui, the canvas's own state, a feature) into a fresh store holding the cortex and two engines, and
proves it (task SF-158, step 2):

  what it is      every table of schema/ui/owner.toml made, a plug in cortex.plugin_tables, commented, logged, fenced;
                  ui_owner (no login) owns it, ui_service (login) is its writer
  its rights      ui_service reads and writes ui's rows for a design of either engine, reads the model, writes none of
                  it nor an engine's table
  its rows        a subject area, a place, two pins and a note written under a turn the app opened are logged; deleting
                  the table they belong to takes them with it (a pin whose drawing's middle table goes, among them), and
                  undoing that turn brings every one back exactly; a table placed in an area of another namespace is
                  refused by the database

check(store, card) is what the installer runs after every install and upgrade (tools/local/schema_forge_install.py).

  python3 tools/ui/ui_plugin_load.py
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
from sf.cortex_test_fixture import in_turn, installed, new_design, plugin_turn, turn_id  # noqa: E402
from sf.plugin_installer import plug_folder  # noqa: E402
from sf.store_container import Failed  # noqa: E402

MODEL = ("namespaces", "objects", "columns", "indexes", "index_parts", "constraints", "constraint_columns", "dependencies")


def check(store, card):
    """What the database holds of ui once it is plugged in: (findings, lines)."""
    bad, lines = [], []
    ns = card["namespace"]
    tables = store.value(f"SELECT string_agg(relname, ' ' ORDER BY relname) FROM pg_class WHERE relnamespace = '{ns}'::regnamespace AND relkind = 'r'").split()
    lines.append(f"tables: {len(tables)} made, {len(card['tables'])} in owner.toml")
    if sorted(tables) != sorted(card["tables"]):
        bad.append(f"tables differ: missing {sorted(set(card['tables']) - set(tables))}, extra {sorted(set(tables) - set(card['tables']))}")
    plugs = store.value(f"SELECT count(*) FROM cortex.plugin_tables WHERE plugin = '{card['id']}'")
    if plugs != str(len(card["tables"])):
        bad.append(f"plugs: {plugs} in cortex.plugin_tables, {len(card['tables'])} tables")
    nocomment = store.value(f"""SELECT coalesce(string_agg(c.relname || coalesce('.' || a.attname, ''), ' '), '')
        FROM pg_class c LEFT JOIN pg_attribute a ON a.attrelid = c.oid AND a.attnum > 0 AND NOT a.attisdropped
        WHERE c.relnamespace = '{ns}'::regnamespace AND c.relkind = 'r'
          AND (obj_description(c.oid, 'pg_class') IS NULL OR (a.attnum IS NOT NULL AND col_description(c.oid, a.attnum) IS NULL))""")
    lines.append("columns: every one commented" if not nocomment else f"columns without a comment: {nocomment}")
    if nocomment:
        bad.append(f"without a comment: {nocomment}")
    logged = store.value(f"SELECT count(*) FROM pg_trigger WHERE tgname = 'log_row' AND tgrelid::regclass::text LIKE '{ns}.%'")
    fenced = store.value(f"SELECT count(*) FROM pg_class WHERE relnamespace = '{ns}'::regnamespace AND relkind = 'r' AND relrowsecurity")
    lines.append(f"plugged in: history on {logged} tables, the fence on {fenced}")
    if logged != str(len(tables)) or fenced != str(len(tables)):
        bad.append(f"plug-in incomplete: history on {logged}, fence on {fenced}, of {len(tables)}")
    roles = store.value(f"SELECT string_agg(rolname || ':' || rolcanlogin, ' ' ORDER BY rolname) FROM pg_roles WHERE rolname IN ('{ns}_owner', '{ns}_service')")
    owner = store.value(f"SELECT nspowner::regrole FROM pg_namespace WHERE nspname = '{ns}'")
    lines.append(f"roles: {roles}; {ns} owned by {owner}")
    if roles != f"{ns}_owner:false {ns}_service:true" or owner != f"{ns}_owner":
        bad.append(f"roles or owner wrong: {roles}, owned by {owner}")
    # its rights on the cortex: the model read, never written (cortex version 2's feature)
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

    store = installed("sf-ui-load")
    try:
        try:
            card = plug_folder(store, "schema/ui")
        except Failed as e:
            print(f"FAIL  ui does not plug in: {e}")
            return 1
        found, lines = check(store, card)
        for line in lines:
            print(f"  {line}")
        for f in found:
            ok(False, f)
        d, b = new_design(store, "canvas_mysql", "mysql", "8.4", "mysql")
        q, qb = new_design(store, "canvas_pg", "postgresql", "18", "postgresql")
        store.sql(in_turn(d, b, f"""
            INSERT INTO cortex.namespaces (design, name, position) VALUES ('{d}', 'shop', 1), ('{d}', 'other', 2);
            INSERT INTO cortex.objects (design, engine, namespace, kind, name, position)
              SELECT '{d}', 'mysql', n.id, 'table', t.name, t.pos FROM cortex.namespaces n, (VALUES ('orders', 1), ('customers', 2)) t(name, pos)
               WHERE n.design = '{d}' AND n.name = 'shop';""", kind="import"))
        store.sql(in_turn(q, qb, f"INSERT INTO cortex.namespaces (design, name, position) VALUES ('{q}', 'public', 1);", kind="import"))
        # the canvas's rows, written as ui_service under a turn the app opened
        rows = f"""
            INSERT INTO ui.subject_areas (design, namespace, name, position) SELECT '{d}', id, 'sales', 1 FROM cortex.namespaces WHERE design = '{d}' AND name = 'shop';
            INSERT INTO ui.object_places (id, design, namespace, subject_area)
              SELECT o.id, '{d}', o.namespace, a.id FROM cortex.objects o JOIN ui.subject_areas a ON a.namespace = o.namespace WHERE o.design = '{d}' AND o.name = 'orders';
            INSERT INTO ui.layout_pins (design, object, drawing, family, x, y) SELECT '{d}', id, 'family', 'shop', 10, 20 FROM cortex.objects WHERE design = '{d}' AND name = 'orders';
            INSERT INTO ui.layout_pins (design, object, drawing, centre, x, y)
              SELECT '{d}', c.id, 'table', o.id, 30, 40 FROM cortex.objects c, cortex.objects o WHERE c.design = '{d}' AND c.name = 'customers' AND o.design = '{d}' AND o.name = 'orders';
            INSERT INTO ui.pinned_notes (design, object, body, author, position) SELECT '{d}', id, 'check the totals', 'tester', 1 FROM cortex.objects WHERE design = '{d}' AND name = 'orders';"""
        rc, _, err = plugin_turn(store, d, b, rows, "ui_service", op_kind="edit", check=False)
        ok(rc == 0, "ui_service writes a subject area, a place, two pins and a note for a MySQL design, in the app's turn" + ("" if rc == 0 else f" ({err.strip()[:200]})"))
        logged = store.value(f"SELECT count(*) FROM cortex.row_changes WHERE design = '{d}' AND tab LIKE 'ui.%'")
        ok(logged == "5", f"every one of them is logged ({logged} of 5)")
        rc, _, err = plugin_turn(store, q, qb, f"INSERT INTO ui.subject_areas (design, namespace, name, position) SELECT '{q}', id, 'all', 1 FROM cortex.namespaces WHERE design = '{q}';",
                                 "ui_service", op_kind="edit", check=False)
        ok(rc == 0, "ui_service writes for a PostgreSQL design too" + ("" if rc == 0 else f" ({err.strip()[:200]})"))
        for what, sql in (("a cortex table", f"INSERT INTO cortex.namespaces (design, name, position) VALUES ('{d}', 'by_ui', 9);"),
                          ("an engine's table", f"INSERT INTO engine_mysql.tables (id, design, note) SELECT id, '{d}', 'x' FROM cortex.objects WHERE design = '{d}' LIMIT 1;")):
            rc, _, _ = plugin_turn(store, d, b, sql, "ui_service", op_kind="edit", check=False)
            ok(rc != 0, f"ui_service may not write {what}")
        rc, _, err = plugin_turn(store, d, b, f"""
            INSERT INTO ui.subject_areas (design, namespace, name, position) SELECT '{d}', id, 'elsewhere', 1 FROM cortex.namespaces WHERE design = '{d}' AND name = 'other';
            UPDATE ui.object_places p SET namespace = a.namespace, subject_area = a.id FROM ui.subject_areas a WHERE a.design = '{d}' AND a.name = 'elsewhere' AND p.design = '{d}';""",
                                 "ui_service", op_kind="edit", check=False)
        ok(rc != 0, "a table placed in an area of another namespace is refused by the database")
        ui = " || ".join(f"coalesce((SELECT jsonb_agg(to_jsonb(r) ORDER BY r.id) FROM ui.{t} r WHERE r.design = '{d}'), '[]')::text"
                         for t in ("subject_areas", "object_places", "layout_pins", "pinned_notes"))
        held = store.value(f"SELECT {ui}")
        gone = turn_id(store.sql(in_turn(d, b, f"DELETE FROM cortex.objects WHERE design = '{d}' AND name = 'orders';"))[1])
        left = store.value(f"SELECT (SELECT count(*) FROM ui.object_places WHERE design = '{d}') || ' ' || (SELECT count(*) FROM ui.layout_pins WHERE design = '{d}') "
                           f"|| ' ' || (SELECT count(*) FROM ui.pinned_notes WHERE design = '{d}') || ' ' || (SELECT count(*) FROM ui.subject_areas WHERE design = '{d}')")
        ok(left == "0 0 0 1", f"deleting the table takes its place, its pin, its note and the pin of the drawing it was the middle of; the area stays ({left})")
        store.sql(in_turn(d, b, f"SELECT cortex.undo('{gone}');", kind="undo", parent=gone))
        ok(store.value(f"SELECT {ui}") == held, "undoing that turn brings every ui row back exactly")
    finally:
        store.__exit__(None, None, None)
    print(f"{'pass' if not bad else 'FAIL'}  ui load: {len(bad)} findings")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
