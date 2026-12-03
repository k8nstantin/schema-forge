#!/usr/bin/env python3
"""The product against the spec: an installed schema_forge (the owner's store, a deployment's container, or the source
installed into a container of its own) read as a service account, and checked against what the spec's decisions
(specs/spec_root.xml) say of it, each check named by its decision. The circle of trust's last link: not the source
against the README, the product against the spec. Read only.

  uuidv7-everywhere      every table's id is uuid, made by DEFAULT uuidv7(); no bigint or serial id anywhere;
                         every reference to a table a design holds is led by an index
  log-and-current-model  every foreign key is DEFERRABLE INITIALLY DEFERRED
  database-per-schema    one database, schema_forge; every table of a design (all but cortex.designs, the engines'
                         declarations and the workspace's tables) has a column design and UNIQUE (design, id), its
                         primary key the one column id
  database-roles         every namespace has <namespace>_owner (no sign in) and <namespace>_service (signs in)
  owner-namespaces       every namespace, and every table and function in it, is owned by <namespace>_owner
  order-keys             a place in a list people order (namespaces, objects) is numeric; a place the server's catalog
                         gives (columns, index parts) is an integer
  fence-per-statement    every policy reads the asking account's designs as design IN (SELECT cortex.designs_of(...))
  pgvector-bundled       the extension vector is installed
Every other confirmed decision is printed as not checked here, by name: never passed in silence.

  python3 tools/local/spec_product_check.py --source
  python3 tools/local/spec_product_check.py [--host 127.0.0.1] [--port 5432] [--user cortex_reader] [--accounts-file FILE]

The log goes to ~/schema-forge-lab-private/spec-product/.
"""
import datetime
import os
import secrets
import sys
import xml.etree.ElementTree as ET

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.dirname(HERE))
import schema_consistency_check as qa  # noqa: E402  (its connection and rows(); the same arguments)
from sf import source_loader  # noqa: E402
from sf.store_container import Store  # noqa: E402

ROOT = qa.ROOT
IN, REL = qa.IN, qa.REL
NAMESPACES = qa.REPO_SCHEMAS
# uuidv7-everywhere: the engines' declarations, keyed by their names
DECLARATIONS = ("cortex.engines", "cortex.engine_versions", "cortex.engine_flavors", "cortex.object_kinds", "cortex.plugins")
# database-per-schema: the tables it names as not a design's (cortex.workspace_*, the knowledge namespace and each
# engine's k_*_at tables are matched by their names in the query)
NOT_A_DESIGNS = ("cortex.designs", *DECLARATIONS, "cortex.plugin_tables", "cortex.connection_tests", "cortex.connection_test_steps",
                 "cortex.connection_test_rights", "cortex.read_scopes", "cortex.read_scope_kinds", "cortex.read_scope_objects",
                 "engine_mysql.connections")
NOT_DESIGN_SQL = "(" + ", ".join(f"'{t}'" for t in NOT_A_DESIGNS) + ")"
DECLARATIONS_SQL = "(" + ", ".join(f"'{t}'" for t in DECLARATIONS) + ")"

CHECKS = [
    # the decision's exception: a plugin's row extends a cortex row and keeps its id (its id a foreign key to that row's)
    ("uuidv7-everywhere", "every table's id is uuid, made by DEFAULT uuidv7(), or the id of the cortex row it extends", f"""
SELECT n.nspname || '.' || c.relname || '.id', format_type(a.atttypid, a.atttypmod) || ' DEFAULT ' || coalesce(pg_get_expr(d.adbin, d.adrelid), '(none)')
FROM pg_attribute a JOIN pg_class c ON c.oid = a.attrelid JOIN pg_namespace n ON n.oid = c.relnamespace
LEFT JOIN pg_attrdef d ON d.adrelid = a.attrelid AND d.adnum = a.attnum
WHERE {REL} AND a.attname = 'id' AND NOT a.attisdropped AND (n.nspname || '.' || c.relname) NOT IN {DECLARATIONS_SQL}
AND (a.atttypid <> 'uuid'::regtype OR (coalesce(pg_get_expr(d.adbin, d.adrelid), '') !~ 'uuidv7\\(\\)'
     AND NOT EXISTS (SELECT 1 FROM pg_constraint k WHERE k.conrelid = c.oid AND k.contype = 'f' AND a.attnum = ANY (k.conkey)))) ORDER BY 1"""),
    ("uuidv7-everywhere", "no bigint, serial or identity id anywhere", f"""
SELECT n.nspname || '.' || c.relname || '.' || a.attname, format_type(a.atttypid, a.atttypmod) || CASE WHEN a.attidentity <> '' THEN ' identity' ELSE '' END
FROM pg_attribute a JOIN pg_class c ON c.oid = a.attrelid JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE {REL} AND NOT a.attisdropped AND a.attnum > 0 AND (a.attidentity <> '' OR (a.attname = 'id' AND a.atttypid IN ('int8'::regtype, 'int4'::regtype))
  OR EXISTS (SELECT 1 FROM pg_attrdef d WHERE d.adrelid = a.attrelid AND d.adnum = a.attnum AND pg_get_expr(d.adbin, d.adrelid) LIKE 'nextval(%')) ORDER BY 1"""),
    ("uuidv7-everywhere", "every reference to a table a design holds is led by an index",
     qa.FK_UNINDEXED.replace("{held}", "")),
    # the log puts a design's rows back in any order: every reference from a design's row to a design's row is deferred
    ("log-and-current-model", "every reference between a design's rows is DEFERRABLE INITIALLY DEFERRED", f"""
SELECT k.conrelid::regclass || ' ' || k.conname, CASE WHEN NOT k.condeferrable THEN 'not deferrable' ELSE 'deferrable, initially immediate' END
       || ' -> ' || k.confrelid::regclass
FROM pg_constraint k JOIN pg_class c ON c.oid = k.conrelid JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE k.contype = 'f' AND {REL} AND NOT (k.condeferrable AND k.condeferred)
AND EXISTS (SELECT 1 FROM pg_attribute d WHERE d.attrelid = k.conrelid AND d.attname = 'design' AND NOT d.attisdropped)
AND {qa.DESIGN_HELD} ORDER BY 1"""),
    ("database-per-schema", "one database: schema_forge, and no other made by the install", """
SELECT datname, 'a database beside schema_forge and the server''s own' FROM pg_database
WHERE datname NOT IN ('schema_forge', 'postgres', 'template0', 'template1') ORDER BY 1"""),
    ("database-per-schema", "every table of a design has a column design and UNIQUE (design, id), its primary key the one column id", f"""
SELECT n.nspname || '.' || c.relname, concat_ws('; ',
  CASE WHEN NOT EXISTS (SELECT 1 FROM pg_attribute a WHERE a.attrelid = c.oid AND a.attname = 'design' AND NOT a.attisdropped) THEN 'no column design' END,
  CASE WHEN NOT EXISTS (SELECT 1 FROM pg_constraint u WHERE u.conrelid = c.oid AND u.contype IN ('u', 'p')
       AND (SELECT array_agg(attname::text ORDER BY attname) FROM pg_attribute WHERE attrelid = c.oid AND attnum = ANY (u.conkey)) = ARRAY['design', 'id'])
       THEN 'no UNIQUE (design, id)' END,
  CASE WHEN NOT EXISTS (SELECT 1 FROM pg_constraint p WHERE p.conrelid = c.oid AND p.contype = 'p' AND array_length(p.conkey, 1) = 1
       AND (SELECT attname FROM pg_attribute WHERE attrelid = c.oid AND attnum = p.conkey[1]) = 'id') THEN 'its primary key is not the one column id' END)
FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE {REL} AND (n.nspname || '.' || c.relname) NOT IN {NOT_DESIGN_SQL} AND c.relname NOT LIKE 'workspace\\_%'
AND n.nspname <> 'knowledge' AND NOT (n.nspname LIKE 'engine\\_%' AND c.relname ~ '^k_.*_at$')
AND (NOT EXISTS (SELECT 1 FROM pg_attribute a WHERE a.attrelid = c.oid AND a.attname = 'design' AND NOT a.attisdropped)
  OR NOT EXISTS (SELECT 1 FROM pg_constraint u WHERE u.conrelid = c.oid AND u.contype IN ('u', 'p')
       AND (SELECT array_agg(attname::text ORDER BY attname) FROM pg_attribute WHERE attrelid = c.oid AND attnum = ANY (u.conkey)) = ARRAY['design', 'id'])
  OR NOT EXISTS (SELECT 1 FROM pg_constraint p WHERE p.conrelid = c.oid AND p.contype = 'p' AND array_length(p.conkey, 1) = 1
       AND (SELECT attname FROM pg_attribute WHERE attrelid = c.oid AND attnum = p.conkey[1]) = 'id'))
ORDER BY 1"""),
    ("database-roles", "every namespace has <namespace>_owner, no sign in, and <namespace>_service, signs in", f"""
SELECT ns || '_' || kind, CASE WHEN r.rolname IS NULL THEN 'missing' ELSE 'signs in: ' || r.rolcanlogin END
FROM unnest(ARRAY{NAMESPACES}::text[]) ns CROSS JOIN (VALUES ('owner', false), ('service', true)) k(kind, login)
LEFT JOIN pg_roles r ON r.rolname = ns || '_' || kind
WHERE r.rolname IS NULL OR r.rolcanlogin <> k.login ORDER BY 1"""),
    ("owner-namespaces", "every namespace, and every table and function in it, owned by <namespace>_owner", f"""
SELECT nspname, pg_get_userbyid(nspowner) FROM pg_namespace WHERE nspname IN {IN} AND pg_get_userbyid(nspowner) <> nspname || '_owner'
UNION ALL SELECT n.nspname || '.' || c.relname, pg_get_userbyid(c.relowner) FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE n.nspname IN {IN} AND c.relkind IN ('r', 'p', 'v', 'm', 'S') AND pg_get_userbyid(c.relowner) <> n.nspname || '_owner'
UNION ALL SELECT p.oid::regprocedure::text, pg_get_userbyid(p.proowner) FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
WHERE n.nspname IN {IN} AND pg_get_userbyid(p.proowner) <> n.nspname || '_owner' ORDER BY 1"""),
    ("order-keys", "a place in a list people order is numeric, a place the server's catalog gives an integer", """
SELECT t || '.position', coalesce(format_type(a.atttypid, a.atttypmod), 'missing') || ', the decision: ' || want
FROM (VALUES ('cortex.namespaces', 'numeric'), ('cortex.objects', 'numeric'), ('cortex.columns', 'integer'), ('cortex.index_parts', 'integer')) v(t, want)
LEFT JOIN pg_attribute a ON a.attrelid = to_regclass(v.t) AND a.attname = 'position' AND NOT a.attisdropped
WHERE coalesce(format_type(a.atttypid, a.atttypmod), '') <> want ORDER BY 1"""),
    ("fence-per-statement", "every policy fences by design IN (SELECT cortex.designs_of(...)), a connection by engine "
                            "IN (SELECT cortex.engines_of(...)), or reads every row (USING true)", f"""
SELECT n.nspname || '.' || c.relname || ' ' || p.polname, regexp_replace(coalesce(pg_get_expr(p.polqual, p.polrelid), '(no USING)'), '\\s+', ' ', 'g')
FROM pg_policy p JOIN pg_class c ON c.oid = p.polrelid JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE n.nspname IN {IN} AND coalesce(pg_get_expr(p.polqual, p.polrelid), '') !~ 'IN \\(\\s*SELECT cortex\\.(designs_of|engines_of)\\('
AND coalesce(pg_get_expr(p.polqual, p.polrelid), '') <> 'true' ORDER BY 1"""),
    ("pgvector-bundled", "the extension vector is installed", """
SELECT 'vector', 'not installed' WHERE NOT EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'vector')"""),
]


def decisions():
    root = ET.parse(os.path.join(ROOT, "specs", "spec_root.xml")).getroot()
    return [(d.get("id"), d.get("status")) for d in root.iter("decision")]


def run(say):
    all_ = decisions()
    ids = {i for i, _ in all_}
    unknown = sorted({d for d, _, _ in CHECKS} - ids)
    if unknown:
        raise SystemExit(f"FAIL  checks named for decisions the spec does not have: {', '.join(unknown)}")
    found_total, failed = 0, set()
    for decision, what, sql in CHECKS:
        found = qa.rows(sql)
        found_total += len(found)
        if found:
            failed.add(decision)
        say(f"\n== {decision}: {what}: {'pass' if not found else f'{len(found)} not as the spec says'}")
        for f in found:
            say(f"  NOT      {f[0]}" + (f"  {f[1]}" if len(f) > 1 and f[1] else ""))
    checked = sorted({d for d, _, _ in CHECKS})
    rest = [i for i, s in all_ if s == "confirmed" and i not in checked]
    say(f"\n== confirmed decisions not checked here ({len(rest)}): proved elsewhere (their where=) or not yet by a tool")
    say("  " + ", ".join(rest))
    say(f"\n== the score: {len(checked) - len(failed)} of {len(checked)} decisions checked hold; {found_total} places not as the spec says; "
        f"{len(rest)} confirmed decisions not checked here")
    return found_total


def main():
    now = datetime.datetime.now(datetime.timezone.utc)
    log = []

    def say(text):
        print(text, flush=True)
        log.append(text)

    if "--source" in sys.argv[1:]:
        pw = secrets.token_urlsafe(24)
        with Store("sf-spec-product", published=True) as store:
            source_loader.install_all(store, {"cortex_reader": pw})
            qa.Conn.host, qa.Conn.port, qa.Conn.user, qa.Conn.env = "127.0.0.1", store.port, "cortex_reader", dict(os.environ, PGPASSWORD=pw)
            say(f"the product against the spec, {now:%Y-%m-%d %H:%M:%S} UTC: the source installed into {store.name} (dropped after), as cortex_reader")
            found = run(say)
    else:
        qa.Conn.host, qa.Conn.port, qa.Conn.user = qa.arg("--host", "127.0.0.1"), qa.arg("--port", "5432"), qa.arg("--user", "cortex_reader")
        accounts = os.path.expanduser(qa.arg("--accounts-file", "~/schema-forge-lab-private/local-accounts.env"))
        qa.Conn.env = dict(os.environ, PGPASSWORD=qa.password(qa.Conn.user, accounts))
        say(f"the product against the spec, {now:%Y-%m-%d %H:%M:%S} UTC: schema_forge at {qa.Conn.host}:{qa.Conn.port}, as {qa.Conn.user}")
        found = run(say)
    say(f"\n{'pass' if not found else 'FAIL'}  the product against the spec: {found} places not as the spec says")
    path = os.path.expanduser(f"~/schema-forge-lab-private/spec-product/spec_product_{now:%Y%m%dT%H%M%SZ}.log")
    os.makedirs(os.path.dirname(path), mode=0o700, exist_ok=True)
    with open(path, "w", encoding="utf-8") as f:
        f.write("\n".join(log) + "\n")
    os.chmod(path, 0o600)
    print(f"  the log: {path}")
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main())
