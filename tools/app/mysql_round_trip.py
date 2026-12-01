#!/usr/bin/env python3
"""The round trip that proves engine_mysql in Rust, server against server (decision proof-server-against-server), on one
server image:

  1. a store: PostgreSQL 18 in a container, schema_forge installed as the installer makes it, every account with a password
  2. server A: a container of the image that also publishes its port on 127.0.0.1, the samples of tools/mysql/samples
     loaded in this order: schema-objects-mysql-5.7.sql, schema-objects-mysql-<version>.sql for each version up to
     the server's, review-regressions-mysql-5.7.sql, server-objects-mysql-5.7.sql, then from 8.0
     server-objects-mysql-8.0.sql and review-regressions-mysql-8.0.sql, and schema-objects-percona-<version>.sql for
     Percona
  3. schema-forge import from A, then schema-forge write of that design
  4. server B: a fresh container of the same image, the written SQL loaded into it
  5. schema-forge import from B
  6. A is kept running until B is read; the two designs are compared as the task file's equal says, and every object's DDL
     as each server writes it (SHOW CREATE TABLE, VIEW, PROCEDURE, FUNCTION, TRIGGER, EVENT, LIBRARY and DATABASE, SHOW
     CREATE USER and every line of SHOW GRANTS) is compared on A and B: equal, or each difference listed

  python3 tools/app/mysql_round_trip.py --server mysql:5.7|mysql:8.0|mysql:8.4|mysql:9.7|percona:5.7|percona:8.0|percona:8.4
         [--private FILE] [--option OPTION ...] [--source mysql://user@host:port [--password-file FILE]]
         [--generated N [--import-limit SECONDS] [--write-limit SECONDS]]

percona:<version> is Docker Hub's percona/percona-server:<version>.
--option    a server option the schema was written for, passed to A and B alike (the old production schema needs
            --innodb-strict-mode=OFF on 8.0)
--source    reads a server already running (found with tools/local/docker_containers.py) in place of A; its password comes from a
            file of mode 600, never committed; its DDL is not compared, since the tool did not start it
--private   loads FILE (the owner's private schema, never committed) instead of the samples; only counts are printed,
            never a name
--generated writes into A a schema of N objects made by the tool (tables with columns, keys, foreign keys and indexes,
            views reading them, routines and triggers), the same every run; with --import-limit and --write-limit the tool
            fails when the import or the write takes longer
It also lists, per table, every column that is NULL or its default in every row of design A, so a mapping that fills
nothing shows.
"""
import json
import os
import re
import secrets
import shutil
import subprocess
import sys
import tempfile
import time

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
sys.path.insert(0, os.path.dirname(HERE))
from sf.plugin_installer import engine_folders, install_all, package  # noqa: E402
from sf.server_containers import MySQL  # noqa: E402
from sf.store_container import Failed, Store, docker  # noqa: E402

ARGS = sys.argv[1:]
SAMPLES = os.path.join(ROOT, "tools", "mysql", "samples")
# the speed is the shipped build's: a release binary (a debug one takes two to three times as long, and on a shared CI
# runner it came within seconds of the limit); the round trips of correctness run the debug one the tests run
RELEASE = os.environ.get("SF_RELEASE") == "1" or "--generated" in sys.argv[1:]
BINARY = os.path.join(ROOT, "target", "release" if RELEASE else "debug", "schema-forge")
CORTEX_ACCOUNTS = ("cortex_service", "cortex_agent", "cortex_reader")
CORTEX_TABLES = ("namespaces", "objects", "columns", "indexes", "index_parts", "constraints", "constraint_columns", "dependencies")
UUID = re.compile(r"^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$")


def option(name, default=None):
    return ARGS[ARGS.index(name) + 1] if name in ARGS else default


def options(name):
    return [ARGS[i + 1] for i, a in enumerate(ARGS) if a == name]


SERVER = option("--server", "mysql:8.0")
PRIVATE = option("--private")
SOURCE = option("--source")
GENERATED = int(option("--generated", "0"))
IMPORT_LIMIT = float(option("--import-limit", "0"))
WRITE_LIMIT = float(option("--write-limit", "0"))
SERVER_OPTIONS = options("--option")
IMAGE = SERVER.replace("percona:", "percona/percona-server:") if SERVER.startswith("percona:") else SERVER
VERSION = IMAGE.split(":")[1]
FLAVOR = "percona" if "percona" in IMAGE else "mysql"


def quote(name):
    return "`" + name.replace("`", "``") + "`"


class Published(MySQL):
    """A server of tools/sf/server_containers.py's MySQL that also publishes its port on 127.0.0.1, for the binary to reach."""

    port = None

    def __enter__(self):
        r = docker("run", "-d", "--name", self.name, "-p", "127.0.0.1::3306", "-e", "MYSQL_ALLOW_EMPTY_PASSWORD=1",
                   "-e", "MYSQL_ROOT_HOST=%", self.image, "--log-bin-trust-function-creators=1", *self.options)
        if r.returncode:
            raise SystemExit(f"docker run {self.image}: {r.stderr.strip()}")
        # the image first runs a bootstrap server with networking off, then restarts: wait for the real one, on 3306
        for _ in range(900):
            logs = docker("logs", self.name)
            text = logs.stdout + logs.stderr
            if "ready for connections" in text and "port: 3306" in text and \
                    docker("exec", self.name, "mysql", "-uroot", "-N", "-e", "SELECT 1").returncode == 0:
                self.port = docker("port", self.name, "3306/tcp").stdout.strip().splitlines()[0].rsplit(":", 1)[1]
                return self
            time.sleep(0.5)
        self.__exit__()
        raise SystemExit(f"{self.image} did not answer within five minutes")


def samples():
    """The files loaded into A, in order."""
    version = tuple(int(x) for x in VERSION.split("."))
    files = [os.path.join(SAMPLES, "schema-objects-mysql-5.7.sql")]
    for v in ("8.0", "8.4", "9.7"):
        path = os.path.join(SAMPLES, f"schema-objects-mysql-{v}.sql")
        if tuple(int(x) for x in v.split(".")) <= version and os.path.exists(path):
            files.append(path)
    files.append(os.path.join(SAMPLES, "review-regressions-mysql-5.7.sql"))
    files.append(os.path.join(SAMPLES, "server-objects-mysql-5.7.sql"))
    if version >= (8, 0):
        files.append(os.path.join(SAMPLES, "server-objects-mysql-8.0.sql"))
        files.append(os.path.join(SAMPLES, "review-regressions-mysql-8.0.sql"))
    if FLAVOR == "percona" and os.path.exists(os.path.join(SAMPLES, f"schema-objects-percona-{VERSION}.sql")):
        files.append(os.path.join(SAMPLES, f"schema-objects-percona-{VERSION}.sql"))
    return files


def generated(n):
    """A schema of n objects, the same every run: tables with columns, keys, foreign keys and indexes, views reading them,
    routines and triggers."""
    tables, views, routines = max(1, n // 2), n // 4, n // 8
    triggers = max(0, n - tables - views - routines)
    out = ["CREATE DATABASE gen CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;", "USE gen;"]
    for i in range(tables):
        fk = f", CONSTRAINT fk_t{i} FOREIGN KEY (parent_id) REFERENCES t{i - 1} (id)" if i else ""
        out.append(f"CREATE TABLE t{i} (id INT NOT NULL AUTO_INCREMENT, parent_id INT DEFAULT NULL, name VARCHAR(64) NOT NULL, "
                   f"amount DECIMAL(12,2) NOT NULL DEFAULT '0.00', created DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP, "
                   f"PRIMARY KEY (id), UNIQUE KEY uq_t{i}_name (name), KEY ix_t{i}_parent (parent_id){fk}) "
                   f"ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;")
    for i in range(views):
        out.append(f"CREATE VIEW v{i} AS SELECT id, name FROM t{i % tables} WHERE amount > 0;")
    for i in range(routines):
        out.append(f"CREATE FUNCTION f{i}(x INT) RETURNS INT DETERMINISTIC RETURN x + {i};")
    for i in range(triggers):
        out.append(f"CREATE TRIGGER trg{i} BEFORE INSERT ON t{i % tables} FOR EACH ROW SET NEW.name = LEFT(NEW.name, 64);")
    return "\n".join(out) + "\n"


def run(label, cmd, env=None, quiet=False):
    """Runs a command; returns (exit, stdout, seconds)."""
    start = time.monotonic()
    r = subprocess.run(cmd, cwd=ROOT, capture_output=True, text=True, env=dict(os.environ, **(env or {})))
    took = time.monotonic() - start
    if r.returncode and not quiet:
        print(f"FAIL  {label}: exit {r.returncode}\n{(r.stdout + r.stderr).strip()[-2000:]}")
    return r.returncode, r.stdout, took


def tables_of(store):
    """The tables of a design: the cortex's model and engine_mysql's tables of a design, as registered; its connections
    (a table extending cortex.workspace_connections, the workspace's, with no design) are no part of a design."""
    mine = store.value("SELECT string_agg(name, ' ' ORDER BY name) FROM cortex.plugin_tables "
                       "WHERE plugin = 'mysql' AND extends IS DISTINCT FROM 'workspace_connections'").split()
    return [f"cortex.{t}" for t in CORTEX_TABLES] + [f"engine_mysql.{t}" for t in mine]


def rows_of(store, tables, design):
    out = {}
    for t in tables:
        text = store.value(f"SELECT coalesce(json_agg(to_jsonb(r)), '[]'::json) FROM {t} r WHERE r.design = '{design}'")
        out[t] = json.loads(text)
    return out


def paths(rows):
    """The name path of every row of the model that has one: a namespace by its name under its parent's, an object by its
    namespace's path, kind and name, a column by its object's path and its name, an index or constraint by its object's path
    and its name, an index part or a constraint column by its owner's path and position, a partition by its table's path,
    its parent partition's name and its name."""
    by = {}
    ns = {r["id"]: r for r in rows["cortex.namespaces"]}
    memo = {}

    def ns_path(i):
        if i not in memo:
            r = ns[i]
            memo[i] = (ns_path(r["parent"]) + "/" if r["parent"] else "") + r["name"]
        return memo[i]

    for i in ns:
        by[i] = f"ns:{ns_path(i)}"
    objects = {r["id"]: r for r in rows["cortex.objects"]}
    for i, r in objects.items():
        by[i] = f"obj:{ns_path(r['namespace'])}:{r['kind']}:{r['name']}:{r['signature']}"
    for r in rows["cortex.columns"]:
        by[r["id"]] = f"col:{by[r['object']]}.{r['name']}"
    for r in rows["cortex.indexes"]:
        by[r["id"]] = f"idx:{by[r['object']]}#{r['name']}"
    for r in rows["cortex.constraints"]:
        by[r["id"]] = f"con:{by[r['object']]}!{r['kind']}!{r['name']}!{r['position']}"
    for r in rows["cortex.index_parts"]:
        by[r["id"]] = f"part:{by[r['index']]}[{r['position']}]"
    for r in rows["cortex.constraint_columns"]:
        by[r["id"]] = f"concol:{by[r['constraint']]}[{r['position']}]"
    parts = {r["id"]: r for r in rows["engine_mysql.partitions"]}
    for i, r in parts.items():
        parent = parts[r["parent"]]["name"] if r["parent"] else ""
        by[i] = f"partition:{by[r['partitioning']]}:{parent}:{r['name']}"
    return by


def normal(rows):
    """Each table's rows with every id replaced by its path and the design dropped, as sorted text."""
    by = paths(rows)
    out = {}
    for t, rs in rows.items():
        lines = []
        for r in rs:
            row = {}
            for k, v in r.items():
                if k == "design":
                    continue
                if isinstance(v, str) and UUID.match(v):
                    if v not in by:
                        if k == "id":
                            continue
                        raise Failed(f"{t}.{k}: an id that no row of the model has: {v}")
                    v = by[v]
                row[k] = v
            lines.append(json.dumps(row, sort_keys=True))
        out[t] = sorted(lines)
    return out


def differences(a, b):
    """Each difference of two normalised designs, by table."""
    found = []
    for t in sorted(set(a) | set(b)):
        only_a = [x for x in a.get(t, []) if x not in b.get(t, [])]
        only_b = [x for x in b.get(t, []) if x not in a.get(t, [])]
        if len(a.get(t, [])) != len(b.get(t, [])):
            found.append((t, f"{len(a.get(t, []))} rows in A, {len(b.get(t, []))} in B"))
        for x in only_a[:3]:
            found.append((t, f"only in A: {x[:300]}"))
        for x in only_b[:3]:
            found.append((t, f"only in B: {x[:300]}"))
    return found


def unfilled(rows):
    """Every column that is NULL or its default in every row of a table, so a mapping that fills nothing shows."""
    notes = []
    for t, rs in rows.items():
        if not rs:
            continue
        for col in rs[0]:
            if col in ("id", "design"):
                continue
            values = [json.dumps(r.get(col)) for r in rs]
            if len(set(values)) == 1 and values[0] in ("null", "false", "0", '""', "{}", "1"):
                notes.append(f"{t}.{col}: {values[0]} in all {len(rs)} rows")
    return notes


def trigger_header_typed(text):
    """MySQL 5.7 keeps a trigger's CREATE statement as it was typed; 8.0 and later write it themselves. On 5.7 the header is
    compared with its typing undone: quotes and database qualifiers dropped, spacing collapsed. The body after FOR EACH ROW
    is still compared byte for byte."""
    head, sep, body = text.partition("FOR EACH ROW")
    head = re.sub(r"`[^`]*`\.", "", head).replace("`", "")
    return " ".join(head.split()) + sep + " " + body.lstrip(" \n")


def grants_normal(lines):
    """5.7 prints a grant's column list in its own hash order, which no statement controls (SELECT (name, email) is
    SELECT (email, name) after the same grant written another way): compared as a set."""
    def one(line):
        return re.sub(r"\(([^()]*)\)", lambda m: "(" + ", ".join(sorted(c.strip() for c in m.group(1).split(","))) + ")", line)
    return sorted(one(x) for x in lines)


def ddl(server, rows, version_57):
    """Every object's DDL as the server writes it."""
    by = paths(rows)
    ns = {r["id"]: r for r in rows["cortex.namespaces"]}
    show, keys = ["/*!80017 SET SESSION print_identified_with_as_hex = ON */"], []
    index = {"table": ("TABLE", 1), "view": ("VIEW", 1), "procedure": ("PROCEDURE", 2), "function": ("FUNCTION", 2),
             "trigger": ("TRIGGER", 2), "event": ("EVENT", 3), "library": ("LIBRARY", 2)}
    for r in rows["cortex.objects"]:
        if r["kind"] in index:
            kind, at = index[r["kind"]]
            show.append(f"SHOW CREATE {kind} {quote(ns[r['namespace']]['name'])}.{quote(r['name'])}")
            keys.append((by[r["id"]], at))
    for r in rows["cortex.namespaces"]:
        if r["parent"]:
            show.append(f"SHOW CREATE DATABASE {quote(r['name'])}")
            keys.append((by[r["id"]], 1))
    got = server.rows(show)
    out = {}
    if len(got) != len(keys):
        raise Failed(f"{len(keys)} objects asked, {len(got)} answers")
    for (key, at), row in zip(keys, got):
        text = row[at]
        is_trigger = key.startswith("obj:") and key.split(":")[2] == "trigger"
        out[key] = trigger_header_typed(text) if version_57 and is_trigger else text
    for r in rows["engine_mysql.accounts"]:
        who = f"'{r['user_name'].replace(chr(39), chr(39) * 2)}'@'{r['host'].replace(chr(39), chr(39) * 2)}'"
        create = server.rows(["/*!80017 SET SESSION print_identified_with_as_hex = ON */", f"SHOW CREATE USER {who}"])[0][0]
        grants = [x[0] for x in server.rows([f"SHOW GRANTS FOR {who}"])]
        out[f"account:{by[r['id']]}"] = create + "\n" + "\n".join(grants_normal(grants) if version_57 else sorted(grants))
    return out


def main():
    if not shutil.which("cargo"):
        print("FAIL  cargo is not installed")
        return 1
    mask = "a private schema" if PRIVATE else None
    private = bool(PRIVATE)
    print(f"== {SERVER}: " + (mask or (f"a generated schema of {GENERATED} objects" if GENERATED else
                                      ", ".join(os.path.relpath(f, ROOT) for f in samples()))), flush=True)
    code, out, took = run("cargo build", ["cargo", "build", "--locked", "--bin", "schema-forge"] + (["--release"] if RELEASE else []))
    if code:
        return 1
    plugins = [package(f)[0]["namespace"] for f in engine_folders()]
    accounts = list(CORTEX_ACCOUNTS) + [f"{ns}_service" for ns in plugins]
    passwords = {a: secrets.token_urlsafe(24) for a in accounts}
    folder = tempfile.mkdtemp(prefix="sf-rt-")
    failures = []
    try:
        with Store("sf-rt-store", published=True) as store:
            store.sql("".join(f"ALTER ROLE {a} PASSWORD '{passwords[a]}';\n" for a in CORTEX_ACCOUNTS), db="postgres")
            install_all(store, passwords)
            accounts_file = os.path.join(folder, "accounts.env")
            fd = os.open(accounts_file, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
            with os.fdopen(fd, "w") as f:
                f.write("".join(f"{a.upper()}_PASSWORD={p}\n" for a, p in passwords.items()))
            store_args = ["--host", "127.0.0.1", "--port", store.port, "--accounts-file", accounts_file]
            tables = tables_of(store)

            def importing(source_url, name, env):
                args = ["import", "--engine", "mysql", "--source", source_url, "--design", name, *store_args]
                if env:
                    args += ["--password-env", "SF_MYSQL_PASSWORD"]
                return run(f"import {name}", [BINARY, *args], env=env)

            def design_id(name):
                return store.value(f"SELECT id FROM cortex.designs WHERE name = '{name}'")

            source_env = None
            if SOURCE:
                password_file = option("--password-file")
                if password_file:
                    if os.stat(password_file).st_mode & 0o077:
                        print(f"FAIL  {password_file} is readable by others: it must be mode 600")
                        return 1
                    source_env = {"SF_MYSQL_PASSWORD": open(password_file).read().strip()}
            server_a = None
            try:
                if SOURCE:
                    url_a, a = SOURCE, None
                else:
                    a = Published(IMAGE, name="sf-rt-a", options=SERVER_OPTIONS).__enter__()
                    server_a = a
                    if GENERATED:
                        path = os.path.join(folder, "generated.sql")
                        open(path, "w").write(generated(GENERATED))
                        a.load(path)
                    elif PRIVATE:
                        a.load(PRIVATE)
                    else:
                        for f in samples():
                            a.load(f)
                    url_a = f"mysql://root@127.0.0.1:{a.port}"
                code, out_a, took_import = importing(url_a, "design_a", source_env)
                if code:
                    return 1
                print("  " + (out_a.strip().splitlines() or [""])[-1] if not private else
                      f"  pass  imported from A in {took_import:.2f} s", flush=True)
                if GENERATED and IMPORT_LIMIT and took_import > IMPORT_LIMIT:
                    print(f"FAIL  the import took {took_import:.2f} s, more than the limit of {IMPORT_LIMIT:g} s")
                    return 1
                code, sql, took_write = run("write", [BINARY, "write", "--design", "design_a", *store_args])
                if code:
                    return 1
                print(f"  pass  written: {len(sql.splitlines())} lines in {took_write:.2f} s", flush=True)
                if GENERATED and WRITE_LIMIT and took_write > WRITE_LIMIT:
                    print(f"FAIL  the write took {took_write:.2f} s, more than the limit of {WRITE_LIMIT:g} s")
                    return 1
                rows_a = rows_of(store, tables, design_id("design_a"))
                if not private:
                    for note in unfilled(rows_a):
                        print(f"  note  unfilled  {note}")
                with Published(IMAGE, name="sf-rt-b", options=SERVER_OPTIONS) as b:
                    try:
                        b.sql(sql)
                    except Failed as e:
                        keep = os.path.join(folder, "written.sql")
                        open(keep, "w").write(sql)
                        print("  FAIL  the written SQL does not load into a fresh " + IMAGE + ": " +
                              ("the error is kept" if private else str(e)))
                        if not private:
                            print(f"        the SQL: {keep}")
                            shutil.copy(keep, os.path.join(tempfile.gettempdir(), "sf-rt-written.sql"))
                        return 1
                    code, out_b, _ = importing(f"mysql://root@127.0.0.1:{b.port}", "design_b", None)
                    if code:
                        return 1
                    rows_b = rows_of(store, tables, design_id("design_b"))
                    print("  pass  written into a fresh server and read again", flush=True)
                    found = differences(normal(rows_a), normal(rows_b))
                    if found:
                        failures.append("the designs")
                        counts = {}
                        for t, why in found:
                            counts[t] = counts.get(t, 0) + 1
                            if not private:
                                print(f"    differs  {t}: {why}")
                        if private:
                            for t, n in sorted(counts.items()):
                                print(f"    differs  {t}: {n} differences")
                    if a is not None:
                        version_57 = VERSION == "5.7"
                        da, db = ddl(a, rows_a, version_57), ddl(b, rows_b, version_57)
                        same = [k for k in da if da[k] == db.get(k)]
                        ok = len(same) == len(da)
                        print(f"  {'pass' if ok else 'FAIL'}  SHOW CREATE identical on A and B for {len(same)} of {len(da)} objects")
                        differing = [k for k in da if da[k] != db.get(k)]
                        if differing:
                            failures.append("SHOW CREATE")
                        for k in ([] if private else differing[:8]):
                            la, lb = da[k].split("\n"), (db.get(k) or "").split("\n")
                            first = next((i for i, (x, y) in enumerate(zip(la, lb)) if x != y), min(len(la), len(lb)))
                            print(f"    differs  {k} line {first + 1}:\n      A {la[first] if first < len(la) else '(end)'}\n"
                                  f"      B {lb[first] if first < len(lb) else '(end)'}")
                        if private and differing:
                            kinds = {}
                            for k in differing:
                                kinds[k.split(':')[0]] = kinds.get(k.split(':')[0], 0) + 1
                            print("    differs  " + ", ".join(f"{n} {kind}s" for kind, n in sorted(kinds.items())))
            finally:
                if server_a is not None:
                    server_a.__exit__()
    finally:
        shutil.rmtree(folder, ignore_errors=True)
    if failures:
        print(f"FAIL  round trip on {SERVER}: {', '.join(failures)}")
        return 1
    print(f"pass  round trip on {SERVER}: the two designs are equal")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Failed as e:
        print(f"FAIL  {e}")
        sys.exit(1)
