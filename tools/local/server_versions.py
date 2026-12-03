#!/usr/bin/env python3
"""The versions a store's server runs, read without signing in: the owner's local PostgreSQL (Homebrew's binaries and
the pgvector files beside them) and the container image the copies are made from (tools/sf/store_container.py IMAGE),
so the copies run the exact same versions as the local store (the owner, 2026-12-03).

  python3 tools/local/server_versions.py [--image IMAGE]
"""
import glob
import os
import re
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.dirname(HERE))
from sf.store_container import IMAGE, docker  # noqa: E402

BREW = "/opt/homebrew/opt/postgresql@18"


def arg(name, default):
    a = sys.argv[1:]
    return a[a.index(name) + 1] if name in a and a.index(name) + 1 < len(a) else default


def control_version(text):
    m = re.search(r"default_version\s*=\s*'([^']+)'", text)
    return m.group(1) if m else "-"


def local():
    server = subprocess.run([f"{BREW}/bin/postgres", "--version"], capture_output=True, text=True).stdout.strip()
    sharedir = subprocess.run([f"{BREW}/bin/pg_config", "--sharedir"], capture_output=True, text=True).stdout.strip()
    controls = glob.glob(os.path.join(sharedir, "extension", "vector.control")) + glob.glob("/opt/homebrew/share/postgresql@18/extension/vector.control")
    vector = control_version(open(controls[0]).read()) if controls else "not installed"
    return server, vector, controls[0] if controls else "-"


def image(name):
    server = docker("run", "--rm", "--entrypoint", "postgres", name, "--version").stdout.strip()
    vector = docker("run", "--rm", "--entrypoint", "sh", name, "-c", "cat $(pg_config --sharedir)/extension/vector.control").stdout
    return server, control_version(vector)


def main():
    name = arg("--image", IMAGE)
    l_server, l_vector, where = local()
    i_server, i_vector = image(name)
    print(f"  local:     {l_server or '(no postgres binary at ' + BREW + ')'}; pgvector {l_vector} ({where})")
    print(f"  container: {i_server}; pgvector {i_vector} ({name})")
    ver = lambda s: (re.search(r"(\d+\.\d+)", s) or [None, s])[1] if s else s
    same = ver(l_server) == ver(i_server) and l_vector == i_vector
    print(f"{'pass' if same else 'FAIL'}  the container's versions are the local store's"
          + ("" if same else f": PostgreSQL {ver(l_server)} vs {ver(i_server)}, pgvector {l_vector} vs {i_vector}"))
    return 0 if same else 1


if __name__ == "__main__":
    sys.exit(main())
