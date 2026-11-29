#!/usr/bin/env python3
"""The installed store compared with the repository, every object one by one (decision schema-dump: the database
always matches the repository). Read only; nothing is repaired.

  1. versions: each owner's version in cortex.plugins against the repository's owner.toml
  2. every object: schema/dump/store_inventory.sql run on the live store (every role, schema, table, column,
     constraint, index, function, trigger, policy, type, privilege and comment, and the rows the repository writes:
     plugins, plugin tables, engines, versions, flavors, kinds, migrations with their checksums), compared object by
     object with schema/dump/schema_forge_inventory.tsv, the same query on the store CI builds from the repository
  3. the whole schema: pg_dump --schema-only, normalised as the lock normalises its own, against
     schema/dump/schema_forge.sql, every difference printed

It writes a log to review: when, which server, which commit of the repository, then every object with its verdict
(same, differs, missing from the store, extra in the store) and its detail, both sides where they differ, and a count
per kind. The terminal shows the counts and every object that is not the same.

  python3 tools/local/store_drift_check.py [--host H] [--port P] [--user U] [--db schema_forge] [--log FILE]

With --host it signs in over TCP (the password from PGPASSWORD or a prompt); without, over the local socket
(--socket, /tmp by default). The log goes to ~/schema-forge-lab-private/store-drift/ unless --log names a file.
"""
import datetime
import getpass
import os
import shutil
import subprocess
import sys
import tomllib
from collections import Counter

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.dirname(HERE))
from installed_schema_lock import KEPT, compare  # noqa: E402
from sf import store_inventory as inventory  # noqa: E402
from sf.owner_install_sql import ROOT  # noqa: E402
from sf.plugin_installer import package, plugin_folders  # noqa: E402

ARGS = sys.argv[1:]


def arg(name, default):
    return ARGS[ARGS.index(name) + 1] if name in ARGS else default


PSQL = os.environ.get("PSQL") or shutil.which("psql") or "/opt/homebrew/opt/postgresql@18/bin/psql"
PG_DUMP = os.environ.get("PG_DUMP") or os.path.join(os.path.dirname(PSQL), "pg_dump")
DB = arg("--db", "schema_forge")


def connection():
    """The connection arguments and environment: TCP with a password when --host is given, else the local socket."""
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


def git(*a):
    return subprocess.run(["git", *a], cwd=ROOT, capture_output=True, text=True).stdout.strip()


def main():
    args, env = connection()
    now = datetime.datetime.now(datetime.timezone.utc)
    log_path = os.path.expanduser(arg("--log", f"~/schema-forge-lab-private/store-drift/store_drift_{now:%Y%m%dT%H%M%SZ}.log"))
    os.makedirs(os.path.dirname(log_path), exist_ok=True)
    where = " ".join(args)
    log = [f"store drift check, {now:%Y-%m-%d %H:%M:%S} UTC",
           f"store:      {DB} at {where}",
           f"repository: {ROOT} at {git('rev-parse', '--short', 'HEAD')} on {git('branch', '--show-current') or 'a detached commit'}"
           + (", with uncommitted changes" if git("status", "--porcelain") else ""),
           ""]
    bad = []

    def psql(sql):
        return subprocess.run([PSQL, *args, "-d", DB, "-XAtq", "-v", "ON_ERROR_STOP=1"], input=sql, capture_output=True, text=True, env=env)

    # 1. versions
    r = psql("SELECT id || ' ' || version FROM cortex.plugins ORDER BY id;")
    if r.returncode:
        print(f"FAIL  cannot read {DB}: {r.stderr.strip()[:400]}")
        return 1
    held = dict(line.split() for line in r.stdout.split("\n") if line.strip())
    wanted = {"cortex": tomllib.load(open(os.path.join(ROOT, "schema", "cortex", "owner.toml"), "rb"))["version"]}
    wanted.update({package(f)[0]["id"]: package(f)[0].get("version", 1) for f in plugin_folders()})
    log.append("== 1. versions: each owner's version in the store against the repository's owner.toml")
    for owner in sorted(set(held) | set(wanted)):
        same = str(held.get(owner)) == str(wanted.get(owner))
        line = f"{'same   ' if same else 'DIFFERS'}  {owner}: the store {held.get(owner, '(none)')}, the repository {wanted.get(owner, '(none)')}"
        log.append(line)
        print(f"  {'pass' if same else 'FAIL'}  version of {line[9:]}")
        if not same:
            bad.append(f"version of {owner}")

    # 2. every object
    r = psql(inventory.lines_sql())
    if r.returncode:
        print(f"FAIL  the inventory query: {r.stderr.strip()[:400]}")
        return 1
    store, repo = inventory.parse(r.stdout), inventory.kept()
    if repo is None:
        print(f"FAIL  {os.path.relpath(inventory.KEPT, ROOT)} is missing")
        return 1
    verdicts = inventory.compare(store, repo)
    counts = {}
    log += ["", f"== 2. every object, one by one: the store against {os.path.relpath(inventory.KEPT, ROOT)}"]
    for verdict, kind, name, s, rp in verdicts:
        counts.setdefault(kind, Counter())[verdict] += 1
        label = {"same": "same   ", "differs": "DIFFERS", "missing": "MISSING", "extra": "EXTRA  "}[verdict]
        if verdict == "same":
            log.append(f"{label}  {kind} {name}: {s}")
            continue
        log.append(f"{label}  {kind} {name}")
        if rp is not None:
            log.append(f"           repository: {rp}")
        if s is not None:
            log.append(f"           store:      {s}")
        print(f"  FAIL  {verdict} {kind} {name}")
        if rp is not None:
            print(f"          repository: {rp[:400]}")
        if s is not None:
            print(f"          store:      {s[:400]}")
    log += ["", "== counts per kind: checked, same, differs, missing from the store, extra in the store"]
    for kind in sorted(counts):
        c = counts[kind]
        log.append(f"  {kind:18} {sum(c.values()):5} checked {c['same']:5} same {c['differs']:3} differ {c['missing']:3} missing {c['extra']:3} extra")
    total = Counter()
    for c in counts.values():
        total.update(c)
    off = total["differs"] + total["missing"] + total["extra"]
    summary = f"{sum(total.values())} objects of {len(counts)} kinds checked: {total['same']} the same, {total['differs']} differ, {total['missing']} missing, {total['extra']} extra"
    log.append(f"  {summary}")
    print(f"  {'pass' if not off else 'FAIL'}  every object: {summary}")
    if off:
        bad.append(f"{off} objects not as the repository has them")

    # 3. the whole schema
    d = subprocess.run([PG_DUMP, *args, "--schema-only", DB], capture_output=True, text=True, env=env)
    if d.returncode:
        print(f"FAIL  pg_dump: {d.stderr.strip()[:400]}")
        return 1
    diff = compare(d.stdout)
    log += ["", f"== 3. the whole schema: pg_dump --schema-only against {os.path.relpath(KEPT, ROOT)}", "same" if not diff else diff]
    print(f"  {'pass' if not diff else 'FAIL'}  the whole schema is {os.path.relpath(KEPT, ROOT)}" + ("" if not diff else f": it differs\n{diff}"))
    if diff:
        bad.append("the store's schema differs from the repository's")

    log += ["", f"{'pass' if not bad else 'FAIL'}  store drift: {len(bad)} findings"] + [f"  FAIL  {b}" for b in bad]
    with open(log_path, "w", encoding="utf-8") as f:
        f.write("\n".join(log) + "\n")
    print(f"  the log, every object: {log_path}")
    print(f"{'pass' if not bad else 'FAIL'}  store drift: {len(bad)} findings")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
