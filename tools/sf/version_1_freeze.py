#!/usr/bin/env python3
"""Version 1 frozen (decision upgrade-by-migration): the SQL files that make each owner's version 1 (the cortex's
schema/cortex, every feature's and engine's package), each with its SHA-256, kept in schema/version_1_frozen.sha256.
An installed store holds the version 1 it was installed from, and --upgrade only adds migrations, so an edit of a
version-1 file never reaches a store already installed: it would differ from a fresh install, as the safe undo of
PR #179 did (specs/build_lessons.xml version-1-edited-in-place). tools/check.py refuses any change to a frozen file,
a file added to or gone from a frozen folder, or an owner not frozen; a change is a migration,
<folder>/migrations/<version>_<what>.sql.

--add freezes the owners not frozen yet (a new feature or engine, in the pull request that adds it); it never
rewrites an owner already frozen.

  python3 tools/sf/version_1_freeze.py [--add]
"""
import hashlib
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
from sf.owner_install_sql import ROOT  # noqa: E402
from sf.plugin_installer import plugin_folders  # noqa: E402

FROZEN = os.path.join(ROOT, "schema", "version_1_frozen.sha256")


def owners():
    """Every owner whose version 1 is frozen: the cortex, then every plugin package."""
    return ["schema/cortex"] + plugin_folders()


def version_1_files(folder):
    """The SQL files under an owner's folder that make its version 1: every .sql outside a migrations folder."""
    out = []
    for d, dirs, files in os.walk(os.path.join(ROOT, folder)):
        dirs[:] = sorted(x for x in dirs if x not in ("migrations", "__pycache__"))
        out += [os.path.relpath(os.path.join(d, f), ROOT) for f in files if f.endswith(".sql")]
    return sorted(out)


def sha256(path):
    return hashlib.sha256(open(os.path.join(ROOT, path), "rb").read()).hexdigest()


def kept():
    """The frozen files: {path: SHA-256}."""
    if not os.path.exists(FROZEN):
        return {}
    out = {}
    for line in open(FROZEN, encoding="utf-8"):
        if line.strip() and not line.startswith("#"):
            digest, path = line.split(None, 1)
            out[path.strip()] = digest
    return out


def problems():
    """What differs from the frozen version 1, as lines; none when every owner's version 1 is as frozen."""
    frozen, out = kept(), []
    for folder in owners():
        mine = {p: d for p, d in frozen.items() if p.startswith(folder + "/")}
        if not mine:
            out.append(f"{folder}: its version 1 is not frozen: run python3 tools/sf/version_1_freeze.py --add")
            continue
        files = version_1_files(folder)
        out += [f"{p}: a version-1 file changed: put the change in {folder}/migrations/<version>_<what>.sql and restore it"
                for p in files if p in mine and sha256(p) != mine[p]]
        out += [f"{p}: added to version 1: a new table or function is a migration, {folder}/migrations/<version>_<what>.sql"
                for p in files if p not in mine]
        out += [f"{p}: gone from version 1: a drop is a migration" for p in sorted(mine) if p not in files]
    return out


def main():
    if "--add" in sys.argv:
        frozen = kept()
        added = []
        for folder in owners():
            if not any(p.startswith(folder + "/") for p in frozen):
                frozen.update({p: sha256(p) for p in version_1_files(folder)})
                added.append(folder)
        with open(FROZEN, "w", encoding="utf-8") as f:
            f.write("# version 1 of every owner, frozen: tools/sf/version_1_freeze.py (a change is a migration)\n")
            f.writelines(f"{d}  {p}\n" for p, d in sorted(frozen.items()))
        print(f"  frozen: {', '.join(added) if added else 'nothing new'}")
    found = problems()
    for p in found:
        print(f"  FAIL  {p}")
    print(f"{'pass' if not found else 'FAIL'}  version 1 frozen: {len(found)} findings")
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main())
