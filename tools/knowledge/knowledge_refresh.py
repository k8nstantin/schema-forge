#!/usr/bin/env python3
"""The refresher: the one process that writes the engine's knowledge (docs/engine_knowledge.xml), run on demand only,
since harvesting starts servers of every build and is costly. It opens a refresh (knowledge.refreshes; one runs at a
time), writes the dimensions and the engine's declaration, then for each build asked for runs the system-variable
harvest twice on two fresh servers (tools/mysql/variables_harvest.py), verifies itself (the two runs agree on every
probe result; every probe script reached its end), and only then writes the evidence as knowledge_service (the build
and its image digest, the subjects, the harvest, every probe run with the server's own words) and the facts as
engine_mysql_service (engine_mysql.k_variables_at: proven where the build's own server listed a variable, absent
where a complete harvest of the build does not). Every stage and check is logged (knowledge.stage_runs,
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
import variables_harvest  # noqa: E402

TOOL = "tools/knowledge/knowledge_refresh.py"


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
    sql += [f"INSERT INTO knowledge.traits (engine, object_kind, key, table_name, column_name) VALUES ({q(e)}, {q(r['object_kind'])}, {q(r['key'])}, {q(r['table'])}, {q(r['column'])}) "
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


def evidence_sql(refresh, stage, image, digest, h, per_server, kind_id):
    """The build, the subjects, the harvest and every probe run, as knowledge_service; then the harvest's id."""
    build = h["version"][0]
    line = ".".join(build.split(".")[:2])
    pos = sum(int(x) * 1000 ** (3 - i) for i, x in enumerate(build.split(".")[:3]))
    s = [f"INSERT INTO knowledge.builds (engine_version, flavor, build, image, digest, position) VALUES ('mysql/{line}', 'mysql/mysql', {q(build)}, {q(image)}, {q(digest)}, {pos}) ON CONFLICT (digest) DO NOTHING;",
         f"UPDATE knowledge.stage_runs SET build = (SELECT id FROM knowledge.builds WHERE digest = {q(digest)}) WHERE id = {q(stage)};"]
    for n in sorted(h["variables"]):
        s.append(f"INSERT INTO knowledge.subjects (kind, name, first_seen) VALUES ({q(kind_id)}, {q(n)}, {q(stage)}) ON CONFLICT (kind, name) DO NOTHING;")
    s.append(f"INSERT INTO knowledge.harvests (stage_run, build, kind, rows, complete) VALUES ({q(stage)}, (SELECT id FROM knowledge.builds WHERE digest = {q(digest)}), {q(kind_id)}, {len(h['variables'])}, true);")
    for n, v in sorted(h["variables"].items()):
        for key, probe in (("set_global", "variable.set_global"), ("set_session", "variable.set_session"), ("persist_only", "variable.persist_only")):
            if key not in v:
                continue
            r = v[key]
            out = ("'accepted', NULL, NULL, NULL" if r is True else f"'refused', {r['errno']}, {q(r['sqlstate'])}, {q(r['message'])}")
            s.append("INSERT INTO knowledge.probe_runs (stage_run, probe, subject, build, outcome, errno, sqlstate, message) VALUES "
                     f"({q(stage)}, (SELECT id FROM knowledge.probes WHERE key = {q(probe)}), (SELECT id FROM knowledge.subjects WHERE kind = {q(kind_id)} AND name = {q(n)}), "
                     f"(SELECT id FROM knowledge.builds WHERE digest = {q(digest)}), {out});")
    s.append(f"SELECT id FROM knowledge.harvests WHERE stage_run = {q(stage)};")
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
        kind_id = t.value("knowledge_service", "SELECT id FROM knowledge.subject_kinds WHERE engine = 'mysql' AND key = 'system_variable';")
        harvested = []
        for image in images:
            stage = open_stage(t, refresh, "harvest", "tools/mysql/variables_harvest.py system_variable")
            try:
                digest = digest_of(image)
                first, second = variables_harvest.harvest(image), variables_harvest.harvest(image)
            except (RuntimeError, SystemExit) as e:
                fail_stage(t, stage, f"{image}: {e}")
                raise RuntimeError(f"{image}: the harvest stopped: {e}")
            probes, names, per_server = compare(first, second)
            checks = [("two_runs_agree", not probes and not names,
                       f"probe results differ {len(probes)} {probes[:5]}; variables in one run only {names[:5]}; per-server values {len(per_server)}"),
                      ("script_reached_end", True, "both runs' probe scripts reached their end marker (a run that did not raises and stops the harvest)"),
                      ("server_answering", first["still_answering_after_probe"] and second["still_answering_after_probe"], "the server answered after each probe script")]
            t.value("knowledge_service", "\n".join(f"INSERT INTO knowledge.verifications (stage_run, check_key, passed, found) VALUES ({q(stage)}, {q(k)}, {q(ok)}, {q(found)});" for k, ok, found in checks) + "\nSELECT 1;")
            bad = [k for k, ok, _ in checks if not ok]
            if bad:
                fail_stage(t, stage, f"{image}: checks failed: {', '.join(bad)}")
                raise RuntimeError(f"{image}: checks failed: {', '.join(bad)}")
            harvest = t.value("knowledge_service", evidence_sql(refresh, stage, image, digest, first, per_server, kind_id))
            harvested.append((image, stage, digest, harvest, first, per_server))
            print(f"  harvested {image} {first['version'][0]}: {len(first['variables'])} variables, two runs agree, {len(per_server)} per-server values")
        # the facts, once every build is harvested, so a variable of any build is known as absent on the others
        known = set().union(*(set(h["variables"]) for _, _, _, _, h, _ in harvested)) | set(
            t.value("knowledge_service", f"SELECT coalesce(string_agg(name, ' '), '') FROM knowledge.subjects WHERE kind = {q(kind_id)};").split())
        for image, stage, digest, harvest, h, per_server in harvested:
            rc, out, err = t.run("engine_mysql_service", facts_sql(stage, digest, harvest, h, per_server, kind_id, known))
            if rc:
                fail_stage(t, stage, f"{image}: the facts were refused: {err.strip()[:600]}")
                raise RuntimeError(f"{image}: the facts were refused: {err.strip()[:300]}")
            n = t.value("knowledge_service", f"SELECT count(*) FROM engine_mysql.k_variables_at WHERE written_by = {q(stage)};")
            t.value("knowledge_service", f"UPDATE knowledge.stage_runs SET outcome = 'passed', ended_at = now(), rows = {int(n)} WHERE id = {q(stage)}; SELECT 1;")
            print(f"  facts of {image}: {n} rows written ({len(h['variables'])} listed, the rest known and absent; facts in force unchanged are left)")
    except Exception as e:  # any stop ends the refresh failed, saying why, never left running
        failed = f"{type(e).__name__}: {e}"
    t.run("knowledge_service", f"UPDATE knowledge.refreshes SET outcome = {q('failed' if failed else 'stored')}, ended_at = now() WHERE id = {q(refresh)};")
    print(f"{'FAIL' if failed else 'pass'}  refresh {refresh}: {failed or 'stored'}")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
