#!/usr/bin/env python3
"""Whether a container's server can be made the owner's local store's in every way that can be set, read without
signing in: from the local install's own files (Homebrew's binaries, its extension files, the data folder's
postgresql.conf and postgresql.auto.conf) and from the image the copies are made from (tools/sf/store_container.py
IMAGE). Run before the owner's first copy, and whenever Homebrew or the image changes.

  1. versions: PostgreSQL and pgvector, the same on both
  2. extensions: every extension the schema uses (schema/extensions) available on both at the same version; every
     other extension each side has, listed by name (packaging of the system, named in every comparison)
  3. settings: every setting the local configuration files set, set on a fresh container of the image as the copy sets
     it (ALTER SYSTEM), the server restarted, and read back: each taken, each with the local value

  python3 tools/local/server_match_check.py [--image IMAGE] [--data DIR]
"""
import glob
import os
import re
import secrets
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
sys.path.insert(0, os.path.dirname(HERE))
from sf.store_container import IMAGE, docker  # noqa: E402

BREW = "/opt/homebrew/opt/postgresql@18"
ARGS = sys.argv[1:]


def arg(name, default):
    return ARGS[ARGS.index(name) + 1] if name in ARGS and ARGS.index(name) + 1 < len(ARGS) else default


def control_version(text):
    m = re.search(r"default_version\s*=\s*'([^']+)'", text)
    return m.group(1) if m else "-"


def local_extensions():
    sharedir = subprocess.run([f"{BREW}/bin/pg_config", "--sharedir"], capture_output=True, text=True).stdout.strip()
    out = {}
    for d in {os.path.join(sharedir, "extension"), "/opt/homebrew/share/postgresql@18/extension"}:
        for f in glob.glob(os.path.join(d, "*.control")):
            out[os.path.basename(f)[:-8]] = control_version(open(f).read())
    return out


def image_extensions(image):
    sharedir = docker("run", "--rm", "--entrypoint", "pg_config", image, "--sharedir").stdout.strip()
    names = [n for n in docker("run", "--rm", "--entrypoint", "ls", image, f"{sharedir}/extension").stdout.split() if n.endswith(".control")]
    texts = docker("run", "--rm", "--entrypoint", "cat", image, *[f"{sharedir}/extension/{n}" for n in names]).stdout
    # cat joins the files: each starts with its comment line naming the extension, so versions are read in order
    versions = re.findall(r"default_version\s*=\s*'([^']+)'", texts)
    return {n[:-8]: (versions[i] if i < len(versions) else "-") for i, n in enumerate(sorted(names))}


def local_settings(data):
    """Every setting the local configuration files set (postgresql.conf, then postgresql.auto.conf over it)."""
    out = {}
    for name in ("postgresql.conf", "postgresql.auto.conf"):
        path = os.path.join(data, name)
        if not os.path.exists(path):
            continue
        for line in open(path, encoding="utf-8"):
            m = re.match(r"^\s*([a-z_.]+)\s*=\s*('(?:[^']|'')*'|[^#\s]+)", line)
            if m:
                out[m.group(1)] = m.group(2).strip("'").replace("''", "'")
    return out


def try_settings(image, settings):
    """{name: (taken, value read back)} on a fresh container of the image: each set with ALTER SYSTEM as the copy sets
    it, the server restarted."""
    name = f"sf-server-match-{os.getpid()}"
    docker("run", "-d", "--name", name, "-e", f"POSTGRES_PASSWORD={secrets.token_urlsafe(16)}", "-e", "POSTGRES_INITDB_ARGS=--locale=C --encoding=UTF8", image)
    try:
        def ready():
            logs = docker("logs", name)
            return "PostgreSQL init process complete" in logs.stdout + logs.stderr and \
                docker("exec", name, "psql", "-U", "postgres", "-Atc", "SELECT 1").stdout.strip() == "1"
        for _ in range(480):
            if ready():
                break
            time.sleep(0.25)
        refused = {}
        for k, v in settings.items():
            r = docker("exec", "-i", name, "psql", "-U", "postgres", "-v", "ON_ERROR_STOP=1", "-q", stdin=f"ALTER SYSTEM SET \"{k}\" TO '{v.replace(chr(39), chr(39) * 2)}';")
            if r.returncode:
                refused[k] = r.stderr.strip().splitlines()[0] if r.stderr.strip() else "refused"
        docker("restart", name)
        for _ in range(480):
            if docker("exec", name, "psql", "-U", "postgres", "-Atc", "SELECT 1").stdout.strip() == "1":
                break
            time.sleep(0.25)
        out = {}
        for k in settings:
            shown = docker("exec", name, "psql", "-U", "postgres", "-Atc", f"SHOW \"{k}\"").stdout.strip()
            out[k] = (k not in refused, refused.get(k, shown))
        return out
    finally:
        docker("rm", "-f", "-v", name)


# the strings every comparison sorts to prove two servers sort alike (tools/local/schema_update.py SERVER_SQL)
PROBE = ("=U/a", "a=UC/a", "_x", "X", "x", "a_b", "ab", "a-c", "B", "é", "e", "1", "Z", "z")
# the collations a copy's server can be made with, as initdb arguments and the collation that names each in SQL
CANDIDATES = [("icu en-US", "--locale-provider=icu --icu-locale=en-US --locale=en_US.UTF-8", "en-US-x-icu"),
              ("libc en_US.UTF-8", "--locale=en_US.UTF-8", "en_US.utf8"), ("libc C", "--locale=C", "C")]


def sortings(image):
    """{candidate: the probe sorted under it}, on one container of the image."""
    name = f"sf-server-sorts-{os.getpid()}"
    docker("run", "-d", "--name", name, "-e", f"POSTGRES_PASSWORD={secrets.token_urlsafe(16)}", image)
    try:
        for _ in range(480):
            logs = docker("logs", name)
            if "PostgreSQL init process complete" in logs.stdout + logs.stderr and \
                    docker("exec", name, "psql", "-U", "postgres", "-Atc", "SELECT 1").stdout.strip() == "1":
                break
            time.sleep(0.25)
        values = ", ".join(f"('{s}')" for s in PROBE)
        out = {"initdb's default databases": docker("exec", "-i", name, "psql", "-U", "postgres", "-At", stdin=
               "SELECT string_agg(datname || ' owned by ' || datdba::regrole::text || ', grants ' || coalesce(datacl::text, 'unset'), '; ' ORDER BY datname) "
               "FROM pg_database WHERE datname IN ('postgres', 'template0', 'template1');").stdout.strip()}
        for label, _, coll in CANDIDATES:
            q = f"SELECT string_agg(s, ' ' ORDER BY s COLLATE \"{coll}\") FROM (VALUES {values}) v(s);"
            out[label] = docker("exec", "-i", name, "psql", "-U", "postgres", "-At", stdin=q).stdout.strip()
        return out
    finally:
        docker("rm", "-f", "-v", name)


def same_value(local, shown):
    """A setting's local text against the server's SHOW, alike when they name one value (128MB and 128MB, iso, mdy
    and ISO, MDY)."""
    return local.replace(" ", "").lower() == shown.replace(" ", "").lower()


def main():
    image, data = arg("--image", IMAGE), arg("--data", "/opt/homebrew/var/postgresql@18")
    bad = []
    l_server = subprocess.run([f"{BREW}/bin/postgres", "--version"], capture_output=True, text=True).stdout.strip()
    i_server = docker("run", "--rm", "--entrypoint", "postgres", image, "--version").stdout.strip()
    ver = lambda s: (re.search(r"(\d+\.\d+)", s) or [None, s])[1]
    ok = ver(l_server) == ver(i_server)
    print(f"  {'pass' if ok else 'FAIL'}  1. PostgreSQL: local {l_server}; container {i_server}")
    if not ok:
        bad.append("PostgreSQL versions differ")
    local, img = local_extensions(), image_extensions(image)
    used = sorted(f[:-4] for f in os.listdir(os.path.join(ROOT, "schema", "extensions")) if f.endswith(".sql") and f != "schema.sql")
    for e in used:
        ok = e in local and e in img and local[e] == img[e]
        print(f"  {'pass' if ok else 'FAIL'}  2. {e}, which the schema uses: local {local.get(e, 'none')}, container {img.get(e, 'none')}")
        if not ok:
            bad.append(f"extension {e} differs")
    only_local, only_image = sorted(set(local) - set(img)), sorted(set(img) - set(local))
    print(f"     every other extension: {len(local)} local, {len(img)} in the container; only local: {', '.join(only_local) or 'none'}; "
          f"only in the container: {', '.join(only_image) or 'none'} (the system's packaging, named in every comparison)")
    settings = local_settings(data)
    if not settings:
        bad.append(f"no configuration read from {data}")
    for k, (taken, shown) in try_settings(image, settings).items():
        ok = taken and same_value(settings[k], shown)
        print(f"  {'pass' if ok else 'FAIL'}  3. {k} = {settings[k]}: {'taken, the container reads ' + shown if taken else 'refused: ' + shown}")
        if not ok:
            bad.append(f"setting {k}")
    for label, line in sortings(image).items():
        print(f"     4. the probe sorted by the image under {label}: {line}")
    print(f"{'pass' if not bad else 'FAIL'}  the container's server can be made the local one's: {len(bad)} findings")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
