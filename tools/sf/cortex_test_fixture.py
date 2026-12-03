"""What the cortex tools test on: the whole schema installed from the source in a fresh store (tools/sf/source_loader.py),
its real MySQL engine (engine_mysql) among it, and a second engine plugged in beside it, a test PostgreSQL with one
table of its own, so the tools can prove what one engine's account may and may not do to another's; and helpers to work
as an account inside a turn, as the app and the agent do."""
import json

from sf.source_loader import install_all
from sf.store_container import Store

# the test engine beside the real one: its versions, flavors and kinds
POSTGRESQL = {"name": "PostgreSQL", "versions": ["15", "16", "17", "18"], "flavors": {"postgresql": ("PostgreSQL", {}), "alloydb": ("AlloyDB", {})},
              "kinds": [("table", "Table", True, None), ("view", "View", True, None), ("function", "Function", False, None), ("sequence", "Sequence", False, None)]}
# a row of engine_mysql.tables the tools write: the real table's columns that take no default
MYSQL_TABLE = "engine, \"collation\""
MYSQL_TABLE_VALUES = "'InnoDB', 'utf8mb4_0900_ai_ci'"


def plug(store, plugin, ns, name, tables, seeds, password=None, kind="engine"):
    """A test plugin plugged in by the cortex's own plug-in functions (the store's cortex.open_to, plug_in and
    fit_plugin), each as its role: its two roles and namespace; its row; its tables as its owner; its seeds and plug_in
    as cortex_owner; fit_plugin as its owner."""
    owner, service = f"{ns}_owner", f"{ns}_service"
    login = f"LOGIN PASSWORD '{password}'" if password else "LOGIN"
    store.sql(f"CREATE ROLE {owner} NOLOGIN; CREATE ROLE {service} {login}; GRANT CONNECT ON DATABASE schema_forge TO {service};"
              f"CREATE SCHEMA {ns} AUTHORIZATION {owner};")
    store.sql(as_role("cortex_owner", f"INSERT INTO cortex.plugins (id, kind, namespace, name) VALUES ('{plugin}', '{kind}', '{ns}', '{name}');"
                                      f"SELECT cortex.open_to('{plugin}');"))
    store.sql(as_role(owner, "\n".join(sql for _, sql in tables) + f"\nGRANT USAGE ON SCHEMA {ns} TO cortex_owner;"))
    store.sql(as_role("cortex_owner", "\n".join(sql for _, sql in seeds) + f"\nSELECT cortex.plug_in('{plugin}');"))
    store.sql(as_role(owner, f"SELECT cortex.fit_plugin('{plugin}');"))


def plug_postgresql(store):
    """The test PostgreSQL engine with one table of its own (tables, extending cortex.objects)."""
    e, ns = POSTGRESQL, "engine_postgresql"
    table = (f"{ns}.tables", f"""CREATE TABLE {ns}.tables (
        id      UUID NOT NULL PRIMARY KEY,
        design  UUID NOT NULL REFERENCES cortex.designs (id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
        note    TEXT,
        UNIQUE (design, id),
        FOREIGN KEY (design, id) REFERENCES cortex.objects (design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED);""")
    rows = ["INSERT INTO cortex.engines (id, plugin, name) VALUES ('postgresql', 'postgresql', 'PostgreSQL');",
            "INSERT INTO cortex.plugin_tables (plugin, name, extends, comment) VALUES ('postgresql', 'tables', 'objects', 'a test table of the engine');"]
    rows += [f"INSERT INTO cortex.engine_versions (id, engine, version, name, position) VALUES ('postgresql/{v}', 'postgresql', '{v}', 'PostgreSQL {v}', {i + 1});"
             for i, v in enumerate(e["versions"])]
    rows += [f"INSERT INTO cortex.engine_flavors (id, engine, flavor, name, refuses) VALUES ('postgresql/{f}', 'postgresql', '{f}', '{n}', '{json.dumps(r)}');"
             for f, (n, r) in e["flavors"].items()]
    rows += [f"INSERT INTO cortex.object_kinds (id, engine, kind, name, has_columns, position, since) VALUES ('postgresql/{k}', 'postgresql', '{k}', '{n}', "
             f"{str(c).lower()}, {i + 1}, {repr(s) if s else 'NULL'});" for i, (k, n, c, s) in enumerate(e["kinds"])]
    plug(store, "postgresql", ns, e["name"], [table], [("postgresql seeds", "\n".join(rows))])


def installed(name):
    """A store with the whole schema installed from the source and the test PostgreSQL engine plugged in beside MySQL."""
    store = Store(name).__enter__()
    try:
        install_all(store)
        plug_postgresql(store)
    except BaseException:
        store.__exit__(None, None, None)
        raise
    return store


def as_role(role, body):
    """A transaction as an account: the body's SQL between BEGIN and COMMIT."""
    return f"BEGIN;\nSET ROLE {role};\n{body}\nCOMMIT;\n"


def new_design(store, name, engine, version, flavor, role="cortex_service"):
    """A design and its main branch, made as the app makes them; returns (design, branch)."""
    out = store.sql(as_role(role, f"""
        INSERT INTO cortex.designs (name, engine, engine_version, flavor) VALUES ('{name}', '{engine}', '{version}', '{flavor}') RETURNING id;
        INSERT INTO cortex.branches (design, name) SELECT id, 'main' FROM cortex.designs WHERE name = '{name}' RETURNING id;"""))[1].split()
    return out[0], out[1]


def in_turn(design, branch, body, kind="edit", author="tool", parent=None, op_kind="edit", role="cortex_service", before=""):
    """SQL that opens a turn and one operation, sets the session's operation, runs the body, and commits the turn;
    it prints the turn's id first. before: statements run first in the same transaction (a new design and its branch,
    so a failed import leaves no design behind)."""
    par = f"'{parent}'" if parent else "NULL"
    return as_role(role, f"""{before}
        WITH t AS (INSERT INTO cortex.turns (design, branch, parent, kind, author) VALUES ('{design}', '{branch}', {par}, '{kind}', '{author}') RETURNING id)
        SELECT set_config('sf.turn', id::text, true) FROM t;
        SELECT current_setting('sf.turn');
        WITH o AS (INSERT INTO cortex.operations (design, turn, position, kind, summary)
                   VALUES ('{design}', current_setting('sf.turn')::uuid, 1, '{op_kind}', '{op_kind} by {author}') RETURNING id)
        SELECT set_config('schema_forge.operation', id::text, true) FROM o;
        {body}
        UPDATE cortex.turns SET state = 'committed', ended_at = now() WHERE id = current_setting('sf.turn')::uuid;""")


def plugin_turn(store, design, branch, body, plugin_role, op_kind="import", check=True):
    """The real way a plugin works: the app opens a turn; the plugin, as its own service account, adds its operation
    to it and writes under it; the app commits the turn. Returns the plugin's (exit, stdout, stderr); the turn is
    committed when the plugin's work went in, rejected when it did not."""
    t = store.sql(as_role("cortex_service", f"INSERT INTO cortex.turns (design, branch, kind, author) VALUES ('{design}', '{branch}', '{op_kind}', 'app') RETURNING id;"))[1].split()[0]
    r = store.sql(as_role(plugin_role, f"""
        WITH o AS (INSERT INTO cortex.operations (design, turn, position, kind, summary)
                   VALUES ('{design}', '{t}', 1, '{op_kind}', '{op_kind} by {plugin_role}') RETURNING id)
        SELECT set_config('schema_forge.operation', id::text, true) FROM o;
        {body}"""), check=check)
    state = "'committed', ended_at = now()" if r[0] == 0 else "'rejected', ended_at = now()"
    store.sql(as_role("cortex_service", f"UPDATE cortex.turns SET state = {state} WHERE id = '{t}';"))
    return r


def turn_id(output):
    """The turn's id from in_turn's output: the first line that is a UUID."""
    for line in output.split():
        if len(line) == 36 and line.count("-") == 4:
            return line
    raise ValueError(f"no turn id in {output!r}")
