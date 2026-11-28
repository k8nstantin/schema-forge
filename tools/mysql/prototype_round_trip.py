#!/usr/bin/env python3
"""The round trip that vets engine_mysql, on one server image (a MySQL or Percona version):

  1. the every-object sample (tools/mysql/samples: schema-objects-mysql-5.7.sql, then the version's own file) is loaded into server A
  2. A is read (engines/mysql/prototype_reader.py)
  3. with --store: the model is stored in the cortex and engine_mysql by engine_mysql_service in an app's turn, and
     read back from the store: it must equal what was read
  4. the model is written (engines/mysql/prototype_writer.py) into a fresh server B of the same image, and B is read
  5. A's and B's models must be equal, and every SHOW CREATE (table, view, procedure, function, trigger, event) identical

  python3 tools/mysql/prototype_round_trip.py --server mysql:8.0 [--store] [--sample FILE] [--private] [--option --innodb-strict-mode=OFF]

  --sample   round-trip this file alone in place of the every-object samples
  --private  the sample holds private names: print counts only, never a name (the old MySQL schema)
  --option   a server option the sample was written for, repeated as needed
"""
import json
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
sys.path.insert(0, os.path.dirname(HERE))
sys.path.insert(0, os.path.join(ROOT, "engines", "mysql"))
import prototype_reader  # noqa: E402
import prototype_writer  # noqa: E402
from sf.server_containers import MySQL  # noqa: E402
from sf.store_container import Failed  # noqa: E402

ARGS = sys.argv[1:]
IMAGE = ARGS[ARGS.index("--server") + 1] if "--server" in ARGS else "mysql:8.0"
PRIVATE = "--private" in ARGS
OPTIONS = [ARGS[i + 1] for i, a in enumerate(ARGS) if a == "--option"]


def say(line):
    """A line of findings; with --private, its names replaced by what kind of thing differs."""
    if PRIVATE:
        line = re.sub(r"/objects/([^/|]*)\|([a-z_]+)\|[^/]*", r"/objects/<\2>", line)
        line = re.sub(r"(A|B) .*$", r"\1 <value>", line) if line.lstrip().startswith(("A ", "B ")) else re.sub(r": A .* B .*$", ": A and B differ", line)
    print(line)


def samples(image):
    version = image.split(":")[1]
    files = [os.path.join(HERE, "samples", "schema-objects-mysql-5.7.sql")]
    for v in ("8.0", "8.4", "9.7"):
        if v <= version and os.path.exists(os.path.join(HERE, "samples", f"schema-objects-mysql-{v}.sql")):
            files.append(os.path.join(HERE, "samples", f"schema-objects-mysql-{v}.sql"))
    files.append(os.path.join(HERE, "samples", "server-objects-mysql-5.7.sql"))
    if version >= "8.0":
        files.append(os.path.join(HERE, "samples", "server-objects-mysql-8.0.sql"))
    if "percona" in image and os.path.exists(os.path.join(HERE, "samples", f"schema-objects-percona-{version}.sql")):
        files.append(os.path.join(HERE, "samples", f"schema-objects-percona-{version}.sql"))
    if "--sample" in ARGS:
        files = [ARGS[ARGS.index("--sample") + 1]]
    return files


def shows(server, model):
    """Every object's SHOW CREATE, by its key."""
    stmts, keys, out = [], [], {}
    for k, o in sorted(model["objects"].items()):
        db, kind, name = k.split("|", 2)
        if kind in ("account", "role"):
            user, _, host = name.rpartition("@")
            who = f"'{user}'@'{host}'"
            create = server.rows([f"SHOW CREATE USER {who}"])[0][0]
            # its password's hash is the server's alone: the reader never keeps it, the writer never writes one
            create = re.sub(r" AS '(?:[^'\\]|\\.|'')*'", "", create)
            out[k] = create + "\n" + "\n".join(sorted(r[0] for r in server.rows([f"SHOW GRANTS FOR {who}"])))
            continue
        if kind not in ("table", "view", "procedure", "function", "trigger", "event", "library"):
            continue
        what = {"table": "TABLE", "view": "VIEW", "procedure": "PROCEDURE", "function": "FUNCTION", "trigger": "TRIGGER", "event": "EVENT", "library": "LIBRARY"}[kind]
        stmts.append(f"SHOW CREATE {what} {prototype_writer.q(db)}.{prototype_writer.q(name)}")
        keys.append(k)
    for k, row in zip(keys, server.rows(stmts)):
        kind = k.split("|")[1]
        out[k] = row[{"table": 1, "view": 1, "procedure": 2, "function": 2, "trigger": 2, "event": 3, "library": 2}[kind]]
    return out


def trigger_header_typed(text):
    """MySQL 5.7 keeps a trigger's CREATE statement as it was typed (its quoting and line breaks, FOLLOWS dropped); 8.0
    and later write it themselves. On 5.7 the header is compared with its typing undone: quotes and database qualifiers
    dropped, spacing collapsed. The body after FOR EACH ROW is still compared byte for byte."""
    head, sep, body = text.partition("FOR EACH ROW")
    head = re.sub(r"`[^`]*`\.", "", head).replace("`", "")
    return " ".join(head.split()) + sep + " " + body.lstrip(" \n")


def differences(a, b, path="", limit=12, out=None):
    out = [] if out is None else out
    if len(out) >= limit:
        return out
    if isinstance(a, dict) and isinstance(b, dict):
        for k in sorted(set(a) | set(b), key=str):
            if k not in a or k not in b:
                out.append(f"{path}/{k}: only in {'A' if k in a else 'B'}")
            else:
                differences(a[k], b[k], f"{path}/{k}", limit, out)
    elif isinstance(a, list) and isinstance(b, list) and len(a) == len(b):
        for i, (x, y) in enumerate(zip(a, b)):
            differences(x, y, f"{path}[{i}]", limit, out)
    elif a != b:
        out.append(f"{path}: A {json.dumps(a)[:160]} B {json.dumps(b)[:160]}")
    return out


def main():
    bad = []
    files = samples(IMAGE)
    print(f"== {IMAGE}: {'a private sample' if PRIVATE else ', '.join(os.path.relpath(f, ROOT) for f in files)}", flush=True)
    with MySQL(IMAGE, name="sf-rt-a", options=OPTIONS) as a:
        for f in files:
            a.load(f)
        model_a = prototype_reader.read(a)
        show_a = shows(a, model_a)
    kinds = {}
    for o in model_a["objects"].values():
        kinds[o["kind"]] = kinds.get(o["kind"], 0) + 1
    print(f"  read from A: {len(model_a['databases'])} databases, " + ", ".join(f"{n} {k}s" for k, n in sorted(kinds.items())))
    if "--store" in ARGS:
        from round_trip_store_step import round_trip_store  # noqa: E402
        stored, rows = round_trip_store(model_a, IMAGE)
        diff = differences(model_a, stored)
        print(f"  {'pass' if not diff else 'FAIL'}  stored by engine_mysql_service in an app's turn ({rows} rows) and read back" + ("" if not diff else ": differs"))
        for d in diff:
            say(f"    differs  {d}")
        if diff:
            bad.append("the store")
        model_a_for_write = stored
    else:
        model_a_for_write = model_a
    sql = prototype_writer.write(model_a_for_write)
    with MySQL(IMAGE, name="sf-rt-b", options=OPTIONS) as b:
        try:
            b.sql(sql)
        except Failed as e:
            open(os.path.expanduser("~/schema-forge-lab-private/roundtrip-last.sql"), "w").write(sql)
            print(f"  FAIL  the written SQL does not load into a fresh {IMAGE}: "
                  + ("the error and the SQL are kept in ~/schema-forge-lab-private" if PRIVATE else str(e)))
            if PRIVATE:
                open(os.path.expanduser("~/schema-forge-lab-private/roundtrip-last.err"), "w").write(str(e))
            return 1
        model_b = prototype_reader.read(b)
        show_b = shows(b, model_b)
    diff = differences(model_a, model_b)
    print(f"  {'pass' if not diff else 'FAIL'}  written into a fresh server and read again: the model " + ("identical" if not diff else "differs"))
    for d in diff:
        say(f"    differs  {d}")
    if diff:
        bad.append("the model")
    if IMAGE.endswith(":5.7"):
        typed = [k for k in show_a if k.split("|")[1] == "trigger"]
        for k in typed:
            show_a[k], show_b[k] = trigger_header_typed(show_a[k]), trigger_header_typed(show_b.get(k) or "")
        if typed:
            print(f"  note  5.7 keeps a trigger's statement as typed: {len(typed)} triggers compared with the header's typing undone, the body exact")
    same = [k for k in show_a if show_a[k] == show_b.get(k)]
    print(f"  {'pass' if len(same) == len(show_a) else 'FAIL'}  SHOW CREATE identical for {len(same)} of {len(show_a)} objects")
    differing = [k for k in show_a if show_a[k] != show_b.get(k)]
    if PRIVATE and differing:
        kinds_off = {}
        for k in differing:
            kinds_off[k.split("|")[1]] = kinds_off.get(k.split("|")[1], 0) + 1
        print("    differs  " + ", ".join(f"{n} {kind}s" for kind, n in sorted(kinds_off.items())) + " (their statements kept in ~/schema-forge-lab-private)")
        with open(os.path.expanduser("~/schema-forge-lab-private/roundtrip-differs.txt"), "w") as f:
            for k in differing:
                f.write(f"== {k}\n-- A\n{show_a[k]}\n-- B\n{show_b.get(k)}\n")
    for k in ([] if PRIVATE else differing[:6]):
        la, lb = show_a[k].split("\n"), (show_b.get(k) or "").split("\n")
        first = next((i for i, (x, y) in enumerate(zip(la, lb)) if x != y), min(len(la), len(lb)))
        print(f"    differs  {k} line {first + 1}:\n      A {la[first] if first < len(la) else '(end)'}\n      B {lb[first] if first < len(lb) else '(end)'}")
    if len(same) != len(show_a):
        bad.append("SHOW CREATE")
    print(f"{'pass' if not bad else 'FAIL'}  engine_mysql round trip on {IMAGE}: {len(bad)} findings")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
