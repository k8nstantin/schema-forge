"""The schema's source loaded into a server, the same for the installer and every container proof: the roles
(schema/schema_forge_roles.sql, each made whole by one CREATE ROLE, a service account given in it the password the
caller makes), the database schema_forge (schema/schema_forge_database.sql), then every file
schema/schema_load_order.txt lists, each run whole, in its order, in one transaction: schemas, extensions, functions,
then the tables, each after every table it references, so every key is written inline in its CREATE TABLE. Every
file is a definition: no ALTER but ENABLE ROW LEVEL SECURITY, which CREATE TABLE cannot do; the loader refuses any
other. No plug steps, no versions: every deployment drops and recreates the schema from it (decision
no-migrations-ever)."""
import glob
import os
import re

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SCHEMA = os.path.join(ROOT, "schema")
# the one ALTER a definition may hold: CREATE TABLE cannot turn row security on
ALLOWED_ALTER = re.compile(r"^ALTER TABLE \S+ ENABLE ROW LEVEL SECURITY;$")


def roles():
    """[(role, logs_in)] in the order schema/schema_forge_roles.sql makes them."""
    out = []
    for line in open(os.path.join(SCHEMA, "schema_forge_roles.sql"), encoding="utf-8"):
        m = re.match(r"^CREATE ROLE (\S+) WITH .*?\b(NOLOGIN|LOGIN)\b", line)
        if m:
            out.append((m.group(1), m.group(2) == "LOGIN"))
    return out


def services():
    return [r for r, login in roles() if login]


def roles_sql(passwords=None):
    """schema/schema_forge_roles.sql, a service account given its password in its own CREATE ROLE when passwords names
    it (a container proof's sign in with none)."""
    text = open(os.path.join(SCHEMA, "schema_forge_roles.sql"), encoding="utf-8").read()
    for r, p in (passwords or {}).items():
        text, n = re.subn(rf"^(CREATE ROLE {re.escape(r)} WITH [^;\n]*);$", rf"\1 PASSWORD '{p}';", text, flags=re.M)
        if n != 1:
            raise SystemExit(f"FAIL  schema/schema_forge_roles.sql makes no role {r} to give a password")
    return text


def alters(text):
    """The ALTER statements a file holds but the one a definition may."""
    return [l for l in text.splitlines() if l.lstrip().upper().startswith("ALTER ") and not ALLOWED_ALTER.match(l.strip())]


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
    """[(file, sql)] of every file, in load order, each whole; refuses a file with an ALTER but row security's, and the
    roles' or the database's file with any ALTER."""
    out, found = [], []
    for f in files():
        text = open(os.path.join(SCHEMA, f), encoding="utf-8").read()
        found += [f"{f}: {a.strip()[:120]}" for a in alters(text)]
        out.append((f, text))
    for f in ("schema_forge_roles.sql", "schema_forge_database.sql"):
        found += [f"{f}: {a.strip()[:120]}" for a in open(os.path.join(SCHEMA, f), encoding="utf-8") if a.lstrip().upper().startswith("ALTER ")]
    if found:
        raise SystemExit("FAIL  the source is definitions, no ALTER but row security's:\n  " + "\n  ".join(found[:20]))
    return out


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
    """Every file, whole, in load order, run inside schema_forge in one transaction: pg_dump's session settings first."""
    session = ("SET client_encoding = 'UTF8'; SET standard_conforming_strings = on; SELECT pg_catalog.set_config('search_path', '', false);\n"
               "SET check_function_bodies = false; SET xmloption = content; SET client_min_messages = warning; SET row_security = off;\n")
    return "BEGIN;\n" + session + "\n".join(f"\\echo @@ {f}\n{s}" for f, s in manifest()) + "\nCOMMIT;\n"


def install_all(store, passwords=None):
    """The whole schema_forge into a server whose superuser runs store.sql: roles, database, schema; nothing else of the server (its default databases never touched). passwords
    maps a service account to its password (a real install); without, they sign in with none (a container proof)."""
    store.sql(roles_sql(passwords), db="postgres")
    store.sql(database_sql(), db="postgres")
    store.sql(schema_sql())
    return [r for r, _ in roles()]
