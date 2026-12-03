"""Plugging a plugin into schema_forge, the five steps of schema/cortex/functions/plug_in.sql, each as the role it
belongs to: the same here, in the tests, and in tools/local/plug_in.py.

  1. the superuser makes <ns>_owner (no login) and <ns>_service (login), and the schema, owned by <ns>_owner
  2. cortex_owner adds its row to cortex.plugins and opens the cortex to its owner (cortex.open_to)
  3. <ns>_owner makes its tables and functions, and lets cortex_owner see its namespace (USAGE), to check it
  4. cortex_owner loads its seeds (engine, versions, flavors, kinds, plugin_tables), then cortex.plug_in
  5. <ns>_owner runs cortex.fit_plugin: its grants, history and fence"""
import os
import tomllib

from sf.owner_install_sql import ROOT, comments, script


def package(folder):
    """A plugin's package (an engine's engines/<engine>, its tables under schema/; a feature's schema/<id>, its tables at
    its top, as the cortex's are): its card, its tables (each with its comments in the database) and functions as its
    owner makes them, and its seeds as cortex_owner loads them."""
    card = tomllib.load(open(os.path.join(ROOT, folder, "owner.toml"), "rb"))
    ns, tables = card["namespace"], []
    where = f"{folder}/schema" if os.path.isdir(os.path.join(ROOT, folder, "schema")) else folder
    for t in card["tables"]:
        path = f"{where}/{t}.sql"
        text = open(os.path.join(ROOT, path), encoding="utf-8").read()
        tables += [(path, text), (path + " comments", "\n".join(comments(ns, t, text)))]
    for f in card.get("functions", []):
        path = f"{where}/functions/{f}.sql"
        tables.append((path, open(os.path.join(ROOT, path), encoding="utf-8").read()))
    seeds = [(f"{folder}/seeds/{s}.sql", open(os.path.join(ROOT, folder, "seeds", f"{s}.sql"), encoding="utf-8").read()) for s in card.get("seeds", [])]
    return card, tables, seeds


def plug_folder(store, folder, password=None):
    """Plugs the plugin of a package folder into the store: the five steps at version 1, its table files, whatever the
    card says; then every migration of the folder after version 1, each in a transaction of its own, its file as the
    plugin's owner and its record as cortex_owner (owner_install_sql.migration_parts), as an upgrade runs them. A fresh
    store and an upgraded one take the same path (decision upgrade-by-migration). Returns its card."""
    from sf.owner_install_sql import migration_parts
    card, tables, seeds = package(folder)
    plug(store, card["id"], card["kind"], card["namespace"], card["name"], 1, card["requires_cortex"], tables, seeds, password,
         logged=card.get("logged", True), extensions=card.get("extensions", []))
    parts = migration_parts(folder, card["id"], 1)
    for i in range(0, len(parts), 2):
        store.sql(script(parts[i:i + 2]))
    return card


def engine_folders():
    """Every engine package of the repository (engines/<engine> with its card), in name order."""
    root = os.path.join(ROOT, "engines")
    return sorted(f"engines/{d}" for d in os.listdir(root) if os.path.exists(os.path.join(root, d, "owner.toml"))) if os.path.isdir(root) else []


def feature_folders():
    """Every feature package of the repository (schema/<id> with a card of kind feature: ui), in name order."""
    root = os.path.join(ROOT, "schema")
    out = []
    for d in sorted(os.listdir(root)):
        card = os.path.join(root, d, "owner.toml")
        if os.path.exists(card) and tomllib.load(open(card, "rb"))["kind"] == "feature":
            out.append(f"schema/{d}")
    return out


def plugin_folders():
    """Every plugin package, in the order they are plugged in: the features, then the engines."""
    return feature_folders() + engine_folders()


def install_all(store, passwords=None):
    """The whole schema_forge, as the installer makes it: the cortex with every migration, then every feature and every
    engine package plugged in. passwords maps a plugin's service account to its password (a real install); without,
    the accounts sign in with none (a test container). Returns the cards of the plugins plugged in."""
    from sf.owner_install_sql import cortex_sql
    store.sql(script(cortex_sql()))
    cards = []
    for folder in plugin_folders():
        card, _, _ = package(folder)
        cards.append(plug_folder(store, folder, (passwords or {}).get(f"{card['namespace']}_service")))
    return cards


def ensure_extensions(store, extensions):
    """The schema extensions and the extensions in it, as every install and upgrade leaves them, whoever runs them:
    owned by cortex_owner, never by the superuser who ran the install (the owner's dba, or a container's postgres),
    so every store's dump is the locked one; usable by every account (a reader searches by an extension's operators),
    created in by none of the plugins' accounts or owners. Run by the superuser (CREATE EXTENSION needs it); safe to
    run again: an upgrade runs it every time, so a store installed before this is brought to it."""
    # its grants cleared and made again in one order, whatever order a store held them in (the owner's held PUBLIC's
    # first), so every store's grants read the same, entry by entry
    store.sql("CREATE SCHEMA IF NOT EXISTS extensions AUTHORIZATION cortex_owner; ALTER SCHEMA extensions OWNER TO cortex_owner;"
              " REVOKE ALL ON SCHEMA extensions FROM PUBLIC, cortex_owner; GRANT ALL ON SCHEMA extensions TO cortex_owner;"
              + "".join(f" CREATE EXTENSION IF NOT EXISTS {e} SCHEMA extensions;" for e in extensions)
              + " GRANT USAGE ON SCHEMA extensions TO PUBLIC;")


def plug(store, plugin, kind, namespace, name, version, requires_cortex, tables, seeds, password=None, logged=True, extensions=()):
    """tables: (label, SQL) parts run as the plugin's owner; seeds: (label, SQL) parts run as cortex_owner; logged
    false for a derived plugin (its card's logged = false, cortex version 5): fenced, never logged; extensions: the
    PostgreSQL extensions its tables use (its card's extensions), made in the schema extensions
    (ensure_extensions)."""
    owner, service = f"{namespace}_owner", f"{namespace}_service"
    cortex = int(store.sql("SELECT version FROM cortex.plugins WHERE id = 'cortex';")[1].strip())
    if requires_cortex > cortex:
        raise SystemExit(f"FAIL  {plugin} needs cortex version {requires_cortex}; this store's cortex is version {cortex}: nothing of it plugged in")
    login = f"LOGIN PASSWORD '{password}'" if password else "LOGIN"
    store.sql(f"CREATE ROLE {owner} NOLOGIN; CREATE ROLE {service} {login}; GRANT CONNECT ON DATABASE schema_forge TO {service};"
              f"CREATE SCHEMA {namespace} AUTHORIZATION {owner};")
    if extensions:
        ensure_extensions(store, extensions)
    # logged is named only for a derived plugin, so a plugin that is logged plugs into a cortex older than version 5
    # as it always has
    columns, values = ("", "") if logged else (", logged", ", false")
    store.sql(script([("cortex.plugins", f"INSERT INTO cortex.plugins (id, kind, namespace, name, version, requires_cortex{columns}) "
                                         f"VALUES ('{plugin}', '{kind}', '{namespace}', '{name}', {version}, {requires_cortex}{values});"
                                         f"INSERT INTO cortex.schema_migrations (plugin, version) VALUES ('{plugin}', {version});"
                                         f"SELECT cortex.open_to('{plugin}');")]))
    # step 3: its tables, and the cortex's owner let in to see them (to check them at step 4)
    store.sql(script(list(tables) + [(f"{namespace} open to cortex_owner", f"GRANT USAGE ON SCHEMA {namespace} TO cortex_owner;")], role=owner))
    store.sql(script(list(seeds) + [("cortex.plug_in", f"SELECT cortex.plug_in('{plugin}');")]))
    store.sql(script([("cortex.fit_plugin", f"SELECT cortex.fit_plugin('{plugin}');")], role=owner))
