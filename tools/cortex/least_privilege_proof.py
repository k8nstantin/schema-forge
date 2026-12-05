#!/usr/bin/env python3
"""Least privilege, read from the catalog and tried through the accounts themselves, on the cortex with two engines
plugged in, the workspace and Sonar's store:

  every account   LOGIN alone (the owner not even that), a member of no role, connects to schema_forge, makes no
                  temporary table, creates, alters or drops nothing, reads no password, touches no server file
  every table     of the cortex, the workspace and Sonar: exactly the privileges the policy gives each account (below),
                  no more, no less
  every function  executed only where the policy says (undo by the app and the agent, the fence's check by all)
  the fence       an engine's account sees and writes its own engine's designs only; the app, the agent and the reader
                  see every design

  python3 tools/cortex/least_privilege_proof.py
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
from sf.cortex_test_fixture import MYSQL_TABLE, MYSQL_TABLE_VALUES, in_turn, installed, new_design, plug, plugin_turn  # noqa: E402

DECLARED = ("plugins", "plugin_tables", "engines", "engine_versions", "engine_flavors", "object_kinds")
MODEL = ("namespaces", "objects", "columns", "indexes", "index_parts", "constraints", "constraint_columns", "dependencies", "instance_settings")
ENGINE_ACCOUNTS = ("engine_mysql_service", "engine_postgresql_service")
CORTEX_ACCOUNTS = ("cortex_service", "cortex_agent", "cortex_reader")
ACCOUNTS = CORTEX_ACCOUNTS + ENGINE_ACCOUNTS + ("sonar_service", "workspace_service")
OWNERS = ("cortex_owner", "engine_mysql_owner", "engine_postgresql_owner", "sonar_owner", "workspace_owner")
# the schemas whose every table the policy below gives: the information system, where the work is done, and Sonar's
# store (docs/reading_a_source.xml)
SCHEMAS = ("cortex", "workspace", "sonar")
IN_SCHEMAS = ", ".join(f"'{s}'" for s in SCHEMAS)


PLUGIN_READS = ("engines", "engine_versions", "engine_flavors", "object_kinds", "designs")
# a connection's tests (task SF-88, step 1), kept by the app
TESTS = ("workspace.connection_tests", "workspace.connection_test_steps", "workspace.connection_test_rights")
# a change sent to a live server and its statements, kept by the app
LIVE = ("cortex.live_changes", "cortex.live_change_statements")
# Sonar's declarations, written by the install alone
SONAR_DECLARED = ("sonar.capture_kinds", "sonar.settings", "sonar.steps")
# what Sonar captured, read by the engine whose capture it is, to populate its own tables
CAPTURED = ("captures", "capture_rows", "capture_items")
# the cortex's model Sonar reads, to write a measure against its object
SONAR_READS = ("namespaces", "objects", "indexes")
# the tables of a design's own rows outside the model, fenced as the design's other tables are
FENCED_BY_DESIGN = LIVE + ("workspace.design_connections", "sonar.object_sizes", "sonar.object_activity", "sonar.index_activity", "sonar.statement_digests")
# the columns each account updates, table by table, where it may not update the table whole; no other column of them
UPDATES = {"cortex_service": {"cortex.live_changes": {"outcome", "errno", "sqlstate", "message", "turn", "ended_at"}},
           "engine_mysql_service": {"workspace.connections": {"name", "comment"}},
           "engine_postgresql_service": {"workspace.connections": {"name", "comment"}},
           "sonar_service": {"workspace.design_connections": {"connection", "updated_at"},
                             "sonar.captures": {"source_version", "flavor", "source_identity", "account", "state", "why", "ended_at", "sharing", "design"},
                             "sonar.capture_items": {"state", "tries", "rows_returned", "errno", "sqlstate", "message", "read_at"},
                             "sonar.populations": {"turn", "state", "why", "verified", "ended_at"},
                             "sonar.population_items": {"written", "difference", "state", "tries", "error", "done_at"},
                             "sonar.population_checks": {"statement", "source", "store", "result", "difference", "checked_at"},
                             "sonar.workspace_settings": {"value_integer", "value_number", "value_text", "value_boolean", "set_at"}}}


def policy(account, qualified):
    """The privileges the policy gives an account on a table of SCHEMAS: the least each one's work needs (UPDATE of
    some columns alone is in UPDATES, not here: has_table_privilege counts a table-wide grant only)."""
    schema, table = qualified.split(".")
    cortex = account in CORTEX_ACCOUNTS
    if schema == "workspace":
        if table == "connections":
            # an engine's account writes its own engine's connections (fenced by engine); the app and Sonar read them
            return {"SELECT", "INSERT", "DELETE"} if account in ENGINE_ACCOUNTS else {"SELECT"} if cortex or account == "sonar_service" else set()
        if table == "design_connections":
            return {"SELECT", "INSERT"} if account == "sonar_service" else {"SELECT"} if cortex else set()
        if qualified in TESTS:
            return {"SELECT", "INSERT"} if account == "cortex_service" else {"SELECT"} if cortex else set()
        return {"SELECT"} if cortex else set()
    if schema == "sonar":
        if account == "sonar_service":
            return {"SELECT"} if qualified in SONAR_DECLARED else {"SELECT", "INSERT", "DELETE"} if table == "workspace_settings" else {"SELECT", "INSERT"}
        if account == "engine_mysql_service" and table in CAPTURED:
            # the engine populates its own tables from what Sonar captured of its engine (fenced by engine)
            return {"SELECT"}
        return {"SELECT"} if cortex else set()
    if account == "sonar_service" and table in SONAR_READS:
        # the design a statistics capture's measures are written against (Sonar serves every engine)
        return {"SELECT"}
    if account in ("sonar_service", "workspace_service"):
        return set()
    if account in ENGINE_ACCOUNTS:
        # a plugin's service account: its declarations and designs to read, the model to read and write, its operations
        # to add to the app's turn; nothing else of the cortex
        if table in MODEL:
            return {"SELECT", "INSERT", "UPDATE", "DELETE"}
        return {"SELECT"} if table in PLUGIN_READS else {"SELECT", "INSERT"} if table == "operations" else set()
    if table in DECLARED or account == "cortex_reader":
        return {"SELECT"}
    if qualified in LIVE:
        return {"SELECT", "INSERT"} if account == "cortex_service" else {"SELECT"}
    if table in MODEL:
        return {"SELECT", "INSERT", "UPDATE", "DELETE"}
    return {
        "designs": {"cortex_service": {"SELECT", "INSERT", "UPDATE", "DELETE"}},
        "branches": {"cortex_service": {"SELECT", "INSERT", "UPDATE", "DELETE"}},
        "turns": {"cortex_service": {"SELECT", "INSERT", "UPDATE"}, "cortex_agent": {"SELECT", "INSERT", "UPDATE"}},
        "operations": {"cortex_service": {"SELECT", "INSERT"}, "cortex_agent": {"SELECT", "INSERT"}},
        "row_changes": {"cortex_service": {"SELECT"}, "cortex_agent": {"SELECT"}},
        "locked_versions": {"cortex_service": {"SELECT", "INSERT"}},
    }[table].get(account, {"SELECT"})


FENCES = {"cortex.designs_of(name)", "cortex.engines_of(name)"}
FUNCTIONS = {"cortex_service": FENCES | {"cortex.undo(uuid)"}, "cortex_agent": FENCES | {"cortex.undo(uuid)"},
             "cortex_reader": FENCES, "engine_mysql_service": FENCES, "engine_postgresql_service": FENCES,
             "sonar_service": FENCES | {"sonar.capture_partitioned()", "sonar.open_capture(uuid)", "sonar.drop_capture(uuid)",
                                         "sonar.analyze_capture(uuid)"},
             "workspace_service": FENCES}


def add_connections(store):
    """The test PostgreSQL engine's connection table (MySQL's is the real engine_mysql.connections): made by its owner,
    declared a plug in cortex.plugin_tables by cortex_owner, as the source declares every plugin table, and fitted by
    cortex.fit_plugin again."""
    store.sql("""BEGIN; SET ROLE engine_postgresql_owner;
        CREATE TABLE engine_postgresql.connections (id UUID NOT NULL PRIMARY KEY REFERENCES workspace.connections (id) ON DELETE CASCADE, host TEXT);
        RESET ROLE; SET ROLE cortex_owner;
        INSERT INTO cortex.plugin_tables (plugin, name, extends, comment) VALUES ('postgresql', 'connections', 'workspace_connections', 'a test connection');
        RESET ROLE; SET ROLE engine_postgresql_owner;
        SELECT cortex.fit_plugin('postgresql');
        COMMIT;""")


# a connection's own row, by engine: the real engine_mysql.connections' columns that take no default, the test engine's
CONNECTION_ROW = {"mysql": ("host, port, user_name, password_kept, tls", "'db.example', 3306, 'app', 'keychain', 'off'"),
                  "postgresql": ("host", "'db.example'")}


def connection(store, engine, name, account=None):
    """A connection written whole by an account (its engine's by default), its two rows in two statements of one
    transaction; returns (exit, its id or the error)."""
    ns = f"engine_{engine}"
    cols, values = CONNECTION_ROW[engine]
    rc, out, err = store.sql(f"""BEGIN; SET ROLE {account or ns + '_service'};
        WITH c AS (INSERT INTO workspace.connections (name, engine) VALUES ('{name}', '{engine}') RETURNING id)
        SELECT set_config('sf.connection', id::text, true) FROM c \\gset
        INSERT INTO {ns}.connections (id, {cols}) VALUES (current_setting('sf.connection')::uuid, {values}) RETURNING id;
        COMMIT;""", check=False)
    return rc, (out.split()[0] if rc == 0 else err.strip())


def main():
    bad = []

    def check(ok, what, out=""):
        print(f"  {'pass' if ok else 'FAIL'}  {what}")
        if not ok:
            if out:
                print(f"        {out.strip()[:600]}")
            bad.append(what)

    store = installed("sf-cortex-privileges")
    try:
        add_connections(store)
        print("== what each account is")
        roles = "', '".join(ACCOUNTS + OWNERS)
        for line in store.value("SELECT string_agg(rolname || '|' || rolsuper || rolcreatedb || rolcreaterole || rolreplication || rolbypassrls || '|' || rolcanlogin "
                                f"|| '|' || (SELECT count(*) FROM pg_auth_members m WHERE m.member = r.oid), E'\\n' ORDER BY rolname) FROM pg_roles r WHERE rolname IN ('{roles}')").splitlines():
            name, attrs, login, member = line.split("|")
            owner = name in OWNERS
            check(attrs == "falsefalsefalsefalsefalse" and login == ("false" if owner else "true") and member == "0",
                  f"{name}: {'no login, owns its namespace' if owner else 'LOGIN'} alone, a member of no role")
        names = store.value(f"SELECT count(*) FROM pg_roles WHERE rolname IN ('{roles}')")
        check(names == str(len(ACCOUNTS + OWNERS)), f"every namespace's roles named after it: <namespace>_owner and <namespace>_service ({names} of {len(ACCOUNTS + OWNERS)})")
        for a in ACCOUNTS:
            # the server's default databases are never touched: a service account reaches them as PUBLIC does, by
            # PostgreSQL's own defaults; schema_forge it reaches by its own grant
            sf = store.value(f"SELECT has_database_privilege('{a}', 'schema_forge', 'CONNECT')")
            check(sf == "t", f"{a} connects to schema_forge ({sf})")
            temp = store.value(f"SELECT has_database_privilege('{a}', 'schema_forge', 'TEMPORARY')")
            check(temp == "f", f"{a} makes no temporary table")
            create = store.value(f"SELECT coalesce(string_agg(nspname, ' '), '') FROM pg_namespace WHERE has_schema_privilege('{a}', oid, 'CREATE')")
            check(create == "", f"{a} creates in no schema ({create or 'none'})")
        print(f"== every table of {', '.join(SCHEMAS)}, against the policy")
        # every table and partitioned parent (a capture's partitions are made by sonar.open_capture, none at install)
        tables = store.value("SELECT string_agg(n.nspname || '.' || c.relname, ' ' ORDER BY n.nspname, c.relname) FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace "
                             f"WHERE n.nspname IN ({IN_SCHEMAS}) AND c.relkind IN ('r', 'p') AND NOT c.relispartition").split()
        for a in ACCOUNTS:
            wrong = []
            for t in tables:
                have = set(store.value(f"SELECT coalesce(string_agg(p, ' '), '') FROM unnest(ARRAY['SELECT','INSERT','UPDATE','DELETE','TRUNCATE','REFERENCES','TRIGGER']) p "
                                       f"WHERE has_table_privilege('{a}', '{t}', p)").split())
                if have != policy(a, t):
                    wrong.append(f"{t} has {sorted(have)} wants {sorted(policy(a, t))}")
            check(not wrong, f"{a}: {len(tables)} tables as the policy gives them" + ("" if not wrong else ": " + "; ".join(wrong[:5])))
        print("== the columns each may update where it may not update a whole table")
        for a in ACCOUNTS:
            wrong = []
            for t in (t for t in tables if "UPDATE" not in policy(a, t)):
                have = set(store.value(f"SELECT coalesce(string_agg(attname, ' '), '') FROM pg_attribute WHERE attrelid = '{t}'::regclass AND attnum > 0 "
                                       f"AND NOT attisdropped AND has_column_privilege('{a}', attrelid, attnum, 'UPDATE')").split())
                if have != UPDATES.get(a, {}).get(t, set()):
                    wrong.append(f"{t} {sorted(have)} wants {sorted(UPDATES.get(a, {}).get(t, set()))}")
            check(not wrong, f"{a} updates only the columns it is given" + ("" if not wrong else ": " + "; ".join(wrong[:5])))
        print("== the functions each may execute")
        for a in ACCOUNTS:
            fns = set(store.value(f"SELECT coalesce(string_agg(p.oid::regprocedure::text, '|'), '') FROM pg_proc p "
                                  f"WHERE p.pronamespace IN ('cortex'::regnamespace, 'engine_mysql'::regnamespace, 'engine_postgresql'::regnamespace, "
                                  f"'workspace'::regnamespace, 'sonar'::regnamespace) "
                                  f"AND has_function_privilege('{a}', p.oid, 'EXECUTE')").split("|")) - {""}
            check(fns == FUNCTIONS[a], f"{a} executes {sorted(fns)}")
        print("== the connections and their tests (task SF-88, step 1)")
        rc, mine = connection(store, "mysql", "shop")
        rc2, theirs = connection(store, "postgresql", "warehouse")
        seen = store.value("BEGIN; SET ROLE engine_mysql_service; SELECT string_agg(name, ' ') FROM workspace.connections; COMMIT;")
        own_rows = store.value("BEGIN; SET ROLE engine_mysql_service; SELECT count(*) FROM engine_mysql.connections; COMMIT;")
        cross, cross_err = connection(store, "postgresql", "by mysql", account="engine_mysql_service")
        rc3, _, err3 = store.sql(f"BEGIN; SET ROLE engine_mysql_service; UPDATE workspace.connections SET engine = 'postgresql' WHERE id = '{mine}'; COMMIT;", check=False)
        gone = store.value(f"BEGIN; SET ROLE engine_mysql_service; DELETE FROM workspace.connections WHERE id = '{theirs}' RETURNING id; COMMIT;")
        renamed = store.value(f"BEGIN; SET ROLE engine_mysql_service; UPDATE workspace.connections SET name = 'shop on the laptop' WHERE id = '{mine}' RETURNING name; COMMIT;")
        check(rc == 0 and rc2 == 0 and seen == "shop" and own_rows == "1" and cross != 0 and rc3 != 0 and gone == "" and renamed == "shop on the laptop",
              "an engine's account writes its own engine's connections whole and sees no other engine's",
              f"{mine} {theirs}; sees {seen!r}, its own rows {own_rows}; writes another engine's: {cross} {cross_err[:120]}; changes an engine: {rc3}; "
              f"deletes another's: {gone!r}; renames its own: {renamed!r}")
        logged = store.value("SELECT count(*) FROM pg_trigger WHERE tgname = 'log_row' AND tgrelid IN ('engine_mysql.connections'::regclass, 'engine_postgresql.connections'::regclass)")
        fenced = store.value("SELECT count(*) FROM pg_policy WHERE polrelid IN ('engine_mysql.connections'::regclass, 'engine_postgresql.connections'::regclass) "
                             "AND pg_get_expr(polqual, polrelid) LIKE '%engines_of%'")
        changes = store.value("SELECT count(*) FROM cortex.row_changes WHERE tab LIKE '%connections'")
        check(logged == "0" and fenced == "2" and changes == "0", "a plugin table extending connections is accepted fenced by engine and never logged",
              f"log_row on {logged}, fenced by engine {fenced} of 2, rows logged {changes}")
        d, b = new_design(store, "read here", "mysql", "8.0", "mysql")
        rc, _, err = store.sql(f"""BEGIN; SET ROLE cortex_service;
            WITH t AS (INSERT INTO workspace.connection_tests (connection, passed, source_version) VALUES ('{mine}', true, '8.0.40') RETURNING id)
            INSERT INTO workspace.connection_test_steps (test, position, step, outcome, said) SELECT id, 1, 'reach', 'passed', 'reached' FROM t;
            COMMIT;""", check=False)
        refused = [w for w, sql in [("write a connection", "INSERT INTO workspace.connections (name, engine) VALUES ('by the app', 'mysql');"),
                                    ("change a test", "UPDATE workspace.connection_tests SET passed = false;"),
                                    ("delete a test", "DELETE FROM workspace.connection_tests;"),
                                    ("link a design to its connection", f"INSERT INTO workspace.design_connections (design, connection) VALUES ('{d}', '{mine}');")]
                   if store.sql(f"BEGIN; SET ROLE cortex_service; {sql} ROLLBACK;", check=False)[0] != 0]
        check(rc == 0 and len(refused) == 4, "cortex_service writes a connection's tests, changes none, and links no design to a connection",
              f"{err.strip()[:300]} refused: {refused}")
        rc, _, err = store.sql(f"BEGIN; SET ROLE sonar_service; INSERT INTO workspace.design_connections (design, connection) VALUES ('{d}', '{mine}'); COMMIT;", check=False)
        check(rc == 0, "sonar_service links a design to the connection it is captured from", err)
        wrote = []
        for a in ("cortex_agent", "cortex_reader"):
            n = store.value(f"BEGIN; SET ROLE {a}; SELECT (SELECT count(*) FROM workspace.connections) + (SELECT count(*) FROM engine_mysql.connections) "
                            f"+ (SELECT count(*) FROM workspace.connection_tests) + (SELECT count(*) FROM workspace.design_connections); COMMIT;")
            wrote += [f"{a}: {w}" for w, sql in [("a connection", "INSERT INTO workspace.connections (name, engine) VALUES ('x', 'mysql');"),
                                                 ("a link", f"UPDATE workspace.design_connections SET updated_at = now() WHERE design = '{d}';"),
                                                 ("a test", f"INSERT INTO workspace.connection_tests (connection, passed) VALUES ('{mine}', true);")]
                      if store.sql(f"BEGIN; SET ROLE {a}; {sql} ROLLBACK;", check=False)[0] == 0]
            # two connections (MySQL's and the test engine's), MySQL's own row of one, a test, a link
            wrote += [f"{a} read {n} rows of 5"] if n != "5" else []
        check(not wrote, "cortex_agent and cortex_reader read connections, tests and links and write none", "; ".join(wrote))
        # an engine's account reads what Sonar captured of its engine (sonar.captures, the policy above), nothing else of Sonar's
        not_engines = TESTS + LIVE + SONAR_DECLARED + ("workspace.design_connections", "workspace.workspaces", "sonar.object_sizes")
        plugin_reads = [f"{a} {t}" for a in ENGINE_ACCOUNTS for t in not_engines
                        if store.sql(f"BEGIN; SET ROLE {a}; SELECT count(*) FROM {t}; ROLLBACK;", check=False)[0] == 0]
        fence = store.value("SELECT pg_get_expr(polqual, polrelid) FROM pg_policy WHERE polrelid = 'cortex.objects'::regclass AND polname = 'own_engine'")
        unfenced = store.value("SELECT coalesce(string_agg(c.oid::regclass::text, ' '), '') FROM pg_class c WHERE c.oid = ANY (ARRAY["
                               + ", ".join(f"'{t}'::regclass" for t in FENCED_BY_DESIGN) + "]) AND NOT (c.relrowsecurity "
                               "AND EXISTS (SELECT 1 FROM pg_policy p WHERE p.polrelid = c.oid AND p.polname = 'everyone' AND pg_get_expr(p.polqual, p.polrelid) = 'true') "
                               f"AND EXISTS (SELECT 1 FROM pg_policy p WHERE p.polrelid = c.oid AND p.polname = 'own_engine' AND pg_get_expr(p.polqual, p.polrelid) = '{fence.replace(chr(39), chr(39) * 2)}'))")
        check(unfenced == "" and "designs_of" in fence, "a design's own rows outside the model (live changes, its connection, its statistics) are fenced as its other tables are",
              f"not fenced so: {unfenced}")
        public = store.value("SELECT coalesce(string_agg(p.oid::regprocedure::text, ' '), '') FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace "
                             "WHERE (n.nspname IN (SELECT namespace FROM cortex.plugins) OR n.nspname IN ('workspace', 'sonar')) "
                             "AND (p.proacl IS NULL OR EXISTS (SELECT 1 FROM aclexplode(p.proacl) a WHERE a.grantee = 0))")
        check(public == "", "no function of the cortex, the workspace, Sonar or any plugin is executable by PUBLIC", public)
        # the design goes, its link with it, so the fence below counts the two designs
        store.sql(f"BEGIN; SET ROLE cortex_service; DELETE FROM cortex.designs WHERE id = '{d}'; COMMIT;")
        print("== the fence between engines")
        m, mb = new_design(store, "shop_mysql", "mysql", "8.4", "percona")
        p, pb = new_design(store, "shop_pg", "postgresql", "18", "alloydb")
        store.sql(in_turn(m, mb, f"INSERT INTO cortex.namespaces (design, name, position) VALUES ('{m}', 'shop', 1);"))
        store.sql(in_turn(p, pb, f"INSERT INTO cortex.namespaces (design, name, position) VALUES ('{p}', 'public', 1);"))
        for acct, own, other in (("engine_mysql_service", m, p), ("engine_postgresql_service", p, m)):
            seen = store.value(f"BEGIN; SET ROLE {acct}; SELECT string_agg(name, ' ') FROM cortex.designs; COMMIT;")
            check(seen == ("shop_mysql" if acct == "engine_mysql_service" else "shop_pg"), f"{acct} sees its own engine's design only ({seen})")
            ob = mb if own == m else pb
            rc, _, err = plugin_turn(store, own, ob, f"INSERT INTO cortex.namespaces (design, name, position) VALUES ('{own}', 'mine', 2);", acct, check=False)
            check(rc == 0, f"{acct} writes its own engine's design, in the app's turn" + ("" if rc == 0 else f" ({err.strip()[:120]})"))
            xb = pb if other == p else mb
            rc, _, err = plugin_turn(store, other, xb, f"INSERT INTO cortex.namespaces (design, name, position) VALUES ('{other}', 'theirs', 3);", acct, check=False)
            check(rc != 0, f"{acct} may not write the other engine's design")
            rc, _, _ = store.sql(in_turn(own, ob, "SELECT 1;", role=acct), check=False)
            check(rc != 0, f"{acct} may not open or end a turn: the app does")
            n = store.value(f"BEGIN; SET ROLE {acct}; SELECT count(*) FROM cortex.namespaces WHERE design = '{other}'; COMMIT;")
            check(n == "0", f"{acct} reads none of the other engine's rows ({n})")
        for a in ("cortex_service", "cortex_agent", "cortex_reader"):
            seen = store.value(f"BEGIN; SET ROLE {a}; SELECT count(*) FROM cortex.designs; COMMIT;")
            check(seen == "2", f"{a} sees every design ({seen} of 2)")
        # the fence is worked out once per statement (decision fence-per-statement): the plan reads the fence's set once,
        # as a hashed subplan, an init plan or a semi-join, never a function call for every row
        plan = store.sql("BEGIN; SET ROLE engine_mysql_service; EXPLAIN (VERBOSE, COSTS OFF) SELECT * FROM cortex.objects; COMMIT;")[1]
        once = "designs_of" in plan and any(w in plan for w in ("hashed SubPlan", "InitPlan", "Semi Join"))
        check(once, "the fence is worked out once per statement, not for every row" + ("" if once else f": {' / '.join(l.strip() for l in plan.splitlines())}"))
        print("== each plugin's namespace: written by its own service account alone (no cross-engine writes)")
        body = lambda d, name, role: f"""
            INSERT INTO cortex.objects (design, engine, namespace, kind, name, position)
              SELECT '{d}', g.engine, n.id, 'table', '{name}', 9 FROM cortex.namespaces n JOIN cortex.designs g ON g.id = n.design WHERE n.design = '{d}' AND n.name IN ('shop', 'public');
            INSERT INTO {'engine_mysql' if d == m else 'engine_postgresql'}.tables (id, design, {MYSQL_TABLE if d == m else 'note'})
              SELECT id, '{d}', {MYSQL_TABLE_VALUES if d == m else "'by " + role + "'"} FROM cortex.objects WHERE design = '{d}' AND name = '{name}';"""
        rc, _, err = plugin_turn(store, m, mb, body(m, "orders", "engine_mysql_service"), "engine_mysql_service", check=False)
        check(rc == 0, "engine_mysql_service writes engine_mysql for a MySQL design" + ("" if rc == 0 else f" ({err.strip()[:120]})"))
        for role in ("cortex_service", "cortex_agent"):
            rc, _, _ = store.sql(in_turn(m, mb, body(m, f"by_{role}", role), role=role), check=False)
            check(rc != 0, f"{role} may not write engine_mysql")
        rc, _, _ = plugin_turn(store, m, mb, body(m, "by_pg", "engine_postgresql_service"), "engine_postgresql_service", check=False)
        check(rc != 0, "engine_postgresql_service may not write engine_mysql")
        for role in ("cortex_service", "cortex_agent", "cortex_reader"):
            n = store.value(f"BEGIN; SET ROLE {role}; SELECT count(*) FROM engine_mysql.tables; COMMIT;")
            check(n == "1", f"{role} reads engine_mysql ({n} of 1 rows)")
        rc, _, _ = store.sql("BEGIN; SET ROLE engine_postgresql_service; SELECT count(*) FROM engine_mysql.tables; COMMIT;", check=False)
        check(rc != 0, "engine_postgresql_service may not even read engine_mysql")
        logged = store.value(f"SELECT count(*) FROM cortex.row_changes WHERE design = '{m}' AND tab = 'engine_mysql.tables'")
        check(logged == "1", f"a plugin's row is logged like the cortex's ({logged} of 1)")
        print("== a plugin that is not a plug is refused")
        rc, _, err = store.sql("BEGIN; SET ROLE engine_mysql_owner; CREATE TABLE engine_mysql.stray (x int); ROLLBACK;"
                               "BEGIN; SET ROLE engine_mysql_owner; CREATE TABLE engine_mysql.stray (x int); RESET ROLE; SET ROLE cortex_owner; SELECT cortex.plug_in('mysql'); ROLLBACK;", check=False)
        check(rc != 0 and "not in cortex.plugin_tables" in err, "a table the plugin did not register is refused at plug-in")
        rc, _, _ = store.sql("BEGIN; SET ROLE engine_mysql_owner; ALTER TABLE cortex.objects ADD COLUMN x int; ROLLBACK;", check=False)
        check(rc != 0, "a plugin's owner may not change the cortex")
        rc, _, _ = store.sql("BEGIN; SET ROLE engine_mysql_owner; DROP TABLE engine_postgresql.tables; ROLLBACK;", check=False)
        check(rc != 0, "a plugin's owner may not touch another plugin")
        print("== a feature (a plugin with no engine, as ui is): every design, its own rows, none of the cortex's (task SF-158, step 1)")
        plug(store, "notes", "notes", "Notes",
             [("notes.notes", """CREATE TABLE notes.notes (
                 id      UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),
                 design  UUID NOT NULL REFERENCES cortex.designs (id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
                 body    TEXT NOT NULL,
                 UNIQUE (design, id));""")],
             [("notes seeds", "INSERT INTO cortex.plugin_tables (plugin, name, extends, comment) VALUES ('notes', 'notes', NULL, 'a test note');")], kind="feature")
        seen = store.value("BEGIN; SET ROLE notes_service; SELECT count(*) FROM cortex.designs; COMMIT;")
        check(seen == "2", f"a feature's service account sees every design, of either engine ({seen} of 2)")
        for d, db_ in ((m, mb), (p, pb)):
            rc, _, err = plugin_turn(store, d, db_, f"INSERT INTO notes.notes (design, body) VALUES ('{d}', 'a note');", "notes_service", op_kind="edit", check=False)
            check(rc == 0, f"a feature's service account writes its own namespace's rows for a design of {'MySQL' if d == m else 'PostgreSQL'}"
                  + ("" if rc == 0 else f" ({err.strip()[:120]})"))
        for what, sql in (("a cortex table", f"INSERT INTO cortex.namespaces (design, name, position) VALUES ('{m}', 'by_feature', 8);"),
                          ("an engine's table", f"INSERT INTO engine_mysql.tables (id, design, {MYSQL_TABLE}) SELECT id, '{m}', {MYSQL_TABLE_VALUES} FROM cortex.objects WHERE design = '{m}' LIMIT 1;")):
            rc, _, _ = plugin_turn(store, m, mb, sql, "notes_service", op_kind="edit", check=False)
            check(rc != 0, f"a feature's service account may not write {what}")
        rc, _, err = plugin_turn(store, m, mb, f"DELETE FROM notes.notes WHERE design = '{m}';", "notes_service", op_kind="edit", check=False)
        gone = store.value(f"SELECT id FROM cortex.turns WHERE design = '{m}' AND state = 'committed' ORDER BY seq DESC LIMIT 1")
        store.sql(in_turn(m, mb, f"SELECT cortex.undo('{gone}');", kind="undo", parent=gone))
        back = store.value(f"BEGIN; SET ROLE notes_service; SELECT count(*) FROM notes.notes WHERE design = '{m}'; COMMIT;")
        check(rc == 0 and back == "1", f"cortex.undo writes a feature's rows back ({back} of 1)")
        took = [w for w, sql in [("make a table", "CREATE TABLE cortex.x (id int);"), ("plug a plugin in", "SELECT cortex.plug_in('mysql');"),
                                 ("change the model", f"UPDATE cortex.namespaces SET name = 'x' WHERE design = '{m}';")]
                if store.sql(f"BEGIN; SET ROLE notes_service; {sql} ROLLBACK;", check=False)[0] == 0]
        check(not took, "a feature's service account may change nothing of the cortex" + ("" if not took else f" (it may: {', '.join(took)})"))
        feature_reads = [w for w, sql in [("read a connection", "SELECT count(*) FROM workspace.connections;"),
                                          ("read an engine's connection", "SELECT count(*) FROM engine_mysql.connections;"),
                                          ("write a connection", "INSERT INTO workspace.connections (name, engine) VALUES ('by a feature', 'mysql');")]
                         + [(f"read {t}", f"SELECT count(*) FROM {t};") for t in not_engines + ("sonar.captures",)]
                         if store.sql(f"BEGIN; SET ROLE notes_service; {sql} ROLLBACK;", check=False)[0] == 0]
        check(not plugin_reads and not feature_reads, "no plugin's account reads tests, links, live changes or Sonar's rows but its engine's captures, "
              "and no feature's account reads or writes connections or captures",
              f"engines' accounts read: {plugin_reads}; the feature's account may: {feature_reads}")
        print("== what no account may do")
        tries = [("make a table", "CREATE TABLE cortex.x (id int);"), ("drop a table", "DROP TABLE cortex.namespaces;"),
                 ("change a table", "ALTER TABLE cortex.objects ADD COLUMN x int;"), ("turn the fence off", "ALTER TABLE cortex.objects DISABLE ROW LEVEL SECURITY;"),
                 ("drop the history trigger", "DROP TRIGGER log_row ON cortex.objects;"), ("plug a plugin in", "SELECT cortex.plug_in('mysql');"),
                 ("declare an engine", "INSERT INTO cortex.engines (id, plugin, name) VALUES ('x', 'mysql', 'X');"),
                 ("read the passwords", "SELECT rolpassword FROM pg_authid;"), ("read a server file", "SELECT pg_read_file('postgresql.conf');"),
                 ("write a server file", "COPY (SELECT 1) TO '/tmp/sf_probe';"), ("make a role", "CREATE ROLE stray_role;"),
                 ("make itself more", "ALTER ROLE CURRENT_USER CREATEDB;")]
        for a in ACCOUNTS:
            took = [w for w, sql in tries if store.sql(f"BEGIN; SET ROLE {a}; {sql} ROLLBACK;", check=False)[0] == 0]
            check(not took, f"{a} may do none of {len(tries)} things beyond its rows" + ("" if not took else f" (it may: {', '.join(took)})"))
    finally:
        store.__exit__(None, None, None)
    print(f"{'pass' if not bad else 'FAIL'}  cortex privileges: {len(bad)} findings")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
