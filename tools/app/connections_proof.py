#!/usr/bin/env python3
"""Proves Connections (specs/tasks/SF-208-ui-phases.xml, step 2) before it touches the owner's store: a store installed
from the source in a container, its accounts signing in with passwords made for this run, a MySQL 8.0 server in a
container with an account made for it, and axon started on both. Through axon's API alone: the engine's form; a
connection saved with its password named as an environment variable, and one with its password typed (kept in the
macOS keychain, its entry removed after); each tested through the five steps; a wrong password failing at sign_in and
a certificate that cannot be verified failing at secure, the steps after skipped; a form post, a name taken twice and
another Host refused. Then the UI in a browser (tools/ui/connections_click_through.mjs): a connection added through
the form and tested, its five steps on the page, its row on the list, the same name refused on the form, and one test
kept for one opening of the test page. The password is looked for in every row of the store, every answer and axon's
output, and must be in none. Everything made is removed after: the containers, the accounts file, the keychain entry.

  python3 tools/app/connections_proof.py
"""
import http.client
import json
import os
import secrets
import shutil
import socket
import subprocess
import sys
import tempfile
import time
import urllib.request

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
from sf.server_containers import MySQL  # noqa: E402
from sf.source_loader import ROOT, install_all  # noqa: E402
from sf.store_container import Store  # noqa: E402

BIN = os.path.join(ROOT, "target", "debug", "schema-forge")
ACCOUNTS = ["cortex_reader", "cortex_service", "engine_mysql_service"]
STEPS = ["reach", "secure", "sign_in", "version", "rights"]


def free_port():
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


class Axon:
    def __init__(self, port):
        self.port, self.answers = port, []

    def call(self, method, path, body=None, host=None, content_type="application/json"):
        c = http.client.HTTPConnection("127.0.0.1", self.port, timeout=60)
        data = body if isinstance(body, (bytes, str)) or body is None else json.dumps(body)
        headers = {"Host": host or f"127.0.0.1:{self.port}"}
        if data is not None:
            headers["Content-Type"] = content_type
        c.request(method, path, body=data, headers=headers)
        r = c.getresponse()
        text = r.read().decode()
        self.answers.append(text)
        try:
            return r.status, json.loads(text) if text else None
        except ValueError:
            return r.status, text


def main():
    if not os.path.exists(BIN):
        raise SystemExit(f"FAIL  {BIN} is not built: python3 tools/app/app_build.py --server")
    bad = []

    def check(ok, what, detail=""):
        print(f"  {'pass' if ok else 'FAIL'}  {what}" + ("" if ok else f": {str(detail)[:700]}"), flush=True)
        if not ok:
            bad.append(what)

    passwords = {a: secrets.token_urlsafe(18) for a in ACCOUNTS}
    mysql_password, wrong = secrets.token_urlsafe(18), secrets.token_urlsafe(18)
    keychain_ids, proc, out = [], None, ""
    accounts = tempfile.NamedTemporaryFile("w", suffix=".env", delete=False)
    os.chmod(accounts.name, 0o600)
    accounts.write("".join(f"{a.upper()}_PASSWORD={p}\n" for a, p in passwords.items()))
    accounts.close()
    store = Store("sf-connections", published=True).__enter__()
    try:
        install_all(store, passwords)
        print("  ready  a store installed from the source, its accounts with passwords made for this run", flush=True)
        with MySQL("mysql:8.0", name="sf-connections-mysql", publish=True) as my:
            my.sql(f"CREATE USER 'sf_tester'@'%' IDENTIFIED BY '{mysql_password}';\n"
                   "GRANT SELECT, SHOW VIEW, TRIGGER, EVENT, SHOW_ROUTINE ON *.* TO 'sf_tester'@'%';\n")
            print(f"  ready  a MySQL 8.0 server on 127.0.0.1:{my.port}, an account sf_tester made for this run", flush=True)
            port = free_port()
            env = dict(os.environ, SF_STORE_PORT=str(store.port), SF_ACCOUNTS_FILE=accounts.name,
                       SF_PROOF_MYSQL_PASSWORD=mysql_password, SF_PROOF_WRONG_PASSWORD=wrong)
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

            status, form = axon.call("GET", "/api/engines/mysql/form")
            check(status == 200 and {f["key"] for f in form["fields"]} >= {"host", "port", "tls", "user_name"}, "the engine's form: its fields as it declares them", form)
            status, _ = axon.call("GET", "/api/engines/nope/form")
            check(status == 404, "no form for an engine not installed", status)

            def add(name, tls="required", **secret):
                body = {"engine": "mysql", "name": name, "values": {"host": "127.0.0.1", "port": my.port, "user_name": "sf_tester", "tls": tls}, **secret}
                return axon.call("POST", "/api/connections", body)

            status, made = add("proof-env", secret_env="SF_PROOF_MYSQL_PASSWORD")
            check(status == 201 and "id" in made, "a connection saved, its password named as an environment variable", made)
            status, test = axon.call("POST", f"/api/connections/{made['id']}/test")
            outcomes = [s["outcome"] for s in test.get("steps", [])] if isinstance(test, dict) else []
            check(status == 200 and test["passed"] and [s["step"] for s in test["steps"]] == STEPS and outcomes == ["passed", "warned", "passed", "passed", "passed"],
                  f"its test: the five steps ({', '.join(f'{s['step']} {s['outcome']}' for s in test.get('steps', []))}); TLS required is warned", test)
            check(isinstance(test, dict) and (test.get("source_version") or "").startswith("8.0"), f"the server's version read: {test.get('source_version')}", test)

            status, made_kc = add("proof-keychain", secret=mysql_password)
            check(status == 201, "a connection saved, its password typed and kept in the keychain", made_kc)
            if status == 201:
                keychain_ids.append(made_kc["id"])
                found = subprocess.run(["security", "find-generic-password", "-s", "schema-forge", "-a", f"{made_kc['id']}/password"], capture_output=True, text=True)
                check(found.returncode == 0, "its entry is in the keychain: schema-forge, <id>/password", found.stderr)
                status, test = axon.call("POST", f"/api/connections/{made_kc['id']}/test")
                check(status == 200 and test["passed"], "its test signs in with the password from the keychain", test)

            status, made_w = add("proof-wrong", secret_env="SF_PROOF_WRONG_PASSWORD")
            status, test = axon.call("POST", f"/api/connections/{made_w['id']}/test")
            outcomes = [s["outcome"] for s in test["steps"]]
            check(not test["passed"] and outcomes == ["passed", "warned", "failed", "skipped", "skipped"] and "1045" in test["steps"][2]["said"],
                  f"a wrong password fails at sign_in, the steps after skipped: {test['steps'][2]['said']}", test)

            status, made_v = add("proof-verified", tls="verified", secret_env="SF_PROOF_MYSQL_PASSWORD")
            status, test = axon.call("POST", f"/api/connections/{made_v['id']}/test")
            outcomes = [s["outcome"] for s in test["steps"]]
            check(not test["passed"] and outcomes == ["passed", "failed", "skipped", "skipped", "skipped"],
                  f"a certificate that cannot be verified fails at secure: {test['steps'][1]['said'][:160]}", test)

            status, said = add("proof-env", secret_env="SF_PROOF_MYSQL_PASSWORD")
            check(status == 400 and "exists already" in str(said), "a name taken twice is refused, said plainly", said)
            status, said = axon.call("POST", "/api/connections", {"engine": "mysql", "name": "proof-none", "values": {"host": "127.0.0.1", "user_name": "x", "tls": "off"}})
            check(status == 400, "a connection with no password and no variable is refused", said)
            status, said = add("proof-store-secret", secret_env="SF_STORE_PASSWORD")
            check(status == 400 and "axon's own" in str(said), "axon's own store password cannot be named as a source's", said)
            status, _ = axon.call("POST", "/api/connections", "engine=mysql&name=x", content_type="application/x-www-form-urlencoded")
            check(status == 415, "a form post is refused: JSON alone is taken", status)
            status, _ = axon.call("POST", "/api/connections", {"engine": "mysql", "name": "x"}, host="evil.example:80")
            check(status == 403, "another Host's post is refused before anything is read", status)

            status, listed = axon.call("GET", "/api/connections")
            names = sorted(c["name"] for c in listed) if status == 200 else []
            env_row = next((c for c in listed if c["name"] == "proof-env"), {}) if status == 200 else {}
            check(names == ["proof-env", "proof-keychain", "proof-verified", "proof-wrong"] and env_row.get("points_to") == f"127.0.0.1:{my.port}"
                  and env_row.get("last_test", {}).get("passed") is True and len(env_row["last_test"]["steps"]) == 5,
                  "the list: every connection, where it points, its last test with its steps", listed)

            ui_port = free_port()
            ui = subprocess.Popen([shutil.which("npx"), "vite", "--host", "127.0.0.1", "--port", str(ui_port), "--strictPort"], cwd=os.path.join(ROOT, "ui"),
                                  env=dict(os.environ, SF_API=f"http://127.0.0.1:{port}"), stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            try:
                for _ in range(150):
                    try:
                        urllib.request.urlopen(f"http://127.0.0.1:{ui_port}/", timeout=2)
                        break
                    except OSError:
                        time.sleep(0.2)
                else:
                    raise SystemExit(f"FAIL  the UI's development server did not answer on 127.0.0.1:{ui_port}")
                run =subprocess.run(["node", os.path.join(ROOT, "tools", "ui", "connections_click_through.mjs"), f"http://127.0.0.1:{ui_port}",
                                      str(my.port), "sf_tester", "SF_PROOF_MYSQL_PASSWORD", "proof-ui"], capture_output=True, text=True, timeout=180)
            finally:
                ui.terminate()
                ui.wait(timeout=10)
            try:
                seen = json.loads(run.stdout.strip().splitlines()[-1])
            except (ValueError, IndexError):
                seen = {}
            check(run.returncode == 0 and seen, "the browser: Add connection, the form filled, ⚡ Test connection pressed", run.stderr[-700:])
            if seen:
                outcomes = [o for _, o in seen["steps"]]
                named = [t.split(":")[0] for t, _ in seen["steps"]]
                check(seen["banner"].startswith("✅ Connected to MySQL 8.0") and outcomes == ["passed", "warned", "passed", "passed", "passed"]
                      and named == [f"{i}. {s.replace('_', ' ')}" for i, s in enumerate(STEPS, 1)],
                      f"the browser: the test page shows the five steps as the server answered: {seen['banner'][:80]}", seen)
                check("proof-ui" in seen["row"] and f"127.0.0.1:{my.port}" in seen["row"] and "passed" in seen["row"],
                      f"the browser: the list shows the connection and its last test: {seen['row']}", seen)
                check("exists already" in seen["second_refusal"] and seen["address_after_refusal"] == "/#/connections/new",
                      f"the browser: the same name again is refused on the form: {seen['second_refusal']}", seen)
                check(not seen["console_errors"], "the browser: no error in the page's console up to the refusal", seen["console_errors"])
                check(len(seen["console_errors_on_refusal"]) == 1 and "400" in seen["console_errors_on_refusal"][0],
                      "the browser: the refusal logs axon's 400 alone", seen["console_errors_on_refusal"])
                tests = store.value("SELECT count(*) FROM cortex.connection_tests t JOIN cortex.workspace_connections c ON c.id = t.connection WHERE c.name = 'proof-ui'")
                check(tests.strip() == "1", f"the test page opened once keeps one test, though React's checks mount it twice: {tests.strip()}", tests)

            data = store.data()
            check(mysql_password not in data and wrong not in data, "the password is in no row of the store", "found in the store's rows")
            check(not any(mysql_password in a or wrong in a for a in axon.answers), "the password is in no answer of axon", "found in an answer")
    finally:
        if proc:
            proc.terminate()
            out = proc.communicate(timeout=10)[0]
        for cid in keychain_ids:
            subprocess.run(["security", "delete-generic-password", "-s", "schema-forge", "-a", f"{cid}/password"], capture_output=True)
        store.__exit__(None, None, None)
        os.unlink(accounts.name)
    check(mysql_password not in out and wrong not in out, "the password is not in axon's output", "found in axon's output")
    print(f"{'pass' if not bad else 'FAIL'}  connections: {len(bad)} findings")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
