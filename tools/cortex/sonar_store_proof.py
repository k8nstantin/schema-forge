#!/usr/bin/env python3
"""Proves Sonar's store (docs/reading_a_source.xml; schema/sonar, schema/workspace) on the source installed in a
container: the install writes one workspace, Sonar's capture kinds, settings and each engine's steps; a workspace's
default for a setting once, a value of its setting's own type alone; a capture from a dump naming its file; no capture
removed but by sonar.drop_capture; sonar.open_capture making every table of Sonar kept a capture to a table (read from
the catalog), once, its rows and its statistics landing there; a populate's items done only when written equals
expected, never filed under another capture, the populate populated only when its totals match; the check's results
as their checks say; sonar.drop_capture refusing a capture still reading, then dropping its tables, the capture, its
items and settings, its populates kept and marked; cortex_reader reading and writing none; an engine's owner reading
its engine's captures and writing none.

  python3 tools/cortex/sonar_store_proof.py
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
from sf.source_loader import install_all  # noqa: E402
from sf.store_container import Store  # noqa: E402


def main():
    bad = []

    def check(ok, what, detail=""):
        print(f"  {'pass' if ok else 'FAIL'}  {what}" + ("" if ok else f": {str(detail)[:600]}"), flush=True)
        if not ok:
            bad.append(what)

    with Store("sf-sonar-store") as store:
        install_all(store)
        print("  ready  the source installed in a container", flush=True)

        def as_role(role, sql):
            return store.sql(f"BEGIN; SET ROLE {role};\n{sql}\nCOMMIT;", check=False)

        def sonar(sql):
            return as_role("sonar_service", sql)

        seeds = store.value("SELECT (SELECT count(*) FROM workspace.workspaces) || ' ' || (SELECT count(*) FROM sonar.capture_kinds) || ' ' || "
                            "(SELECT count(*) FROM sonar.settings) || ' ' || (SELECT count(*) FROM sonar.steps WHERE engine = 'mysql')")
        check(seeds == "1 2 11 13", f"the install writes one workspace, the capture kinds, the settings and MySQL's steps: {seeds}", seeds)
        ws = store.value("SELECT id FROM workspace.workspaces")

        rc, _, err = sonar(f"INSERT INTO sonar.workspace_settings (workspace, setting, value_type, value_integer) VALUES ('{ws}', 'sessions', 'integer', 64);")
        check(rc == 0, "a workspace's default is kept, no ceiling (64 sessions)", err)
        rc, _, err = sonar(f"INSERT INTO sonar.workspace_settings (workspace, setting, value_type, value_integer) VALUES ('{ws}', 'sessions', 'integer', 3);")
        check(rc != 0 and "workspace_settings_workspace_connection_capture_setting_key" in err, "a second default for it is refused", err)
        rc, _, err = sonar(f"INSERT INTO sonar.workspace_settings (workspace, setting, value_type, value_number) VALUES ('{ws}', 'batch', 'number', 5);")
        check(rc != 0 and "workspace_settings_setting_value_type_fkey" in err, "a value of a type its setting does not declare is refused", err)

        rc, _, err = sonar(f"INSERT INTO sonar.captures (workspace, kind, engine, source) VALUES ('{ws}', 'schema', 'mysql', 'dump');")
        check(rc != 0 and "captures_check" in err, "a capture from a dump without its file is refused", err)
        rc, out, err = sonar(f"INSERT INTO sonar.captures (workspace, kind, engine, source) VALUES ('{ws}', 'schema', 'mysql', 'connection') RETURNING id;")
        cap = out.split()[0] if rc == 0 and out.split() else None
        check(cap is not None, "a capture is kept", err)
        rc, _, err = sonar(f"DELETE FROM sonar.captures WHERE id = '{cap}';")
        check(rc != 0 and "permission denied" in err, "no capture is removed but by sonar.drop_capture", err)

        rc, out, err = sonar(f"SELECT sonar.open_capture('{cap}'); SELECT sonar.open_capture('{cap}');")
        hexid = cap.replace("-", "")
        parts = store.value(f"SELECT string_agg(relname, ',' ORDER BY relname) FROM pg_class WHERE relname LIKE '%{hexid}'")
        want = ",".join(sorted(f"{t}_{hexid}" for t in ["capture_rows", "index_activity", "object_activity", "object_sizes", "population_checks", "population_items", "statement_digests"]))
        check(rc == 0 and parts == want, "open_capture makes each of Sonar's tables kept a capture to a table, once (rows, population items and checks, the four statistics)", err or parts)

        rc, out, err = sonar(f"INSERT INTO sonar.capture_items (capture, position, step, source, statement, namespace) VALUES "
                             f"('{cap}', 1, 'tables', 'information_schema.COLUMNS', 'SELECT 1', 'shop') RETURNING id;")
        item = out.split()[0] if rc == 0 and out.split() else None
        rc, _, err = sonar(f"INSERT INTO sonar.capture_rows (capture, item, position, namespace, object_name, part, \"row\") VALUES "
                           f"('{cap}', '{item}', 1, 'shop', 'customers', 'id', '{{\"COLUMN_NAME\": \"id\"}}');")
        check(rc == 0 and store.value(f"SELECT count(*) FROM sonar.capture_rows_{hexid}") == "1", "a capture's rows land in its own table", err)
        rc, _, err = sonar(f"INSERT INTO sonar.capture_rows (capture, item, position, \"row\") VALUES ('{cap}', '{item}', 2, '[1]');")
        check(rc != 0 and "capture_rows_row_check" in err, "an answer row that is not a JSON object is refused", err)

        design = store.value("INSERT INTO cortex.designs (name, engine, engine_version, flavor) VALUES ('sonar-proof', 'mysql', '8.0', 'mysql') RETURNING id")
        rc, out, err = sonar(f"INSERT INTO sonar.populations (workspace, capture, kind, design, expected) VALUES ('{ws}', '{cap}', 'schema', '{design}', "
                             f"'{{\"objects\": 1}}') RETURNING id;")
        pop = out.split()[0] if rc == 0 and out.split() else None
        check(pop is not None, "a populate of the capture is kept, its expected counts first", err)
        rc, _, err = sonar(f"INSERT INTO sonar.population_items (capture, population, position, step, namespace, object_name, statement, expected) VALUES "
                           f"('{cap}', '{pop}', 1, 'objects', 'shop', 'customers', 'SELECT 1', '{{\"columns\": 1}}');")
        check(rc == 0 and store.value(f"SELECT count(*) FROM sonar.population_items_{hexid}") == "1", "a populate's items land in the capture's own table", err)
        rc, _, err = sonar(f"UPDATE sonar.population_items SET state = 'done', written = '{{\"columns\": 2}}', done_at = now() WHERE population = '{pop}';")
        check(rc != 0 and "population_items_check" in err, "an item written otherwise than expected is never done", err)
        rc, _, err = sonar(f"UPDATE sonar.population_items SET state = 'done', written = '{{\"columns\": 1}}', done_at = now() WHERE population = '{pop}';")
        check(rc == 0, "an item written as expected is done", err)
        rc, _, err = sonar(f"UPDATE sonar.populations SET state = 'populated', verified = '{{\"objects\": 0}}', ended_at = now() WHERE id = '{pop}';")
        check(rc != 0 and "populations_check4" in err, "a populate whose verified totals differ is never populated", err)
        rc, _, err = sonar(f"INSERT INTO sonar.population_checks (capture, population, position, namespace, kind, object_name, result, statement, source, store, checked_at) VALUES "
                           f"('{cap}', '{pop}', 1, 'shop', 'table', 'customers', 'match', 'SELECT 1', '{{\"columns\": 1}}', '{{\"columns\": 2}}', now());")
        check(rc != 0 and "population_checks_check1" in err, "a match whose counts differ is refused", err)

        # a statistics capture's measures land in its own table
        rc, out, err = sonar(f"INSERT INTO sonar.captures (workspace, kind, engine, source) VALUES ('{ws}', 'statistics', 'mysql', 'connection') RETURNING id;")
        stats = out.split()[0] if rc == 0 and out.split() else None
        rc2, _, err2 = sonar(f"SELECT sonar.open_capture('{stats}');")
        check(stats is not None and rc2 == 0 and store.value(f"SELECT to_regclass('sonar.object_sizes_{stats.replace('-', '')}') IS NOT NULL") == "t",
              "a statistics capture gets its own tables for its measures", err or err2)

        rc, out, err = as_role("cortex_reader", "SELECT count(*) FROM sonar.capture_rows;")
        check(rc == 0 and out.strip().endswith("1"), "cortex_reader reads the captures", err)
        rc, _, err = as_role("cortex_reader", f"INSERT INTO sonar.captures (workspace, kind, engine, source) VALUES ('{ws}', 'schema', 'mysql', 'connection');")
        check(rc != 0 and "permission denied" in err, "cortex_reader writes none", err)
        rc, out, err = as_role("engine_mysql_owner", "SELECT count(*) FROM sonar.captures; SELECT count(*) FROM sonar.capture_rows;")
        check(rc == 0 and out.split() == ["2", "1"], f"engine_mysql_owner reads its engine's captures and rows: {out.split() if rc == 0 else err}", err)
        rc, _, err = as_role("engine_mysql_owner", "UPDATE sonar.captures SET sharing = 'global';")
        check(rc != 0 and "permission denied" in err, "engine_mysql_owner writes no capture", err)
        # the engine populates its own tables from what Sonar captured of its engine
        rc, out, err = as_role("engine_mysql_service", "SELECT count(*) FROM sonar.captures; SELECT count(*) FROM sonar.capture_rows; SELECT count(*) FROM sonar.capture_items;")
        check(rc == 0 and out.split() == ["2", "1", "1"], f"engine_mysql_service reads its engine's captures, rows and items: {out.split() if rc == 0 else err}", err)
        rc, _, err = as_role("engine_mysql_service", f"INSERT INTO sonar.capture_rows (capture, item, position, \"row\") VALUES ('{cap}', '{item}', 3, '{{}}');")
        check(rc != 0 and "permission denied" in err, "engine_mysql_service writes no captured row", err)
        # a capture's own tables analyzed as their owner, which Sonar's account may not do itself
        rc, _, err = sonar(f"ANALYZE sonar.capture_rows_{hexid};")
        before = store.value(f"SELECT reltuples FROM pg_class WHERE relname = 'capture_rows_{hexid}'")
        rc, _, err = sonar(f"SELECT sonar.analyze_capture('{cap}');")
        after = store.value(f"SELECT reltuples FROM pg_class WHERE relname = 'capture_rows_{hexid}'")
        check(rc == 0 and before == "-1" and after == "1", f"sonar.analyze_capture gathers a capture's statistics its account could not (row estimate {before} before, {after} after)", err)

        # a statement digest is kept under the database the server keys it by, one of the design's namespaces
        from sf.cortex_test_fixture import in_turn, new_design
        d1, b1 = new_design(store, "sonar-digests", "mysql", "8.0", "mysql")
        d2, b2 = new_design(store, "sonar-digests-other", "mysql", "8.0", "mysql")
        store.sql(in_turn(d1, b1, f"INSERT INTO cortex.namespaces (design, name, position) VALUES ('{d1}', 'shop', 1), ('{d1}', 'billing', 2);"))
        store.sql(in_turn(d2, b2, f"INSERT INTO cortex.namespaces (design, name, position) VALUES ('{d2}', 'elsewhere', 1);"))
        ns = lambda d, n: f"(SELECT id FROM cortex.namespaces WHERE design = '{d}' AND name = '{n}')"  # noqa: E731
        digest = lambda d, n: (f"INSERT INTO sonar.statement_digests (design, capture, namespace, digest, statement, executions) "  # noqa: E731
                               f"VALUES ('{d}', '{stats}', {ns(d, n)}, 'abc', 'SELECT ?', 1);")
        rc, _, err = sonar(digest(d1, "shop") + digest(d1, "billing"))
        check(rc == 0, "one statement run in two databases is kept twice, once under each", err)
        rc, _, err = sonar(digest(d1, "shop"))
        # the capture's own table refuses it, by its copy of the key (statement_digests_<capture>_capture_namespace_digest_key)
        check(rc != 0 and "_capture_namespace_digest_key" in err, "the same statement twice in one database of one capture is refused", err)
        rc, _, err = sonar(f"INSERT INTO sonar.statement_digests (design, capture, namespace, digest, statement, executions) "
                           f"VALUES ('{d1}', '{stats}', {ns(d2, 'elsewhere')}, 'def', 'SELECT ?', 1);")
        check(rc != 0 and "statement_digests_design_namespace_fkey" in err, "a digest under another design's database is refused", err)

        rc, _, err = sonar(f"SELECT sonar.drop_capture('{cap}');")
        check(rc != 0 and "cancel it first" in err, "drop_capture refuses a capture still reading", err)
        sonar(f"UPDATE sonar.captures SET state = 'captured', ended_at = now() WHERE id = '{cap}';")
        rc, _, err = sonar(f"SELECT sonar.drop_capture('{cap}');")
        left = store.value(f"SELECT (SELECT count(*) FROM sonar.captures WHERE id = '{cap}') || ' ' || (SELECT count(*) FROM sonar.capture_items) || ' ' || "
                           f"(SELECT count(*) FROM pg_class WHERE relname LIKE '%{hexid}') || ' ' || "
                           f"(SELECT (capture IS NULL AND capture_dropped_at IS NOT NULL) FROM sonar.populations WHERE id = '{pop}') || ' ' || "
                           f"(SELECT count(*) FROM cortex.designs WHERE id = '{design}')")
        check(rc == 0 and left == "0 0 0 true 1", f"drop_capture drops its tables, the capture and its items, marks its populate, keeps the schema: {left}", err or left)
    print(f"{'pass' if not bad else 'FAIL'}  Sonar's store: {len(bad)} findings")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
