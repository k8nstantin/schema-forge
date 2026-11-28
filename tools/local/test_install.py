#!/usr/bin/env python3
"""Proves tools/local/schema_forge_install.py the way the DBA runs it, on a PostgreSQL 18 server in a container signed into with a
password, holding an earlier install (the old schema_forge and its sf_ roles), as the DBA's server does:

  1. without --fresh it stops and changes nothing: no role made, the old database still there
  2. run by a user who is not a superuser, it stops and changes nothing
  3. with --fresh it drops the old install, installs the cortex and every engine, and locks in: 0 findings
  4. with --fresh again, the same: 0 findings
  and the accounts file is mode 600, with a password for every service account; and tools/local/installed_schema_qa.py, run on the
  installed database, passes every probe
  5. the upgrade (decision upgrade-by-migration): --upgrade on a server with no schema_forge stops; a store installed as an earlier
     release made it (the cortex at version 1, no ui) and holding a design, upgraded: the cortex at version 2 with its checksum, ui
     plugged in, the design's model unchanged to the byte, ui_service reading it and pinning a table of it, the upgraded store locked
     in (its dump the fresh install's); a second --upgrade changes nothing; an applied migration whose file changed is refused, and
     nothing changes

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

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
from sf.store_container import IMAGE, docker  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))


def free_port():
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        return str(s.getsockname()[1])


def main():
    name, port, password = f"sf-install-{os.getpid()}", free_port(), secrets.token_urlsafe(24)
    r = docker("run", "-d", "--name", name, "-p", f"127.0.0.1:{port}:5432", "-e", f"POSTGRES_PASSWORD={password}", IMAGE)
    if r.returncode:
        raise SystemExit(f"docker run: {r.stderr.strip()}")
    bad = []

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

            def install(*extra, user="postgres", pw=password, answer="", upto=None):
                # the confirmation is typed at the prompt, as the DBA types it; never given by SF_CONFIRM here
                env = {k: v for k, v in os.environ.items() if k not in ("SF_CONFIRM", "SF_CORTEX_UPTO")}
                if upto:
                    env["SF_CORTEX_UPTO"] = str(upto)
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
            check(mode == "0o600" and set(names) >= {"CORTEX_SERVICE", "CORTEX_AGENT", "CORTEX_READER", "ENGINE_MYSQL_SERVICE", "UI_SERVICE"},
                  f"the accounts file is mode {mode}, with {len(names)} service accounts' passwords")
            old_roles = psql("SELECT count(*) FROM pg_roles WHERE rolname LIKE 'sf\\_%';").stdout.strip()
            check(old_roles == "0", f"the earlier install's sf_ roles are gone ({old_roles} left)")
            # the QA the DBA runs on an install, run on this one: every role, grant and behavior, and the lock after it
            out = subprocess.run([sys.executable, os.path.join(HERE, "installed_schema_qa.py"), "--port", port, "--accounts-file", accounts], capture_output=True, text=True)
            last = (out.stdout.strip().splitlines() or ["(nothing)"])[-1]
            passed = len(re.findall(r"^  pass ", out.stdout, re.M))
            check(out.returncode == 0 and last.startswith("pass"), f"tools/local/installed_schema_qa.py on the installed database: {passed} probes passed; {last}", out.stdout[-3000:] + out.stderr[-1000:])

            # 5. the upgrade: a store as an earlier release made it (the cortex at version 1, no ui), holding a design
            out = install("--fresh", answer="drop\n", upto=1)
            check(out.returncode == 0 and "at version 1" in out.stdout, "an earlier release's store installed (the cortex at version 1, no ui)", out.stdout + out.stderr)

            def sf(sql):
                return psql("\\c schema_forge\n" + sql)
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
                     "UNION ALL SELECT to_jsonb(r)::text FROM cortex.row_changes r UNION ALL SELECT to_jsonb(x)::text FROM cortex.turns x) s;")
            before = sf(model).stdout.split()[-1]
            out = install("--upgrade")
            last = (out.stdout.strip().splitlines() or ["(nothing)"])[-1]
            check(out.returncode == 0 and last.startswith("pass") and "pass  locked in" in out.stdout,
                  f"--upgrade on the earlier release's store: {last}, locked in (its dump the fresh install's)", out.stdout + out.stderr)
            state = sf("SELECT (SELECT version FROM cortex.plugins WHERE id = 'cortex') || ' ' || (SELECT count(*) FROM cortex.schema_migrations WHERE plugin = 'cortex' AND version = 2 AND checksum IS NOT NULL) "
                       "|| ' ' || (SELECT count(*) FROM cortex.plugins WHERE id = 'ui');").stdout.split()[-3:]
            check(state == ["2", "1", "1"], f"the cortex at version 2 with its checksum, ui plugged in ({' '.join(state)})")
            check(sf(model).stdout.split()[-1] == before, "the design's model unchanged to the byte by the upgrade")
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
    finally:
        docker("rm", "-f", "-v", name)
    print(f"{'pass' if not bad else 'FAIL'}  install: {len(bad)} findings")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
