#!/usr/bin/env python3
"""The two schemas that come preloaded, so Home is never empty (specs/tasks/SF-208-ui-phases.xml, step 1): each read
from a MySQL 8.0 server in a container, from the server's own catalog, with the reader the cortex's samples proof
already proves (tools/sf/shared_model_catalog.py mysql_model), and written as cortex_service in ONE transaction: the
design, its branch main and one import turn carrying every row, so a failure leaves nothing behind. Then it is read
back from the store and compared field by field with what the server gave.

  sample-mysql-8.0   the repository's sample: tools/mysql/samples/schema-objects-mysql-5.7.sql, then
                     schema-objects-mysql-8.0.sql (its header: loaded after the 5.7 one)
  mysql-baseline     the owner's private schema, ~/schema-forge-lab-private/mysql-baseline.sql where it exists (it holds
                     private names: never committed, only counts printed); its server runs with InnoDB's strict mode
                     off, as the schema was written for

  python3 tools/ui/sample_design_load.py --container   a store installed from the source in a container: the proof
  python3 tools/ui/sample_design_load.py --local       the owner's store (127.0.0.1:5432, schema_forge), signed in as
                                                       cortex_service with its password from the accounts file
                                                       [--accounts-file ~/schema-forge-lab-private/local-accounts.env]

A design already in the store under the same name is left as it is and said so: nothing is replaced.
"""
import os
import shutil
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
from sf.cortex_test_fixture import in_turn, installed  # noqa: E402
from sf.server_containers import MySQL  # noqa: E402
from sf.shared_model_catalog import PRIVATE, count, cortex_model, differences, drop_outside_keys, model_sql, mysql_model, q, uuid7  # noqa: E402
from sf.source_loader import ROOT  # noqa: E402
from sf.store_container import Failed  # noqa: E402

ARGS = sys.argv[1:]
SAMPLES = os.path.join(ROOT, "tools", "mysql", "samples")
PSQL = os.environ.get("PSQL") or shutil.which("psql") or "/opt/homebrew/opt/postgresql@18/bin/psql"
ENGINE, VERSION, FLAVOR = "mysql", "8.0", "mysql"


def arg(name, default):
    return ARGS[ARGS.index(name) + 1] if name in ARGS and ARGS.index(name) + 1 < len(ARGS) else default


class LocalStore:
    """The owner's store, signed in as one account with its password (scram, as any client): the same sql and value
    as the container's Store, so the same writer and reader run on both."""

    def __init__(self, user, password):
        self.user, self.env = user, dict(os.environ, PGPASSWORD=password)

    def sql(self, script, db="schema_forge", user=None, check=True):
        r = subprocess.run([PSQL, "-h", "127.0.0.1", "-p", "5432", "-U", self.user, "-d", db, "-v", "ON_ERROR_STOP=1", "-q", "-At", "-X"],
                           input=script, capture_output=True, text=True, env=self.env)
        if check and r.returncode:
            raise Failed(r.stderr.strip())
        return r.returncode, r.stdout, r.stderr

    def value(self, query, user=None):
        return self.sql(query)[1].strip()


class AsService:
    """The container's store read as cortex_service, as the owner's run reads it: the proof signs in as the same account."""

    def __init__(self, store):
        self.store = store

    def sql(self, script, check=True):
        return self.store.sql(script, check=check)

    def value(self, query, user=None):
        return self.store.value(query, user="cortex_service")


def password(user):
    path = os.path.expanduser(arg("--accounts-file", "~/schema-forge-lab-private/local-accounts.env"))
    key = f"{user.upper()}_PASSWORD="
    for line in open(path, encoding="utf-8"):
        if line.startswith(key):
            return line[len(key):].strip()
    raise SystemExit(f"FAIL  {path} holds no password of {user}")


def load(store, name, comment, objs, bad):
    if store.value(f"SELECT count(*) FROM cortex.designs WHERE name = {q(name)}") != "0":
        print(f"  kept  {name}: already in the store, left as it is")
        return
    objs = drop_outside_keys(objs)
    design, branch = uuid7(), uuid7()
    before = (f"INSERT INTO cortex.designs (id, name, engine, engine_version, flavor, comment) VALUES "
              f"('{design}', {q(name)}, '{ENGINE}', '{VERSION}', '{FLAVOR}', {q(comment)});\n"
              f"INSERT INTO cortex.branches (id, design, name) VALUES ('{branch}', '{design}', 'main');")
    rows = model_sql(design, ENGINE, objs)
    store.sql(in_turn(design, branch, "\n".join(rows), kind="import", op_kind="import", before=before))
    n = count(objs)
    print(f"  stored  {name}: {n[0]} objects, {n[1]} columns, {n[2]} keys, {n[3]} indexes; {len(rows)} rows in one turn")
    diff = differences(objs, cortex_model(store, design))
    if diff:
        bad.append(f"{name}: read back differs")
        for line in diff:
            print(f"    differs  {line}")
    else:
        print(f"  pass  {name}: read back from the store identical, field by field")


def read_sample():
    with MySQL("mysql:8.0", name="sf-sample") as my:
        my.load(os.path.join(SAMPLES, "schema-objects-mysql-5.7.sql"))
        my.load(os.path.join(SAMPLES, "schema-objects-mysql-8.0.sql"))
        return mysql_model(my)


def read_private():
    with MySQL("mysql:8.0", name="sf-baseline", options=["--innodb-strict-mode=OFF"]) as my:
        my.load(os.path.join(PRIVATE, "mysql-baseline.sql"))
        return mysql_model(my)


def main():
    if ("--container" in ARGS) == ("--local" in ARGS):
        print(__doc__)
        return 1
    bad = []
    store = installed("sf-sample-load") if "--container" in ARGS else LocalStore("cortex_service", password("cortex_service"))
    # the writes are SET ROLE cortex_service in the script itself; the checks and the read back sign in as it
    account = AsService(store) if "--container" in ARGS else store
    try:
        load(account, "sample-mysql-8.0", "the repository's MySQL 8.0 sample: every kind of object MySQL 5.7 and 8.0 can hold", read_sample(), bad)
        if os.path.exists(os.path.join(PRIVATE, "mysql-baseline.sql")):
            load(account, "mysql-baseline", "the owner's private MySQL schema, read from a MySQL 8.0 server", read_private(), bad)
        else:
            print("  note  mysql-baseline: the private file is not on this machine, not loaded")
        if "--container" in ARGS:
            seen = store.value("SELECT count(*) FROM cortex.designs", user="cortex_reader")
            ok = seen == ("2" if os.path.exists(os.path.join(PRIVATE, "mysql-baseline.sql")) else "1")
            print(f"  {'pass' if ok else 'FAIL'}  cortex_reader, the account axon signs in as, sees {seen} designs")
            if not ok:
                bad.append("cortex_reader does not see the designs")
    finally:
        if "--container" in ARGS:
            store.__exit__(None, None, None)
    print(f"{'pass' if not bad else 'FAIL'}  the preloaded schemas: {len(bad)} findings")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
