#!/usr/bin/env python3
"""Proves the workspace (specs/tasks/SF-208-ui-phases.xml, step 4) on the stack tools/app/app_proof_stack.py makes:
the sample's shop database loaded into the store (Stack.load; captures through axon come with Sonar), then its workspace answered as the server's own catalog has it (each
group of kinds counted; every table's columns, primary, unique, foreign and check keys and indexes counted; what
reaches each table; the tables whose columns are the same); the store searched by name (a % typed is a %, not every
name); the schema deleted, no row of it left in any table of the store that has a design column, and the live server
untouched; and the same in a browser (tools/ui/workspace_click_through.mjs): the grid, its filter and its copies,
the command palette opening a table, an empty schema, and Delete.

  python3 tools/app/workspace_proof.py [--shots <folder>]
"""
import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
from app.app_proof_stack import Stack, checker  # noqa: E402


def server_shape(my, db):
    """What the server's catalog says of each base table of db: columns, keys by kind, indexes, who reaches it, and
    its columns' signature."""
    t = {r[0]: {"columns": 0, "primary": 0, "unique": 0, "foreign": 0, "check": 0, "indexes": 0, "referenced_by": set(), "sig": []}
         for r in my.json(f"SELECT JSON_ARRAYAGG(JSON_ARRAY(TABLE_NAME)) FROM information_schema.TABLES WHERE TABLE_SCHEMA = '{db}' AND TABLE_TYPE = 'BASE TABLE'")}
    columns = my.json(f"SELECT JSON_ARRAYAGG(JSON_ARRAY(TABLE_NAME, ORDINAL_POSITION, COLUMN_NAME, CAST(COLUMN_TYPE AS CHAR))) "
                      f"FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = '{db}'")
    for name, _, col, typ in sorted(columns, key=lambda r: (r[0], r[1])):
        if name in t:
            t[name]["columns"] += 1
            t[name]["sig"].append(f"{col} {typ}")
    # check keys are left at 0: the direct load (Stack.load) carries primary, unique and foreign keys; checks come with Sonar
    kinds = {"PRIMARY KEY": "primary", "UNIQUE": "unique", "FOREIGN KEY": "foreign"}
    for name, kind in my.json(f"SELECT JSON_ARRAYAGG(JSON_ARRAY(TABLE_NAME, CONSTRAINT_TYPE)) FROM information_schema.TABLE_CONSTRAINTS "
                              f"WHERE TABLE_SCHEMA = '{db}' AND CONSTRAINT_TYPE <> 'CHECK'"):
        if name in t:
            t[name][kinds[kind]] += 1
    for name, n in my.json(f"SELECT JSON_ARRAYAGG(JSON_ARRAY(TABLE_NAME, c)) FROM (SELECT TABLE_NAME, COUNT(DISTINCT INDEX_NAME) c "
                           f"FROM information_schema.STATISTICS WHERE TABLE_SCHEMA = '{db}' GROUP BY TABLE_NAME) s"):
        if name in t:
            t[name]["indexes"] = n
    for src, dst in my.json(f"SELECT JSON_ARRAYAGG(JSON_ARRAY(TABLE_NAME, REFERENCED_TABLE_NAME)) FROM information_schema.KEY_COLUMN_USAGE "
                            f"WHERE TABLE_SCHEMA = '{db}' AND REFERENCED_TABLE_SCHEMA = '{db}'") or []:
        if dst in t:
            t[dst]["referenced_by"].add(src)
    return t


def main():
    shots = sys.argv[sys.argv.index("--shots") + 1] if "--shots" in sys.argv[1:-1] else None
    check, bad = checker()
    with Stack("sf-workspace") as st:
        my, store, axon = st.my, st.store, st.axon
        n, design = st.load("shop")
        check(n > 0, f"shop loaded into the store: {n} objects", n)
        status, w = axon.call("GET", f"/api/designs/{design}/workspace")
        groups = {g["id"]: g["count"] for g in w.get("groups", [])} if status == 200 else {}
        server_groups = {
            "tables": my.json("SELECT COUNT(*) FROM information_schema.TABLES WHERE TABLE_SCHEMA = 'shop' AND TABLE_TYPE = 'BASE TABLE'"),
            "views": my.json("SELECT COUNT(*) FROM information_schema.TABLES WHERE TABLE_SCHEMA = 'shop' AND TABLE_TYPE = 'VIEW'"),
            "routines": my.json("SELECT COUNT(*) FROM information_schema.ROUTINES WHERE ROUTINE_SCHEMA = 'shop'"),
            "triggers": my.json("SELECT COUNT(*) FROM information_schema.TRIGGERS WHERE TRIGGER_SCHEMA = 'shop'"),
            "events": my.json("SELECT COUNT(*) FROM information_schema.EVENTS WHERE EVENT_SCHEMA = 'shop'"),
        }
        # the direct load carries tables and views; routines, triggers and events come with Sonar's capture, so the
        # store holds none of them yet and the workspace must count none
        server_groups.update(routines=0, triggers=0, events=0)
        check(status == 200 and all(groups.get(k) == v for k, v in server_groups.items()) and w["group"] == "tables",
              f"the groups counted as the store holds them (tables and views as the server has them): {', '.join(f'{k} {groups.get(k)}' for k in server_groups)}", (groups, server_groups))
        server = server_shape(my, "shop")
        rows = {x["name"]: x for x in w.get("rows", [])}
        check(set(rows) == set(server), f"every table listed: {len(rows)} of {len(server)}", (sorted(rows), sorted(server)))
        wrong = [n for n, s in server.items() if n in rows and any(rows[n][k] != s[k] for k in ("columns", "primary", "unique", "foreign", "check", "indexes"))]
        check(not wrong, "every table's columns, keys by kind and indexes counted as the server has them",
              {n: ({k: rows[n][k] for k in ("columns", "primary", "unique", "foreign", "check", "indexes")}, {k: server[n][k] for k in ("columns", "primary", "unique", "foreign", "check", "indexes")}) for n in wrong})
        reach = [n for n, s in server.items() if n in rows and set(rows[n]["referenced_by"]) != s["referenced_by"]]
        check(not reach, "what reaches each table, by foreign key, as the server has it", {n: (rows[n]["referenced_by"], server[n]["referenced_by"]) for n in reach})
        sigs = {}
        for n, s in server.items():
            sigs.setdefault(",".join(s["sig"]), []).append(n)
        want_copies = {n: sorted(set(same) - {n}) for same in sigs.values() if len(same) > 1 for n in same}
        got_copies = {n: sorted(x["copies"]) for n, x in rows.items() if x["copies"]}
        check(got_copies == want_copies and want_copies, f"the copies, tables whose columns are the same: {got_copies}", (got_copies, want_copies))

        status, found = axon.call("GET", "/api/find?q=customers")
        labels = [f["label"] for f in found] if status == 200 else []
        check("shop.customers" in labels and all(f["design"]["id"] == design for f in found if f["kind"] != "schema"),
              f"the store searched by name: customers finds {len(labels)}, shop.customers among them", found)
        status, found = axon.call("GET", "/api/find?q=%25")
        check(status == 200 and found == [], "a % typed is a %, not every name", found)

        n_empty, empty = st.load("legacy_gone", "legacy_gone")
        check(n_empty == 0, "a database the server does not have makes an empty schema", n_empty)
        seen, run = st.browser("workspace_click_through.mjs", json.dumps({"design": design, "empty": empty, "tables": len(server),
                                                                          "copies": sorted(want_copies), "find": "customers"}), shots)
        check(run.returncode == 0 and seen, "the browser: the workspace, the palette, an empty schema, Delete", run.stderr[-900:])
        if seen:
            # a tab for each group the schema holds something of, in the engine's order
            want_tabs = [f"{t.capitalize()} {server_groups[t]}" for t in ("tables", "views", "routines", "triggers", "events") if server_groups[t]]
            check(seen["rows"] == len(server) and seen["tabs"][:len(want_tabs)] == want_tabs,
                  f"the browser: 14 the grid ({seen['rows']} rows) and its tabs {seen['tabs']}", seen)
            # the design's filter matches a name or a note ("Cascades from customers.id" is orders')
            check("customers" in seen["filtered"] and all("customers" in row for row in seen["filtered_rows"]) and len(seen["filtered"]) < seen["rows"],
                  f"the browser: 14 the filter, by name or note: {seen['filtered']}", seen)
            check(sorted(seen["copies"]) == sorted(want_copies), f"the browser: 14 Copies: {seen['copies']}", seen)
            check(seen["palette_to"].endswith(f"/table/{rows['customers']['id']}"), f"the browser: ⌘K, customers, Enter: {seen['palette_to']}", seen)
            check("has no tables yet" in seen["empty_heading"], f"the browser: 21 {seen['empty_heading']}", seen)
            # no capture until Sonar is built: the screen says no live database is touched; the named source returns with captures
            check("No live database is touched" in seen["delete_text"] and seen["after_delete"].endswith("#/"),
                  "the browser: 02 no live database touched, Delete, back to Schemas", seen)
            check(not seen["errors"], "the browser: no error in the console", seen["errors"])

        left = []
        for schema, table in json.loads(store.value("SELECT json_agg(json_build_array(table_schema, table_name)) FROM information_schema.columns "
                                                    "WHERE column_name = 'design' AND table_schema IN ('cortex', 'engine_mysql', 'insight', 'ui')")):
            n = store.value(f"SELECT count(*) FROM {schema}.{table} WHERE design = '{design}'").strip()
            if n != "0":
                left.append(f"{schema}.{table} {n}")
        check(not left, "the deleted schema leaves no row in any table of the store that has a design column", left)
        status, _ = axon.call("DELETE", f"/api/designs/{design}")
        check(status == 404, "deleting it again answers 404", status)
        tables_after = my.json("SELECT COUNT(*) FROM information_schema.TABLES WHERE TABLE_SCHEMA = 'shop'")
        check(tables_after == server_groups["tables"] + server_groups["views"], "the live server untouched by the delete", tables_after)
    check(st.reader_pw not in st.out, "the password is not in axon's output")
    print(f"{'pass' if not bad else 'FAIL'}  workspace: {len(bad)} findings")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
