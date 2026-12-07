#!/usr/bin/env python3
"""The product against the spec: an installed schema_forge (the owner's store, a deployment's container, or the source
installed into a container of its own) read as a service account, and checked against what the spec's decisions
(specs/spec_root.xml) say of it, each check named by its decision. The circle of trust's last link: not the source
against the README, the product against the spec. Read only.

  uuidv7-everywhere      every table's id is uuid, made by DEFAULT uuidv7(); no bigint or serial id anywhere;
                         every reference to a table a design holds is led by an index
  log-and-current-model  every foreign key between a design's rows is DEFERRABLE INITIALLY DEFERRED
  database-per-schema    one database, schema_forge; every table of a design (all but cortex.designs, the declarations,
                         and the workspace's and Sonar's tables) has a column design and UNIQUE (design, id), its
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
DECLARATIONS = ("cortex.engines", "cortex.engine_versions", "cortex.engine_flavors", "cortex.object_kinds", "cortex.plugins",
                "sonar.capture_kinds", "sonar.settings", "sonar.steps")
# database-per-schema: the tables it names as not a design's (the workspace and sonar namespaces, the knowledge
# namespace and each engine's k_*_at tables are matched by their names in the query)
NOT_A_DESIGNS = ("cortex.designs", *DECLARATIONS, "cortex.plugin_tables", "engine_mysql.connections")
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
AND n.nspname NOT IN ('workspace', 'sonar')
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
WHERE {REL} AND (n.nspname || '.' || c.relname) NOT IN {NOT_DESIGN_SQL}
AND n.nspname NOT IN ('knowledge', 'workspace', 'sonar') AND NOT (n.nspname LIKE 'engine\\_%' AND c.relname ~ '^k_.*_at$')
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
    ("kind-parts", "an object's kind is one its engine declares: cortex.objects references cortex.object_kinds", """
SELECT 'cortex.objects', 'no foreign key to cortex.object_kinds' WHERE NOT EXISTS (SELECT 1 FROM pg_constraint
  WHERE contype = 'f' AND conrelid = to_regclass('cortex.objects') AND confrelid = to_regclass('cortex.object_kinds'))"""),
    ("stable-schema-id", "a design is named by its id, never by its name: no reference to cortex.designs' name", """
SELECT k.conrelid::regclass || ' ' || k.conname, 'references cortex.designs by its name' FROM pg_constraint k
WHERE k.contype = 'f' AND k.confrelid = to_regclass('cortex.designs')
AND EXISTS (SELECT 1 FROM pg_attribute a WHERE a.attrelid = k.confrelid AND a.attnum = ANY (k.confkey) AND a.attname = 'name') ORDER BY 1"""),
    ("uuidv7-log", "the log, the turns and the locked versions are keyed by uuidv7() the database issues", """
SELECT t || '.id', coalesce((SELECT pg_get_expr(d.adbin, d.adrelid) FROM pg_attrdef d JOIN pg_attribute a ON a.attrelid = d.adrelid AND a.attnum = d.adnum
       WHERE d.adrelid = to_regclass(t) AND a.attname = 'id'), 'no default')
FROM unnest(ARRAY['cortex.operations', 'cortex.turns', 'cortex.locked_versions', 'cortex.row_changes']) t
WHERE to_regclass(t) IS NULL OR coalesce((SELECT pg_get_expr(d.adbin, d.adrelid) FROM pg_attrdef d JOIN pg_attribute a ON a.attrelid = d.adrelid
       AND a.attnum = d.adnum WHERE d.adrelid = to_regclass(t) AND a.attname = 'id'), '') !~ 'uuidv7\\(\\)' ORDER BY 1"""),
    ("every-change-in-a-turn", "every operation belongs to a turn: cortex.operations.turn NOT NULL, referencing cortex.turns", """
SELECT 'cortex.operations.turn', 'nullable or no reference to cortex.turns' WHERE NOT EXISTS (
  SELECT 1 FROM pg_attribute a JOIN pg_constraint k ON k.conrelid = a.attrelid AND k.contype = 'f' AND a.attnum = ANY (k.conkey)
  WHERE a.attrelid = to_regclass('cortex.operations') AND a.attname = 'turn' AND a.attnotnull AND k.confrelid = to_regclass('cortex.turns'))"""),
    ("reject-keeps", "nothing is deleted from the log: a turn may be rejected, and no service account deletes a turn, an operation or a row change", f"""
SELECT t, r || ' may DELETE' FROM unnest(ARRAY['cortex.turns', 'cortex.operations', 'cortex.row_changes']) t
CROSS JOIN unnest(ARRAY{qa.source_loader.services()}::text[]) r WHERE has_table_privilege(r, t, 'DELETE')
UNION ALL SELECT 'cortex.turns.state', 'no state rejected' WHERE NOT EXISTS (SELECT 1 FROM pg_constraint
  WHERE conrelid = to_regclass('cortex.turns') AND contype = 'c' AND pg_get_constraintdef(oid) LIKE '%''rejected''%') ORDER BY 1"""),
    ("plugin-writes", "a plugin's namespace is written by its own service account alone", f"""
SELECT n.nspname || '.' || c.relname, r || ' may ' || p FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
CROSS JOIN unnest(ARRAY{qa.source_loader.services()}::text[]) r CROSS JOIN unnest(ARRAY['INSERT', 'UPDATE', 'DELETE']) p
WHERE c.relkind IN ('r', 'p') AND n.nspname IN {IN} AND n.nspname IN (SELECT namespace FROM cortex.plugins WHERE kind <> 'core') AND r <> n.nspname || '_service'
AND has_table_privilege(r, c.oid, p) ORDER BY 1, 2"""),
    # decisions options-stay-typed and relational: JSONB stays for flavor_options and for a value the server keeps as JSON
    # (MySQL: an account's attributes)
    ("typed-core", "every option an engine names is a typed column: no json or jsonb column in an engine's tables of a design "
                   "but flavor_options and a value the server keeps as JSON", """
SELECT n.nspname || '.' || c.relname || '.' || a.attname, format_type(a.atttypid, a.atttypmod)
FROM pg_attribute a JOIN pg_class c ON c.oid = a.attrelid JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE c.relkind IN ('r', 'p') AND n.nspname LIKE 'engine\\_%' AND c.relname !~ '^k_.*_at$' AND a.attnum > 0 AND NOT a.attisdropped
AND a.atttypid IN ('json'::regtype, 'jsonb'::regtype) AND a.attname <> 'flavor_options'
AND (n.nspname || '.' || c.relname || '.' || a.attname) <> 'engine_mysql.accounts.attributes' ORDER BY 1"""),
    ("one-open-turn", "a design has at most one open turn, held by the database: a unique index on cortex.turns (design) WHERE state = 'open'", """
SELECT 'cortex.turns', 'no unique index on the design of open turns' WHERE NOT EXISTS (SELECT 1 FROM pg_index i
  WHERE i.indrelid = to_regclass('cortex.turns') AND i.indisunique AND pg_get_indexdef(i.indexrelid) ~ '\\(design\\) WHERE \\(state = ''open''::text\\)')"""),
    ("turn-lease", "an open turn holds its design while its lease runs: cortex.turns.lease_until, timestamptz, required while open", """
SELECT 'cortex.turns.lease_until', 'missing, or not timestamptz, or not required while open' WHERE NOT (
  EXISTS (SELECT 1 FROM pg_attribute WHERE attrelid = to_regclass('cortex.turns') AND attname = 'lease_until' AND atttypid = 'timestamptz'::regtype)
  AND EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid = to_regclass('cortex.turns') AND contype = 'c' AND pg_get_constraintdef(oid) LIKE '%lease_until IS NOT NULL%'))"""),
    ("undo-states", "an undo's operation records the turn it undid: cortex.operations.undoes", """
SELECT 'cortex.operations.undoes', 'missing' WHERE NOT EXISTS (SELECT 1 FROM pg_attribute WHERE attrelid = to_regclass('cortex.operations') AND attname = 'undoes')"""),
    ("knowledge-vectors", "a passage carries a nullable embedding from the start: knowledge.passages.embedding, a vector", """
SELECT 'knowledge.passages.embedding', 'missing, not a vector or required' WHERE NOT EXISTS (SELECT 1 FROM pg_attribute
  WHERE attrelid = to_regclass('knowledge.passages') AND attname = 'embedding' AND format_type(atttypid, atttypmod) LIKE '%vector%' AND NOT attnotnull)"""),
    ("knowledge-global-tables", "the knowledge is global to every design: no knowledge table or engine k_*_at table has a column design", """
SELECT n.nspname || '.' || c.relname, 'a column design' FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
JOIN pg_attribute a ON a.attrelid = c.oid AND a.attname = 'design' AND NOT a.attisdropped
WHERE c.relkind IN ('r', 'p') AND (n.nspname = 'knowledge' OR (n.nspname LIKE 'engine\\_%' AND c.relname ~ '^k_.*_at$')) ORDER BY 1"""),
    # a column named for a secret itself; MySQL's password policy options (password_expire, password_history ...) are
    # settings, not secrets, and how a password is kept (password_kept, password_env) names no secret
    ("connection-profiles", "no column holds a secret: none named for one (password, passwd, secret, token, api_key, private_key)", f"""
SELECT n.nspname || '.' || c.relname || '.' || a.attname, format_type(a.atttypid, a.atttypmod)
FROM pg_attribute a JOIN pg_class c ON c.oid = a.attrelid JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE {REL} AND a.attnum > 0 AND NOT a.attisdropped
AND a.attname ~ '^(password|passwd|pwd|secret|token|api_key|private_key)$|_(password|passwd|secret|token)$' ORDER BY 1"""),
    ("exact-migration", "an account's password hash is kept as the server holds it: engine_mysql.accounts.auth_string", """
SELECT 'engine_mysql.accounts.auth_string', 'missing' WHERE NOT EXISTS (SELECT 1 FROM pg_attribute WHERE attrelid = to_regclass('engine_mysql.accounts') AND attname = 'auth_string')"""),
]

# every confirmed decision the product is not checked against here, with why: proved by another tool, or about code,
# process, the app or the canvas and not held by the database. A confirmed decision in neither list is a finding.
ELSEWHERE = {
    "postgresql-bundled": "the release's packaging (sequence t06), not the database",
    "relational": "every column typed and commented: schema QA checks 5, 6, 7",
    "rules-as-triggers": "parked (lab/on-ice/rules): no rule installed",
    "cortex-and-engine-schemas": "the namespaces and their roles: decisions database-roles and owner-namespaces, checked here",
    "service-plugins": "which engines are built: the engines' folders and proofs (tools/mysql)",
    "features-as-owners": "each feature's namespace and roles: database-roles and owner-namespaces, checked here",
    "plugin-package": "a plugin's folder of the source: tools/sf/source_loader.py and schema QA check 19",
    "schema-lock": "the source and its manifest: tools/repository_rules_check.py",
    "schema-dump": "the lock: tools/local/installed_schema_lock.py and tools/local/store_drift_check.py",
    "schema-locked": "a process rule: the schema is designed before code",
    "service-accounts": "decision database-roles, checked here; who runs as which: the app's code",
    "live-first": "the app's reader, not the store",
    "definitions-first": "what a read captures: the engine's reader and its proofs",
    "mysql-versions": "the MySQL engine's versions: tools/mysql proofs",
    "usage-apart": "parked (lab/on-ice/usage)",
    "gentle-read": "the reader's behaviour on a server, not the store",
    "read-screen": "the canvas",
    "sonar-store": "tools/cortex/sonar_store_proof.py and tools/cortex/least_privilege_proof.py; schema QA checks 24 and 28 and the accepted file",
    "axon": "the server's name and its code: crates/axon, proved by the app's proofs (tools/app)",
    "knowledge-owner": "the knowledge namespace and its roles: database-roles and owner-namespaces, checked here",
    "knowledge-proven": "how facts are gathered: tools/knowledge proofs",
    "knowledge-builds": "which builds are harvested: tools/knowledge",
    "knowledge-answers": "answers are worked out when asked, never stored: the app",
    "agent-turn-landing": "the core's behaviour (crates/core, rebuilt)",
    "plugin-operations": "the store's behaviour (crates/store, rebuilt); the fence: decision plugin-writes, checked here",
    "operation-transaction": "the store's session settings (crates/store, rebuilt)",
    "bell-catch-up": "the bell's listener (crates/store, rebuilt)",
    "options-stay-typed": "decision typed-core, checked here",
    "cluster-scope": "where the cluster lives (sequence t07)",
    "many-writers": "SERIALIZABLE writes: the store's code; the ids: decision uuidv7-log, checked here",
    "embedding-models": "the app's choice of model",
    "estate-links": "planned (o9a)",
    "schemas-beyond-databases": "planned plugins",
    "rename-recorded": "planned (o8)",
    "column-impact": "planned (o7)",
    "srs-follows-code": "tools/srs_follows_code_check.py, run by tools/repository_rules_check.py and CI; tools/test_srs_follows_code_check.py proves it",
    "no-migrations-ever": "the source and the deployment: tools/sf/source_loader.py refuses every ALTER but row security's; tools/local/schema_update.py",
    "schema-qa-gates": "tools/local/schema_update.py runs the gates; tools/local/test_schema_update.py proves them",
    "column-names-mean": "schema QA check 4 and the accepted file",
    "delete-rules-per-reference": "schema QA check 18 and the accepted file",
    "time-column-names": "schema QA check 27 and the accepted file",
    "code-reset": "the repository's history",
    "branch-per-plugin": "how work is branched",
    "parameters-not-code": "the app's code",
    "open-builds": "the release",
    "xml-for-agents": "the repository's files: tools/repository_rules_check.py",
    "canvas-state": "the canvas",
    "engine-order": "the order engines are built",
    "rust-spec-check": "planned (tools/specs)",
    "task-keys": "commit and branch names",
    "harness-prs-held": "how pull requests are held",
    "mcp-stdio": "the MCP server",
    "rust-is-production": "the code's language",
    "python-engine-retired": "the code",
    "proof-server-against-server": "the engine's round-trip proofs (tools/app/mysql_round_trip.py)",
    "correctness-first": "a working rule",
    "canvas-speed": "the canvas",
    "local-origin": "the server's origin check",
    "interfaces": "the app's interfaces",
    "app-stack": "the app's stack",
    "binaries-source": "the release",
    "pg-driver": "the app's driver",
    "work-from-memory": "the server's memory",
    "order-after-store": "the order of work",
    "owner-tests-the-canvas": "a working rule",
    "api-contract": "the API",
    "product-identity": "the product's name and look",
    "builds-anywhere": "a working rule for builds: a build works from the spec alone",
}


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
    stale = sorted(set(ELSEWHERE) - {i for i, s in all_ if s == "confirmed"})
    unsorted = [i for i in rest if i not in ELSEWHERE]
    say(f"\n== confirmed decisions not about what the database holds, or proved by another tool ({len(rest) - len(unsorted)}), each with why")
    for i in rest:
        if i in ELSEWHERE:
            say(f"  elsewhere  {i}: {ELSEWHERE[i]}")
    say(f"\n== confirmed decisions neither checked here nor said why: {len(unsorted)}")
    for i in unsorted:
        say(f"  NOT      {i}: a decision of the spec no check covers and no reason names; check it here or say where it is proved")
    for i in stale:
        say(f"  NOT      {i}: named as proved elsewhere, but not a confirmed decision of the spec")
    found_total += len(unsorted) + len(stale)
    say(f"\n== the score: {len(checked) - len(failed)} of {len(checked)} decisions checked hold; {found_total} places not as the spec says; "
        f"{len(rest) - len(unsorted)} confirmed decisions proved elsewhere, each named; {len(unsorted)} unsorted")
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
