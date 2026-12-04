#!/usr/bin/env python3
"""The proof of tools/local/schema_update.py, the schema deployment, on containers alone: a store standing in for the
owner's local one (its bootstrap superuser named calexander, a postgres role that cannot sign in, a superuser dba, a
server on a language's libc locale, its default databases owned by dba, its own superuser with no password, a parameter
changed from its default, an extension the image does not package, as the owner's), installed by an earlier release
(94f8517 by default) and holding a design kept as seed; then the whole circle as the owner and Claude run it:
  1. the owner's first run: the local store copied into before, proved identical; nothing deployed
  2. the circle, once (--circles N to repeat it): --test (before copied into tested, deployed to: the seed dumped,
     everything erased, the server verified bare (its own superuser and dba alone: the postgres role made by hand goes),
     the source installed, the seed loaded, checked); the owner's run (the local store proved still
     before, deployed to the same way, copied into after, after identical to tested but for what each install makes,
     after made before); the seed's rows the same, ids included, after every circle
  3. the owner's run with nothing tested since: refused, nothing changed
  4. --test, then the local store changed by hand: the owner's run names it and deploys nothing
  5. --copy: the store copied into before afresh; --test and the owner's run pass on it
  6. a log for every run, in the state's logs/ folder
  7. --verify (also the last step of every owner's run): a fresh dump of the local store into after, compared with
     before (identical), the local store against the source files, its QA, and the spec, advisory; then the store
     changed by hand, which --verify names and fails on
  8. --circle: the whole circle in one run, the password given once and drop typed once: copy, test, deploy, verify
  9. a file under schema/ git does not track: the circle refuses it, nothing changed (the committed source alone)
 10. the deep QA on a store with a grant changed by hand: it fails, and the probe the grant lets through leaves nothing
  0. (after 1) the schema QA's gate: with no finding accepted (an empty accepted file), the source has findings open
     and --test copies nothing; the circle then runs with the repository's accepted file, as the owner's runs do,
     through every gate (schema QA and the product against the spec)
Every run of the deployment prints its whole output to the screen, step by step, as it ran. Its state, its logs and the
proof's own log are kept in ~/schema-forge-lab-private/schema-update/proofs/<time>/ (mode 700). The worktree goes
after; the containers go too, unless --keep: then they stay, named with their ports, to read and compare.

  python3 tools/local/test_schema_update.py [--installed-by 94f8517] [--circles 1] [--keep]
"""
import os
import secrets
import socket
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
sys.path.insert(0, os.path.dirname(HERE))
from sf.store_container import IMAGE, docker  # noqa: E402

PREFIX = "sf-tsu-"


def arg(name, default):
    a = sys.argv[1:]
    return a[a.index(name) + 1] if name in a and a.index(name) + 1 < len(a) else default


def free_port():
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        return str(s.getsockname()[1])


def main():
    installed_by, circles, keep = arg("--installed-by", "94f8517"), int(arg("--circles", "1")), "--keep" in sys.argv[1:]
    name, port, boot_pw, dba_pw = f"{PREFIX}local", free_port(), secrets.token_urlsafe(24), secrets.token_urlsafe(24)
    bad, trees = [], []
    # the proof's folder, kept: the deployment's state and every run's log, and this proof's own log
    tmp = os.path.expanduser(f"~/schema-forge-lab-private/schema-update/proofs/{time.strftime('%Y%m%dT%H%M%SZ', time.gmtime())}")
    os.makedirs(tmp, mode=0o700)
    proof_log = open(os.path.join(tmp, "proof.log"), "w", encoding="utf-8")
    os.chmod(proof_log.name, 0o600)

    def say(text):
        print(text, flush=True)
        proof_log.write(text + "\n")
        proof_log.flush()

    def check(ok, what, out=""):
        say(f"  {'pass' if ok else 'FAIL'}  {what}")
        if not ok:
            say("    " + out.strip()[-3000:].replace("\n", "\n    "))
            bad.append(what)

    def local_sql(sql, user="dba", db="schema_forge"):
        return docker("exec", "-i", name, "psql", "-X", "-At", "-U", user, "-d", db, "-v", "ON_ERROR_STOP=1", "-q", stdin=sql)

    docker("rm", "-f", "-v", name)
    r = docker("run", "-d", "--name", name, "-p", f"127.0.0.1:{port}:5432", "-e", "POSTGRES_USER=calexander", "-e", f"POSTGRES_PASSWORD={boot_pw}",
               "-e", "POSTGRES_DB=postgres", "-e", "POSTGRES_INITDB_ARGS=--locale=en_US.UTF-8 --encoding=UTF8", IMAGE)
    if r.returncode:
        raise SystemExit(f"docker run: {r.stderr.strip()}")
    say(f"== the proof's folder: {tmp}")
    with proof_log:  # the proof's log closed even when the proof stops part way
        try:
            for _ in range(480):
                if docker("exec", name, "psql", "-U", "calexander", "-d", "postgres", "-Atc", "SELECT 1").stdout.strip() == "1":
                    break
                time.sleep(0.25)
            time.sleep(1)
            docker("exec", "-i", name, "psql", "-U", "calexander", "-d", "postgres", "-v", "ON_ERROR_STOP=1",
                   stdin=f"CREATE ROLE postgres NOLOGIN; CREATE ROLE dba SUPERUSER LOGIN PASSWORD '{dba_pw}'; ALTER SYSTEM SET work_mem = '8MB';"
                         # as the owner's store: the default databases owned by dba, the server's own superuser with no password
                         "ALTER DATABASE postgres OWNER TO dba; ALTER DATABASE template0 OWNER TO dba; ALTER DATABASE template1 OWNER TO dba;"
                         "ALTER ROLE calexander PASSWORD NULL;")
            # an extension the image does not package, as the owner's Homebrew holds ten (plperl, pltcl and theirs): the
            # copies must name it, never fail on it
            sharedir = docker("exec", name, "pg_config", "--sharedir").stdout.strip()
            docker("exec", "-u", "root", "-i", name, "sh", "-c", f"cat > {sharedir}/extension/sf_only_here.control",
                   stdin="comment = 'an extension only this server packages'\ndefault_version = '1.0'\n")
            docker("restart", name)
            for _ in range(480):
                if docker("exec", name, "psql", "-U", "dba", "-d", "postgres", "-Atc", "SHOW work_mem").stdout.strip() == "8MB":
                    break
                time.sleep(0.25)
            accounts = os.path.join(tmp, "local-accounts.env")
            env = dict({k: v for k, v in os.environ.items() if k not in ("SF_ROOT_PASSWORD", "PGPASSWORD", "SF_LOCAL_PASSWORD", "SF_CONFIRM")},
                       SF_ROOT_PASSWORD=dba_pw)
            tree = os.path.join(tmp, f"tree-{installed_by}")
            r = subprocess.run(["git", "worktree", "add", "--detach", tree, installed_by], cwd=ROOT, capture_output=True, text=True)
            if r.returncode:
                raise SystemExit(f"git worktree add {installed_by}: {r.stderr.strip()}")
            trees.append(tree)
            out = subprocess.run([sys.executable, os.path.join(tree, "tools", "local", "schema_forge_install.py"), "--host", "127.0.0.1", "--port", port,
                                  "--user", "dba", "--accounts-file", accounts], capture_output=True, text=True, env=env)
            last = (out.stdout.strip().splitlines() or ["(nothing)"])[-1]
            check(out.returncode == 0 and last.startswith("pass"), f"the stand-in local store installed by {installed_by}, as dba: {last}", out.stdout + out.stderr)
            # a design kept as seed (a sample schema a person imported), and the seed file naming it
            made = local_sql("INSERT INTO cortex.designs (name, engine, engine_version, flavor) VALUES ('shop', 'mysql', '8.0', 'mysql');"
                             "INSERT INTO cortex.branches (design, name) SELECT id, 'main' FROM cortex.designs WHERE name = 'shop';")
            check(made.returncode == 0, "a design kept as seed written to the stand-in local store", made.stderr)
            seed_rows = "SELECT d.id || ' ' || d.name || ' ' || b.id || ' ' || b.name FROM cortex.designs d JOIN cortex.branches b ON b.design = d.id ORDER BY 1;"
            kept = local_sql(seed_rows).stdout.strip()
            seed = os.path.join(tmp, "deployment_seed.toml")
            open(seed, "w").write('designs = ["shop"]\ntables = []\n')
            state = os.path.join(tmp, "state")

            tool = [sys.executable, os.path.join(HERE, "schema_update.py"), "--local-host", "127.0.0.1", "--local-port", port,
                    "--state", state, "--prefix", PREFIX, "--accounts-file", accounts, "--seed", seed, "--any-branch"]
            owner_env = dict({k: v for k, v in env.items() if k != "SF_ROOT_PASSWORD"}, SF_LOCAL_PASSWORD=dba_pw, SF_CONFIRM="DROP")

            def step(extra=()):
                """One run of the deployment, as the owner or Claude runs it; its whole output printed as it ran."""
                say(f"\n== run: schema_update.py {' '.join(extra) or '(the owner, no flag)'}")
                out = subprocess.run(tool + list(extra), capture_output=True, text=True, env=owner_env)
                said = out.stdout + out.stderr
                say("    " + said.rstrip().replace("\n", "\n    "))
                say(f"== exit {out.returncode}")
                return out, said

            out, said = step()
            check(out.returncode == 0 and "pass  before:" in said and f"pass  {PREFIX}before is identical to" in said
                  and "available sf_only_here" in said,
                  "1. the owner's first run: the local store copied into before, identical; nothing deployed", said)
            # the schema QA's gate: while the source has findings open, --test copies nothing; then the proof accepts every
            # finding in a file of its own (never the repository's), to go on through the circle
            # with no finding accepted (an empty accepted file), the source has findings open: the gate must refuse
            none = os.path.join(tmp, "none.toml")
            qa = subprocess.run([sys.executable, os.path.join(HERE, "schema_consistency_check.py"), "--source", "--no-log",
                                 "--accepted", none], capture_output=True, text=True)
            say("    " + (qa.stdout + qa.stderr).rstrip().replace("\n", "\n    "))
            if qa.returncode:
                out, said = step(["--test", "--qa-accepted", none])
                check(out.returncode != 0 and "the source has schema QA findings open: nothing copied" in said
                      and f"{PREFIX}tested" not in docker("ps", "-a", "--format", "{{.Names}}").stdout,
                      "0. the schema QA's gate: with findings open in the source, --test copies nothing, deploys nothing", said)
            else:
                check(False, "0. the gate's refusal: the source has no finding even with none accepted, so the proof cannot show it", qa.stdout)
            # the circle then runs with the repository's own accepted file, as the owner's runs do
            for n in range(1, circles + 1):
                out, said = step(["--test"])
                check(out.returncode == 0 and "pass  tested:" in said and f"pass  {PREFIX}tested is identical to {PREFIX}before" in said
                      and "the seed loaded: 2 rows" in said and "== schema QA of the source" in said and f"== schema QA of {PREFIX}tested" in said,
                      f"2. circle {n}: --test: the source's QA, before copied into tested, deployed to, the seed's 2 rows loaded, tested's QA", said)
                out, said = step()
                ran = (out.returncode == 0 and "pass  the local store has the change of" in said and f"pass  {PREFIX}after is identical to {PREFIX}tested" in said
                       and f"pass  {PREFIX}before against {PREFIX}after: exactly the change tested" in said
                       and "== schema QA of the local store" in said
                       and "== STAGE 3 of 4" in said and "== STAGE 4 of 4" in said and f"pass  verify: {PREFIX}after, a fresh dump of the local store, identical to {PREFIX}before" in said
                       and "the local store exactly the lock" in said and "exactly the source installed afresh" in said
                       and "pass  the seed:" in said and "the deep QA pass, the store left as it was" in said)
                check(ran, f"2. circle {n}: the owner's run: deployed to the local store, after identical to tested, after made before, then verified", said)
                names = sorted(x for x in docker("ps", "-a", "--format", "{{.Names}}").stdout.split() if x.startswith(PREFIX))
                # rotated forward: before alone (the store as deployed); tested, the old before and the verify's after gone
                check(ran and names == [f"{PREFIX}before", f"{PREFIX}local"], f"2. circle {n}: the containers roll forward, before alone kept: {names}")
                check(local_sql(seed_rows).stdout.strip() == kept, f"2. circle {n}: the seed's rows the same in the local store, ids included")
            out, said = step()
            check(out.returncode != 0 and "is not tested yet" in said and "nothing changed" in said,
                  "3. the owner's run with nothing tested since: refused, nothing changed", said)
            out, said = step(["--test"])
            check(out.returncode == 0 and "pass  tested:" in said, "4. --test again", said)
            local_sql("GRANT INSERT ON cortex.designs TO cortex_reader;")
            out, said = step()
            check(out.returncode != 0 and "the local store changed since it was copied" in said and "cortex.designs" in said
                  and "== the run, stage by stage (FAIL)" in said and "FAIL  STAGE 3 of 4" in said and "STAGE 4 of 4  verify  not run" in said,
                  "4. the local store changed by hand (a grant): the owner's run names it, deploys nothing, its summary says stage 3 failed and 4 never ran", said)
            local_sql("REVOKE INSERT ON cortex.designs FROM cortex_reader;")  # the store put back as the repository has it
            out, said = step(["--copy"])
            check(out.returncode == 0 and "pass  before:" in said, "5. --copy: the local store copied into before afresh, identical", said)
            out, said = step(["--test"])
            out2, said2 = step()
            check(out.returncode == 0 and out2.returncode == 0 and "pass  the local store has the change of" in said2,
                  "5. --test and the owner's run on the fresh before: pass", said + said2)
            # 7. --verify, the owner's check after a deploy: a fresh dump of the local store into after, compared with
            # before, then after's QA and the spec; then the store changed by hand, which --verify must name and fail on
            out, said = step(["--verify"])
            check(out.returncode == 0 and f"pass  verify: {PREFIX}after, a fresh dump of the local store, identical to {PREFIX}before" in said
                  and "the local store exactly the lock" in said and "pass  the source is definitions alone" in said
                  and "pass  every object of" in said and "schema-only dump is the source's, line for line" in said
                  and "the deep QA pass, the store left as it was" in said
                  and f"== schema QA of {PREFIX}after" in said and f"== {PREFIX}after against the spec" in said and "== advisory: the spec against the schema" in said
                  and f"{PREFIX}before" in docker("ps", "--format", "{{.Names}}").stdout and f"{PREFIX}after" not in docker("ps", "-a", "--format", "{{.Names}}").stdout,
                  "7. --verify: a fresh dump of the local store into after, identical to before, exactly the lock and the source installed afresh, its QA and the deep QA pass, the spec advisory; passed, before alone kept", said)
            local_sql("GRANT INSERT ON cortex.designs TO cortex_reader;")
            out, said = step(["--verify"])
            check(out.returncode != 0 and "NOT identical to" in said and "cortex.designs" in said
                  and f"{PREFIX}after" in docker("ps", "--format", "{{.Names}}").stdout,
                  "7. --verify with the local store changed by hand (a grant): after differs from before, named, the run fails, both kept to read", said)
            local_sql("REVOKE INSERT ON cortex.designs FROM cortex_reader;")
            # 10. the deep QA on a store whose grant was changed by hand: a probe the grant lets through (cortex_reader
            # making a design) is rolled back, so the QA fails and leaves the store's designs exactly as they were (before
            # its probes were rolled back, this left one behind: the proof's run of 2026-12-04T17:18Z)
            local_sql("GRANT INSERT ON cortex.designs TO cortex_reader;")
            designs_before = local_sql("SELECT string_agg(id::text, ',' ORDER BY id) FROM cortex.designs;").stdout.strip()
            qa_run = subprocess.run([sys.executable, os.path.join(HERE, "installed_schema_qa.py"), "--host", "127.0.0.1", "--port", port,
                                     "--accounts-file", accounts], capture_output=True, text=True, env=env)
            say("    " + (qa_run.stdout + qa_run.stderr).rstrip().replace("\n", "\n    "))
            designs_after = local_sql("SELECT string_agg(id::text, ',' ORDER BY id) FROM cortex.designs;").stdout.strip()
            local_sql("REVOKE INSERT ON cortex.designs FROM cortex_reader;")
            check(qa_run.returncode != 0 and "FAIL  cortex_reader may not make a design" in qa_run.stdout and designs_after == designs_before,
                  "10. the deep QA on a store with a grant changed by hand: it fails, and its probe let through leaves nothing behind",
                  f"designs before {designs_before}, after {designs_after}")
            # 9. a file under schema/ git does not track is never deployed: the run refuses, nothing changed
            probe = os.path.join(ROOT, "schema", "untracked_probe_of_the_proof.sql")
            try:
                open(probe, "w").write("-- written by tools/local/test_schema_update.py and removed by it\n")
                out, said = step(["--circle"])
            finally:
                os.remove(probe)
            check(out.returncode != 0 and "changes not committed: nothing changed" in said,
                  "9. a file under schema/ git does not track: the circle refuses, nothing changed", said)
            # 8. --circle, the owner's whole circle in one run (the password given once, drop typed once): before copied
            # afresh, the change tested on a copy, deployed to the local store, verified
            out, said = step(["--circle"])
            check(out.returncode == 0 and "pass  before: the local store copied" in said and "pass  tested:" in said
                  and "pass  the local store has the change of" in said and f"pass  verify: {PREFIX}after, a fresh dump of the local store, identical to {PREFIX}before" in said
                  and said.count("the seed dumped:") == 2 and local_sql(seed_rows).stdout.strip() == kept
                  and all(f"== STAGE {n} of 4" in said for n in (1, 2, 3, 4)) and "== the run, stage by stage (pass)" in said
                  and all(f"pass  STAGE {n} of 4" in said for n in (1, 2, 3, 4)),
                  "8. --circle: copied, tested on a copy, deployed once, verified, in one run, each stage marked and summed up; the seed's rows the same", said)
            logs = sorted(f for f in os.listdir(os.path.join(state, "logs")) if f.endswith(".log"))
            check(len(logs) >= 2 * circles + 6 and all(os.stat(os.path.join(state, "logs", f)).st_mode & 0o777 == 0o600 for f in logs),
                  f"6. a log for every run, mode 600 ({len(logs)} logs)")
        finally:
            for n in docker("ps", "-a", "--format", "{{.Names}}").stdout.split():
                if n.startswith(PREFIX):
                    if keep:
                        say(f"  kept  {n}: {docker('port', n).stdout.strip()}")
                    else:
                        docker("rm", "-f", "-v", n)
            for t in trees:
                subprocess.run(["git", "worktree", "remove", "--force", t], cwd=ROOT, capture_output=True)
            subprocess.run(["git", "worktree", "prune"], cwd=ROOT, capture_output=True)
        if not keep:
            left = [n for n in docker("ps", "-a", "--format", "{{.Names}}").stdout.split() if n.startswith(PREFIX)]
            check(not left, f"no container left behind ({left or 'none'})")
        say(f"{'pass' if not bad else 'FAIL'}  schema update: {len(bad)} findings; every run's log in {tmp}")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
