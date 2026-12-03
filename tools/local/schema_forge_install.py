#!/usr/bin/env python3
"""Installs schema_forge on a PostgreSQL 18 server (the local one by default), run by its superuser (the DBA):
the cortex and every engine package (engines/<engine>), each namespace with its two roles, and then locks it in by
checking the installed database is exactly the one the tools tested.

  1. asks the superuser's password (never stored, never printed); checks the server is PostgreSQL 18 and the user a
     superuser; stops before changing anything if schema_forge or any of its roles already exist, unless --fresh
  2. --fresh: drops schema_forge and every role an install made (cortex_*, engine_*_owner, engine_*_service, and the
     sf_ roles of the schema before the rebuild), after you type drop (in any case)
  3. makes the roles: cortex_owner and each engine's <namespace>_owner (no login), and the service accounts
     cortex_service, cortex_agent, cortex_reader and each engine's <namespace>_service, each with a strong random
     password written only to the accounts file (mode 600), never printed
  4. makes the one database schema_forge, closed to everyone but the service accounts; loads the cortex as
     cortex_owner; plugs every engine in (tools/sf/plugin_installer.py: the five steps, each as its role)
  5. checks it: every table, comment, function and plug of the cortex and of each engine; each service account signs in
     to schema_forge and reaches no other database; and the lock: pg_dump --schema-only of the installed database
     equals schema/dump/schema_forge.sql, the dump of the database CI built and tested (tools/local/installed_schema_lock.py)

  python3 tools/local/schema_forge_install.py [--host 127.0.0.1] [--port 5432] [--user dba] [--fresh] [--accounts-file FILE]
  python3 tools/local/schema_forge_install.py --upgrade [--host 127.0.0.1] [--port 5432] [--user dba] [--accounts-file FILE]

--upgrade brings an installed schema_forge to the repository's versions without losing a row (decision
upgrade-by-migration): every migration of the cortex, then of each plugin, newer than the store's, in order, each in a
transaction of its own as its owner, recorded with its checksum (an applied migration whose file has changed since is
refused before anything runs); every plugin the repository has and the store lacks (ui) plugged in with its roles and
grants, its service account's password added to the accounts file; then the same checks as an install. Run twice, the
second run changes nothing. A plain install refuses an installed store, and --upgrade one that is not.

SF_ROOT_PASSWORD gives the superuser's password without the prompt and SF_CONFIRM=DROP the confirmation, for tests.
"""
import getpass
import os
import secrets
import shutil
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.dirname(HERE))
sys.path.insert(0, HERE)
from sf.owner_install_sql import DATABASE_SQL, IN_DATABASE_SQL, migration_parts, migrations, script  # noqa: E402
from sf.plugin_installer import ensure_extensions, feature_folders, install_all, package, plug_folder, plugin_folders  # noqa: E402

ARGS = sys.argv[1:]


def arg(name, default):
    return ARGS[ARGS.index(name) + 1] if name in ARGS else default


HOST, PORT, USER = arg("--host", "127.0.0.1"), arg("--port", "5432"), arg("--user", "dba")
ACCOUNTS_FILE = os.path.expanduser(arg("--accounts-file", "~/schema-forge-lab-private/local-accounts.env"))
PSQL = os.environ.get("PSQL") or shutil.which("psql") or "/opt/homebrew/opt/postgresql@18/bin/psql"
PG_DUMP = os.environ.get("PG_DUMP") or os.path.join(os.path.dirname(PSQL), "pg_dump")
CORTEX_SERVICE = ("cortex_service", "cortex_agent", "cortex_reader")
# every role an install made: the cortex's and each plugin's, named after their namespace (an engine's engine_<id>, a
# feature's its id, each feature named here from the repository so no other role of the server is ever matched); and
# the old schema's sf_ roles
FEATURES = "|".join(package(f)[0]["namespace"] for f in feature_folders())
MADE = (r"rolname ~ '^(cortex_(owner|service|agent|reader)|engine_[a-z0-9_]+_(owner|service)"
        + (f"|({FEATURES})_(owner|service)" if FEATURES else "") + r"|sf_[a-z_]+)$'")


class Local:
    """The server installed on, spoken to as the container tools speak to theirs."""

    def __init__(self, password):
        self.password = password

    def sql(self, text, db="schema_forge", user=None, password=None, check=True):
        r = subprocess.run([PSQL, "-h", HOST, "-p", PORT, "-U", user or USER, "-d", db, "-v", "ON_ERROR_STOP=1", "-q", "-At", "-X"],
                           input=text, capture_output=True, text=True, env=dict(os.environ, PGPASSWORD=password or self.password))
        if check and r.returncode:
            labels = [l[3:] for l in r.stdout.splitlines() if l.startswith("@@ ")]
            raise SystemExit(f"FAIL  {labels[-1] if labels else db}: {r.stderr.strip()[:400]}")
        return r.returncode, r.stdout, r.stderr

    def value(self, query, user=None):
        return self.sql(query)[1].strip()

    def dump(self):
        r = subprocess.run([PG_DUMP, "-h", HOST, "-p", PORT, "-U", USER, "--schema-only", "schema_forge"],
                           capture_output=True, text=True, env=dict(os.environ, PGPASSWORD=self.password))
        if r.returncode:
            raise SystemExit(f"FAIL  pg_dump: {r.stderr.strip()[:400]}")
        return r.stdout


def main():
    password = os.environ.get("SF_ROOT_PASSWORD") or getpass.getpass(f"password of {USER} on {HOST}:{PORT}: ")
    db = Local(password)
    version, superuser = db.sql("SELECT current_setting('server_version_num') || ' ' || rolsuper FROM pg_roles WHERE rolname = current_user;",
                                db="postgres")[1].split()
    if not version.startswith("18"):
        raise SystemExit(f"FAIL  the store is PostgreSQL 18; this server is {version}: nothing changed")
    if superuser != "true":
        raise SystemExit(f"FAIL  {USER} is not a superuser: the install makes roles and acts as each namespace's owner: nothing changed")
    # every extension a plugin's card names (knowledge's vector, pgvector) must be on the server before anything changes:
    # plugging makes it, and a plug that stopped at it would leave its roles behind
    needed = sorted({x for f in plugin_folders() for x in package(f)[0].get("extensions", [])})
    available = set(db.sql("SELECT coalesce(string_agg(name, ' '), '') FROM pg_available_extensions;", db="postgres")[1].split())
    if set(needed) - available:
        raise SystemExit(f"FAIL  this server lacks the extensions {', '.join(sorted(set(needed) - available))} the schema needs "
                         f"(pgvector for vector: brew install pgvector, then restart the server): nothing changed")
    roles = db.sql(f"SELECT coalesce(string_agg(rolname, ' ' ORDER BY rolname), '') FROM pg_roles WHERE {MADE};", db="postgres")[1].split()
    there = db.sql("SELECT count(*) FROM pg_database WHERE datname = 'schema_forge';", db="postgres")[1].strip() == "1"
    if "--upgrade" in ARGS:
        if not there:
            raise SystemExit("FAIL  --upgrade: schema_forge is not installed here: run the install without --upgrade: nothing changed")
        return finish(db, upgrade(db))
    if (roles or there) and "--fresh" not in ARGS:
        raise SystemExit(f"FAIL  {'schema_forge' if there else 'no database'} and {len(roles)} roles of an earlier install are here "
                         f"({', '.join(roles) or 'none'}): run with --upgrade to bring it forward keeping its designs, or --fresh to drop "
                         f"them first: nothing changed")
    if "--fresh" in ARGS and (roles or there):
        print(f"--fresh drops {'the database schema_forge' if there else 'no database'} and {len(roles)} roles ({', '.join(roles) or 'none'}).")
        # drop, DROP or Drop: any case; anything else drops nothing
        if os.environ.get("SF_CONFIRM", "").upper() != "DROP" and input("type drop to go on: ").strip().upper() != "DROP":
            raise SystemExit("nothing dropped")
        db.sql("DROP DATABASE IF EXISTS schema_forge WITH (FORCE);", db="postgres")
        for r in roles:
            db.sql(f"DROP OWNED BY {r} CASCADE; DROP ROLE {r};", db="postgres")
        print(f"  dropped schema_forge and {len(roles)} roles")

    plugins = [package(f)[0]["namespace"] for f in plugin_folders()]
    services = list(CORTEX_SERVICE) + [f"{ns}_service" for ns in plugins]
    secrets_out = {r: secrets.token_urlsafe(32) for r in services}
    db.sql("CREATE ROLE cortex_owner NOLOGIN;\n" + "".join(f"CREATE ROLE {r} LOGIN PASSWORD '{secrets_out[r]}';\n" for r in CORTEX_SERVICE), db="postgres")
    os.makedirs(os.path.dirname(ACCOUNTS_FILE), mode=0o700, exist_ok=True)
    fd = os.open(ACCOUNTS_FILE, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w") as f:
        f.write("".join(f"{r.upper()}_PASSWORD={p}\n" for r, p in secrets_out.items()))
    print(f"  the service accounts' passwords are in {ACCOUNTS_FILE} (mode 600): {', '.join(services)}")
    # the database, as every container proof makes it (tools/sf/owner_install_sql.py DATABASE_SQL)
    db.sql(DATABASE_SQL, db="postgres")
    db.sql(IN_DATABASE_SQL)
    cards = install_all(db, secrets_out)
    print(f"  installed the cortex and plugged in {', '.join(c['namespace'] for c in cards)}, each with its owner and service account")
    return finish(db, (cards, secrets_out))


def accounts():
    """The accounts file's passwords, by service account."""
    if not os.path.exists(ACCOUNTS_FILE):
        return {}
    out = {}
    for line in open(ACCOUNTS_FILE, encoding="utf-8"):
        key, _, value = line.strip().partition("=")
        if key.endswith("_PASSWORD") and value:
            out[key[: -len("_PASSWORD")].lower()] = value
    return out


def upgrade(db):
    """An installed store brought to the repository's versions: refused before anything runs if an applied migration's
    file has changed; then the cortex's migrations, every plugin the store lacks plugged in, every plugin's migrations.
    Returns the cards of every plugin and the service accounts' passwords, as an install does."""
    cortex = int(db.value("SELECT version FROM cortex.plugins WHERE id = 'cortex';"))
    installed = dict(line.split("|") for line in db.sql("SELECT id, version FROM cortex.plugins WHERE id <> 'cortex';")[1].split())
    folders = {package(f)[0]["id"]: f for f in plugin_folders()}
    # an applied migration whose file has changed is refused before anything runs
    if cortex >= 2:
        applied = dict(line.split("|") for line in db.sql("SELECT plugin || ':' || version, checksum FROM cortex.schema_migrations WHERE checksum IS NOT NULL;")[1].split())
        files = {f"cortex:{v}": c for v, _, _, c in migrations("schema/cortex")}
        for pid, folder in folders.items():
            files.update({f"{pid}:{v}": c for v, _, _, c in migrations(folder)})
        changed = sorted(k for k, c in applied.items() if files.get(k) not in (None, c))
        if changed:
            raise SystemExit(f"FAIL  --upgrade: {', '.join(changed)} changed since applied: a released migration is never edited: nothing changed")
    passwords = accounts()
    # the extensions every plugin's card names, owned as a fresh install owns them, whoever runs this upgrade (a store
    # installed by an earlier release, or by another superuser, brought to it)
    needed = sorted({x for f in folders.values() for x in package(f)[0].get("extensions", [])})
    if needed and int(db.value("SELECT count(*) FROM pg_namespace WHERE nspname = 'extensions';")):
        ensure_extensions(db, needed)
    steps = []
    for label, sql in [p for p in migration_parts("schema/cortex", "cortex", cortex)]:
        steps.append((label, sql))
    # each migration in a transaction of its own: its file, then its record
    for i in range(0, len(steps), 2):
        db.sql(script(steps[i:i + 2]))
        print(f"  migrated: {steps[i][0]}")
    lines = []
    for pid, folder in folders.items():
        card = package(folder)[0]
        if pid not in installed:
            passwords[f"{card['namespace']}_service"] = secrets.token_urlsafe(32)
            plug_folder(db, folder, passwords[f"{card['namespace']}_service"])
            lines.append(f"{card['namespace'].upper()}_SERVICE_PASSWORD={passwords[card['namespace'] + '_service']}\n")
            print(f"  plugged in {card['namespace']}, with {card['namespace']}_owner and {card['namespace']}_service")
        else:
            # each migration in a transaction of its own: its file as the plugin's owner, its record as cortex_owner
            # (migration_parts sets each part's role, as a fresh plug runs them)
            parts = migration_parts(folder, pid, int(installed[pid]))
            for i in range(0, len(parts), 2):
                db.sql(script(parts[i:i + 2]))
                print(f"  migrated: {parts[i][0]}")
                steps.append(parts[i])
    if lines:
        fd = os.open(ACCOUNTS_FILE, os.O_WRONLY | os.O_CREAT | os.O_APPEND, 0o600)
        with os.fdopen(fd, "a") as f:
            f.write("".join(lines))
        print(f"  the new service accounts' passwords are added to {ACCOUNTS_FILE} (mode 600)")
    if not steps and not lines:
        print("  already at the repository's versions: nothing to do")
    return [package(f)[0] for f in folders.values()], passwords


def finish(db, done):
    """The checks every install and upgrade ends with; returns the exit code."""
    cards, secrets_out = done
    services = [r for r in list(CORTEX_SERVICE) + [f"{c['namespace']}_service" for c in cards] if r in secrets_out]
    bad = []
    sys.path.insert(0, os.path.join(os.path.dirname(HERE), "cortex"))
    from cortex_load_proof import check as check_cortex  # noqa: E402
    found, lines = check_cortex(db)
    bad += found
    for line in lines:
        print(f"  cortex: {line}")
    sys.path.insert(0, os.path.join(os.path.dirname(HERE), "mysql"))
    import importlib.util
    for card in cards:
        spec = importlib.util.spec_from_file_location("plugin_load", os.path.join(os.path.dirname(HERE), card["id"], f"{card['id']}_plugin_load.py"))
        if spec and os.path.exists(spec.origin):
            mod = importlib.util.module_from_spec(spec)
            spec.loader.exec_module(mod)
            found, lines = mod.check(db, card)
            bad += found
            for line in lines:
                print(f"  {card['namespace']}: {line}")
    for r in services:
        ok = db.sql("SELECT current_user;", user=r, password=secrets_out[r], check=False)[0] == 0
        reach = [d for d in ("postgres", "template1") if db.sql("SELECT 1;", db=d, user=r, password=secrets_out[r], check=False)[0] == 0]
        print(f"  {'pass' if ok and not reach else 'FAIL'}  {r} signs in to schema_forge{'' if not reach else ' and reaches ' + ', '.join(reach)}")
        if not ok or reach:
            bad.append(f"{r}: signs in {ok}, reaches {reach}")
    from installed_schema_lock import KEPT, compare  # noqa: E402
    diff = compare(db.dump())
    print(f"  {'pass' if not diff else 'FAIL'}  locked in: the installed database is exactly {os.path.relpath(KEPT, os.path.dirname(os.path.dirname(HERE)))}, the one CI tested"
          + ("" if not diff else f"\n{diff}"))
    if diff:
        bad.append("the installed database differs from the locked dump")
    from installed_schema_lock import compare_objects  # noqa: E402
    from sf import store_inventory as inventory  # noqa: E402
    objects = inventory.parse(db.sql(inventory.lines_sql())[1])
    odiff = compare_objects(objects)
    print(f"  {'pass' if not odiff else 'FAIL'}  every object, one by one ({len(objects)}), is {os.path.relpath(inventory.KEPT, os.path.dirname(os.path.dirname(HERE)))}"
          + ("" if not odiff else f"\n{odiff}"))
    if odiff:
        bad.append("an installed object differs from the repository's")
    for b in bad:
        print(f"  FAIL  {b}")
    print(f"{'pass' if not bad else 'FAIL'}  install on {HOST}:{PORT}: {len(bad)} findings")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
