#!/usr/bin/env python3
"""An exact copy of the owner's desktop store in a container, so every upgrade runs on the copy first and on the store
second, the same command both times (rule container-before-prod; the owner, 2026-12-03: "one process, two
destinations"). The owner runs it, since it signs in to the desktop store as dba (the password typed at the prompt,
never stored or printed):

  python3 tools/local/desktop_clone.py                        (copy the desktop store into the container, afresh)
  python3 tools/local/desktop_clone.py --upgrade-the-copy     (run tools/local/desktop_store_upgrade.py on the copy)

The copy: every role (pg_dumpall --roles-only) and the database schema_forge whole, its rows with it (pg_dump), from
127.0.0.1:5432 as dba, restored into a pgvector PostgreSQL 18 container named sf-desktop-clone on 127.0.0.1:54399.
Then the copy's dba gets a password of the container alone and the copy's accounts file is the desktop's with that
change, both in ~/schema-forge-lab-private/desktop-clone/ (mode 600), never in the repository: the copy holds the
owner's private schema, so it stays on this machine. --upgrade-the-copy needs no password typed: it is the copy's.
"""
import getpass
import os
import secrets
import shutil
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.dirname(HERE))
from sf.store_container import IMAGE, docker  # noqa: E402

NAME, PORT = "sf-desktop-clone", "54399"
BIN = "/opt/homebrew/opt/postgresql@18/bin"
FOLDER = os.path.expanduser("~/schema-forge-lab-private/desktop-clone")
ACCOUNTS = os.path.expanduser("~/schema-forge-lab-private/local-accounts.env")


def secret_file(path, text):
    fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w") as f:
        f.write(text)


def make():
    password = getpass.getpass("password of dba on 127.0.0.1:5432: ")
    env = dict(os.environ, PGPASSWORD=password)
    os.makedirs(FOLDER, mode=0o700, exist_ok=True)
    roles, data = os.path.join(FOLDER, "roles.sql"), os.path.join(FOLDER, "schema_forge.dump")
    for cmd, what in (([f"{BIN}/pg_dumpall", "-h", "127.0.0.1", "-p", "5432", "-U", "dba", "--roles-only", "-f", roles], "the roles"),
                      ([f"{BIN}/pg_dump", "-h", "127.0.0.1", "-p", "5432", "-U", "dba", "-d", "schema_forge", "-Fc", "-f", data], "the database")):
        r = subprocess.run(cmd, capture_output=True, text=True, env=env)
        if r.returncode:
            raise SystemExit(f"FAIL  copying {what}: {r.stderr.strip()[:400]}: nothing changed")
    os.chmod(roles, 0o600)
    os.chmod(data, 0o600)
    print(f"  copied the roles and schema_forge from the desktop store into {FOLDER}")
    docker("rm", "-f", "-v", NAME)
    root = secrets.token_urlsafe(24)
    r = docker("run", "-d", "--name", NAME, "-p", f"127.0.0.1:{PORT}:5432", "-e", f"POSTGRES_PASSWORD={root}", IMAGE)
    if r.returncode:
        raise SystemExit(f"FAIL  docker run: {r.stderr.strip()}")
    for _ in range(240):
        logs = docker("logs", NAME)
        if "PostgreSQL init process complete" in logs.stdout + logs.stderr and docker("exec", NAME, "pg_isready", "-U", "postgres").returncode == 0:
            break
        time.sleep(0.25)
    time.sleep(1)
    # the roles (the container's own postgres is there already: that one line is refused, nothing else)
    out = docker("exec", "-i", NAME, "psql", "-U", "postgres", "-d", "postgres", "-q", stdin=open(roles).read())
    refused = [l for l in out.stderr.splitlines() if "ERROR" in l and 'role "postgres" already exists' not in l]
    if refused:
        raise SystemExit("FAIL  restoring the roles: " + "; ".join(refused[:5]))
    docker("cp", data, f"{NAME}:/tmp/schema_forge.dump")
    out = docker("exec", NAME, "pg_restore", "-U", "postgres", "-d", "postgres", "--create", "--exit-on-error", "/tmp/schema_forge.dump")
    if out.returncode:
        raise SystemExit(f"FAIL  restoring schema_forge: {out.stderr.strip()[:600]}")
    docker("exec", NAME, "rm", "/tmp/schema_forge.dump")
    # the copy's dba gets a password of the container alone; the copy's accounts file is the desktop's
    clone_pw = secrets.token_urlsafe(24)
    docker("exec", "-i", NAME, "psql", "-U", "postgres", "-v", "ON_ERROR_STOP=1", "-q", stdin=f"ALTER ROLE dba PASSWORD '{clone_pw}';")
    secret_file(os.path.join(FOLDER, "clone.env"), f"PORT={PORT}\nDBA_PASSWORD={clone_pw}\n")
    shutil.copyfile(ACCOUNTS, os.path.join(FOLDER, "local-accounts.env"))
    os.chmod(os.path.join(FOLDER, "local-accounts.env"), 0o600)
    # pg_dump writes each object's grants as statements, and replaying them can leave the entries in another order
    # than the store's: the grants' text, object by object, compared between the store and the copy
    acls = ("SELECT 'schema ' || nspname || ' ' || coalesce(nspacl::text, '-') FROM pg_namespace WHERE nspname NOT LIKE 'pg\\_%' AND nspname <> 'information_schema' "
            "UNION ALL SELECT 'relation ' || c.oid::regclass::text || ' ' || coalesce(c.relacl::text, '-') FROM pg_class c "
            "WHERE c.relnamespace NOT IN ('pg_catalog'::regnamespace, 'information_schema'::regnamespace) AND c.relkind IN ('r', 'v', 'S', 'm', 'p') "
            "UNION ALL SELECT 'function ' || p.oid::regprocedure::text || ' ' || coalesce(p.proacl::text, '-') FROM pg_proc p "
            "WHERE p.pronamespace NOT IN ('pg_catalog'::regnamespace, 'information_schema'::regnamespace) ORDER BY 1;")
    store = subprocess.run([f"{BIN}/psql", "-h", "127.0.0.1", "-p", "5432", "-U", "dba", "-d", "schema_forge", "-At", "-c", acls],
                           capture_output=True, text=True, env=env).stdout.splitlines()
    copy = docker("exec", "-i", NAME, "psql", "-U", "postgres", "-d", "schema_forge", "-At", stdin=acls).stdout.splitlines()
    differ = sorted(set(store) ^ set(copy))
    if differ:
        print(f"FAIL  the copy's grants are not the store's, in {len(differ)} lines (first: {differ[:4]}): the copy is not exact")
        return 1
    print(f"  the grants of every schema, relation and function, as the store holds them, entry by entry: the same ({len(store)} objects)")
    counts = docker("exec", "-i", NAME, "psql", "-U", "postgres", "-d", "schema_forge", "-At",
                    stdin="SELECT (SELECT count(*) FROM pg_class WHERE relkind = 'r' AND relnamespace NOT IN ('pg_catalog'::regnamespace, 'information_schema'::regnamespace)) || ' tables, ' || (SELECT count(*) FROM cortex.designs) || ' designs';").stdout.strip()
    print(f"pass  the copy: container {NAME} on 127.0.0.1:{PORT}, {counts}; its dba password and accounts in {FOLDER}")
    return 0


def upgrade_the_copy():
    env_file = os.path.join(FOLDER, "clone.env")
    if not os.path.exists(env_file):
        raise SystemExit(f"FAIL  no copy yet: run python3 tools/local/desktop_clone.py first")
    conf = dict(line.strip().split("=", 1) for line in open(env_file) if "=" in line)
    env = dict({k: v for k, v in os.environ.items() if k not in ("SF_ROOT_PASSWORD", "PGPASSWORD")}, SF_ROOT_PASSWORD=conf["DBA_PASSWORD"])
    cmd = [sys.executable, os.path.join(HERE, "desktop_store_upgrade.py"), "--host", "127.0.0.1", "--port", conf["PORT"], "--user", "dba",
           "--accounts-file", os.path.join(FOLDER, "local-accounts.env")] + (["--any-branch"] if "--any-branch" in sys.argv[1:] else [])
    print(f"== the copy, {NAME} on 127.0.0.1:{conf['PORT']}: the same command the desktop runs")
    return subprocess.run(cmd, env=env).returncode


if __name__ == "__main__":
    sys.exit(upgrade_the_copy() if "--upgrade-the-copy" in sys.argv[1:] else make())
