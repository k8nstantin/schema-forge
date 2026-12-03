#!/usr/bin/env python3
"""The spec's decisions (specs/spec_root.xml), one per line: id, status, where it says it lives, and the start of its
text; to read them all at once, sort them, or pick the ones a check must cover.

  python3 tools/spec_decisions_list.py [--status confirmed] [--chars 260] [--ids a,b]
"""
import os
import sys
import xml.etree.ElementTree as ET

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ARGS = sys.argv[1:]


def arg(name, default):
    return ARGS[ARGS.index(name) + 1] if name in ARGS and ARGS.index(name) + 1 < len(ARGS) else default


def main():
    status, chars = arg("--status", None), int(arg("--chars", "260"))
    ids = set(arg("--ids", "").split(",")) - {""}
    root = ET.parse(os.path.join(ROOT, "specs", "spec_root.xml")).getroot()
    shown = 0
    for d in root.iter("decision"):
        if (status and d.get("status") != status) or (ids and d.get("id") not in ids):
            continue
        text = " ".join("".join(d.itertext()).split())
        print(f"{d.get('id')} [{d.get('status')}] where={d.get('where', '')}\n    {text[:chars]}")
        shown += 1
    print(f"  {shown} decisions")
    return 0


if __name__ == "__main__":
    sys.exit(main())
