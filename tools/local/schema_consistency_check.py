#!/usr/bin/env python3
"""Schema QA: an installed schema read against itself and against its source, for what is inconsistent, every
finding printed with its evidence, a score per category, and a log. Read only, signed in as a service account
(cortex_reader by default); nothing is changed. It is a step of the schema deployment's circle
(tools/local/schema_update.py): on the source before any container is made, on the tested container before the owner's
store, and on the owner's store at the end.

  keys and indexes
   1. tables without a primary key
   2. foreign keys to a table a design holds (cortex.designs, or a table with a design column) no index leads with:
      a delete of the parent scans the child
   3. foreign keys whose column's type is not the referenced column's
  10. indexes the same as another on the same table
  21. foreign keys to a catalog table (no design column) no index leads with
  22. indexes whose columns lead another index of the same table (neither unique)
  23. unique keys that hold the primary key's columns and no foreign key references, but UNIQUE (design, id), which
      every table of a design carries (decision database-per-schema)
  data types
   4. one column name, more than one type, across the schema's tables
   6. times without a time zone
   7. varchar or char columns
  24. numeric columns without a precision
  27. columns named *_at that are not timestamptz, and timestamptz columns not named *_at
  design
   5. tables and columns without a comment
  12. tables with a column design and row security off: every table a design holds is fenced (decision
      fence-per-statement)
  13. a schema's tables with a trigger most of the others have, missing on some
  18. foreign keys to one table with different ON DELETE actions
  28. primary keys that are not one column named id
  security
   8. functions any role may execute (no REVOKE ... FROM PUBLIC)
  11. tables and functions not owned by their schema's owner
  14. SECURITY DEFINER functions without a fixed search_path
  16. tables the reader cannot read
  integrity
   9. functions nothing reaches: a call graph from the roots (trigger functions, functions a policy, default, check or
      index names, functions a role the schema makes other than its owner is granted: the service accounts, and the
      owners that run the plug-in functions) through the functions each body names; the rest is dead, even where
      dead functions call each other
  15. constraints not validated, indexes not valid
  17. sequences no column owns
  naming
  25. constraints not named <table>_..._pkey, _fkey, _key, _check or _excl
  26. indexes (not a constraint's) not named for their table
  source (with the repository's schemas only)
  19. tables and functions installed with no source file, and source files with nothing installed
  20. schema/schema_load_order.txt against the files it names; paths named in comments (catalog and source) that are
      not in the repository

A finding the owner decided is by design is listed in schema/schema_consistency_accepted.toml (check, finding, reason,
decided): it is printed as accepted, never hidden; an accepted finding no longer found is itself a finding. The run
passes only with no finding unaccepted.

  python3 tools/local/schema_consistency_check.py --source
      the source installed into a container made for the run and dropped after it (tools/sf/source_loader.py)
  python3 tools/local/schema_consistency_check.py [--host 127.0.0.1] [--port 5432] [--user cortex_reader]
                                                  [--accounts-file ~/schema-forge-lab-private/local-accounts.env]
      an installed store (the owner's, or a deployment's container with its own accounts file)
  --schemas a,b reads those schemas alone (its proof's planted ones: tools/local/test_schema_consistency_check.py);
  PGPASSWORD, when set and no accounts file holds the user, is the user's password. --no-log writes no log.
  --accepted FILE reads the accepted findings from FILE instead. --accept-all-into FILE, for the circle's proof alone
  (tools/local/test_schema_update.py, on its own containers), writes every finding found into FILE as accepted by the
  proof, never by the owner, so the proof can go on past the gates it first proves refuse; it never writes the
  repository's file.

The log goes to ~/schema-forge-lab-private/schema-consistency/.
"""
import datetime
import os
import re
import secrets
import shutil
import subprocess
import sys
import tomllib

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
sys.path.insert(0, os.path.dirname(HERE))
from sf import source_loader  # noqa: E402
from sf.store_container import Store  # noqa: E402

ARGS = sys.argv[1:]
PSQL = os.environ.get("PSQL") or shutil.which("psql") or "/opt/homebrew/opt/postgresql@18/bin/psql"


def arg(name, default):
    return ARGS[ARGS.index(name) + 1] if name in ARGS and ARGS.index(name) + 1 < len(ARGS) else default


ACCEPTED = os.path.abspath(os.path.expanduser(arg("--accepted", os.path.join(ROOT, "schema", "schema_consistency_accepted.toml"))))


REPO_SCHEMAS = sorted(d for d in os.listdir(os.path.join(ROOT, "schema"))
                      if os.path.isfile(os.path.join(ROOT, "schema", d, "schema.sql")) and d not in ("extensions", "public"))
SCHEMAS = arg("--schemas", ",".join(REPO_SCHEMAS)).split(",")
IN = "(" + ", ".join(f"'{s}'" for s in SCHEMAS) + ")"
REL = f"c.relkind IN ('r', 'p') AND n.nspname IN {IN}"


class Conn:
    host = port = user = env = None


def rows(sql):
    r = subprocess.run([PSQL, "-h", Conn.host, "-p", str(Conn.port), "-U", Conn.user, "-d", "schema_forge", "-XAtq", "-F", "\t",
                        "-v", "ON_ERROR_STOP=1"], input=sql, capture_output=True, text=True, env=Conn.env)
    if r.returncode:
        raise SystemExit(f"FAIL  as {Conn.user}: {r.stderr.strip()[:600]}")
    return [l.split("\t") for l in r.stdout.splitlines() if l]


def password(user, accounts):
    want = f"{user.upper()}_PASSWORD="
    if os.path.exists(accounts):
        for line in open(accounts, encoding="utf-8"):
            if line.startswith(want):
                return line.split("=", 1)[1].strip()
    if os.environ.get("PGPASSWORD"):
        return os.environ["PGPASSWORD"]
    raise SystemExit(f"FAIL  {accounts} holds no password of {user}, and PGPASSWORD is not set")


# a foreign key's columns: the first n of an index lead with exactly them
LEADS = ("(i.indkey::int2[])[0:array_length(k.conkey, 1) - 1] @> k.conkey AND (i.indkey::int2[])[0:array_length(k.conkey, 1) - 1] <@ k.conkey")
# a table a design holds: cortex.designs itself, or one with a design column
DESIGN_HELD = ("(coalesce(k.confrelid = to_regclass('cortex.designs'), false) OR EXISTS (SELECT 1 FROM pg_attribute d WHERE d.attrelid = k.confrelid "
               "AND d.attname = 'design' AND NOT d.attisdropped))")
FK_UNINDEXED = f"""
SELECT k.conrelid::regclass || ' ' || k.conname, '(' || (SELECT string_agg(a.attname, ', ' ORDER BY u.i) FROM unnest(k.conkey) WITH ORDINALITY u(n, i)
       JOIN pg_attribute a ON a.attrelid = k.conrelid AND a.attnum = u.n) || ') -> ' || k.confrelid::regclass
       || ' ON DELETE ' || CASE k.confdeltype WHEN 'a' THEN 'no action' WHEN 'r' THEN 'restrict' WHEN 'c' THEN 'cascade' WHEN 'n' THEN 'set null' ELSE 'set default' END
FROM pg_constraint k JOIN pg_class c ON c.oid = k.conrelid JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE k.contype = 'f' AND {REL} AND {{held}} {DESIGN_HELD} AND NOT EXISTS (SELECT 1 FROM pg_index i WHERE i.indrelid = k.conrelid AND {LEADS})
ORDER BY 1"""

CHECKS = [
    (1, "keys and indexes", "tables without a primary key", f"""
SELECT n.nspname || '.' || c.relname, '' FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE {REL} AND NOT EXISTS (SELECT 1 FROM pg_constraint k WHERE k.conrelid = c.oid AND k.contype = 'p') ORDER BY 1"""),
    (2, "keys and indexes", "foreign keys to a table a design holds, no index leading with them", FK_UNINDEXED.replace("{held}", "")),
    (3, "keys and indexes", "foreign keys whose type is not the referenced one's", f"""
SELECT k.conrelid::regclass || '.' || a.attname, format_type(a.atttypid, a.atttypmod) || ' -> ' || k.confrelid::regclass || '.' || b.attname || ' ' || format_type(b.atttypid, b.atttypmod)
FROM pg_constraint k JOIN pg_class c ON c.oid = k.conrelid JOIN pg_namespace n ON n.oid = c.relnamespace
CROSS JOIN LATERAL unnest(k.conkey, k.confkey) u(x, y)
JOIN pg_attribute a ON a.attrelid = k.conrelid AND a.attnum = u.x JOIN pg_attribute b ON b.attrelid = k.confrelid AND b.attnum = u.y
WHERE k.contype = 'f' AND {REL} AND (a.atttypid, a.atttypmod) IS DISTINCT FROM (b.atttypid, b.atttypmod) ORDER BY 1"""),
    (4, "data types", "one column name, more than one type", f"""
WITH c AS (SELECT a.attname, format_type(a.atttypid, a.atttypmod) typ, n.nspname || '.' || c.relname tbl
           FROM pg_attribute a JOIN pg_class c ON c.oid = a.attrelid JOIN pg_namespace n ON n.oid = c.relnamespace
           WHERE {REL} AND a.attnum > 0 AND NOT a.attisdropped),
m AS (SELECT attname FROM c GROUP BY 1 HAVING count(DISTINCT typ) > 1),
t AS (SELECT attname, typ, count(*) n, string_agg(tbl, ' ' ORDER BY tbl) tbls FROM c WHERE attname IN (SELECT attname FROM m) GROUP BY 1, 2)
SELECT attname, string_agg(typ || ' (' || n || CASE WHEN n <= 6 THEN ': ' || tbls ELSE '' END || ')', '; ' ORDER BY n DESC, typ) FROM t GROUP BY 1 ORDER BY 1"""),
    (5, "design", "tables and columns without a comment", f"""
SELECT n.nspname || '.' || c.relname, CASE WHEN obj_description(c.oid, 'pg_class') IS NULL THEN 'the table; ' ELSE '' END
       || coalesce((SELECT 'columns: ' || string_agg(a.attname, ', ' ORDER BY a.attnum) FROM pg_attribute a
                    WHERE a.attrelid = c.oid AND a.attnum > 0 AND NOT a.attisdropped AND col_description(c.oid, a.attnum) IS NULL), '')
FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace WHERE {REL}
AND (obj_description(c.oid, 'pg_class') IS NULL OR EXISTS (SELECT 1 FROM pg_attribute a WHERE a.attrelid = c.oid AND a.attnum > 0
     AND NOT a.attisdropped AND col_description(c.oid, a.attnum) IS NULL)) ORDER BY 1"""),
    (6, "data types", "times without a time zone", f"""
SELECT n.nspname || '.' || c.relname || '.' || a.attname, format_type(a.atttypid, a.atttypmod)
FROM pg_attribute a JOIN pg_class c ON c.oid = a.attrelid JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE {REL} AND a.attnum > 0 AND NOT a.attisdropped AND a.atttypid IN ('timestamp'::regtype, 'time'::regtype) ORDER BY 1"""),
    (7, "data types", "varchar or char columns", f"""
SELECT n.nspname || '.' || c.relname || '.' || a.attname, format_type(a.atttypid, a.atttypmod)
FROM pg_attribute a JOIN pg_class c ON c.oid = a.attrelid JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE {REL} AND a.attnum > 0 AND NOT a.attisdropped AND a.atttypid IN ('varchar'::regtype, 'bpchar'::regtype) ORDER BY 1"""),
    (8, "security", "functions any role may execute", f"""
SELECT p.oid::regprocedure::text, coalesce(p.proacl::text, 'no grants set: PUBLIC executes by default')
FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
WHERE n.nspname IN {IN} AND (p.proacl IS NULL OR EXISTS (SELECT 1 FROM aclexplode(p.proacl) e WHERE e.grantee = 0 AND e.privilege_type = 'EXECUTE'))
ORDER BY 1"""),
    (10, "keys and indexes", "indexes the same as another", f"""
SELECT a.indexrelid::regclass || ' = ' || b.indexrelid::regclass, a.indrelid::regclass::text
FROM pg_index a JOIN pg_index b ON a.indrelid = b.indrelid AND a.indexrelid < b.indexrelid AND a.indkey::text = b.indkey::text
 AND a.indclass::text = b.indclass::text AND coalesce(pg_get_expr(a.indexprs, a.indrelid), '') = coalesce(pg_get_expr(b.indexprs, b.indrelid), '')
 AND coalesce(pg_get_expr(a.indpred, a.indrelid), '') = coalesce(pg_get_expr(b.indpred, b.indrelid), '')
JOIN pg_class c ON c.oid = a.indrelid JOIN pg_namespace n ON n.oid = c.relnamespace WHERE {REL} ORDER BY 1"""),
    (11, "security", "not owned by the schema's owner", f"""
SELECT n.nspname || '.' || c.relname, pg_get_userbyid(c.relowner) FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE n.nspname IN {IN} AND c.relkind IN ('r', 'p', 'v', 'm', 'S') AND pg_get_userbyid(c.relowner) <> n.nspname || '_owner'
UNION ALL
SELECT p.oid::regprocedure::text, pg_get_userbyid(p.proowner) FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
WHERE n.nspname IN {IN} AND pg_get_userbyid(p.proowner) <> n.nspname || '_owner' ORDER BY 1"""),
    # decision fence-per-statement: every table a design holds is fenced by row security, per design
    (12, "design", "tables with a column design and row security off", f"""
SELECT n.nspname || '.' || c.relname, 'a design''s rows, row security off' || CASE WHEN EXISTS (SELECT 1 FROM pg_policy p WHERE p.polrelid = c.oid)
       THEN ' (it has policies)' ELSE '' END
FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE {REL} AND NOT c.relrowsecurity AND EXISTS (SELECT 1 FROM pg_attribute d WHERE d.attrelid = c.oid AND d.attname = 'design' AND NOT d.attisdropped)
ORDER BY 1"""),
    (13, "design", "a trigger most of the schema's tables have, missing", f"""
WITH t AS (SELECT n.nspname, c.oid, c.relname FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace WHERE {REL}),
g AS (SELECT t.nspname, tg.tgname, count(*) have FROM t JOIN pg_trigger tg ON tg.tgrelid = t.oid AND NOT tg.tgisinternal GROUP BY 1, 2),
s AS (SELECT nspname, count(*) all_ FROM t GROUP BY 1)
SELECT t.nspname || '.' || t.relname, 'no trigger ' || g.tgname || ' (' || g.have || ' of ' || s.all_ || ' in ' || t.nspname || ' have it)'
FROM t JOIN g USING (nspname) JOIN s USING (nspname)
WHERE g.have * 2 > s.all_ AND g.have < s.all_ AND NOT EXISTS (SELECT 1 FROM pg_trigger x WHERE x.tgrelid = t.oid AND x.tgname = g.tgname) ORDER BY 1"""),
    (14, "security", "SECURITY DEFINER without a fixed search_path", f"""
SELECT p.oid::regprocedure::text, coalesce(array_to_string(p.proconfig, ' '), 'no settings')
FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
WHERE n.nspname IN {IN} AND p.prosecdef AND NOT coalesce(EXISTS (SELECT 1 FROM unnest(p.proconfig) x WHERE x LIKE 'search_path=%'), false) ORDER BY 1"""),
    (15, "integrity", "constraints not validated, indexes not valid", f"""
SELECT k.conrelid::regclass || ' ' || k.conname, 'NOT VALID' FROM pg_constraint k JOIN pg_class c ON c.oid = k.conrelid
JOIN pg_namespace n ON n.oid = c.relnamespace WHERE {REL} AND NOT k.convalidated
UNION ALL SELECT i.indexrelid::regclass::text, 'invalid index' FROM pg_index i JOIN pg_class c ON c.oid = i.indrelid
JOIN pg_namespace n ON n.oid = c.relnamespace WHERE {REL} AND NOT i.indisvalid ORDER BY 1"""),
    (16, "security", "tables the reader cannot read", f"""
SELECT n.nspname || '.' || c.relname, 'no SELECT for ' || current_user FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE {REL} AND NOT has_table_privilege(c.oid, 'SELECT') ORDER BY 1"""),
    (17, "integrity", "sequences no column owns", f"""
SELECT n.nspname || '.' || c.relname, '' FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE c.relkind = 'S' AND n.nspname IN {IN} AND NOT EXISTS (SELECT 1 FROM pg_depend d WHERE d.objid = c.oid AND d.deptype IN ('a', 'i')
      AND d.refclassid = 'pg_class'::regclass) ORDER BY 1"""),
    (18, "design", "foreign keys to one table, different ON DELETE", f"""
SELECT k.confrelid::regclass::text, string_agg(DISTINCT CASE k.confdeltype WHEN 'a' THEN 'no action' WHEN 'r' THEN 'restrict' WHEN 'c' THEN 'cascade'
       WHEN 'n' THEN 'set null' WHEN 'd' THEN 'set default' END || ': ' || k.conrelid::regclass, '; ')
FROM pg_constraint k JOIN pg_class c ON c.oid = k.conrelid JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE k.contype = 'f' AND {REL} GROUP BY k.confrelid HAVING count(DISTINCT k.confdeltype) > 1 ORDER BY 1"""),
    (21, "keys and indexes", "foreign keys to a catalog table, no index leading with them", FK_UNINDEXED.replace("{held}", "NOT")),
    (22, "keys and indexes", "indexes whose columns lead another index of the same table", f"""
SELECT a.indexrelid::regclass || ' leads ' || b.indexrelid::regclass, a.indrelid::regclass::text
FROM pg_index a JOIN pg_index b ON a.indrelid = b.indrelid AND a.indexrelid <> b.indexrelid
 AND NOT a.indisunique AND a.indexprs IS NULL AND b.indexprs IS NULL AND a.indpred IS NULL AND b.indpred IS NULL
 AND array_length(a.indkey::int2[], 1) < array_length(b.indkey::int2[], 1)
 AND array_to_string((b.indkey::int2[])[0:array_length(a.indkey::int2[], 1) - 1], ' ') = array_to_string(a.indkey::int2[], ' ')
JOIN pg_class c ON c.oid = a.indrelid JOIN pg_namespace n ON n.oid = c.relnamespace WHERE {REL} ORDER BY 1"""),
    (23, "keys and indexes", "unique keys holding the primary key, no foreign key referencing them", f"""
SELECT u.conrelid::regclass || ' ' || u.conname, pg_get_constraintdef(u.oid) || ' holds ' || pg_get_constraintdef(p.oid)
FROM pg_constraint u JOIN pg_constraint p ON p.conrelid = u.conrelid AND p.contype = 'p'
JOIN pg_class c ON c.oid = u.conrelid JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE u.contype = 'u' AND {REL} AND u.conkey @> p.conkey
-- decision database-per-schema: every table of a design carries UNIQUE (design, id), referenced or not
AND (SELECT array_agg(attname::text ORDER BY attname) FROM pg_attribute WHERE attrelid = u.conrelid AND attnum = ANY (u.conkey)) <> ARRAY['design', 'id']
AND NOT EXISTS (SELECT 1 FROM pg_constraint f WHERE f.contype = 'f' AND f.confrelid = u.conrelid AND f.conindid = u.conindid) ORDER BY 1"""),
    (24, "data types", "numeric columns without a precision", f"""
SELECT n.nspname || '.' || c.relname || '.' || a.attname, format_type(a.atttypid, a.atttypmod)
FROM pg_attribute a JOIN pg_class c ON c.oid = a.attrelid JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE {REL} AND a.attnum > 0 AND NOT a.attisdropped AND a.atttypid = 'numeric'::regtype AND a.atttypmod = -1 ORDER BY 1"""),
    (25, "naming", "constraints not named <table>_..._pkey, _fkey, _key, _check or _excl", f"""
SELECT k.conrelid::regclass || ' ' || k.conname, CASE k.contype WHEN 'p' THEN 'primary key' WHEN 'f' THEN 'foreign key' WHEN 'u' THEN 'unique'
       WHEN 'c' THEN 'check' WHEN 'x' THEN 'exclusion' ELSE k.contype::text END
FROM pg_constraint k JOIN pg_class c ON c.oid = k.conrelid JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE {REL} AND k.contype IN ('p', 'f', 'u', 'c', 'x')
AND NOT (k.conname LIKE c.relname || '\\_%' AND k.conname ~ (CASE k.contype WHEN 'p' THEN '_pkey$' WHEN 'f' THEN '_fkey[0-9]*$' WHEN 'u' THEN '_key[0-9]*$'
         WHEN 'c' THEN '_check[0-9]*$' ELSE '_excl[0-9]*$' END)) ORDER BY 1"""),
    (26, "naming", "indexes not named for their table", f"""
SELECT i.indexrelid::regclass::text, 'on ' || i.indrelid::regclass FROM pg_index i
JOIN pg_class ic ON ic.oid = i.indexrelid JOIN pg_class c ON c.oid = i.indrelid JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE {REL} AND NOT EXISTS (SELECT 1 FROM pg_constraint k WHERE k.conindid = i.indexrelid AND k.conrelid = i.indrelid)
AND ic.relname NOT LIKE c.relname || '\\_%' ORDER BY 1"""),
    (27, "data types", "*_at columns not timestamptz, timestamptz columns not named *_at", f"""
SELECT n.nspname || '.' || c.relname || '.' || a.attname, format_type(a.atttypid, a.atttypmod)
FROM pg_attribute a JOIN pg_class c ON c.oid = a.attrelid JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE {REL} AND a.attnum > 0 AND NOT a.attisdropped
AND ((a.attname LIKE '%\\_at' AND a.atttypid <> 'timestamptz'::regtype) OR (a.atttypid = 'timestamptz'::regtype AND a.attname NOT LIKE '%\\_at'))
ORDER BY 1"""),
    (28, "design", "primary keys that are not one column named id", f"""
SELECT k.conrelid::regclass::text, pg_get_constraintdef(k.oid)
FROM pg_constraint k JOIN pg_class c ON c.oid = k.conrelid JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE {REL} AND k.contype = 'p' AND (array_length(k.conkey, 1) <> 1
  OR (SELECT attname FROM pg_attribute WHERE attrelid = k.conrelid AND attnum = k.conkey[1]) <> 'id') ORDER BY 1"""),
]


def unused_functions():
    """9: the call graph (see the description)."""
    funcs = {oid: (sig, name, src) for oid, sig, name, src in rows(
        f"SELECT p.oid, p.oid::regprocedure, p.proname, replace(replace(p.prosrc, E'\\t', ' '), E'\\n', ' ') FROM pg_proc p "
        f"JOIN pg_namespace n ON n.oid = p.pronamespace WHERE n.nspname IN {IN}")}
    # every role the schema makes may be a caller: the service accounts, and the owners, which run the plug-in functions
    # (cortex.open_to, plug_in, fit_plugin) when an engine is plugged in (tools/sf/cortex_test_fixture.py does)
    roles = [r for r, _ in source_loader.roles()]
    roots = {r[0] for r in rows(
        f"SELECT tgfoid FROM pg_trigger UNION SELECT evtfoid FROM pg_event_trigger "
        f"UNION SELECT p.oid FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace WHERE n.nspname IN {IN} AND EXISTS "
        f"(SELECT 1 FROM aclexplode(p.proacl) e JOIN pg_roles r ON r.oid = e.grantee WHERE e.privilege_type = 'EXECUTE' "
        f"AND r.rolname = ANY (ARRAY{roles}::text[]) AND r.oid <> p.proowner)")}
    exprs = " ".join(r[0] for r in rows(
        "SELECT replace(coalesce(pg_get_expr(polqual, polrelid), '') || ' ' || coalesce(pg_get_expr(polwithcheck, polrelid), ''), E'\\n', ' ') FROM pg_policy "
        "UNION ALL SELECT replace(pg_get_expr(adbin, adrelid), E'\\n', ' ') FROM pg_attrdef "
        "UNION ALL SELECT replace(pg_get_constraintdef(oid), E'\\n', ' ') FROM pg_constraint WHERE contype = 'c' "
        "UNION ALL SELECT pg_get_indexdef(indexrelid) FROM pg_index") if r)

    def named(name, text):
        return re.search(rf"\b{re.escape(name)}\b", text) is not None

    reached = {oid for oid in funcs if oid in roots or named(funcs[oid][1], exprs)}
    todo = list(reached)
    while todo:
        body = funcs[todo.pop()][2]
        for oid, (_, name, _) in funcs.items():
            if oid not in reached and named(name, body):
                reached.add(oid)
                todo.append(oid)
    return [[funcs[o][0], "no trigger, policy, default, check, index or role reaches it, nor any function they reach"]
            for o in sorted(funcs, key=lambda o: funcs[o][0]) if o not in reached]


def source_checks():
    """19 and 20: the catalog against the source files, the load order and the repository's paths."""
    tables = {f"{s}.{t}" for s, t in rows(f"SELECT n.nspname, c.relname FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace WHERE {REL}")}
    funcs = {f"{s}.{f}" for s, f in rows(f"SELECT DISTINCT n.nspname, p.proname FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace WHERE n.nspname IN {IN}")}
    files = {"tables": set(), "functions": set()}
    for s in SCHEMAS:
        for kind in files:
            d = os.path.join(ROOT, "schema", s, kind)
            files[kind] |= {f"{s}.{f[:-4]}" for f in (os.listdir(d) if os.path.isdir(d) else []) if f.endswith(".sql")}
    found = [[n, "a table installed with no file schema/<schema>/tables/<table>.sql"] for n in sorted(tables - files["tables"])]
    found += [[n, "a table file with no table installed"] for n in sorted(files["tables"] - tables)]
    found += [[n, "a function installed with no file schema/<schema>/functions/<name>.sql"] for n in sorted(funcs - files["functions"])]
    found += [[n, "a function file with no function installed"] for n in sorted(files["functions"] - funcs)]
    out = [(19, "source", "installed against the source files", found)]

    found = []
    named = [l.strip().split("\t")[0] for l in open(os.path.join(ROOT, "schema", "schema_load_order.txt"), encoding="utf-8")
             if l.strip() and not l.startswith("#")]
    found += [[p, "named in schema/schema_load_order.txt, no such file"] for p in named if not os.path.exists(os.path.join(ROOT, "schema", p))]
    path = re.compile(r"\b((?:tools|schema|docs|specs|engines|crates|site)/[\w./-]+\.(?:py|sql|toml|xml|rs|txt|md|tsv|sha256))")
    seen = set()
    for (text,) in rows(f"SELECT replace(d.description, E'\\n', ' ') FROM pg_description d JOIN pg_class c ON c.oid = d.objoid AND d.classoid = 'pg_class'::regclass "
                        f"JOIN pg_namespace n ON n.oid = c.relnamespace WHERE n.nspname IN {IN} "
                        f"UNION SELECT replace(d.description, E'\\n', ' ') FROM pg_description d JOIN pg_proc p ON p.oid = d.objoid AND d.classoid = 'pg_proc'::regclass "
                        f"JOIN pg_namespace n ON n.oid = p.pronamespace WHERE n.nspname IN {IN} "
                        f"UNION SELECT replace(replace(p.prosrc, E'\\n', ' '), E'\\t', ' ') FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace WHERE n.nspname IN {IN}"):
        for m in path.findall(text):
            if m not in seen and not os.path.exists(os.path.join(ROOT, m)):
                seen.add(m)
                found.append([m, "named in the installed catalog (a comment or a function's body), not in the repository"])
    for dirpath, _, names in os.walk(os.path.join(ROOT, "schema")):
        for f in names:
            if f.endswith(".sql") and os.path.basename(dirpath) != "dump":
                src = os.path.join(dirpath, f)
                for m in path.findall(open(src, encoding="utf-8").read()):
                    if (m, src) not in seen and not os.path.exists(os.path.join(ROOT, m)):
                        seen.add((m, src))
                        found.append([m, f"named in {os.path.relpath(src, ROOT)}, not in the repository"])
    out.append((20, "source", "paths in the load order, the comments and the source that do not exist", found))
    return out


def toml_string(s):
    """s as a TOML basic string."""
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"') + '"'


def spec_decisions():
    import xml.etree.ElementTree as ET
    return {d.get("id"): d.get("status") for d in ET.parse(os.path.join(ROOT, "specs", "spec_root.xml")).getroot().iter("decision")}


def accepted():
    """[entry] from the accepted file: each names its check, a finding (exact) or a pattern (a regular expression the
    whole finding matches), its reason, the spec's decision that makes it so (a confirmed decision of
    specs/spec_root.xml) and who decided."""
    if not os.path.exists(ACCEPTED):
        return []
    out, spec = [], spec_decisions()
    for a in tomllib.load(open(ACCEPTED, "rb")).get("accepted", []):
        missing = [k for k in ("check", "reason", "decided") if not str(a.get(k, "")).strip()]
        if not (a.get("finding") or a.get("pattern")):
            missing.append("finding or pattern")
        if missing:
            raise SystemExit(f"FAIL  {os.path.relpath(ACCEPTED, ROOT)}: an entry without {', '.join(missing)}: {a}")
        if a.get("decision") and spec.get(a["decision"]) != "confirmed":
            raise SystemExit(f"FAIL  {os.path.relpath(ACCEPTED, ROOT)}: decision {a['decision']} is not a confirmed decision of the spec: {a}")
        if not a.get("decision") and ACCEPTED == os.path.abspath(os.path.join(ROOT, "schema", "schema_consistency_accepted.toml")):
            raise SystemExit(f"FAIL  {os.path.relpath(ACCEPTED, ROOT)}: every entry names the spec's decision that makes it so: {a}")
        out.append({"check": int(a["check"]), "finding": a.get("finding"), "pattern": a.get("pattern") and re.compile(a["pattern"]),
                     "text": a.get("finding") or a.get("pattern"), "reason": a["reason"], "decided": a["decided"], "decision": a.get("decision", "")})
    return out


def accepting(entries, n, finding):
    """The accepted entry a finding of check n matches, or None."""
    for e in entries:
        if e["check"] == n and (e["finding"] == finding or (e["pattern"] and e["pattern"].fullmatch(finding))):
            return e
    return None


def run_checks(say):
    results = [(n, cat, title, rows(sql)) for n, cat, title, sql in CHECKS]
    results.append((9, "integrity", "functions nothing reaches", unused_functions()))
    if SCHEMAS == REPO_SCHEMAS:
        results += [(n, cat, title, found) for n, cat, title, found in source_checks()]
    results.sort(key=lambda r: r[0])
    ok = accepted()
    seen_accepted, open_count, by_cat = set(), 0, {}
    for n, cat, title, found in results:
        open_ = [f for f in found if not accepting(ok, n, f[0])]
        took = [f for f in found if accepting(ok, n, f[0])]
        seen_accepted |= {id(accepting(ok, n, f[0])) for f in took}
        c = by_cat.setdefault(cat, [0, 0, 0, 0])  # checks, checks clean, findings open, findings accepted
        c[0] += 1
        c[1] += not open_
        c[2] += len(open_)
        c[3] += len(took)
        open_count += len(open_)
        say(f"\n== {n}. {cat}: {title}: {len(open_)} open" + (f", {len(took)} accepted" if took else ""))
        for f in open_:
            say(f"  OPEN      {f[0]}" + (f"  {f[1]}" if len(f) > 1 and f[1] else ""))
        for f in took:
            e = accepting(ok, n, f[0])
            say(f"  accepted  {f[0]}  (decision {e['decision'] or 'none'}: {e['reason']}; {e['decided']})")
    gone = [e for e in ok if id(e) not in seen_accepted] if SCHEMAS == REPO_SCHEMAS else []
    if gone:
        say(f"\n== accepted in {os.path.relpath(ACCEPTED, ROOT)} but no longer found: {len(gone)}")
        for e in gone:
            say(f"  OPEN      check {e['check']}: {e['text']}  (remove it from the file)")
        open_count += len(gone)
    say("\n== the score, per category: checks clean of all checks; findings open, accepted")
    for cat, (checks, clean, open_n, took_n) in sorted(by_cat.items()):
        say(f"  {cat:18} {clean:2} of {checks:2} checks clean  {open_n:4} open  {took_n:4} accepted")
    total = sum(c[0] for c in by_cat.values())
    clean = sum(c[1] for c in by_cat.values())
    say(f"  {'all':18} {clean:2} of {total:2} checks clean  {open_count:4} open")
    into = arg("--accept-all-into", None)
    if into:
        into = os.path.abspath(os.path.expanduser(into))
        if into == os.path.abspath(os.path.join(ROOT, "schema", "schema_consistency_accepted.toml")):
            raise SystemExit("FAIL  --accept-all-into never writes the repository's accepted file: the owner decides what goes in it")
        with open(into, "w", encoding="utf-8") as f:
            for n, _, _, found in results:
                for x in found:
                    f.write(f"[[accepted]]\ncheck = {n}\nfinding = {toml_string(x[0])}\n"
                            "reason = \"accepted by the proof of the circle, on its own containers\"\ndecided = \"the proof, never the owner\"\n\n")
        say(f"  every finding written as accepted by the proof into {into}")
    return open_count, clean, total


def main():
    now = datetime.datetime.now(datetime.timezone.utc)
    log = []

    def say(text):
        print(text, flush=True)
        log.append(text)

    if "--source" in ARGS:
        pw = secrets.token_urlsafe(24)
        with Store("sf-schema-qa", published=True) as store:
            source_loader.install_all(store, {"cortex_reader": pw})
            Conn.host, Conn.port, Conn.user = "127.0.0.1", store.port, "cortex_reader"
            Conn.env = dict(os.environ, PGPASSWORD=pw)
            where = f"the source at {source_loader.ROOT}, installed into {store.name} (dropped after)"
            say(f"schema QA, {now:%Y-%m-%d %H:%M:%S} UTC: {where}, as cortex_reader; schemas {', '.join(SCHEMAS)}")
            open_count, clean, total = run_checks(say)
    else:
        Conn.host, Conn.port, Conn.user = arg("--host", "127.0.0.1"), arg("--port", "5432"), arg("--user", "cortex_reader")
        accounts = os.path.expanduser(arg("--accounts-file", "~/schema-forge-lab-private/local-accounts.env"))
        Conn.env = dict(os.environ, PGPASSWORD=password(Conn.user, accounts))
        say(f"schema QA, {now:%Y-%m-%d %H:%M:%S} UTC: schema_forge at {Conn.host}:{Conn.port}, as {Conn.user}; schemas {', '.join(SCHEMAS)}")
        open_count, clean, total = run_checks(say)
    say(f"\n{'pass' if not open_count else 'FAIL'}  schema QA: {open_count} findings open; {clean} of {total} checks clean")
    if "--no-log" not in ARGS:
        path = os.path.expanduser(f"~/schema-forge-lab-private/schema-consistency/schema_qa_{now:%Y%m%dT%H%M%SZ}.log")
        os.makedirs(os.path.dirname(path), mode=0o700, exist_ok=True)
        with open(path, "w", encoding="utf-8") as f:
            f.write("\n".join(log) + "\n")
        os.chmod(path, 0o600)
        print(f"  the log: {path}")
    return 1 if open_count else 0


if __name__ == "__main__":
    sys.exit(main())
