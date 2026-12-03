#!/usr/bin/env python3
"""Plugs ui (schema/ui, the UI's own state, a feature) into a fresh store holding the cortex and two engines, at its
card's version, and proves it (version 2: the locked screens' tables, ui/screen_map.toml):

  what it is      every table ui holds at its version (categories, category_members) made, each a plug in
                  cortex.plugin_tables, commented, logged, fenced; ui_owner (no login) owns it, ui_service (login) writes it
  its rights      ui_service reads and writes ui's rows for a design of either engine, reads the model, writes none of
                  it nor an engine's table
  its rows        a category made by a rule with two tables in it, written under a turn the app opened, is logged;
                  the database refuses an object in a second category, a rule category with no rule, a colour that is
                  not #rrggbb; deleting a table takes it out of its category, and undoing that turn brings every row
                  back exactly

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
    # what ui is at its card's version: its version-1 files as its migrations leave them, every one a plug
    plugs = store.value(f"SELECT coalesce(string_agg(name, ' ' ORDER BY name), '') FROM cortex.plugin_tables WHERE plugin = '{card['id']}'").split()
    lines.append(f"tables: {len(tables)} made ({' '.join(tables)}), {len(plugs)} plugs in cortex.plugin_tables")
    if sorted(tables) != sorted(plugs):
        bad.append(f"tables and plugs differ: not plugs {sorted(set(tables) - set(plugs))}, plugs with no table {sorted(set(plugs) - set(tables))}")
    if card.get("version", 1) >= 2 and sorted(tables) != ["categories", "category_members"]:
        bad.append(f"ui at version {card['version']} holds the screens' tables, categories and category_members alone: {tables}")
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
        # screen 11's rows, written as ui_service under a turn the app opened: a category made by a rule, two objects in it
        rows = f"""
            INSERT INTO ui.categories (design, name, colour, made_by, rule, case_sensitive, position) VALUES ('{d}', 'Orders and buyers', '#0E7C86', 'rule', 'name contains o', true, 1);
            INSERT INTO ui.category_members (design, category, object)
              SELECT '{d}', c.id, o.id FROM ui.categories c, cortex.objects o WHERE c.design = '{d}' AND o.design = '{d}' AND o.name IN ('orders', 'customers');"""
        rc, _, err = plugin_turn(store, d, b, rows, "ui_service", op_kind="edit", check=False)
        ok(rc == 0, "ui_service makes a category and puts two tables in it for a MySQL design, in the app's turn" + ("" if rc == 0 else f" ({err.strip()[:200]})"))
        logged = store.value(f"SELECT count(*) FROM cortex.row_changes WHERE design = '{d}' AND tab LIKE 'ui.%'")
        ok(logged == "3", f"every one of them is logged, undoable with the design ({logged} of 3)")
        rc, _, err = plugin_turn(store, q, qb, f"INSERT INTO ui.categories (design, name, colour, made_by, position) VALUES ('{q}', 'Picked', '#9500BF', 'lasso', 1);",
                                 "ui_service", op_kind="edit", check=False)
        ok(rc == 0, "ui_service makes a category for a PostgreSQL design too" + ("" if rc == 0 else f" ({err.strip()[:200]})"))
        for what, sql in (("a cortex table", f"INSERT INTO cortex.namespaces (design, name, position) VALUES ('{d}', 'by_ui', 9);"),
                          ("an engine's table", f"INSERT INTO engine_mysql.tables (id, design, note) SELECT id, '{d}', 'x' FROM cortex.objects WHERE design = '{d}' LIMIT 1;")):
            rc, _, _ = plugin_turn(store, d, b, sql, "ui_service", op_kind="edit", check=False)
            ok(rc != 0, f"ui_service may not write {what}")
        for what, sql in (
                ("an object in a second category", f"""INSERT INTO ui.categories (design, name, colour, made_by, position) VALUES ('{d}', 'Second', '#B45309', 'lasso', 2);
                    INSERT INTO ui.category_members (design, category, object) SELECT '{d}', c.id, o.id FROM ui.categories c, cortex.objects o
                     WHERE c.design = '{d}' AND c.name = 'Second' AND o.design = '{d}' AND o.name = 'orders';"""),
                ("a category made by a rule with no rule", f"INSERT INTO ui.categories (design, name, colour, made_by, position) VALUES ('{d}', 'No rule', '#1D4ED8', 'rule', 3);"),
                ("a colour that is not #rrggbb", f"INSERT INTO ui.categories (design, name, colour, made_by, position) VALUES ('{d}', 'Red', 'red', 'lasso', 4);")):
            rc, _, _ = plugin_turn(store, d, b, sql, "ui_service", op_kind="edit", check=False)
            ok(rc != 0, f"refused by the database: {what}")
        ui = " || ".join(f"coalesce((SELECT jsonb_agg(to_jsonb(r) ORDER BY r.id) FROM ui.{t} r WHERE r.design = '{d}'), '[]')::text"
                         for t in ("categories", "category_members"))
        held = store.value(f"SELECT {ui}")
        gone = turn_id(store.sql(in_turn(d, b, f"DELETE FROM cortex.objects WHERE design = '{d}' AND name = 'orders';"))[1])
        left = store.value(f"SELECT (SELECT count(*) FROM ui.category_members WHERE design = '{d}') || ' ' || (SELECT count(*) FROM ui.categories WHERE design = '{d}')")
        ok(left == "1 1", f"deleting a table takes it out of its category; the category and its other member stay ({left})")
        store.sql(in_turn(d, b, f"SELECT cortex.undo('{gone}');", kind="undo", parent=gone))
        ok(store.value(f"SELECT {ui}") == held, "undoing that turn brings every ui row back exactly")
    finally:
        store.__exit__(None, None, None)
    print(f"{'pass' if not bad else 'FAIL'}  ui load: {len(bad)} findings")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
