#!/usr/bin/env python3
"""The proof of tools/local/spec_product_check.py, the product against the spec, on a container of its own: the source
installed whole must hold every decision checked (exit 0); then one thing is broken for each decision, on that
container alone, as the superuser, and each must be named under its decision and the run fail. The container is
dropped after.

  python3 tools/local/test_spec_product_check.py
"""
import os
import re
import secrets
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.dirname(HERE))
from sf import source_loader  # noqa: E402
from sf.store_container import Store  # noqa: E402

# (decision, what is broken, the statement breaking it, what the check must print under that decision)
BROKEN = [
    ("uuidv7-everywhere", "an id with no default", "ALTER TABLE ui.categories ALTER COLUMN id DROP DEFAULT;", "ui.categories.id"),
    ("uuidv7-everywhere", "an identity id", "CREATE TABLE ui.zz_counter (id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY);", "ui.zz_counter.id"),
    ("uuidv7-everywhere", "a reference no index leads with", "DROP INDEX ui.category_members_category;", "category_members_design_category_fkey"),
    ("log-and-current-model", "a reference between a design's rows checked at once",
     "ALTER TABLE ui.category_members ALTER CONSTRAINT category_members_design_category_fkey NOT DEFERRABLE;", "category_members_design_category_fkey"),
    ("database-per-schema", "a second database", "", "zz_other"),
    ("database-per-schema", "a table of a design with no column design", "", "ui.zz_counter"),
    ("database-roles", "a service account that cannot sign in", "ALTER ROLE ui_service NOLOGIN;", "ui_service"),
    ("owner-namespaces", "a table owned by another namespace's owner", "ALTER TABLE ui.categories OWNER TO cortex_owner;", "ui.categories"),
    ("order-keys", "a place the server's catalog gives, made numeric",
     "ALTER TABLE cortex.index_parts ALTER COLUMN \"position\" TYPE numeric;", "cortex.index_parts.position"),
    ("fence-per-statement", "a policy that fences by nothing", "CREATE POLICY zz_open ON ui.categories USING (design IS NOT NULL);", "ui.categories zz_open"),
    ("kind-parts", "objects that name no declared kind", "ALTER TABLE cortex.objects DROP CONSTRAINT objects_engine_kind_fkey;", "cortex.objects"),
    ("uuidv7-log", "a log with no id made by the database", "ALTER TABLE cortex.row_changes ALTER COLUMN id DROP DEFAULT;", "cortex.row_changes.id"),
    ("every-change-in-a-turn", "an operation with no turn", "ALTER TABLE cortex.operations ALTER COLUMN turn DROP NOT NULL;", "cortex.operations.turn"),
    ("reject-keeps", "an account that may delete a turn", "GRANT DELETE ON cortex.turns TO cortex_service;", "cortex.turns"),
    ("plugin-writes", "another account that may write a plugin's table", "GRANT INSERT ON ui.categories TO cortex_agent;", "ui.categories"),
    ("typed-core", "an engine's option as JSON", "ALTER TABLE engine_mysql.tables ADD COLUMN zz_options jsonb;", "engine_mysql.tables.zz_options"),
    ("one-open-turn", "no index holding one open turn", "DROP INDEX cortex.turns_one_open;", "cortex.turns"),
    ("turn-lease", "an open turn with no lease required", "ALTER TABLE cortex.turns DROP CONSTRAINT turns_open_has_lease_check;", "cortex.turns.lease_until"),
    ("undo-states", "no record of the turn undone", "ALTER TABLE cortex.operations RENAME COLUMN undoes TO zz_undoes;", "cortex.operations.undoes"),
    ("knowledge-vectors", "an embedding required", "ALTER TABLE knowledge.passages DROP CONSTRAINT passages_check; ALTER TABLE knowledge.passages ALTER COLUMN embedding SET NOT NULL;",
     "knowledge.passages.embedding"),
    ("knowledge-global-tables", "a knowledge table of a design", "ALTER TABLE knowledge.sources ADD COLUMN design uuid;", "knowledge.sources"),
    ("connection-profiles", "a column holding a password", "ALTER TABLE engine_mysql.connections ADD COLUMN password text;", "engine_mysql.connections.password"),
    ("exact-migration", "no password hash kept", "ALTER TABLE engine_mysql.accounts RENAME COLUMN auth_string TO zz_auth;", "engine_mysql.accounts.auth_string"),
]


def main():
    bad = []

    def check(ok, what, detail=""):
        print(f"  {'pass' if ok else 'FAIL'}  {what}" + ("" if ok else f": {detail[-1500:]}"), flush=True)
        if not ok:
            bad.append(what)

    pw = secrets.token_urlsafe(24)
    with Store("sf-spec-proof", published=True) as store:
        source_loader.install_all(store, {"cortex_reader": pw})

        def run():
            r = subprocess.run([sys.executable, os.path.join(HERE, "spec_product_check.py"), "--host", "127.0.0.1", "--port", store.port,
                                "--user", "cortex_reader", "--accounts-file", "/nonexistent"],
                               capture_output=True, text=True, env=dict(os.environ, PGPASSWORD=pw))
            return r.returncode, r.stdout + r.stderr

        code, out = run()
        check(code == 0 and "pass  the product against the spec: 0 places" in out, "the source installed whole holds every decision checked", out)
        store.sql("CREATE DATABASE zz_other;", db="postgres")
        for _, what, sql, _ in BROKEN:
            if sql:
                store.sql(sql)
        code, out = run()
        check(code == 1, "with one thing broken for each decision, the run fails", out)
        sections = re.split(r"^== ", out, flags=re.M)
        for decision, what, _, needle in BROKEN:
            found = any(s.startswith(decision + ":") and re.search(rf"^  NOT +.*{re.escape(needle)}", s, re.M) for s in sections)
            check(found, f"{decision} names {what} ({needle})", "\n".join(s[:600] for s in sections if s.startswith(decision + ":")))
    print(f"{'pass' if not bad else 'FAIL'}  the product against the spec, its proof: {len(bad)} findings")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
