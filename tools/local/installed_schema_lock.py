#!/usr/bin/env python3
"""The lock: what PostgreSQL holds once the whole schema_forge is installed (the cortex and every engine package, with
every grant and policy), kept beside the design in schema/dump/schema_forge.sql and compared. It is built in a fresh
PostgreSQL 18 container exactly as tools/local/schema_forge_install.py builds it (tools/sf/source_loader.py install_all), dumped with
pg_dump --schema-only, and must equal the kept dump; the installer then dumps the database it installed and must equal
it too, so what is installed is what was tested. --write rewrites the kept dump after a change of the design (a design
change, committed with it).

  python3 tools/local/installed_schema_lock.py [--write]
"""
import difflib
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
from sf import store_inventory as inventory  # noqa: E402
from sf.source_loader import ROOT, install_all  # noqa: E402
from sf.store_container import Store  # noqa: E402

KEPT = os.path.join(ROOT, "schema", "dump", "schema_forge.sql")


def normal(dump):
    """A dump without what changes from run to run or client to client: the versions it names, pg_dump's restrict key;
    and each run of consecutive GRANT lines in name order, since PostgreSQL lists an object's privileges in the order
    they were granted, which differs between a fresh install and an upgraded one (a plugin added later is granted
    later) while the rights are the same (decision upgrade-by-migration). A REVOKE stays where it is. And a policy's
    roles in name order: pg_dump lists them by a query with no order, so they come in the order the roles' rows lie in
    the role catalog, which a password changed or a store copied by pg_dumpall reorders while the policy is the same."""
    keep = [policy_roles_sorted(l) for l in dump.splitlines() if not l.startswith(("-- Dumped from", "-- Dumped by", "\\restrict", "\\unrestrict"))]
    out, run = [], []
    for line in keep + [""]:
        if line.startswith("GRANT "):
            run.append(line)
            continue
        out += sorted(run)
        run = []
        out.append(line)
    return "\n".join(out[:-1]).strip() + "\n"


def policy_roles_sorted(line):
    """A CREATE POLICY line with its roles in name order: pg_dump prints them in the order the roles' rows lie in the
    role catalog, which ALTER ROLE moves while the policy is the same (tools/local/schema_update.py compares by it too)."""
    return re.sub(r"^(CREATE POLICY \S+ ON \S+ TO )(.+?)( USING .*)$", lambda m: m.group(1) + ", ".join(sorted(m.group(2).split(", "))) + m.group(3), line)


def differences(a, b, names):
    """Every difference, whole: a cut diff hid how far an upgraded store was from the lock (build lesson
    version-1-edited-in-place)."""
    lines = list(difflib.unified_diff(a.splitlines(), b.splitlines(), *names, lineterm="", n=1))
    hunks = sum(1 for line in lines if line.startswith("@@"))
    return "\n".join(lines) + f"\n({hunks} places differ)"


def compare(dump):
    """None when the dump is the kept one; else every difference."""
    if not os.path.exists(KEPT):
        return f"{os.path.relpath(KEPT, ROOT)} is not kept yet: run python3 tools/local/installed_schema_lock.py --write"
    kept = open(KEPT, encoding="utf-8").read()
    return None if normal(dump) == kept else differences(kept, normal(dump), ("locked", "this database"))


def compare_objects(objects):
    """None when every object is the kept inventory's; else each object that differs, both sides."""
    repo = inventory.kept()
    if repo is None:
        return f"{os.path.relpath(inventory.KEPT, ROOT)} is not kept yet: run python3 tools/local/installed_schema_lock.py --write"
    lines = inventory.differences(objects, repo)
    return None if not lines else "\n".join(lines) + f"\n({sum(1 for l in lines if not l.startswith(' '))} objects differ of {len(repo)})"


def main():
    with Store("sf-lock") as store:
        made = install_all(store)
        dump = normal(store.dump())
        objects = inventory.parse(store.sql(inventory.lines_sql(), user="cortex_reader")[1])
    print(f"  built from the source (schema/schema_load_order.txt): {len(made)} roles; the dump {len(dump.splitlines())} lines, {len(objects)} objects")
    if "--write" in sys.argv:
        os.makedirs(os.path.dirname(KEPT), exist_ok=True)
        open(KEPT, "w", encoding="utf-8").write(dump)
        open(inventory.KEPT, "w", encoding="utf-8").write(inventory.render(objects))
        print(f"  written: {os.path.relpath(KEPT, ROOT)}, {os.path.relpath(inventory.KEPT, ROOT)}")
        print("pass  lock: written")
        return 0
    diff, objects_diff = compare(dump), compare_objects(objects)
    print(f"  {'pass' if not diff else 'FAIL'}  the same as {os.path.relpath(KEPT, ROOT)}" + ("" if not diff else f":\n{diff}"))
    print(f"  {'pass' if not objects_diff else 'FAIL'}  every object the same as {os.path.relpath(inventory.KEPT, ROOT)}" + ("" if not objects_diff else f":\n{objects_diff}"))
    found = (1 if diff else 0) + (1 if objects_diff else 0)
    print(f"{'pass' if not found else 'FAIL'}  lock: {found} findings")
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main())
