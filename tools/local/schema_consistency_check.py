#!/usr/bin/env python3
"""The installed schema read against itself and against its source, for what is inconsistent: read only, signed in as
a service account (cortex_reader by default) with its password from the accounts file; nothing is changed. Every
finding is printed with its evidence and written to a log.

  catalog, against itself
   1. tables without a primary key
   2. foreign keys no index leads with (a delete of the parent scans the child)
   3. foreign keys whose column's type is not the referenced column's
   4. one column name, more than one type, across the schema's tables
   5. tables and columns without a comment
   6. times without a time zone
   7. varchar or char columns where the rest use text
   8. functions any role may execute (no REVOKE ... FROM PUBLIC)
   9. functions nothing reaches: a call graph from the roots (trigger functions, functions a policy, default, check or
      index names, functions a role the schema makes other than its owner is granted: the service accounts, and the
      owners that run the plug-in functions) through the functions each body names; the rest is dead, even where dead
      functions call each other
  10. indexes the same as another on the same table
  11. tables and functions not owned by their schema's owner
  12. a schema's tables with row security on and off
  13. a schema's tables with a trigger most of the others have, missing on some
  14. SECURITY DEFINER functions without a fixed search_path
  15. constraints not validated, indexes not valid
  16. tables the reader cannot read
  17. sequences no column owns
  18. foreign keys to the same table with different ON DELETE actions
  catalog, against the source
  19. tables and functions installed with no source file, and source files with nothing installed
  20. schema/schema_load_order.txt against the files it names; paths named in comments (catalog and source) that are
      not in the repository

  python3 tools/local/schema_consistency_check.py [--host 127.0.0.1] [--port 5432] [--user cortex_reader]
                                                  [--accounts-file ~/schema-forge-lab-private/local-accounts.env]

The log goes to ~/schema-forge-lab-private/schema-consistency/.
"""
import datetime
import os
import re
import shutil
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
sys.path.insert(0, os.path.dirname(HERE))
from sf import source_loader  # noqa: E402
ARGS = sys.argv[1:]


def arg(name, default):
    return ARGS[ARGS.index(name) + 1] if name in ARGS and ARGS.index(name) + 1 < len(ARGS) else default


HOST, PORT, USER = arg("--host", "127.0.0.1"), arg("--port", "5432"), arg("--user", "cortex_reader")
ACCOUNTS = os.path.expanduser(arg("--accounts-file", "~/schema-forge-lab-private/local-accounts.env"))
PSQL = os.environ.get("PSQL") or shutil.which("psql") or "/opt/homebrew/opt/postgresql@18/bin/psql"
SCHEMAS = sorted(d for d in os.listdir(os.path.join(ROOT, "schema"))
                 if os.path.isfile(os.path.join(ROOT, "schema", d, "schema.sql")) and d not in ("extensions", "public"))
IN = "(" + ", ".join(f"'{s}'" for s in SCHEMAS) + ")"


def password():
    want = f"{USER.upper()}_PASSWORD="
    for line in open(ACCOUNTS, encoding="utf-8"):
        if line.startswith(want):
            return line.split("=", 1)[1].strip()
    raise SystemExit(f"FAIL  {ACCOUNTS} holds no password of {USER}")


ENV = dict(os.environ, PGPASSWORD=password())


def rows(sql):
    r = subprocess.run([PSQL, "-h", HOST, "-p", PORT, "-U", USER, "-d", "schema_forge", "-XAtq", "-F", "\t", "-v", "ON_ERROR_STOP=1"],
                       input=sql, capture_output=True, text=True, env=ENV)
    if r.returncode:
        raise SystemExit(f"FAIL  as {USER}: {r.stderr.strip()[:600]}")
    return [l.split("\t") for l in r.stdout.splitlines() if l]


REL = f"c.relkind IN ('r', 'p') AND n.nspname IN {IN}"
CHECKS = [
    ("1. tables without a primary key", f"""
SELECT n.nspname || '.' || c.relname, '' FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE {REL} AND NOT EXISTS (SELECT 1 FROM pg_constraint k WHERE k.conrelid = c.oid AND k.contype = 'p') ORDER BY 1"""),
    ("2. foreign keys no index leads with", f"""
SELECT k.conrelid::regclass || ' ' || k.conname, '(' || (SELECT string_agg(a.attname, ', ' ORDER BY u.i) FROM unnest(k.conkey) WITH ORDINALITY u(n, i)
       JOIN pg_attribute a ON a.attrelid = k.conrelid AND a.attnum = u.n) || ') -> ' || k.confrelid::regclass
FROM pg_constraint k JOIN pg_class c ON c.oid = k.conrelid JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE k.contype = 'f' AND {REL} AND NOT EXISTS (
  SELECT 1 FROM pg_index i WHERE i.indrelid = k.conrelid
   AND (i.indkey::int2[])[0:array_length(k.conkey, 1) - 1] @> k.conkey AND (i.indkey::int2[])[0:array_length(k.conkey, 1) - 1] <@ k.conkey)
ORDER BY 1"""),
    ("3. foreign keys whose type is not the referenced one's", f"""
SELECT k.conrelid::regclass || '.' || a.attname, format_type(a.atttypid, a.atttypmod) || ' -> ' || k.confrelid::regclass || '.' || b.attname || ' ' || format_type(b.atttypid, b.atttypmod)
FROM pg_constraint k JOIN pg_class c ON c.oid = k.conrelid JOIN pg_namespace n ON n.oid = c.relnamespace
CROSS JOIN LATERAL unnest(k.conkey, k.confkey) u(x, y)
JOIN pg_attribute a ON a.attrelid = k.conrelid AND a.attnum = u.x JOIN pg_attribute b ON b.attrelid = k.confrelid AND b.attnum = u.y
WHERE k.contype = 'f' AND {REL} AND (a.atttypid, a.atttypmod) IS DISTINCT FROM (b.atttypid, b.atttypmod) ORDER BY 1"""),
    ("4. one column name, more than one type", f"""
WITH c AS (SELECT a.attname, format_type(a.atttypid, a.atttypmod) typ, n.nspname || '.' || c.relname tbl
           FROM pg_attribute a JOIN pg_class c ON c.oid = a.attrelid JOIN pg_namespace n ON n.oid = c.relnamespace
           WHERE {REL} AND a.attnum > 0 AND NOT a.attisdropped),
m AS (SELECT attname FROM c GROUP BY 1 HAVING count(DISTINCT typ) > 1),
t AS (SELECT attname, typ, count(*) n, string_agg(tbl, ' ' ORDER BY tbl) tbls FROM c WHERE attname IN (SELECT attname FROM m) GROUP BY 1, 2)
SELECT attname, string_agg(typ || ' (' || n || CASE WHEN n <= 6 THEN ': ' || tbls ELSE '' END || ')', '; ' ORDER BY n DESC) FROM t GROUP BY 1 ORDER BY 1"""),
    ("5. tables and columns without a comment", f"""
SELECT n.nspname || '.' || c.relname, CASE WHEN obj_description(c.oid, 'pg_class') IS NULL THEN 'the table; ' ELSE '' END
       || coalesce((SELECT 'columns: ' || string_agg(a.attname, ', ' ORDER BY a.attnum) FROM pg_attribute a
                    WHERE a.attrelid = c.oid AND a.attnum > 0 AND NOT a.attisdropped AND col_description(c.oid, a.attnum) IS NULL), '')
FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace WHERE {REL}
AND (obj_description(c.oid, 'pg_class') IS NULL OR EXISTS (SELECT 1 FROM pg_attribute a WHERE a.attrelid = c.oid AND a.attnum > 0
     AND NOT a.attisdropped AND col_description(c.oid, a.attnum) IS NULL)) ORDER BY 1"""),
    ("6. times without a time zone", f"""
SELECT n.nspname || '.' || c.relname || '.' || a.attname, format_type(a.atttypid, a.atttypmod)
FROM pg_attribute a JOIN pg_class c ON c.oid = a.attrelid JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE {REL} AND a.attnum > 0 AND NOT a.attisdropped AND a.atttypid IN ('timestamp'::regtype, 'time'::regtype) ORDER BY 1"""),
    ("7. varchar or char columns", f"""
SELECT n.nspname || '.' || c.relname || '.' || a.attname, format_type(a.atttypid, a.atttypmod)
FROM pg_attribute a JOIN pg_class c ON c.oid = a.attrelid JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE {REL} AND a.attnum > 0 AND NOT a.attisdropped AND a.atttypid IN ('varchar'::regtype, 'bpchar'::regtype) ORDER BY 1"""),
    ("8. functions any role may execute", f"""
SELECT p.oid::regprocedure::text, coalesce(p.proacl::text, 'no grants set: PUBLIC executes by default')
FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
WHERE n.nspname IN {IN} AND (p.proacl IS NULL OR EXISTS (SELECT 1 FROM aclexplode(p.proacl) e WHERE e.grantee = 0 AND e.privilege_type = 'EXECUTE'))
ORDER BY 1"""),
    ("10. indexes the same as another", f"""
SELECT a.indexrelid::regclass || ' = ' || b.indexrelid::regclass, a.indrelid::regclass::text
FROM pg_index a JOIN pg_index b ON a.indrelid = b.indrelid AND a.indexrelid < b.indexrelid AND a.indkey::text = b.indkey::text
 AND a.indclass::text = b.indclass::text AND coalesce(pg_get_expr(a.indexprs, a.indrelid), '') = coalesce(pg_get_expr(b.indexprs, b.indrelid), '')
 AND coalesce(pg_get_expr(a.indpred, a.indrelid), '') = coalesce(pg_get_expr(b.indpred, b.indrelid), '')
JOIN pg_class c ON c.oid = a.indrelid JOIN pg_namespace n ON n.oid = c.relnamespace WHERE {REL} ORDER BY 1"""),
    ("11. not owned by the schema's owner", f"""
SELECT n.nspname || '.' || c.relname, pg_get_userbyid(c.relowner) FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE n.nspname IN {IN} AND c.relkind IN ('r', 'p', 'v', 'm', 'S') AND pg_get_userbyid(c.relowner) <> n.nspname || '_owner'
UNION ALL
SELECT p.oid::regprocedure::text, pg_get_userbyid(p.proowner) FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
WHERE n.nspname IN {IN} AND pg_get_userbyid(p.proowner) <> n.nspname || '_owner' ORDER BY 1"""),
    ("12. a schema's tables with row security on and off", f"""
SELECT n.nspname || '.' || c.relname, 'row security ' || CASE WHEN c.relrowsecurity THEN 'on' ELSE 'off' END
       || ' (' || s.on_ || ' of ' || s.all_ || ' in ' || n.nspname || ' on)'
FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
JOIN (SELECT relnamespace, count(*) FILTER (WHERE relrowsecurity) on_, count(*) all_ FROM pg_class WHERE relkind IN ('r', 'p') GROUP BY 1) s
  ON s.relnamespace = c.relnamespace
WHERE {REL} AND s.on_ > 0 AND s.on_ < s.all_ AND c.relrowsecurity = (s.on_ * 2 < s.all_) ORDER BY 1"""),
    ("13. a trigger most of the schema's tables have, missing", f"""
WITH t AS (SELECT n.nspname, c.oid, c.relname FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace WHERE {REL}),
g AS (SELECT t.nspname, tg.tgname, count(*) have FROM t JOIN pg_trigger tg ON tg.tgrelid = t.oid AND NOT tg.tgisinternal GROUP BY 1, 2),
s AS (SELECT nspname, count(*) all_ FROM t GROUP BY 1)
SELECT t.nspname || '.' || t.relname, 'no trigger ' || g.tgname || ' (' || g.have || ' of ' || s.all_ || ' in ' || t.nspname || ' have it)'
FROM t JOIN g USING (nspname) JOIN s USING (nspname)
WHERE g.have * 2 > s.all_ AND g.have < s.all_ AND NOT EXISTS (SELECT 1 FROM pg_trigger x WHERE x.tgrelid = t.oid AND x.tgname = g.tgname) ORDER BY 1"""),
    ("14. SECURITY DEFINER without a fixed search_path", f"""
SELECT p.oid::regprocedure::text, coalesce(array_to_string(p.proconfig, ' '), 'no settings')
FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
WHERE n.nspname IN {IN} AND p.prosecdef AND NOT coalesce(EXISTS (SELECT 1 FROM unnest(p.proconfig) x WHERE x LIKE 'search_path=%'), false) ORDER BY 1"""),
    ("15. constraints not validated, indexes not valid", f"""
SELECT k.conrelid::regclass || ' ' || k.conname, 'NOT VALID' FROM pg_constraint k JOIN pg_class c ON c.oid = k.conrelid
JOIN pg_namespace n ON n.oid = c.relnamespace WHERE {REL} AND NOT k.convalidated
UNION ALL SELECT i.indexrelid::regclass::text, 'invalid index' FROM pg_index i JOIN pg_class c ON c.oid = i.indrelid
JOIN pg_namespace n ON n.oid = c.relnamespace WHERE {REL} AND NOT i.indisvalid ORDER BY 1"""),
    ("16. tables the reader cannot read", f"""
SELECT n.nspname || '.' || c.relname, 'no SELECT for ' || current_user FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE {REL} AND NOT has_table_privilege(c.oid, 'SELECT') ORDER BY 1"""),
    ("17. sequences no column owns", f"""
SELECT n.nspname || '.' || c.relname, '' FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE c.relkind = 'S' AND n.nspname IN {IN} AND NOT EXISTS (SELECT 1 FROM pg_depend d WHERE d.objid = c.oid AND d.deptype IN ('a', 'i')
      AND d.refclassid = 'pg_class'::regclass) ORDER BY 1"""),
    ("18. foreign keys to one table, different ON DELETE", f"""
SELECT k.confrelid::regclass::text, string_agg(DISTINCT CASE k.confdeltype WHEN 'a' THEN 'no action' WHEN 'r' THEN 'restrict' WHEN 'c' THEN 'cascade'
       WHEN 'n' THEN 'set null' WHEN 'd' THEN 'set default' END || ': ' || k.conrelid::regclass, '; ')
FROM pg_constraint k JOIN pg_class c ON c.oid = k.conrelid JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE k.contype = 'f' AND {REL} GROUP BY k.confrelid HAVING count(DISTINCT k.confdeltype) > 1 ORDER BY 1"""),
]


def unused_functions():
    """9: a call graph. The roots are what the database or a person runs: trigger functions, functions named by a
    policy, default, check or index, and functions a service role may execute. A function is used when a root calls it,
    or a function a root calls, and so on (its name in the caller's body); every other one is never reached, even
    when functions that are never reached call it."""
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
    named = lambda name, text: re.search(rf"\b{re.escape(name)}\b", text) is not None  # noqa: E731
    reached = {oid for oid in funcs if oid in roots or named(funcs[oid][1], exprs)}
    todo = list(reached)
    while todo:
        body = funcs[todo.pop()][2]
        for oid, (_, name, _) in funcs.items():
            if oid not in reached and named(name, body):
                reached.add(oid)
                todo.append(oid)
    return [(funcs[o][0], "no trigger, policy, default, check, index or service role reaches it, nor any function they reach")
            for o in sorted(funcs, key=lambda o: funcs[o][0]) if o not in reached]


def source_checks():
    """19 and 20: the catalog against the source files, the load order and the repository's paths."""
    out = []
    tables = {f"{s}.{t}" for s, t in rows(f"SELECT n.nspname, c.relname FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace WHERE {REL}")}
    funcs = {f"{s}.{f}" for s, f in rows(f"SELECT DISTINCT n.nspname, p.proname FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace WHERE n.nspname IN {IN}")}
    files = {}
    for s in SCHEMAS:
        for kind in ("tables", "functions"):
            d = os.path.join(ROOT, "schema", s, kind)
            for f in sorted(os.listdir(d)) if os.path.isdir(d) else []:
                if f.endswith(".sql"):
                    files.setdefault(kind, set()).add(f"{s}.{f[:-4]}")
    found = []
    for name in sorted(tables - files.get("tables", set())):
        found.append((name, "a table installed with no file schema/<schema>/tables/<table>.sql"))
    for name in sorted(files.get("tables", set()) - tables):
        found.append((name, "a table file with no table installed"))
    for name in sorted(funcs - files.get("functions", set())):
        found.append((name, "a function installed with no file schema/<schema>/functions/<name>.sql"))
    for name in sorted(files.get("functions", set()) - funcs):
        found.append((name, "a function file with no function installed"))
    out.append(("19. installed against the source files", found))

    found = []
    order = os.path.join(ROOT, "schema", "schema_load_order.txt")
    named = [l.strip() for l in open(order, encoding="utf-8") if l.strip() and not l.startswith("#")]
    for p in named:
        if not os.path.exists(os.path.join(ROOT, "schema", p)) and not os.path.exists(os.path.join(ROOT, p)):
            found.append((p, "named in schema/schema_load_order.txt, no such file"))
    path = re.compile(r"\b((?:tools|schema|docs|specs|engines|crates|site)/[\w./-]+\.(?:py|sql|toml|xml|rs|txt|md|tsv|sha256))")
    seen = set()
    for (text,) in rows(f"SELECT d.description FROM pg_description d JOIN pg_class c ON c.oid = d.objoid AND d.classoid = 'pg_class'::regclass "
                        f"JOIN pg_namespace n ON n.oid = c.relnamespace WHERE n.nspname IN {IN} "
                        f"UNION SELECT d.description FROM pg_description d JOIN pg_proc p ON p.oid = d.objoid AND d.classoid = 'pg_proc'::regclass "
                        f"JOIN pg_namespace n ON n.oid = p.pronamespace WHERE n.nspname IN {IN} "
                        f"UNION SELECT p.prosrc FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace WHERE n.nspname IN {IN}"):
        for m in path.findall(text):
            if m not in seen and not os.path.exists(os.path.join(ROOT, m.rstrip("."))):
                seen.add(m)
                found.append((m, "named in the installed catalog (a comment or a function's body), not in the repository"))
    for dirpath, _, names in os.walk(os.path.join(ROOT, "schema")):
        for f in names:
            if f.endswith(".sql") and "dump" not in dirpath:
                src = os.path.join(dirpath, f)
                for m in path.findall(open(src, encoding="utf-8").read()):
                    if (m, src) not in seen and not os.path.exists(os.path.join(ROOT, m.rstrip("."))):
                        seen.add((m, src))
                        found.append((m, f"named in {os.path.relpath(src, ROOT)}, not in the repository"))
    out.append(("20. paths in the load order, the comments and the source that do not exist", found))
    return out


def main():
    now = datetime.datetime.now(datetime.timezone.utc)
    log_path = os.path.expanduser(f"~/schema-forge-lab-private/schema-consistency/schema_consistency_{now:%Y%m%dT%H%M%SZ}.log")
    os.makedirs(os.path.dirname(log_path), mode=0o700, exist_ok=True)
    log = [f"schema consistency, {now:%Y-%m-%d %H:%M:%S} UTC, schema_forge at {HOST}:{PORT} as {USER}; schemas {', '.join(SCHEMAS)}"]

    def say(text):
        print(text, flush=True)
        log.append(text)

    say(log[0])
    results = sorted([(title, rows(sql)) for title, sql in CHECKS] + [("9. functions nothing reaches", unused_functions())] + source_checks(),
                     key=lambda r: int(r[0].split(".")[0]))
    total = 0
    for title, found in results:
        say(f"\n== {title}: {len(found)}")
        for r in found:
            say(f"  {r[0]}" + (f"  {r[1]}" if len(r) > 1 and r[1] else ""))
        total += len(found)
    kinds = sum(1 for _, f in results if f)
    say(f"\n{'pass' if not total else 'FAIL'}  schema consistency: {total} findings in {kinds} of {len(results)} checks")
    with open(log_path, "w", encoding="utf-8") as f:
        f.write("\n".join(log) + "\n")
    os.chmod(log_path, 0o600)
    print(f"  the log: {log_path}")
    return 1 if total else 0


if __name__ == "__main__":
    sys.exit(main())
