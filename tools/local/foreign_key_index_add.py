#!/usr/bin/env python3
"""Writes into the source an index for every foreign key no index leads with (decision uuidv7-everywhere: every
reference to a table a design holds is led by an index; schema QA checks 2 and 21): the source is installed into a
container made for the run (tools/sf/source_loader.py), each such key found in its catalog, and its index written into
its table's definition (schema/<schema>/tables/<table>.sql), a CREATE INDEX among the table's indexes in name order,
before its triggers, row security, policies and grants. An index is named <table>_<its columns but design>, as the
source's own are (cortex.columns_object). Then rewrite the lock (tools/local/installed_schema_lock.py --write) and the
README's counts, and run the circle of trust.

  python3 tools/local/foreign_key_index_add.py [--catalog-too] [--dry-run]

--catalog-too indexes the keys to catalog tables as well (check 21), not only those to a table a design holds.
"""
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.dirname(HERE))
from sf import source_loader  # noqa: E402
from sf.store_container import Store  # noqa: E402

ARGS = sys.argv[1:]
SCHEMA_DIR = source_loader.SCHEMA

FIND = """
SELECT n.nspname, c.relname, pg_get_userbyid(c.relowner), k.conname,
       (SELECT string_agg(quote_ident(a.attname), ', ' ORDER BY u.i) FROM unnest(k.conkey) WITH ORDINALITY u(x, i)
          JOIN pg_attribute a ON a.attrelid = k.conrelid AND a.attnum = u.x),
       (SELECT string_agg(a.attname, '_' ORDER BY u.i) FROM unnest(k.conkey) WITH ORDINALITY u(x, i)
          JOIN pg_attribute a ON a.attrelid = k.conrelid AND a.attnum = u.x WHERE a.attname <> 'design')
FROM pg_constraint k JOIN pg_class c ON c.oid = k.conrelid JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE k.contype = 'f' AND n.nspname IN ({schemas})
AND ({catalog} OR coalesce(k.confrelid = to_regclass('cortex.designs'), false)
     OR EXISTS (SELECT 1 FROM pg_attribute d WHERE d.attrelid = k.confrelid AND d.attname = 'design' AND NOT d.attisdropped))
AND NOT EXISTS (SELECT 1 FROM pg_index i WHERE i.indrelid = k.conrelid
  AND (i.indkey::int2[])[0:array_length(k.conkey, 1) - 1] @> k.conkey AND (i.indkey::int2[])[0:array_length(k.conkey, 1) - 1] <@ k.conkey)
ORDER BY 1, 2, 4;
"""


def insert(path, name, statement):
    """The CREATE INDEX put into the table's definition among its indexes in name order, before its triggers, row
    security, policies, comments on other objects and grants (the file as tools/local/schema_source_rebuild.py writes it)."""
    text = open(path, encoding="utf-8").read()
    for m in re.finditer(r"^(CREATE (?:UNIQUE )?INDEX (\S+) |CREATE (?:CONSTRAINT )?TRIGGER |ALTER TABLE \S+ ENABLE ROW LEVEL SECURITY|CREATE POLICY |"
                         r"COMMENT ON (?:CONSTRAINT|INDEX|TRIGGER|POLICY) |GRANT |REVOKE |RESET ROLE;)", text, re.M):
        if m.group(2) is None or m.group(2) > name:
            return text[:m.start()] + statement + "\n\n" + text[m.start():]
    raise SystemExit(f"FAIL  {path}: no place for an index (no RESET ROLE: not a definition as the rebuild writes it)")


def main():
    schemas = sorted(d for d in os.listdir(SCHEMA_DIR) if os.path.isfile(os.path.join(SCHEMA_DIR, d, "tables", "..", "schema.sql"))
                     and os.path.isdir(os.path.join(SCHEMA_DIR, d, "tables")))
    with Store("sf-fk-index") as store:
        source_loader.install_all(store)
        found = [l.split("|") for l in store.sql(FIND.format(schemas=", ".join(f"'{s}'" for s in schemas),
                                                             catalog="true" if "--catalog-too" in ARGS else "false"))[1].splitlines() if l]
        taken = set(store.sql("SELECT n.nspname || '.' || c.relname FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace;")[1].split())
    made = 0
    for ns, table, owner, key, cols, bare in found:
        name = f"{table}_{bare or 'design'}"
        if f"{ns}.{name}" in taken:
            name += "_key_index"
        if len(name) > 63:
            raise SystemExit(f"FAIL  {ns}.{name} is longer than PostgreSQL's 63: it would be cut; name it by hand")
        taken.add(f"{ns}.{name}")
        path = os.path.join(SCHEMA_DIR, ns, "tables", f"{table}.sql")
        part = f"CREATE INDEX {name} ON {ns}.{table} USING btree ({cols});"
        print(f"  {'would add' if '--dry-run' in ARGS else 'added'}  {ns}.{name} ({cols}), for {key}")
        if "--dry-run" not in ARGS:
            new = insert(path, name, part)  # read whole first: opening for writing empties the file
            with open(path, "w", encoding="utf-8") as f:
                f.write(new)
        made += 1
    print(f"pass  {made} indexes {'to write' if '--dry-run' in ARGS else 'written into the source'}; next: python3 tools/local/installed_schema_lock.py --write")
    return 0


if __name__ == "__main__":
    sys.exit(main())
