#!/usr/bin/env python3
"""Builds and checks the app: the Rust server (cargo build, clippy with warnings failing, the tests) and the UI
(npm ci, then its build), each step's output printed whole and its exit code read on its own. The build session runs
tools alone; this is the one way the app is built.

  python3 tools/app/app_build.py [--server] [--ui] [--update-lock]      (both when neither is named; --update-lock
                                                                          rewrites ui/package-lock.json after a package changed)
"""
import os
import shutil
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
ARGS = sys.argv[1:]


def run(what, cmd, cwd):
    print(f"== {what}: {' '.join(cmd)}", flush=True)
    r = subprocess.run(cmd, cwd=cwd)
    print(f"  {'pass' if r.returncode == 0 else 'FAIL'}  {what} (exit {r.returncode})", flush=True)
    return r.returncode == 0


def main():
    both = not ({"--server", "--ui"} & set(ARGS))
    ok = True
    if both or "--server" in ARGS:
        cargo = shutil.which("cargo") or os.path.expanduser("~/.cargo/bin/cargo")
        ok &= run("the server builds", [cargo, "build", "--workspace"], ROOT)
        ok &= run("clippy, warnings failing", [cargo, "clippy", "--workspace", "--", "-D", "warnings"], ROOT)
        ok &= run("the server's tests", [cargo, "test", "--workspace"], ROOT)
    if both or "--ui" in ARGS:
        npm = shutil.which("npm")
        ui = os.path.join(ROOT, "ui")
        if not os.path.exists(os.path.join(ui, "package.json")):
            print("  FAIL  ui/package.json is missing")
            return 1
        # npm ci installs exactly the lock; --update-lock (after a package is added or changed) rewrites it with install
        fresh = "--update-lock" in ARGS or not os.path.exists(os.path.join(ui, "package-lock.json"))
        ok &= run("the UI's packages", [npm, "install" if fresh else "ci"], ui)
        ok &= run("the UI builds", [npm, "run", "build"], ui)
    print(f"{'pass' if ok else 'FAIL'}  the app's build")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
