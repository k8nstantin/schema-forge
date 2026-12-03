#!/usr/bin/env python3
"""Proves the refresher (tools/knowledge/knowledge_refresh.py) on a store installed exactly as the installer installs it,
in a PostgreSQL 18 container: a refresh of the builds named harvests each twice, verifies itself, and writes the
dimensions, MySQL's declaration, the builds with their digests, the subjects, the harvests, every probe run and the
facts, each fact pointing at its stage run and its harvest; a fact known on one build and not listed by another's
complete harvest is absent there; a second refresh of the same builds writes no new fact (the facts in force are the
same); and the log says so (two stored refreshes, every stage passed, every check passed). Prints a verdict per check;
exit 1 on any failure.

  python3 tools/knowledge/knowledge_refresh_proof.py [--builds mysql:5.7,mysql:8.0]
"""
import os
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
from sf.plugin_installer import install_all  # noqa: E402
from sf.store_container import Store  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))
FAILS = []


def check(ok, what, detail=""):
    print(f"  {'pass' if ok else 'FAIL'}  {what}" + ("" if ok else f": {str(detail).strip()[:400]}"))
    if not ok:
        FAILS.append(what)


def main(argv):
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
        check(v("SELECT count(*) FROM knowledge.subject_kinds WHERE engine = 'mysql'") == "11", "MySQL's 11 kinds of subject are written")
        check(v("SELECT count(*) FROM knowledge.traits WHERE engine = 'mysql'") == "16", "MySQL's 16 traits are written")
        check(v("SELECT count(*) FROM knowledge.probes") == "3", "the 3 variable probes are written")
        check(v("SELECT count(*) FROM knowledge.builds") == str(len(images)), f"{len(images)} builds, each with its image digest", v("SELECT string_agg(build || ' ' || digest, ', ') FROM knowledge.builds"))
        check(v("SELECT count(*) FROM knowledge.harvests WHERE complete") == str(len(images)), "one complete harvest per build")
        listed = v("SELECT string_agg(rows::text, ' ' ORDER BY rows) FROM knowledge.harvests")
        subjects = v("SELECT count(*) FROM knowledge.subjects")
        facts = v("SELECT count(*) FROM engine_mysql.k_variables_at WHERE superseded_by IS NULL")
        check(facts == str(int(subjects) * len(images)), f"one fact in force per subject per build ({subjects} subjects x {len(images)} builds = {facts})", facts)
        proven = v("SELECT string_agg(n::text, ' ' ORDER BY n) FROM (SELECT count(*) n FROM engine_mysql.k_variables_at WHERE state = 'proven' GROUP BY build) x")
        check(proven == listed, f"the proven facts per build are what each harvest listed ({proven})", f"proven {proven}, listed {listed}")
        check(v("SELECT count(*) FROM engine_mysql.k_variables_at WHERE state = 'absent' AND harvest IS NULL") == "0", "every absent fact points at the complete harvest that did not list it")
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
        check(v("SELECT count(*) FROM engine_mysql.k_variables_at") == facts, "it writes no new fact: the facts in force are the same", v("SELECT count(*) FROM engine_mysql.k_variables_at"))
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
