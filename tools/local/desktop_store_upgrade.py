#!/usr/bin/env python3
"""Brings the owner's desktop store (PostgreSQL 18 on 127.0.0.1:5432, superuser dba) to the repository's versions after
a merge, and proves it: the dba password asked once, never stored or printed; then
  1. tools/local/schema_forge_install.py --upgrade: refuses before anything changes when the server lacks an extension
     the schema needs (pgvector), or an applied migration's file changed; else every cortex migration, every plugin the
     store lacks plugged in (a new service account's password appended to the accounts file), every plugin migration,
     then locked in: its dump compared whole with a fresh install's;
  2. tools/local/store_drift_check.py: the store against the repository, object by object, its log kept.
It stops at the first step that fails, saying which. Run from main, after the merge, as the owner (container proofs
first: tools/local/test_install.py upgrades a store installed by main's own commit, rule container-before-prod).

  python3 tools/local/desktop_store_upgrade.py [--host 127.0.0.1] [--port 5432] [--user dba]
      [--accounts-file ~/schema-forge-lab-private/local-accounts.env] [--log FILE]
"""
import getpass
import os
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))


def arg(name, default):
    a = sys.argv[1:]
    return a[a.index(name) + 1] if name in a and a.index(name) + 1 < len(a) else default


def main():
    if "--help" in sys.argv[1:]:
        print(__doc__)
        return 0
    host, port, user = arg("--host", "127.0.0.1"), arg("--port", "5432"), arg("--user", "dba")
    accounts = os.path.expanduser(arg("--accounts-file", "~/schema-forge-lab-private/local-accounts.env"))
    branch = subprocess.run(["git", "rev-parse", "--abbrev-ref", "HEAD"], cwd=HERE, capture_output=True, text=True).stdout.strip()
    if branch != "main" and "--any-branch" not in sys.argv[1:]:  # --any-branch: for its proof in tools/local/test_install.py only
        print(f"FAIL  run it from main after the merge; this checkout is on {branch}: nothing changed")
        return 1
    password = os.environ.get("SF_ROOT_PASSWORD") or getpass.getpass(f"password of {user} on {host}:{port}: ")
    env = {k: v for k, v in os.environ.items() if k not in ("SF_ROOT_PASSWORD", "PGPASSWORD")}
    steps = [
        ("upgrade", [sys.executable, os.path.join(HERE, "schema_forge_install.py"), "--upgrade", "--host", host, "--port", port, "--user", user,
                     "--accounts-file", accounts], dict(env, SF_ROOT_PASSWORD=password)),
        ("drift check", [sys.executable, os.path.join(HERE, "store_drift_check.py"), "--host", host, "--port", port, "--user", user]
         + (["--log", arg("--log", "")] if "--log" in sys.argv[1:] else []), dict(env, PGPASSWORD=password)),
    ]
    for name, cmd, step_env in steps:
        print(f"== {name}: {' '.join(os.path.relpath(c, os.getcwd()) if c.endswith('.py') else c for c in cmd[1:])}", flush=True)
        r = subprocess.run(cmd, env=step_env)
        if r.returncode:
            print(f"FAIL  {name} exited {r.returncode}; the steps after it did not run")
            return 1
    print("pass  the desktop store is at the repository's versions, locked in, and shows no drift")
    return 0


if __name__ == "__main__":
    sys.exit(main())
