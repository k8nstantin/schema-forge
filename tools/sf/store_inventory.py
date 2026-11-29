"""Every object of an installed schema_forge, one by one (decision schema-dump): schema/dump/store_inventory.sql run on a
store, and compared with schema/dump/schema_forge_inventory.tsv, the same query run on the store CI builds from the
repository. Used by the lock (tools/local/installed_schema_lock.py), the installer and tools/local/store_drift_check.py;
the app runs the same query and the same file (crates/store/src/store_drift.rs).
"""
import os

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
QUERY_FILE = os.path.join(ROOT, "schema", "dump", "store_inventory.sql")
KEPT = os.path.join(ROOT, "schema", "dump", "schema_forge_inventory.tsv")
HEADER = "# every object of schema_forge as CI builds it from the repository: kind, name, detail (schema/dump/store_inventory.sql)\n"


def lines_sql():
    """The query as psql runs it: one tab-separated line per object."""
    query = "\n".join(l for l in open(QUERY_FILE, encoding="utf-8").read().splitlines() if not l.lstrip().startswith("--"))
    return f"SELECT kind || E'\\t' || name || E'\\t' || detail FROM ({query}) inventory;\n"


def parse(text):
    """{(kind, name): detail} from the query's lines or the kept file."""
    out = {}
    for line in text.splitlines():
        if not line.strip() or line.startswith("#"):
            continue
        kind, name, detail = line.split("\t", 2)
        out[(kind, name)] = detail
    return out


def render(objects):
    return HEADER + "".join(f"{k}\t{n}\t{d}\n" for (k, n), d in sorted(objects.items()))


def kept():
    return parse(open(KEPT, encoding="utf-8").read()) if os.path.exists(KEPT) else None


def compare(store, repo):
    """Every object of either, in order: (verdict, kind, name, the store's detail, the repository's). verdict is same,
    differs, missing (in the repository, not the store) or extra (in the store, not the repository)."""
    out = []
    for key in sorted(set(store) | set(repo)):
        s, r = store.get(key), repo.get(key)
        verdict = "same" if s == r else "missing" if s is None else "extra" if r is None else "differs"
        out.append((verdict, key[0], key[1], s, r))
    return out


def differences(store, repo):
    """The objects that are not the same, as lines naming each and both sides."""
    out = []
    for verdict, kind, name, s, r in compare(store, repo):
        if verdict == "same":
            continue
        out.append(f"{verdict} {kind} {name}")
        if r is not None:
            out.append(f"    repository: {r}")
        if s is not None:
            out.append(f"    store:      {s}")
    return out
