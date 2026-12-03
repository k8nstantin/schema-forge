#!/usr/bin/env python3
"""The refresher: the one process that writes the engine's knowledge (docs/engine_knowledge.xml), run on demand only,
since harvesting starts servers of every build and is costly. It opens a refresh (knowledge.refreshes; one runs at a
time), writes the dimensions and the engine's declaration, then for each build asked for runs the one harvester twice
on two fresh servers (tools/mysql/mysql_harvest.py: every sweep engines/mysql/knowledge_declaration.toml declares, the
system variables last), verifies itself (the two runs agree on every kind, every subject, every value and every probe
result; every probe script reached its end; every declared sweep for the build's version ran), and only then writes
the evidence as knowledge_service (the build and its image digest, the subjects, one harvest per kind, every probe run
with the server's own words) and the facts as engine_mysql_service, into each kind's facts table the declaration
names: proven where the build's own server listed the subject or accepted its probe; absent where a complete harvest
of the build does not list it, or the server refused its probe as not there. A kind is never named here: its table's
own columns, read from the store, are what is written, and a harvested column the table lacks stops the refresh (the
declaration and the schema disagree). Every stage and check is logged (knowledge.stage_runs,
knowledge.verifications); a failed check writes no fact and ends the refresh failed, saying why. A fact already in
force with the same values is left as it is; one that changed is superseded by a new row, never edited.

  python3 tools/knowledge/knowledge_refresh.py --builds mysql:5.7,mysql:8.0 --asked-by NAME --reason TEXT
      (--container NAME | --host H --port P --accounts-file FILE) [--close-dead]

  --close-dead  a refresh still marked running is closed as failed first; without it this run refuses while one runs

  --container  a store in a local container (a test's), written through psql inside it with SET ROLE
  --host, --port, --accounts-file  a real store, each service account signing in with its password from the file
"""
import json
import os
import subprocess
import sys
import tomllib

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
sys.path.insert(0, os.path.dirname(HERE))
sys.path.insert(0, os.path.join(os.path.dirname(HERE), "mysql"))
from sf.store_container import docker  # noqa: E402
import mysql_harvest  # noqa: E402

TOOL = "tools/knowledge/knowledge_refresh.py"
DECLARATION = os.path.join(ROOT, "engines", "mysql", "knowledge_declaration.toml")
COMMON = {"id", "subject", "build", "state", "written_by", "harvest", "passage", "superseded_by"}


def arg(name, default=None):
    a = sys.argv[1:]
    return a[a.index(name) + 1] if name in a and a.index(name) + 1 < len(a) else default


def q(v):
    """A SQL literal: NULL, true/false, or a quoted string."""
    if v is None:
        return "NULL"
    if isinstance(v, bool):
        return "true" if v else "false"
    if isinstance(v, int):
        return str(v)
    return "'" + str(v).replace("'", "''") + "'"


class Target:
    """The store written: through docker exec into a container, or psql to a real server, as each role."""

    def __init__(self):
        self.container = arg("--container")
        self.host, self.port, self.accounts = arg("--host"), arg("--port"), arg("--accounts-file")
        if not self.container and not (self.host and self.port and self.accounts):
            raise SystemExit(__doc__)
        self.passwords = {}
        if self.accounts:
            for line in open(os.path.expanduser(self.accounts)):
                if "=" in line and line.strip().endswith(line.strip().split("=", 1)[1]):
                    k, v = line.strip().split("=", 1)
                    self.passwords[k.lower().replace("_password", "")] = v

    def run(self, role, sql):
        """Runs sql as role in one transaction; returns (exit, stdout, stderr)."""
        if self.container:
            r = docker("exec", "-i", self.container, "psql", "-U", "postgres", "-d", "schema_forge", "-v", "ON_ERROR_STOP=1",
                       "-q", "-At", "-X", stdin=f"BEGIN;\nSET ROLE {role};\n{sql}\nCOMMIT;\n")
        else:
            psql = os.environ.get("PSQL") or "psql"
            r = subprocess.run([psql, "-h", self.host, "-p", self.port, "-U", role, "-d", "schema_forge", "-v", "ON_ERROR_STOP=1",
                                "-q", "-At", "-X"], input=f"BEGIN;\n{sql}\nCOMMIT;\n", capture_output=True, text=True,
                               env=dict(os.environ, PGPASSWORD=self.passwords.get(role, "")))
        return r.returncode, r.stdout, r.stderr

    def value(self, role, sql):
        rc, out, err = self.run(role, sql)
        if rc:
            raise RuntimeError(err.strip()[:600])
        return out.strip().splitlines()[-1] if out.strip() else ""

    def lines(self, role, sql):
        rc, out, err = self.run(role, sql)
        if rc:
            raise RuntimeError(err.strip()[:600])
        return [x for x in out.split("\n") if x]


def digest_of(image):
    r = docker("image", "inspect", image, "--format", "{{json .RepoDigests}}")
    if r.returncode:
        raise RuntimeError(f"docker image inspect {image}: {r.stderr.strip()}")
    found = [d.split("@", 1)[1] for d in json.loads(r.stdout) if "@sha256:" in d]
    if not found:
        raise RuntimeError(f"{image} has no image digest: pull it from its registry first")
    return found[0]


def declarations(t, stage):
    """The dimensions and the engine's declaration, each row added only where it is missing."""
    dims = tomllib.load(open(os.path.join(ROOT, "schema", "knowledge", "knowledge_dimensions.toml"), "rb"))["dimensions"]
    dec = tomllib.load(open(os.path.join(ROOT, "engines", "mysql", "knowledge_declaration.toml"), "rb"))
    e = dec["engine"]
    sql = [f"INSERT INTO knowledge.dimensions (key, family, name, reach, position) VALUES ({q(d['key'])}, {q(d['family'])}, {q(d['name'])}, {q(d['reach'])}, {d['position']}) ON CONFLICT (key) DO NOTHING;" for d in dims]
    sql += [f"INSERT INTO knowledge.subject_kinds (engine, key, name, dimension, facts) SELECT {q(e)}, {q(k['key'])}, {q(k['name'])}, id, {q(k['facts'])} "
            f"FROM knowledge.dimensions WHERE key = {q(k['dimension'])} ON CONFLICT (engine, key) DO NOTHING;" for k in dec["kinds"]]
    sql += [f"INSERT INTO knowledge.traits (engine, object_kind, key, table_name, column_name, joins_by) VALUES ({q(e)}, {q(r.get('object_kind'))}, {q(r['key'])}, {q(r['table'])}, {q(r['column'])}, {q(r.get('joins_by', 'id'))}) "
            f"ON CONFLICT (engine, object_kind, key) DO NOTHING;" for r in dec["traits"]]
    sql += [f"INSERT INTO knowledge.probes (key, kind, aspect, statements, accepted_means, refused_means) SELECT {q(p['key'])}, id, {q(p['aspect'])}, {q(p['statements'])}, "
            f"{q(p['accepted_means'])}, {q(p['refused_means'])} FROM knowledge.subject_kinds WHERE engine = {q(e)} AND key = {q(p['kind'])} ON CONFLICT (key) DO NOTHING;" for p in dec["probes"]]
    t.value("knowledge_service", "\n".join(sql) + f"\nUPDATE knowledge.stage_runs SET outcome = 'passed', ended_at = now(), rows = {len(sql)} WHERE id = {q(stage)};\nSELECT 1;")


def open_stage(t, refresh, stage, tool, build=None):
    b = f"(SELECT id FROM knowledge.builds WHERE digest = {q(build)})" if build else "NULL"
    return t.value("knowledge_service", f"INSERT INTO knowledge.stage_runs (refresh, stage, tool, build) VALUES ({q(refresh)}, {q(stage)}, {q(tool)}, {b}) RETURNING id;")


def fail_stage(t, stage, message):
    t.run("knowledge_service", f"UPDATE knowledge.stage_runs SET outcome = 'failed', ended_at = now(), message = {q(message[:900])} WHERE id = {q(stage)};")


def compare(a, b):
    """The probe results and the variable sets of two harvests: (differences in probes, names differing, per-server names)."""
    va, vb = a["variables"], b["variables"]
    probes = [f"{n}.{k}" for n in sorted(set(va) & set(vb)) for k in ("set_global", "set_session", "persist_only", "scope") if va[n].get(k) != vb[n].get(k)]
    names = sorted(set(va) ^ set(vb))
    per_server = {n for n in set(va) & set(vb) if va[n].get("global") != vb[n].get("global") or va[n].get("session") != vb[n].get("session")}
    return probes, names, per_server


def compare_kinds(a, b):
    """Every declared kind of two harvests compared: which kinds ran, the subjects each listed, every value, the absent
    candidates and every probe outcome in the server's own words; returns the differences, empty when they agree."""
    out = []
    for k in sorted(set(a["kinds"]) | set(b["kinds"])):
        x, y = a["kinds"].get(k), b["kinds"].get(k)
        if x is None or y is None:
            out.append(f"{k}: in one run only")
            continue
        if (x.get("harvested"), x.get("complete")) != (y.get("harvested"), y.get("complete")):
            out.append(f"{k}: harvested or complete differs")
        rx, ry = x.get("rows", {}), y.get("rows", {})
        only = sorted(set(rx) ^ set(ry))
        changed = sorted(n for n in set(rx) & set(ry) if rx[n] != ry[n])
        if only:
            out.append(f"{k}: listed in one run only {only[:5]}")
        if changed:
            out.append(f"{k}: values differ {changed[:5]}")
        if sorted(x.get("absent", [])) != sorted(y.get("absent", [])) or x.get("runs", {}) != y.get("runs", {}):
            out.append(f"{k}: probe outcomes differ")
    return out


def probe_run_sql(stage, digest, kind_id, name, probe, r):
    """One probe run: r is True (accepted) or the refusal {errno, sqlstate, message}, or a sweep's {outcome, ...}."""
    if isinstance(r, dict) and "outcome" in r:
        r = True if r["outcome"] == "accepted" else r
    out = "'accepted', NULL, NULL, NULL" if r is True else f"'refused', {r['errno']}, {q(r['sqlstate'])}, {q(r['message'])}"
    return ("INSERT INTO knowledge.probe_runs (stage_run, probe, subject, build, outcome, errno, sqlstate, message) VALUES "
            f"({q(stage)}, (SELECT id FROM knowledge.probes WHERE key = {q(probe)}), (SELECT id FROM knowledge.subjects WHERE kind = {q(kind_id)} AND name = {q(name)}), "
            f"(SELECT id FROM knowledge.builds WHERE digest = {q(digest)}), {out});")


def build_position(build):
    """A build's place among its engine's builds, from its first three numbers only, so a flavor's suffix (Percona's
    8.0.46-37) sorts with its version: 8.0.46 is 8000046000."""
    import re
    nums = [int(x) for x in re.findall(r"\d+", build.split("-")[0])[:3]]
    nums += [0] * (3 - len(nums))
    return sum(n * 1000 ** (3 - i) for i, n in enumerate(nums))


def flavor_of(h, dec):
    """The build's flavor, by the declaration's flavors: the first whose comment_contains is in the server's own
    version comment (@@version_comment), else the engine's default flavor."""
    comment = h["version"][1] if len(h["version"]) > 1 and h["version"][1] else ""
    return next((f["id"] for f in dec.get("flavors", []) if f["comment_contains"] in comment), dec["default_flavor"])


def evidence_sql(stage, image, digest, h, kind_ids):
    """The build, then for every kind harvested its subjects, its harvest (complete or not) and every probe run, as
    knowledge_service; then each kind's harvest id, one 'kind|id' line each."""
    dec = tomllib.load(open(DECLARATION, "rb"))
    build = h["version"][0]
    line = ".".join(build.split("-")[0].split(".")[:2])
    pos = build_position(build)
    bid = f"(SELECT id FROM knowledge.builds WHERE digest = {q(digest)})"
    s = [f"INSERT INTO knowledge.builds (engine_version, flavor, build, image, digest, position) VALUES ({q(dec['engine'] + '/' + line)}, {q(flavor_of(h, dec))}, {q(build)}, {q(image)}, {q(digest)}, {pos}) ON CONFLICT (digest) DO NOTHING;",
         f"UPDATE knowledge.stage_runs SET build = {bid} WHERE id = {q(stage)};"]
    subject = lambda kid, n: f"INSERT INTO knowledge.subjects (kind, name, first_seen) VALUES ({q(kid)}, {q(n)}, {q(stage)}) ON CONFLICT (kind, name) DO NOTHING;"
    harvest = lambda kid, rows, complete: f"INSERT INTO knowledge.harvests (stage_run, build, kind, rows, complete) VALUES ({q(stage)}, {bid}, {q(kid)}, {rows}, {q(complete)});"
    kid, vs = kind_ids["system_variable"], h["variables"]["variables"]
    s += [subject(kid, n) for n in sorted(vs)]
    s.append(harvest(kid, len(vs), True))
    for n, v in sorted(vs.items()):
        for key, probe in (("set_global", "variable.set_global"), ("set_session", "variable.set_session"), ("persist_only", "variable.persist_only")):
            if key in v:
                s.append(probe_run_sql(stage, digest, kid, n, probe, v[key]))
    for k, x in sorted(h["kinds"].items()):
        if not x.get("harvested"):
            continue
        kid = kind_ids[k]
        s += [subject(kid, n) for n in sorted(set(x["rows"]) | set(x.get("absent", [])) | set(x.get("runs", {})))]
        s.append(harvest(kid, len(x["rows"]), x["complete"]))
        s += [probe_run_sql(stage, digest, kid, n, r["probe"], r) for n, r in sorted(x.get("runs", {}).items())]
    s.append(f"SELECT k.key || '|' || h.id FROM knowledge.harvests h JOIN knowledge.subject_kinds k ON k.id = h.kind WHERE h.stage_run = {q(stage)};")
    return "\n".join(s)


def uuid7():
    """A UUIDv7 (RFC 9562): 48 bits of the time in milliseconds, the version, then random bits."""
    import secrets
    import time
    import uuid
    ms = int(time.time() * 1000)
    rand = secrets.randbits(74)
    value = (ms << 80) | (0x7 << 76) | ((rand >> 62) << 64) | (0b10 << 62) | (rand & ((1 << 62) - 1))
    return str(uuid.UUID(int=value))


def facts_sql(stage, digest, harvest, h, per_server, kind_id, known):
    """The facts of one build, as engine_mysql_service: proven for every variable listed, absent for every one known but
    not listed; a fact already in force with the same values left alone, one that changed superseded: the old row is
    pointed at the new one first (the reference is checked at commit), then the new one written, so one fact is in force
    for a subject on a build at every moment. A per-server value (the host's name, a uuid) differs on every fresh server
    by nature, so for such a variable its values are not compared."""
    build = f"(SELECT id FROM knowledge.builds WHERE digest = {q(digest)})"
    run = lambda n, probe: (f"(SELECT id FROM knowledge.probe_runs WHERE stage_run = {q(stage)} AND subject = (SELECT id FROM knowledge.subjects WHERE kind = {q(kind_id)} AND name = {q(n)}) "
                            f"AND probe = (SELECT id FROM knowledge.probes WHERE key = {q(probe)}))")
    s = []
    for n in sorted(known):
        subj = f"(SELECT id FROM knowledge.subjects WHERE kind = {q(kind_id)} AND name = {q(n)})"
        v = h["variables"].get(n)
        if v is None:
            vals = dict(state="absent", default_global=None, default_session=None, per_server=None, scope=None, min_value=None, max_value=None, value_source=None)
            runs = dict(set_global_run="NULL", set_session_run="NULL", persist_only_run="NULL")
        else:
            vals = dict(state="proven", default_global=v.get("global"), default_session=v.get("session"), per_server=n in per_server, scope=v["scope"],
                        min_value=v.get("min"), max_value=v.get("max"), value_source=v.get("source"))
            runs = dict(set_global_run=run(n, "variable.set_global") if "set_global" in v else "NULL",
                        set_session_run=run(n, "variable.set_session") if "set_session" in v else "NULL",
                        persist_only_run=run(n, "variable.persist_only") if "persist_only" in v else "NULL")
        cols = ", ".join(vals)
        compared = {c: x for c, x in vals.items() if not (vals["per_server"] and c in ("default_global", "default_session"))}
        same = " AND ".join(f"{c} IS NOT DISTINCT FROM {q(x)}" for c, x in compared.items())
        new_id = uuid7()
        in_force = f"subject = {subj} AND build = {build} AND superseded_by IS NULL"
        # 1: an in-force row that differs is pointed at the new row; 2: the new row is written where none is in force
        s.append(f"UPDATE engine_mysql.k_variables_at SET superseded_by = {q(new_id)} WHERE {in_force} AND NOT ({same});")
        s.append(f"INSERT INTO engine_mysql.k_variables_at (id, subject, build, written_by, harvest, {cols}, {', '.join(runs)}) "
                 f"SELECT {q(new_id)}, {subj}, {build}, {q(stage)}, {q(harvest)}, {', '.join(q(x) for x in vals.values())}, {', '.join(runs.values())} "
                 f"WHERE NOT EXISTS (SELECT 1 FROM engine_mysql.k_variables_at WHERE {in_force});")
    return "\n".join(s)


def kind_facts_sql(stage, digest, harvest, kind, kind_id, table, columns, x, known):
    """One kind's facts of one build, as engine_mysql_service, into its own table: proven for every subject the sweep
    listed, its values in the table's own columns; absent for every candidate the server refused as not there, and,
    when the sweep was complete, for every subject known of the kind (on any build) it did not list. columns is the
    table's {column: type}, read from the store; a harvested column the table lacks raises (the declaration and the
    schema disagree). A fact in force with the same state and values is left; one that changed is superseded."""
    data = [c for c in columns if c not in COMMON and not c.endswith("_run")]
    stray = sorted({c for rec in x["rows"].values() for c in rec} - set(data))
    if stray:
        raise RuntimeError(f"{kind}: the harvest has columns {table} lacks: {stray}")
    build = f"(SELECT id FROM knowledge.builds WHERE digest = {q(digest)})"
    runs = x.get("runs", {})
    names = set(x["rows"]) | set(x.get("absent", [])) | ((known - set(x["rows"])) if x["complete"] else set())
    lit = lambda c, v: f"{q(v)}::{columns[c]}"
    s = []
    for n in sorted(names):
        subj = f"(SELECT id FROM knowledge.subjects WHERE kind = {q(kind_id)} AND name = {q(n)})"
        rec = x["rows"].get(n)
        vals = {"state": "proven" if rec is not None else "absent", **{c: (rec or {}).get(c) for c in data}}
        run = "NULL"
        if "probe_run" in columns and n in runs:
            run = (f"(SELECT id FROM knowledge.probe_runs WHERE stage_run = {q(stage)} AND subject = {subj} "
                   f"AND probe = (SELECT id FROM knowledge.probes WHERE key = {q(runs[n]['probe'])}))")
        same = " AND ".join(f"{c} IS NOT DISTINCT FROM {lit(c, v)}" for c, v in vals.items())
        new_id = uuid7()
        in_force = f"subject = {subj} AND build = {build} AND superseded_by IS NULL"
        extra_c, extra_v = (", probe_run", f", {run}") if "probe_run" in columns else ("", "")
        s.append(f"UPDATE {table} SET superseded_by = {q(new_id)} WHERE {in_force} AND NOT ({same});")
        s.append(f"INSERT INTO {table} (id, subject, build, written_by, harvest, {', '.join(vals)}{extra_c}) "
                 f"SELECT {q(new_id)}, {subj}, {build}, {q(stage)}, {q(harvest)}, {', '.join(lit(c, v) for c, v in vals.items())}{extra_v} "
                 f"WHERE NOT EXISTS (SELECT 1 FROM {table} WHERE {in_force});")
    return "\n".join(s)


def main():
    images = [i for i in (arg("--builds") or "").split(",") if i]
    asked_by, reason = arg("--asked-by"), arg("--reason")
    if not images or not asked_by or not reason:
        print(__doc__)
        return 2
    t = Target()
    commit = subprocess.run(["git", "rev-parse", "HEAD"], cwd=ROOT, capture_output=True, text=True).stdout.strip() or "unknown"
    # a refresh still marked running is either alive (another refresher at work: this one refuses, below, by the
    # one-running index) or left by a process that died; only a person can tell, so it is closed as failed only with
    # --close-dead, its open stages with it. Nothing it half wrote is a fact (a stage writes its facts after its checks)
    running = t.value("knowledge_service", "SELECT coalesce(string_agg(id::text || ' (' || reason || ', since ' || started_at::text || ')', ', '), '') FROM knowledge.refreshes WHERE outcome = 'running';")
    if running and "--close-dead" not in sys.argv[1:]:
        print(f"FAIL  a refresh is running: {running}. If its process is gone, run again with --close-dead to close it as failed; nothing changed")
        return 1
    if running:
        t.value("knowledge_service", "UPDATE knowledge.stage_runs SET outcome = 'failed', ended_at = now(), message = 'its process died part way; closed with --close-dead' "
                "WHERE outcome = 'running';\nUPDATE knowledge.refreshes SET outcome = 'failed', ended_at = now() WHERE outcome = 'running';\nSELECT 1;")
        print(f"  closed as failed: {running}")
    rc, out, err = t.run("knowledge_service", f"INSERT INTO knowledge.refreshes (asked_by, reason, tools) VALUES ({q(asked_by)}, {q(reason)}, {q(commit)}) RETURNING id;")
    if rc:
        print(f"FAIL  a refresh could not open: {err.strip()[:400]}")
        return 1
    refresh = out.strip().splitlines()[-1]
    print(f"refresh {refresh}: {reason}")
    failed = None
    try:
        stage = open_stage(t, refresh, "find_builds", f"{TOOL} declarations")
        declarations(t, stage)
        dec = tomllib.load(open(DECLARATION, "rb"))
        tables = {k["key"]: k["facts"] for k in dec["kinds"]}
        kind_ids = dict(r.split("|", 1) for r in t.lines("knowledge_service", "SELECT key || '|' || id FROM knowledge.subject_kinds WHERE engine = 'mysql';"))
        columns = {}  # each facts table's own columns and their types, as the store has them
        for r in t.lines("engine_mysql_service", "SELECT table_name || '|' || column_name || '|' || data_type FROM information_schema.columns "
                         "WHERE table_schema = 'engine_mysql' AND table_name LIKE 'k\\_%' ORDER BY table_name, ordinal_position;"):
            tn, cn, ty = r.split("|")
            columns.setdefault(f"engine_mysql.{tn}", {})[cn] = ty
        missing = sorted(tb for tb in tables.values() if tb not in columns)
        if missing:
            raise RuntimeError(f"the declaration names facts tables the store lacks: {missing}")
        harvested = []
        for image in images:
            stage = open_stage(t, refresh, "harvest", "tools/mysql/mysql_harvest.py")
            try:
                digest = digest_of(image)
                first, second = mysql_harvest.harvest(image), mysql_harvest.harvest(image)
            except (RuntimeError, SystemExit) as e:
                fail_stage(t, stage, f"{image}: {e}")
                raise RuntimeError(f"{image}: the harvest stopped: {e}")
            probes, names, per_server = compare(first["variables"], second["variables"])
            kinds_differ = compare_kinds(first, second)
            line = mysql_harvest.line_of(first["version"][0])
            due = sorted({sw["kind"] for sw in dec["sweeps"] if mysql_harvest.applies(sw, line)})
            skipped = sorted(k for k in due if not first["kinds"].get(k, {}).get("harvested"))
            checks = [("two_runs_agree", not probes and not names and not kinds_differ,
                       f"variables: probe results differ {len(probes)} {probes[:5]}, in one run only {names[:5]}, per-server values {len(per_server)}; "
                       f"other kinds: {'; '.join(kinds_differ[:8]) or 'every kind, subject, value and probe outcome the same'}"),
                      ("script_reached_end", True, "every probe script of both runs reached its end marker (a run that did not raises and stops the harvest)"),
                      ("server_answering", first["variables"]["still_answering_after_probe"] and second["variables"]["still_answering_after_probe"], "the server answered after each probe script"),
                      ("every_sweep_ran", not skipped, f"{len(due)} sweeps declared for {first['version'][0]}: {', '.join(due)}; skipped: {', '.join(skipped) or 'none'}")]
            t.value("knowledge_service", "\n".join(f"INSERT INTO knowledge.verifications (stage_run, check_key, passed, found) VALUES ({q(stage)}, {q(k)}, {q(ok)}, {q(found)});" for k, ok, found in checks) + "\nSELECT 1;")
            bad = [k for k, ok, _ in checks if not ok]
            if bad:
                fail_stage(t, stage, f"{image}: checks failed: {', '.join(bad)}: {' | '.join(f for k, ok, f in checks if not ok)}")
                raise RuntimeError(f"{image}: checks failed: {', '.join(bad)}")
            harvests = dict(r.split("|", 1) for r in t.lines("knowledge_service", evidence_sql(stage, image, digest, first, kind_ids)))
            harvested.append((image, stage, digest, harvests, first, per_server))
            print(f"  harvested {image} {first['version'][0]}: {len(first['variables']['variables'])} variables, "
                  + ", ".join(f"{k} {len(x['rows'])}" for k, x in sorted(first["kinds"].items()))
                  + f"; two runs agree, {len(per_server)} per-server values")
        # the facts, once every build is harvested, so a subject of any build is known, and absent where a complete
        # harvest of another build does not list it
        known = {k: set(t.lines("knowledge_service", f"SELECT name FROM knowledge.subjects WHERE kind = {q(kid)};")) for k, kid in kind_ids.items()}
        for image, stage, digest, harvests, h, per_server in harvested:
            sql = [facts_sql(stage, digest, harvests["system_variable"], h["variables"], per_server, kind_ids["system_variable"], known["system_variable"])]
            sql += [kind_facts_sql(stage, digest, harvests[k], k, kind_ids[k], tables[k], columns[tables[k]], x, known[k])
                    for k, x in sorted(h["kinds"].items()) if x.get("harvested")]
            rc, out, err = t.run("engine_mysql_service", "\n".join(sql))
            if rc:
                fail_stage(t, stage, f"{image}: the facts were refused: {err.strip()[:600]}")
                raise RuntimeError(f"{image}: the facts were refused: {err.strip()[:300]}")
            n = int(t.value("engine_mysql_service", "SELECT " + " + ".join(f"(SELECT count(*) FROM {tb} WHERE written_by = {q(stage)})" for tb in sorted(set(tables.values()))) + ";"))
            t.value("knowledge_service", f"UPDATE knowledge.stage_runs SET outcome = 'passed', ended_at = now(), rows = {n} WHERE id = {q(stage)}; SELECT 1;")
            print(f"  facts of {image}: {n} rows written across {len(h['kinds']) + 1} kinds (facts in force unchanged are left)")
    except Exception as e:  # any stop ends the refresh failed, saying why, never left running
        failed = f"{type(e).__name__}: {e}"
    t.run("knowledge_service", f"UPDATE knowledge.refreshes SET outcome = {q('failed' if failed else 'stored')}, ended_at = now() WHERE id = {q(refresh)};")
    print(f"{'FAIL' if failed else 'pass'}  refresh {refresh}: {failed or 'stored'}")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
