"""The stack the app's proofs run on, made for one run and removed after: a store installed from the source in a
container (its accounts with passwords made for the run), a MySQL server in a container loaded with the repository's
samples and an account sf_reader made for the run, axon started on both, a connection to the server through axon
(its password named as an environment variable), and the UI's development server pointed at axon for a Playwright
script of tools/ui. Used by tools/app/workspace_proof.py and the proofs after it; nothing is kept.

  with Stack() as st:  st.axon.call(...); st.load("shop"); st.browser("script.mjs", plan)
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
from sf.cortex_test_fixture import in_turn  # noqa: E402
from sf.server_containers import MySQL  # noqa: E402
from sf.shared_model_catalog import drop_outside_keys, model_sql, mysql_model, q, uuid7  # noqa: E402
from sf.source_loader import ROOT, install_all  # noqa: E402
from sf.store_container import Store  # noqa: E402

SAMPLES = os.path.join(ROOT, "tools", "mysql", "samples")


class Stack:
    def __init__(self, name, image="mysql:8.0", samples=("schema-objects-mysql-5.7.sql", "schema-objects-mysql-8.0.sql")):
        self.name, self.image, self.samples = name, image, samples
        self.reader_pw = secrets.token_urlsafe(18)
        self.store = self.my = self.proc = self.axon = None
        self.out = ""

    def __enter__(self):
        if not os.path.exists(BIN):
            raise SystemExit(f"FAIL  {BIN} is not built: python3 tools/app/app_build.py --server")
        passwords = {a: secrets.token_urlsafe(18) for a in ACCOUNTS}
        accounts = tempfile.NamedTemporaryFile("w", suffix=".env", delete=False)
        os.chmod(accounts.name, 0o600)
        accounts.write("".join(f"{a.upper()}_PASSWORD={p}\n" for a, p in passwords.items()))
        accounts.close()
        self.accounts = accounts.name
        try:
            self.store = Store(self.name, published=True).__enter__()
            install_all(self.store, passwords)
            self.my = MySQL(self.image, name=f"{self.name}-mysql", publish=True).__enter__()
            for f in self.samples:
                self.my.load(os.path.join(SAMPLES, f))
            self.my.sql(f"CREATE USER 'sf_reader'@'%' IDENTIFIED BY '{self.reader_pw}';\n"
                        "GRANT SELECT, SHOW VIEW, TRIGGER, EVENT, SHOW_ROUTINE ON *.* TO 'sf_reader'@'%';\n")
            self.port = free_port()
            env = dict(os.environ, SF_STORE_PORT=str(self.store.port), SF_ACCOUNTS_FILE=self.accounts, SF_PROOF_READER=self.reader_pw)
            env.pop("SF_STORE_PASSWORD", None)
            self.proc = subprocess.Popen([BIN, "serve", "--port", str(self.port)], env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
            self.axon = Axon(self.port)
            for _ in range(150):
                try:
                    self.axon.call("GET", "/api/health")
                    break
                except OSError:
                    if self.proc.poll() is not None:
                        raise SystemExit(f"FAIL  axon stopped: {self.proc.stdout.read()}")
                    time.sleep(0.1)
            status, made = self.axon.call("POST", "/api/connections", {"engine": "mysql", "name": "proof-reader", "secret_env": "SF_PROOF_READER",
                                                                       "values": {"host": "127.0.0.1", "port": self.my.port, "user_name": "sf_reader", "tls": "required"}})
            if status != 201:
                raise SystemExit(f"FAIL  the proof's connection was not saved: {made}")
            self.connection = made["id"]
        except BaseException:
            self.__exit__(None, None, None)
            raise
        return self

    def __exit__(self, *exc):
        if self.proc:
            self.proc.terminate()
            self.out = self.proc.communicate(timeout=10)[0]
        if self.my:
            self.my.__exit__(None, None, None)
        if self.store:
            self.store.__exit__(None, None, None)
        if os.path.exists(self.accounts):
            os.unlink(self.accounts)

    def load(self, namespace, name=None):
        """One database of the server's catalog written into a new design, as tools/ui/sample_design_load.py writes
        the sample: read with the reader the cortex's samples proof proves, written as cortex_service in one import
        turn. No capture row: a capture is Sonar's (docs/reading_a_source.xml), and until Sonar is built a proof's
        design comes in as a dump's would. A namespace the server does not have makes an empty design. Answers
        (objects written, the design's id)."""
        objs = drop_outside_keys({k: v for k, v in mysql_model(self.my).items() if k[0] == namespace})
        design, branch = uuid7(), uuid7()
        before = (f"INSERT INTO cortex.designs (id, name, engine, engine_version, flavor) VALUES "
                  f"('{design}', {q(name or namespace)}, 'mysql', '{self.image.split(':')[1]}', 'mysql');\n"
                  f"INSERT INTO cortex.branches (id, design, name) VALUES ('{branch}', '{design}', 'main');")
        self.store.sql(in_turn(design, branch, "\n".join(model_sql(design, "mysql", objs)), kind="import", op_kind="import", before=before))
        return len(objs), design

    def browser(self, script, plan, shots=None):
        """The UI's development server pointed at axon and a Playwright script of tools/ui run on it: what it saw (its
        last line, JSON) and how it ran."""
        ui_port = free_port()
        ui = subprocess.Popen([shutil.which("npx"), "vite", "--host", "127.0.0.1", "--port", str(ui_port), "--strictPort"], cwd=os.path.join(ROOT, "ui"),
                              env=dict(os.environ, SF_API=f"http://127.0.0.1:{self.port}"), stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        try:
            for _ in range(150):
                try:
                    urllib.request.urlopen(f"http://127.0.0.1:{ui_port}/", timeout=2)
                    break
                except OSError:
                    time.sleep(0.2)
            else:
                raise SystemExit(f"FAIL  the UI's development server did not answer on 127.0.0.1:{ui_port}")
            run = subprocess.run(["node", os.path.join(ROOT, "tools", "ui", script), f"http://127.0.0.1:{ui_port}", plan], capture_output=True, text=True,
                                 timeout=300, env=dict(os.environ, SF_SHOTS=os.path.abspath(shots)) if shots else None)
        finally:
            ui.terminate()
            ui.wait(timeout=10)
        try:
            return json.loads(run.stdout.strip().splitlines()[-1]), run
        except (ValueError, IndexError):
            return {}, run


def checker():
    """A check that prints pass or FAIL and keeps each failure: (check, failures)."""
    bad = []

    def check(ok, what, detail=""):
        print(f"  {'pass' if ok else 'FAIL'}  {what}" + ("" if ok else f": {str(detail)[:900]}"), flush=True)
        if not ok:
            bad.append(what)
    return check, bad
