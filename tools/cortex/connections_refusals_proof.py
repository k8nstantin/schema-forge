#!/usr/bin/env python3
"""What the store and engine_mysql refuse and keep of connections and designs (task SF-88, step 1), on a store
installed as the installer installs it (the whole source, tools/sf/source_loader.py). A capture's refusals are Sonar's
store's, proved by tools/cortex/sonar_store_proof.py:

  a connection       where its secret is kept, never the secret; removed with its engine's row
  the bell           a design's deletion rings with its id, only when the deletion commits
  the undo           an import's turn is undone without reading the catalog for its inserts
  a name             a foreign key, a dependency, a role grant, a proxy grant and a compressed column keep a target the
                     design does not hold by its name

  python3 tools/cortex/connections_refusals_proof.py
"""
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
from sf.cortex_test_fixture import as_role, in_turn, new_design, turn_id  # noqa: E402
from sf.source_loader import install_all  # noqa: E402
from sf.store_container import Store  # noqa: E402


def main():
    bad = []

    def check(ok, what, out=""):
        print(f"  {'pass' if ok else 'FAIL'}  {what}")
        if not ok:
            print(f"        {out.strip()[:600]}")
            bad.append(what)

    with Store("sf-connections-refusals") as store:
        install_all(store)

        def run(role, body):
            return store.sql(as_role(role, body), check=False)

        def connection(name, kept="'keychain', NULL"):
            """A MySQL connection, written whole by engine_mysql_service, in one transaction of two statements (the
            fence of its own row reads the cortex's, which a statement sees only once an earlier one has written it)."""
            return run("engine_mysql_service", f"""
                WITH c AS (INSERT INTO workspace.connections (name, engine) VALUES ('{name}', 'mysql') RETURNING id)
                SELECT set_config('sf.connection', id::text, true) FROM c \\gset
                INSERT INTO engine_mysql.connections (id, host, port, user_name, password_kept, password_env, tls)
                  VALUES (current_setting('sf.connection')::uuid, 'db.example', 3306, 'root', {kept}, 'verified') RETURNING id;""")

        print("== a connection")
        rc, out, err = connection("laptop")
        conn = out.split()[0] if rc == 0 else None
        check(rc == 0, "engine_mysql_service writes a connection whole: the cortex's row and its own", err)
        columns = store.value("SELECT string_agg(column_name, ' ' ORDER BY ordinal_position) FROM information_schema.columns "
                              "WHERE table_schema IN ('workspace', 'engine_mysql') AND table_name = 'connections'").split()
        secret = [c for c in columns if re.search(r"password|secret|token|key", c) and c not in ("password_kept", "password_env")]
        rc2, _, err2 = connection("in env, no name", "'env', NULL")
        rc3, _, err3 = connection("named, in keychain", "'keychain', 'SHOP_PASSWORD'")
        rc4, _, err4 = connection("in env", "'env', 'SHOP_PASSWORD'")
        check(not secret and rc2 != 0 and rc3 != 0 and rc4 == 0,
              "a connection row holds where its secret is kept and never the secret",
              f"secret-like columns {secret}; env without its name {rc2}; keychain with a name {rc3}; env with its name {rc4}: {err4}")

        rc, _, err = run("engine_mysql_service", f"DELETE FROM workspace.connections WHERE id = '{conn}';")
        gone = store.value(f"SELECT count(*) FROM workspace.connections WHERE id = '{conn}'")
        check(rc == 0 and gone == "0" and store.value(f"SELECT count(*) FROM engine_mysql.connections WHERE id = '{conn}'") == "0",
              "engine_mysql_service removes its connection, and its engine's row goes with it", err)

        print("== the bell")
        gone, _ = new_design(store, "to delete", "mysql", "8.0", "mysql")
        kept_design, _ = new_design(store, "kept", "mysql", "8.0", "mysql")
        rc, out, err = store.sql(f"""LISTEN schema_forge_designs;
            BEGIN; SET ROLE cortex_service; DELETE FROM cortex.designs WHERE id = '{kept_design}'; ROLLBACK;
            SELECT 'rolled back';
            BEGIN; SET ROLE cortex_service; DELETE FROM cortex.designs WHERE id = '{gone}'; COMMIT;
            SELECT 'committed';""", check=False)
        rings = re.findall(r'notification "schema_forge_designs" with payload "([0-9a-f-]+)"', out + err)
        check(rc == 0 and rings == [gone], "a design's deletion rings the bell with its id", f"rings {rings}; {out}{err}")

        print("== the undo")
        # two imports, of 40 and of 80 rows; in one session, the first undo opens the tables (the catalog read once for
        # each), and the second's reads of pg_attribute are counted inside its own transaction: one read for each row
        # inserted would be 80 at least
        imports = []
        for name, n in (("warm", 40), ("counted", 80)):
            u, ub = new_design(store, name, "mysql", "8.0", "mysql")
            out = store.sql(in_turn(u, ub, f"""INSERT INTO cortex.namespaces (design, name, position) VALUES ('{u}', 'shop', 1);
                INSERT INTO cortex.objects (design, engine, namespace, kind, name, position)
                  SELECT '{u}', 'mysql', ns.id, 'table', 't' || i, i FROM cortex.namespaces ns, generate_series(1, {n - 1}) i WHERE ns.design = '{u}';""",
                                    kind="import", op_kind="import", role="postgres"))[1]
            imports.append((u, ub, turn_id(out), n))

        def undo_counted(u, ub, imported, label):
            return f"""BEGIN; SET ROLE cortex_service;
                WITH t AS (INSERT INTO cortex.turns (design, branch, parent, kind, author) VALUES ('{u}', '{ub}', '{imported}', 'undo', 'tool') RETURNING id)
                SELECT set_config('sf.turn', id::text, true) FROM t \\gset
                WITH o AS (INSERT INTO cortex.operations (design, turn, position, kind, summary) VALUES ('{u}', current_setting('sf.turn')::uuid, 1, 'undo', 'undo') RETURNING id)
                SELECT set_config('schema_forge.operation', id::text, true) FROM o \\gset
                RESET ROLE;
                SELECT '{label} before ' || coalesce(seq_scan, 0) + coalesce(idx_scan, 0) FROM pg_stat_xact_sys_tables WHERE relname = 'pg_attribute';
                SET ROLE cortex_service;
                SELECT '{label} undone ' || cortex.undo('{imported}');
                RESET ROLE;
                SELECT '{label} after ' || coalesce(seq_scan, 0) + coalesce(idx_scan, 0) FROM pg_stat_xact_sys_tables WHERE relname = 'pg_attribute';
                SET ROLE cortex_service;
                UPDATE cortex.turns SET state = 'committed', ended_at = now() WHERE id = current_setting('sf.turn')::uuid;
                COMMIT;"""
        rc, out, err = store.sql(undo_counted(*imports[0][:3], "warm") + undo_counted(*imports[1][:3], "counted"), check=False)
        nums = dict(((k, w), int(v)) for k, w, v in re.findall(r"^(warm|counted) (before|undone|after) (\d+)$", out, re.M))
        reads = nums.get(("counted", "after"), 10 ** 6) - nums.get(("counted", "before"), 0)
        n = imports[1][3]
        check(rc == 0 and nums.get(("counted", "undone")) == n and reads < n, "an import's turn is undone without reading the catalog for its inserts",
              f"{nums.get(('counted', 'undone'))} row changes undone, pg_attribute read {reads} times; {err}")

        print("== a reference kept by its name")
        p, pb = new_design(store, "partial", "mysql", "8.0", "percona")
        store.sql(in_turn(p, pb, f"""INSERT INTO cortex.namespaces (design, name, position) VALUES ('{p}', 'shop', 1), ('{p}', 'server', 2);
            INSERT INTO cortex.objects (design, engine, namespace, kind, name, position)
              SELECT '{p}'::uuid, 'mysql', id, 'table', 'orders', 1 FROM cortex.namespaces WHERE design = '{p}' AND name = 'shop'
              UNION ALL SELECT '{p}', 'mysql', id, 'view', 'recent', 2 FROM cortex.namespaces WHERE design = '{p}' AND name = 'shop'
              UNION ALL SELECT '{p}', 'mysql', id, 'account', 'app@%', 1 FROM cortex.namespaces WHERE design = '{p}' AND name = 'server';
            INSERT INTO cortex.columns (design, object, position, name, type, nullable)
              SELECT '{p}', id, 1, 'customer_id', 'int', false FROM cortex.objects WHERE design = '{p}' AND name = 'orders';
            INSERT INTO engine_mysql.accounts (id, design, user_name, host) SELECT id, '{p}', 'app', '%' FROM cortex.objects WHERE design = '{p}' AND name = 'app@%';""",
                            role="postgres"))

        def fk(constraint_cols, column_cols, expect_ok):
            r = store.sql(in_turn(p, pb, f"""
                WITH k AS (INSERT INTO cortex.constraints (design, object, position, name, kind, {constraint_cols[0]})
                           SELECT '{p}', id, (SELECT count(*) + 1 FROM cortex.constraints WHERE design = '{p}'), 'fk_' || (SELECT count(*) + 1 FROM cortex.constraints WHERE design = '{p}'), 'foreign', {constraint_cols[1]}
                             FROM cortex.objects WHERE design = '{p}' AND name = 'orders' RETURNING id)
                INSERT INTO cortex.constraint_columns (design, "constraint", position, "column"{column_cols[0]})
                  SELECT '{p}', k.id, 1, c.id{column_cols[1]} FROM k, cortex.columns c WHERE c.design = '{p}' AND c.name = 'customer_id';""", role="postgres"), check=False)
            return r
        by_name = fk(("to_namespace, to_name", "'shop', 'customers'"), (", to_column_name", ", 'id'"), True)
        table_and_name = fk(("to_object, to_name", "id, 'customers'"), ("", ""), False)
        neither = fk(("on_delete", "'cascade'"), ("", ""), False)
        namespace_alone = fk(("to_namespace, to_object", "'shop', id"), ("", ""), False)
        check(by_name[0] == 0 and table_and_name[0] != 0 and neither[0] != 0 and namespace_alone[0] != 0,
              "a foreign key by name is stored and one with both a table and a name or neither is refused",
              by_name[2] + table_and_name[2] + neither[2] + namespace_alone[2])
        by_id_column = fk(("to_namespace, to_name", "'shop', 'customers'"), (", to_column", ", c.id"), False)
        no_column = fk(("to_namespace, to_name", "'shop', 'customers'"), ("", ""), False)
        both_columns = fk(("to_namespace, to_name", "'shop', 'customers'"), (", to_column, to_column_name", ", c.id, 'id'"), False)
        check(by_id_column[0] != 0 and "must name its target" in by_id_column[2] and no_column[0] != 0 and "must name its target" in no_column[2]
              and both_columns[0] != 0, "a foreign key's column naming its target otherwise than its constraint is refused at commit",
              by_id_column[2] + no_column[2] + both_columns[2])

        def dependency(cols, vals):
            return store.sql(in_turn(p, pb, f"""INSERT INTO cortex.dependencies (design, object, "as"{cols})
                SELECT '{p}', id, 'reads'{vals} FROM cortex.objects WHERE design = '{p}' AND name = 'recent';""", role="postgres"), check=False)
        once = dependency(", uses_namespace, uses_name, uses_kind", ", 'shop', 'customers', 'mysql/table'")
        twice = dependency(", uses_namespace, uses_name, uses_kind", ", 'shop', 'customers', 'mysql/table'")
        no_kind = dependency(", uses_namespace, uses_name", ", 'shop', 'returns'")
        neither = dependency("", "")
        check(once[0] == 0 and twice[0] != 0 and "dependencies_object_uses_name_as" in twice[2] and no_kind[0] != 0 and neither[0] != 0,
              "a dependency by name is stored once and the same one twice is refused", once[2] + twice[2] + no_kind[2] + neither[2])

        role_grant = store.sql(in_turn(p, pb, f"""INSERT INTO engine_mysql.role_grants (design, grantee, role_user, role_host)
            SELECT '{p}', id, 'reporting', '%' FROM cortex.objects WHERE design = '{p}' AND name = 'app@%';""", role="postgres"), check=False)
        role_both = store.sql(in_turn(p, pb, f"""INSERT INTO engine_mysql.role_grants (design, grantee, role, role_user, role_host)
            SELECT '{p}', id, id, 'auditor', '%' FROM cortex.objects WHERE design = '{p}' AND name = 'app@%';""", role="postgres"), check=False)
        proxy = store.sql(in_turn(p, pb, f"""INSERT INTO engine_mysql.privileges (design, grantee, privilege, level, proxied_user, proxied_host)
            SELECT '{p}', id, 'PROXY', 'proxy', 'admin', 'localhost' FROM cortex.objects WHERE design = '{p}' AND name = 'app@%';""", role="postgres"), check=False)
        proxy_none = store.sql(in_turn(p, pb, f"""INSERT INTO engine_mysql.privileges (design, grantee, privilege, level)
            SELECT '{p}', id, 'PROXY', 'proxy' FROM cortex.objects WHERE design = '{p}' AND name = 'app@%';""", role="postgres"), check=False)
        compressed = store.sql(in_turn(p, pb, f"""INSERT INTO engine_mysql.columns (id, design, column_format, compression_dictionary_name)
            SELECT id, '{p}', 'COMPRESSED', 'words' FROM cortex.columns WHERE design = '{p}' AND name = 'customer_id';""", role="postgres"), check=False)
        kept = store.value(f"SELECT (SELECT role_user || '@' || role_host FROM engine_mysql.role_grants WHERE design = '{p}') || ' ' "
                           f"|| (SELECT proxied_user || '@' || proxied_host FROM engine_mysql.privileges WHERE design = '{p}') || ' ' "
                           f"|| (SELECT compression_dictionary_name FROM engine_mysql.columns WHERE design = '{p}')")
        check(role_grant[0] == 0 and role_both[0] != 0 and proxy[0] == 0 and proxy_none[0] != 0 and compressed[0] == 0 and kept == "reporting@% admin@localhost words",
              "a role grant a proxy grant and a compressed column keep their target by name",
              f"{role_grant[2]}{role_both[2]}{proxy[2]}{proxy_none[2]}{compressed[2]} kept: {kept}")

        print("== the plugin contract")
        # a connection table without the cascade, declared a plug as the source declares every plugin table: the
        # cortex's check refuses it
        stray = run("postgres", """SET ROLE engine_mysql_owner;
            CREATE TABLE engine_mysql.stray_connections (id UUID NOT NULL PRIMARY KEY REFERENCES workspace.connections (id));
            RESET ROLE; SET ROLE cortex_owner;
            INSERT INTO cortex.plugin_tables (plugin, name, extends, comment) VALUES ('mysql', 'stray_connections', 'workspace_connections', 'no cascade');
            SELECT cortex.check_plugin('mysql');""")
        # a table of the plugin's namespace no row of cortex.plugin_tables declares
        undeclared = run("postgres", """SET ROLE engine_mysql_owner;
            CREATE TABLE engine_mysql.undeclared (id UUID NOT NULL PRIMARY KEY);
            RESET ROLE; SET ROLE cortex_owner;
            SELECT cortex.check_plugin('mysql');""")
        check(stray[0] != 0 and "ON DELETE CASCADE" in stray[2] and undeclared[0] != 0 and "not in cortex.plugin_tables" in undeclared[2],
              "a plugin table extending connections is refused unless keyed by id with a foreign key to it on delete cascade, and a table no row declares is refused",
              stray[2] + undeclared[2])
    print(f"{'pass' if not bad else 'FAIL'}  connections and designs refusals: {len(bad)} findings")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
