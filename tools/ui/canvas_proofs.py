#!/usr/bin/env python3
"""The canvas's proofs in a browser (task SF-158, step 8):

  1. the canvas built and checked (tools/ui/canvas_build.py), then schema-forge built for release, the canvas in it
  2. a store: PostgreSQL 18 in a container, schema_forge installed, every service account with its own password
  3. a MySQL 8.0 server with the samples loaded (tools/mysql/samples), imported into the design `samples`
  4. a second MySQL 8.0 server with a generated schema of 2,608 objects (tables with columns, keys, foreign keys and
     indexes, views reading them, routines and triggers, the same every run, as tools/app/mysql_round_trip.py
     --generated makes it), imported into the design `generated`
  5. schema-forge serve on a free port
  6. every Playwright test in canvas/tests, in Chromium

--private FILE loads the owner's private schema into the second server instead of the generated one, for the speed
proofs: counts only are printed, never a name. --keep leaves the store, the servers and the canvas running after the
tests, until the tool is stopped, and prints the canvas's address, so the canvas can be used by hand.

  python3 tools/ui/canvas_proofs.py [--private FILE] [--keep]
"""
import os
import secrets
import subprocess
import sys
import tempfile
import time

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
TOOLS = os.path.dirname(HERE)
sys.path.insert(0, TOOLS)
sys.path.insert(0, os.path.join(TOOLS, "app"))
from mysql_round_trip import Published, generated, samples  # noqa: E402
from sf.plugin_installer import install_all, package, plugin_folders  # noqa: E402
from sf.store_container import Store  # noqa: E402

ARGS = sys.argv[1:]
PRIVATE = ARGS[ARGS.index("--private") + 1] if "--private" in ARGS else None
KEEP = "--keep" in ARGS
BINARY = os.path.join(ROOT, "target", "release", "schema-forge")
CANVAS = os.path.join(ROOT, "canvas")
CORTEX = ("cortex_service", "cortex_agent", "cortex_reader")
GENERATED_OBJECTS = 2608


def step(label, cmd, cwd=ROOT, env=None):
    print(f"== {label}: {' '.join(cmd)}", flush=True)
    start = time.monotonic()
    r = subprocess.run(cmd, cwd=cwd, env=dict(os.environ, **(env or {})))
    print(f"  {'pass' if r.returncode == 0 else 'FAIL'}  {label} ({time.monotonic() - start:.1f} s)", flush=True)
    return r.returncode == 0


def importing(store_args, url, name):
    start = time.monotonic()
    r = subprocess.run([BINARY, "import", "--engine", "mysql", "--source", url, "--design", name, *store_args],
                       cwd=ROOT, capture_output=True, text=True)
    took = time.monotonic() - start
    if r.returncode:
        print(f"FAIL  import {name}: {(r.stdout + r.stderr).strip()[-1500:] if not (PRIVATE and name == 'generated') else 'exit ' + str(r.returncode)}")
        return False
    print(f"  pass  imported {name} in {took:.1f} s", flush=True)
    return True


def main():
    if not step("the canvas", [sys.executable, os.path.join(HERE, "canvas_build.py")]):
        return 1
    if not step("schema-forge for release, the canvas in it", ["cargo", "build", "--release", "--locked", "--bin", "schema-forge"]):
        return 1
    # a CI runner also needs the libraries Chromium runs on
    deps = ["--with-deps"] if os.environ.get("CI") else []
    if not step("Chromium for Playwright", ["npx", "--no-install", "playwright", "install", *deps, "chromium"], cwd=CANVAS):
        return 1
    plugins = [package(f)[0]["namespace"] for f in plugin_folders()]
    accounts = list(CORTEX) + [f"{ns}_service" for ns in plugins]
    passwords = {a: secrets.token_urlsafe(24) for a in accounts}
    folder = tempfile.mkdtemp(prefix="sf-canvas-")
    store = Store("sf-canvas-store", published=True).__enter__()
    servers, serve = [], None
    try:
        store.sql("".join(f"ALTER ROLE {a} PASSWORD '{passwords[a]}';\n" for a in CORTEX), db="postgres")
        install_all(store, passwords)
        accounts_file = os.path.join(folder, "accounts.env")
        fd = os.open(accounts_file, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
        with os.fdopen(fd, "w") as f:
            f.write("".join(f"{a.upper()}_PASSWORD={p}\n" for a, p in passwords.items()))
        store_args = ["--host", "127.0.0.1", "--port", store.port, "--accounts-file", accounts_file]
        print(f"  pass  a store on 127.0.0.1:{store.port}: the cortex and {', '.join(plugins)}", flush=True)

        a = Published("mysql:8.0", name="sf-canvas-samples").__enter__()
        servers.append(a)
        for f in samples():
            a.load(f)
        if not importing(store_args, f"mysql://root@127.0.0.1:{a.port}", "samples"):
            return 1
        # the owner's private schema loads on 8.0 as the MySQL proofs load it, strict mode off
        b = Published("mysql:8.0", name="sf-canvas-generated", options=["--innodb-strict-mode=OFF"] if PRIVATE else []).__enter__()
        servers.append(b)
        if PRIVATE:
            b.load(PRIVATE)
        else:
            path = os.path.join(folder, "generated.sql")
            with open(path, "w", encoding="utf-8") as f:
                f.write(generated(GENERATED_OBJECTS))
            b.load(path)
        if not importing(store_args, f"mysql://root@127.0.0.1:{b.port}", "generated"):
            return 1
        ids = {n: store.value(f"SELECT id FROM cortex.designs WHERE name = '{n}'") for n in ("samples", "generated")}
        objects = store.value(f"SELECT count(*) FROM cortex.objects WHERE design = '{ids['generated']}'")
        print(f"  the second design holds {objects} objects", flush=True)

        serve = subprocess.Popen([BINARY, "serve", "--port", "0", "--no-open", "--store-port", store.port,
                                  "--accounts-file", accounts_file],
                                 cwd=ROOT, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        address = None
        deadline = time.monotonic() + 60
        while time.monotonic() < deadline and serve.stdout is not None:
            line = serve.stdout.readline()
            if not line:
                break
            if "open http://" in line:
                address = line.strip().split("open ", 1)[1]
                break
        if not address:
            print("FAIL  schema-forge serve printed no address")
            return 1
        # the address as printed, with no token in it (decision local-origin, as revised)
        if "#" in address:
            print(f"FAIL  schema-forge serve printed an address with a fragment: {address}")
            return 1
        base = address.rstrip("/")
        print(f"  pass  schema-forge serve at {base}", flush=True)
        env = {"SF_CANVAS_BASE": base, "SF_CANVAS_SAMPLES": ids["samples"], "SF_CANVAS_GENERATED": ids["generated"]}
        passed = step("the canvas in a browser", ["npx", "--no-install", "playwright", "test"], cwd=CANVAS, env=env)
        if KEEP:
            # kept until the tool is stopped (Ctrl-C, or the process ended), so the canvas can be used by hand
            print(f"  kept: open {address}", flush=True)
            try:
                while serve.poll() is None:
                    time.sleep(1)
            except KeyboardInterrupt:
                pass
        print(f"{'pass' if passed else 'FAIL'}  canvas proofs")
        return 0 if passed else 1
    finally:
        if serve is not None:
            serve.terminate()
        for s in servers:
            s.__exit__()
        store.__exit__(None, None, None)


if __name__ == "__main__":
    sys.exit(main())
