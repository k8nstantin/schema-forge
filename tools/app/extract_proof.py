#!/usr/bin/env python3
"""Proves From a database (specs/tasks/SF-208-ui-phases.xml, step 3) before it touches the owner's store: a store
installed from the source in a container, a MySQL 8.0 server in a container loaded with the repository's samples
(schema-objects-mysql-5.7.sql, then -8.0.sql, as its header says), and axon on both. Through axon's API alone: the
databases a connection lists (the system ones hidden, by name); each sample database read into a design and compared
with what tools/sf/shared_model_catalog.py reads from the same server (the reader tools/cortex/shared_model_samples_proof.py
proves), table by table and column by column, with 0 differences, and its routines, triggers, events, CHECK keys and
keys to another database counted against the server's own catalog; the read's steps, counts and statements kept; a
taken name refused; a server that cannot be reached refused before any design is made; an account without SHOW VIEW
refused at the first view (errno 1142), the design holding no object, the engine's grant offered, and the read again,
after the grant, storing it whole; a cancelled read storing no object; the password in no row, answer or output.

  python3 tools/app/extract_proof.py [--shots <folder>]      (--shots: each screen captured there as the browser sees it)
  python3 tools/app/extract_proof.py --private               (the owner's private schema the same way; counts alone printed)
  python3 tools/app/extract_proof.py --image mysql:5.7       (an earlier server: the 5.7 sample read and compared)
"""
import json
import os
import secrets
import shutil
import subprocess
import sys
import tempfile
import time
import urllib.request

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
from app.connections_proof import ACCOUNTS, BIN, Axon, free_port  # noqa: E402
from sf.server_containers import MySQL  # noqa: E402
from sf.shared_model_catalog import PRIVATE, cortex_model, differences, drop_outside_keys, mysql_model  # noqa: E402
from sf.source_loader import ROOT, install_all  # noqa: E402
from sf.store_container import Store  # noqa: E402

SAMPLES = os.path.join(ROOT, "tools", "mysql", "samples")
# the samples' databases, and one made here whose name holds a quote, a backtick and a backslash, with a key to a
# table of another database (kept by its name)
ODD = "o'ne`il\\s"
SAMPLE_DBS = ["archive_ro", "legacy", ODD, "shop"]
ODD_SQL = ("CREATE DATABASE `o'ne``il\\s`;\n"
           "CREATE TABLE `o'ne``il\\s`.`notes` (id INT PRIMARY KEY, customer INT UNSIGNED NOT NULL,\n"
           "  CONSTRAINT `to_shop` FOREIGN KEY (customer) REFERENCES shop.customers (id) ON DELETE CASCADE);\n")


def lit(s):
    """A string literal as the mysql client's session reads it (backslashes escape)."""
    return "'" + s.replace("\\", "\\\\").replace("'", "''") + "'"


def wait_read(axon, read, limit=120):
    """The read once it ended (stored or failed), asked every half second as the page asks."""
    for _ in range(limit * 2):
        status, r = axon.call("GET", f"/api/reads/{read}")
        if status != 200 or r["outcome"] != "running":
            return status, r
        time.sleep(0.5)
    return 0, {"outcome": "still running"}


def only_shared(objs):
    """The store's shape as the Python reader reads it: tables and views, primary, unique and foreign keys to a table
    read with them (CHECK keys and keys kept by name are counted on their own)."""
    out = {}
    for (ns, kind, name), o in objs.items():
        if kind in ("table", "view"):
            out[(ns, kind, name)] = dict(o, constraints=[k for k in o["constraints"] if k[1] != "check" and not (k[1] == "foreign" and not k[4])])
    return out


def browser(axon_port, script, plan):
    """The UI's development server pointed at axon, and a Playwright script of tools/ui run on it: what it saw (its
    last line, JSON) and how it ran."""
    ui_port = free_port()
    ui = subprocess.Popen([shutil.which("npx"), "vite", "--host", "127.0.0.1", "--port", str(ui_port), "--strictPort"], cwd=os.path.join(ROOT, "ui"),
                          env=dict(os.environ, SF_API=f"http://127.0.0.1:{axon_port}"), stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    shots = sys.argv[sys.argv.index("--shots") + 1] if "--shots" in sys.argv[1:-1] else None
    try:
        for _ in range(150):
            try:
                urllib.request.urlopen(f"http://127.0.0.1:{ui_port}/", timeout=2)
                break
            except OSError:
                time.sleep(0.2)
        else:
            raise SystemExit(f"FAIL  the UI's development server did not answer on 127.0.0.1:{ui_port}")
        run = subprocess.run(["node", os.path.join(ROOT, "tools", "ui", script), f"http://127.0.0.1:{ui_port}", plan], capture_output=True, text=True, timeout=300,
                             env=dict(os.environ, SF_SHOTS=os.path.abspath(shots)) if shots else None)
    finally:
        ui.terminate()
        ui.wait(timeout=10)
    try:
        return json.loads(run.stdout.strip().splitlines()[-1]), run
    except (ValueError, IndexError):
        return {}, run


def start_axon(store, accounts_file, extra_env):
    port = free_port()
    env = dict(os.environ, SF_STORE_PORT=str(store.port), SF_ACCOUNTS_FILE=accounts_file, **extra_env)
    env.pop("SF_STORE_PASSWORD", None)
    proc = subprocess.Popen([BIN, "serve", "--port", str(port)], env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    axon = Axon(port)
    for _ in range(150):
        try:
            axon.call("GET", "/api/health")
            return proc, axon, port
        except OSError:
            if proc.poll() is not None:
                raise SystemExit(f"FAIL  axon stopped: {proc.stdout.read()}")
            time.sleep(0.1)
    raise SystemExit("FAIL  axon did not answer")


def prove_private():
    """The owner's private schema read the same way through axon (~/schema-forge-lab-private/mysql-baseline.sql, its
    server with InnoDB's strict mode off as the schema was written for). Only counts are printed: never a name."""
    path = os.path.join(PRIVATE, "mysql-baseline.sql")
    if not os.path.exists(path):
        raise SystemExit(f"FAIL  {path} is not on this machine")
    bad = []

    def check(ok, what):
        print(f"  {'pass' if ok else 'FAIL'}  {what}", flush=True)
        if not ok:
            bad.append(what)

    passwords = {a: secrets.token_urlsafe(18) for a in ACCOUNTS}
    reader_pw = secrets.token_urlsafe(18)
    accounts = tempfile.NamedTemporaryFile("w", suffix=".env", delete=False)
    os.chmod(accounts.name, 0o600)
    accounts.write("".join(f"{a.upper()}_PASSWORD={p}\n" for a, p in passwords.items()))
    accounts.close()
    store, proc, out = Store("sf-extract-private", published=True).__enter__(), None, ""
    try:
        install_all(store, passwords)
        with MySQL("mysql:8.0", name="sf-extract-private-mysql", options=["--innodb-strict-mode=OFF"], publish=True) as my:
            my.load(path)
            my.sql(f"CREATE USER 'sf_reader'@'%' IDENTIFIED BY '{reader_pw}';\nGRANT SELECT, SHOW VIEW, TRIGGER, EVENT, SHOW_ROUTINE ON *.* TO 'sf_reader'@'%';\n")
            source = mysql_model(my)
            proc, axon, _ = start_axon(store, accounts.name, {"SF_PROOF_READER": reader_pw})
            status, made = axon.call("POST", "/api/connections", {"engine": "mysql", "name": "private", "secret_env": "SF_PROOF_READER",
                                                                  "values": {"host": "127.0.0.1", "port": my.port, "user_name": "sf_reader", "tls": "required"}})
            status, ns = axon.call("GET", f"/api/connections/{made['id']}/namespaces")
            names = [n["name"] for n in ns["shown"]]
            server_dbs = my.json("SELECT JSON_ARRAYAGG(SCHEMA_NAME) FROM information_schema.SCHEMATA "
                                 "WHERE SCHEMA_NAME NOT IN ('mysql', 'sys', 'information_schema', 'performance_schema')")
            check(sorted(names) == sorted(server_dbs), f"the private server's databases listed: {len(names)} of {len(server_dbs)} (system ones hidden)")
            for i, db in enumerate(names, 1):
                status, started = axon.call("POST", "/api/reads", {"connection": made["id"], "namespace": db})
                status, r = wait_read(axon, started["read"], limit=600)
                stored = cortex_model(store, started["design"])
                want = {k: dict(v, constraints=[c for c in v["constraints"] if not c[4] or c[4][0] == db]) for k, v in source.items() if k[0] == db}
                diff = differences(want, only_shared(stored), limit=10**6)
                kinds = {k: sum(1 for (_, kind, _) in stored if kind == k) for k in ("procedure", "function", "trigger", "event")}
                d = lit(db)
                server = {
                    "procedure": my.json(f"SELECT COUNT(*) FROM information_schema.ROUTINES WHERE ROUTINE_SCHEMA = {d} AND ROUTINE_TYPE = 'PROCEDURE'"),
                    "function": my.json(f"SELECT COUNT(*) FROM information_schema.ROUTINES WHERE ROUTINE_SCHEMA = {d} AND ROUTINE_TYPE = 'FUNCTION'"),
                    "trigger": my.json(f"SELECT COUNT(*) FROM information_schema.TRIGGERS WHERE TRIGGER_SCHEMA = {d}"),
                    "event": my.json(f"SELECT COUNT(*) FROM information_schema.EVENTS WHERE EVENT_SCHEMA = {d}"),
                }
                check(r["outcome"] == "stored" and not diff and kinds == server,
                      f"database {i} of {len(names)}: {r['outcome']}, {r.get('objects')} objects in {r.get('statements')} statements; "
                      f"{len(want)} tables and views, {len(diff)} differing; routines, triggers and events {sum(kinds.values())} of {sum(server.values())}")
    finally:
        if proc:
            proc.terminate()
            out = proc.communicate(timeout=10)[0]
        store.__exit__(None, None, None)
        os.unlink(accounts.name)
    check(reader_pw not in out, "the password is not in axon's output")
    print(f"{'pass' if not bad else 'FAIL'}  extract, the private schema: {len(bad)} findings")
    return 1 if bad else 0


def prove_image(image):
    """The read on an earlier server (--image, e.g. mysql:5.7), where the catalog lacks what 8.0 added
    (STATISTICS.EXPRESSION, CHECK_CONSTRAINTS, SHOW_ROUTINE): the 5.7 sample read and compared with the proven reader."""
    bad = []

    def check(ok, what, detail=""):
        print(f"  {'pass' if ok else 'FAIL'}  {what}" + ("" if ok else f": {str(detail)[:900]}"), flush=True)
        if not ok:
            bad.append(what)

    passwords = {a: secrets.token_urlsafe(18) for a in ACCOUNTS}
    reader_pw = secrets.token_urlsafe(18)
    accounts = tempfile.NamedTemporaryFile("w", suffix=".env", delete=False)
    os.chmod(accounts.name, 0o600)
    accounts.write("".join(f"{a.upper()}_PASSWORD={p}\n" for a, p in passwords.items()))
    accounts.close()
    store, proc, out = Store("sf-extract-image", published=True).__enter__(), None, ""
    try:
        install_all(store, passwords)
        with MySQL(image, name="sf-extract-image-mysql", publish=True) as my:
            my.load(os.path.join(SAMPLES, "schema-objects-mysql-5.7.sql"))
            my.sql(f"CREATE USER 'sf_reader'@'%' IDENTIFIED BY '{reader_pw}';\nGRANT SELECT, SHOW VIEW, TRIGGER, EVENT ON *.* TO 'sf_reader'@'%';\n")
            source = drop_outside_keys(mysql_model(my))
            # the proven reader's NULLIF(COLUMN_COMMENT, '') inside JSON_OBJECT comes back false on 5.7 (seen
            # 2026-12-04: shop.customers.id, whose comment is 'the customer'): each column's comment taken from the
            # server as it is instead
            # (the same for a generated column's expression, NULLIF(GENERATION_EXPRESSION, ''))
            server_cols = {(ns, t, c): (cm or None, gen or None, "STORED GENERATED" in (extra or "")) for ns, t, c, cm, gen, extra in my.json(
                "SELECT JSON_ARRAYAGG(JSON_ARRAY(TABLE_SCHEMA, TABLE_NAME, COLUMN_NAME, COLUMN_COMMENT, GENERATION_EXPRESSION, EXTRA)) FROM information_schema.COLUMNS "
                "WHERE TABLE_SCHEMA NOT IN ('mysql', 'sys', 'information_schema', 'performance_schema')")}
            fixed = sum(1 for o in source.values() for col in o["columns"] if col[8] is False or col[5] is False)
            for (ns, _, t), o in source.items():
                for col in o["columns"]:
                    comment, gen, stored = server_cols[(ns, t, col[1])]
                    col[8], col[5], col[6] = comment, gen, (stored if gen else None)
            print(f"  note  {fixed} columns' comments or generated expressions the proven reader gave as false on {image}, taken from the server instead", flush=True)
            proc, axon, _ = start_axon(store, accounts.name, {"SF_PROOF_READER": reader_pw})
            # TLS off: the mysql:5.7 image and the driver's rustls share no cipher (HandshakeFailure, seen 2026-12-04), a
            # finding of its own; the read is what is proved here
            status, made = axon.call("POST", "/api/connections", {"engine": "mysql", "name": "older", "secret_env": "SF_PROOF_READER",
                                                                  "values": {"host": "127.0.0.1", "port": my.port, "user_name": "sf_reader", "tls": "off"}})
            for db in sorted({k[0] for k in source}):
                status, started = axon.call("POST", "/api/reads", {"connection": made["id"], "namespace": db})
                status, r = wait_read(axon, started["read"]) if status == 202 else (status, started)
                stored = cortex_model(store, started.get("design")) if r.get("outcome") == "stored" else {}
                want = {k: dict(v, constraints=[c for c in v["constraints"] if not c[4] or c[4][0] == db]) for k, v in source.items() if k[0] == db}
                diff = differences(want, only_shared(stored))
                check(r.get("outcome") == "stored" and not diff, f"{image} {db}: {r.get('outcome')} ({r.get('source_version')}, {r.get('objects')} objects), 0 differences",
                      (r.get("error"), diff))
    finally:
        if proc:
            proc.terminate()
            out = proc.communicate(timeout=10)[0]
        store.__exit__(None, None, None)
        os.unlink(accounts.name)
    check(reader_pw not in out, "the password is not in axon's output")
    print(f"{'pass' if not bad else 'FAIL'}  extract on {image}: {len(bad)} findings")
    return 1 if bad else 0


def main():
    if "--private" in sys.argv[1:]:
        return prove_private()
    if "--image" in sys.argv[1:-1]:
        return prove_image(sys.argv[sys.argv.index("--image") + 1])
    if not os.path.exists(BIN):
        raise SystemExit(f"FAIL  {BIN} is not built: python3 tools/app/app_build.py --server")
    bad = []

    def check(ok, what, detail=""):
        print(f"  {'pass' if ok else 'FAIL'}  {what}" + ("" if ok else f": {str(detail)[:900]}"), flush=True)
        if not ok:
            bad.append(what)

    passwords = {a: secrets.token_urlsafe(18) for a in ACCOUNTS}
    reader_pw, noview_pw, ui_noview_pw = secrets.token_urlsafe(18), secrets.token_urlsafe(18), secrets.token_urlsafe(18)
    proc, out = None, ""
    accounts = tempfile.NamedTemporaryFile("w", suffix=".env", delete=False)
    os.chmod(accounts.name, 0o600)
    accounts.write("".join(f"{a.upper()}_PASSWORD={p}\n" for a, p in passwords.items()))
    accounts.close()
    store = Store("sf-extract", published=True).__enter__()
    try:
        install_all(store, passwords)
        print("  ready  a store installed from the source, its accounts with passwords made for this run", flush=True)
        with MySQL("mysql:8.0", name="sf-extract-mysql", publish=True) as my:
            my.load(os.path.join(SAMPLES, "schema-objects-mysql-5.7.sql"))
            my.load(os.path.join(SAMPLES, "schema-objects-mysql-8.0.sql"))
            my.sql(ODD_SQL)
            my.sql(f"CREATE USER 'sf_reader'@'%' IDENTIFIED BY '{reader_pw}';\n"
                   "GRANT SELECT, SHOW VIEW, TRIGGER, EVENT, SHOW_ROUTINE ON *.* TO 'sf_reader'@'%';\n"
                   f"CREATE USER 'sf_noview'@'%' IDENTIFIED BY '{noview_pw}';\n"
                   "GRANT SELECT, TRIGGER, EVENT, SHOW_ROUTINE ON *.* TO 'sf_noview'@'%';\n")
            source = drop_outside_keys(mysql_model(my))
            print(f"  ready  MySQL 8.0 on 127.0.0.1:{my.port} with the samples ({', '.join(SAMPLE_DBS)}); accounts sf_reader and sf_noview", flush=True)
            port = free_port()
            env = dict(os.environ, SF_STORE_PORT=str(store.port), SF_ACCOUNTS_FILE=accounts.name, SF_PROOF_READER=reader_pw, SF_PROOF_NOVIEW=noview_pw,
                       SF_PROOF_UINOVIEW=ui_noview_pw)
            env.pop("SF_STORE_PASSWORD", None)
            proc = subprocess.Popen([BIN, "serve", "--port", str(port)], env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
            axon = Axon(port)
            for _ in range(150):
                try:
                    axon.call("GET", "/api/health")
                    break
                except OSError:
                    if proc.poll() is not None:
                        raise SystemExit(f"FAIL  axon stopped: {proc.stdout.read()}")
                    time.sleep(0.1)

            def connection(name, user, var, port_=None):
                status, made = axon.call("POST", "/api/connections", {"engine": "mysql", "name": name, "secret_env": var,
                                                                      "values": {"host": "127.0.0.1", "port": port_ or my.port, "user_name": user, "tls": "required"}})
                assert status == 201, made
                return made["id"]

            conn = connection("proof-reader", "sf_reader", "SF_PROOF_READER")
            status, ns = axon.call("GET", f"/api/connections/{conn}/namespaces")
            shown = [n["name"] for n in ns.get("shown", [])] if status == 200 else []
            check(status == 200 and shown == SAMPLE_DBS and set(ns["hidden"]) == {"mysql", "sys", "information_schema", "performance_schema"},
                  f"the databases listed: {', '.join(shown)}; hidden by name: {', '.join(ns.get('hidden', []))}", ns)
            shop = next((n for n in ns.get("shown", []) if n["name"] == "shop"), {})
            tables = my.json("SELECT JSON_ARRAYAGG(TABLE_NAME) FROM information_schema.TABLES WHERE TABLE_SCHEMA = 'shop' AND TABLE_TYPE = 'BASE TABLE'")
            check(shop.get("charset") == "utf8mb4" and shop.get("tables") == len(tables), f"shop: {shop.get('charset')}, {shop.get('tables')} tables as the server counts them", shop)

            for db in SAMPLE_DBS:
                status, started = axon.call("POST", "/api/reads", {"connection": conn, "namespace": db})
                if status != 202:
                    check(False, f"{db}: the read starts", started)
                    continue
                status, r = wait_read(axon, started["read"])
                check(r["outcome"] == "stored" and r["design"]["name"] == db and [s["state"] for s in r["steps"]] == ["done"] * 5,
                      f"{db}: read and stored, its five steps done ({r.get('statements')} statements, {r.get('objects')} objects)", r)
                design = started["design"]
                stored = cortex_model(store, design)
                # a read of one database keeps a key to another database by name: counted below, not compared here
                want = {k: dict(v, constraints=[c for c in v["constraints"] if not c[4] or c[4][0] == db]) for k, v in source.items() if k[0] == db}
                diff = differences(want, only_shared(stored))
                check(not diff, f"{db}: tables and views, columns, keys and indexes as the proven reader reads them, 0 differences", diff)
                kinds = {k: sum(1 for (_, kind, _) in stored if kind == k) for k in ("procedure", "function", "trigger", "event")}
                d = lit(db)
                server = {
                    "procedure": my.json(f"SELECT COUNT(*) FROM information_schema.ROUTINES WHERE ROUTINE_SCHEMA = {d} AND ROUTINE_TYPE = 'PROCEDURE'"),
                    "function": my.json(f"SELECT COUNT(*) FROM information_schema.ROUTINES WHERE ROUTINE_SCHEMA = {d} AND ROUTINE_TYPE = 'FUNCTION'"),
                    "trigger": my.json(f"SELECT COUNT(*) FROM information_schema.TRIGGERS WHERE TRIGGER_SCHEMA = {d}"),
                    "event": my.json(f"SELECT COUNT(*) FROM information_schema.EVENTS WHERE EVENT_SCHEMA = {d}"),
                }
                check(kinds == server, f"{db}: routines, triggers and events as the server counts them: {kinds}", server)
                checks = int(store.value(f"SELECT count(*) FROM cortex.constraints WHERE design = '{design}' AND kind = 'check'"))
                server_checks = my.json(f"SELECT COUNT(*) FROM information_schema.TABLE_CONSTRAINTS WHERE TABLE_SCHEMA = {d} AND CONSTRAINT_TYPE = 'CHECK'")
                outside = int(store.value(f"SELECT count(*) FROM cortex.constraints WHERE design = '{design}' AND to_name IS NOT NULL"))
                server_outside = my.json(f"SELECT COUNT(DISTINCT CONSTRAINT_NAME, TABLE_NAME) FROM information_schema.KEY_COLUMN_USAGE "
                                         f"WHERE TABLE_SCHEMA = {d} AND REFERENCED_TABLE_SCHEMA IS NOT NULL AND REFERENCED_TABLE_SCHEMA <> {d}")
                if db == ODD:
                    by_name = store.value(f"SELECT k.name || ' ' || k.to_namespace || '.' || k.to_name || '(' || cc.to_column_name || ') ' || k.on_delete "
                                          f"FROM cortex.constraints k JOIN cortex.constraint_columns cc ON cc.\"constraint\" = k.id WHERE k.design = '{design}' AND k.to_name IS NOT NULL").strip()
                    check(by_name == "to_shop shop.customers(id) cascade", f"{db}: the key to another database kept by its names: {by_name}", by_name)
                check(checks == server_checks and outside == server_outside,
                      f"{db}: {checks} CHECK keys and {outside} keys to another database kept by name, as the server has them", (server_checks, server_outside))
                kept = store.value(f"SELECT count(*) FROM cortex.source_read_statements WHERE read = '{started['read']}'").strip()
                check(int(kept) == r["statements"], f"{db}: every statement sent kept with its answer ({kept})", r["statements"])

            status, said = axon.call("POST", "/api/reads", {"connection": conn, "namespace": "shop"})
            check(status == 409 and "exists already" in str(said), "a database read again under a taken name is refused, said plainly", said)

            status, started = axon.call("POST", "/api/reads", {"connection": conn, "namespace": "no_such_database"})
            status, r = wait_read(axon, started["read"]) if status == 202 else (status, started)
            objects = store.value(f"SELECT count(*) FROM cortex.objects WHERE design = '{started.get('design')}'").strip()
            check(r.get("outcome") == "failed" and "has no database no_such_database" in (r.get("error") or "") and objects == "0",
                  f"a database the server does not have is not read as an empty one: {r.get('outcome')}, {r.get('error')}", r)

            closed = connection("proof-closed", "sf_reader", "SF_PROOF_READER", port_=free_port())
            designs_before = store.value("SELECT count(*) FROM cortex.designs").strip()
            status, said = axon.call("POST", "/api/reads", {"connection": closed, "namespace": "nothing"})
            check(status == 422 and store.value("SELECT count(*) FROM cortex.designs").strip() == designs_before,
                  f"a server that cannot be reached is refused before any design is made: {str(said)[:120]}", said)

            # the views are in shop: an account without SHOW VIEW is refused at the first one
            noview = connection("proof-noview", "sf_noview", "SF_PROOF_NOVIEW")
            store.sql("DELETE FROM cortex.designs WHERE name = 'shop';", user="postgres")
            status, started = axon.call("POST", "/api/reads", {"connection": noview, "namespace": "shop"})
            status, r = wait_read(axon, started["read"]) if status == 202 else (status, started)
            refused = r.get("refused") or {}
            objects = store.value(f"SELECT count(*) FROM cortex.objects WHERE design = '{started.get('design')}'").strip()
            check(r.get("outcome") == "failed" and refused.get("errno") == 1142 and refused.get("statement", "").startswith("SHOW CREATE VIEW")
                  and objects == "0" and "GRANT SELECT, SHOW VIEW, TRIGGER, EVENT ON `shop`.* TO 'sf_noview'@'%';" in (refused.get("remedy") or ""),
                  f"no SHOW VIEW: refused at {refused.get('statement')} (errno {refused.get('errno')}, {refused.get('sqlstate')}), the design holding no object, the grant offered", r)
            failed_step = next((s for s in r.get("steps", []) if s["state"] == "failed"), {})
            check(failed_step.get("step") == "views_routines" and [s["state"] for s in r.get("steps", [])][:2] == ["done", "done"],
                  f"the step that stopped is the views' ({failed_step.get('name')}), the steps before it done", r.get("steps"))
            my.sql("GRANT SHOW VIEW ON *.* TO 'sf_noview'@'%';\n")
            status, again = axon.call("POST", "/api/reads", {"connection": noview, "namespace": "shop", "into": started.get("design")})
            status, r2 = wait_read(axon, again["read"]) if status == 202 else (status, again)
            diff = differences({k: v for k, v in source.items() if k[0] == "shop"}, only_shared(cortex_model(store, started.get("design"))))
            check(r2.get("outcome") == "stored" and again.get("design") == started.get("design") and not diff,
                  "the grant given, Retry reads into the same design and stores it whole", (r2.get("error"), diff))
            status, said = axon.call("POST", "/api/reads", {"connection": noview, "namespace": "shop", "into": started.get("design")})
            check(status == 409 and "holds objects" in str(said), "a design that holds objects is not read into again", said)

            store.sql("DELETE FROM cortex.designs WHERE name = 'legacy';", user="postgres")
            status, started = axon.call("POST", "/api/reads", {"connection": conn, "namespace": "legacy"})
            status_c, cancelled = axon.call("POST", f"/api/reads/{started['read']}/cancel")
            status, r = wait_read(axon, started["read"])
            objects = store.value(f"SELECT count(*) FROM cortex.objects WHERE design = '{started['design']}'").strip()
            check(status_c == 200 and r["outcome"] == "failed" and r["error"] == "cancelled" and objects == "0",
                  f"a cancelled read stores no object (cancel {status_c}, outcome {r['outcome']}, {objects} objects)", (cancelled, r))

            # the same through the UI in a browser: a database extracted, a read refused, a server not reached
            store.sql("DELETE FROM cortex.designs WHERE name IN ('archive_ro', 'shop');", user="postgres")
            my.sql(f"CREATE USER 'sf_ui_noview'@'%' IDENTIFIED BY '{ui_noview_pw}';\nGRANT SELECT, TRIGGER, EVENT, SHOW_ROUTINE ON *.* TO 'sf_ui_noview'@'%';\n")
            ui_noview = connection("proof-ui-noview", "sf_ui_noview", "SF_PROOF_UINOVIEW")
            seen, run = browser(port, "extract_click_through.mjs", json.dumps({
                "extract": {"connection": "proof-reader", "database": "archive_ro"}, "fail": {"id": ui_noview, "database": "shop"}, "refused": {"id": closed}}))
            check(run.returncode == 0 and seen, "the browser: New schema, From a database, a connection, a database, Extract", run.stderr[-900:])
            if seen:
                check(seen["source_heading"] == "Pick a MySQL connection" and seen["databases"] == SAMPLE_DBS and seen["hidden_chip"].startswith("4 system schemas hidden"),
                      f"the browser: 06 {seen['source_heading']!r}; 07 the databases {seen['databases']}, {seen['hidden_chip']}", seen)
                stored_ui = store.value("SELECT count(*) FROM cortex.objects o JOIN cortex.designs d ON d.id = o.design WHERE d.name = 'archive_ro'").strip()
                check(seen["gears"] == 5 and "archive_ro" in seen["schema_crumb"] and stored_ui == str(sum(1 for k in source if k[0] == "archive_ro")),
                      f"the browser: 08 five gears, then the schema opened ({seen['schema_crumb']}), {stored_ui} objects stored", seen)
                check(not seen["extract_errors"] and not seen["fail_errors"], "the browser: no error in the console while extracting and while refused", seen)
                check(seen["broken_gear"] >= 1 and "Error 1142 (42000)" in seen["red_ticker"],
                      f"the browser: 08 refused, its gear broken and the server's error in the ticker: {seen['red_ticker'][:90]}", seen)
                code = seen["failed_code"]
                check("Error 1142 (42000)" in seen["failed_banner"] and len(code) == 2 and code[0].startswith("SHOW CREATE VIEW `shop`.")
                      and "GRANT SELECT, SHOW VIEW, TRIGGER, EVENT ON `shop`.* TO 'sf_ui_noview'@'%';" in code[1]
                      and {"Retry extraction", "Edit connection", "📋 Copy GRANT Fix SQL"} <= set(seen["failed_buttons"]),
                      f"the browser: 09 the error, the statement, the grant, Copy, Edit connection and Retry: {seen['failed_banner'][:80]}", seen)
                check(seen["refused_banner"].startswith("🔌 Could not reach") or seen["refused_banner"].startswith("Could not reach"), f"the browser: 10 {seen['refused_banner'][:90]}", seen)
                reach = next((line for line in seen["checklist"] if " reach:" in line), "")
                check(reach.startswith("❌") and any("Not reached" in line for line in seen["checklist"]),
                      f"the browser: 10 the checklist: {' | '.join(seen['checklist'])[:160]}", seen)
                # development mounts the page twice (React's checks), so the databases are asked for twice: a read, 422 each time
                check(seen["refused_errors"] and all("status of 422" in e for e in seen["refused_errors"]), "the browser: 10 logs the server's 422 and nothing else", seen["refused_errors"])
                tests = store.value(f"SELECT count(*) FROM cortex.connection_tests WHERE connection = '{closed}'").strip()
                check(tests == "1", f"10 opened once keeps one test, though React's checks mount it twice: {tests}", tests)

            data = store.data()
            check(reader_pw not in data and noview_pw not in data and ui_noview_pw not in data, "the password is in no row of the store", "found in the store's rows")
            check(not any(p in a for p in (reader_pw, noview_pw, ui_noview_pw) for a in axon.answers), "the password is in no answer of axon", "found in an answer")
    finally:
        if proc:
            proc.terminate()
            out = proc.communicate(timeout=10)[0]
            if sys.exc_info()[0] or bad:
                # what axon said, when the run failed (it holds no password: checked below)
                print("  axon said:\n" + "\n".join("    " + line for line in out.strip().splitlines()[-30:]), flush=True)
        store.__exit__(None, None, None)
        os.unlink(accounts.name)
    check(all(p not in out for p in (reader_pw, noview_pw, ui_noview_pw)), "the password is not in axon's output", "found in axon's output")
    print(f"{'pass' if not bad else 'FAIL'}  extract: {len(bad)} findings")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
