#!/usr/bin/env python3
"""Proves the refresher (tools/knowledge/knowledge_refresh.py) on a store installed exactly as the installer installs it,
in a PostgreSQL 18 container: a refresh of the builds named harvests each twice with the one harvester, verifies
itself, and writes the dimensions, MySQL's declaration, the builds with their digests, the subjects, a harvest per kind,
every probe run and the facts of every kind with a sweep, each fact pointing at its stage run and its harvest; for every
kind on every build, by the same rules, a subject known on one build and not listed by another's complete harvest is
absent there, the proven facts are what the harvest listed, and a probe kind has one fact per probe run; facts known to
differ between 5.7 and 8.0 are checked in six kinds; a second refresh of the same builds writes no new fact in any kind;
and the log says so (two stored refreshes, every stage passed, every check passed). Prints a verdict per check and the
per-kind counts (build|complete|listed|subjects|in force|proven|without harvest|probe runs); exit 1 on any failure.

  python3 tools/knowledge/knowledge_refresh_proof.py [--builds mysql:5.7,mysql:8.0]
"""
import os
import subprocess
import sys
import tomllib

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
from sf.plugin_installer import install_all  # noqa: E402
from sf.store_container import Store  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))
DECLARATION = os.path.join(os.path.dirname(os.path.dirname(HERE)), "engines", "mysql", "knowledge_declaration.toml")
FAILS = []


def check(ok, what, detail=""):
    print(f"  {'pass' if ok else 'FAIL'}  {what}" + ("" if ok else f": {str(detail).strip()[:400]}"))
    if not ok:
        FAILS.append(what)


def main(argv):
    # a build's place and flavor, from the server's own words: a flavor's suffix sorts with its version
    sys.path.insert(0, HERE)
    from knowledge_refresh import build_position, flavor_of
    dec0 = tomllib.load(open(DECLARATION, "rb"))
    check(build_position("8.0.46-37") == build_position("8.0.46") == 8000046000 and build_position("9.7.4") > build_position("8.4.13"),
          "a build's position from its version's numbers only: Percona's 8.0.46-37 sorts as 8.0.46", (build_position("8.0.46-37"), build_position("8.0.46")))
    check(flavor_of({"version": ["8.0.46-37", "Percona Server (GPL), Release 37"]}, dec0) == "mysql/percona"
          and flavor_of({"version": ["8.0.46", "MySQL Community Server - GPL"]}, dec0) == "mysql/mysql",
          "a build's flavor from its own @@version_comment, by the declaration's flavors")
    builds = argv[argv.index("--builds") + 1] if "--builds" in argv else "mysql:5.7,mysql:8.0"
    images = builds.split(",")
    with Store(name="sf-knowledge-refresh") as store:
        install_all(store)

        def refresh(reason):
            return subprocess.run([sys.executable, os.path.join(HERE, "knowledge_refresh.py"), "--builds", builds, "--asked-by", "the proof",
                                   "--reason", reason, "--container", store.name], capture_output=True, text=True)

        first = refresh("the proof: first refresh")
        print("\n".join("    " + l for l in first.stdout.strip().splitlines()))
        check(first.returncode == 0 and "pass  refresh" in first.stdout, "a refresh of " + builds + " is stored", first.stdout + first.stderr)
        v = lambda sql: store.value(sql)
        check(v("SELECT count(*) FROM knowledge.dimensions") == "21", "the 21 dimensions are written", v("SELECT count(*) FROM knowledge.dimensions"))
        dec = tomllib.load(open(DECLARATION, "rb"))
        check(v("SELECT count(*) FROM knowledge.subject_kinds WHERE engine = 'mysql'") == str(len(dec["kinds"])), f"MySQL's {len(dec['kinds'])} declared kinds of subject are written")
        check(v("SELECT count(*) FROM knowledge.traits WHERE engine = 'mysql'") == str(len(dec["traits"])), f"MySQL's {len(dec['traits'])} declared traits are written")
        check(v("SELECT count(*) FROM knowledge.probes") == str(len(dec["probes"])), f"the {len(dec['probes'])} declared probes are written")
        check(v("SELECT count(*) FROM knowledge.builds") == str(len(images)), f"{len(images)} builds, each with its image digest", v("SELECT string_agg(build || ' ' || digest, ', ') FROM knowledge.builds"))
        swept = {sw["kind"] for sw in dec["sweeps"]} | {"system_variable"}
        check(v("SELECT count(DISTINCT k.key) FROM knowledge.harvests h JOIN knowledge.subject_kinds k ON k.id = h.kind") == str(len(swept)),
              f"every one of the {len(swept)} kinds with a sweep is harvested on some build", v("SELECT string_agg(DISTINCT k.key, ' ') FROM knowledge.harvests h JOIN knowledge.subject_kinds k ON k.id = h.kind"))
        # every kind, every build, by the same rules: one fact in force per subject a complete harvest decides; the
        # proven ones are what the harvest listed; a probe kind's every fact points at its probe run
        facts, bad = 0, []
        for k in dec["kinds"]:
            tb = k["facts"]
            facts += int(v(f"SELECT count(*) FROM {tb} WHERE superseded_by IS NULL"))
            rows = store.value(f"""SELECT coalesce(string_agg(concat_ws('|', b.build, h.complete, h.rows,
                       (SELECT count(*) FROM knowledge.subjects s WHERE s.kind = h.kind),
                       (SELECT count(*) FROM {tb} f WHERE f.build = h.build AND f.superseded_by IS NULL),
                       (SELECT count(*) FROM {tb} f WHERE f.build = h.build AND f.superseded_by IS NULL AND f.state = 'proven'),
                       (SELECT count(*) FROM {tb} f WHERE f.build = h.build AND f.superseded_by IS NULL AND f.harvest IS NULL),
                       (SELECT count(*) FROM knowledge.probe_runs r WHERE r.build = h.build AND r.subject IN (SELECT id FROM knowledge.subjects s WHERE s.kind = h.kind)
                          AND r.stage_run = h.stage_run)), ' '), '')
                       FROM knowledge.harvests h JOIN knowledge.builds b ON b.id = h.build JOIN knowledge.subject_kinds sk ON sk.id = h.kind
                       WHERE sk.key = '{k['key']}' AND h.stage_run IN (SELECT id FROM knowledge.stage_runs WHERE refresh =
                         (SELECT id FROM knowledge.refreshes ORDER BY started_at LIMIT 1))""")
            for r in rows.split():
                build, complete, listed, subjects, in_force, proven, no_harvest, runs = r.split("|")
                if complete == "t" and in_force != subjects:
                    bad.append(f"{k['key']} {build}: {in_force} facts in force, {subjects} subjects known")
                if proven != listed:
                    bad.append(f"{k['key']} {build}: {proven} proven, {listed} listed")
                if no_harvest != "0":
                    bad.append(f"{k['key']} {build}: {no_harvest} facts without their harvest")
                if complete == "f" and k["key"] != "system_variable" and in_force != runs:
                    bad.append(f"{k['key']} {build}: {in_force} facts in force, {runs} probe runs")
            print(f"    {k['key']:16} {rows or '(no harvest on any build: no sweep declared for it yet)'}")
        check(not bad, "every kind on every build: one fact in force per subject its complete harvest decides, the proven ones what it listed, "
              "each fact pointing at its harvest, a probe kind's facts one per probe run", "; ".join(bad[:8]))
        if "mysql:5.7" in images and "mysql:8.0" in images:
            def state(tb, name, line):
                return v(f"""SELECT f.state || coalesce(':' || {'f.accepted::text' if tb == 'engine_mysql.k_syntax_at' else 'NULL'}, '') FROM {tb} f
                             JOIN knowledge.builds b ON b.id = f.build JOIN knowledge.subjects s ON s.id = f.subject
                             WHERE s.name = '{name}' AND b.build LIKE '{line}.%' AND f.superseded_by IS NULL""") or "none"
            for tb, name, want57, want80 in (("engine_mysql.k_privileges_at", "Create role", "absent", "proven"),
                                              ("engine_mysql.k_collations_at", "utf8mb4_0900_ai_ci", "absent", "proven"),
                                              ("engine_mysql.k_sql_mode_flags_at", "NO_AUTO_CREATE_USER", "proven", "absent"),
                                              ("engine_mysql.k_functions_at", "PASSWORD", "proven", "absent"),
                                              ("engine_mysql.k_syntax_at", "common_table_expression", "proven:false", "proven:true"),
                                              ("engine_mysql.k_keywords_at", "SELECT", "none", "proven")):
                got = (state(tb, name, "5.7"), state(tb, name, "8.0"))
                check(got == (want57, want80), f"{name} ({tb.split('.k_')[1][:-3]}): {want57} on 5.7, {want80} on 8.0, as each server said", got)
        runs = v("SELECT count(*) FROM knowledge.probe_runs")
        check(int(runs) > 0 and v("SELECT count(*) FROM knowledge.probe_runs WHERE outcome = 'refused' AND message IS NULL") == "0",
              f"every probe run is stored, each refusal with the server's message ({runs} runs)")
        if "mysql:5.7" in images and "mysql:8.0" in images:
            es = v("""SELECT string_agg(b.build || '=' || f.default_global, ' ' ORDER BY b.position) FROM engine_mysql.k_variables_at f
                      JOIN knowledge.builds b ON b.id = f.build JOIN knowledge.subjects s ON s.id = f.subject WHERE s.name = 'event_scheduler' AND f.superseded_by IS NULL""")
            check(es.endswith("=ON") and "=OFF" in es, f"event_scheduler is OFF on 5.7 and ON on 8.0, as each server said ({es})", es)
            gone = v("""SELECT f.state FROM engine_mysql.k_variables_at f JOIN knowledge.builds b ON b.id = f.build JOIN knowledge.subjects s ON s.id = f.subject
                        WHERE s.name = 'show_compatibility_56' AND b.build LIKE '8.0.%' AND f.superseded_by IS NULL""")
            check(gone == "absent", "show_compatibility_56, a 5.7 variable, is absent on 8.0", gone)
        check(v("SELECT count(*) FROM knowledge.verifications WHERE NOT passed") == "0", "every self-check passed")
        second = refresh("the proof: the same builds again")
        check(second.returncode == 0, "a second refresh of the same builds is stored", second.stdout + second.stderr)
        total = sum(int(v(f"SELECT count(*) FROM {k['facts']}")) for k in dec["kinds"])
        check(total == facts, f"it writes no new fact in any kind: the {facts} facts in force are the same", total)
        check(v("SELECT string_agg(outcome, ' ') FROM knowledge.refreshes") == "stored stored", "the log: two refreshes, both stored")
        check(v("SELECT count(*) FROM knowledge.stage_runs WHERE outcome <> 'passed'") == "0", "the log: every stage passed")
        # a refresh still marked running (alive elsewhere, or left by a process that died): a new one refuses and
        # changes nothing; with --close-dead it closes it as failed and runs
        store.sql("BEGIN; SET ROLE knowledge_service; INSERT INTO knowledge.refreshes (asked_by, reason, tools) VALUES ('another', 'still running', 'x'); COMMIT;")
        third = refresh("the proof: while another runs")
        check(third.returncode != 0 and "a refresh is running" in third.stdout and v("SELECT count(*) FROM knowledge.refreshes") == "3",
              "while a refresh runs, a new one refuses and changes nothing", third.stdout + third.stderr)
        fourth = subprocess.run([sys.executable, os.path.join(HERE, "knowledge_refresh.py"), "--builds", images[0], "--asked-by", "the proof",
                                 "--reason", "the proof: the dead one closed", "--container", store.name, "--close-dead"], capture_output=True, text=True)
        check(fourth.returncode == 0 and v("SELECT outcome FROM knowledge.refreshes WHERE reason = 'still running'") == "failed",
              "with --close-dead, the one left running is closed as failed and the new refresh is stored", fourth.stdout + fourth.stderr)
    print(f"{'FAIL' if FAILS else 'pass'}  the refresher: {len(FAILS)} findings")
    return 1 if FAILS else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
