#!/usr/bin/env python3
"""Proves tools/local/schema_forge_install.py the way the DBA runs it, on a PostgreSQL 18 server in a container signed
into with a password, its server sorting text by byte (locale C), unlike the owner's store (which sorts as ICU's en-US
does), so the install's checks are proved to sort for themselves:

  1. on a server without pgvector it stops before anything changes, naming the extension
  2. over an earlier install, without --fresh, it stops naming --fresh and changes nothing; run by a user who is not a
     superuser, it stops; with --fresh, answering no, it drops nothing
  3. with --fresh it drops the earlier install and installs the source: locked in, 0 findings; again: the same; run by
     another superuser (dba): the same, nothing owned by who ran it
  4. the accounts file is mode 600, with a password for every service account; tools/local/installed_schema_qa.py
     passes every probe
  5. tools/local/store_drift_check.py finds the store the repository's, naming every object in its log; finds it so
     after roles changed in place (a password change moves a role's row); and names each object changed by hand

There is no upgrade to prove: a store takes a change by being installed afresh (decision no-migrations-ever).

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
from sf.source_loader import services  # noqa: E402
from sf.store_container import IMAGE, docker  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))


def free_port():
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        return str(s.getsockname()[1])


def started(name):
    for _ in range(240):
        logs = docker("logs", name)
        if "PostgreSQL init process complete" in logs.stdout + logs.stderr and docker("exec", name, "pg_isready", "-U", "postgres").returncode == 0:
            break
        time.sleep(0.25)
    time.sleep(1)


def main():
    name, port, password = f"sf-install-{os.getpid()}", free_port(), secrets.token_urlsafe(24)
    # a server whose sorting differs from the lock's (the lock is built on the Linux image's en_US.utf8; this one sorts
    # by byte, and the owner's macOS store as ICU's en-US does): the comparison sorts in byte order itself (COLLATE "C"),
    # so every server reads alike; this one proves it on a server that sorts otherwise than the lock's, while the lock is built on one that sorts by
    # language (the Linux image's en_US.utf8): every comparison must read the same on both
    r = docker("run", "-d", "--name", name, "-p", f"127.0.0.1:{port}:5432", "-e", f"POSTGRES_PASSWORD={password}",
               "-e", "POSTGRES_INITDB_ARGS=--locale=C --encoding=UTF8", IMAGE)
    if r.returncode:
        raise SystemExit(f"docker run: {r.stderr.strip()}")
    bad = []

    def check(ok, what, out=""):
        print(f"  {'pass' if ok else 'FAIL'}  {what}", flush=True)
        if not ok:
            print(out[-2500:])
            bad.append(what)

    def psql(sql):
        return docker("exec", "-i", name, "psql", "-U", "postgres", "-At", "-v", "ON_ERROR_STOP=1", stdin=sql)

    def sf(sql):
        return psql("\\c schema_forge\n" + sql)

    try:
        started(name)
        with tempfile.TemporaryDirectory() as tmp:
            accounts = os.path.join(tmp, "accounts.env")
            env = {k: v for k, v in os.environ.items() if k not in ("SF_CONFIRM", "SF_ROOT_PASSWORD", "PGPASSWORD")}

            def install(*extra, user="postgres", pw=password, answer="", at=port):
                # the confirmation is typed at the prompt, as the DBA types it; never given by SF_CONFIRM here
                return subprocess.run([sys.executable, os.path.join(HERE, "schema_forge_install.py"), "--port", at, "--user", user, "--accounts-file", accounts, *extra],
                                      input=answer, capture_output=True, text=True, env=dict(env, SF_ROOT_PASSWORD=pw))

            def last(out):
                return (out.stdout.strip().splitlines() or ["(nothing)"])[-1]

            # 1. a PostgreSQL 18 without pgvector
            plain, plain_port = f"sf-install-plain-{os.getpid()}", free_port()
            docker("run", "-d", "--name", plain, "-p", f"127.0.0.1:{plain_port}:5432", "-e", f"POSTGRES_PASSWORD={password}", "postgres:18-alpine")
            try:
                started(plain)
                out = install(at=plain_port)
                made = docker("exec", "-i", plain, "psql", "-U", "postgres", "-At", stdin="SELECT count(*) FROM pg_roles WHERE rolname LIKE 'cortex\\_%';").stdout.strip()
                check(out.returncode != 0 and "lacks the extensions vector" in out.stdout + out.stderr and made == "0",
                      "a server without pgvector: the install stops before anything changes, naming the extension", out.stdout + out.stderr + f" roles made: {made}")
            finally:
                docker("rm", "-f", "-v", plain)

            # 2. an earlier install, as a DBA's server may hold one: its database and one of its roles
            psql("CREATE ROLE cortex_owner NOLOGIN; CREATE DATABASE schema_forge OWNER cortex_owner;")
            psql("\\c schema_forge\nCREATE SCHEMA cortex AUTHORIZATION cortex_owner; CREATE TABLE cortex.old (id bigint);")
            psql("CREATE ROLE not_super LOGIN PASSWORD 'not-super-1';")
            out = install()
            made = psql("SELECT count(*) FROM pg_roles WHERE rolname LIKE 'engine%';").stdout.strip()
            old = sf("SELECT count(*) FROM pg_class WHERE relname = 'old';").stdout.strip().splitlines()[-1]
            check(out.returncode != 0 and "--fresh" in out.stdout + out.stderr and made == "0" and old == "1",
                  "over an earlier install, without --fresh: stops naming --fresh, changes nothing", out.stdout + out.stderr)
            out = install(user="not_super", pw="not-super-1")
            check(out.returncode != 0 and "not a superuser" in out.stdout + out.stderr, "run by a user who is not a superuser: stops, changes nothing",
                  out.stdout + out.stderr)
            out = install("--fresh", answer="no\n")
            old = sf("SELECT count(*) FROM pg_class WHERE relname = 'old';").stdout.strip().splitlines()[-1]
            check(out.returncode != 0 and "nothing dropped" in out.stdout + out.stderr and old == "1", "with --fresh, answering no at the prompt: drops nothing",
                  out.stdout + out.stderr)

            # 3. --fresh: the earlier install dropped, the source installed and locked in
            for run, answer in (("with --fresh over the earlier install, typing drop", "drop\n"), ("with --fresh again, typing DROP", "DROP\n")):
                out = install("--fresh", answer=answer)
                check(out.returncode == 0 and last(out).startswith("pass") and "pass  locked in" in out.stdout and "pass  every object" in out.stdout,
                      f"{run}: {last(out)}", out.stdout + out.stderr)
            gone = sf("SELECT count(*) FROM pg_class WHERE relname = 'old';").stdout.strip().splitlines()[-1]
            check(gone == "0", f"the earlier install's table is gone ({gone} left)")
            psql("CREATE ROLE dba SUPERUSER LOGIN PASSWORD 'dba-test-1';")
            out = install("--fresh", user="dba", pw="dba-test-1", answer="drop\n")
            check(out.returncode == 0 and last(out).startswith("pass") and "pass  locked in" in out.stdout,
                  f"run by another superuser (dba): the store is the locked one, nothing owned by who ran it: {last(out)}", out.stdout + out.stderr)

            # 4. the accounts file and the QA the DBA runs on an install
            mode = oct(os.stat(accounts).st_mode & 0o777)
            names = set(re.findall(r"^([A-Z_]+)_PASSWORD=", open(accounts).read(), re.M))
            want = {s.upper() for s in services()}
            check(mode == "0o600" and names == want, f"the accounts file is mode {mode}, with {len(names)} service accounts' passwords ({len(want)} in schema/schema_forge_roles.sql)")
            out = subprocess.run([sys.executable, os.path.join(HERE, "installed_schema_qa.py"), "--port", port, "--accounts-file", accounts], capture_output=True, text=True)
            passed = len(re.findall(r"^  pass ", out.stdout, re.M))
            check(out.returncode == 0 and last(out).startswith("pass"), f"tools/local/installed_schema_qa.py on the installed database: {passed} probes passed; {last(out)}",
                  out.stdout[-3000:] + out.stderr[-1000:])

            # 5. the drift check
            def drift(what, expect_same, names=()):
                log = os.path.join(tmp, f"drift-{len(bad)}-{secrets.token_hex(4)}.log")
                out = subprocess.run([sys.executable, os.path.join(HERE, "store_drift_check.py"), "--host", "127.0.0.1", "--port", port, "--user", "postgres", "--log", log],
                                     capture_output=True, text=True, env=dict(env, PGPASSWORD=password))
                check((out.returncode == 0) == expect_same and last(out).startswith("pass" if expect_same else "FAIL"), f"{what}: tools/local/store_drift_check.py says {last(out)}",
                      out.stdout + out.stderr)
                text = open(log, encoding="utf-8").read() if os.path.exists(log) else ""
                logged = len(re.findall(r"^(same   |DIFFERS|MISSING|EXTRA  )  [a-z-]+ ", text, re.M))
                kept = len([l for l in open(os.path.join(ROOT, "schema", "dump", "schema_forge_inventory.tsv"), encoding="utf-8") if l.strip() and not l.startswith("#")])
                check(logged >= kept, f"{what}: its log names every object, one by one ({logged} logged, {kept} in the repository)", text[-2000:])
                for kind_name in names:
                    check(re.search(rf"^DIFFERS  {re.escape(kind_name)}$", text, re.M) is not None, f"{what}: the log names {kind_name} as differing", out.stdout)

            drift("a fresh install", True)
            # a role changed in place (as a password change does) moves its row in the role catalog, and pg_dump lists a
            # policy's roles in that row order: the store is the same, and the check says so
            psql("ALTER ROLE cortex_owner CONNECTION LIMIT -1; ALTER ROLE cortex_service CONNECTION LIMIT -1;")
            drift("roles changed in place", True)
            sf("COMMENT ON FUNCTION cortex.undo(uuid) IS 'changed by hand'; GRANT INSERT ON ui.categories TO cortex_reader; "
               "UPDATE cortex.engine_versions SET name = name || ' (by hand)' WHERE id = 'mysql/8.0';")
            drift("a store changed by hand (a function's comment, a grant, a row the repository writes)", False,
                  names=("function cortex.undo(turn uuid)", "table ui.categories", "row cortex.engine_versions.mysql/8.0"))
    finally:
        docker("rm", "-f", "-v", name)
    print(f"{'pass' if not bad else 'FAIL'}  install: {len(bad)} findings")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
