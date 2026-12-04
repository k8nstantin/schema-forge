#!/usr/bin/env python3
"""Proves axon (crates/axon), SchemaForge's server, on the owner's store, read as cortex_reader with its password from the accounts
file: it starts schema-forge serve on a free port and checks each route answers from the store, then that a request
naming a Host not the server's own is refused before anything is read (decision local-origin), and that no CORS header
is sent. The server is stopped after. Read only: nothing is written to the store.

  python3 tools/app/server_proof.py [--accounts-file ~/schema-forge-lab-private/local-accounts.env]
"""
import http.client
import json
import os
import socket
import subprocess
import sys
import time

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
ARGS = sys.argv[1:]
BIN = os.path.join(ROOT, "target", "debug", "schema-forge")


def arg(name, default):
    return ARGS[ARGS.index(name) + 1] if name in ARGS and ARGS.index(name) + 1 < len(ARGS) else default


def free_port():
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


def get(port, path, host=None):
    c = http.client.HTTPConnection("127.0.0.1", port, timeout=10)
    c.request("GET", path, headers={"Host": host or f"127.0.0.1:{port}"})
    r = c.getresponse()
    body = r.read().decode()
    return r.status, dict(r.getheaders()), body


def main():
    if not os.path.exists(BIN):
        raise SystemExit(f"FAIL  {BIN} is not built: python3 tools/app/app_build.py --server")
    port = free_port()
    env = dict(os.environ, SF_ACCOUNTS_FILE=os.path.expanduser(arg("--accounts-file", "~/schema-forge-lab-private/local-accounts.env")))
    env.pop("SF_STORE_PASSWORD", None)
    proc = subprocess.Popen([BIN, "serve", "--port", str(port)], env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    bad = []

    def check(ok, what, detail=""):
        print(f"  {'pass' if ok else 'FAIL'}  {what}" + ("" if ok else f": {detail[:600]}"), flush=True)
        if not ok:
            bad.append(what)

    try:
        for _ in range(100):
            try:
                get(port, "/api/health")
                break
            except OSError:
                if proc.poll() is not None:
                    raise SystemExit(f"FAIL  axon stopped: {proc.stdout.read()}")
                time.sleep(0.1)
        status, headers, body = get(port, "/api/health")
        h = json.loads(body) if status == 200 else {}
        check(status == 200 and h.get("signed_in_as") == "cortex_reader", f"/api/health: the store, signed in as {h.get('signed_in_as')}", body)
        status, _, body = get(port, "/api/engines")
        engines = json.loads(body) if status == 200 else []
        check(status == 200 and engines and all(e["versions"] and e["flavors"] and e["kinds"] for e in engines),
              f"/api/engines: {len(engines)} engines from the store, each with its versions, flavours and kinds "
              f"({', '.join(e['name'] + ' ' + str(len(e['versions'])) + ' versions ' + str(len(e['kinds'])) + ' kinds' for e in engines)})", body)
        status, _, body = get(port, "/api/designs")
        designs = json.loads(body) if status == 200 else None
        fields = {"id", "name", "engine", "version", "flavor", "objects", "kinds", "namespaces", "foreign_keys", "first_turn"}
        check(status == 200 and isinstance(designs, list) and all(fields <= set(d) for d in designs),
              f"/api/designs: {len(designs or [])} designs, each with its kinds, namespaces and foreign keys counted "
              f"({', '.join(str(d['objects']) + ' objects' for d in designs or [])})", body)
        for d in designs or []:
            status, _, body = get(port, f"/api/designs/{d['id']}/objects")
            objs = json.loads(body) if status == 200 else []
            check(status == 200 and len(objs) == d["objects"], f"/api/designs/<id>/objects: {d['name']} opened, {len(objs)} objects, as /api/designs counts", body)
        status, _, body = get(port, "/api/designs/00000000-0000-7000-8000-000000000000/objects")
        check(status == 404, "a design that does not exist answers 404", f"{status} {body}")
        status, _, body = get(port, "/api/designs/nope/objects")
        check(status == 400, "an id that is not a UUID answers 400, the store not read", f"{status} {body}")
        status, headers, body = get(port, "/api/designs", host="evil.example:80")
        check(status == 403 and "designs" not in body, "a request naming another Host is refused, nothing read", f"{status} {body}")
        status, _, body = get(port, "/no/such/route", host="evil.example:80")
        check(status == 403, "another Host on a path no route serves is refused too, not answered 404", f"{status} {body}")
        status, headers, body = get(port, "/api/health", host=f"rebound.example:{port}")
        check(status == 403, "a rebound name on the server's port is refused", f"{status} {body}")
        status, headers, _ = get(port, "/api/health", host=f"localhost:{port}")
        check(status == 200, "localhost on the server's port is the server's own")
        check(not any(k.lower().startswith("access-control-") for k in headers), "no CORS header sent", str(headers))
    finally:
        proc.terminate()
        proc.wait(timeout=10)
    print(f"{'pass' if not bad else 'FAIL'}  axon: {len(bad)} findings")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
