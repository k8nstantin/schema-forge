#!/usr/bin/env python3
"""Copies a design page and the data files it reads (inventory.json, variables.json...) into a folder outside the
repository, named by date, so a design that holds the owner's private schema is kept for internal testing and never
committed. Refuses a destination inside this repository.

  python3 tools/ui/design_snapshot.py SOURCE_DIR DEST_DIR FILE [FILE ...]

  e.g. design_snapshot.py <scratch>/ui-craft ~/schema-forge-lab-private/ui-design schema-forge-craft.html inventory.json
"""
import datetime
import os
import shutil
import sys

REPO = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))


def main(argv):
    if len(argv) < 3:
        print(__doc__)
        return 2
    src, dest, files = os.path.expanduser(argv[0]), os.path.expanduser(argv[1]), argv[2:]
    dest = os.path.join(os.path.abspath(dest), datetime.date.today().isoformat())
    if os.path.commonpath([dest, REPO]) == REPO:
        print(f"FAIL  {dest} is inside the repository; a private design is kept outside it")
        return 1
    missing = [f for f in files if not os.path.isfile(os.path.join(src, f))]
    if missing:
        print(f"FAIL  not found in {src}: {missing}")
        return 1
    os.makedirs(dest, exist_ok=True)
    for f in files:
        shutil.copy2(os.path.join(src, f), os.path.join(dest, f))
        print(f"kept  {os.path.join(dest, f)} ({os.path.getsize(os.path.join(dest, f)):,} bytes)")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
