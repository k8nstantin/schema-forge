#!/usr/bin/env python3
"""The installed store compared with the repository (decision schema-dump: the database always matches the repo):
pg_dump --schema-only of a live schema_forge, normalised as the lock normalises its own, against
schema/dump/schema_forge.sql, the dump CI builds from the repository's files. Every difference is printed whole,
never cut; nothing is repaired. It also names the version of each owner the store records against the repository's
owner.toml. Read only.

By default it speaks to the desktop store over its local socket as the macOS account (trust, no password; see the
local PostgreSQL setup); --host and --port reach another server, --user names the account (its password from
PGPASSWORD or a prompt).

  python3 tools/local/store_drift_check.py [--socket /tmp] [--host H --port P] [--user U] [--db schema_forge]
"""
import getpass
import os
import shutil
import subprocess
import sys
import tomllib

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.dirname(HERE))
from installed_schema_lock import KEPT, compare  # noqa: E402
from sf.owner_install_sql import ROOT  # noqa: E402
from sf.plugin_installer import package, plugin_folders  # noqa: E402

ARGS = sys.argv[1:]


def arg(name, default):
    return ARGS[ARGS.index(name) + 1] if name in ARGS else default


PSQL = os.environ.get("PSQL") or shutil.which("psql") or "/opt/homebrew/opt/postgresql@18/bin/psql"
PG_DUMP = os.environ.get("PG_DUMP") or os.path.join(os.path.dirname(PSQL), "pg_dump")
DB = arg("--db", "schema_forge")


def connection():
    """The connection arguments and environment: the local socket by default, else host and port with a password."""
    env = dict(os.environ)
    if "--host" in ARGS:
        args = ["-h", arg("--host", "127.0.0.1"), "-p", arg("--port", "5432")]
        if "PGPASSWORD" not in env:
            env["PGPASSWORD"] = getpass.getpass(f"password of {arg('--user', 'dba')}: ")
    else:
        args = ["-h", arg("--socket", "/tmp"), "-p", arg("--port", "5432")]
    if "--user" in ARGS:
        args += ["-U", arg("--user", "")]
    return args, env


def main():
    args, env = connection()
    r = subprocess.run([PSQL, *args, "-d", DB, "-XAtq", "-c", "SELECT id || ' ' || version FROM cortex.plugins ORDER BY id"],
                       capture_output=True, text=True, env=env)
    if r.returncode:
        print(f"FAIL  cannot read {DB}: {r.stderr.strip()[:400]}")
        return 1
    held = dict(line.split() for line in r.stdout.split("\n") if line.strip())
    wanted = {"cortex": tomllib.load(open(os.path.join(ROOT, "schema", "cortex", "owner.toml"), "rb"))["version"]}
    wanted.update({package(f)[0]["id"]: package(f)[0].get("version", 1) for f in plugin_folders()})
    bad = []
    for owner in sorted(set(held) | set(wanted)):
        line = f"{owner}: the store {held.get(owner, 'lacks it')}, the repository {wanted.get(owner, 'lacks it')}"
        same = str(held.get(owner)) == str(wanted.get(owner))
        print(f"  {'pass' if same else 'FAIL'}  version of {line}")
        if not same:
            bad.append(f"version of {line}")
    d = subprocess.run([PG_DUMP, *args, "--schema-only", DB], capture_output=True, text=True, env=env)
    if d.returncode:
        print(f"FAIL  pg_dump: {d.stderr.strip()[:400]}")
        return 1
    diff = compare(d.stdout)
    print(f"  {'pass' if not diff else 'FAIL'}  the store's schema is {os.path.relpath(KEPT, ROOT)}" + ("" if not diff else f": it differs\n{diff}"))
    if diff:
        bad.append("the store's schema differs from the repository's")
    print(f"{'pass' if not bad else 'FAIL'}  store drift: {len(bad)} findings")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
