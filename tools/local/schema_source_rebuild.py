#!/usr/bin/env python3
"""Rebuilds the schema's source as definitions with no ALTER (the owner, 2026-12-03: "the tables should not be altered
in the source; everything from the spec, the source is drop and recreate, no alters"). Step 1, --plan: the current
source installed into a container made for the run, every foreign key between two tables read from its catalog, and
the order the tables can be made in with each key written inline in its CREATE TABLE (a key needs the table it names to
exist): a table after every table it references. A cycle of references (two tables naming each other) has no such
order and is printed: each needs a decision before the source can be rebuilt. Read only: nothing is written.
Step 2, --write (once, on a source in pg_dump's parts): every file rewritten as its definition: a table's file is its
CREATE TABLE made as its owner (SET ROLE), every key and foreign key inline, then its comments, rows, indexes,
triggers, row security (the one ALTER left: CREATE TABLE cannot turn it on), policies and grants; a function's file
made as its owner; a schema's CREATE SCHEMA ... AUTHORIZATION; each role one CREATE ROLE ... WITH; the database
CREATE DATABASE ... OWNER; schema/schema_load_order.txt in the order each file runs whole (schemas, extensions,
functions, then each table after every table it references). It refuses if any other ALTER is left. --tidy takes
pg_dump's footer and a COPY with no rows out of files already rewritten. Proved by the rewritten source installing
to exactly the lock (tools/local/installed_schema_lock.py).

  python3 tools/local/schema_source_rebuild.py --plan
  python3 tools/local/schema_source_rebuild.py --write
  python3 tools/local/schema_source_rebuild.py --tidy
"""
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.dirname(HERE))
from sf import source_loader  # noqa: E402
from sf.store_container import Store  # noqa: E402

EDGES = """
SELECT DISTINCT cn.nspname || '.' || c.relname, fn.nspname || '.' || f.relname
FROM pg_constraint k JOIN pg_class c ON c.oid = k.conrelid JOIN pg_namespace cn ON cn.oid = c.relnamespace
JOIN pg_class f ON f.oid = k.confrelid JOIN pg_namespace fn ON fn.oid = f.relnamespace
WHERE k.contype = 'f' AND k.conrelid <> k.confrelid AND cn.nspname NOT IN ('pg_catalog', 'information_schema');
"""
TABLES = """SELECT n.nspname || '.' || c.relname FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE c.relkind IN ('r', 'p') AND n.nspname NOT IN ('pg_catalog', 'information_schema', 'public');"""


def cycles(nodes, refs):
    """Strongly connected groups of more than one table (Tarjan): the tables that reference each other round."""
    index, low, stack, on, out, i = {}, {}, [], set(), [], [0]

    def visit(v):
        index[v] = low[v] = i[0]
        i[0] += 1
        stack.append(v)
        on.add(v)
        for w in refs.get(v, ()):
            if w not in index:
                visit(w)
                low[v] = min(low[v], low[w])
            elif w in on:
                low[v] = min(low[v], index[w])
        if low[v] == index[v]:
            group = []
            while True:
                w = stack.pop()
                on.discard(w)
                group.append(w)
                if w == v:
                    break
            if len(group) > 1:
                out.append(sorted(group))

    sys.setrecursionlimit(10000)
    for v in sorted(nodes):
        if v not in index:
            visit(v)
    return out


HEADER = re.compile(r"^-- (?:Data for )?Name: (.+?); Type: (.+?); Schema: (.+?); Owner: (.*)$")


def old_parts(path):
    """[(kind, name, owner, sql)] of a file in pg_dump's format."""
    lines = open(path, encoding="utf-8").read().splitlines()
    out, head, body, i = [], None, [], 0
    while i < len(lines):
        if lines[i] == "--" and i + 2 < len(lines) and HEADER.match(lines[i + 1]) and lines[i + 2] == "--":
            if head:
                out.append((head.group(2), head.group(1), head.group(4), "\n".join(body).strip("\n")))
            head, body = HEADER.match(lines[i + 1]), []
            i += 3
            continue
        body.append(lines[i])
        i += 1
    if head:
        out.append((head.group(2), head.group(1), head.group(4), "\n".join(body).strip("\n")))
    # pg_dump's footer is no part of any definition; a table's data part with no rows is none either
    out = [(k, n, o, re.sub(r"\n*--\n-- PostgreSQL database dump complete\n--\s*$", "", s).strip("\n")) for k, n, o, s in out]
    return [(k, n, o, s) for k, n, o, s in out if not (k == "TABLE DATA" and re.fullmatch(r"COPY .* FROM stdin;\n\\\.", s))]


def inline(sql):
    """ALTER TABLE ONLY t ADD CONSTRAINT name def; -> CONSTRAINT name def."""
    m = re.fullmatch(r"ALTER TABLE ONLY \S+\n    ADD (CONSTRAINT .*);", sql, re.S)
    if not m:
        raise SystemExit(f"FAIL  a key not written as pg_dump writes one: {sql[:200]}")
    return m.group(1)


def owned(sql):
    """The statement without its ALTER ... OWNER TO line, and the owner it named."""
    m = re.search(r"^ALTER (?:TABLE|FUNCTION|SCHEMA) .* OWNER TO (\S+);$", sql, re.M)
    return (sql[:m.start()] + sql[m.end():]).strip("\n"), (m.group(1) if m else None)


def table_file(path):
    """A table's file rewritten as its definition: made as its owner, every key inline, no ALTER but row security."""
    parts = old_parts(path)
    kinds = {k for k, _, _, _ in parts}
    unknown = kinds - {"TABLE", "COMMENT", "TABLE DATA", "CONSTRAINT", "FK CONSTRAINT", "INDEX", "TRIGGER", "ROW SECURITY", "POLICY", "ACL"}
    if unknown:
        raise SystemExit(f"FAIL  {path}: parts of a kind the rebuild does not know: {unknown}")
    table = [p for p in parts if p[0] == "TABLE"]
    if len(table) != 1:
        raise SystemExit(f"FAIL  {path}: {len(table)} TABLE parts")
    create, owner = owned(table[0][3])
    keys = [inline(s) for k, _, _, s in parts if k == "CONSTRAINT"] + [inline(s) for k, _, _, s in parts if k == "FK CONSTRAINT"]
    if keys:
        if not create.endswith("\n);"):
            raise SystemExit(f"FAIL  {path}: CREATE TABLE not ended as pg_dump ends it")
        create = create[:-3] + ",\n" + ",\n".join(f"    {k}" for k in keys) + "\n);"
    own = [s for k, n, _, s in parts if k == "COMMENT" and (n.startswith("TABLE ") or n.startswith("COLUMN "))]
    other_comments = [s for k, n, _, s in parts if k == "COMMENT" and not (n.startswith("TABLE ") or n.startswith("COLUMN "))]

    def of(kind):
        return [s for k, _, _, s in parts if k == kind]

    schema = os.path.basename(os.path.dirname(os.path.dirname(path)))
    out = [f"-- {schema}.{table[0][1]}: the table whole, made as its owner, every key inline; no ALTER but row security, which",
           "-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)",
           f"SET ROLE {owner};", "", create, ""]
    for group in (own, of("TABLE DATA"), of("INDEX"), of("TRIGGER"), of("ROW SECURITY"), of("POLICY"), other_comments, of("ACL")):
        if group:
            out += ["\n\n".join(group), ""]
    out += ["RESET ROLE;", ""]
    return "\n".join(out)


def plain_file(path, kinds):
    """A schema's, an extension's or a function's file as its definition, made as its owner."""
    parts = old_parts(path)
    unknown = {k for k, _, _, _ in parts} - set(kinds)
    if unknown:
        raise SystemExit(f"FAIL  {path}: parts of a kind the rebuild does not know: {unknown}")
    body, owner = [], None
    for k, n, o, s in parts:
        if k in ("FUNCTION", "SCHEMA"):
            s, owner = owned(s)
            if k == "SCHEMA":
                s = re.sub(r"^CREATE SCHEMA (\S+);$", rf"CREATE SCHEMA \1 AUTHORIZATION {owner};", s, flags=re.M)
                owner = None  # a schema is made by the installer, given to its owner in the statement
        body.append(s)
    head = [f"SET ROLE {owner};", ""] if owner else []
    tail = ["", "RESET ROLE;"] if owner else []
    return "\n".join(head + ["\n\n".join(body)] + tail) + "\n"


def order_tables(listed, refs):
    """The table files in an order where each comes after every table it references; ties kept in the listed order."""
    tables = [f for f in listed if "/tables/" in f]
    name = {f: f"{f.split('/')[0]}.{os.path.basename(f)[:-4]}" for f in tables}
    by_name = {v: k for k, v in name.items()}
    done, out = set(), []
    while len(out) < len(tables):
        ready = [f for f in tables if f not in done and all(by_name.get(r) in done for r in refs.get(name[f], ()) if r in by_name)]
        if not ready:
            raise SystemExit("FAIL  the tables' references go round: no order makes every key inline")
        out.append(ready[0])
        done.add(ready[0])
    return out


LOAD_ORDER_HEAD = ("# the files of the schema's source, each run whole, in this order, in one transaction (tools/sf/source_loader.py):\n"
                   "# schemas, extensions, functions, then the tables, each after every table it references, so every key is\n"
                   "# written inline in its CREATE TABLE; kept by tools/local/schema_load_order_update.py\n")


def roles_file(text):
    """CREATE ROLE x; ALTER ROLE x WITH ...; -> CREATE ROLE x WITH ...;"""
    out = re.sub(r"^CREATE ROLE (\S+);\nALTER ROLE \1 WITH (.*);$", r"CREATE ROLE \1 WITH \2;", text, flags=re.M)
    if "ALTER ROLE" in out:
        raise SystemExit("FAIL  schema/schema_forge_roles.sql: an ALTER ROLE not paired with its CREATE ROLE")
    return out.replace("(read by tools/sf/source_loader.py)", "(read by tools/sf/source_loader.py), each made whole in one statement")


def database_file(text):
    out = re.sub(r"^CREATE DATABASE schema_forge WITH (.*);\nALTER DATABASE schema_forge OWNER TO (\S+);$",
                 r"CREATE DATABASE schema_forge WITH OWNER = \2 \1;", text, flags=re.M)
    if "ALTER DATABASE" in out:
        raise SystemExit("FAIL  schema/schema_forge_database.sql: an ALTER DATABASE the rebuild does not know")
    return out


def write(refs):
    listed = source_loader.files()
    tables = order_tables(listed, refs)
    first = [f for f in listed if f.endswith("/schema.sql")]
    extensions = [f for f in listed if f.startswith("extensions/") and not f.endswith("/schema.sql")]
    functions = [f for f in listed if "/functions/" in f]
    order = first + extensions + functions + tables
    if sorted(order) != sorted(listed):
        raise SystemExit(f"FAIL  files the rebuild does not place: {sorted(set(listed) - set(order))}")
    new = {}
    for f in order:
        path = os.path.join(source_loader.SCHEMA, f)
        if f in tables:
            new[f] = table_file(path)
        elif f in functions:
            new[f] = plain_file(path, ("FUNCTION", "COMMENT", "ACL"))
        else:
            new[f] = plain_file(path, ("SCHEMA", "EXTENSION", "COMMENT", "ACL"))
    roles = roles_file(open(os.path.join(source_loader.SCHEMA, "schema_forge_roles.sql"), encoding="utf-8").read())
    database = database_file(open(os.path.join(source_loader.SCHEMA, "schema_forge_database.sql"), encoding="utf-8").read())
    left = [f for f, t in new.items() for line in t.splitlines() if line.startswith("ALTER") and "ENABLE ROW LEVEL SECURITY" not in line]
    if left:
        raise SystemExit(f"FAIL  ALTERs left after the rebuild, in {sorted(set(left))[:5]}")
    for f, t in new.items():
        with open(os.path.join(source_loader.SCHEMA, f), "w", encoding="utf-8") as out:
            out.write(t)
    with open(os.path.join(source_loader.SCHEMA, "schema_forge_roles.sql"), "w", encoding="utf-8") as out:
        out.write(roles)
    with open(os.path.join(source_loader.SCHEMA, "schema_forge_database.sql"), "w", encoding="utf-8") as out:
        out.write(database)
    with open(os.path.join(source_loader.SCHEMA, "schema_load_order.txt"), "w", encoding="utf-8") as out:
        out.write(LOAD_ORDER_HEAD + "\n".join(order) + "\n")
    print(f"pass  rewritten: {len(new)} files ({len(tables)} tables in reference order), the roles, the database, the load order; "
          "next: the source installed and compared with the lock")
    return 0


def tidy():
    """--tidy, on files already rewritten: pg_dump's footer and a COPY with no rows taken out; nothing else changes."""
    changed = 0
    for f in source_loader.files():
        path = os.path.join(source_loader.SCHEMA, f)
        text = open(path, encoding="utf-8").read()
        new = re.sub(r"\n*--\n-- PostgreSQL database dump complete\n--\n", "\n", text)
        new = re.sub(r"^COPY [^\n]* FROM stdin;\n\\\.\n\n", "", new, flags=re.M)
        new = re.sub(r"\n{3,}", "\n\n", new)
        if new != text:
            with open(path, "w", encoding="utf-8") as out:
                out.write(new)
            changed += 1
    print(f"pass  tidied: {changed} files")
    return 0


def main():
    if "--tidy" in sys.argv[1:]:
        return tidy()
    if not {"--plan", "--write"} & set(sys.argv[1:]):
        print(__doc__)
        return 1
    with Store("sf-source-rebuild") as store:
        source_loader.install_all(store)
        edges = [l.split("|") for l in store.sql(EDGES)[1].splitlines() if l]
        nodes = set(store.sql(TABLES)[1].split())
    refs = {}
    for a, b in edges:
        refs.setdefault(a, set()).add(b)
    found = cycles(nodes, refs)
    if "--write" in sys.argv[1:]:
        if found:
            raise SystemExit("FAIL  cycles of references: run --plan")
        return write(refs)
    print(f"  {len(nodes)} tables, {len(edges)} references between two tables (a table's references to itself are written inline with it)")
    print(f"  {len(found)} cycles of references: each has no order that writes every key inline")
    for g in found:
        print(f"    {' <-> '.join(g)}")
        for a in g:
            for b in sorted(refs.get(a, ())):
                if b in g:
                    print(f"        {a} references {b}")
    print(f"{'pass' if not found else 'FAIL'}  the plan: {'every table can be made with its keys inline' if not found else 'decide each cycle first'}")
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main())
