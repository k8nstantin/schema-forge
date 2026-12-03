"""The install SQL of an owner's folder (the cortex, a plugin): its namespace, its tables in owner.toml's order with
every table's and column's comment in the database, its functions, and its plug-in. Comments are read from the files:
a table's from its first line (-- ns.table: what it holds.), a column's from its line's trailing -- comment."""
import hashlib
import os
import re
import tomllib

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
ROLES = ("cortex_owner", "cortex_service", "cortex_agent", "cortex_reader")


def owner(folder):
    return tomllib.load(open(os.path.join(ROOT, folder, "owner.toml"), "rb"))


def q(s):
    return "'" + s.replace("'", "''") + "'"


def comments(ns, table, text):
    """COMMENT ON statements for a table file: its first line, then every column line's trailing comment."""
    head = re.match(r"^--\s*" + re.escape(f"{ns}.{table}") + r":\s*(.+?)\s*$", text.splitlines()[0])
    if not head:
        raise SystemExit(f"{ns}.{table}: the first line must be '-- {ns}.{table}: what it holds.'")
    out = [f"COMMENT ON TABLE {ns}.{table} IS {q(head.group(1))};"]
    body = text[text.index("("):]
    for line in body.splitlines():
        # a column's type is a built-in in capitals (UUID, TEXT) or an extension's, schema-qualified (extensions.vector)
        m = re.match(r'^\s+("?[a-z_][a-z0-9_]*"?)\s+(?:[A-Z]|[a-z_]+\.[a-z_]).*?--\s*(.+?)\s*$', line)
        if m and m.group(1).upper() not in ("UNIQUE", "CHECK", "FOREIGN", "PRIMARY", "CONSTRAINT"):
            out.append(f"COMMENT ON COLUMN {ns}.{table}.{m.group(1)} IS {q(m.group(2))};")
    return out


def install_sql(folder):
    """(label, SQL) parts installing one owner's folder, in order."""
    o = owner(folder)
    ns = o["namespace"]
    parts = [(f"{folder}/owner.toml", f"CREATE SCHEMA {ns};")]
    for t in o["tables"]:
        path = f"{folder}/{t}.sql"
        text = open(os.path.join(ROOT, path), encoding="utf-8").read()
        parts.append((path, text))
        parts.append((path + " comments", "\n".join(comments(ns, t, text))))
    for f in o.get("functions", []):
        path = f"{folder}/functions/{f}.sql"
        parts.append((path, open(os.path.join(ROOT, path), encoding="utf-8").read()))
    return o, parts


def migrations(folder):
    """An owner's migrations, each a later version than its table files' 1: (version, path, SQL, SHA-256 of the file),
    in version order, from <folder>/migrations/<version>_<what>.sql; refuses a gap, a repeat, or a newest version that
    is not owner.toml's."""
    d = os.path.join(ROOT, folder, "migrations")
    found = []
    for f in sorted(os.listdir(d)) if os.path.isdir(d) else []:
        m = re.fullmatch(r"(\d+)_[a-z0-9_]+\.sql", f)
        if not m:
            raise SystemExit(f"{folder}/migrations/{f}: a migration is named <version>_<what>.sql")
        raw = open(os.path.join(d, f), "rb").read()
        found.append((int(m.group(1)), f"{folder}/migrations/{f}", raw.decode("utf-8"), hashlib.sha256(raw).hexdigest()))
    found.sort()
    if [v for v, *_ in found] != list(range(2, len(found) + 2)):
        raise SystemExit(f"{folder}/migrations: versions must run 2, 3, ... with no gap or repeat; found {[v for v, *_ in found]}")
    if (found[-1][0] if found else 1) != owner(folder)["version"]:
        raise SystemExit(f"{folder}: owner.toml says version {owner(folder)['version']}, its newest migration is {found[-1][0] if found else 1}")
    return found


def migration_parts(folder, plugin, after):
    """(label, SQL) parts applying every migration of an owner newer than after, two parts each: its file, run as the
    owner of the namespace it changes (cortex_owner for the cortex, <namespace>_owner for a plugin); then its record,
    run as cortex_owner, which owns cortex.schema_migrations and cortex.plugins: the migration with its checksum, its
    version made the plugin's, and the cortex version its card says it requires, so an upgraded store's row is a fresh
    one's, which plug writes from the card. Both parts set their role themselves, so the cortex's install, a fresh
    plug and an upgrade run them alike, as the superuser or as cortex_owner, in one transaction a migration."""
    card = owner(folder)
    role = f"{card['namespace']}_owner"
    requires = f", requires_cortex = {card['requires_cortex']}" if "requires_cortex" in card else ""
    parts = []
    for version, path, sql, checksum in migrations(folder):
        if version > after:
            parts.append((path, f"SET ROLE {role};\n{sql}"))
            parts.append((f"{path} recorded", "SET ROLE cortex_owner;\n"
                                              f"INSERT INTO cortex.schema_migrations (plugin, version, checksum) VALUES ('{plugin}', {version}, '{checksum}');\n"
                                              f"UPDATE cortex.plugins SET version = {version}{requires} WHERE id = '{plugin}';"))
    return parts


# the database itself, the same in the installer and in every container proof (tools/sf/store_container.py), so a
# proof's store is the installed one to the database's own grants: run in postgres, then inside schema_forge
DATABASE_SQL = ("CREATE DATABASE schema_forge OWNER cortex_owner; REVOKE ALL ON DATABASE schema_forge FROM PUBLIC; "
                "GRANT CONNECT ON DATABASE schema_forge TO cortex_service, cortex_agent, cortex_reader; "
                # the service accounts reach schema_forge alone: the default databases are closed to PUBLIC
                "REVOKE CONNECT ON DATABASE postgres, template1 FROM PUBLIC;")
IN_DATABASE_SQL = "REVOKE ALL ON SCHEMA public FROM PUBLIC; REVOKE TEMPORARY ON DATABASE schema_forge FROM PUBLIC; GRANT CREATE ON DATABASE schema_forge TO cortex_owner;"


def cortex_sql():
    """The whole cortex install, run as cortex_owner in the one database schema_forge: its version-1 tables and
    functions, its own row among the plugins, its plug-in (grants, history, the fence), then every migration in order.
    A fresh store and an upgraded one take the same path, so they are the same (decision upgrade-by-migration). An
    earlier release's store is never built from these files: the upgrade's proof installs it with that release's own
    commit (rule container-before-prod)."""
    _, parts = install_sql("schema/cortex")
    parts.append(("schema/cortex/owner.toml plugin",
                  "INSERT INTO cortex.plugins (id, kind, namespace, name, version, requires_cortex) "
                  "VALUES ('cortex', 'core', 'cortex', 'SchemaForge cortex', 1, 1);\n"
                  "INSERT INTO cortex.schema_migrations (plugin, version) VALUES ('cortex', 1);\n"
                  "SELECT cortex.plug_in('cortex');"))
    parts += migration_parts("schema/cortex", "cortex", 1)
    return parts


def script(parts, role="cortex_owner"):
    """One psql script of the parts, in one transaction, as the role, each part labelled so a failure names its file."""
    return f"BEGIN;\nSET ROLE {role};\n" + "".join(f"\\echo @@ {label}\n{sql}\n" for label, sql in parts) + "COMMIT;\n"
