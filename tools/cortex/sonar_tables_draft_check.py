#!/usr/bin/env python3
"""Proves Sonar's store change as docs/reading_a_source.xml drafts it, before it enters schema/: a store installed
from the source in a container, the draft's definitions run on it as written (each a code block of the section "The
store change, a draft for the owner's review"), then: every constraint named as PostgreSQL names its own (each table
made again with its constraint names taken out, the names compared); a workspace's default for a setting once, a value
of the setting's own type alone, a connection's value and a capture's not both; a capture from a dump naming its file;
cortex.open_capture making the capture's own table, once; the capture's rows kept in it, an answer row a JSON object;
cortex.drop_capture dropping the table, the capture, its items and its settings; cortex_reader reading and not
writing; and what an engine's owner reads of its engine's captures, said as found.

  python3 tools/cortex/sonar_tables_draft_check.py
"""
import os
import re
import sys
import xml.etree.ElementTree as ET

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
from sf.source_loader import ROOT, install_all  # noqa: E402
from sf.store_container import Store  # noqa: E402

DOC = os.path.join(ROOT, "docs", "reading_a_source.xml")
SECTION = "The store change, a draft for the owner's review"
# the order they load in: each after what its keys name
ORDER = ["cortex.workspaces", "cortex.sonar_capture_kinds", "cortex.sonar_settings", "cortex.workspace_captures",
         "cortex.workspace_capture_items", "cortex.workspace_capture_rows", "cortex.workspace_sonar_settings",
         "cortex.workspace_populations", "cortex.workspace_population_items", "cortex.workspace_population_checks",
         "cortex.open_capture and cortex.drop_capture", "cortex.engines_of, changed"]
# the parts that are functions, not tables: no constraint names to compare
FUNCTIONS = {"cortex.open_capture and cortex.drop_capture", "cortex.engines_of, changed"}


def blocks():
    section = next(s for s in ET.parse(DOC).getroot().iter("section") if s.get("title") == SECTION)
    return {p.get("title"): (p.find("code").text or "") for p in section.iter("part")}


def unnamed(create):
    """The CREATE TABLE with its constraint names taken out, made in the schema namecheck."""
    s = re.sub(r"CONSTRAINT \w+ ", "", create)
    return re.sub(r"CREATE TABLE cortex\.(\w+)", r"CREATE TABLE namecheck.\1", s, count=1)


def main():
    bad = []

    def check(ok, what, detail=""):
        print(f"  {'pass' if ok else 'FAIL'}  {what}" + ("" if ok else f": {str(detail)[:600]}"), flush=True)
        if not ok:
            bad.append(what)

    code = blocks()
    check(set(code) == set(ORDER), f"the draft's parts: {len(code)}", sorted(code))
    with Store("sf-sonar-draft") as store:
        install_all(store)
        print("  ready  a store installed from the source", flush=True)
        for part in ORDER:
            rc, _, err = store.sql(code[part], check=False)
            check(rc == 0, f"{part} loads as written", err.strip())
        if bad:
            print(f"FAIL  the Sonar draft: {len(bad)} findings")
            return 1

        store.sql("CREATE SCHEMA namecheck;")
        for part in [p for p in ORDER if p not in FUNCTIONS]:
            table = part.split(".")[1]
            create = re.search(r"CREATE TABLE .*?\n\)( PARTITION BY [^;]*)?;", code[part], re.S).group(0)
            rc, _, err = store.sql(unnamed(create), check=False)
            ours = store.value(f"SELECT string_agg(conname, ',' ORDER BY conname) FROM pg_constraint WHERE conrelid = 'cortex.{table}'::regclass")
            theirs = store.value(f"SELECT string_agg(conname, ',' ORDER BY conname) FROM pg_constraint WHERE conrelid = 'namecheck.{table}'::regclass")
            check(rc == 0 and ours == theirs, f"{part}: every constraint named as PostgreSQL names its own",
                  err.strip() or sorted(set(ours.split(",")) ^ set(theirs.split(","))))

        def as_service(sql):
            return store.sql(f"BEGIN; SET ROLE cortex_service;\n{sql}\nCOMMIT;", check=False)

        ws = store.value("SELECT id FROM cortex.workspaces")
        check(store.value("SELECT count(*) FROM cortex.workspaces") == "1", "the install writes one workspace")
        rc, _, err = as_service(f"INSERT INTO cortex.workspace_sonar_settings (workspace, setting, value_type, value_integer) VALUES ('{ws}', 'sessions', 'integer', 2);")
        check(rc == 0, "a workspace's default for a setting is kept", err)
        rc, _, err = as_service(f"INSERT INTO cortex.workspace_sonar_settings (workspace, setting, value_type, value_integer) VALUES ('{ws}', 'sessions', 'integer', 3);")
        check(rc != 0 and "workspace_sonar_settings_workspace_connection_capture_setti_key" in err, "a second default for it is refused (one, not one per NULL)", err)
        rc, _, err = as_service(f"INSERT INTO cortex.workspace_sonar_settings (workspace, setting, value_type, value_number) VALUES ('{ws}', 'batch', 'integer', 5);")
        check(rc != 0 and "workspace_sonar_settings_check" in err, "a value in another type's column is refused", err)
        rc, _, err = as_service(f"INSERT INTO cortex.workspace_sonar_settings (workspace, setting, value_type, value_number) VALUES ('{ws}', 'batch', 'number', 5);")
        check(rc != 0 and "workspace_sonar_settings_setting_value_type_fkey" in err, "a value of a type its setting does not declare is refused", err)
        rc, _, err = as_service(f"INSERT INTO cortex.workspace_sonar_settings (workspace, setting, value_type, value_integer) VALUES ('{ws}', 'mysql/pause_above', 'integer', 40);")
        check(rc == 0, "an engine's own setting takes a value", err)

        rc, _, err = as_service(f"INSERT INTO cortex.workspace_captures (workspace, kind, engine, source) VALUES ('{ws}', 'schema', 'mysql', 'dump');")
        check(rc != 0 and "workspace_captures_check" in err, "a capture from a dump without its file is refused", err)
        rc, out, err = as_service(f"INSERT INTO cortex.workspace_captures (workspace, kind, engine, source) VALUES ('{ws}', 'schema', 'mysql', 'connection') RETURNING id;")
        cap = out.split()[0] if rc == 0 and out.split() else None
        check(cap is not None, "a capture is kept", err)
        rc, out, err = as_service(f"SELECT cortex.open_capture('{cap}'); SELECT cortex.open_capture('{cap}');")
        names = out.split()
        part = f"workspace_capture_rows_{cap.replace('-', '')}"
        check(rc == 0 and names == [part, part] and store.value(f"SELECT relispartition FROM pg_class WHERE oid = 'cortex.{part}'::regclass") == "t",
              f"open_capture makes the capture's own table, once: {part}", err or names)
        rc, out, err = as_service(f"INSERT INTO cortex.workspace_capture_items (capture, position, step, source, statement, namespace) VALUES "
                                  f"('{cap}', 1, 'tables', 'information_schema.COLUMNS', 'SELECT 1', 'shop') RETURNING id;")
        item = out.split()[0] if rc == 0 and out.split() else None
        check(item is not None, "an item of its plan is kept", err)
        rc, _, err = as_service(f"INSERT INTO cortex.workspace_capture_rows (capture, item, position, namespace, object, part, \"row\") VALUES "
                                f"('{cap}', '{item}', 1, 'shop', 'customers', 'id', '{{\"COLUMN_NAME\": \"id\", \"ORDINAL_POSITION\": 1}}');")
        check(rc == 0 and store.value(f"SELECT count(*) FROM cortex.{part}") == "1", "its rows land in its own table, read through the one over them all", err)
        rc, _, err = as_service(f"INSERT INTO cortex.workspace_capture_rows (capture, item, position, \"row\") VALUES ('{cap}', '{item}', 2, '[1, 2]');")
        check(rc != 0 and "workspace_capture_rows_row_check" in err, "an answer row that is not a JSON object is refused", err)
        rc, _, err = as_service(f"INSERT INTO cortex.workspace_sonar_settings (workspace, connection, capture, setting, value_type, value_integer) "
                                f"VALUES ('{ws}', NULL, '{cap}', 'sessions', 'integer', 2);")
        check(rc == 0, "the value a capture ran with is kept", err)

        rc, out, err = store.sql("BEGIN; SET ROLE cortex_reader; SELECT count(*) FROM cortex.workspace_capture_rows; COMMIT;", check=False)
        check(rc == 0 and out.strip().endswith("1"), "cortex_reader reads the captures", err)
        rc, _, err = store.sql(f"BEGIN; SET ROLE cortex_reader; INSERT INTO cortex.workspace_captures (workspace, kind, engine, source) VALUES ('{ws}', 'schema', 'mysql', 'connection'); COMMIT;", check=False)
        check(rc != 0 and "permission denied" in err, "cortex_reader writes none", err)
        rc, out, err = store.sql("BEGIN; SET ROLE engine_mysql_owner; SELECT count(*) FROM cortex.workspace_captures; SELECT count(*) FROM cortex.workspace_capture_rows; COMMIT;", check=False)
        seen = out.split() if rc == 0 else []
        check(seen == ["1", "1"], f"engine_mysql_owner, as its populate function runs, reads its engine's capture and rows: {seen}", err.strip())
        rc, out, err = store.sql("BEGIN; SET ROLE engine_mysql_owner; UPDATE cortex.workspace_captures SET sharing = 'global'; COMMIT;", check=False)
        check(rc != 0 and "permission denied" in err, "engine_mysql_owner writes no capture", err.strip())

        # a populate of it: its list's items kept in the capture's own table, each verified
        design = store.value("INSERT INTO cortex.designs (name, engine, engine_version, flavor) VALUES ('sonar-draft', 'mysql', '8.0', 'mysql') RETURNING id")
        rc, out, err = as_service(f"INSERT INTO cortex.workspace_populations (workspace, capture, kind, design, expected) VALUES "
                                  f"('{ws}', '{cap}', 'schema', '{design}', '{{\"objects\": 1, \"columns\": 1}}') RETURNING id;")
        pop = out.split()[0] if rc == 0 and out.split() else None
        check(pop is not None, "a populate of the capture is kept, its expected counts with it", err)
        items_part = f"workspace_population_items_{cap.replace('-', '')}"
        rc, _, err = as_service(f"INSERT INTO cortex.workspace_population_items (capture, population, position, step, namespace, object, statement, expected) VALUES "
                                f"('{cap}', '{pop}', 1, 'objects', 'shop', 'customers', 'SELECT 1', '{{\"columns\": 1}}');")
        check(rc == 0 and store.value(f"SELECT count(*) FROM cortex.{items_part}") == "1", "its list's items land in the capture's own table", err)
        rc, _, err = as_service(f"UPDATE cortex.workspace_population_items SET state = 'done', written = '{{\"columns\": 2}}', done_at = now() WHERE population = '{pop}';")
        check(rc != 0 and "workspace_population_items_check" in err, "an item written otherwise than expected is never done (the store verifies too)", err)
        rc, _, err = as_service(f"UPDATE cortex.workspace_population_items SET state = 'done', written = '{{\"columns\": 1}}', done_at = now() WHERE population = '{pop}';")
        check(rc == 0, "an item written as expected is done", err)
        rc, _, err = as_service(f"UPDATE cortex.workspace_population_items SET state = 'done', difference = '{{\"columns\": [1, 2]}}' WHERE population = '{pop}';")
        check(rc != 0 and "workspace_population_items_check" in err, "an item with a difference is never done", err)
        rc, _, err = as_service(f"UPDATE cortex.workspace_population_items SET state = 'failed', written = '{{\"columns\": 2}}', difference = '{{\"columns\": [1, 2]}}' WHERE population = '{pop}';")
        check(rc == 0, "an item whose counts differ is failed, what was written and the difference both kept", err)

        # a second capture: an item of the first's populate filed under it is refused
        rc, out, err = as_service(f"INSERT INTO cortex.workspace_captures (workspace, kind, engine, source) VALUES ('{ws}', 'schema', 'mysql', 'connection') RETURNING id;")
        other = out.split()[0] if rc == 0 and out.split() else None
        as_service(f"SELECT cortex.open_capture('{other}');")
        rc, _, err = as_service(f"INSERT INTO cortex.workspace_population_items (capture, population, position, step, statement, expected) VALUES "
                                f"('{other}', '{pop}', 1, 'objects', 'SELECT 1', '{{}}');")
        check(rc != 0 and "workspace_population_items_capture_population_fkey" in err, "a populate's item filed under another capture is refused", err)
        rc, _, err = as_service(f"UPDATE cortex.workspace_populations SET state = 'populated', verified = '{{\"objects\": 0}}', ended_at = now() WHERE id = '{pop}';")
        check(rc != 0 and "workspace_populations_check4" in err, "a populate whose verified totals differ from the expected is never populated", err)
        as_service(f"UPDATE cortex.workspace_captures SET state = 'cancelled', why = 'the check''s own', ended_at = now() WHERE id = '{other}'; SELECT cortex.drop_capture('{other}');")
        found = store.value("SELECT string_agg(p, ',') FROM cortex.capture_partitioned() p")
        check(found == "workspace_capture_rows,workspace_population_checks,workspace_population_items",
              f"the tables kept a capture to a table are read from the catalog, none listed in a function: {found}", found)

        # the check after the load: the source asked again, each object against the store
        checks_part = f"workspace_population_checks_{cap.replace('-', '')}"
        rc, _, err = as_service(f"INSERT INTO cortex.workspace_population_checks (capture, population, position, namespace, kind, object) VALUES "
                                f"('{cap}', '{pop}', 1, 'shop', 'table', 'customers'), ('{cap}', '{pop}', 2, 'shop', 'table', 'orders');")
        check(rc == 0 and store.value(f"SELECT count(*) FROM cortex.{checks_part}") == "2", "the check's objects land in the capture's own table", err)
        rc, _, err = as_service(f"UPDATE cortex.workspace_population_checks SET result = 'match', statement = 'SELECT 1', source = '{{\"columns\": 1}}', "
                                f"store = '{{\"columns\": 2}}', checked_at = now() WHERE population = '{pop}' AND position = 1;")
        check(rc != 0 and "workspace_population_checks_check1" in err, "a match whose source and store counts differ is refused", err)
        rc, _, err = as_service(f"UPDATE cortex.workspace_population_checks SET result = 'match', statement = 'SELECT 1', source = '{{\"columns\": 1}}', "
                                f"store = '{{\"columns\": 1}}', checked_at = now() WHERE population = '{pop}' AND position = 1;")
        check(rc == 0, "a match is kept", err)
        rc, _, err = as_service(f"UPDATE cortex.workspace_population_checks SET result = 'missing', statement = 'SELECT 1', source = '{{\"columns\": 4}}', "
                                f"checked_at = now() WHERE population = '{pop}' AND position = 2;")
        check(rc == 0, "an object the source has and the store has not is missing", err)

        rc, _, err = as_service(f"SELECT cortex.drop_capture('{cap}');")
        check(rc != 0 and "cancel it first" in err, "drop_capture refuses a capture still reading", err)
        rc, _, err = as_service(f"UPDATE cortex.workspace_captures SET state = 'captured', ended_at = now() WHERE id = '{cap}';")
        check(rc == 0, "the capture ends", err)
        rc, _, err = as_service(f"SELECT cortex.drop_capture('{cap}');")
        left = store.value(f"SELECT (SELECT count(*) FROM cortex.workspace_captures) || ' ' || (SELECT count(*) FROM cortex.workspace_capture_items) || ' ' || "
                           f"(SELECT count(*) FROM cortex.workspace_sonar_settings WHERE capture IS NOT NULL) || ' ' || (to_regclass('cortex.{part}') IS NULL)")
        check(rc == 0 and left == "0 0 0 true", f"drop_capture drops its table, the capture, its items and its settings: {left}", err)
        marked = store.value(f"SELECT (capture IS NULL) || ' ' || (capture_dropped_at IS NOT NULL) || ' ' || "
                             f"(to_regclass('cortex.{items_part}') IS NULL AND to_regclass('cortex.{checks_part}') IS NULL) || ' ' || "
                             f"(SELECT count(*) FROM cortex.designs WHERE id = '{design}') FROM cortex.workspace_populations WHERE id = '{pop}'")
        check(marked == "true true true 1", f"its populate kept, marked capture deleted, its items' table dropped, its schema kept: {marked}", marked)
    print(f"{'pass' if not bad else 'FAIL'}  the Sonar draft: {len(bad)} findings")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
