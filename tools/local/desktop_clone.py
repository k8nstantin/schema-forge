#!/usr/bin/env python3
"""An exact copy of the owner's desktop store in a container, so every upgrade runs on the copy first and on the store
second, the same command both times (rule container-before-prod; the owner, 2026-12-03: "one process, two
destinations"). The owner runs it, since it signs in to the desktop store as dba (the password typed at the prompt,
never stored or printed):

  python3 tools/local/desktop_clone.py                        (copy the desktop store, then make the container from it)
  python3 tools/local/desktop_clone.py --restore              (make the container again from the copied files)
  python3 tools/local/desktop_clone.py --upgrade-the-copy     (run tools/local/desktop_store_upgrade.py on the copy)

The copy: every role (pg_dumpall --roles-only) and the database schema_forge whole, its rows with it (pg_dump), from
127.0.0.1:5432 as dba, restored into a pgvector PostgreSQL 18 container named sf-desktop-clone on 127.0.0.1:54399.
Then the copy's dba gets a password of the container alone and the copy's accounts file is the desktop's with that
change, both in ~/schema-forge-lab-private/desktop-clone/ (mode 600), never in the repository: the copy holds the
owner's private schema, so it stays on this machine. --upgrade-the-copy needs no password typed: it is the copy's.
"""
import getpass
import os
import re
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


# every schema's, relation's and function's grants, entry by entry: pg_dump writes them as statements, and replaying
# them can leave the entries in another order than the store's, so the copy is compared with the store's own listing
ACLS = ("SELECT 'schema ' || nspname || ' ' || coalesce(nspacl::text, '-') FROM pg_namespace WHERE nspname NOT LIKE 'pg\\_%' AND nspname <> 'information_schema' "
        "UNION ALL SELECT 'relation ' || c.oid::regclass::text || ' ' || coalesce(c.relacl::text, '-') FROM pg_class c "
        "WHERE c.relnamespace NOT IN ('pg_catalog'::regnamespace, 'information_schema'::regnamespace) AND c.relkind IN ('r', 'v', 'S', 'm', 'p') "
        "UNION ALL SELECT 'function ' || p.oid::regprocedure::text || ' ' || coalesce(p.proacl::text, '-') FROM pg_proc p "
        "WHERE p.pronamespace NOT IN ('pg_catalog'::regnamespace, 'information_schema'::regnamespace) "
        # every database's grants (the install closes postgres and template1 to PUBLIC), and every policy's roles as
        # the server lists them (in the order the roles were made)
        "UNION ALL SELECT 'database ' || datname || ' ' || coalesce(datacl::text, '-') FROM pg_database WHERE datname IN ('postgres', 'template1', 'schema_forge') "
        "UNION ALL SELECT 'policy ' || polrelid::regclass::text || '.' || polname || ' ' || polroles::regrole[]::text FROM pg_policy ORDER BY 1;")
ROLE_ORDER = "SELECT rolname FROM pg_roles WHERE rolname !~ '^pg_' ORDER BY oid;"
# the server's own settings a dump does not carry: the cluster's locale and encoding (template1's, what CREATE DATABASE
# copies), and how schema_forge sorts text, proven by sorting the same strings on both (a grant's =U/... and
# cortex_owner=UC/... came out in another order on the store than on a copy whose server sorted by language)
SERVER = ("SELECT 'template1 ' || datlocprovider::text || ' ' || datcollate || ' ' || datctype || ' ' || coalesce(datlocale, '-') || ' ' || pg_encoding_to_char(encoding) "
          "FROM pg_database WHERE datname = 'template1' "
          "UNION ALL SELECT 'sorts ' || string_agg(s, ' ' ORDER BY s) FROM (VALUES ('=U/a'), ('a=UC/a'), ('_x'), ('X'), ('x'), ('a_b'), ('ab'), ('a-c'), ('B'), ('é'), ('e'), ('1')) v(s);")
ROLES, DATA, STORE_ACLS, STORE_ROLE_ORDER, STORE_SERVER = (os.path.join(FOLDER, f) for f in (
    "roles.sql", "schema_forge.dump", "store_grants.txt", "store_role_order.txt", "store_server.txt"))


def copy():
    """The owner's step: the roles, the database and its grants' listing, read from the desktop store (read only)."""
    password = getpass.getpass("password of dba on 127.0.0.1:5432: ")
    env = dict(os.environ, PGPASSWORD=password)
    os.makedirs(FOLDER, mode=0o700, exist_ok=True)
    for cmd, what in (([f"{BIN}/pg_dumpall", "-h", "127.0.0.1", "-p", "5432", "-U", "dba", "--roles-only", "-f", ROLES], "the roles"),
                      ([f"{BIN}/pg_dump", "-h", "127.0.0.1", "-p", "5432", "-U", "dba", "-d", "schema_forge", "-Fc", "-f", DATA], "the database")):
        r = subprocess.run(cmd, capture_output=True, text=True, env=env)
        if r.returncode:
            raise SystemExit(f"FAIL  copying {what}: {r.stderr.strip()[:400]}: nothing changed")
    r = subprocess.run([f"{BIN}/psql", "-h", "127.0.0.1", "-p", "5432", "-U", "dba", "-d", "schema_forge", "-At", "-c", ACLS],
                       capture_output=True, text=True, env=env)
    if r.returncode:
        raise SystemExit(f"FAIL  reading the store's grants: {r.stderr.strip()[:400]}: nothing changed")
    secret_file(STORE_ACLS, r.stdout)
    r = subprocess.run([f"{BIN}/psql", "-h", "127.0.0.1", "-p", "5432", "-U", "dba", "-d", "schema_forge", "-At", "-c", ROLE_ORDER],
                       capture_output=True, text=True, env=env)
    if r.returncode:
        raise SystemExit(f"FAIL  reading the store's roles' order: {r.stderr.strip()[:400]}: nothing changed")
    secret_file(STORE_ROLE_ORDER, r.stdout)
    r = subprocess.run([f"{BIN}/psql", "-h", "127.0.0.1", "-p", "5432", "-U", "dba", "-d", "schema_forge", "-At", "-c", SERVER],
                       capture_output=True, text=True, env=env)
    if r.returncode:
        raise SystemExit(f"FAIL  reading the store's server settings: {r.stderr.strip()[:400]}: nothing changed")
    secret_file(STORE_SERVER, r.stdout)
    os.chmod(ROLES, 0o600)
    os.chmod(DATA, 0o600)
    print(f"  copied the roles, schema_forge and its grants from the desktop store into {FOLDER}")
    return restore()


def restore():
    """The copy made from the copied files, in a container, and proved exact; no password of the desktop's."""
    if not all(os.path.exists(f) for f in (ROLES, DATA)):
        raise SystemExit("FAIL  no copied files: run python3 tools/local/desktop_clone.py first")
    roles, data = ROLES, DATA
    if not os.path.exists(STORE_SERVER):
        raise SystemExit("FAIL  the store's server settings were not copied (a copy made before this tool kept them): run python3 tools/local/desktop_clone.py again")
    server = dict(l.split(" ", 1) for l in open(STORE_SERVER).read().splitlines() if " " in l)
    if not {"template1", "sorts"} <= set(server):
        raise SystemExit(f"FAIL  {STORE_SERVER} holds no settings read from the store: run python3 tools/local/desktop_clone.py again")
    initdb = initdb_args(server["template1"])
    docker("rm", "-f", "-v", NAME)
    root = secrets.token_urlsafe(24)
    r = docker("run", "-d", "--name", NAME, "-p", f"127.0.0.1:{PORT}:5432", "-e", f"POSTGRES_PASSWORD={root}",
               "-e", f"POSTGRES_INITDB_ARGS={initdb}", IMAGE)
    if r.returncode:
        raise SystemExit(f"FAIL  docker run: {r.stderr.strip()}")
    for _ in range(240):
        logs = docker("logs", NAME)
        if "PostgreSQL init process complete" in logs.stdout + logs.stderr and docker("exec", NAME, "pg_isready", "-U", "postgres").returncode == 0:
            break
        time.sleep(0.25)
    time.sleep(1)
    # the roles, but the cluster's own postgres: the container's postgres is the one the copy is restored as, and the
    # desktop's (NOLOGIN there) is no part of the store
    keep = [l for l in open(roles) if not (" postgres;" in l or " postgres WITH " in l or "ROLE postgres " in l)]
    # the roles made in the order the store made them (a policy lists its roles in that order)
    if os.path.exists(STORE_ROLE_ORDER):
        order = {r: i for i, r in enumerate(open(STORE_ROLE_ORDER).read().split())}
        creates = sorted((l for l in keep if l.startswith("CREATE ROLE ")), key=lambda l: order.get(l.split()[2].rstrip(";").strip('"'), len(order)))
        keep = creates + [l for l in keep if not l.startswith("CREATE ROLE ")]
    keep = "".join(keep)
    out = docker("exec", "-i", NAME, "psql", "-U", "postgres", "-d", "postgres", "-q", stdin=keep)
    refused = [l for l in out.stderr.splitlines() if "ERROR" in l]
    if refused:
        raise SystemExit("FAIL  restoring the roles: " + "; ".join(refused[:5]))
    docker("cp", data, f"{NAME}:/tmp/schema_forge.dump")
    # the database made with the server's own locale (initdb_args): the dump names the store's locale by its macOS
    # name, which a Linux server may sort by other rules, so CREATE DATABASE keeps only its template and encoding
    script = docker("exec", NAME, "pg_restore", "--create", "-f", "-", "/tmp/schema_forge.dump")
    if script.returncode:
        raise SystemExit(f"FAIL  reading the copied schema_forge: {script.stderr.strip()[:600]}")
    made = re.subn(r"^(CREATE DATABASE schema_forge WITH TEMPLATE = template0 ENCODING = '[^']+')[^;]*;", r"\1;", script.stdout, count=1, flags=re.M)
    if not made[1]:
        raise SystemExit("FAIL  the copied schema_forge has no CREATE DATABASE line in the form expected: the copy is not made")
    out = docker("exec", "-i", NAME, "psql", "-U", "postgres", "-d", "postgres", "-q", "-v", "ON_ERROR_STOP=1", stdin=made[0])
    if out.returncode:
        raise SystemExit(f"FAIL  restoring schema_forge: {out.stderr.strip()[:600]}")
    docker("exec", NAME, "rm", "/tmp/schema_forge.dump")
    # the copy sorts text as the store does, proven on the same strings
    sorts = docker("exec", "-i", NAME, "psql", "-U", "postgres", "-d", "schema_forge", "-At", stdin=SERVER)
    have = dict(l.split(" ", 1) for l in sorts.stdout.splitlines() if " " in l)
    if have.get("sorts") != server.get("sorts"):
        print(f"FAIL  the copy sorts text otherwise than the store: store {server.get('sorts')}, copy {have.get('sorts')}"
              f"{': ' + sorts.stderr.strip()[:300] if sorts.stderr.strip() else ''}: the copy is not exact")
        return 1
    print(f"  the server made as the store's ({initdb}); it sorts text as the store does: {have['sorts']}")
    # the copy's dba gets a password of the container alone; the copy's accounts file is the desktop's
    clone_pw = secrets.token_urlsafe(24)
    docker("exec", "-i", NAME, "psql", "-U", "postgres", "-v", "ON_ERROR_STOP=1", "-q", stdin=f"ALTER ROLE dba PASSWORD '{clone_pw}';")
    secret_file(os.path.join(FOLDER, "clone.env"), f"PORT={PORT}\nDBA_PASSWORD={clone_pw}\n")
    shutil.copyfile(ACCOUNTS, os.path.join(FOLDER, "local-accounts.env"))
    os.chmod(os.path.join(FOLDER, "local-accounts.env"), 0o600)
    if not os.path.exists(STORE_ACLS):
        print("FAIL  the store's grants were not copied with it (a copy made before this tool kept them): the copy is made, "
              "not proven exact; run python3 tools/local/desktop_clone.py again")
        return 1
    store = open(STORE_ACLS).read().splitlines()
    # every database's grants as the store holds them, entry by entry (pg_dump of schema_forge carries none of postgres's
    # or template1's)
    for line in store:
        if line.startswith("database "):
            _, db, acl = line.split(" ", 2)
            value = "NULL" if acl == "-" else "'" + acl.replace("'", "''") + "'::aclitem[]"
            out = docker("exec", "-i", NAME, "psql", "-U", "postgres", "-d", "postgres", "-v", "ON_ERROR_STOP=1", "-q",
                         stdin=f"UPDATE pg_database SET datacl = {value} WHERE datname = '{db}';")
            if out.returncode:
                raise SystemExit(f"FAIL  the grants of database {db}: {out.stderr.strip()[:300]}")
    copied = docker("exec", "-i", NAME, "psql", "-U", "postgres", "-d", "schema_forge", "-At", stdin=ACLS).stdout.splitlines()
    differ = sorted(set(store) ^ set(copied))
    if differ:
        print(f"FAIL  the copy's grants are not the store's, in {len(differ)} lines (first: {differ[:4]}): the copy is not exact")
        return 1
    print(f"  the grants of every schema, relation and function, as the store holds them, entry by entry: the same ({len(store)} objects)")
    # the roles made in the store's order: pg_dump writes a policy's roles in that order, so it must be the same
    if os.path.exists(STORE_ROLE_ORDER):
        want = open(STORE_ROLE_ORDER).read().split()
        have = docker("exec", "-i", NAME, "psql", "-U", "postgres", "-d", "postgres", "-At", stdin=ROLE_ORDER).stdout.split()
        # the container's own postgres role is made before every copied one: it is not compared
        if [r for r in have if r != "postgres"] != [r for r in want if r != "postgres"]:
            print(f"FAIL  the copy's roles were made in another order than the store's: store {want}, copy {have}")
            return 1
        print(f"  the roles made in the store's order ({len(want)})")
    counts = docker("exec", "-i", NAME, "psql", "-U", "postgres", "-d", "schema_forge", "-At",
                    stdin="SELECT (SELECT count(*) FROM pg_class WHERE relkind = 'r' AND relnamespace NOT IN ('pg_catalog'::regnamespace, 'information_schema'::regnamespace)) || ' tables, ' || (SELECT count(*) FROM cortex.designs) || ' designs';").stdout.strip()
    print(f"pass  the copy: container {NAME} on 127.0.0.1:{PORT}, {counts}; its dba password and accounts in {FOLDER}")
    return 0


def initdb_args(template1):
    """initdb's arguments for a server made as the store's: its encoding, and its locale. A libc locale's name may
    sort by other rules on Linux than on the store's macOS (the owner's store put =U/... before cortex_owner=UC/...,
    as byte order does, where the Linux en_US.utf8 put it after), so a libc store is made with C; the sorting proof
    after the restore decides, and fails the copy if it sorts otherwise than the store."""
    provider, collate, _ctype, locale, encoding = template1.split(" ")
    if provider == "b":
        return f"--encoding={encoding} --locale-provider=builtin --builtin-locale={locale} --locale=C"
    if provider == "i":
        return f"--encoding={encoding} --locale-provider=icu --icu-locale={locale} --locale=C"
    return f"--encoding={encoding} --locale=C"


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
    args = sys.argv[1:]
    sys.exit(upgrade_the_copy() if "--upgrade-the-copy" in args else restore() if "--restore" in args else copy())
