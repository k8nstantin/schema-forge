#!/usr/bin/env python3
"""The proof of tools/local/schema_consistency_check.py, the schema QA, on a container of its own: a clean schema
(qa_good) must have no finding; planted defects (qa_bad, qa_bad2: one or more for every check that reads the catalog)
must each be found by its check, and the run must fail. Checks 19 and 20 read the repository's own source and are
proved by the circle (tools/local/test_schema_update.py). The container is dropped after.

  python3 tools/local/test_schema_consistency_check.py
"""
import os
import re
import secrets
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.dirname(HERE))
from sf.store_container import Store  # noqa: E402

SETUP = """
CREATE ROLE qa_reader LOGIN PASSWORD '{pw}';
CREATE ROLE qa_good_owner; CREATE ROLE qa_bad_owner; CREATE ROLE qa_bad2_owner;
CREATE DATABASE schema_forge;
"""

SCHEMAS = """
CREATE SCHEMA qa_good AUTHORIZATION qa_good_owner;
CREATE SCHEMA qa_bad AUTHORIZATION qa_bad_owner;
CREATE SCHEMA qa_bad2 AUTHORIZATION qa_bad2_owner;
GRANT USAGE ON SCHEMA qa_good, qa_bad, qa_bad2 TO qa_reader;

-- clean: keys named by PostgreSQL's convention, every foreign key indexed, every table and column commented
SET ROLE qa_good_owner;
CREATE TABLE qa_good.parents (id uuid PRIMARY KEY, design uuid NOT NULL, made_at timestamptz NOT NULL);
CREATE TABLE qa_good.children (id uuid PRIMARY KEY, design uuid NOT NULL,
  parent uuid NOT NULL REFERENCES qa_good.parents (id) ON DELETE CASCADE);
CREATE INDEX children_parent ON qa_good.children (parent);
COMMENT ON TABLE qa_good.parents IS 'p'; COMMENT ON COLUMN qa_good.parents.id IS 'p'; COMMENT ON COLUMN qa_good.parents.design IS 'p';
COMMENT ON COLUMN qa_good.parents.made_at IS 'p';
COMMENT ON TABLE qa_good.children IS 'c'; COMMENT ON COLUMN qa_good.children.id IS 'c'; COMMENT ON COLUMN qa_good.children.design IS 'c';
COMMENT ON COLUMN qa_good.children.parent IS 'c';
ALTER TABLE qa_good.parents ENABLE ROW LEVEL SECURITY; ALTER TABLE qa_good.children ENABLE ROW LEVEL SECURITY;
GRANT SELECT ON ALL TABLES IN SCHEMA qa_good TO qa_reader;
RESET ROLE;

-- planted: one or more defects for every check
SET ROLE qa_bad_owner;
CREATE TABLE qa_bad.nopk (id uuid);                                                                    -- 1
CREATE TABLE qa_bad.held (id uuid PRIMARY KEY, design uuid NOT NULL, kind text);                      -- a table a design holds
CREATE TABLE qa_bad.catalog (id bigint PRIMARY KEY, kind integer);                                     -- 4: kind text and integer
CREATE TABLE qa_bad.child (id uuid PRIMARY KEY,
  held uuid REFERENCES qa_bad.held (id) ON DELETE CASCADE,                                             -- 2: no index
  held_too uuid REFERENCES qa_bad.held (id) ON DELETE SET NULL,                                        -- 18: cascade and set null to held
  cat integer REFERENCES qa_bad.catalog (id),                                                          -- 3: integer to bigint; 21: no index
  seen_at timestamp,                                                                                   -- 6, 27
  label varchar(20),                                                                                   -- 7
  amount numeric,                                                                                      -- 24
  a int, b int,
  CONSTRAINT oddly_named CHECK (a > 0),                                                                -- 25
  CONSTRAINT child_id_a_key UNIQUE (id, a));                                                           -- 23
CREATE INDEX child_a ON qa_bad.child (a); CREATE INDEX child_a_b ON qa_bad.child (a, b);              -- 22
CREATE INDEX child_b ON qa_bad.child (b); CREATE INDEX child_b_again ON qa_bad.child (b);             -- 10
CREATE INDEX zz_somewhere ON qa_bad.child (label);                                                     -- 26
CREATE TABLE qa_bad.pair (x int, y int, PRIMARY KEY (x, y));                                           -- 28
ALTER TABLE qa_bad.pair ADD CONSTRAINT pair_x_check CHECK (x > 0) NOT VALID;                           -- 15
-- 12: qa_bad.held has a column design and row security off
CREATE TABLE qa_bad.hidden (id uuid PRIMARY KEY);                                                      -- 16: no grant
CREATE SEQUENCE qa_bad.loose;                                                                          -- 17
CREATE FUNCTION qa_bad.anyone() RETURNS int LANGUAGE sql AS 'SELECT 1';                                -- 8: PUBLIC executes
CREATE FUNCTION qa_bad.nobody() RETURNS int LANGUAGE sql AS 'SELECT 2';                                -- 9: nothing reaches it
REVOKE ALL ON FUNCTION qa_bad.nobody() FROM PUBLIC;
CREATE FUNCTION qa_bad.definer() RETURNS int LANGUAGE sql SECURITY DEFINER AS 'SELECT 3';              -- 14
REVOKE ALL ON FUNCTION qa_bad.definer() FROM PUBLIC;
GRANT SELECT ON qa_bad.nopk, qa_bad.held, qa_bad.catalog, qa_bad.child, qa_bad.pair TO qa_reader;
RESET ROLE;
CREATE TABLE qa_bad.stray (id uuid PRIMARY KEY);                                                       -- 11: owned by the superuser
GRANT SELECT ON qa_bad.stray TO qa_reader;

-- 13: a trigger two of three tables have
SET ROLE qa_bad2_owner;
CREATE FUNCTION qa_bad2.stamp() RETURNS trigger LANGUAGE plpgsql SET search_path = '' AS 'BEGIN RETURN NEW; END';
REVOKE ALL ON FUNCTION qa_bad2.stamp() FROM PUBLIC;
CREATE TABLE qa_bad2.one (id uuid PRIMARY KEY); CREATE TABLE qa_bad2.two (id uuid PRIMARY KEY); CREATE TABLE qa_bad2.three (id uuid PRIMARY KEY);
CREATE TRIGGER stamp BEFORE INSERT ON qa_bad2.one FOR EACH ROW EXECUTE FUNCTION qa_bad2.stamp();
CREATE TRIGGER stamp BEFORE INSERT ON qa_bad2.two FOR EACH ROW EXECUTE FUNCTION qa_bad2.stamp();
GRANT SELECT ON ALL TABLES IN SCHEMA qa_bad2 TO qa_reader;
RESET ROLE;
"""

PLANTED = {1: "qa_bad.nopk", 2: "child_held_fkey", 3: "qa_bad.child.cat", 4: "kind", 5: "qa_bad.", 6: "qa_bad.child.seen_at",
           7: "qa_bad.child.label", 8: "qa_bad.anyone()", 9: "qa_bad.nobody()", 10: "child_b", 11: "qa_bad.stray", 12: "qa_bad.held",
           13: "qa_bad2.three", 14: "qa_bad.definer()", 15: "pair_x_check", 16: "qa_bad.hidden", 17: "qa_bad.loose",
           18: "qa_bad.held", 21: "child_cat_fkey", 22: "child_a leads", 23: "child_id_a_key", 24: "qa_bad.child.amount",
           25: "oddly_named", 26: "zz_somewhere", 27: "qa_bad.child.seen_at", 28: "qa_bad.pair"}


def main():
    bad = []

    def check(ok, what, detail=""):
        print(f"  {'pass' if ok else 'FAIL'}  {what}" + ("" if ok else f": {detail[-1500:]}"), flush=True)
        if not ok:
            bad.append(what)

    pw = secrets.token_urlsafe(24)
    with Store("sf-qa-proof", published=True) as store:
        store.sql(SETUP.format(pw=pw), db="postgres")
        store.sql(SCHEMAS)

        def qa(schemas):
            r = subprocess.run([sys.executable, os.path.join(HERE, "schema_consistency_check.py"), "--host", "127.0.0.1", "--port", store.port,
                                "--user", "qa_reader", "--accounts-file", "/nonexistent", "--schemas", schemas, "--no-log",
                                "--accepted", "/nonexistent.toml"], capture_output=True, text=True, env=dict(os.environ, PGPASSWORD=pw))
            return r.returncode, r.stdout + r.stderr

        code, out = qa("qa_good")
        opened = re.findall(r"^== (\d+)\. .*: (\d+) open", out, re.M)
        check(code == 0 and opened and all(n == "0" for _, n in opened), f"the clean schema: no finding in {len(opened)} checks, exit 0", out)

        code, out = qa("qa_bad,qa_bad2")
        check(code == 1 and "FAIL  schema QA" in out, "the planted schemas: the run fails", out)
        sections = dict(re.findall(r"^== (\d+)\. [^\n]*\n((?:  .*\n?)*)", out, re.M))
        for n, needle in sorted(PLANTED.items()):
            body = sections.get(str(n), "")
            check(needle in body, f"check {n} finds its planted defect ({needle})", f"check {n} printed:\n{body or '(nothing)'}")
    print(f"{'pass' if not bad else 'FAIL'}  schema QA proof: {len(bad)} findings")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
