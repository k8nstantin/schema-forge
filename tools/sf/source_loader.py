"""The schema's source loaded into a server, the same for the installer and every container proof: the roles
(schema/schema_forge_roles.sql, each service account given the password the caller makes), what the install changes outside
schema_forge (schema/server_changes.sql), the database schema_forge (schema/schema_forge_database.sql), then every file schema/schema_load_order.txt
lists, in one transaction, in PostgreSQL's own phases across all of them, so a file is edited alone and never its
neighbours or the manifest: schemas and extensions; functions; tables; the rows the install writes; keys and indexes;
foreign keys; triggers, row security and policies; grants. No plug steps, no versions: the source is the schema as it
is (decision no-migrations-ever)."""
import glob
import os
import re

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SCHEMA = os.path.join(ROOT, "schema")
HEADER = re.compile(r"^-- (?:Data for )?Name: (.+?); Type: (.+?); Schema: (.+?); Owner: (.*)$")
# the phase of each kind of part, as pg_dump orders a whole database
PHASES = {"SCHEMA": 1, "EXTENSION": 1, "FUNCTION": 2, "TABLE": 3, "TABLE DATA": 4, "CONSTRAINT": 5, "INDEX": 5,
          "FK CONSTRAINT": 6, "TRIGGER": 7, "ROW SECURITY": 7, "POLICY": 7, "ACL": 8}


def roles():
    """[(role, logs_in)] in the order schema/schema_forge_roles.sql makes them."""
    out = []
    for line in open(os.path.join(SCHEMA, "schema_forge_roles.sql"), encoding="utf-8"):
        m = re.match(r"^ALTER ROLE (\S+) WITH .*?\b(NOLOGIN|LOGIN)\b", line)
        if m:
            out.append((m.group(1), m.group(2) == "LOGIN"))
    return out


def services():
    return [r for r, login in roles() if login]


def roles_sql(passwords=None):
    """schema/schema_forge_roles.sql, each service account given its password when passwords names it (a container proof's sign in
    with none)."""
    text = open(os.path.join(SCHEMA, "schema_forge_roles.sql"), encoding="utf-8").read()
    return text + "".join(f"ALTER ROLE {r} PASSWORD '{p}';\n" for r, p in (passwords or {}).items())


def server_sql():
    return open(os.path.join(SCHEMA, "server_changes.sql"), encoding="utf-8").read()


def parts(path):
    """[(header, sql)] of one source file, in its order."""
    lines = open(os.path.join(SCHEMA, path), encoding="utf-8").read().splitlines()
    out, head, body, i = [], None, [], 0
    while i < len(lines):
        if lines[i] == "--" and i + 2 < len(lines) and HEADER.match(lines[i + 1]) and lines[i + 2] == "--":
            if head:
                out.append((head, "\n".join(body).strip("\n")))
            head, body = lines[i + 1], []
            i += 3
            continue
        body.append(lines[i])
        i += 1
    if head:
        out.append((head, "\n".join(body).strip("\n")))
    return out


def phase(header):
    name, kind = HEADER.match(header).group(1), HEADER.match(header).group(2)
    if kind == "COMMENT":  # a comment loads with what it is on
        first = name.split(" ", 1)[0]
        return {"SCHEMA": 1, "EXTENSION": 1, "FUNCTION": 2, "TABLE": 3, "COLUMN": 3}.get(first, 8)
    if kind not in PHASES:
        raise SystemExit(f"FAIL  a part of a kind the loader has no phase for: {header}")
    return PHASES[kind]


def files():
    """The files schema/schema_load_order.txt lists, in its order; refuses a listed file that is missing, and a file of a
    schema's folder the manifest does not list."""
    listed = [l.strip() for l in open(os.path.join(SCHEMA, "schema_load_order.txt"), encoding="utf-8") if l.strip() and not l.startswith("#")]
    missing = [f for f in listed if not os.path.exists(os.path.join(SCHEMA, f))]
    if missing:
        raise SystemExit(f"FAIL  schema/schema_load_order.txt lists files that are not there: {', '.join(missing)}")
    held = sorted(os.path.relpath(f, SCHEMA) for f in glob.glob(os.path.join(SCHEMA, "*", "**", "*.sql"), recursive=True)
                  if not os.path.relpath(f, SCHEMA).startswith("dump/"))
    unlisted = [f for f in held if f not in listed]
    if unlisted:
        raise SystemExit(f"FAIL  files of the source schema/schema_load_order.txt does not list: {', '.join(unlisted)}")
    return listed


def manifest():
    """[(file, header, sql)] of every file, in load order: by phase, then the manifest's file order, then the file's."""
    every = [(f, h, s) for f in files() for h, s in parts(f)]
    return [x for _, _, x in sorted((phase(h), i, (f, h, s)) for i, (f, h, s) in enumerate(every))]


def plugin(namespace):
    """A plugin as the source declares it: its row of cortex.plugins (schema/cortex/tables/plugins.sql) and the tables
    of its folder (schema/<namespace>/tables)."""
    text = open(os.path.join(SCHEMA, "cortex", "tables", "plugins.sql"), encoding="utf-8").read()
    m = re.search(r"^COPY cortex\.plugins \((.*?)\) FROM stdin;\n(.*?)^\\\.$", text, re.M | re.S)
    cols = [c.strip() for c in m.group(1).split(",")]
    rows = [dict(zip(cols, line.split("\t"))) for line in m.group(2).splitlines() if line]
    row = next(r for r in rows if r["namespace"] == namespace)
    folder = os.path.join(SCHEMA, namespace, "tables")
    return {"id": row["id"], "kind": row["kind"], "namespace": namespace, "name": row["name"], "logged": row.get("logged", "t") == "t",
            "tables": sorted(f[:-4] for f in os.listdir(folder) if f.endswith(".sql")) if os.path.isdir(folder) else []}


def database_sql():
    """CREATE DATABASE schema_forge and its owner, run in the server's postgres database."""
    return open(os.path.join(SCHEMA, "schema_forge_database.sql"), encoding="utf-8").read()


def schema_sql():
    """Every file's parts, run inside schema_forge, in one transaction: pg_dump's session settings first."""
    session = ("SET client_encoding = 'UTF8'; SET standard_conforming_strings = on; SELECT pg_catalog.set_config('search_path', '', false);\n"
               "SET check_function_bodies = false; SET xmloption = content; SET client_min_messages = warning; SET row_security = off;\n")
    return "BEGIN;\n" + session + "\n\n".join(s for _, _, s in manifest()) + "\nCOMMIT;\n"


def install_all(store, passwords=None):
    """The whole schema_forge into a server whose superuser runs store.sql: roles, server, database, schema. passwords
    maps a service account to its password (a real install); without, they sign in with none (a container proof)."""
    store.sql(roles_sql(passwords), db="postgres")
    store.sql(server_sql(), db="postgres")
    store.sql(database_sql(), db="postgres")
    store.sql(schema_sql())
    return [r for r, _ in roles()]
