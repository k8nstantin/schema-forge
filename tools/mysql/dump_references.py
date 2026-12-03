#!/usr/bin/env python3
"""Every reference to an object in a mysqldump file, so an impact loses none it can see: which table, view, procedure,
function, trigger or event names it, in which database, and how (reads, inserts, updates, deletes, calls, fires on,
foreign key). Names are matched in any case, with or without backticks or a database prefix. A name inside a string is
reported apart, because SQL built at run time can reach an object no static reading sees; every routine that prepares
SQL at run time is counted, and listed with --dynamic.

  python3 tools/mysql/dump_references.py DUMP NAME [NAME ...] [--summary] [--dynamic] [--json]
"""
import json
import re
import sys
from collections import Counter, defaultdict

USE = re.compile(r"^USE `([^`]+)`;")
HEADS = [
    ("table", re.compile(r"^CREATE TABLE `([^`]+)`")),
    ("view", re.compile(r"^/\*!50001 VIEW `([^`]+)` AS")),
    ("procedure", re.compile(r"^CREATE DEFINER=\S+ PROCEDURE `([^`]+)`")),
    ("function", re.compile(r"^CREATE DEFINER=\S+ FUNCTION `([^`]+)`")),
    ("trigger", re.compile(r"^/\*!50003 CREATE\*/ /\*!50017 DEFINER=\S+\*/ /\*!50003 TRIGGER `?([A-Za-z0-9_$]+)`?")),
    ("event", re.compile(r"^/\*!50106 CREATE\*/ /\*!50117 DEFINER=\S+\*/ /\*!50106 EVENT `([^`]+)`")),
]
WORD = "A-Za-z0-9_$"


ANY_CREATE = re.compile(r"\bCREATE\b.*\b(TABLE|VIEW|PROCEDURE|FUNCTION|TRIGGER|EVENT)\b", re.I)
STAND_IN = re.compile(r"^/\*!50001 CREATE VIEW ")
# What mysqldump writes on the line after a routine, trigger or event ends; a ';;' line followed by anything else is
# still inside the body, so a stray ';;' cannot cut a body short and lose what follows it.
AFTER_BODY = re.compile(r"^(DELIMITER\b|/\*!\d{5} (SET|DROP)\b)")


def read_objects(path):
    """Each object in the dump with its database, kind, name, first line and text; and every CREATE line outside an
    object that was not read, so nothing is lost without a word."""
    db, cur, out, unread, pending = None, None, [], [], None
    with open(path, encoding="utf-8", errors="replace") as f:
        for no, line in enumerate(f, 1):
            if pending is not None:
                if AFTER_BODY.match(line):
                    out.append(pending)
                else:
                    cur = pending
                pending = None
            if cur is None and ANY_CREATE.search(line) and not STAND_IN.match(line) \
                    and not any(rx.match(line) for _, rx in HEADS):
                unread.append(no)
            if cur is not None:
                cur["text"].append(line)
                if cur["kind"] == "table":
                    if line.startswith(")"):
                        out.append(cur)
                        cur = None
                elif line.rstrip().endswith(";;"):
                    pending, cur = cur, None
                continue
            m = USE.match(line)
            if m:
                db = m.group(1)
                continue
            for kind, rx in HEADS:
                m = rx.match(line)
                if m:
                    cur = {"db": db, "kind": kind, "name": m.group(1), "line": no, "text": [line]}
                    if kind == "view":
                        out.append(cur)
                        cur = None
                    elif kind != "table" and line.rstrip().endswith(";;"):
                        pending, cur = cur, None
                    break
    for left in (pending, cur):
        if left is not None:
            out.append(left)
    for o in out:
        o["text"] = "".join(o["text"])
    return out, unread


def split_code(text):
    """The text with comments and strings blanked to spaces (offsets kept), and the strings with their offsets."""
    text = re.sub(r"/\*!\d{5}\s?", lambda m: " " * len(m.group(0)), text)
    code, strings, i, n = list(text), [], 0, len(text)
    while i < n:
        c = text[i]
        if c in "'\"":
            j, buf = i + 1, []
            while j < n:
                if text[j] == "\\":
                    buf.append(text[j:j + 2])
                    j += 2
                    continue
                if text[j] == c:
                    if j + 1 < n and text[j + 1] == c:
                        buf.append(c)
                        j += 2
                        continue
                    break
                buf.append(text[j])
                j += 1
            strings.append((i, "".join(buf)))
            for k in range(i, min(j + 1, n)):
                if code[k] != "\n":
                    code[k] = " "
            i = j + 1
        elif c == "#" or (c == "-" and text[i:i + 3] in ("-- ", "--\t", "--\n")):
            j = text.find("\n", i)
            j = n if j < 0 else j
            for k in range(i, j):
                code[k] = " "
            i = j
        elif c == "/" and text[i:i + 2] == "/*":
            j = text.find("*/", i + 2)
            j = n if j < 0 else j + 2
            for k in range(i, j):
                if code[k] != "\n":
                    code[k] = " "
            i = j
        else:
            i += 1
    return "".join(code), strings


def last(rx, s):
    found = list(re.finditer(rx, s, re.I))
    return found[-1] if found else None


def classify(kind, stmt, pos, is_function=False):
    """How the statement uses the name found at pos; is_function when the name is a function in the dump."""
    pre, post = stmt[:pos], stmt[pos:]
    if kind == "trigger" and re.search(r"\b(BEFORE|AFTER)\s+(INSERT|UPDATE|DELETE)\s+ON\s*$", pre, re.I):
        return "fires on"
    ddl = re.search(r"\b(DROP|ALTER|CREATE|RENAME)\s+(TEMPORARY\s+)?(TABLE|VIEW|PROCEDURE|FUNCTION|TRIGGER|EVENT)"
                    r"(\s+IF\s+(NOT\s+)?EXISTS)?[\s`]*$", pre, re.I)
    if ddl:
        return {"DROP": "drops", "ALTER": "alters", "CREATE": "creates", "RENAME": "renames"}[ddl.group(1).upper()]
    k = last(r"\b(INSERT|REPLACE|UPDATE|DELETE|SELECT|SET|WHERE|VALUES|FROM|JOIN|CALL|TRUNCATE|REFERENCES|INTO)\b", pre)
    word = k.group(1).upper() if k else ""
    if word == "CALL":
        return "calls"
    if is_function and re.match(r"`?[%s]*`?\s*\(" % WORD, post):
        return "calls (as a function)"
    if word == "REFERENCES":
        return "foreign key"
    if word == "TRUNCATE":
        return "truncates"
    if word in ("INSERT", "REPLACE", "INTO"):
        dml = last(r"\b(INSERT|REPLACE|SELECT)\b", pre)
        if dml and dml.group(1).upper() in ("INSERT", "REPLACE") and re.fullmatch(
                r"[\s`]*(LOW_PRIORITY|DELAYED|HIGH_PRIORITY|IGNORE|INTO|[\s`])*", pre[dml.end():], re.I):
            if dml.group(1).upper() == "REPLACE":
                return "replaces"
            if re.search(r"\bON\s+DUPLICATE\s+KEY\s+UPDATE\b", post, re.I):
                return "inserts, on duplicate key updates"
            return "inserts"
        return "reads"
    if word == "UPDATE":
        return "updates"
    upd = last(r"\bUPDATE\b", pre)
    if upd and not re.search(r"\bSET\b", pre[upd.end():], re.I) and word in ("JOIN", ""):
        return "updates (multi-table, may write it)"
    if upd and not re.search(r"\b(SET|SELECT|WHERE)\b", pre[upd.end():], re.I):
        return "updates (multi-table, may write it)"
    if word == "FROM":
        dele = last(r"\bDELETE\b", pre)
        if dele and not re.search(r"\b(WHERE|SELECT|SET)\b", pre[dele.end():], re.I):
            return "deletes"
    return "reads"


def references(objs, names):
    defs = defaultdict(list)
    for o in objs:
        defs[o["name"].lower()].append(o)
    pats = {nm: re.compile(r"(?<![%s`])(?:`?([%s]+)`?\s*\.\s*)?`?(%s)`?(?![%s])" % (WORD, WORD, re.escape(nm), WORD),
                           re.I) for nm in names}
    found = {nm: {"defined": [], "refs": defaultdict(lambda: {"verbs": Counter(), "lines": []}), "strings": [],
                  "elsewhere": []} for nm in names}
    dynamic = []
    for o in objs:
        code, strings = split_code(o["text"])
        if o["kind"] in ("procedure", "function", "trigger", "event") and re.search(r"\bPREPARE\b", code, re.I):
            dynamic.append(o)
        starts = [0] + [m.end() for m in re.finditer(";", code)]
        for nm in names:
            if o["name"].lower() == nm.lower():
                found[nm]["defined"].append(o)
            pat = pats[nm]
            for m in pat.finditer(code):
                if o["name"].lower() == nm.lower() and code.count("\n", 0, m.start()) == 0:
                    continue
                s0 = max(p for p in starts if p <= m.start())
                s1 = code.find(";", m.start())
                stmt = code[s0:s1 if s1 >= 0 else len(code)]
                verb = classify(o["kind"], stmt, m.start() - s0,
                                any(d["kind"] == "function" for d in defs.get(nm.lower(), [])))
                line = o["line"] + code.count("\n", 0, m.start())
                ref = found[nm]["refs"][(o["db"], o["kind"], o["name"])]
                ref["verbs"][verb] += 1
                ref["lines"].append((verb, line))
                target_db = m.group(1) or o["db"]
                if not any(d["db"] == target_db for d in defs.get(nm.lower(), [])):
                    found[nm]["elsewhere"].append((o["db"], o["kind"], o["name"], line, target_db))
            for off, s in strings:
                if pat.search(s) and o["name"].lower() != nm.lower():
                    found[nm]["strings"].append((o["db"], o["kind"], o["name"], o["line"] + o["text"].count("\n", 0, off)))
    return found, dynamic


def main(argv):
    args = [a for a in argv if not a.startswith("--")]
    if len(args) < 2:
        print(__doc__)
        return 2
    path, names = args[0], args[1:]
    objs, unread = read_objects(path)
    if unread or not objs:
        print(f"FAIL  {path}: read {len(objs)} objects; {len(unread)} CREATE lines were not read as an object "
              f"(lines {','.join(str(n) for n in unread[:20])}{' …' if len(unread) > 20 else ''}). This tool reads "
              "mysqldump output; a reference count from a partial read would lose objects, so none is given.")
        return 1
    found, dynamic = references(objs, names)
    if "--json" in argv:
        out = {nm: {"defined": [{"db": d["db"], "kind": d["kind"], "line": d["line"]} for d in f["defined"]],
                    "referenced_by": [{"db": k[0], "kind": k[1], "name": k[2], "verbs": dict(v["verbs"]),
                                       "lines": [{"verb": vb, "line": ln} for vb, ln in v["lines"]]}
                                      for k, v in sorted(f["refs"].items(), key=str)],
                    "in_strings": [list(x) for x in f["strings"]],
                    "not_in_its_database": [list(x) for x in f["elsewhere"]]} for nm, f in found.items()}
        out["_dynamic_sql"] = [{"db": o["db"], "kind": o["kind"], "name": o["name"], "line": o["line"]} for o in dynamic]
        print(json.dumps(out, indent=1))
        return 0
    kinds = Counter(o["kind"] for o in objs)
    print(f"read {len(objs)} objects: " + ", ".join(f"{n} {k}s" for k, n in sorted(kinds.items())))
    for nm, f in found.items():
        print(f"\n== {nm}")
        if not f["defined"]:
            print("  not defined in this dump")
        for d in f["defined"]:
            print(f"  defined: {d['db']} · {d['kind']} · line {d['line']}")
        refs = sorted(f["refs"].items(), key=lambda kv: (kv[0][0] or "", kv[0][1], kv[0][2]))
        total = sum(sum(v["verbs"].values()) for _, v in refs)
        print(f"  named by {len(refs)} objects in {total} places")
        per_verb = defaultdict(lambda: [0, 0])
        for _, v in refs:
            for verb, n in v["verbs"].items():
                per_verb[verb][0] += 1
                per_verb[verb][1] += n
        for verb, (objs_n, places) in sorted(per_verb.items(), key=lambda kv: -kv[1][0]):
            print(f"    {verb}: {objs_n} objects, {places} places")
        string_objs = {(d, k, n) for d, k, n, _ in f["strings"]}
        print(f"    named in a string (SQL built at run time?): {len(string_objs)} objects, {len(f['strings'])} places")
        print(f"    named in strings only, never in code: "
              f"{len(string_objs - set(f['refs'].keys()))} objects")
        if "--summary" in argv:
            continue
        for (db, kind, name), v in refs:
            by_verb = defaultdict(list)
            for verb, line in v["lines"]:
                by_verb[verb].append(line)
            parts = [f"{verb} ×{len(ls)} (lines {','.join(str(x) for x in ls[:8])}{' …' if len(ls) > 8 else ''})"
                     for verb, ls in sorted(by_verb.items(), key=lambda kv: -len(kv[1]))]
            print(f"    {db} · {kind} · {name}: " + "; ".join(parts))
        for db, kind, name, line in f["strings"]:
            print(f"  in a string, maybe SQL built at run time: {db} · {kind} · {name} (line {line})")
        for db, kind, name, line, tdb in f["elsewhere"]:
            print(f"  ! named by {db} · {kind} · {name} (line {line}), but no such object in {tdb}")
    print(f"\n{len(dynamic)} routines, triggers or events prepare SQL at run time; what that SQL reaches cannot be read "
          "from the dump" + (":" if "--dynamic" in argv else " (list them with --dynamic)"))
    if "--dynamic" in argv:
        for o in dynamic:
            print(f"  {o['db']} · {o['kind']} · {o['name']} (line {o['line']})")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
