#!/usr/bin/env python3
"""Proves tools/local/schema_forge_install.py the way the DBA runs it, on a PostgreSQL 18 server in a container signed into with a
password, holding an earlier install (the old schema_forge and its sf_ roles), as the DBA's server does:

  1. without --fresh it stops and changes nothing: no role made, the old database still there
  2. run by a user who is not a superuser, it stops and changes nothing
  3. with --fresh it drops the old install, installs the cortex and every engine, and locks in: 0 findings
  4. with --fresh again, the same: 0 findings
  and the accounts file is mode 600, with a password for every service account; and tools/local/installed_schema_qa.py, run on the
  installed database, passes every probe
  5. the upgrade (decision upgrade-by-migration, rule container-before-prod): --upgrade on a server with no schema_forge stops;
     each earlier store is installed by its release's own commit (git worktree), never from today's files, and holds a design:
       A  installed before PR #179, upgraded to this release
       B  the owner's path: installed before PR #179, upgraded by main after PR #181 (its lock fails on cortex.undo, reproduced),
          then by this release, then refreshed with --fresh; tools/local/store_drift_check.py finds the store equal to the
          repository after each, and finds a store changed by hand
       C  installed by main after PR #181, upgraded
       D  installed by main after PR #185 (cortex version 3), a turn left open, upgraded: the turn lease
       E  installed by main after PR #186 (cortex version 4), upgraded: insight plugged in, derived, never logged
     each upgraded store: the cortex at the newest version with every migration's checksum, ui plugged in, the safe undo, the
     design's model unchanged to the byte, locked in (its dump the fresh install's); then ui_service pins a table of the
     design; a second --upgrade changes nothing; an applied migration whose file changed is refused, and nothing changes

  python3 tools/local/test_install.py
"""
import os
import re
import secrets
import socket
import subprocess
import sys
import tempfile
import time
import tomllib

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
from sf.store_container import IMAGE, docker  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
# the earlier releases an upgrade is proven from, each installed by its own commit (rule container-before-prod)
EARLIER = {"before-179": ("3809769", "main before PR #179 (the safe undo), as the owner's desktop store was installed"),
           "after-181": ("1752632", "main after PR #181 (the cortex at version 2, ui plugged in)"),
           "after-185": ("51aee0d", "main after PR #185 (the cortex at version 3)"),
           "after-186": ("3e9025c", "main after PR #186 (the cortex at version 4, the turn lease), as the owner's desktop store is installed")}


def free_port():
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        return str(s.getsockname()[1])


def main():
    name, port, password = f"sf-install-{os.getpid()}", free_port(), secrets.token_urlsafe(24)
    r = docker("run", "-d", "--name", name, "-p", f"127.0.0.1:{port}:5432", "-e", f"POSTGRES_PASSWORD={password}", IMAGE)
    if r.returncode:
        raise SystemExit(f"docker run: {r.stderr.strip()}")
    bad, trees = [], []

    def check(ok, what, out=""):
        print(f"  {'pass' if ok else 'FAIL'}  {what}")
        if not ok:
            print(out[-2000:])
            bad.append(what)

    def psql(sql):
        return docker("exec", "-i", name, "psql", "-U", "postgres", "-At", "-v", "ON_ERROR_STOP=1", stdin=sql)

    try:
        for _ in range(240):
            logs = docker("logs", name)
            if "PostgreSQL init process complete" in logs.stdout + logs.stderr and docker("exec", name, "pg_isready", "-U", "postgres").returncode == 0:
                break
            time.sleep(0.25)
        time.sleep(1)
        with tempfile.TemporaryDirectory() as tmp:
            accounts = os.path.join(tmp, "accounts.env")

            def install(*extra, user="postgres", pw=password, answer=""):
                # the confirmation is typed at the prompt, as the DBA types it; never given by SF_CONFIRM here
                env = {k: v for k, v in os.environ.items() if k != "SF_CONFIRM"}
                return subprocess.run([sys.executable, os.path.join(HERE, "schema_forge_install.py"), "--port", port, "--user", user, "--accounts-file", accounts, *extra],
                                      input=answer, capture_output=True, text=True, env=dict(env, SF_ROOT_PASSWORD=pw))
            out = install("--upgrade")
            check(out.returncode != 0 and "not installed" in out.stdout + out.stderr, "--upgrade on a server with no schema_forge: stops", out.stdout + out.stderr)
            # an earlier install, as the DBA's server holds one: the old database owned by the old roles
            psql("CREATE ROLE sf_owner NOLOGIN; CREATE ROLE sf_service LOGIN; CREATE ROLE sf_reader LOGIN; CREATE DATABASE schema_forge OWNER sf_owner;")
            psql("\\c schema_forge\nCREATE SCHEMA cortex AUTHORIZATION sf_owner; CREATE TABLE cortex.old (id bigint); GRANT SELECT ON cortex.old TO sf_reader;")
            psql("CREATE ROLE not_super LOGIN PASSWORD 'not-super-1';")
            out = install()
            made = psql("SELECT count(*) FROM pg_roles WHERE rolname LIKE 'cortex%' OR rolname LIKE 'engine%';").stdout.strip()
            old = psql("SELECT count(*) FROM pg_database WHERE datname = 'schema_forge';").stdout.strip()
            said = out.stdout + out.stderr
            check(out.returncode != 0 and "--upgrade" in said and "--fresh" in said and made == "0" and old == "1",
                  "over an earlier install, without --fresh or --upgrade: stops naming both, changes nothing", said)
            out = install(user="not_super", pw="not-super-1")
            check(out.returncode != 0 and "not a superuser" in out.stdout + out.stderr, "run by a user who is not a superuser: stops, changes nothing",
                  out.stdout + out.stderr)
            out = install("--fresh", answer="no\n")
            old = psql("SELECT count(*) FROM pg_database WHERE datname = 'schema_forge';").stdout.strip()
            check(out.returncode != 0 and "nothing dropped" in out.stdout + out.stderr and old == "1",
                  "with --fresh, answering no at the prompt: drops nothing", out.stdout + out.stderr)
            for run, answer in (("with --fresh over the earlier install, typing drop at the prompt", "drop\n"), ("with --fresh again, typing DROP", "DROP\n")):
                out = install("--fresh", answer=answer)
                last = (out.stdout.strip().splitlines() or ["(nothing)"])[-1]
                check(out.returncode == 0 and last.startswith("pass") and "pass  locked in" in out.stdout, f"{run}: {last}", out.stdout + out.stderr)
            for line in out.stdout.splitlines():
                if "signs in" in line or "locked in" in line or "plugged in" in line:
                    print(f"    {line.strip()}")
            mode = oct(os.stat(accounts).st_mode & 0o777)
            names = re.findall(r"^([A-Z_]+)_PASSWORD=", open(accounts).read(), re.M)
            check(mode == "0o600" and set(names) >= {"CORTEX_SERVICE", "CORTEX_AGENT", "CORTEX_READER", "ENGINE_MYSQL_SERVICE", "UI_SERVICE", "INSIGHT_SERVICE"},
                  f"the accounts file is mode {mode}, with {len(names)} service accounts' passwords")
            old_roles = psql("SELECT count(*) FROM pg_roles WHERE rolname LIKE 'sf\\_%';").stdout.strip()
            check(old_roles == "0", f"the earlier install's sf_ roles are gone ({old_roles} left)")
            # the QA the DBA runs on an install, run on this one: every role, grant and behavior, and the lock after it
            out = subprocess.run([sys.executable, os.path.join(HERE, "installed_schema_qa.py"), "--port", port, "--accounts-file", accounts], capture_output=True, text=True)
            last = (out.stdout.strip().splitlines() or ["(nothing)"])[-1]
            passed = len(re.findall(r"^  pass ", out.stdout, re.M))
            check(out.returncode == 0 and last.startswith("pass"), f"tools/local/installed_schema_qa.py on the installed database: {passed} probes passed; {last}", out.stdout[-3000:] + out.stderr[-1000:])

            # 5. the upgrade (rule container-before-prod): each earlier store is installed by its release's own commit,
            # never built from today's files, which would hold today's edits and so could not fail
            def sf(sql):
                return psql("\\c schema_forge\n" + sql)

            def clean():
                psql("DROP DATABASE IF EXISTS schema_forge WITH (FORCE);")
                psql("DO $$ DECLARE r text; BEGIN FOR r IN SELECT rolname FROM pg_roles WHERE rolname ~ '^(cortex|engine_[a-z0-9_]+|ui|insight)_(owner|service|agent|reader)$' "
                     "LOOP EXECUTE format('DROP OWNED BY %I CASCADE', r); EXECUTE format('DROP ROLE %I', r); END LOOP; END $$;")

            def release(key, *extra, answer=""):
                commit, _ = EARLIER[key]
                tree = os.path.join(tmp, f"release-{commit}")
                if not os.path.exists(tree):
                    r = subprocess.run(["git", "worktree", "add", "--detach", tree, commit], cwd=ROOT, capture_output=True, text=True)
                    if r.returncode:
                        raise SystemExit(f"git worktree add {commit}: {r.stderr.strip()}")
                    trees.append(tree)
                env = {k: v for k, v in os.environ.items() if k != "SF_CONFIRM"}
                return subprocess.run([sys.executable, os.path.join(tree, "tools", "local", "schema_forge_install.py"), "--port", port, "--user", "postgres",
                                       "--accounts-file", accounts, *extra], input=answer, capture_output=True, text=True, env=dict(env, SF_ROOT_PASSWORD=password))

            def earlier_store(key):
                clean()
                out = release(key, "--fresh", answer="drop\n")
                check(out.returncode == 0, f"{key}: a store installed by {EARLIER[key][1]}", out.stdout + out.stderr)
                keep_design()
                return sf(model).stdout.split()[-1]

            def upgraded(key, before):
                out = install("--upgrade")
                last = (out.stdout.strip().splitlines() or ["(nothing)"])[-1]
                check(out.returncode == 0 and last.startswith("pass") and "pass  locked in" in out.stdout,
                      f"{key}: --upgrade: {last}, locked in (its dump the fresh install's, whole)", out.stdout + out.stderr)
                newest = tomllib.load(open(os.path.join(ROOT, "schema", "cortex", "owner.toml"), "rb"))["version"]
                state = sf("SELECT (SELECT version FROM cortex.plugins WHERE id = 'cortex') || ' ' || (SELECT count(*) FROM cortex.schema_migrations WHERE plugin = 'cortex' AND version > 1 AND checksum IS NOT NULL) "
                           "|| ' ' || (SELECT count(*) FROM cortex.plugins WHERE id = 'ui');").stdout.split()[-3:]
                check(state == [str(newest), str(newest - 1), "1"], f"{key}: the cortex at version {newest}, each migration with its checksum, ui plugged in ({' '.join(state)})")
                safe = sf("SELECT position('has changed since' IN prosrc) > 0 FROM pg_proc WHERE oid = 'cortex.undo(uuid)'::regprocedure;").stdout.split()[-1]
                check(safe == "t", f"{key}: cortex.undo is the safe one (migration 3: refuses a turn a later turn changed)")
                check(sf(model).stdout.split()[-1] == before, f"{key}: the design's model unchanged to the byte by the upgrade")

            def drift(what, expect_same, names=()):
                log = os.path.join(tmp, f"drift-{len(bad)}-{secrets.token_hex(4)}.log")
                out = subprocess.run([sys.executable, os.path.join(HERE, "store_drift_check.py"), "--host", "127.0.0.1", "--port", port, "--user", "postgres", "--log", log],
                                     capture_output=True, text=True, env=dict(os.environ, PGPASSWORD=password))
                last = (out.stdout.strip().splitlines() or ["(nothing)"])[-1]
                check((out.returncode == 0) == expect_same and last.startswith("pass" if expect_same else "FAIL"), f"{what}: tools/local/store_drift_check.py says {last}",
                      out.stdout + out.stderr)
                text = open(log, encoding="utf-8").read() if os.path.exists(log) else ""
                logged = len(re.findall(r"^(same   |DIFFERS|MISSING|EXTRA  )  [a-z-]+ ", text, re.M))
                kept = len([l for l in open(os.path.join(ROOT, "schema", "dump", "schema_forge_inventory.tsv"), encoding="utf-8") if l.strip() and not l.startswith("#")])
                check(logged >= kept, f"{what}: its log names every object, one by one ({logged} logged, {kept} in the repository)", text[-2000:])
                for kind_name in names:
                    check(re.search(rf"^DIFFERS  {re.escape(kind_name)}$", text, re.M) is not None, f"{what}: the log names {kind_name} as differing", out.stdout)

            def keep_design():
                sf("""BEGIN; SET ROLE cortex_service;
                INSERT INTO cortex.designs (name, engine, engine_version, flavor) VALUES ('kept', 'mysql', '8.0', 'mysql');
                INSERT INTO cortex.branches (design, name) SELECT id, 'main' FROM cortex.designs WHERE name = 'kept';
                WITH t AS (INSERT INTO cortex.turns (design, branch, kind, author) SELECT d.id, b.id, 'import', 'test' FROM cortex.designs d JOIN cortex.branches b ON b.design = d.id WHERE d.name = 'kept' RETURNING id, design)
                SELECT set_config('sf.turn', id::text, true), set_config('sf.design', design::text, true) FROM t;
                WITH o AS (INSERT INTO cortex.operations (design, turn, position, kind, summary) VALUES (current_setting('sf.design')::uuid, current_setting('sf.turn')::uuid, 1, 'import', 'kept') RETURNING id)
                SELECT set_config('schema_forge.operation', id::text, true) FROM o;
                INSERT INTO cortex.namespaces (design, name, position) VALUES (current_setting('sf.design')::uuid, 'shop', 1);
                INSERT INTO cortex.objects (design, engine, namespace, kind, name, position) SELECT current_setting('sf.design')::uuid, 'mysql', id, 'table', 'orders', 1 FROM cortex.namespaces WHERE name = 'shop';
                UPDATE cortex.turns SET state = 'committed', ended_at = now() WHERE id = current_setting('sf.turn')::uuid;
                COMMIT;""")
            model = ("SELECT md5(string_agg(t, '' ORDER BY t)) FROM (SELECT to_jsonb(n)::text t FROM cortex.namespaces n UNION ALL SELECT to_jsonb(o)::text FROM cortex.objects o "
                     "UNION ALL SELECT to_jsonb(r)::text FROM cortex.row_changes r UNION ALL SELECT (to_jsonb(x) - 'lease_until')::text FROM cortex.turns x) s;")
            # every value the design held before is compared; a column a migration adds (the turns' lease_until,
            # migration 4) is not a value the design held

            # A: a store from before PR #179 (the safe undo), upgraded straight to this release
            before = earlier_store("before-179")
            upgraded("before-179", before)

            # B: the owner's desktop store, step by step: installed before PR #179, upgraded by main after PR #181 (which
            # leaves the old undo and fails its lock, as the owner's run did), then upgraded by this release
            before = earlier_store("before-179")
            out = release("after-181", "--upgrade")
            said = out.stdout + out.stderr
            check(out.returncode != 0 and "differs from the locked dump" in said and "current_row" in said,
                  "owner's path: main after PR #181 upgrades a store from before PR #179 and fails its lock on cortex.undo, as the owner's run did (reproduced)", said)
            upgraded("owner's path", before)
            drift("owner's path, upgraded", True)
            # the refresh the owner runs next, rehearsed on that store: --fresh, then the store compared with the repository
            out = install("--fresh", answer="drop\n")
            last = (out.stdout.strip().splitlines() or ["(nothing)"])[-1]
            check(out.returncode == 0 and last.startswith("pass") and "pass  locked in" in out.stdout, f"owner's refresh: --fresh on that store: {last}", out.stdout + out.stderr)
            drift("owner's refresh, after --fresh", True)
            sf("COMMENT ON FUNCTION cortex.undo(uuid) IS 'changed by hand'; GRANT INSERT ON ui.pinned_notes TO cortex_reader; "
               "UPDATE cortex.engine_versions SET name = name || ' (by hand)' WHERE id = 'mysql/8.0';")
            drift("a store changed by hand (a function's comment, a grant, a row the repository writes)", False,
                  names=("function cortex.undo(turn uuid)", "table ui.pinned_notes", "row cortex.engine_versions.mysql/8.0"))

            # C: a store installed by main after PR #181 (the cortex at version 2, ui plugged in), upgraded
            before = earlier_store("after-181")
            upgraded("after-181", before)
            pinned = sf("""BEGIN; SET ROLE cortex_service;
                WITH t AS (INSERT INTO cortex.turns (design, branch, kind, author) SELECT d.id, b.id, 'edit', 'test' FROM cortex.designs d JOIN cortex.branches b ON b.design = d.id WHERE d.name = 'kept' RETURNING id, design)
                SELECT set_config('sf.turn', id::text, true), set_config('sf.design', design::text, true) FROM t;
                SET ROLE ui_service;
                WITH o AS (INSERT INTO cortex.operations (design, turn, position, kind, summary) VALUES (current_setting('sf.design')::uuid, current_setting('sf.turn')::uuid, 1, 'edit', 'a pin') RETURNING id)
                SELECT set_config('schema_forge.operation', id::text, true) FROM o;
                INSERT INTO ui.layout_pins (design, object, drawing, family, x, y) SELECT design, id, 'family', 'shop', 10, 20 FROM cortex.objects WHERE name = 'orders';
                SET ROLE cortex_service;
                UPDATE cortex.turns SET state = 'committed', ended_at = now() WHERE id = current_setting('sf.turn')::uuid;
                COMMIT;
                SELECT count(*) FROM ui.layout_pins;""")
            check(pinned.returncode == 0 and pinned.stdout.split()[-1] == "1", "after the upgrade, ui_service reads the design and pins a table of it", pinned.stdout + pinned.stderr)
            out = install("--upgrade")
            check(out.returncode == 0 and "nothing to do" in out.stdout and "migrated" not in out.stdout and "plugged in ui" not in out.stdout,
                  "a second --upgrade changes nothing", out.stdout + out.stderr)
            sf("UPDATE cortex.schema_migrations SET checksum = repeat('0', 64) WHERE plugin = 'cortex' AND version = 2;")
            out = install("--upgrade")
            check(out.returncode != 0 and "changed since applied" in out.stdout + out.stderr, "an applied migration whose file changed is refused, before anything runs",
                  out.stdout + out.stderr)

            # D: a store installed by main after PR #185 (the cortex at version 3, as the owner's desktop store is), holding
            # a design and a turn left open, upgraded: the turn lease (migration 4)
            earlier_store("after-185")
            sf("""BEGIN; SET ROLE cortex_service;
                INSERT INTO cortex.turns (design, branch, kind, author) SELECT d.id, b.id, 'edit', 'left open' FROM cortex.designs d JOIN cortex.branches b ON b.design = d.id WHERE d.name = 'kept';
                COMMIT;""")
            upgraded("after-185", sf(model).stdout.split()[-1])
            leased = sf("SELECT count(*) FILTER (WHERE lease_until IS NOT NULL) || ' ' || count(*) FROM cortex.turns WHERE state = 'open';").stdout.split()[-2:]
            check(leased == ["1", "1"], f"after-185: the turn left open has a lease from the upgrade, so it is not stale at once ({' '.join(leased)})")
            refused = sf("""BEGIN; SET ROLE cortex_service;
                INSERT INTO cortex.operations (design, turn, position, kind, summary)
                  SELECT design, id, 9, 'edit', 'late' FROM cortex.turns WHERE state = 'committed' LIMIT 1;
                COMMIT;""")
            check(refused.returncode != 0 and "is not open" in refused.stderr, "after-185: the upgraded store refuses an operation on a turn that is not open",
                  refused.stdout + refused.stderr)

            # E: a store installed by main after PR #186 (the cortex at version 4, as the owner's desktop store is),
            # holding a design, upgraded: a derived plugin (migration 5) and insight plugged in
            before = earlier_store("after-186")
            upgraded("after-186", before)
            derived = sf("SELECT (SELECT logged::text FROM cortex.plugins WHERE id = 'insight') || ' ' || (SELECT logged::text FROM cortex.plugins WHERE id = 'ui') || ' ' "
                         "|| (SELECT count(*) FROM pg_trigger WHERE tgname = 'log_row' AND tgrelid::regclass::text LIKE 'insight.%');").stdout.split()[-3:]
            check(derived == ["false", "true", "0"], f"after-186: insight plugged in derived, never logged; ui still logged ({' '.join(derived)})")
            linked = sf("""BEGIN; SET ROLE insight_service;
                INSERT INTO insight.links (design, object, verb, target_name, source, position) SELECT design, id, 'references', 'customers', 'model', 1 FROM cortex.objects WHERE name = 'orders';
                INSERT INTO insight.link_builds (design, seq, links) SELECT id, 1, 1 FROM cortex.designs WHERE name = 'kept';
                COMMIT;
                SELECT count(*) FROM insight.links;""")
            check(linked.returncode == 0 and linked.stdout.split()[-1] == "1", "after-186: insight_service writes the kept design's links with no turn", linked.stdout + linked.stderr)
            check(sf(model).stdout.split()[-1] == before, "after-186: the design's model unchanged by the links written")
            names = re.findall(r"^([A-Z_]+)_PASSWORD=", open(accounts).read(), re.M)
            check("INSIGHT_SERVICE" in names, f"after-186: insight_service's password added to the accounts file ({len(names)} accounts)")
    finally:
        docker("rm", "-f", "-v", name)
        for tree in trees:
            subprocess.run(["git", "worktree", "remove", "--force", tree], cwd=ROOT, capture_output=True)
        subprocess.run(["git", "worktree", "prune"], cwd=ROOT, capture_output=True)
    print(f"{'pass' if not bad else 'FAIL'}  install: {len(bad)} findings")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
