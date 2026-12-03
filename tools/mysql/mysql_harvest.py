#!/usr/bin/env python3
"""The one harvester of MySQL's knowledge: on one fresh server of a build, in a container, it runs every sweep
engines/mysql/knowledge_declaration.toml declares (each kind's catalog query, gated by the versions that have it, or
its probe candidates), then the system variables last (tools/mysql/variables_harvest.py sweep), since their probes
write the server's persisted settings. Nothing about a kind is written here: a new kind or a new catalog column is a
change of the declaration. Returns, per kind, the subjects it listed with their columns, whether the sweep was
complete, and for a probe sweep every candidate's outcome in the server's own words.

  python3 tools/mysql/mysql_harvest.py IMAGE [--out FILE]    (one harvest of one build, written as JSON)
"""
import json
import os
import re
import sys
import tomllib

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
sys.path.insert(0, os.path.dirname(HERE))
sys.path.insert(0, HERE)
from sf.server_containers import MySQL  # noqa: E402
import variables_harvest  # noqa: E402

DECLARATION = os.path.join(ROOT, "engines", "mysql", "knowledge_declaration.toml")
YES = {"YES", "Y", "1", "TRUE"}
NO = {"NO", "N", "0", "FALSE", ""}   # "": COLLATIONS.IS_DEFAULT is 'Yes' or empty, the empty its no


def line_of(version):
    return tuple(int(x) for x in version.split(".")[:2])


def applies(sweep, line):
    lo, hi = sweep.get("since"), sweep.get("until")
    return (lo is None or line >= line_of(lo)) and (hi is None or line <= line_of(hi))


def value(field):
    return None if field == "NULL" else field


def yes_no(field):
    if field is None:
        return None
    if field.upper() in YES:
        return True
    if field.upper() in NO:
        return False
    raise ValueError(f"not a yes or no: {field!r}")


def members(s, query):
    r = s.rows([query])
    text = value(r[0][0]) if r and r[0] else None
    return {m.strip().upper() for m in (text or "").split(",") if m.strip()}


def outcome(err):
    return {"outcome": "accepted"} if err is None else {"outcome": "refused", "errno": err[0], "sqlstate": err[1], "message": err[2]}


def catalog_sweep(s, sw, line):
    rows = {}
    try:
        result = s.rows([sw["query"]])
    except Exception as e:  # the catalog table is not there on this version
        if sw.get("missing") == "absent":
            return {"harvested": True, "complete": True, "rows": {}, "note": f"no such catalog on this version: {str(e)[:160]}"}
        return {"harvested": False, "note": f"skipped: {str(e)[:160]}"}
    cols = sw.get("columns", [])
    for fields in result:
        name = fields[0]
        rec = {}
        for c, f in zip(cols, fields[1:]):
            v = value(f)
            if c in sw.get("yes_no", []):
                v = yes_no(v)
            if c == "sqlstate" and v == "":
                v = None
            rec[c] = v
        rec.update(sw.get("constants", {}))
        rows[name] = rec
    if sw.get("session_query"):  # a status variable's scope: global, session or both
        sess = {f[0] for f in s.rows([sw["session_query"]])}
        for name in set(rows) | sess:
            rows.setdefault(name, {})["scope"] = "both" if name in rows and name in sess else ("session" if name in sess and name not in {f[0] for f in result} else "global")
    for d in sw.get("derive", []):
        if d.get("since") and line < line_of(d["since"]):
            for rec in rows.values():
                rec[d["column"]] = d.get("otherwise")
            continue
        m = members(s, d["member_of"])
        for name, rec in rows.items():
            rec[d["column"]] = name.upper() in m
    return {"harvested": True, "complete": True, "rows": rows}


def probe_sweep(s, sw, probes, line):
    """Every candidate tried, its outcome kept; the sweep is never complete (its candidates come from documents)."""
    key = sw["probe"]
    cands = [c if isinstance(c, dict) else {"name": c} for c in sw["candidates"]]
    lines, owner = ["CREATE DATABASE IF NOT EXISTS sf_probe;"], [None]
    template = probes[key]["statements"]
    for i, c in enumerate(cands):
        if sw["kind"] == "sql_mode_flag":
            lines.append(template.replace("{subject}", c["name"]))
            owner.append((i, "test"))
        elif sw["kind"] == "function":
            lines.append(f"DO {c['statement']};")  # DO evaluates without returning a result, so no binary output
            owner.append((i, "test"))
        elif sw["kind"] == "data_type":
            lines.append(f"CREATE TABLE sf_probe.t_{i} (c {c['statement']});")
            owner.append((i, "test"))
        elif sw["kind"] == "syntax":
            if c.get("setup"):
                lines.append(c["setup"] + ";")
                owner.append((i, "setup"))
            lines.append(c["statement"] + ";")
            owner.append((i, "test"))
    lines.append("SET SESSION sql_mode = DEFAULT;")
    owner.append(None)
    errors = variables_harvest.probe(s, lines)
    got = {i: {} for i in range(len(cands))}
    for n, o in enumerate(owner, 1):
        if o is not None:
            got[o[0]][o[1]] = errors.get(n)
    rows, absent, runs = {}, [], {}
    for i, c in enumerate(cands):
        test, setup = got[i].get("test"), got[i].get("setup")
        runs[c["name"]] = dict(outcome(setup if setup else test), probe=key)
        if sw["kind"] == "syntax":
            if setup:
                rows[c["name"]] = {"accepted": False, "effect": None}
            elif test is None:
                rows[c["name"]] = {"accepted": True, "effect": c.get("accepted_effect")}
            elif c.get("refused_effect"):
                rows[c["name"]] = {"accepted": True, "effect": c["refused_effect"]}
            else:
                rows[c["name"]] = {"accepted": False, "effect": None}
        elif test is None:
            rows[c["name"]] = {}
        elif sw["kind"] == "function" and test[0] not in sw.get("absent_errnos", []):
            rows[c["name"]] = {}  # there, and refused these arguments
        else:
            absent.append(c["name"])
    if sw["kind"] == "data_type":
        for i, c in enumerate(cands):
            if c["name"] in rows:
                create = (s.rows([f"SHOW CREATE TABLE sf_probe.t_{i}"]) or [[None, ""]])[0][1]
                m = re.search(r"`c` (.+?)(,?)$", create, re.M)
                back = m.group(1).strip() if m else None
                rows[c["name"]]["stored_as"] = None if back and back.lower().startswith(c["statement"].lower()) else back
    for d in sw.get("derive", []):
        m = members(s, d["member_of"])
        for name, rec in rows.items():
            rec[d["column"]] = name.upper() in m
    return {"harvested": True, "complete": False, "rows": rows, "absent": absent, "runs": runs}


def harvest(image):
    dec = tomllib.load(open(DECLARATION, "rb"))
    probes = {p["key"]: p for p in dec.get("probes", [])}
    with MySQL(image, name="sf-harvest") as s:
        version = s.json("SELECT JSON_ARRAY(VERSION(), @@version_comment)")
        line = line_of(version[0])
        kinds = {}
        for sw in dec.get("sweeps", []):
            if not applies(sw, line):
                continue
            kinds[sw["kind"]] = probe_sweep(s, sw, probes, line) if sw.get("probe") else catalog_sweep(s, sw, line)
        variables = variables_harvest.sweep(s)
    return {"version": version, "options": variables_harvest.STARTED_WITH + ["MYSQL_ROOT_HOST=%"], "kinds": kinds, "variables": variables}


def main(argv):
    if not argv:
        print(__doc__)
        return 2
    h = harvest(argv[0])
    print(f"{argv[0]} {h['version'][0]}: " + ", ".join(f"{k} {len(v.get('rows', {}))}{'' if v.get('harvested') else ' (skipped)'}" for k, v in h["kinds"].items())
          + f", system_variable {len(h['variables']['variables'])}")
    if "--out" in argv:
        json.dump(h, open(argv[argv.index("--out") + 1], "w"), indent=1, sort_keys=True)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
