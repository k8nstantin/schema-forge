#!/usr/bin/env python3
"""Moves a table of the schema's source to another schema or name, whole: its file (schema/<schema>/tables/<table>.sql)
to its new place, made as its new schema's owner, its schema-qualified name and every constraint and index named for it
renamed in its file, and its schema-qualified name rewritten in every other file of schema/ and in
schema/schema_load_order.txt. Every other file of the repository still naming it is listed: a reader to change with it
(rule no-unread-reader). Then tools/local/schema_load_order_update.py, tools/local/constraint_names_fix.py (a name
PostgreSQL would cut or number otherwise), the lock (tools/local/installed_schema_lock.py --write) and the circle.

  python3 tools/local/schema_table_move.py cortex.workspace_connections workspace.connections [more pairs ...]
"""
import os
import re
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SCHEMA = os.path.join(ROOT, "schema")
OWNERS = {"cortex": "cortex_owner", "workspace": "workspace_owner", "sonar": "sonar_owner", "insight": "insight_owner",
          "knowledge": "knowledge_owner", "ui": "ui_owner", "engine_mysql": "engine_mysql_owner"}


def move(old, new):
    (os_, ot), (ns, nt) = old.split("."), new.split(".")
    src, dst = os.path.join(SCHEMA, os_, "tables", f"{ot}.sql"), os.path.join(SCHEMA, ns, "tables", f"{nt}.sql")
    if not os.path.exists(src):
        raise SystemExit(f"FAIL  {src} is not there")
    if os.path.exists(dst):
        raise SystemExit(f"FAIL  {dst} is there already")
    text = open(src, encoding="utf-8").read()
    text = text.replace(f"{os_}.{ot}", f"{ns}.{nt}")
    text = re.sub(rf"\b(CONSTRAINT|INDEX) {re.escape(ot)}_", rf"\1 {nt}_", text)
    text = re.sub(rf"^SET ROLE {re.escape(OWNERS[os_])};", f"SET ROLE {OWNERS[ns]};", text, flags=re.M)
    os.makedirs(os.path.dirname(dst), exist_ok=True)
    tracked = subprocess.run(["git", "ls-files", "--error-unmatch", src], cwd=ROOT, capture_output=True).returncode == 0
    if tracked:
        subprocess.run(["git", "mv", src, dst], cwd=ROOT, check=True)
    else:
        os.rename(src, dst)
    open(dst, "w", encoding="utf-8").write(text)
    # every other file of the source, and the load order
    pattern = re.compile(rf"\b{re.escape(os_)}\.{re.escape(ot)}\b")
    changed = []
    for base, _, names in os.walk(SCHEMA):
        if os.path.join(SCHEMA, "dump") in base:
            continue
        for name in names:
            path = os.path.join(base, name)
            if path == dst or not name.endswith((".sql", ".txt")):
                continue
            body = open(path, encoding="utf-8").read()
            body2 = pattern.sub(f"{ns}.{nt}", body)
            if path.endswith("schema_load_order.txt"):
                body2 = body2.replace(f"{os_}/tables/{ot}.sql", f"{ns}/tables/{nt}.sql")
            if body2 != body:
                open(path, "w", encoding="utf-8").write(body2)
                changed.append(os.path.relpath(path, ROOT))
    readers = subprocess.run(["git", "grep", "-l", "-E", rf"\b{os_}\.{ot}\b|\b{ot}\b", "--", ".", ":!schema", ":!site"], cwd=ROOT,
                             capture_output=True, text=True).stdout.split()
    print(f"  moved  {old} -> {new}; rewritten in {len(changed)} files of schema/" + (f"; readers to change: {', '.join(readers)}" if readers else ""))


def main():
    pairs = sys.argv[1:]
    if not pairs or len(pairs) % 2:
        print(__doc__)
        return 1
    for old, new in zip(pairs[::2], pairs[1::2]):
        move(old, new)
    print(f"pass  {len(pairs) // 2} tables moved")
    return 0


if __name__ == "__main__":
    sys.exit(main())
