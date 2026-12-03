#!/usr/bin/env python3
"""Every name in tools/ that reads as a constraint's (<...>_check, _checkN, _key, _keyN, _fkey, _pkey) and that the
schema does not have (schema/dump/schema_forge.sql, the lock): a proof expecting a constraint renamed or gone, which
whole-word searches miss when the old name was part of the new (rule no-unread-reader). A tool's own name is left
out; every other name found is printed with its file and line, to be looked at: a report, not a gate (a proof's
planted names and an engine's words are listed too).

  python3 tools/local/constraint_name_readers_check.py
"""
import os
import re
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
NAME = re.compile(r"\b[a-z][a-z0-9_]*_(?:check[0-9]*|key[0-9]*|fkey|pkey)\b")


def main():
    lock = set(NAME.findall(open(os.path.join(ROOT, "schema", "dump", "schema_forge.sql"), encoding="utf-8").read()))
    files = subprocess.run(["git", "ls-files", "--cached", "--others", "--exclude-standard", "tools"], cwd=ROOT,
                           capture_output=True, text=True).stdout.split()
    own = {os.path.basename(f)[:-3] for f in files if f.endswith(".py")}  # a tool's own name is no constraint's
    found = {}
    for f in files:
        if not f.endswith(".py"):
            continue
        for i, line in enumerate(open(os.path.join(ROOT, f), encoding="utf-8"), 1):
            for n in NAME.findall(line):
                if n not in lock and n not in own:
                    found.setdefault(n, []).append(f"{f}:{i}")
    for n in sorted(found):
        print(f"  {n}: {', '.join(found[n][:4])}")
    print(f"  {len(found)} constraint-like names in tools/ the schema does not have: each to look at (a proof's planted name, "
          "an engine's word, or a reader of a constraint renamed or gone)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
