#!/usr/bin/env python3
"""A mirror of the owner's desktop store in a container, and the upgrade proven on it before it runs on the real one
(rule container-before-prod): a PostgreSQL 18 with pgvector, as Homebrew's is; a superuser named dba, as the owner's,
with a password that exists in this container alone; the store installed as dba by the commit whose versions the
owner's store held before its last upgrade (default: main before PR #202, 94f8517; the owner's own store reached them
through earlier installs and upgrades, which tools/local/test_install.py replays from each earlier release); then the
upgrade the owner ran on 2026-12-03 (main at a3ab132)
as dba, which must fail as it did on the desktop (the extensions schema owned by dba); then this checkout's
tools/local/desktop_store_upgrade.py as dba, which must bring the store to the locked dump with no drift, and a
second run, which must change nothing. Each step's output kept; the container and worktrees dropped after.

  python3 tools/local/desktop_mirror_proof.py [--installed-by 94f8517] [--upgraded-by a3ab132] [--keep]

--keep leaves the container running (its name and port printed) to look at by hand.
"""
import os
import secrets
import socket
import subprocess
import sys
import tempfile
import time

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
sys.path.insert(0, os.path.dirname(HERE))
from sf.store_container import IMAGE, docker  # noqa: E402


def arg(name, default):
    a = sys.argv[1:]
    return a[a.index(name) + 1] if name in a and a.index(name) + 1 < len(a) else default


def free_port():
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        return str(s.getsockname()[1])


def main():
    installed_by, upgraded_by = arg("--installed-by", "94f8517"), arg("--upgraded-by", "a3ab132")
    name, port, root_pw, dba_pw = f"sf-desktop-mirror-{os.getpid()}", free_port(), secrets.token_urlsafe(24), secrets.token_urlsafe(24)
    bad = []

    def check(ok, what, out=""):
        print(f"  {'pass' if ok else 'FAIL'}  {what}")
        if not ok:
            print("    " + out.strip()[-2500:].replace("\n", "\n    "))
            bad.append(what)

    r = docker("run", "-d", "--name", name, "-p", f"127.0.0.1:{port}:5432", "-e", f"POSTGRES_PASSWORD={root_pw}", IMAGE)
    if r.returncode:
        raise SystemExit(f"docker run: {r.stderr.strip()}")
    trees = []
    try:
        for _ in range(240):
            logs = docker("logs", name)
            if "PostgreSQL init process complete" in logs.stdout + logs.stderr and docker("exec", name, "pg_isready", "-U", "postgres").returncode == 0:
                break
            time.sleep(0.25)
        time.sleep(1)
        # the owner's superuser, by the same name
        docker("exec", "-i", name, "psql", "-U", "postgres", "-v", "ON_ERROR_STOP=1", stdin=f"CREATE ROLE dba SUPERUSER LOGIN PASSWORD '{dba_pw}';")
        print(f"mirror: {IMAGE} on 127.0.0.1:{port}, superuser dba (a password of this container alone)")
        with tempfile.TemporaryDirectory() as tmp:
            accounts = os.path.join(tmp, "local-accounts.env")
            env = dict({k: v for k, v in os.environ.items() if k not in ("SF_CONFIRM", "SF_ROOT_PASSWORD", "PGPASSWORD")}, SF_ROOT_PASSWORD=dba_pw)

            def at(commit):
                tree = os.path.join(tmp, f"tree-{commit}")
                r = subprocess.run(["git", "worktree", "add", "--detach", tree, commit], cwd=ROOT, capture_output=True, text=True)
                if r.returncode:
                    raise SystemExit(f"git worktree add {commit}: {r.stderr.strip()}")
                trees.append(tree)
                return tree

            def installer(tree, *extra):
                return subprocess.run([sys.executable, os.path.join(tree, "tools", "local", "schema_forge_install.py"), "--host", "127.0.0.1", "--port", port,
                                       "--user", "dba", "--accounts-file", accounts, *extra], capture_output=True, text=True, env=env)

            # 1: the store as the owner's was installed, by that commit, as dba
            out = installer(at(installed_by))
            last = (out.stdout.strip().splitlines() or ["(nothing)"])[-1]
            check(out.returncode == 0 and last.startswith("pass"), f"1. the store installed by {installed_by}, as dba: {last}", out.stdout + out.stderr)
            # 2: the upgrade the owner ran, by that commit, as dba: it fails as it failed on the desktop
            out = installer(at(upgraded_by), "--upgrade")
            said = out.stdout + out.stderr
            check(out.returncode != 0 and "Name: extensions; Type: SCHEMA; Schema: -; Owner: dba" in said,
                  f"2. the upgrade by {upgraded_by}, as dba, fails as it did on the desktop: the extensions schema owned by dba", said)
            # 3: this checkout's command, as the owner runs it, as dba: the locked dump, no drift
            cmd = [sys.executable, os.path.join(HERE, "desktop_store_upgrade.py"), "--host", "127.0.0.1", "--port", port, "--user", "dba",
                   "--accounts-file", accounts, "--any-branch"]
            out = subprocess.run(cmd, capture_output=True, text=True, env=env)
            last = (out.stdout.strip().splitlines() or ["(nothing)"])[-1]
            check(out.returncode == 0 and last.startswith("pass  the desktop store"),
                  f"3. this checkout's tools/local/desktop_store_upgrade.py, as dba: {last}", out.stdout + out.stderr)
            # 4: once more: nothing left to do, still no drift
            out = subprocess.run(cmd, capture_output=True, text=True, env=env)
            last = (out.stdout.strip().splitlines() or ["(nothing)"])[-1]
            check(out.returncode == 0 and "nothing to do" in out.stdout and last.startswith("pass  the desktop store"),
                  f"4. run again: nothing left to upgrade, no drift: {last}", out.stdout + out.stderr)
    finally:
        for tree in trees:
            subprocess.run(["git", "worktree", "remove", "--force", tree], cwd=ROOT, capture_output=True)
        # the temporary folder holding them is gone by now, so git still lists them: prune leaves no entry behind
        subprocess.run(["git", "worktree", "prune"], cwd=ROOT, capture_output=True)
        left = subprocess.run(["git", "worktree", "list"], cwd=ROOT, capture_output=True, text=True).stdout
        if any(t in left for t in trees):
            print("FAIL  worktrees left behind: " + ", ".join(t for t in trees if t in left))
            bad.append("worktrees left behind")
        if "--keep" in sys.argv[1:]:
            print(f"kept: container {name} on 127.0.0.1:{port}")
        else:
            docker("rm", "-f", "-v", name)
    print(f"{'pass' if not bad else 'FAIL'}  the desktop mirror: {len(bad)} findings")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
