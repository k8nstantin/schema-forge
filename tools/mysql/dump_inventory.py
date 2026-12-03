#!/usr/bin/env python3
"""Every object in a mysqldump file, one row each, with what the impact rules read of it: its database, kind, name and
line; a table's character set and storage engine; a stored program's definer, SQL SECURITY and the sql_mode it was
made under; and, for each name given with --mark, how the object names it (reads, inserts, updates, calls...) and
the marked object's own definition exactly as the dump holds it; a table's count of TIMESTAMP and DATETIME columns. It
reads the dump with tools/mysql/dump_references.py's reader, so it fails, as that tool does, when any CREATE in the
dump is not read as an object.

  python3 tools/mysql/dump_inventory.py DUMP [--mark NAME ...] [--summary] > inventory.json
"""
import json
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from dump_references import read_objects, references  # noqa: E402

MODE = re.compile(r"SET sql_mode\s*=\s*'([^']*)'")
DEFINER = re.compile(r"DEFINER=`([^`]*)`@`([^`]*)`")
CHARSET = re.compile(r"^\).*DEFAULT CHARSET=(\w+)", re.M)
ENGINE = re.compile(r"^\) ENGINE=(\w+)", re.M)
INVOKER = re.compile(r"\bSQL SECURITY INVOKER\b", re.I)
# a table's columns of type TIMESTAMP and DATETIME, one per column line of its CREATE TABLE (time_zone reads them)
TS_COL = re.compile(r"^\s+`[^`]+`\s+timestamp\b", re.M | re.I)
DT_COL = re.compile(r"^\s+`[^`]+`\s+datetime\b", re.M | re.I)


VIEW_DEFINER = re.compile(r"^/\*!50013 DEFINER=`([^`]*)`@`([^`]*)`")


def modes_by_line(path):
    """The line of every SET sql_mode with a stated mode, and of every view's DEFINER line (mysqldump writes it on the
    line before the view's own), in order."""
    modes, view_definers = [], []
    with open(path, encoding="utf-8", errors="replace") as f:
        for no, line in enumerate(f, 1):
            m = MODE.search(line)
            if m:
                modes.append((no, m.group(1)))
            v = VIEW_DEFINER.match(line)
            if v:
                view_definers.append((no, f"{v.group(1)}@{v.group(2)}", bool(INVOKER.search(line))))
    return modes, view_definers


def main(argv):
    args, marks, flags, i = [], [], set(), 0
    while i < len(argv):
        if argv[i] == "--mark" and i + 1 < len(argv):
            marks.append(argv[i + 1])
            i += 2
            continue
        if argv[i].startswith("--"):
            if argv[i] not in ("--summary",):  # an unknown flag (or a --mark glued to its name) must not pass silently
                print(f"FAIL  unknown option {argv[i]!r}\n{__doc__}", file=sys.stderr)
                return 2
            flags.add(argv[i])
            i += 1
            continue
        args.append(argv[i])
        i += 1
    if len(args) != 1:
        print(__doc__)
        return 2
    path = args[0]
    objs, unread = read_objects(path)
    if unread or not objs:
        print(f"FAIL  {path}: read {len(objs)} objects; {len(unread)} CREATE lines were not read as an object", file=sys.stderr)
        return 1
    modes, view_definers = modes_by_line(path)
    found = references(objs, marks)[0] if marks else {}
    rows = []
    for o in objs:
        head = o["text"][:600]
        d = DEFINER.search(head)
        mode = None
        if o["kind"] in ("procedure", "function", "trigger", "event"):
            before = [m for n, m in modes if n < o["line"]]
            mode = before[-1] if before else None
        c, e = CHARSET.search(o["text"]), ENGINE.search(o["text"])
        vd = ([x for x in view_definers if x[0] < o["line"]] or [None])[-1] if o["kind"] == "view" else None
        named = {}
        for nm in marks:
            ref = found[nm]["refs"].get((o["db"], o["kind"], o["name"]))
            if ref:
                named[nm] = dict(ref["verbs"])
        rows.append({"db": o["db"], "kind": o["kind"], "name": o["name"], "line": o["line"],
                     "charset": c.group(1) if c and o["kind"] == "table" else None,
                     "engine": e.group(1) if e and o["kind"] == "table" else None,
                     "definer": (vd[1] if vd else None) if o["kind"] == "view"
                                else f"{d.group(1)}@{d.group(2)}" if d and o["kind"] != "table" else None,
                     "invoker": (bool(vd and vd[2]) if o["kind"] == "view"
                                 else bool(INVOKER.search(o["text"][:2000])) if o["kind"] in ("procedure", "function") else False),
                     "sql_mode": mode, "names": named,
                     "timestamps": len(TS_COL.findall(o["text"])) if o["kind"] == "table" else 0,
                     "datetimes": len(DT_COL.findall(o["text"])) if o["kind"] == "table" else 0,
                     "definition": o["text"] if o["name"] in marks else None})
    if "--summary" in flags:
        from collections import Counter
        print(f"objects {len(rows)}: " + ", ".join(f"{k} {n}" for k, n in sorted(Counter(r['kind'] for r in rows).items())))
        print("databases: " + ", ".join(f"{k} {n}" for k, n in sorted(Counter(r['db'] for r in rows).items())))
        print("table charsets: " + ", ".join(f"{k} {n}" for k, n in Counter(r['charset'] for r in rows if r['kind'] == 'table').most_common()))
        print("table engines: " + ", ".join(f"{k} {n}" for k, n in Counter(r['engine'] for r in rows if r['kind'] == 'table').most_common()))
        defs = Counter(r['definer'] for r in rows if r['definer'])
        print(f"definers: {sum(defs.values())} objects, {len(defs)} accounts; " + ", ".join(f"{k} {n}" for k, n in defs.most_common(3)))
        print(f"SQL SECURITY INVOKER: {sum(1 for r in rows if r['invoker'])}")
        print("sql_mode: " + ", ".join(f"'{k}' {n}" for k, n in Counter(r['sql_mode'] for r in rows if r['kind'] in ('procedure', 'function', 'trigger', 'event')).most_common()))
        print(f"columns: TIMESTAMP {sum(r['timestamps'] for r in rows)} in {sum(1 for r in rows if r['timestamps'])} tables; "
              f"DATETIME {sum(r['datetimes'] for r in rows)} in {sum(1 for r in rows if r['datetimes'])} tables")
        for nm in marks:
            print(f"names {nm}: {sum(1 for r in rows if nm in r['names'])} objects")
        return 0
    json.dump({"objects": len(rows), "marks": marks, "rows": rows}, sys.stdout, separators=(",", ":"))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
