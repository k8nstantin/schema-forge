#!/usr/bin/env python3
"""engine_mysql's live part proven against real servers (task SF-88, step 3), at most two servers at a time (lesson
parallel-proofs-overload):

  1. a store: PostgreSQL 18 in a container, schema_forge installed as the installer makes it, an accounts file
  2. for each server: A, a container of the image publishing its port on 127.0.0.1, the samples loaded (as
     tools/app/mysql_round_trip.py loads them), and an account `limited` that may run the samples' routines but not read
     their bodies; beside the first, a server of a version the cortex does not declare
  3. the Rust proofs of engines/mysql/tests/live_connection_proofs.rs against A (the test, the rights step, the
     inventory, partial reads, the statements told), each counted by the line it prints when it proved its item
  4. B, a second container of the image with the samples: for each partial read, the objects it chose dropped (foreign
     key checks off, as a dump does), its design's SQL (schema-forge write) loaded, and every chosen object's SHOW CREATE
     on B compared with A's (a CREATE DATABASE of a database B already holds is the one refusal allowed)

  python3 tools/app/live_connection_proofs.py [--server IMAGE ...] [--undeclared IMAGE]

--server defaults to mysql:5.7, mysql:8.0, mysql:8.4 and percona/percona-server:8.0; --undeclared to mysql:8.3, a
version engine mysql does not declare. Exit 0 when every proof passed on every server.
"""
import os
import secrets
import shutil
import socket
import subprocess
import sys
import tempfile
import time

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
sys.path.insert(0, os.path.dirname(HERE))
from sf.plugin_installer import install_all, package, plugin_folders  # noqa: E402
from sf.server_containers import MySQL  # noqa: E402
from sf.store_container import Store, docker  # noqa: E402

ARGS = sys.argv[1:]
SERVERS = [ARGS[i + 1] for i, a in enumerate(ARGS) if a == "--server"] or [
    "mysql:5.7", "mysql:8.0", "mysql:8.4", "percona/percona-server:8.0"]
UNDECLARED = ARGS[ARGS.index("--undeclared") + 1] if "--undeclared" in ARGS else "mysql:8.3"
SAMPLES = os.path.join(ROOT, "tools", "mysql", "samples")
BINARY = os.path.join(ROOT, "target", "debug", "schema-forge")
CORTEX = ("cortex_service", "cortex_agent", "cortex_reader")
# random, and of every class the samples' validate_password component asks for (upper, lower, a digit, a special)
LIMITED_PASSWORD = secrets.token_urlsafe(18) + "Aa9#"
# the items engines/mysql/tests/live_connection_proofs.rs proves, each printing "proved <item> on <image>"
RUST_ITEMS = [
    "the test passes every step as root",
    "the test fails at reach secure sign in or version each at its own step",
    "the rights step names each kind the account cannot read and never judges the account",
    "the inventory lists every object of the samples with what it needs",
    "the inventory and the read tell every role from every account alike",
    "a partial read stores exactly the objects chosen each written as in a read of everything",
    "every statement a read sends is reported to its step as it is sent",
]
WRITTEN = "a partial read written into a server holding what it left out gives the source's show create"


class Published(MySQL):
    """A server of tools/sf/server_containers.py's MySQL that also publishes its port on 127.0.0.1, for the engine to
    reach."""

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


def samples(image):
    """The files loaded into a server of the image, in order: as tools/app/mysql_round_trip.py loads them."""
    tag = image.split(":")[1]
    version = tuple(int(x) for x in tag.split(".")[:2])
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
    percona = os.path.join(SAMPLES, f"schema-objects-percona-{tag}.sql")
    if "percona" in image and os.path.exists(percona):
        files.append(percona)
    return files


def loaded(server):
    for f in samples(server.image):
        server.load(f)
    return server


def free_port():
    """A port of 127.0.0.1 nothing listens on: taken from the system, then let go."""
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        return str(s.getsockname()[1])


def check(results, ok, label, detail=""):
    results.append((label, ok))
    print(f"  {'pass' if ok else 'FAIL'}  {label}" + (f": {detail}" if detail and not ok else ""), flush=True)
    return ok


def quote(name):
    return "`" + name.replace("`", "``") + "`"


def account(name):
    user, host = name.rsplit("@", 1)
    return f"'{user}'@'{host}'"


IN_A_DATABASE = {"mysql/table": "TABLE", "mysql/view": "VIEW", "mysql/procedure": "PROCEDURE",
                 "mysql/function": "FUNCTION", "mysql/event": "EVENT", "mysql/library": "LIBRARY"}


def drop_statement(kind, namespace, name):
    """The statement that drops a chosen object; None for one that goes with its table (a trigger); "" for a kind
    this tool does not drop."""
    if kind == "mysql/trigger":
        return None
    if kind in IN_A_DATABASE:
        return f"DROP {IN_A_DATABASE[kind]} {quote(namespace)}.{quote(name)}"
    if kind == "mysql/account":
        return f"DROP USER {account(name)}"
    if kind == "mysql/role":
        return f"DROP ROLE {account(name)}"
    return ""


def show_statements(kind, namespace, name):
    """What the server says of an object: its SHOW CREATE, and an account's grants."""
    if kind == "mysql/trigger":
        return [f"SHOW CREATE TRIGGER {quote(namespace)}.{quote(name)}"]
    if kind in IN_A_DATABASE and kind != "mysql/library":
        return [f"SHOW CREATE {IN_A_DATABASE[kind]} {quote(namespace)}.{quote(name)}"]
    if kind in ("mysql/account", "mysql/role"):
        return [f"SHOW CREATE USER {account(name)}", f"SHOW GRANTS FOR {account(name)}"]
    return []


def written_into_b(results, image, a, store_args, manifest):
    """The fourth part: each partial read's SQL written into B, which holds what the read left out."""
    with Published(image, name="sf-live-b") as b:
        loaded(b)
        for line in open(manifest, encoding="utf-8").read().splitlines():
            case, design, *objects = line.split("\t")
            keys = [o.split("|", 2) for o in objects]
            drops = [s for s in (drop_statement(k, ns, n) for k, ns, n in keys) if s]
            unknown = [k for k, ns, n in keys if drop_statement(k, ns, n) == ""]
            if unknown:
                check(results, False, f"{WRITTEN} ({case} on {image})", f"kinds the tool does not drop: {unknown}")
                continue
            # a read-only database refuses a drop: its READ ONLY lifted first, which the written SQL sets again at its end
            namespaces = sorted({ns for _, ns, _ in keys if ns})
            frozen = []
            if namespaces and b.json("SELECT COUNT(*) FROM information_schema.TABLES WHERE TABLE_SCHEMA = "
                                     "'information_schema' AND TABLE_NAME = 'SCHEMATA_EXTENSIONS'"):
                listed = ", ".join("'" + ns.replace("'", "''") + "'" for ns in namespaces)
                frozen = b.json("SELECT JSON_ARRAYAGG(SCHEMA_NAME) FROM information_schema.SCHEMATA_EXTENSIONS "
                                f"WHERE OPTIONS LIKE '%READ ONLY=1%' AND SCHEMA_NAME IN ({listed})") or []
            b.sql("SET FOREIGN_KEY_CHECKS = 0;\n" + "".join(f"ALTER SCHEMA {quote(ns)} READ ONLY = 0;\n" for ns in frozen)
                  + "".join(s + ";\n" for s in drops))
            r = subprocess.run([BINARY, "write", "--design", design, *store_args], cwd=ROOT, capture_output=True, text=True)
            if r.returncode:
                check(results, False, f"{WRITTEN} ({case} on {image})", f"schema-forge write: {r.stdout[-400:]}")
                continue
            loading = docker("exec", "-i", b.name, "mysql", "-uroot", "--force", MySQL.CLIENT,
                             stdin="SET FOREIGN_KEY_CHECKS = 0;\n" + r.stdout)
            refusals = [e for e in loading.stderr.splitlines() if e.startswith("ERROR")]
            other = [e for e in refusals if not e.startswith("ERROR 1007 ")]
            if other:
                check(results, False, f"{WRITTEN} ({case} on {image})", "; ".join(other)[:600])
                continue
            differ = []
            for k, ns, n in keys:
                for statement in show_statements(k, ns, n):
                    on_a, on_b = a.rows([statement]), b.rows([statement])
                    if on_a != on_b:
                        differ.append(f"{statement}\n    A: {on_a}\n    B: {on_b}")
            check(results, not differ, f"{WRITTEN} ({case} on {image}: {len(keys)} objects)", "\n".join(differ)[:2000])


def prove(results, image, store, accounts_file, first):
    store_args = ["--host", "127.0.0.1", "--port", store.port, "--accounts-file", accounts_file]
    out = tempfile.mkdtemp(prefix="sf-live-")
    try:
        with Published(image, name="sf-live-a") as a:
            loaded(a)
            a.sql(f"CREATE USER 'limited'@'%' IDENTIFIED BY '{LIMITED_PASSWORD}';\n"
                  "GRANT SELECT, EXECUTE ON shop.* TO 'limited'@'%';\n")
            env = {"SF_TEST_HOST": "127.0.0.1", "SF_TEST_PORT": store.port, "SF_TEST_ACCOUNTS": accounts_file,
                   "SF_LIVE_IMAGE": image, "SF_LIVE_PORT": a.port, "SF_LIVE_CLOSED_PORT": free_port(),
                   "SF_LIVE_EMPTY_PASSWORD": "", "SF_LIVE_WRONG_PASSWORD": "not-the-password",
                   "SF_LIVE_LIMITED_PASSWORD": LIMITED_PASSWORD, "SF_LIVE_OUT": out}
            undeclared = Published(UNDECLARED, name="sf-live-undeclared").__enter__() if first else None
            try:
                if undeclared:
                    env["SF_LIVE_UNDECLARED_PORT"] = undeclared.port
                print(f"== the Rust proofs against {image}", flush=True)
                r = subprocess.run(["cargo", "test", "--locked", "-p", "schema-forge-engine-mysql", "--test",
                                    "live_connection_proofs", "--", "--include-ignored", "--test-threads=1", "--nocapture"],
                                   cwd=ROOT, env=dict(os.environ, **env), capture_output=True, text=True)
            finally:
                if undeclared:
                    undeclared.__exit__(None, None, None)
            text = r.stdout + r.stderr
            check(results, r.returncode == 0, f"cargo test of the live proofs on {image}", text[-3000:])
            for item in RUST_ITEMS:
                check(results, f"proved {item} on {image}" in text, f"{item} ({image})")
            if first:
                check(results, f"proved version fails at its own step on {image}" in text,
                      f"the version step fails on {UNDECLARED}, a version the cortex does not declare")
            # libtest writes a test's first line of output after its own "test <name> ... "
            for line in text.splitlines():
                if "partial read " in line:
                    print(f"  note  {line[line.index('partial read '):]}")
            manifest = os.path.join(out, "partial_reads.tsv")
            if check(results, os.path.exists(manifest), f"the partial reads' manifest ({image})"):
                written_into_b(results, image, a, store_args, manifest)
    finally:
        shutil.rmtree(out, ignore_errors=True)


def main():
    results = []
    print("== build: the binary and the tests", flush=True)
    if subprocess.run(["cargo", "build", "--locked", "--bin", "schema-forge"], cwd=ROOT).returncode:
        print("FAIL  the binary did not build")
        return 1
    with Store("sf-live-store", published=True) as store:
        plugins = [package(f)[0]["namespace"] for f in plugin_folders()]
        passwords = {a: secrets.token_urlsafe(24) for a in list(CORTEX) + [f"{ns}_service" for ns in plugins]}
        store.sql("".join(f"ALTER ROLE {a} PASSWORD '{passwords[a]}';\n" for a in CORTEX), db="postgres")
        install_all(store, passwords)
        folder = tempfile.mkdtemp(prefix="sf-live-accounts-")
        accounts_file = os.path.join(folder, "accounts.env")
        fd = os.open(accounts_file, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
        with os.fdopen(fd, "w") as f:
            f.write("".join(f"{a.upper()}_PASSWORD={p}\n" for a, p in passwords.items()))
        try:
            for n, image in enumerate(SERVERS):
                print(f"== {image}", flush=True)
                prove(results, image, store, accounts_file, first=(n == 0))
        finally:
            shutil.rmtree(folder, ignore_errors=True)
    failed = [label for label, ok in results if not ok]
    print(f"{'pass' if not failed else 'FAIL'}  live connection proofs: {len(results) - len(failed)} of {len(results)} "
          f"on {', '.join(SERVERS)}")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
