#!/usr/bin/env python3
"""Sonar's probe (docs/reading_a_source.xml, the owner, 2026-12-04): a short-lived tool that learns, on real servers and
the real store, what the Rust crates are to build. Phase 1, capture and landing: a MySQL schema read the two ways Sonar
reads one, from a dump file replayed into a throwaway server of its version, and from a live server through a saved
connection; every statement Sonar will send, on N sessions at once, timed; every answer landed in the store as Sonar
lands it (sonar.captures, capture_items, and each row of each answer a JSONB row of sonar.capture_rows, in the
capture's own partition, written as sonar_service); then what it cost and what it holds, counted, and the two ways in
compared row for row. Phases 2 (populate) and 3 (verify) follow, each run and reported before the next.

What it reads, per database: SCHEMATA; TABLES, COLUMNS, STATISTICS and PARTITIONS by batches of tables; VIEWS,
ROUTINES and PARAMETERS, and one SHOW CREATE per view, routine, trigger and event; TRIGGERS and EVENTS; the keys
(TABLE_CONSTRAINTS, KEY_COLUMN_USAGE, REFERENTIAL_CONSTRAINTS, CHECK_CONSTRAINTS where the version has it). Each
catalog query selects every column the server's own information_schema gives that table at its version, but the
statistics columns the manual names as fetched from the engine (TABLE_ROWS, DATA_LENGTH, CARDINALITY ...), which a
schema read never selects. A statement a version refuses is kept refused, with the server's errno, as Sonar keeps it.

The sources, each read on each version it loads on: the repository's sample (tools/mysql/samples) and, when on this
machine, the owner's private schema (~/schema-forge-lab-private/mysql-baseline.sql: only counts printed, never a
name of it). The store: the source installed in a container (tools/sf/source_loader.py), dropped after.

  python3 tools/sonar/sonar_probe.py [--sessions 4] [--batch 500] [--versions 5.7,8.0] [--sample-only] [--keep]
"""
import concurrent.futures
import hashlib
import json
import os
import re
import subprocess
import sys
import time
import xml.etree.ElementTree as ET

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
from sf.server_containers import MySQL  # noqa: E402
from sf.source_loader import ROOT, install_all  # noqa: E402
from sf.store_container import Store  # noqa: E402

ARGS = sys.argv[1:]


def arg(name, default):
    return ARGS[ARGS.index(name) + 1] if name in ARGS and ARGS.index(name) + 1 < len(ARGS) else default


SESSIONS = int(arg("--sessions", "4"))
BATCH = int(arg("--batch", "500"))
VERSIONS = arg("--versions", "5.7,8.0").split(",")
SAMPLES = os.path.join(ROOT, "tools", "mysql", "samples")
PRIVATE = os.path.expanduser("~/schema-forge-lab-private/mysql-baseline.sql")
SYSTEM = ("mysql", "sys", "information_schema", "performance_schema")
# the columns MySQL's manual names as statistics, fetched from the engine (information_schema_stats_expiry) or measured:
# a schema read never selects them (docs/reading_a_source.xml, MySQL's own costs)
STATISTICS = {"TABLE_ROWS", "AVG_ROW_LENGTH", "DATA_LENGTH", "MAX_DATA_LENGTH", "INDEX_LENGTH", "DATA_FREE", "AUTO_INCREMENT",
              "CREATE_TIME", "UPDATE_TIME", "CHECK_TIME", "CHECKSUM", "CARDINALITY"}
# what Sonar reads of a schema is engine_mysql's knowledge, never the person's: every catalog table its catalog map
# (engines/mysql/catalog_map.toml) classes design, as many of them as the server's version has
CATALOG_MAP = os.path.join(ROOT, "engines", "mysql", "catalog_map.toml")
# which of a catalog table's columns names the database, the object and the part, by the names MySQL gives them (the
# probe's reading of them; for Sonar, engine_mysql's driver's knowledge)
SCHEMA_COLUMNS = ("TABLE_SCHEMA", "SCHEMA_NAME", "ROUTINE_SCHEMA", "SPECIFIC_SCHEMA", "TRIGGER_SCHEMA", "EVENT_SCHEMA", "CONSTRAINT_SCHEMA",
                  "VIEW_SCHEMA", "DB")
OBJECT_COLUMNS = ("TABLE_NAME", "ROUTINE_NAME", "SPECIFIC_NAME", "TRIGGER_NAME", "EVENT_NAME", "VIEW_NAME", "NAME")
PART_COLUMNS = ("COLUMN_NAME", "INDEX_NAME", "PARTITION_NAME", "PARAMETER_NAME", "CONSTRAINT_NAME")
# each read catalog table, for the source being read: {"schema.table": (step, schema column, object column, part
# column, batched by tables)}; filled by plan()
CATALOG = {}


def step_of(table):
    """The step a design catalog table is read in (the gears' names, sonar.steps): the probe's grouping, to be
    engine_mysql's in the catalog map."""
    t = table.split(".", 1)[1].upper()
    if "CONSTRAINT" in t or t == "KEY_COLUMN_USAGE":
        return "keys"
    if t.startswith(("VIEW", "ROUTINE", "JSON_DUALITY")) or t in ("PARAMETERS", "LIBRARIES", "PROC", "FUNC"):
        return "views_routines"
    if t in ("TRIGGERS", "EVENTS", "EVENT"):
        return "triggers_events"
    if "PRIV" in t or t.startswith(("USER", "ROLE", "DEFAULT_ROLES", "GLOBAL_GRANTS", "DB")):
        return "accounts"
    if t.startswith(("SCHEMATA", "TABLES", "COLUMNS", "STATISTICS", "PARTITIONS", "COLUMN_STATISTICS")) and not t.startswith("TABLESPACES"):
        return "tables"
    return "server"


def design_tables():
    """Every catalog table engine_mysql's catalog map classes design."""
    import tomllib
    return [e["t"] for e in tomllib.load(open(CATALOG_MAP, "rb"))["tables"] if e.get("class") == "design" and "*" not in e["t"]]
# a SHOW CREATE per object of these kinds: (its step, its statement, its catalog query listing (schema, name))
SHOW_CREATE = {
    "VIEW": ("views_routines", "SHOW CREATE VIEW", "SELECT TABLE_SCHEMA, TABLE_NAME FROM information_schema.VIEWS"),
    "PROCEDURE": ("views_routines", "SHOW CREATE PROCEDURE", "SELECT ROUTINE_SCHEMA, ROUTINE_NAME FROM information_schema.ROUTINES WHERE ROUTINE_TYPE = 'PROCEDURE'"),
    "FUNCTION": ("views_routines", "SHOW CREATE FUNCTION", "SELECT ROUTINE_SCHEMA, ROUTINE_NAME FROM information_schema.ROUTINES WHERE ROUTINE_TYPE = 'FUNCTION'"),
    "TRIGGER": ("triggers_events", "SHOW CREATE TRIGGER", "SELECT TRIGGER_SCHEMA, TRIGGER_NAME FROM information_schema.TRIGGERS"),
    "EVENT": ("triggers_events", "SHOW CREATE EVENT", "SELECT EVENT_SCHEMA, EVENT_NAME FROM information_schema.EVENTS"),
}
NIL = "{http://www.w3.org/2001/XMLSchema-instance}nil"
# fields each server keeps of its own, never the schema's: when an object was made or changed, when a grant was given,
# an account's salted hash and when it was set. Comparing two servers of one schema sets these aside, by name
SERVERS_OWN = {"CREATED", "LAST_ALTERED", "Created", "created", "modified", "Timestamp", "authentication_string", "password_last_changed",
               # found by the probe: 8.0 runs the event scheduler by default, so each server's events run and record when
               # (5.7's is off): live state, a counter of the server's, not the schema
               "LAST_EXECUTED", "last_executed"}
# what a real mysqldump does not carry, found by the probe (2026-12-04, MySQL 8.0): (catalog table, column): why. A
# difference there between a live server and its dump is named, not failed; any other fails. Sonar tells the person
# what a dump cannot know (a lost option is unknown from a dump, never reported as off)
DUMP_LIMITS = {
    ("information_schema.SCHEMATA_EXTENSIONS", "OPTIONS"): "lost: mysqldump writes no ALTER DATABASE ... READ ONLY, so a dump cannot say a database is read only",
    ("information_schema.STATISTICS", "NULLABLE"): "derived: a functional key part's NULLABLE is the server's report of its hidden column, written by no CREATE, "
                                                   "and changes when the index is made again from a dump",
}
# which privilege each read needs, by MySQL's manual (the probe's statement of it; for Sonar, engine_mysql's knowledge,
# kept by version by the harvester): a read the account cannot make is planned skipped, naming what it needs.
# (kind, at): kind global (a privilege on *.*), db (on the object's database or *.*), mysql (SELECT on mysql)
NEEDS = {
    "SHOW CREATE VIEW": ("SHOW VIEW", "db"),
    "SHOW CREATE PROCEDURE": ("SHOW_ROUTINE", "global"),   # 8.0.20 and later; 5.7: SELECT on mysql.proc (below)
    "SHOW CREATE FUNCTION": ("SHOW_ROUTINE", "global"),
    "SHOW CREATE TRIGGER": ("TRIGGER", "db"),
    "SHOW CREATE EVENT": ("EVENT", "db"),
    "mysql": ("SELECT", "mysql"),
    "performance_schema": ("SELECT", "performance_schema"),
    # found by the probe: the server refuses these without PROCESS (ERROR 1227), on 5.7 and 8.0
    "information_schema.FILES": ("PROCESS", "global"),
    "information_schema.TABLESPACES": ("PROCESS", "global"),
}
# what an account needs to see an object at all: information_schema leaves out an object the account holds no
# privilege for, silently (by kind; a routine on 5.7: SELECT on mysql.proc)
SEE = {"table": ("SELECT", "db"), "view": ("SELECT", "db"), "trigger": ("TRIGGER", "db"), "event": ("EVENT", "db"),
       "procedure": ("SHOW_ROUTINE", "global"), "function": ("SHOW_ROUTINE", "global")}


def say(line):
    print(line, flush=True)


# the owner's private schema: none of its names is ever printed; a name of it reads as "a database" or "an object"
MASK = {"on": False}


def nm(name, what="a database"):
    return what if MASK["on"] else name


def q(s):
    """A MySQL string literal."""
    return "'" + s.replace("\\", "\\\\").replace("'", "''") + "'"


def ident(s):
    return "`" + s.replace("`", "``") + "`"


class Source:
    """A MySQL server in a container, read as Sonar reads it: each statement on a session of its own, its answer in
    the client's XML form (a NULL is xsi:nil, never the text NULL), every value as the server gave it."""

    def __init__(self, server, user="root", password=None):
        self.server, self.user, self.password = server, user, password

    def run(self, statement):
        """(rows, seconds, error): rows as [{column: value}], in the server's order; error (errno, sqlstate, message)."""
        start = time.monotonic()
        env = ["-e", f"MYSQL_PWD={self.password}"] if self.password else []
        r = subprocess.run(["docker", "exec", *env, "-i", self.server.name, "mysql", f"-u{self.user}", "--default-character-set=utf8mb4", "--xml",
                            "-e", statement], capture_output=True)
        took = time.monotonic() - start
        if r.returncode:
            text = r.stderr.decode("utf-8", "replace").strip()
            m = re.search(r"ERROR (\d+) \((\w{5})\)[^:]*: (.*)", text)
            return None, took, (int(m.group(1)), m.group(2), m.group(3)) if m else (0, "HY000", text[:400])
        rows = []
        out = r.stdout.decode("utf-8", "replace").strip()
        if out:
            for row in ET.fromstring(out).iter("row"):
                rows.append({f.get("name"): (None if f.get(NIL) == "true" else (f.text or "")) for f in row.iter("field")})
        return rows, took, None


def plan(src, version, catalog=None):
    """The capture's plan: every statement Sonar sends, in order, each (step, source, statement, namespace, object).
    The version's catalog tables and their columns are read through catalog (an account that sees them all): what a
    version has is engine_mysql's knowledge of the version, never what one account happens to see."""
    catalog = catalog or src
    items = [("settings", "server", "SELECT @@version AS version, @@version_comment AS version_comment, @@server_uuid AS server_uuid, "
              "CURRENT_USER() AS account, @@read_only AS read_only, @@sql_mode AS sql_mode, @@lower_case_table_names AS lower_case_table_names, "
              "@@character_set_server AS character_set_server, @@collation_server AS collation_server", None, None),
             ("settings", "load", "SHOW GLOBAL STATUS WHERE Variable_name IN ('Threads_running', 'Threads_connected')", None, None)]
    # the catalog tables this version has, with their columns, as the server gives them
    have, _, _ = catalog.run("SELECT TABLE_SCHEMA, TABLE_NAME, COLUMN_NAME FROM information_schema.COLUMNS "
                         "WHERE TABLE_SCHEMA IN ('information_schema', 'mysql', 'performance_schema') ORDER BY TABLE_SCHEMA, TABLE_NAME, ORDINAL_POSITION")
    columns = {}
    for r in have:
        columns.setdefault(f"{r['TABLE_SCHEMA']}.{r['TABLE_NAME']}".lower(), (f"{r['TABLE_SCHEMA']}.{r['TABLE_NAME']}", []))[1].append(r["COLUMN_NAME"])
    dbs = [r["SCHEMA_NAME"] for r in src.run("SELECT SCHEMA_NAME FROM information_schema.SCHEMATA ORDER BY SCHEMA_NAME")[0] if r["SCHEMA_NAME"] not in SYSTEM]
    tables = {}
    for r in src.run(f"SELECT TABLE_SCHEMA, TABLE_NAME FROM information_schema.TABLES WHERE TABLE_SCHEMA NOT IN ({', '.join(map(q, SYSTEM))}) "
                     "ORDER BY TABLE_SCHEMA, TABLE_NAME")[0]:
        tables.setdefault(r["TABLE_SCHEMA"], []).append(r["TABLE_NAME"])
    CATALOG.clear()
    plan.absent = []
    for wanted in design_tables():
        found = columns.get(wanted.lower())
        if not found:
            plan.absent.append(wanted)  # classed design, not on this version
            continue
        table, cols = found
        upper = {c.upper(): c for c in cols}
        pick = lambda names: next((upper[n] for n in names if n in upper), None)  # noqa: E731
        schema_col, object_col, part_col = pick(SCHEMA_COLUMNS), pick(OBJECT_COLUMNS), pick(PART_COLUMNS)
        by_tables = object_col is not None and object_col.upper() == "TABLE_NAME" and schema_col is not None
        CATALOG[table] = (step_of(table), schema_col, object_col, part_col, by_tables)
        chosen = [c for c in cols if c.upper() not in STATISTICS]
        select = ", ".join(ident(c) for c in chosen)
        # finding: a catalog read without ORDER BY comes back in whatever order the server keeps, which differs between
        # two servers of one schema: every read orders its rows by every column it selects, so a row's place is its own
        order = " ORDER BY " + ", ".join(str(i) for i in range(1, len(chosen) + 1))
        if schema_col is None:
            # the server's own (accounts, tablespaces, plugins): read whole, once
            items.append((step_of(table), table, f"SELECT {select} FROM {table}{order}", None, None))
            continue
        for db in dbs:
            base = f"SELECT {select} FROM {table} WHERE {ident(schema_col)} = {q(db)}"
            if by_tables:
                names = tables.get(db, [])
                for i in range(0, len(names), BATCH):
                    items.append((step_of(table), table, base + f" AND {ident(object_col)} IN ({', '.join(map(q, names[i:i + BATCH]))}){order}", db, None))
            else:
                items.append((step_of(table), table, base + order, db, None))
    for kind, (step, show, listing) in SHOW_CREATE.items():
        for r in src.run(listing)[0]:
            s, n = list(r.values())
            if s not in SYSTEM:
                items.append((step, show, f"{show} {ident(s)}.{ident(n)}", s, n))
    return items


def grants(src):
    """The account's privileges, as SHOW GRANTS gives them: {scope: {privilege}}, scope *.* or db.* or db.table."""
    rows, _, err = src.run("SHOW GRANTS")
    out = {}
    for r in rows or []:
        line = list(r.values())[0]
        m = re.match(r"GRANT (.+?) ON (\S+) TO ", line)
        if m:
            scope = m.group(2).replace("`", "")
            out.setdefault(scope, set()).update(p.strip().upper() for p in m.group(1).split(","))
    return out


def need_of(item, version):
    """(privilege, at) a read needs, or None when it needs none (information_schema answers every account, leaving
    out what it may not see)."""
    step, source, statement, ns, obj = item
    if source.startswith("SHOW CREATE"):
        if source in ("SHOW CREATE PROCEDURE", "SHOW CREATE FUNCTION") and version.startswith("5."):
            return ("SELECT", "mysql")  # 5.7 keeps routines' bodies in mysql.proc; SHOW_ROUTINE came in 8.0.20
        return NEEDS[source]
    if source in NEEDS:
        return NEEDS[source]
    for schema in ("mysql", "performance_schema"):
        if source.startswith(schema + "."):
            return NEEDS[schema]
    return None


def held(g, need, db):
    """Whether the grants g give a need for a database."""
    priv, at = need
    def has(scope):
        p = g.get(scope, set())
        return priv in p or "ALL PRIVILEGES" in p
    if has("*.*"):
        return True
    if at in ("mysql", "performance_schema"):
        return has(f"{at}.*")
    if at == "db" and db:
        return has(f"{db}.*") or any(s.startswith(f"{db}.") and has(s) for s in g)
    return False


def picked(pick, db, name=None):
    """Whether the person's pick takes a database, or an object of it: no pick takes everything."""
    if not pick:
        return True
    return db in pick or (name is not None and f"{db}.{name}" in pick) or (name is None and any(p.startswith(f"{db}.") for p in pick))


def object_of(source, row):
    """(namespace, object, part) of an answer's row, by its catalog table's columns."""
    if source in CATALOG:
        _, s, o, p, _ = CATALOG[source]
        part = row.get(p) if p else None
        if source.upper().endswith(".STATISTICS") and part is not None:
            part = f"{part}#{row.get('SEQ_IN_INDEX')}"
        obj = row.get(o) if o else None
        return (row.get(s) or None) if s else None, obj or None, (part or None) if obj else None
    return None, None, None


def read(src, items):
    """Every item run, SESSIONS at once, in the plan's order of start: [(item, rows, seconds, error)]."""
    with concurrent.futures.ThreadPoolExecutor(SESSIONS) as pool:
        return list(zip(items, pool.map(lambda it: src.run(it[2]), items)))


def copy_text(v):
    """A value as COPY's text format writes it."""
    if v is None:
        return "\\N"
    return str(v).replace("\\", "\\\\").replace("\t", "\\t").replace("\n", "\\n").replace("\r", "\\r")


def land(store, workspace, how, dump, results, probe, kind="schema"):
    """The capture written as Sonar writes it, as sonar_service: the capture, its partition opened, every item with
    its outcome, every row of every answer. Returns the capture's id."""
    version = probe.get("version")
    extra = (f", dump_name, dump_sha256) VALUES ('{workspace}', '{kind}', 'mysql', 'dump', {pq(dump[0])}, '{dump[1]}'"
             if how == "dump" else f") VALUES ('{workspace}', '{kind}', 'mysql', 'connection'")
    out = store.sql(f"""BEGIN; SET ROLE sonar_service;
        INSERT INTO sonar.captures (workspace, kind, engine, source{extra}) RETURNING id;
        COMMIT;""")[1].split()
    cap = out[0]
    store.sql(f"BEGIN; SET ROLE sonar_service; SELECT sonar.open_capture('{cap}'); "
              f"UPDATE sonar.captures SET source_version = {pq(version)}, source_identity = {pq(probe.get('server_uuid'))}, "
              f"account = {pq(probe.get('account'))}, state = 'listed' WHERE id = '{cap}'; COMMIT;")
    # finding: COPY FROM is refused on a table with row security for any role but its owner, so Sonar, writing as
    # sonar_service, lands its rows by INSERT, many rows a statement
    items, rows = [], []
    for pos, ((step, source, statement, ns, obj), answer, took, err) in enumerate(results, 1):
        item = new_uuid7()
        if err and err[0] == "skip":
            # planned, not sent: the account may not make it; what it needs is kept as its message
            priv, at = err[1]
            need = f"needs {priv} on {'*.*' if at == 'global' else (ns + '.*' if at == 'db' else at + '.*')}"
            items.append("(" + ", ".join((f"'{item}'", f"'{cap}'", str(pos), pq(step), pq(source), pq(statement), pq(ns), pq(obj), "'skipped'", "0",
                                          "NULL", "NULL", "NULL", pq(need), "NULL")) + ")")
            continue
        state = "refused" if err else "done"
        items.append("(" + ", ".join((f"'{item}'", f"'{cap}'", str(pos), pq(step), pq(source), pq(statement), pq(ns), pq(obj), pq(state), "1",
                                      "NULL" if err else str(len(answer)), str(err[0]) if err else "NULL", pq(err[1]) if err else "NULL",
                                      pq(err[2]) if err else "NULL", "now()")) + ")")
        for i, row in enumerate(answer or [], 1):
            n, o, p = object_of(source, row)
            if obj:
                n, o = ns, obj
            rows.append(f"('{cap}', '{item}', {i}, {pq(n)}, {pq(o)}, {pq(p)}, {pq(json.dumps(row, ensure_ascii=False))}::jsonb)")
    parts = [f"BEGIN; SET ROLE sonar_service; UPDATE sonar.captures SET state = 'reading' WHERE id = '{cap}';"]
    for i in range(0, len(items), 1000):
        parts.append("INSERT INTO sonar.capture_items (id, capture, position, step, source, statement, namespace, object_name, state, tries, "
                     "rows_returned, errno, sqlstate, message, read_at) VALUES\n" + ",\n".join(items[i:i + 1000]) + ";")
    for i in range(0, len(rows), 1000):
        parts.append("INSERT INTO sonar.capture_rows (capture, item, position, namespace, object_name, part, row) VALUES\n" + ",\n".join(rows[i:i + 1000]) + ";")
    parts.append(f"UPDATE sonar.captures SET state = 'captured', ended_at = now() WHERE id = '{cap}'; COMMIT;")
    store.sql("\n".join(parts))
    return cap


def pq(v):
    return "NULL" if v is None else "'" + str(v).replace("'", "''") + "'"


def new_uuid7():
    t = int(time.time() * 1000).to_bytes(6, "big")
    b = bytearray(t + os.urandom(10))
    b[6] = 0x70 | (b[6] & 0x0F)
    b[8] = 0x80 | (b[8] & 0x3F)
    h = b.hex()
    return f"{h[:8]}-{h[8:12]}-{h[12:16]}-{h[16:20]}-{h[20:]}"


def kinds_of(objects):
    k = {}
    for (kind, _, _) in objects:
        k[kind] = k.get(kind, 0) + 1
    return ", ".join(f"{n} {kind}s" for kind, n in k.items()) or "none"


def capture(store, workspace, src, how, dump, label, everything=None, pick=None):
    """One capture, from probe to landing, reported, built from three lists: all the source holds (as an account that
    may read everything sees it: everything), what this account's privileges make available, and what the person
    picked of that. Returns (capture id, each read's fingerprint, rows landed, findings)."""
    t0 = time.monotonic()
    probe_rows, _, _ = src.run("SELECT @@version AS version, @@server_uuid AS server_uuid, CURRENT_USER() AS account")
    probe = probe_rows[0] if probe_rows else {}
    version = probe.get("version", "")
    # list 1, all: what the source holds, every object with its parts, as an account that may read everything sees it
    all_objects = object_list(everything or src)
    # list 2, available: what this account sees, and of each read whether its privileges let it make it
    g = grants(src)
    seen = object_list(src)
    items_all = plan(src, version, everything)
    available, unavailable = [], []
    for it in items_all:
        need = need_of(it, version)
        (available if need is None or held(g, need, it[3]) else unavailable).append((it, need))
    hidden = sorted(set(all_objects) - set(seen))
    say(f"  list 1, all: {len(all_objects)} objects ({kinds_of(all_objects)})")
    say(f"  list 2, available to {probe.get('account')}: {len(seen)} objects seen ({kinds_of(seen)}); {len(available)} reads it may make, "
        f"{len(unavailable)} it may not")
    by_need = {}
    for kind, ns, name in hidden:
        priv, at = ("SELECT", "mysql") if kind in ("procedure", "function") and version.startswith("5.") else SEE[kind]
        by_need.setdefault(f"{priv} on {'*.*' if at == 'global' else (nm(ns) + '.*' if at == 'db' else at + '.*')}", []).append((kind, ns, name))
    for n, objs in sorted(by_need.items()):
        say(f"    not available: {len(objs)} objects the account does not see ({kinds_of(objs)}): information_schema leaves them out; they need {n}")
    needs = {}
    for it, need in unavailable:
        needs.setdefault(f"{need[0]} on {'*.*' if need[1] == 'global' else (nm(it[3]) + '.*' if need[1] == 'db' else need[1] + '.*')}", []).append(it)
    for n, its in sorted(needs.items()):
        say(f"    not available: {len(its)} reads ({', '.join(sorted({i[1] for i in its}))}) need {n}")
    # list 3, selected: of what is available, what the person picked (no pick: all of it)
    items = [it for it, _ in available if it[3] is None and not pick or it[3] is not None and picked(pick, it[3], it[4])]
    skipped = [(it, need) for it, need in unavailable if it[3] is None and not pick or it[3] is not None and picked(pick, it[3], it[4])]
    objects = {k: v for k, v in seen.items() if picked(pick, k[1], k[2])}
    # a definition the account may not read is not expected of the capture: it is reported above, with its need
    for (kind, ns, name), parts in objects.items():
        if parts.get("definition"):
            show = {"view": "SHOW CREATE VIEW", "procedure": "SHOW CREATE PROCEDURE", "function": "SHOW CREATE FUNCTION",
                    "trigger": "SHOW CREATE TRIGGER", "event": "SHOW CREATE EVENT"}[kind]
            need = need_of(("", show, "", ns, name), version)
            if not held(g, need, ns):
                parts["definition"] = 0
    say(f"  list 3, selected{' (' + ', '.join(sorted(nm(p) for p in pick)) + ')' if pick else ' (all of it)'}: {len(objects)} objects ({kinds_of(objects)}); "
        f"{len(items)} reads to make, {len(skipped)} planned skipped for want of a privilege")
    # the selected reads' rows expected, before anything is read: each catalog table's rows per database, counted
    expected = counts(src, items)
    t1 = time.monotonic()
    results = [(it, *r) for it, r in read(src, items)] + [(it, None, 0.0, ("skip", need)) for it, need in skipped]
    t2 = time.monotonic()
    cap = land(store, workspace, how, dump, results, probe)
    t3 = time.monotonic()
    done = [r for r in results if not r[3]]
    refused = [r for r in results if r[3] and r[3][0] != "skip"]
    n_rows = sum(len(r[1]) for r in done)
    by_step = {}
    for (step, *_), answer, took, err in results:
        s = by_step.setdefault(step, [0, 0, 0.0])
        s[0] += 1
        s[1] += len(answer or [])
        s[2] += took
    part = store.value(f"SELECT format('%s rows, %s bytes on disk, %s bytes of JSON', count(*), pg_total_relation_size('sonar.capture_rows_' || replace('{cap}', '-', '')), "
                       f"sum(pg_column_size(row))) FROM sonar.capture_rows WHERE capture = '{cap}'")
    say(f"  {label}, from {how}: MySQL {probe.get('version')}; {len(items)} items planned in {t1 - t0:.1f} s, read on {SESSIONS} sessions in {t2 - t1:.1f} s, "
        f"landed in {t3 - t2:.1f} s")
    say(f"    done {len(done)}, refused {len(refused)}; {n_rows} rows landed; the capture's partition: {part}")
    for step, (n, r, s) in by_step.items():
        say(f"    step {step:<16} {n:>5} statements {r:>7} rows {s:8.1f} s summed over sessions")
    for (step, source, statement, *_), answer, took, err in sorted(results, key=lambda r: -r[2])[:3]:
        say(f"    slowest: {took:.2f} s {source} ({len(answer or [])} rows)")
    for (step, source, statement, *_), _, _, err in refused[:5]:
        say(f"    refused: {source}: ERROR {err[0]} ({err[1]}) {err[2][:100]}")
    findings = (verify_landing(store, cap, results) + verify_source(src, store, cap, expected) + verify_objects(store, cap, objects)
                + missing(src, store, cap))
    for f in findings:
        say(f"    FAIL  {f}")
    # the rows of the schema, for comparing two captures of it: the settings step's rows are each server's own (its
    # identity, its load at that moment) and are left out
    # each read's rows, fingerprinted, so two captures compare read by read; two servers of one schema keep their own
    # times of creation and change and their own salted password hashes: those fields alone are set aside, named
    fp = {}
    own = "ARRAY[" + ", ".join(map(pq, sorted(SERVERS_OWN))) + "]"
    for line in store.sql(f"COPY (SELECT i.statement, md5(string_agg(md5(concat_ws('|', r.namespace, r.object_name, r.part, r.position, (r.row - {own}::text[])::text)), '' "
                          f"ORDER BY r.position)) FROM sonar.capture_rows r JOIN sonar.capture_items i ON i.id = r.item "
                          f"WHERE r.capture = '{cap}' AND i.step <> 'settings' GROUP BY i.statement) TO STDOUT")[1].splitlines():
        statement, h = line.rsplit("\t", 1)
        fp[statement] = h
    return cap, fp, n_rows, findings


def verify_landing(store, cap, results):
    """What landed against what was gathered: each item's rows read back from the store, value for value, in order."""
    out = store.sql(f"COPY (SELECT i.position, r.position, r.row FROM sonar.capture_rows r JOIN sonar.capture_items i ON i.id = r.item "
                    f"WHERE r.capture = '{cap}' ORDER BY i.position, r.position) TO STDOUT")[1]
    landed = {}
    for line in out.splitlines():
        ip, rp, row = line.split("\t", 2)
        landed.setdefault(int(ip), []).append(json.loads(row.replace("\\\\", "\\")))
    items = store.value(f"SELECT count(*) FILTER (WHERE state = 'done') || ' ' || count(*) FILTER (WHERE state = 'refused') FROM sonar.capture_items WHERE capture = '{cap}'")
    bad, rows = [], 0
    for pos, (_, answer, _, err) in enumerate(results, 1):
        got = landed.get(pos, [])
        rows += len(got)
        if (answer or []) != got:
            bad.append(f"item {pos} ({results[pos - 1][0][1]}): gathered {len(answer or [])} rows, landed {len(got)}"
                       + ("" if len(answer or []) != len(got) else ", the same count but values differ"))
    want = f"{sum(1 for r in results if not r[3])} {sum(1 for r in results if r[3] and r[3][0] != 'skip')}"
    if items != want:
        bad.append(f"the items' outcomes: landed {items} (done, refused), gathered {want}")
    say(f"    {'pass' if not bad else 'FAIL'}  landed against gathered: {len(results)} items, {rows} rows read back from the store, value for value")
    return bad


def object_list(src):
    """Every object the source holds, before anything is read, each with what it is to bring: {(kind, database,
    name): {part: count}}. A table or view: its columns, its index parts, its constraints; a routine, trigger or event:
    its definition (one SHOW CREATE row)."""
    sys_in = ", ".join(map(q, SYSTEM))
    out = {}
    for r in src.run(f"SELECT TABLE_SCHEMA s, TABLE_NAME n, IF(TABLE_TYPE = 'VIEW', 'view', 'table') k FROM information_schema.TABLES WHERE TABLE_SCHEMA NOT IN ({sys_in})")[0]:
        out[(r["k"], r["s"], r["n"])] = {"columns": 0, "index parts": 0, "constraints": 0, "definition": 1 if r["k"] == "view" else 0}
    for part, sql in (("columns", "SELECT TABLE_SCHEMA s, TABLE_NAME n, COUNT(*) c FROM information_schema.COLUMNS"),
                      ("index parts", "SELECT TABLE_SCHEMA s, TABLE_NAME n, COUNT(*) c FROM information_schema.STATISTICS"),
                      ("constraints", "SELECT TABLE_SCHEMA s, TABLE_NAME n, COUNT(*) c FROM information_schema.TABLE_CONSTRAINTS")):
        for r in src.run(f"{sql} WHERE TABLE_SCHEMA NOT IN ({sys_in}) GROUP BY TABLE_SCHEMA, TABLE_NAME")[0]:
            for k in ("table", "view"):
                if (k, r["s"], r["n"]) in out:
                    out[(k, r["s"], r["n"])][part] = int(r["c"])
    for kind, (_, _, listing) in SHOW_CREATE.items():
        if kind == "VIEW":
            continue
        for r in src.run(listing)[0]:
            s, n = list(r.values())
            if s not in SYSTEM:
                out[(kind.lower(), s, n)] = {"definition": 1}
    return out


def verify_objects(store, cap, objects):
    """The whole list, object by object, against what landed: each object present, each of its parts there as many
    times as the source counted it before the walk."""
    landed = {}
    out = store.sql(f"COPY (SELECT i.source, r.namespace, r.object_name, count(*) FROM sonar.capture_rows r JOIN sonar.capture_items i ON i.id = r.item "
                    f"WHERE r.capture = '{cap}' AND r.object_name IS NOT NULL GROUP BY i.source, r.namespace, r.object_name) TO STDOUT")[1]
    for line in out.splitlines():
        source, ns, name, n = line.split("\t")
        landed[(source, ns, name)] = int(n)
    part_source = {"columns": "information_schema.COLUMNS", "index parts": "information_schema.STATISTICS",
                   "constraints": "information_schema.TABLE_CONSTRAINTS"}
    show = {"view": "SHOW CREATE VIEW", "procedure": "SHOW CREATE PROCEDURE", "function": "SHOW CREATE FUNCTION",
            "trigger": "SHOW CREATE TRIGGER", "event": "SHOW CREATE EVENT"}
    bad, whole = [], 0
    for (kind, ns, name), parts in sorted(objects.items()):
        short = []
        if kind in ("table", "view") and landed.get(("information_schema.TABLES", ns, name), 0) != 1:
            short.append("its row of TABLES")
        for part, n in parts.items():
            got = landed.get((show.get(kind), ns, name), 0) if part == "definition" else landed.get((part_source[part], ns, name), 0)
            if got != n:
                short.append(f"{part} {got} of {n}")
        if short:
            bad.append(f"a {kind} of the list not captured whole: " + ", ".join(short))
        else:
            whole += 1
    say(f"    {'pass' if not bad else 'FAIL'}  the whole list, object by object: {whole} of {len(objects)} objects captured whole, every part as the source counted it")
    return bad[:20] + ([f"... {len(bad) - 20} more objects not whole"] if len(bad) > 20 else [])


def counts(src, items):
    """{(catalog table, database): rows}, each counted by the server: the list's expected rows. A table the version
    lacks has no count (its item is refused, and kept so)."""
    out = {}
    for source, ns in sorted({(s, n or "") for _, s, _, n, _ in items if s in CATALOG}):
        where = f" WHERE {ident(CATALOG[source][1])} = {q(ns)}" if CATALOG[source][1] else ""
        rows, _, err = src.run(f"SELECT COUNT(*) AS n FROM {source}{where}")
        if not err:
            out[(source, ns)] = int(rows[0]["n"])
    return out


def verify_source(src, store, cap, expected):
    """What landed against the source: each catalog table's rows per database, landed, against the list's expected
    count taken before the walk and against the server's count asked again after it."""
    landed = {}
    for line in store.value(f"SELECT string_agg(i.source || '|' || coalesce(i.namespace, '') || '|' || count_rows, E'\\n') FROM "
                            f"(SELECT i.source, i.namespace, sum(i.rows_returned) AS count_rows FROM sonar.capture_items i WHERE i.capture = '{cap}' "
                            f"AND i.state = 'done' AND i.source NOT LIKE 'SHOW %' AND i.step <> 'settings' GROUP BY i.source, i.namespace) i").splitlines():
        s, n, c = line.split("|")
        landed[(s, n)] = int(c)
    after = counts(src, [(None, s, None, n, None) for s, n in expected])
    bad = []
    for key in sorted(set(expected) | set(landed)):
        e, l, a = expected.get(key), landed.get(key), after.get(key)
        if not (e == l == a):
            bad.append(f"{key[0]} of a database: expected {e}, landed {l}, the source now {a}")
    say(f"    {'pass' if not bad else 'FAIL'}  landed against the list and the source: {len(expected)} catalog tables by database, "
        f"{sum(landed.values())} rows landed of {sum(expected.values())} expected, the server's count the same after the walk")
    return bad


def missing(src, store, cap):
    """What the source holds that the capture did not take: each information_schema table the server has and Sonar
    does not read (listed for the owner to decide, not a failure), and each view, routine, trigger and event without
    its definition landed (a failure)."""
    import tomllib
    classed = {e["t"].lower() for e in tomllib.load(open(CATALOG_MAP, "rb"))["tables"]}
    have = [f"{r['TABLE_SCHEMA']}.{r['TABLE_NAME']}" for r in src.run(
        "SELECT TABLE_SCHEMA, TABLE_NAME FROM information_schema.TABLES WHERE TABLE_SCHEMA IN ('information_schema', 'mysql', 'performance_schema') "
        "ORDER BY TABLE_SCHEMA, TABLE_NAME")[0]]
    unclassed = [t for t in have if t.lower() not in classed and f"{t.split('.')[0].lower()}.*" not in classed]
    say(f"    read  {len(CATALOG)} catalog tables engine_mysql's map classes design and this version has; "
        f"{len(plan.absent)} classed design are not on this version ({', '.join(plan.absent) or 'none'})")
    if unclassed:
        say(f"    note  {len(unclassed)} catalog tables of this server engine_mysql's map does not class (for the harvester): {', '.join(unclassed[:30])}")
    # each definition is checked, object by object, against what the account may read, by verify_objects
    return []


# phase 2, populate: each step a set-based statement from the capture's JSONB rows into the store's shared model, as
# engine_mysql's populate functions will be (sonar.steps.function); written as cortex_service in one import turn. The
# rows of a catalog table of the capture, as a relation: rows(source) below
ROWS = ("(SELECT r.namespace AS ns, r.object_name AS obj, r.row FROM sonar.capture_rows r JOIN sonar.capture_items i ON i.id = r.item "
        "WHERE r.capture = '{cap}' AND i.source = '{source}')")
RULE = ("CASE {x} WHEN 'NO ACTION' THEN 'no_action' WHEN 'RESTRICT' THEN 'restrict' WHEN 'CASCADE' THEN 'cascade' "
        "WHEN 'SET NULL' THEN 'set_null' WHEN 'SET DEFAULT' THEN 'set_default' END")


def populate_steps(cap, d):
    """[(step, the model table it writes, its statement)], in the order each needs the one before."""
    rows = lambda source: ROWS.format(cap=cap, source=source)  # noqa: E731
    tables, columns, stats = rows("information_schema.TABLES"), rows("information_schema.COLUMNS"), rows("information_schema.STATISTICS")
    tc, kcu, rc = rows("information_schema.TABLE_CONSTRAINTS"), rows("information_schema.KEY_COLUMN_USAGE"), rows("information_schema.REFERENTIAL_CONSTRAINTS")
    obj = (f"JOIN cortex.namespaces n ON n.design = '{d}' AND n.name = x.ns JOIN cortex.objects o ON o.design = '{d}' AND o.namespace = n.id AND o.name = {{name}}")
    # a key kept: a primary or unique key, or a foreign key to a table the capture holds (one outside it is not in the model)
    kept = (f"SELECT t.ns, t.row->>'TABLE_NAME' AS tab, t.row->>'CONSTRAINT_NAME' AS name, t.row->>'CONSTRAINT_TYPE' AS type, "
            f"f.row->>'UNIQUE_CONSTRAINT_SCHEMA' AS to_ns, f.row->>'REFERENCED_TABLE_NAME' AS to_tab, f.row->>'UPDATE_RULE' AS upd, f.row->>'DELETE_RULE' AS del "
            f"FROM {tc} t LEFT JOIN {rc} f ON f.ns = t.ns AND f.row->>'CONSTRAINT_NAME' = t.row->>'CONSTRAINT_NAME' AND f.row->>'TABLE_NAME' = t.row->>'TABLE_NAME' "
            f"WHERE t.row->>'CONSTRAINT_TYPE' IN ('PRIMARY KEY', 'UNIQUE', 'FOREIGN KEY') AND (t.row->>'CONSTRAINT_TYPE' <> 'FOREIGN KEY' OR EXISTS "
            f"(SELECT 1 FROM {tables} z WHERE z.ns = f.row->>'UNIQUE_CONSTRAINT_SCHEMA' AND z.row->>'TABLE_NAME' = f.row->>'REFERENCED_TABLE_NAME'))")
    return [
        ("databases", "cortex.namespaces",
         f"INSERT INTO cortex.namespaces (design, name, position) SELECT '{d}', ns, row_number() OVER (ORDER BY ns COLLATE \"C\") "
         f"FROM (SELECT DISTINCT ns FROM {tables} t) s;"),
        ("objects", "cortex.objects",
         f"INSERT INTO cortex.objects (design, engine, namespace, kind, name, position) SELECT '{d}', 'mysql', n.id, k.kind, k.name, "
         f"row_number() OVER (PARTITION BY n.id ORDER BY k.kind, k.name COLLATE \"C\") FROM (SELECT t.ns, t.row->>'TABLE_NAME' AS name, "
         f"CASE WHEN t.row->>'TABLE_TYPE' = 'VIEW' THEN 'view' ELSE 'table' END AS kind FROM {tables} t) k "
         f"JOIN cortex.namespaces n ON n.design = '{d}' AND n.name = k.ns;"),
        ("columns", "cortex.columns",
         f"INSERT INTO cortex.columns (design, object, position, name, type, nullable, default_value, generated_expression, generated_stored, \"collation\", comment) "
         f"SELECT '{d}', o.id, (x.row->>'ORDINAL_POSITION')::int, x.row->>'COLUMN_NAME', x.row->>'COLUMN_TYPE', x.row->>'IS_NULLABLE' = 'YES', "
         f"x.row->>'COLUMN_DEFAULT', NULLIF(x.row->>'GENERATION_EXPRESSION', ''), "
         f"CASE WHEN NULLIF(x.row->>'GENERATION_EXPRESSION', '') IS NOT NULL THEN x.row->>'EXTRA' LIKE '%STORED GENERATED%' END, "
         f"x.row->>'COLLATION_NAME', NULLIF(x.row->>'COLUMN_COMMENT', '') FROM {columns} x " + obj.format(name="x.row->>'TABLE_NAME'") + ";"),
        ("keys", "cortex.constraints",
         f"INSERT INTO cortex.constraints (design, object, position, name, kind, to_object, on_delete, on_update) "
         f"SELECT '{d}', o.id, row_number() OVER (PARTITION BY o.id ORDER BY x.name COLLATE \"C\"), x.name, "
         f"CASE x.type WHEN 'PRIMARY KEY' THEN 'primary' WHEN 'UNIQUE' THEN 'unique' ELSE 'foreign' END, t.id, "
         f"{RULE.format(x='x.del')}, {RULE.format(x='x.upd')} FROM ({kept}) x " + obj.format(name="x.tab") +
         f" LEFT JOIN cortex.namespaces tn ON tn.design = '{d}' AND tn.name = x.to_ns LEFT JOIN cortex.objects t ON t.design = '{d}' AND t.namespace = tn.id AND t.name = x.to_tab;"),
        ("key_columns", "cortex.constraint_columns",
         f"INSERT INTO cortex.constraint_columns (design, \"constraint\", position, \"column\", to_column) "
         f"SELECT '{d}', k.id, (x.row->>'ORDINAL_POSITION')::int, c.id, tc_.id FROM {kcu} x " + obj.format(name="x.row->>'TABLE_NAME'") +
         f" JOIN cortex.constraints k ON k.object = o.id AND k.name = x.row->>'CONSTRAINT_NAME' JOIN cortex.columns c ON c.object = o.id AND c.name = x.row->>'COLUMN_NAME' "
         f"LEFT JOIN cortex.columns tc_ ON tc_.object = k.to_object AND tc_.name = x.row->>'REFERENCED_COLUMN_NAME';"),
        ("indexes", "cortex.indexes",
         f"INSERT INTO cortex.indexes (design, object, position, name, \"unique\", method) "
         f"SELECT '{d}', o.id, row_number() OVER (PARTITION BY o.id ORDER BY x.name COLLATE \"C\"), x.name, x.uniq, x.method FROM "
         f"(SELECT DISTINCT ns, row->>'TABLE_NAME' AS tab, row->>'INDEX_NAME' AS name, row->>'NON_UNIQUE' = '0' AS uniq, row->>'INDEX_TYPE' AS method FROM {stats} s) x "
         + obj.format(name="x.tab") + ";"),
        ("index_parts", "cortex.index_parts",
         f"INSERT INTO cortex.index_parts (design, \"index\", position, \"column\", expression, descending) "
         f"SELECT '{d}', i.id, (x.row->>'SEQ_IN_INDEX')::int, c.id, CASE WHEN x.row->>'COLUMN_NAME' IS NULL THEN '(expression)' END, "
         f"coalesce(x.row->>'COLLATION', '') = 'D' FROM {stats} x " + obj.format(name="x.row->>'TABLE_NAME'") +
         f" JOIN cortex.indexes i ON i.object = o.id AND i.name = x.row->>'INDEX_NAME' LEFT JOIN cortex.columns c ON c.object = o.id AND c.name = x.row->>'COLUMN_NAME';"),
    ]


def definition_steps(cap, d):
    """The objects that are definitions (routines, triggers each under its table, events) into the shared model, as
    cortex_service: [(step, table, statement)], after populate_steps' objects."""
    rows = lambda source: ROWS.format(cap=cap, source=source)  # noqa: E731
    pos = f"(SELECT coalesce(max(z.position), 0) FROM cortex.objects z WHERE z.design = '{d}' AND z.namespace = n.id)"
    return [
        ("routines", "cortex.objects",
         f"INSERT INTO cortex.objects (design, engine, namespace, kind, name, position) SELECT '{d}', 'mysql', n.id, lower(x.row->>'ROUTINE_TYPE'), "
         f"x.row->>'ROUTINE_NAME', {pos} + row_number() OVER (PARTITION BY n.id ORDER BY x.row->>'ROUTINE_TYPE', x.row->>'ROUTINE_NAME' COLLATE \"C\") "
         f"FROM {rows('information_schema.ROUTINES')} x JOIN cortex.namespaces n ON n.design = '{d}' AND n.name = x.ns;"),
        ("triggers", "cortex.objects",
         f"INSERT INTO cortex.objects (design, engine, namespace, kind, name, parent, position) SELECT '{d}', 'mysql', n.id, 'trigger', x.row->>'TRIGGER_NAME', t.id, "
         f"{pos} + row_number() OVER (PARTITION BY n.id ORDER BY x.row->>'TRIGGER_NAME' COLLATE \"C\") FROM {rows('information_schema.TRIGGERS')} x "
         f"JOIN cortex.namespaces n ON n.design = '{d}' AND n.name = x.ns "
         f"JOIN cortex.objects t ON t.design = '{d}' AND t.namespace = n.id AND t.kind = 'table' AND t.name = x.row->>'EVENT_OBJECT_TABLE';"),
        ("events", "cortex.objects",
         f"INSERT INTO cortex.objects (design, engine, namespace, kind, name, position) SELECT '{d}', 'mysql', n.id, 'event', x.row->>'EVENT_NAME', "
         f"{pos} + row_number() OVER (PARTITION BY n.id ORDER BY x.row->>'EVENT_NAME' COLLATE \"C\") FROM {rows('information_schema.EVENTS')} x "
         f"JOIN cortex.namespaces n ON n.design = '{d}' AND n.name = x.ns;"),
    ]


# a routine's parameter list and a function's RETURNS as its SHOW CREATE writes them: information_schema keeps no raw
# form of the list, and its DTD_IDENTIFIER drops what SHOW CREATE writes after the type (found: RETURNS varchar(50)
# CHARSET latin1, the charset not in DTD_IDENTIFIER). found: a lazy .*? makes PostgreSQL's whole expression lazy, and
# the list was cut at the first ), inside a CHARACTER SET ... COLLATE type. The expression below is greedy and
# unambiguous: quoted strings, backticks and one level of parentheses (as deep as a MySQL type goes); verify holds it
# to a parser balancing parentheses
_ROUTINE_HEAD = (r"^CREATE (?:DEFINER=(?:`(?:[^`]|``)*`|[^ @]+)@(?:`(?:[^`]|``)*`|[^ ]+) )?(?:PROCEDURE|FUNCTION) `(?:[^`]|``)+`\(")
_PARAM_ATOM = (r"""(?:[^()'`"]|'(?:[^'\\]|''|\\.)*'|`(?:[^`]|``)*`|"(?:[^"\\]|""|\\.)*"|\((?:[^()'`"]|'(?:[^'\\]|''|\\.)*')*\))""")
PARAMS = "substring(sc.row->>{col} from $re$" + _ROUTINE_HEAD + "(" + _PARAM_ATOM + r"*)\)$re$)"
RETURNS = "substring(sc.row->>{col} from $re$" + _ROUTINE_HEAD + _PARAM_ATOM + r"*\)\s+RETURNS\s+([^\n]*[^\s])$re$)"


def engine_steps(cap, d):
    """What only MySQL keeps of each definition, into engine_mysql as engine_mysql_service under the app's turn:
    [(step, table, statement)]."""
    rows = lambda source: ROWS.format(cap=cap, source=source)  # noqa: E731
    obj = lambda kind, name: (f"JOIN cortex.namespaces n ON n.design = '{d}' AND n.name = x.ns JOIN cortex.objects o ON o.design = '{d}' "  # noqa: E731
                              f"AND o.namespace = n.id AND o.kind = {kind} AND o.name = {name}")
    status = ("CASE x.row->>'STATUS' WHEN 'ENABLED' THEN 'ENABLE' WHEN 'DISABLED' THEN 'DISABLE' WHEN 'SLAVESIDE_DISABLED' THEN 'DISABLE ON SLAVE' "
              "WHEN 'REPLICA_SIDE_DISABLED' THEN 'DISABLE ON REPLICA' END")
    return [
        ("view_details", "engine_mysql.views",
         f"INSERT INTO engine_mysql.views (id, design, definition, algorithm, definer, security, check_option, character_set_client, collation_connection) "
         f"SELECT o.id, '{d}', x.row->>'VIEW_DEFINITION', coalesce(substring(sc.row->>'Create View' from 'ALGORITHM=(\\w+)'), 'UNDEFINED'), x.row->>'DEFINER', "
         f"x.row->>'SECURITY_TYPE', NULLIF(x.row->>'CHECK_OPTION', 'NONE'), x.row->>'CHARACTER_SET_CLIENT', x.row->>'COLLATION_CONNECTION' "
         f"FROM {rows('information_schema.VIEWS')} x " + obj("'view'", "x.row->>'TABLE_NAME'") +
         f" LEFT JOIN {rows('SHOW CREATE VIEW')} sc ON sc.ns = x.ns AND sc.obj = x.row->>'TABLE_NAME';"),
        ("routine_details", "engine_mysql.routines",
         f"INSERT INTO engine_mysql.routines (id, design, parameter_list, returns, deterministic, data_access, security, definer, language, body, sql_mode, "
         f"character_set_client, collation_connection, database_collation) "
         f"SELECT o.id, '{d}', coalesce(CASE x.row->>'ROUTINE_TYPE' WHEN 'PROCEDURE' THEN {PARAMS.format(col=chr(39) + 'Create Procedure' + chr(39))} "
         f"ELSE {PARAMS.format(col=chr(39) + 'Create Function' + chr(39))} END, ''), "
         f"CASE WHEN x.row->>'ROUTINE_TYPE' = 'FUNCTION' THEN {RETURNS.format(col=chr(39) + 'Create Function' + chr(39))} END, "
         f"x.row->>'IS_DETERMINISTIC' = 'YES', x.row->>'SQL_DATA_ACCESS', "
         f"x.row->>'SECURITY_TYPE', x.row->>'DEFINER', coalesce(x.row->>'EXTERNAL_LANGUAGE', 'SQL'), x.row->>'ROUTINE_DEFINITION', x.row->>'SQL_MODE', "
         f"x.row->>'CHARACTER_SET_CLIENT', x.row->>'COLLATION_CONNECTION', x.row->>'DATABASE_COLLATION' "
         f"FROM {rows('information_schema.ROUTINES')} x " + obj("lower(x.row->>'ROUTINE_TYPE')", "x.row->>'ROUTINE_NAME'") +
         f" LEFT JOIN (SELECT ns, obj, row FROM {rows('SHOW CREATE PROCEDURE')} p UNION ALL SELECT ns, obj, row FROM {rows('SHOW CREATE FUNCTION')} f) sc "
         f"ON sc.ns = x.ns AND sc.obj = x.row->>'ROUTINE_NAME';"),
        ("routine_parameters", "engine_mysql.routine_parameters",
         f"INSERT INTO engine_mysql.routine_parameters (design, routine, position, mode, name, type) "
         f"SELECT '{d}', o.id, (x.row->>'ORDINAL_POSITION')::int, x.row->>'PARAMETER_MODE', x.row->>'PARAMETER_NAME', x.row->>'DTD_IDENTIFIER' "
         f"FROM {rows('information_schema.PARAMETERS')} x " + obj("lower(x.row->>'ROUTINE_TYPE')", "x.row->>'SPECIFIC_NAME'") +
         f" WHERE (x.row->>'ORDINAL_POSITION')::int > 0;"),
        ("trigger_details", "engine_mysql.triggers",
         f"INSERT INTO engine_mysql.triggers (id, design, timing, event, action_order, body, definer, sql_mode, character_set_client, collation_connection, database_collation) "
         f"SELECT o.id, '{d}', x.row->>'ACTION_TIMING', x.row->>'EVENT_MANIPULATION', (x.row->>'ACTION_ORDER')::int, x.row->>'ACTION_STATEMENT', x.row->>'DEFINER', "
         f"x.row->>'SQL_MODE', x.row->>'CHARACTER_SET_CLIENT', x.row->>'COLLATION_CONNECTION', x.row->>'DATABASE_COLLATION' "
         f"FROM {rows('information_schema.TRIGGERS')} x " + obj("'trigger'", "x.row->>'TRIGGER_NAME'") + ";"),
        ("event_details", "engine_mysql.events",
         f"INSERT INTO engine_mysql.events (id, design, execute_at, interval_value, interval_field, starts, ends, on_completion, status, body, definer, time_zone, "
         f"sql_mode, character_set_client, collation_connection, database_collation) "
         f"SELECT o.id, '{d}', x.row->>'EXECUTE_AT', x.row->>'INTERVAL_VALUE', x.row->>'INTERVAL_FIELD', x.row->>'STARTS', x.row->>'ENDS', x.row->>'ON_COMPLETION', "
         f"{status}, x.row->>'EVENT_DEFINITION', x.row->>'DEFINER', x.row->>'TIME_ZONE', x.row->>'SQL_MODE', x.row->>'CHARACTER_SET_CLIENT', "
         f"x.row->>'COLLATION_CONNECTION', x.row->>'DATABASE_COLLATION' FROM {rows('information_schema.EVENTS')} x " + obj("'event'", "x.row->>'EVENT_NAME'") + ";"),
    ]


def expected_counts(store, cap):
    """What populate is to write, step by step, counted from the capture's rows alone, before anything is written."""
    rows = lambda source: ROWS.format(cap=cap, source=source)  # noqa: E731
    steps = populate_steps(cap, "00000000-0000-7000-8000-000000000000")
    kept = steps[3][2].split(" FROM (", 1)[1].rsplit(") x ", 1)[0]
    q_ = {"databases": f"SELECT count(DISTINCT ns) FROM {rows('information_schema.TABLES')} t",
          "objects": f"SELECT count(*) FROM {rows('information_schema.TABLES')} t",
          "columns": f"SELECT count(*) FROM {rows('information_schema.COLUMNS')} c",
          "keys": f"SELECT count(*) FROM ({kept}) k",
          "key_columns": f"SELECT count(*) FROM {rows('information_schema.KEY_COLUMN_USAGE')} u JOIN ({kept}) k ON k.ns = u.ns AND k.tab = u.row->>'TABLE_NAME' AND k.name = u.row->>'CONSTRAINT_NAME'",
          "indexes": f"SELECT count(*) FROM (SELECT DISTINCT ns, row->>'TABLE_NAME', row->>'INDEX_NAME' FROM {rows('information_schema.STATISTICS')} s) i",
          "index_parts": f"SELECT count(*) FROM {rows('information_schema.STATISTICS')} s",
          # the definitions: each object once in the model, and once again with what only MySQL keeps of it
          "routines": f"SELECT count(*) FROM {rows('information_schema.ROUTINES')} r",
          "triggers": f"SELECT count(*) FROM {rows('information_schema.TRIGGERS')} t",
          "events": f"SELECT count(*) FROM {rows('information_schema.EVENTS')} e",
          "view_details": f"SELECT count(*) FROM {rows('information_schema.VIEWS')} v",
          "routine_details": f"SELECT count(*) FROM {rows('information_schema.ROUTINES')} r",
          "routine_parameters": f"SELECT count(*) FROM {rows('information_schema.PARAMETERS')} p WHERE (p.row->>'ORDINAL_POSITION')::int > 0",
          "trigger_details": f"SELECT count(*) FROM {rows('information_schema.TRIGGERS')} t",
          "event_details": f"SELECT count(*) FROM {rows('information_schema.EVENTS')} e"}
    return {step: int(store.value(sql, user="cortex_service")) for step, sql in q_.items()}


# what each step wrote, counted in the store; a step writing cortex.objects counts its own kinds
WRITTEN_KINDS = {"objects": "('table', 'view')", "routines": "('procedure', 'function')", "triggers": "('trigger')", "events": "('event')"}


def populate(store, workspace, cap, oracle_server, label):
    """Phase 2: the capture populated into a new design, every step's written count against its expected, then the
    design read back and compared field by field with what tools/sf/shared_model_catalog.py's proven reader reads of
    the same server. Returns findings."""
    from sf.cortex_test_fixture import in_turn, new_design, turn_id
    from sf.shared_model_catalog import cortex_model, differences, drop_outside_keys, mysql_model
    version = store.value(f"SELECT source_version FROM sonar.captures WHERE id = '{cap}'")
    t0 = time.monotonic()
    d, b = new_design(store, f"probe_{cap[-12:]}", "mysql", ".".join(version.split(".")[:2]), "mysql")
    if "--analyze" in ARGS:
        # the experiment: a capture's partition is new, its statistics never gathered, so the planner joins blind.
        # First as sonar_service, the account Sonar populates through, to learn whether it may; then as the owner
        hexid = cap.replace("-", "")
        rc, _, err = store.sql(f"SET ROLE sonar_service; ANALYZE sonar.capture_rows_{hexid}; ANALYZE sonar.capture_items;", check=False)
        say(f"    ANALYZE of the capture's partition as sonar_service: {'done' if rc == 0 and 'skipping' not in err else 'not allowed: ' + err.strip()[:160]}")
        t_a = time.monotonic()
        store.sql(f"ANALYZE sonar.capture_rows_{hexid}; ANALYZE sonar.capture_items;")
        say(f"    ANALYZE of the capture's partition as its owner: {time.monotonic() - t_a:.2f} s")
    expected = expected_counts(store, cap)
    t1 = time.monotonic()
    pop = store.sql(f"BEGIN; SET ROLE sonar_service; INSERT INTO sonar.populations (workspace, capture, kind, design, expected) VALUES "
                    f"('{workspace}', '{cap}', 'schema', '{d}', '{json.dumps(expected)}') RETURNING id; COMMIT;")[1].split()[0]
    from sf.cortex_test_fixture import plugin_turn
    model, engine = populate_steps(cap, d) + definition_steps(cap, d), engine_steps(cap, d)
    steps = model + engine
    items = ",\n".join(f"('{cap}', '{pop}', {i}, '{step}', {pq(sql)}, '{json.dumps({step: expected[step]})}')" for i, (step, _, sql) in enumerate(steps, 1))
    store.sql(f"BEGIN; SET ROLE sonar_service; INSERT INTO sonar.population_items (capture, population, position, step, statement, expected) VALUES\n{items};\n"
              f"UPDATE sonar.populations SET state = 'populating' WHERE id = '{pop}'; COMMIT;")
    clocked = lambda part: "\n".join(f"\\echo @@ {step}\nSELECT 'step {step} ' || extract(epoch FROM clock_timestamp());\n{sql}" for step, _, sql in part)  # noqa: E731
    # the shared model's steps in one import turn as cortex_service; then what only MySQL keeps, as engine_mysql_service
    # adding its operation to the app's turn (the plugin contract); each step's statement as kept in its item
    out = store.sql(in_turn(d, b, clocked(model) + "\nSELECT 'step end ' || extract(epoch FROM clock_timestamp());", kind="import", op_kind="import"))[1]
    turn = turn_id(out)
    # found: the engine's populate needs Sonar's captured rows and the cortex's model at once, and as the store stands
    # neither of its accounts has both (engine_mysql_owner reads its engine's captures, not the model; the service
    # reads the model, not the captures). The fix proposed for the store (crate 1): engine_mysql_service SELECT on its
    # engine's captures, fenced by engine as they already are. The probe grants it in its own container store alone
    if store.value("SELECT has_table_privilege('engine_mysql_service', 'sonar.capture_rows', 'SELECT')") == "f":
        # sonar.captures too: the own_engine policy of the captured rows looks their capture's engine up there, and a
        # policy's subquery runs with the reader's own privileges
        store.sql("GRANT SELECT ON sonar.captures, sonar.capture_rows, sonar.capture_items TO engine_mysql_service;")
        say("    note  granted, in the probe's container store alone: engine_mysql_service SELECT on sonar.captures, capture_rows and capture_items "
            "(the store's fix proposed for crate 1)")
    rc_e, out_e, err_e = plugin_turn(store, d, b, clocked(engine) + "\nSELECT 'step end2 ' || extract(epoch FROM clock_timestamp());", "engine_mysql_service", check=False)
    if rc_e:
        say(f"    FAIL  the engine's details refused by the store: {err_e.strip()[:400]}")
    t2 = time.monotonic()
    marks = re.findall(r"^step (\w+) (.+)$", out + "\n" + out_e, re.M)
    written = {step: int(store.value(f"SELECT count(*) FROM {table} WHERE design = '{d}'"
                                     + (f" AND kind IN {WRITTEN_KINDS[step]}" if step in WRITTEN_KINDS else ""))) for step, table, _ in steps}
    # each item done only when written equals expected (the store refuses it otherwise), failed with its difference
    upd = []
    for step, _, _ in steps:
        w, e = written[step], expected[step]
        if w == e:
            upd.append(f"UPDATE sonar.population_items SET written = '{json.dumps({step: w})}', state = 'done', tries = 1, done_at = now() WHERE population = '{pop}' AND step = '{step}';")
        else:
            upd.append(f"UPDATE sonar.population_items SET written = '{json.dumps({step: w})}', difference = '{json.dumps({step: w - e})}', state = 'failed', tries = 1, done_at = now() "
                       f"WHERE population = '{pop}' AND step = '{step}';")
    ok = written == expected
    # the store's order: populating, then verifying (every object against the source), then populated: written alone
    # is not populated; phase 3 makes it so, or failed
    upd.append(f"UPDATE sonar.populations SET turn = '{turn}', " + ("state = 'verifying'" if ok else
               "state = 'failed', why = 'a step wrote other than expected', ended_at = now()") + f" WHERE id = '{pop}';")
    store.sql("BEGIN; SET ROLE sonar_service;\n" + "\n".join(upd) + "\nCOMMIT;")
    # the history the import turn wrote: every row it inserted is a row change of its operation (cortex.log_row)
    logged = store.value(f"SELECT count(*) || ' rows, ' || pg_size_pretty(coalesce(sum(pg_column_size(r.after)), 0)) || ' of after-images' "
                         f"FROM cortex.row_changes r JOIN cortex.operations o ON o.id = r.operation WHERE o.turn = '{turn}'")
    say(f"  populate {label}: a design of {sum(written.values())} rows in one import turn, {t2 - t1:.1f} s; its history: {logged}")
    # each step's time, from the clock the turn read before each step and at its end
    clock = [(s, float(ts)) for s, ts in marks]
    took = {clock[i][0]: clock[i + 1][1] - clock[i][1] for i in range(len(clock) - 1) if not clock[i][0].startswith("end")}
    for step, table, _ in steps:
        say(f"    {'pass' if written[step] == expected[step] else 'FAIL'}  {step:<18} expected {expected[step]:>7}, written {written[step]:>7} "
            f"({table}, {took.get(step, 0):.2f} s)")
    state = store.value(f"SELECT state FROM sonar.populations WHERE id = '{pop}'")
    say(f"    {'pass' if state == 'verifying' else 'FAIL'}  the populate written, now {state}: every item's written equal to its expected, the store holding it so")
    # field by field, against the proven reader of the same server
    oracle = drop_outside_keys(mysql_model(oracle_server))
    # the proven reader reads tables and views: the design's are compared with it; definitions are verify's
    diff = differences(oracle, {k: v for k, v in cortex_model(store, d).items() if k[1] in ("table", "view")}, limit=10)
    say(f"    {'pass' if not diff else 'FAIL'}  the design against the proven reader of the same server, field by field "
        f"({len(oracle)} objects; columns, keys and indexes each compared whole)")
    for line in diff:
        say(f"      differs: {line if not MASK['on'] else line.split(':', 1)[1] if ':' in line else 'an object'}")
    bad = [f"populate {step}: expected {expected[step]}, written {written[step]}" for step in expected if written[step] != expected[step]]
    bad += [] if state == "verifying" else [f"the populate is {state}"]
    bad += [f"the design differs from the proven reader in {len(diff)}+ places"] if diff else []
    return bad, d, pop


def source_shape(src, ns, name, objects):
    """One object as the source holds it now, asked again on its own (three statements), in the model's shape: its
    columns, its keys (a foreign key to a table outside the source's list left out, as populate leaves it), its
    indexes; each list in name order, byte for byte. Returns (shape, the statements sent)."""
    w = f"TABLE_SCHEMA = {q(ns)} AND TABLE_NAME = {q(name)}"
    sql_c = (f"SELECT ORDINAL_POSITION, COLUMN_NAME, COLUMN_TYPE, IS_NULLABLE, COLUMN_DEFAULT, GENERATION_EXPRESSION, EXTRA, COLLATION_NAME, COLUMN_COMMENT "
             f"FROM information_schema.COLUMNS WHERE {w} ORDER BY ORDINAL_POSITION")
    sql_k = (f"SELECT tc.CONSTRAINT_NAME, tc.CONSTRAINT_TYPE, k.COLUMN_NAME, k.ORDINAL_POSITION, k.REFERENCED_TABLE_SCHEMA, k.REFERENCED_TABLE_NAME, "
             f"k.REFERENCED_COLUMN_NAME, rc.UPDATE_RULE, rc.DELETE_RULE FROM information_schema.TABLE_CONSTRAINTS tc "
             f"JOIN information_schema.KEY_COLUMN_USAGE k ON k.CONSTRAINT_SCHEMA = tc.CONSTRAINT_SCHEMA AND k.CONSTRAINT_NAME = tc.CONSTRAINT_NAME AND k.TABLE_NAME = tc.TABLE_NAME "
             f"LEFT JOIN information_schema.REFERENTIAL_CONSTRAINTS rc ON rc.CONSTRAINT_SCHEMA = tc.CONSTRAINT_SCHEMA AND rc.CONSTRAINT_NAME = tc.CONSTRAINT_NAME AND rc.TABLE_NAME = tc.TABLE_NAME "
             f"WHERE tc.TABLE_SCHEMA = {q(ns)} AND tc.TABLE_NAME = {q(name)} AND tc.CONSTRAINT_TYPE IN ('PRIMARY KEY', 'UNIQUE', 'FOREIGN KEY') ORDER BY tc.CONSTRAINT_NAME, k.ORDINAL_POSITION")
    sql_i = (f"SELECT INDEX_NAME, NON_UNIQUE, INDEX_TYPE, SEQ_IN_INDEX, COLUMN_NAME, COLLATION FROM information_schema.STATISTICS WHERE {w} "
             f"ORDER BY INDEX_NAME, SEQ_IN_INDEX")
    cols, keys, idx = (src.run(s)[0] or [] for s in (sql_c, sql_k, sql_i))
    rule = {"NO ACTION": "no_action", "RESTRICT": "restrict", "CASCADE": "cascade", "SET NULL": "set_null", "SET DEFAULT": "set_default"}
    columns = []
    for r in cols:
        gen = r["GENERATION_EXPRESSION"] or None
        columns.append([int(r["ORDINAL_POSITION"]), r["COLUMN_NAME"], r["COLUMN_TYPE"], r["IS_NULLABLE"] == "YES", r["COLUMN_DEFAULT"], gen,
                        ("STORED GENERATED" in (r["EXTRA"] or "")) if gen else None, r["COLLATION_NAME"], r["COLUMN_COMMENT"] or None])
    k_by = {}
    for r in keys:
        k = k_by.setdefault(r["CONSTRAINT_NAME"], {"type": r["CONSTRAINT_TYPE"], "cols": [], "to": None, "to_cols": [], "del": rule.get(r["DELETE_RULE"]),
                                                   "upd": rule.get(r["UPDATE_RULE"])})
        k["cols"].append(r["COLUMN_NAME"])
        if r["REFERENCED_TABLE_NAME"]:
            k["to"] = [r["REFERENCED_TABLE_SCHEMA"], r["REFERENCED_TABLE_NAME"]]
            k["to_cols"].append(r["REFERENCED_COLUMN_NAME"])
    kind = {"PRIMARY KEY": "primary", "UNIQUE": "unique", "FOREIGN KEY": "foreign"}
    shaped_keys = [[n, kind[k["type"]], k["cols"], k["to"], k["to_cols"] or None, k["del"], k["upd"]] for n, k in k_by.items()
                   if k["type"] != "FOREIGN KEY" or tuple(k["to"] or ()) in objects]
    i_by = {}
    for r in idx:
        i = i_by.setdefault(r["INDEX_NAME"], {"unique": r["NON_UNIQUE"] == "0", "method": r["INDEX_TYPE"], "parts": []})
        i["parts"].append([r["COLUMN_NAME"], (r["COLLATION"] or "") == "D"])
    shaped_idx = [[n, i["unique"], i["method"], i["parts"]] for n, i in i_by.items()]
    byte = lambda x: x[0].encode()  # noqa: E731  the store's order: name, byte for byte (COLLATE "C")
    return {"columns": columns, "keys": sorted(shaped_keys, key=byte), "indexes": sorted(shaped_idx, key=byte)}, f"{sql_c};\n{sql_k};\n{sql_i}"


def store_shapes(store, d):
    """Every object of the design, as the store holds it, in the same shape as source_shape: {(ns, name): shape}."""
    rows = json.loads(store.value(f"""SELECT json_build_object(
      'objects', (SELECT json_agg(json_build_array(n.name, o.name, o.kind)) FROM cortex.objects o JOIN cortex.namespaces n ON n.id = o.namespace WHERE o.design = '{d}'),
      'columns', (SELECT json_agg(json_build_array(n.name, o.name, json_build_array(c.position, c.name, c.type, c.nullable, c.default_value, c.generated_expression,
                      c.generated_stored, c."collation", c.comment)) ORDER BY n.name, o.name, c.position)
                  FROM cortex.columns c JOIN cortex.objects o ON o.id = c.object JOIN cortex.namespaces n ON n.id = o.namespace WHERE c.design = '{d}'),
      'keys', (SELECT json_agg(json_build_array(n.name, o.name, json_build_array(k.name, k.kind,
                      (SELECT json_agg(c.name ORDER BY cc.position) FROM cortex.constraint_columns cc JOIN cortex.columns c ON c.id = cc."column" WHERE cc."constraint" = k.id),
                      CASE WHEN k.to_object IS NOT NULL THEN json_build_array(tn.name, t.name) END,
                      (SELECT json_agg(c.name ORDER BY cc.position) FROM cortex.constraint_columns cc JOIN cortex.columns c ON c.id = cc.to_column WHERE cc."constraint" = k.id),
                      k.on_delete, k.on_update)) ORDER BY n.name, o.name, k.name COLLATE "C")
               FROM cortex.constraints k JOIN cortex.objects o ON o.id = k.object JOIN cortex.namespaces n ON n.id = o.namespace
               LEFT JOIN cortex.objects t ON t.id = k.to_object LEFT JOIN cortex.namespaces tn ON tn.id = t.namespace WHERE k.design = '{d}'),
      'indexes', (SELECT json_agg(json_build_array(n.name, o.name, json_build_array(i.name, i."unique", i.method,
                      (SELECT json_agg(json_build_array(c.name, p.descending) ORDER BY p.position) FROM cortex.index_parts p LEFT JOIN cortex.columns c ON c.id = p."column" WHERE p."index" = i.id)))
                      ORDER BY n.name, o.name, i.name COLLATE "C")
               FROM cortex.indexes i JOIN cortex.objects o ON o.id = i.object JOIN cortex.namespaces n ON n.id = o.namespace WHERE i.design = '{d}'))"""))
    out = {(ns, name): {"columns": [], "keys": [], "indexes": [], "kind": kind} for ns, name, kind in rows["objects"] or []}
    for part in ("columns", "keys", "indexes"):
        for ns, name, item in rows[part] or []:
            out[(ns, name)][part].append(item)
    for shape in out.values():
        for k in shape["keys"]:
            if k[1] != "foreign":
                k[4] = None
    return out


def params_of(create, returns=False):
    """A routine's parameter list from its SHOW CREATE, by balancing parentheses (quotes and backticks skipped): the
    independent reading verify holds populate's regular expression to. With returns, a function's RETURNS instead:
    the rest of the line after the list's closing parenthesis."""
    m = re.search(r"(?:PROCEDURE|FUNCTION) `(?:[^`]|``)+`\(", create)
    if not m:
        return None
    if returns:
        plist = params_of(create)
        r = plist is not None and re.match(r"\s+RETURNS\s+([^\n]*\S)", create[m.end() + len(plist) + 1:])
        return r.group(1) if r else None
    i, depth, quote = m.end(), 1, None
    while i < len(create):
        c = create[i]
        if quote:
            if c == quote:
                quote = None
        elif c in "'`\"":
            quote = c
        elif c == "(":
            depth += 1
        elif c == ")":
            depth -= 1
            if depth == 0:
                return create[m.end():i]
        i += 1
    return None


STATUS = {"ENABLED": "ENABLE", "DISABLED": "DISABLE", "SLAVESIDE_DISABLED": "DISABLE ON SLAVE", "REPLICA_SIDE_DISABLED": "DISABLE ON REPLICA"}


def definition_source(src, kind, ns, name):
    """One definition as the source holds it now, asked again on its own, in the engine table's shape."""
    one = lambda sql: (src.run(sql)[0] or [None])[0]  # noqa: E731
    if kind == "view":
        v = one(f"SELECT * FROM information_schema.VIEWS WHERE TABLE_SCHEMA = {q(ns)} AND TABLE_NAME = {q(name)}")
        sc = one(f"SHOW CREATE VIEW {ident(ns)}.{ident(name)}")
        m = re.search(r"ALGORITHM=(\w+)", (sc or {}).get("Create View", ""))
        return v and {"definition": v["VIEW_DEFINITION"], "algorithm": m.group(1) if m else "UNDEFINED", "definer": v["DEFINER"],
                      "security": v["SECURITY_TYPE"], "check_option": None if v["CHECK_OPTION"] == "NONE" else v["CHECK_OPTION"],
                      "character_set_client": v["CHARACTER_SET_CLIENT"], "collation_connection": v["COLLATION_CONNECTION"]}
    if kind in ("procedure", "function"):
        r = one(f"SELECT * FROM information_schema.ROUTINES WHERE ROUTINE_SCHEMA = {q(ns)} AND ROUTINE_NAME = {q(name)} AND ROUTINE_TYPE = {q(kind.upper())}")
        sc = one(f"SHOW CREATE {kind.upper()} {ident(ns)}.{ident(name)}") or {}
        create = sc.get(f"Create {kind.capitalize()}") or ""
        params = src.run(f"SELECT ORDINAL_POSITION, PARAMETER_MODE, PARAMETER_NAME, DTD_IDENTIFIER FROM information_schema.PARAMETERS "
                         f"WHERE SPECIFIC_SCHEMA = {q(ns)} AND SPECIFIC_NAME = {q(name)} AND ROUTINE_TYPE = {q(kind.upper())} AND ORDINAL_POSITION > 0 "
                         f"ORDER BY ORDINAL_POSITION")[0] or []
        return r and {"parameter_list": params_of(create) or "", "returns": params_of(create, returns=True) if kind == "function" else None, "deterministic": r["IS_DETERMINISTIC"] == "YES",
                      "data_access": r["SQL_DATA_ACCESS"], "security": r["SECURITY_TYPE"], "definer": r["DEFINER"], "language": r.get("EXTERNAL_LANGUAGE") or "SQL",
                      "body": r["ROUTINE_DEFINITION"], "sql_mode": r["SQL_MODE"], "character_set_client": r["CHARACTER_SET_CLIENT"],
                      "collation_connection": r["COLLATION_CONNECTION"], "database_collation": r["DATABASE_COLLATION"],
                      "parameters": [[int(p["ORDINAL_POSITION"]), p["PARAMETER_MODE"], p["PARAMETER_NAME"], p["DTD_IDENTIFIER"]] for p in params]}
    if kind == "trigger":
        t = one(f"SELECT * FROM information_schema.TRIGGERS WHERE TRIGGER_SCHEMA = {q(ns)} AND TRIGGER_NAME = {q(name)}")
        return t and {"table": t["EVENT_OBJECT_TABLE"], "timing": t["ACTION_TIMING"], "event": t["EVENT_MANIPULATION"], "action_order": int(t["ACTION_ORDER"]),
                      "body": t["ACTION_STATEMENT"], "definer": t["DEFINER"], "sql_mode": t["SQL_MODE"], "character_set_client": t["CHARACTER_SET_CLIENT"],
                      "collation_connection": t["COLLATION_CONNECTION"], "database_collation": t["DATABASE_COLLATION"]}
    if kind == "event":
        e = one(f"SELECT * FROM information_schema.EVENTS WHERE EVENT_SCHEMA = {q(ns)} AND EVENT_NAME = {q(name)}")
        return e and {"execute_at": e["EXECUTE_AT"], "interval_value": e["INTERVAL_VALUE"], "interval_field": e["INTERVAL_FIELD"], "starts": e["STARTS"],
                      "ends": e["ENDS"], "on_completion": e["ON_COMPLETION"], "status": STATUS.get(e["STATUS"], e["STATUS"]), "body": e["EVENT_DEFINITION"],
                      "definer": e["DEFINER"], "time_zone": e["TIME_ZONE"], "sql_mode": e["SQL_MODE"], "character_set_client": e["CHARACTER_SET_CLIENT"],
                      "collation_connection": e["COLLATION_CONNECTION"], "database_collation": e["DATABASE_COLLATION"]}
    return None


def definition_store(store, d):
    """Every definition of the design as the store holds it, in the same shape: {(kind, ns, name): fields}."""
    rows = json.loads(store.value(f"""SELECT json_build_object(
      'view', (SELECT json_agg(json_build_array(n.name, o.name, json_build_object('definition', v.definition, 'algorithm', v.algorithm, 'definer', v.definer,
               'security', v.security, 'check_option', v.check_option, 'character_set_client', v.character_set_client, 'collation_connection', v.collation_connection)))
               FROM engine_mysql.views v JOIN cortex.objects o ON o.id = v.id JOIN cortex.namespaces n ON n.id = o.namespace WHERE v.design = '{d}'),
      'routine', (SELECT json_agg(json_build_array(o.kind, n.name, o.name, json_build_object('parameter_list', r.parameter_list, 'returns', r.returns,
               'deterministic', r.deterministic, 'data_access', r.data_access, 'security', r.security, 'definer', r.definer, 'language', r.language, 'body', r.body,
               'sql_mode', r.sql_mode, 'character_set_client', r.character_set_client, 'collation_connection', r.collation_connection,
               'database_collation', r.database_collation, 'parameters', coalesce((SELECT json_agg(json_build_array(p.position, p.mode, p.name, p.type) ORDER BY p.position)
               FROM engine_mysql.routine_parameters p WHERE p.routine = r.id), '[]'::json))))
               FROM engine_mysql.routines r JOIN cortex.objects o ON o.id = r.id JOIN cortex.namespaces n ON n.id = o.namespace WHERE r.design = '{d}'),
      'trigger', (SELECT json_agg(json_build_array(n.name, o.name, json_build_object('table', t.name, 'timing', g.timing, 'event', g.event, 'action_order', g.action_order,
               'body', g.body, 'definer', g.definer, 'sql_mode', g.sql_mode, 'character_set_client', g.character_set_client,
               'collation_connection', g.collation_connection, 'database_collation', g.database_collation)))
               FROM engine_mysql.triggers g JOIN cortex.objects o ON o.id = g.id JOIN cortex.objects t ON t.id = o.parent JOIN cortex.namespaces n ON n.id = o.namespace WHERE g.design = '{d}'),
      'event', (SELECT json_agg(json_build_array(n.name, o.name, json_build_object('execute_at', e.execute_at, 'interval_value', e.interval_value,
               'interval_field', e.interval_field, 'starts', e.starts, 'ends', e.ends, 'on_completion', e.on_completion, 'status', e.status, 'body', e.body,
               'definer', e.definer, 'time_zone', e.time_zone, 'sql_mode', e.sql_mode, 'character_set_client', e.character_set_client,
               'collation_connection', e.collation_connection, 'database_collation', e.database_collation)))
               FROM engine_mysql.events e JOIN cortex.objects o ON o.id = e.id JOIN cortex.namespaces n ON n.id = o.namespace WHERE e.design = '{d}'))"""))
    out = {}
    for ns, name, f in rows["view"] or []:
        out[("view", ns, name)] = f
    for kind, ns, name, f in rows["routine"] or []:
        out[(kind, ns, name)] = f
    for kind in ("trigger", "event"):
        for ns, name, f in rows[kind] or []:
            out[(kind, ns, name)] = f
    return out


def definition_list(src):
    """Every view, routine, trigger and event the source holds now: [(kind, ns, name)]."""
    sys_in = ", ".join(map(q, SYSTEM))
    out = [("view", r["s"], r["n"]) for r in src.run(f"SELECT TABLE_SCHEMA s, TABLE_NAME n FROM information_schema.VIEWS WHERE TABLE_SCHEMA NOT IN ({sys_in})")[0]]
    out += [(r["k"].lower(), r["s"], r["n"]) for r in src.run(f"SELECT ROUTINE_TYPE k, ROUTINE_SCHEMA s, ROUTINE_NAME n FROM information_schema.ROUTINES "
                                                              f"WHERE ROUTINE_SCHEMA NOT IN ({sys_in})")[0]]
    out += [("trigger", r["s"], r["n"]) for r in src.run(f"SELECT TRIGGER_SCHEMA s, TRIGGER_NAME n FROM information_schema.TRIGGERS WHERE TRIGGER_SCHEMA NOT IN ({sys_in})")[0]]
    out += [("event", r["s"], r["n"]) for r in src.run(f"SELECT EVENT_SCHEMA s, EVENT_NAME n FROM information_schema.EVENTS WHERE EVENT_SCHEMA NOT IN ({sys_in})")[0]]
    return out


def verify(store, cap, pop, d, src, label):
    """Phase 3: every object asked of the original source again, on its own, and compared whole with what populate
    wrote: match, differs, missing (the source's, not the store's) or extra (the store's, not the source's), each kept
    in sonar.population_checks with the statements sent; the populate made populated only when every object matches.
    And what was captured but is not in the model yet, counted by kind, so nothing is missing in silence."""
    sys_in = ", ".join(map(q, SYSTEM))
    now = src.run(f"SELECT TABLE_SCHEMA AS s, TABLE_NAME AS n, IF(TABLE_TYPE = 'VIEW', 'view', 'table') AS k FROM information_schema.TABLES "
                  f"WHERE TABLE_SCHEMA NOT IN ({sys_in}) ORDER BY TABLE_SCHEMA, TABLE_NAME")[0]
    source_objects = {(r["s"], r["n"]): r["k"] for r in now}
    # tables and views, whole; the definitions (routines, triggers, events) are verified by verify_definitions
    stored = {k: v for k, v in store_shapes(store, d).items() if v["kind"] in ("table", "view")}
    t0 = time.monotonic()
    with concurrent.futures.ThreadPoolExecutor(SESSIONS) as pool:
        shapes = dict(zip(source_objects, pool.map(lambda key: source_shape(src, key[0], key[1], source_objects), source_objects)))
    t1 = time.monotonic()
    results, rows = {}, []
    for pos, key in enumerate(sorted(set(source_objects) | set(stored)), 1):
        ns, name = key
        kind = source_objects.get(key) or stored[key]["kind"]
        s = shapes[key][0] if key in shapes else None
        st = {p: stored[key][p] for p in ("columns", "keys", "indexes")} if key in stored else None
        if s is not None and st is not None:
            result = "match" if s == st else "differs"
            diff = None if result == "match" else {p: {"source": s[p], "store": st[p]} for p in s if s[p] != st[p]}
        else:
            result, diff = ("missing" if s is not None else "extra"), None
        results[result] = results.get(result, 0) + 1
        rows.append(f"('{cap}', '{pop}', {pos}, {pq(ns)}, '{kind}', {pq(name)}, {pq(shapes[key][1]) if key in shapes else 'NULL'}, "
                    f"{pq(json.dumps(s)) + '::jsonb' if s is not None else 'NULL'}, {pq(json.dumps(st)) + '::jsonb' if st is not None else 'NULL'}, "
                    f"'{result}', {pq(json.dumps(diff)) + '::jsonb' if diff else 'NULL'}, now())")
    # the definitions, each asked of the source again on its own and compared field by field with the engine's row
    t2 = time.monotonic()
    defs_src = definition_list(src)
    with concurrent.futures.ThreadPoolExecutor(SESSIONS) as pool:
        def_shapes = dict(zip(defs_src, pool.map(lambda k: definition_source(src, *k), defs_src)))
    def_stored = definition_store(store, d)
    def_results, first_diff = {}, None
    for key in sorted(set(def_shapes) | set(def_stored)):
        kind, ns, name = key
        s, st = def_shapes.get(key), def_stored.get(key)
        if s is not None and st is not None:
            result = "match" if s == st else "differs"
            diff = None if result == "match" else {f: {"source": s[f], "store": st.get(f)} for f in s if s[f] != st.get(f)}
            if diff and first_diff is None:
                first_diff = (kind, ns, name, diff)
        else:
            result, diff = ("missing" if s is not None else "extra"), None
        def_results[result] = def_results.get(result, 0) + 1
        results[result] = results.get(result, 0) + 1
        rows.append(f"('{cap}', '{pop}', {len(rows) + 1}, {pq(ns)}, '{'view_definition' if kind == 'view' else kind}', {pq(name)}, NULL, "
                    f"{pq(json.dumps(s)) + '::jsonb' if s is not None else 'NULL'}, {pq(json.dumps(st)) + '::jsonb' if st is not None else 'NULL'}, "
                    f"'{result}', {pq(json.dumps(diff)) + '::jsonb' if diff else 'NULL'}, now())")
    say(f"  verify the definitions: {len(defs_src)} views, routines, triggers and events asked of the source again, one by one, in {time.monotonic() - t2:.1f} s; "
        + ", ".join(f"{n} {r}" for r, n in sorted(def_results.items())))
    if first_diff:
        kind, ns, name, diff = first_diff
        for field, v in list(diff.items())[:3]:
            shown = v if not MASK["on"] else {"source": "(the private schema's)", "store": "(the private schema's)"}
            say(f"      differs: a {kind} {nm(ns)}.{nm(name, 'an object')}, {field}: {json.dumps(shown)[:300]}")
    # the shape of each kind of difference, every one counted: where one side is the other with text added, the text
    # added (a clause such as CHARSET utf8, never a name of the schema), so the cause is seen without the schema's names
    shapes = {}
    # of the private schema, the added text is shown only for fields that hold no name and no code of it; otherwise
    # its length alone
    plain_fields = {"returns", "sql_mode", "character_set_client", "collation_connection", "database_collation", "data_access", "security",
                    "language", "algorithm", "check_option", "status", "on_completion", "interval_field", "timing", "event"}
    for key in def_shapes:
        s, st = def_shapes.get(key), def_stored.get(key)
        if s and st:
            for field in s:
                a_, b_ = s[field], st.get(field)
                if a_ != b_:
                    show = lambda t: repr(t) if not MASK["on"] or field in plain_fields else f"{len(t)} characters"  # noqa: E731
                    if isinstance(a_, str) and isinstance(b_, str) and a_.startswith(b_):
                        shape = f"{field}: the source's is the store's and then {show(a_[len(b_):])}"
                    elif isinstance(a_, str) and isinstance(b_, str) and b_.startswith(a_):
                        shape = f"{field}: the store's is the source's and then {show(b_[len(a_):])}"
                    else:
                        shape = f"{field}: neither is the other with text added"
                    shapes[shape] = shapes.get(shape, 0) + 1
    for shape, n in sorted(shapes.items(), key=lambda kv: -kv[1]):
        say(f"      the difference, {n} times: {shape[:200]}")
    parts = ["BEGIN; SET ROLE sonar_service;"]
    for i in range(0, len(rows), 500):
        parts.append("INSERT INTO sonar.population_checks (capture, population, position, namespace, kind, object_name, statement, source, store, result, "
                     "difference, checked_at) VALUES\n" + ",\n".join(rows[i:i + 500]) + ";")
    every = len(rows) == results.get("match", 0)
    expected = store.value(f"SELECT expected FROM sonar.populations WHERE id = '{pop}'")
    # only a populate written whole (verifying) is made populated or failed by verify; one already failed stays so
    parts.append(f"UPDATE sonar.populations SET " + (f"state = 'populated', verified = '{expected}'" if every else
                 "state = 'failed', why = 'an object differs from the source, or is missing or extra'") + f", ended_at = now() "
                 f"WHERE id = '{pop}' AND state = 'verifying'; COMMIT;")
    store.sql("\n".join(parts))
    state = store.value(f"SELECT state FROM sonar.populations WHERE id = '{pop}'")
    say(f"  verify {label}: {len(source_objects)} objects asked of the source again, one by one, {3 * len(source_objects)} statements on {SESSIONS} sessions in "
        f"{t1 - t0:.1f} s; " + ", ".join(f"{n} {r}" for r, n in sorted(results.items())))
    say(f"    {'pass' if every else 'FAIL'}  every object of the source matches the store whole (its columns, keys and indexes), none missing, none extra; "
        f"the populate {state}")
    for (ns, name), (s, _) in list(shapes.items()):
        if (ns, name) in stored and s != {p: stored[(ns, name)][p] for p in ("columns", "keys", "indexes")}:
            part = next(p for p in s if s[p] != stored[(ns, name)][p])
            say(f"      differs: {nm(ns)}.{nm(name, 'an object')} {part}")
            break
    # what was captured and is not in the model yet: nothing missing in silence
    later = {}
    for kind, sql in (("procedures and functions", f"SELECT COUNT(*) AS n FROM information_schema.ROUTINES WHERE ROUTINE_SCHEMA NOT IN ({sys_in})"),
                      ("triggers", f"SELECT COUNT(*) AS n FROM information_schema.TRIGGERS WHERE TRIGGER_SCHEMA NOT IN ({sys_in})"),
                      ("events", f"SELECT COUNT(*) AS n FROM information_schema.EVENTS WHERE EVENT_SCHEMA NOT IN ({sys_in})"),
                      ("views' definitions", f"SELECT COUNT(*) AS n FROM information_schema.VIEWS WHERE TABLE_SCHEMA NOT IN ({sys_in})"),
                      ("check constraints", f"SELECT COUNT(*) AS n FROM information_schema.TABLE_CONSTRAINTS WHERE CONSTRAINT_TYPE = 'CHECK' AND TABLE_SCHEMA NOT IN ({sys_in})")):
        rows_, _, err = src.run(sql)
        later[kind] = int(rows_[0]["n"]) if rows_ else f"not on this version ({err[0] if err else '?'})"
    say("    note  captured, not in the model yet (populate's next steps): " + ", ".join(f"{n} {k}" for k, n in later.items()))
    return [] if every else [f"verify: " + ", ".join(f"{n} {r}" for r, n in sorted(results.items()) if r != "match")]


# phase 4, statistics: a capture of its own kind (sonar.capture_kinds statistics), read from what the server measures,
# landed as any capture is, then its measures written into Sonar's statistics tables against the design the schema's
# capture populated. Each read: (its measure, the statement); the statements order their rows, as every read does
STATISTICS_READS = [
    ("sizes", "SELECT TABLE_SCHEMA, TABLE_NAME, TABLE_ROWS, DATA_LENGTH, INDEX_LENGTH FROM information_schema.TABLES "
              "WHERE TABLE_TYPE = 'BASE TABLE' AND TABLE_SCHEMA NOT IN ({sys}) ORDER BY 1, 2"),
    ("table_activity", "SELECT OBJECT_SCHEMA, OBJECT_NAME, COUNT_READ, COUNT_INSERT, COUNT_UPDATE, COUNT_DELETE FROM performance_schema.table_io_waits_summary_by_table "
                       "WHERE OBJECT_TYPE = 'TABLE' AND OBJECT_SCHEMA NOT IN ({sys}) ORDER BY 1, 2"),
    ("routine_activity", "SELECT OBJECT_SCHEMA, OBJECT_NAME, OBJECT_TYPE, COUNT_STAR FROM performance_schema.events_statements_summary_by_program "
                         "WHERE OBJECT_SCHEMA NOT IN ({sys}) ORDER BY 1, 2, 3"),
    ("index_activity", "SELECT OBJECT_SCHEMA, OBJECT_NAME, INDEX_NAME, COUNT_READ FROM performance_schema.table_io_waits_summary_by_index_usage "
                       "WHERE OBJECT_TYPE = 'TABLE' AND INDEX_NAME IS NOT NULL AND OBJECT_SCHEMA NOT IN ({sys}) ORDER BY 1, 2, 3"),
    ("digests", "SELECT SCHEMA_NAME, DIGEST, DIGEST_TEXT, COUNT_STAR, SUM_ROWS_EXAMINED, SUM_ROWS_SENT, SUM_TIMER_WAIT FROM performance_schema.events_statements_summary_by_digest "
                # found: a statement run with no default database has SCHEMA_NAME NULL, and NOT IN alone drops it
                "WHERE (SCHEMA_NAME IS NULL OR SCHEMA_NAME NOT IN ({sys})) AND DIGEST IS NOT NULL ORDER BY 1, 2"),
    ("since", "SELECT NOW() - INTERVAL VARIABLE_VALUE SECOND AS since, NOW() AS as_of FROM performance_schema.global_status WHERE VARIABLE_NAME = 'Uptime'"),
]


def statistics(store, workspace, src, d, label):
    """Phase 4: the server's measures captured, landed, and written into Sonar's statistics tables against the
    design d, each measure written counted against the rows landed for it. Returns findings."""
    sys_in = ", ".join(map(q, SYSTEM))
    if not MASK["on"]:
        # the sample's counters are all but empty in a fresh container: some real reads first, so there is work to see
        tables = src.run(f"SELECT TABLE_SCHEMA s, TABLE_NAME n FROM information_schema.TABLES WHERE TABLE_TYPE = 'BASE TABLE' AND TABLE_SCHEMA NOT IN ({sys_in})")[0]
        for t in tables:
            src.run(f"SELECT COUNT(*) FROM {ident(t['s'])}.{ident(t['n'])}")
    items = [("statistics", measure, sql.format(sys=sys_in), None, None) for measure, sql in STATISTICS_READS]
    probe_rows, _, _ = src.run("SELECT @@version AS version, @@server_uuid AS server_uuid, CURRENT_USER() AS account")
    results = [(it, *r) for it, r in read(src, items)]
    refused = [(it[1], err) for it, _, _, err in results if err]
    cap = land(store, workspace, "connection", None, results, probe_rows[0], kind="statistics")
    landed = {it[1]: len(rows or []) for it, rows, _, _ in results}
    say(f"  statistics {label}: one capture of kind statistics, {len(items)} reads, " + ", ".join(f"{m} {n}" for m, n in landed.items())
        + (f"; refused: {', '.join(f'{m} (ERROR {e[0]})' for m, e in refused)}" if refused else ""))
    rows = lambda measure: ROWS.format(cap=cap, source=measure)  # noqa: E731
    since = f"(SELECT (row->>'since')::timestamptz FROM {rows('since')} s)"
    as_of = f"(SELECT (row->>'as_of')::timestamptz FROM {rows('since')} s)"
    obj = (f"JOIN cortex.namespaces n ON n.design = '{d}' AND n.name = x.row->>{{s}} JOIN cortex.objects o ON o.design = '{d}' AND o.namespace = n.id "
           f"AND o.name = x.row->>{{n}}")
    writes = [
        ("object_sizes", f"INSERT INTO sonar.object_sizes (design, capture, object, rows_estimate, data_bytes, index_bytes, as_of) SELECT '{d}', '{cap}', o.id, "
                         f"(x.row->>'TABLE_ROWS')::bigint, (x.row->>'DATA_LENGTH')::bigint, (x.row->>'INDEX_LENGTH')::bigint, {as_of} FROM {rows('sizes')} x "
                         + obj.format(s="'TABLE_SCHEMA'", n="'TABLE_NAME'") + " AND o.kind = 'table';", "sizes"),
        ("object_activity", f"INSERT INTO sonar.object_activity (design, capture, object, reads, inserts, updates, deletes, since) SELECT '{d}', '{cap}', o.id, "
                            f"(x.row->>'COUNT_READ')::bigint, (x.row->>'COUNT_INSERT')::bigint, (x.row->>'COUNT_UPDATE')::bigint, (x.row->>'COUNT_DELETE')::bigint, {since} "
                            f"FROM {rows('table_activity')} x " + obj.format(s="'OBJECT_SCHEMA'", n="'OBJECT_NAME'") + " AND o.kind = 'table';", "table_activity"),
        ("routine_activity", f"INSERT INTO sonar.object_activity (design, capture, object, executions, since) SELECT '{d}', '{cap}', o.id, (x.row->>'COUNT_STAR')::bigint, {since} "
                             f"FROM {rows('routine_activity')} x " + obj.format(s="'OBJECT_SCHEMA'", n="'OBJECT_NAME'") + " AND o.kind = lower(x.row->>'OBJECT_TYPE');",
         "routine_activity"),
        ("index_activity", f"INSERT INTO sonar.index_activity (design, capture, index, reads, since) SELECT '{d}', '{cap}', i.id, (x.row->>'COUNT_READ')::bigint, {since} "
                           f"FROM {rows('index_activity')} x " + obj.format(s="'OBJECT_SCHEMA'", n="'OBJECT_NAME'") +
                           " AND o.kind = 'table' JOIN cortex.indexes i ON i.object = o.id AND i.name = x.row->>'INDEX_NAME';", "index_activity"),
        # a digest is the server's per (database, digest), written under the design's namespace of that database; a
        # digest of no database or of a database outside the design is no design's, and is counted, not written
        ("statement_digests", f"INSERT INTO sonar.statement_digests (design, capture, namespace, digest, statement, executions, rows_examined, rows_returned, total_time_us, since) "
                              f"SELECT '{d}', '{cap}', n.id, x.row->>'DIGEST', x.row->>'DIGEST_TEXT', (x.row->>'COUNT_STAR')::bigint, (x.row->>'SUM_ROWS_EXAMINED')::bigint, "
                              f"(x.row->>'SUM_ROWS_SENT')::bigint, (x.row->>'SUM_TIMER_WAIT')::bigint / 1000000, {since} FROM {rows('digests')} x "
                              f"JOIN cortex.namespaces n ON n.design = '{d}' AND n.name = x.row->>'SCHEMA_NAME';", "digests"),
    ]
    # found: the store keys a digest by (capture, object, digest) and has no database, so one statement run from two
    # databases is refused as a duplicate. The fix proposed for the store (crate 1): a namespace column, the key
    # (capture, namespace, digest). The probe makes it in its own container store alone
    if store.value("SELECT count(*) FROM information_schema.columns WHERE table_schema = 'sonar' AND table_name = 'statement_digests' AND column_name = 'namespace'") == "0":
        store.sql("ALTER TABLE sonar.statement_digests ADD COLUMN namespace uuid REFERENCES cortex.namespaces(id) ON DELETE CASCADE; "
                  "ALTER TABLE sonar.statement_digests DROP CONSTRAINT statement_digests_capture_object_digest_key; "
                  "ALTER TABLE sonar.statement_digests ADD CONSTRAINT statement_digests_capture_namespace_digest_key UNIQUE NULLS NOT DISTINCT (capture, namespace, digest);")
        say("    note  changed, in the probe's container store alone: sonar.statement_digests gains namespace, keyed (capture, namespace, digest) "
            "(the store's fix proposed for crate 1)")
    outside = int(store.value(f"SELECT count(*) FROM {rows('digests')} x WHERE NOT EXISTS "
                              f"(SELECT 1 FROM cortex.namespaces n WHERE n.design = '{d}' AND n.name = x.row->>'SCHEMA_NAME')"))
    repeated = int(store.value(f"SELECT count(*) FROM (SELECT x.row->>'DIGEST' FROM {rows('digests')} x GROUP BY 1 HAVING count(*) > 1) r"))
    say(f"    note  digests: {repeated} run from more than one database; {outside} of no database or one outside the design, counted, not written")
    landed["digests"] -= outside
    # found: sonar_service may not read the cortex's model, which the measures are mapped to (permission denied for
    # namespaces), and a grant alone shows it no row: the model's policy names the cortex's accounts alone. The fix
    # proposed for the store (crate 1): sonar_service SELECT on the model and named in its everyone policy. The
    # probe grants both in its own container store alone, keeping each policy's roles as the catalog lists them
    if store.value("SELECT has_table_privilege('sonar_service', 'cortex.objects', 'SELECT')") == "f":
        grants = []
        for t in ("namespaces", "objects", "indexes"):
            roles = store.value(f"SELECT array_to_string(roles, ', ') FROM pg_policies WHERE schemaname = 'cortex' AND tablename = '{t}' AND policyname = 'everyone'")
            grants.append(f"GRANT SELECT ON cortex.{t} TO sonar_service; ALTER POLICY everyone ON cortex.{t} TO {roles}, sonar_service;")
        store.sql("\n".join(grants))
        say("    note  granted, in the probe's container store alone: sonar_service SELECT on cortex.namespaces, objects and indexes, "
            "and named in their everyone policies (the store's fix proposed for crate 1)")
    rc, _, err = store.sql("BEGIN; SET ROLE sonar_service;\n" + "\n".join(sql for _, sql, _ in writes) + "\nCOMMIT;", check=False)
    if rc:
        say(f"    FAIL  the measures refused by the store: {err.strip()[:300]}")
        return [f"statistics: the measures refused ({err.strip()[:120]})"]
    bad = []
    for table, _, measure in writes:
        where = {"object_activity": " AND executions IS NULL", "routine_activity": " AND executions IS NOT NULL"}.get(table, "")
        t = "object_activity" if table == "routine_activity" else table
        written = int(store.value(f"SELECT count(*) FROM sonar.{t} WHERE capture = '{cap}'{where}"))
        n = landed.get(measure, 0)
        say(f"    {'pass' if written == n else 'FAIL'}  {table:<18} landed {n:>6}, written {written:>6} (sonar.{t})")
        if written != n:
            bad.append(f"statistics {table}: landed {n}, written {written}")
    return bad


def main():
    sources = [("the sample", [os.path.join(SAMPLES, "schema-objects-mysql-5.7.sql"), os.path.join(SAMPLES, "schema-objects-mysql-8.0.sql")], [])]
    if os.path.exists(PRIVATE) and "--sample-only" not in ARGS:
        # written for servers with InnoDB's strict mode off, as tools/cortex/shared_model_samples_proof.py loads it
        sources.append(("the owner's private schema", [PRIVATE], ["--innodb-strict-mode=OFF"]))
    bad = []
    with Store("sf-sonar-probe") as store:
        install_all(store)
        workspace = store.value("SELECT id FROM workspace.workspaces LIMIT 1")
        say(f"== the store: the source installed in a container; workspace {workspace}; {SESSIONS} sessions, batches of {BATCH} tables")
        for label, files, options in sources:
            MASK["on"] = label != "the sample"
            for version in VERSIONS:
                # the 8.0 sample's statements are 8.0's: a 5.7 server loads the 5.7 file alone
                load = [f for f in files if not (version == "5.7" and f.endswith("mysql-8.0.sql"))]
                say(f"\n== {label} on MySQL {version}")
                fps, dump_file = {}, None
                # first the live server, the source loaded into it; then a real mysqldump of it (definitions, routines,
                # events, triggers, no data), its version read from its own header, replayed into a throwaway server of
                # that version: the way a person's dump file comes to Sonar
                for how in ("connection", "dump"):
                    image = version
                    if how == "dump":
                        if not dump_file:
                            break
                        head = re.search(r"^-- Server version\s+(\S+)", open(dump_file, encoding="utf-8", errors="replace").read(4096), re.M)
                        if not head:
                            say("  FAIL  the dump names no server version in its header")
                            bad.append(f"{label} on {version}: the dump's header names no version")
                            break
                        image = ".".join(head.group(1).split(".")[:2])
                        say(f"\n  -- a mysqldump of it: its header names MySQL {head.group(1)}; replayed into a throwaway MySQL {image} server")
                    with MySQL(f"mysql:{image}", name=f"sf-sonar-{how}", options=options) as my:
                        files_in = [dump_file] if how == "dump" else load
                        try:
                            for f in files_in:
                                my.load(f)
                        except Exception as e:  # noqa: BLE001 (a load a version refuses is a finding, not a crash)
                            say(f"  FAIL  {label} does not load on MySQL {image}: {str(e)[:200]}")
                            bad.append(f"{label} on {version}: not loaded ({how})")
                            break
                        digest = hashlib.sha256(b"".join(open(f, "rb").read() for f in files_in)).hexdigest()
                        named = "the private schema's dump" if MASK["on"] else os.path.basename(dump_file) if how == "dump" else "+".join(os.path.basename(f) for f in load)
                        dump = (named, digest)
                        root = Source(my)
                        cap, fp, n, findings = capture(store, workspace, root, how, dump, label)
                        fps[how] = (fp, n, cap)
                        bad += [f"{label} on {version}, from {how}: {f}" for f in findings]
                        if how == "dump":
                            # phase 2: the dump's capture populated, and compared with the proven reader of this server
                            findings, d, pop = populate(store, workspace, cap, my, label)
                            bad += [f"{label} on {version}, populate: {f}" for f in findings]
                            # phase 3: the design verified against the original source, object by object
                            bad += [f"{label} on {version}, {f}" for f in verify(store, cap, pop, d, root, label)]
                            # phase 4: the server's measures, a capture of their own, against the design just verified
                            bad += [f"{label} on {version}, {f}" for f in statistics(store, workspace, root, d, label)]
                        if how != "connection":
                            continue
                        dbs = [r["SCHEMA_NAME"] for r in root.run("SELECT SCHEMA_NAME FROM information_schema.SCHEMATA")[0] if r["SCHEMA_NAME"] not in SYSTEM]
                        # the same server through an account given SELECT on the schema's databases alone (no SHOW VIEW,
                        # TRIGGER, EVENT, SHOW_ROUTINE, nor SELECT on mysql): what it makes available, what it may not
                        pw = os.urandom(12).hex()
                        my.sql(f"CREATE USER 'sonar_limited'@'%' IDENTIFIED BY '{pw}';\n" + "".join(f"GRANT SELECT ON {ident(d)}.* TO 'sonar_limited'@'%';\n" for d in dbs))
                        say(f"\n  -- the same server, as an account with SELECT on the schema's {len(dbs)} databases alone")
                        _, _, _, findings = capture(store, workspace, Source(my, "sonar_limited", pw), how, dump, label, everything=root)
                        bad += [f"{label} on {version}, as a limited account: {f}" for f in findings]
                        # the person's pick: one database of the source, all of what is available in it
                        pick = {sorted(dbs)[0]} if dbs else set()
                        say(f"\n  -- the same server, as root, the person picking one database")
                        _, _, _, findings = capture(store, workspace, root, how, dump, label, pick=pick)
                        bad += [f"{label} on {version}, picked: {f}" for f in findings]
                        # the real mysqldump the dump way reads: kept with the owner's private files, mode 600, removed after
                        folder = os.path.expanduser("~/schema-forge-lab-private/sonar-probe")
                        os.makedirs(folder, mode=0o700, exist_ok=True)
                        dump_file = os.path.join(folder, f"{'private' if MASK['on'] else 'sample'}-mysql-{version}.sql")
                        r = subprocess.run(["docker", "exec", my.name, "mysqldump", "-uroot", "--no-data", "--routines", "--events", "--triggers",
                                            "--databases", *dbs], capture_output=True)
                        if r.returncode:
                            say(f"  FAIL  mysqldump: {r.stderr.decode('utf-8', 'replace').strip()[:200]}")
                            bad.append(f"{label} on {version}: mysqldump failed")
                            dump_file = None
                        else:
                            fd = os.open(dump_file, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
                            with os.fdopen(fd, "wb") as out_f:
                                out_f.write(r.stdout)
                if dump_file and os.path.exists(dump_file):
                    os.remove(dump_file)
                if len(fps) == 2:
                    a, b = fps["dump"][0], fps["connection"][0]
                    differ = sorted(s for s in set(a) | set(b) if a.get(s) != b.get(s))
                    limited = []
                    # the facts first; the verdict after, once each difference is named or not
                    say(f"  the dump and the connection, read by read: {fps['dump'][1]} and {fps['connection'][1]} rows; "
                        f"{len(differ)} of {len(set(a) | set(b))} reads differ")
                    for s in differ[:10]:
                        # a read's statement names the schema's objects: of the private schema, its catalog table alone
                        table = re.search(r"FROM (\S+)", s)
                        say(f"      differs: {table.group(1) if table else 'a read'}{'' if MASK['on'] else ': ' + s[:120]}")
                        # which columns differ, row against row, between the two ways in (the values themselves for the sample alone)
                        got = {}
                        for how_ in ("connection", "dump"):
                            out = store.sql(f"COPY (SELECT r.position, r.row FROM sonar.capture_rows r JOIN sonar.capture_items i ON i.id = r.item "
                                            f"WHERE r.capture = '{fps[how_][2]}' AND i.statement = {pq(s)} ORDER BY r.position) TO STDOUT")[1]
                            got[how_] = [json.loads(l.split("\t", 1)[1].replace("\\\\", "\\")) for l in out.splitlines()]
                        a_rows, b_rows = got["connection"], got["dump"]
                        if len(a_rows) != len(b_rows):
                            say(f"        rows: the live server {len(a_rows)}, the dump {len(b_rows)}")
                        named, shown = [], False
                        for ra, rb in zip(a_rows, b_rows):
                            cols = [c for c in set(ra) | set(rb) if ra.get(c) != rb.get(c) and c not in SERVERS_OWN]
                            if cols and not shown:
                                say("        " + "; ".join(f"{c}: the live server {ra.get(c)!r}, the dump {rb.get(c)!r}" if not MASK["on"] else c for c in sorted(cols)))
                                shown = True
                            for c in cols:
                                key = (table.group(1) if table else "", c)
                                # a key part's NULLABLE is a named limit only for a functional part (no column of its own)
                                if key == ("information_schema.STATISTICS", "NULLABLE") and ra.get("COLUMN_NAME") is not None:
                                    key = (key[0], "NULLABLE of a column's key part")
                                named.append(key)
                        if len(a_rows) == len(b_rows) and named and all(n in DUMP_LIMITS for n in named):
                            for n in sorted(set(named)):
                                say(f"        named, a limit of a dump: {n[0]}.{n[1]}: {DUMP_LIMITS[n]}")
                            limited.append(s)
                    unexplained = [s for s in differ if s not in limited]
                    if unexplained:
                        bad.append(f"{label} on {version}: the two ways in differ in {len(unexplained)} reads no named limit of a dump explains")
                    else:
                        say(f"  pass  every difference between the live server and its dump is a named limit of a dump ({len(limited)} reads)")
        total = store.value("SELECT format('%s captures, %s items, %s rows; sonar.capture_rows and its partitions %s on disk', "
                            "(SELECT count(*) FROM sonar.captures), (SELECT count(*) FROM sonar.capture_items), (SELECT count(*) FROM sonar.capture_rows), "
                            "pg_size_pretty((SELECT sum(pg_total_relation_size(c.oid)) FROM pg_inherits i JOIN pg_class c ON c.oid = i.inhrelid "
                            "WHERE i.inhparent = 'sonar.capture_rows'::regclass)))")
        say(f"\n== the store after the probe: {total}")
        if "--keep" in ARGS:
            say(f"  kept: the store container {store.name}")
            input("  press Enter to drop it ")
    say(f"{'pass' if not bad else 'FAIL'}  sonar probe, phases 1 to 3 (capture, populate, verify): {len(bad)} findings")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
