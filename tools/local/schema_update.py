#!/usr/bin/env python3
"""The schema deployment, the circle of trust (the owner, 2026-12-03): spec → source → container → the owner's local
store → container → compared with the source and the spec; the same steps on the container and on the store. A deployment does not migrate a store: it dumps the seed
(schema/deployment_seed.toml, the only data kept), erases everything but the server's own superuser and dba and
verifies the server bare, installs the source, loads the seed back, checks the store against the repository object by
object, and ends with the spec against the schema (tools/spec_schema_check.py). The same deep QA gates the circle at
four points, the schema QA (tools/local/schema_consistency_check.py) and the product against the spec
(tools/local/spec_product_check.py) each time: the source, installed into a container of its own, before any copy is
made; the tested copy before the owner's store is touched; the copy taken after it; the owner's store at the end. A
finding is fixed in the spec and the source, or accepted by the owner, with its reason and its decision, in
schema/schema_consistency_accepted.toml.
Three containers roll, each an exact copy of a store:

  before  the local store as it is now, copied from it and proved identical
  tested  before, copied again, deployed to, every check run on it
  after   the local store copied again once the owner deployed to it, compared with tested; when the two are
          identical it becomes before for the next change, and before and tested are dropped

Identical means in every way: the server's version, every parameter, the template and every database's encoding,
locale and grants, how text sorts, every role with its attributes, membership, settings, password hash and the order
it was made in, schema_forge's whole schema-only dump, every object of it and every row of every table and sequence.
What differs is named by every run, never hidden: the connection (host, port), the dba password, the server's file
places, the operating system each server runs on (its version string, its catalog of locales, a locale's name where
both sort alike), and what each install makes for itself: the service accounts' passwords, the times of the rows the
seed or a deployment writes.

  python3 tools/local/schema_update.py            the owner, on main after a merge: the dba password asked once,
                                                  never stored or printed. The first run only copies the local store
                                                  into before; every later run proves the local store is before still,
                                                  deploys the commit tested (it asks to type drop), copies
                                                  the store into after and compares it with tested, then verifies
  python3 tools/local/schema_update.py --test     Claude, on main after a merge: before copied into tested, deployed
                                                  to, the commit recorded
  python3 tools/local/schema_update.py --copy     the owner: the local store copied into before afresh (reads the
                                                  store only, applies nothing); tested and after dropped
  python3 tools/local/schema_update.py --status   the containers, their ports and what each was made from
  python3 tools/local/schema_update.py --circle   the owner, the whole circle in one run, the dba password asked once
                                                  and drop typed once: the local store copied into before, the change
                                                  tested on a copy, deployed to the local store, then verified
  python3 tools/local/schema_update.py --verify   the owner, any time (and the last step of every deploy): a fresh
                                                  dump of the local store into after, identical to before; the local
                                                  store exactly the lock (store_drift_check); after exactly the source
                                                  installed afresh (definitions alone, every object, the whole dump);
                                                  after's schema QA; the deep QA through each service account, the
                                                  store left as it was; last, the spec, advisory; deploys nothing,
                                                  on a pass keeps before alone (after dropped),
                                                  on a failure both, to read

For its proof only (tools/local/test_schema_update.py): --local-host H --local-port P (another store as the local
one, its dba password from SF_LOCAL_PASSWORD, SF_CONFIRM=DROP for its install), --state DIR, --prefix NAME,
--accounts-file FILE, --seed FILE, --any-branch, --qa-accepted FILE (the schema QA's accepted findings from FILE).
The containers' dba passwords and the state live in ~/schema-forge-lab-private/schema-update/ (mode 600); every run's
log, every difference whole and every store's fingerprint, in its logs/ folder.
"""
import difflib
import getpass
import json
import os
import re
import secrets
import shutil
import subprocess
import sys
import tempfile
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.dirname(HERE))
from sf import store_inventory  # noqa: E402
from installed_schema_lock import normal, policy_roles_sorted  # noqa: E402
from sf import source_loader  # noqa: E402
from sf.store_container import IMAGE, Store, docker  # noqa: E402

BIN = "/opt/homebrew/opt/postgresql@18/bin"
ARGS = sys.argv[1:]


def arg(name, default):
    return ARGS[ARGS.index(name) + 1] if name in ARGS and ARGS.index(name) + 1 < len(ARGS) else default


STATE_DIR = os.path.expanduser(arg("--state", "~/schema-forge-lab-private/schema-update"))
STATE = os.path.join(STATE_DIR, "state.json")
PREFIX = arg("--prefix", "sf-store-")
ACCOUNTS = os.path.expanduser(arg("--accounts-file", "~/schema-forge-lab-private/local-accounts.env"))


def free_port():
    """A port of 127.0.0.1 no one listens on: each container gets its own when it is made, kept in the state with it,
    so after, once made before, keeps its port and the next after takes another."""
    import socket
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]

# what may differ between a store and its copy, named in every report: the connection, the file places of each server,
# and the operating system it runs on
# the extensions the schema uses (schema/extensions/<name>.sql): each available on both at the same version, or the
# comparison fails; any other is the system's packaging, named
SCHEMA_EXTENSIONS = {f[:-4] for f in os.listdir(os.path.join(os.path.dirname(os.path.dirname(HERE)), "schema", "extensions"))
                     if f.endswith(".sql") and f != "schema.sql"} | {"plpgsql"}
PLACES = {"data_directory", "config_file", "hba_file", "ident_file", "external_pid_file", "unix_socket_directories",
          "port", "listen_addresses"}

# the server: its version, every parameter, every database, every role, how it sorts; one line each, "section|key|value"
SERVER_SQL = r"""
SELECT 'version|server|' || current_setting('server_version_num')
UNION ALL SELECT 'platform|version()|' || version()
UNION ALL SELECT 'setting|' || name || '|' || coalesce(setting, '') FROM pg_settings
UNION ALL SELECT 'setting-context|' || name || '|' || context FROM pg_settings
UNION ALL SELECT 'available|' || name || '|' || coalesce(default_version, '-') FROM pg_available_extensions
UNION ALL SELECT 'collations|' || collprovider::text || '|' || count(*) FROM pg_collation GROUP BY collprovider
UNION ALL SELECT 'database|' || d.datname || '|' || concat_ws(' ', 'owner=' || d.datdba::regrole::text, 'encoding=' || pg_encoding_to_char(d.encoding),
       'provider=' || d.datlocprovider::text, 'collate=' || d.datcollate, 'ctype=' || d.datctype, 'locale=' || coalesce(d.datlocale, '-'),
       'icu_rules=' || coalesce(d.daticurules, '-'), 'template=' || d.datistemplate, 'connect=' || d.datallowconn, 'limit=' || d.datconnlimit,
       'acl=' || coalesce((SELECT string_agg(a::text, ',' ORDER BY a::text COLLATE "C") FROM unnest(d.datacl) a), '-'))
  FROM pg_database d
UNION ALL SELECT 'database-acl|' || datname || '|' || coalesce(datacl::text, '-') FROM pg_database
UNION ALL SELECT 'role|' || rolname || '|' || concat_ws(' ', 'super=' || rolsuper, 'inherit=' || rolinherit, 'createrole=' || rolcreaterole,
       'createdb=' || rolcreatedb, 'login=' || rolcanlogin, 'replication=' || rolreplication, 'bypassrls=' || rolbypassrls,
       'limit=' || rolconnlimit, 'until=' || coalesce(rolvaliduntil::text, '-'))
  FROM pg_authid WHERE rolname !~ '^pg_'
UNION ALL SELECT 'password|' || rolname || '|' || coalesce(rolpassword, '-') FROM pg_authid WHERE rolname !~ '^pg_'
UNION ALL SELECT 'role-order|made|' || string_agg(rolname, ',' ORDER BY oid) FROM pg_authid WHERE rolname !~ '^pg_'
UNION ALL SELECT 'bootstrap|superuser|' || rolname FROM pg_authid WHERE oid = 10
UNION ALL SELECT 'member|' || m.member::regrole::text || '|' || m.roleid::regrole::text || ' admin=' || m.admin_option || ' inherit=' || m.inherit_option
       || ' set=' || m.set_option || ' grantor=' || m.grantor::regrole::text FROM pg_auth_members m
UNION ALL SELECT 'role-setting|' || coalesce(s.setrole::regrole::text, '-') || '@' || coalesce((SELECT datname FROM pg_database WHERE oid = s.setdatabase), '-')
       || '|' || array_to_string(s.setconfig, ',') FROM pg_db_role_setting s
UNION ALL SELECT 'sorts|text|' || string_agg(s, ' ' ORDER BY s)
  FROM (VALUES ('=U/a'), ('a=UC/a'), ('_x'), ('X'), ('x'), ('a_b'), ('ab'), ('a-c'), ('B'), ('é'), ('e'), ('1'), ('Z'), ('z')) v(s)
"""

# every table's rows and every sequence's place, read as the superuser (row security does not hide them): each table
# its count, the hash of its rows whole, without their timestamp columns, and without their timestamp and uuid columns
# (two installs write the same rows at two times with ids of their own; the report names a table that differs only
# there, and the object list compares those rows by name)
ROWS_SQL = r"""
SELECT format($q$SELECT %L || '|' || count(*) || ' ' || coalesce(md5(string_agg(t::text, E'\n' ORDER BY t::text COLLATE "C")), '-')
                  || ' ' || coalesce(md5(string_agg(%s, E'\n' ORDER BY %s COLLATE "C")), '-')
                  || ' ' || coalesce(md5(string_agg(%s, E'\n' ORDER BY %s COLLATE "C")), '-') FROM %s t$q$,
              'rows|' || c.oid::regclass::text, u.cols, u.cols, v.cols, v.cols, c.oid::regclass)
  FROM pg_class c
  CROSS JOIN LATERAL (SELECT 'ROW(' || coalesce(string_agg('t.' || quote_ident(a.attname), ', ' ORDER BY a.attnum), 'NULL') || ')::text' AS cols
                        FROM pg_attribute a WHERE a.attrelid = c.oid AND a.attnum > 0 AND NOT a.attisdropped
                         AND a.atttypid NOT IN ('timestamp'::regtype, 'timestamptz'::regtype)) u
  CROSS JOIN LATERAL (SELECT 'ROW(' || coalesce(string_agg('t.' || quote_ident(a.attname), ', ' ORDER BY a.attnum), 'NULL') || ')::text' AS cols
                        FROM pg_attribute a WHERE a.attrelid = c.oid AND a.attnum > 0 AND NOT a.attisdropped
                         AND a.atttypid NOT IN ('timestamp'::regtype, 'timestamptz'::regtype, 'uuid'::regtype)) v
 WHERE c.relkind = 'r' AND c.relnamespace NOT IN ('pg_catalog'::regnamespace, 'information_schema'::regnamespace)
UNION ALL
SELECT format('SELECT %L || ''|'' || coalesce(last_value::text, ''-'') FROM pg_sequences WHERE schemaname = %L AND sequencename = %L',
              'sequence|' || schemaname || '.' || sequencename, schemaname, sequencename)
  FROM pg_sequences
\gexec
"""


LOG_DIR = os.path.join(STATE_DIR, "logs")
RUN = time.strftime("%Y%m%dT%H%M%SZ", time.gmtime()) + "-" + ("test" if "--test" in ARGS else "copy" if "--copy" in ARGS else
                                                             "status" if "--status" in ARGS else "verify" if "--verify" in ARGS else
                                                             "circle" if "--circle" in ARGS else "deploy")
LOG = None


def log(line):
    """The run's log: every line, every difference whole, every program's output (LOG_DIR, one file a run)."""
    global LOG
    if LOG is None:
        os.makedirs(LOG_DIR, mode=0o700, exist_ok=True)
        LOG = open(os.path.join(LOG_DIR, f"{RUN}.log"), "a", encoding="utf-8")
        os.chmod(LOG.name, 0o600)
    # every line timed, a block of several lines (a stage's banner) line by line
    stamp = time.strftime("%H:%M:%S ", time.gmtime())
    LOG.write("".join(stamp + l + "\n" for l in line.split("\n")))
    LOG.flush()


def say(line):
    print(line, flush=True)
    log(line)


# the circle's four stages, each marked on the screen and in the log where it begins, and summed up at the end of the
# run: so a person reading either sees which stage ran, what it did, how long it took and where it stopped
STAGE_NAMES = {1: "copy: the local store copied into before (reads it only)",
               2: "test: the source's QA, the change deployed to a copy of before, its QA and the spec",
               3: "deploy: the local store proved before still, drop typed, the source deployed, compared with tested",
               4: "verify: a fresh dump identical to before, the store the lock and the source installed afresh, QA, the deep QA "
                  "as each account, the spec advisory"}
STAGES = []


def stage(n):
    """Marks stage n's start; the one before it, if still open, passed."""
    if STAGES and STAGES[-1]["result"] == "running":
        STAGES[-1].update(result="pass", seconds=time.time() - STAGES[-1]["start"])
    bar = "=" * 110
    say(f"\n{bar}\n== STAGE {n} of 4  {STAGE_NAMES[n]}\n{bar}")
    STAGES.append({"n": n, "result": "running", "start": time.time(), "at": time.strftime("%H:%M:%S", time.gmtime())})


def stages_summary(code):
    """The run's stages, each with its result and time, and the log to read; a stage still open took the run's end."""
    if not STAGES:
        return
    if STAGES[-1]["result"] == "running":
        STAGES[-1].update(result="pass" if code == 0 else "FAIL", seconds=time.time() - STAGES[-1]["start"])
    bar = "=" * 110
    say(f"\n{bar}\n== the run, stage by stage ({'pass' if code == 0 else 'FAIL'})")
    for s in STAGES:
        say(f"  {s['result']:<4}  STAGE {s['n']} of 4  {STAGE_NAMES[s['n']].split(':')[0]:<7} started {s['at']} UTC, {s['seconds']:6.1f} s")
    # what the run was to do: the whole circle, or a deploy and its verify; a stage of it never reached is named
    planned = {1, 2, 3, 4} if "--circle" in ARGS else {3, 4} if RUN.endswith("-deploy") else set()
    for n in sorted(planned - {s["n"] for s in STAGES}):
        say(f"  ----  STAGE {n} of 4  {STAGE_NAMES[n].split(':')[0]:<7} not run: the run stopped before it")
    say(f"  every line of it, timed, in {os.path.join(LOG_DIR, RUN + '.log')}: search '== STAGE' to go from stage to stage\n{bar}")


def schema_qa(where, extra):
    """The same deep QA at every gate of the circle of trust, the source's or a store's, each output in the log: the
    schema QA (tools/local/schema_consistency_check.py, 28 checks) and the product against the spec
    (tools/local/spec_product_check.py, the spec's decisions); True when both pass."""
    say(f"== schema QA of {where} (tools/local/schema_consistency_check.py)")
    cmd = [sys.executable, os.path.join(HERE, "schema_consistency_check.py"), *extra]
    if arg("--qa-accepted", None):
        cmd += ["--accepted", arg("--qa-accepted", None)]
    qa_ok = program(cmd, dict(os.environ)) == 0
    say(f"== {where} against the spec (tools/local/spec_product_check.py)")
    spec_ok = program([sys.executable, os.path.join(HERE, "spec_product_check.py"), *extra], dict(os.environ)) == 0
    return qa_ok and spec_ok


def program(cmd, env):
    """A program run with its output shown and kept in the log, line by line; its exit code."""
    log("$ " + " ".join(os.path.relpath(c, os.getcwd()) if c.endswith(".py") else c for c in cmd))
    p = subprocess.Popen(cmd, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    for line in p.stdout:
        print("  " + line.rstrip("\n"), flush=True)
        log("  " + line.rstrip("\n"))
    return p.wait()


def keep_fingerprint(fp, name):
    """A store's whole fingerprint beside the run's log, to compare by hand later (no passwords' hashes in it)."""
    os.makedirs(LOG_DIR, mode=0o700, exist_ok=True)
    path = os.path.join(LOG_DIR, f"{RUN}-{name.replace(' ', '_').replace(':', '_').replace('/', '_')}.fingerprint")
    secret_write(path, "".join(f"{s}\t{k}\t{'(hash)' if s == 'password' else v}\n" for (s, k), v in sorted(fp.items())))
    log(f"  the fingerprint of {name}: {path}")


def secret_write(path, text):
    fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w") as f:
        f.write(text)


def load_state():
    return json.load(open(STATE)) if os.path.exists(STATE) else {}


def save_state(state):
    os.makedirs(STATE_DIR, mode=0o700, exist_ok=True)
    secret_write(STATE, json.dumps(state, indent=1, sort_keys=True))


def run(cmd, server, stdin=None, db="schema_forge"):
    """A client program of the desktop's PostgreSQL against a store, as its dba: the same client for every store."""
    env = dict({k: v for k, v in os.environ.items() if k not in ("PGPASSWORD", "SF_ROOT_PASSWORD", "SF_LOCAL_PASSWORD")},
               PGPASSWORD=server["password"], PGTZ="UTC", PGCLIENTENCODING="UTF8")
    full = [f"{BIN}/{cmd[0]}", "-h", server["host"], "-p", str(server["port"]), "-U", server["user"]] + cmd[1:]
    if cmd[0] in ("psql", "pg_dump"):
        full += ["-d", db]
    return subprocess.run(full, input=stdin, capture_output=True, text=True, env=env)


def psql(server, sql, db="schema_forge"):
    r = run(["psql", "-X", "-At", "-v", "ON_ERROR_STOP=1"], server, stdin=sql, db=db)
    if r.returncode:
        raise SystemExit(f"FAIL  reading {server['name']}: {r.stderr.strip()[:500]}")
    return r.stdout


def fingerprint(server):
    """Everything compared, as {(section, key): value}."""
    out = {}
    for line in (psql(server, SERVER_SQL + ";") + psql(server, ROWS_SQL)).splitlines():
        if line.count("|") >= 2:
            section, key, value = line.split("|", 2)
            out[(section, key)] = value
    for (kind, name), detail in store_inventory.parse(psql(server, store_inventory.lines_sql())).items():
        out[("object", f"{kind} {name}")] = detail
    r = run(["pg_dump", "--schema-only"], server)
    if r.returncode:
        raise SystemExit(f"FAIL  dumping {server['name']}: {r.stderr.strip()[:500]}")
    # a policy's roles in name order (the one thing pg_dump prints by the role catalog's row order); all else as dumped
    dump = [policy_roles_sorted(l) for l in r.stdout.splitlines() if not l.startswith(("-- Dumped from", "-- Dumped by", "\\restrict", "\\unrestrict"))]
    out[("dump", "schema_forge")] = "\n".join(dump)
    keep_fingerprint(out, server["name"])
    return out


def compare(a, b, a_name, b_name, fresh=False):
    """(differences, named): each difference as text; named are the allowed ones, said in every report. fresh: a and b
    are two stores each installed afresh, so each made its own service passwords and its own rows' ids and times."""
    installed = {n.split(" ", 1)[1] for (s, n) in a if s == "object" and n.startswith("role ")}
    differ, named, dump = [], [], []
    for key in sorted(set(a) | set(b)):
        x, y = a.get(key), b.get(key)
        if x == y:
            continue
        section, name = key
        # a password's hash is never printed or logged: only that it differs
        show = (lambda v: "(a hash)" if v not in (None, "-") else v) if section == "password" else (lambda v: v)
        line = f"{section} {name}: {a_name} {show(x)!r}, {b_name} {show(y)!r}"
        if section == "dump":
            # the schema-only dump, as a diff: one line added reads as one line
            dump = [f"dump {l}" for l in difflib.unified_diff((x or "").splitlines(), (y or "").splitlines(), a_name, b_name, lineterm="", n=0)
                    if not l.startswith(("---", "+++"))]
        elif section == "setting" and name in PLACES:
            named.append(f"place  {line}")
        elif section == "setting" and "internal" in (a.get(("setting-context", name)), b.get(("setting-context", name))):
            named.append(f"system {line} (fixed when PostgreSQL was built or the server started: no one can set it)")
        elif section == "setting-context":
            continue  # a setting's context is how it may be set, compared through the setting itself
        elif section == "available" and name not in SCHEMA_EXTENSIONS:
            named.append(f"system {line} (an extension the schema does not use, packaged by the system or not)")
        elif section in ("platform", "collations"):
            named.append(f"system {line}")
        elif section == "password" and name == "dba":
            named.append(f"dba    password: each store's own")
        elif section == "password" and fresh and name in installed:
            named.append(f"made   password of {name}: each install makes its own")
        elif section == "rows" and x and y and x.split()[0::2] == y.split()[0::2]:
            named.append(f"time   rows {name}: the same rows but for when they were written (their timestamp columns)")
        elif section == "rows" and fresh and x and y and (x.split()[0], x.split()[3]) == (y.split()[0], y.split()[3]):
            named.append(f"ids    rows {name}: the same rows but for the ids and times each install makes (compared by name in the object list)")
        # a locale's name may differ only between two systems (the owner's macOS and the image's Linux) that sort alike;
        # two copies on one system are made with the same locale, or they differ
        elif (section == "database" and x and y and locale_only(x, y) and a.get(("sorts", "text")) == b.get(("sorts", "text"))
              and a.get(("platform", "version()")) != b.get(("platform", "version()"))):
            named.append(f"locale database {name}: {a_name} {locale_of(x)}, {b_name} {locale_of(y)}: the same sorting, proved on the same strings "
                         "(a libc locale's name sorts by other rules on Linux than on macOS)")
        elif section == "database-acl":
            continue  # the same grants as in the database line, kept to copy them in their order
        else:
            differ.append(line)
    return differ + dump, named


LOCALE_KEYS = ("provider", "collate", "ctype", "locale")


def _fields(line):
    return dict(kv.split("=", 1) for kv in line.split(" ") if "=" in kv)


def locale_of(line):
    f = _fields(line)
    return " ".join(f"{k}={f.get(k)}" for k in LOCALE_KEYS)


def locale_only(x, y):
    """True when two databases' lines differ in their locale's name alone."""
    fx, fy = _fields(x), _fields(y)
    return {k: v for k, v in fx.items() if k not in LOCALE_KEYS} == {k: v for k, v in fy.items() if k not in LOCALE_KEYS}


def compared(fp):
    """What a comparison read, counted, so a pass says what it proved: every object of the store by kind, every table's
    rows, the server's settings and roles, the schema-only dump."""
    sections, kinds, rows, tables = {}, {}, 0, 0
    for (section, key), value in fp.items():
        sections[section] = sections.get(section, 0) + 1
        if section == "object":
            kinds[key.split(" ", 1)[0]] = kinds.get(key.split(" ", 1)[0], 0) + 1
        elif section == "rows" and value and value.split()[0].isdigit():
            tables += 1
            rows += int(value.split()[0])
    objects = ", ".join(f"{n} {k}s" for k, n in sorted(kinds.items(), key=lambda kv: -kv[1]))
    dump = len((fp.get(("dump", "schema_forge")) or "").splitlines())
    others = ", ".join(f"{n} {s}" for s, n in sorted(sections.items()) if s not in ("object", "rows", "dump"))
    return (f"compared: {sum(kinds.values())} objects of the store, each whole ({objects}); the rows of {tables} tables "
            f"({rows} rows, each table's whole, without times, and without times and ids); the schema-only dump ({dump} lines); "
            f"the server: {others}")


def report(differ, named, a_name, b_name, fp=None):
    if fp is not None:
        say(f"  {compared(fp)}")
    for n in sorted(set(named)):
        say(f"  differs by design: {n}")
    if differ:
        say(f"FAIL  {b_name} is not identical to {a_name}: {len(differ)} differences")
        for i, d in enumerate(differ):
            (say if i < 200 else log)(f"    {d}")
        if len(differ) > 200:
            print(f"    ... {len(differ) - 200} more, every one in {LOG.name}", flush=True)
        return False
    say(f"pass  {b_name} is identical to {a_name}")
    return True


def wait_ready(name, boot):
    """Ready once the image's first start is over (it runs initdb on a temporary server, then restarts it: a server
    that answers before that line may be the temporary one) and the server answers."""
    for _ in range(480):
        logs = docker("logs", name)
        if "PostgreSQL init process complete" in logs.stdout + logs.stderr and docker("exec", name, "pg_isready", "-U", boot).returncode == 0 and \
                docker("exec", name, "psql", "-U", boot, "-d", "postgres", "-Atc", "SELECT 1").stdout.strip() == "1":
            return
        time.sleep(0.25)
    raise SystemExit(f"FAIL  container {name} did not become ready")


def initdb_candidates(fp):
    """initdb's arguments a server made as the store's may take, in the order they are tried: its encoding, and the
    locales that may sort as the store's does. macOS's libc sorts a language's locale (en_US.UTF-8) as ICU's collation
    of that language does, which Linux's libc does not (tools/local/server_match_check.py's step 4 shows them side by
    side), so a libc store other than C tries ICU's for its language first (the libc name kept), then the libc name
    itself, then C; the copy keeps the first whose server sorts the probe exactly as the store does."""
    t = dict(kv.split("=", 1) for kv in fp[("database", "template1")].split(" "))
    enc = f"--encoding={t['encoding']}"
    # a builtin or ICU store (a copy is one) keeps its own collate and ctype: a copy of a copy is made as the copy was
    if t["provider"] == "b":
        return [f"{enc} --locale-provider=builtin --builtin-locale={t['locale']} --locale={t['collate']}"]
    if t["provider"] == "i":
        return [f"{enc} --locale-provider=icu --icu-locale={t['locale']} --locale={t['collate']}"]
    if t["collate"] in ("C", "POSIX"):
        return [f"{enc} --locale=C"]
    language = t["collate"].split(".")[0].replace("_", "-")
    return [f"{enc} --locale-provider=icu --icu-locale={language} --locale={t['collate']}", f"{enc} --locale={t['collate']}", f"{enc} --locale=C"]


def sorts_in(name, boot):
    """How a container's server sorts the probe, under its own default collation."""
    q = ("SELECT string_agg(s, ' ' ORDER BY s) FROM (VALUES ('=U/a'), ('a=UC/a'), ('_x'), ('X'), ('x'), ('a_b'), ('ab'), ('a-c'), ('B'), ('é'), ('e'), "
         "('1'), ('Z'), ('z')) v(s);")
    return docker("exec", "-i", name, "psql", "-X", "-At", "-U", boot, "-d", "postgres", stdin=q).stdout.strip()


def copy(source, which, state):
    """A container made an exact copy of source and proved so; returns its server."""
    name, port = PREFIX + which, free_port()
    say(f"== copying {source['name']} into {name} (127.0.0.1:{port})")
    fp = fingerprint(source)
    boot = fp[("bootstrap", "superuser")]
    work = tempfile.mkdtemp(prefix="sf-copy-", dir=STATE_DIR)
    try:
        roles, data = os.path.join(work, "schema_forge_roles.sql"), os.path.join(work, "schema_forge.dump")
        for cmd, what in ((["pg_dumpall", "--roles-only", "-f", roles], "the roles"), (["pg_dump", "-Fc", "-f", data], "schema_forge")):
            r = run(cmd, source)
            if r.returncode:
                raise SystemExit(f"FAIL  copying {what} from {source['name']}: {r.stderr.strip()[:400]}: nothing changed")
        boot_pw = secrets.token_urlsafe(24)
        want, tried = fp.get(("sorts", "text")), []
        for args in initdb_candidates(fp):
            docker("rm", "-f", "-v", name)
            r = docker("run", "-d", "--name", name, "-p", f"127.0.0.1:{port}:5432", "-e", f"POSTGRES_USER={boot}", "-e", f"POSTGRES_PASSWORD={boot_pw}",
                       "-e", "POSTGRES_DB=postgres", "-e", f"POSTGRES_INITDB_ARGS={args}", IMAGE)
            if r.returncode:
                raise SystemExit(f"FAIL  docker run {name}: {r.stderr.strip()}")
            wait_ready(name, boot)
            got = sorts_in(name, boot)
            tried.append(f"{args}: {got}")
            if got == want:
                say(f"  the server made with {args}: it sorts as {source['name']} does ({got})")
                break
        else:
            raise SystemExit(f"FAIL  no locale the image has sorts as {source['name']} does ({want}); tried: " + "; ".join(tried))
        # the roles made in the order the source made them; the bootstrap superuser's own line last, since it may close
        # its login (the steps after it sign in as dba)
        order = fp[("role-order", "made")].split(",")
        lines = open(roles).read().splitlines()
        creates = {l.split()[2].rstrip(";").strip('"'): l for l in lines if l.startswith("CREATE ROLE ")}
        script = [creates[r] for r in order if r in creates and r != boot]
        own = [l for l in lines if l.startswith(f"ALTER ROLE {boot} ") or l.startswith(f'ALTER ROLE "{boot}" ')]
        script += [l for l in lines if not l.startswith("CREATE ROLE ") and l not in own and not l.startswith(("--", "\\"))]
        out = docker("exec", "-i", name, "psql", "-X", "-U", boot, "-d", "postgres", "-q", "-v", "ON_ERROR_STOP=1", stdin="\n".join(script) + "\n")
        if out.returncode:
            raise SystemExit(f"FAIL  making the roles in {name}: {out.stderr.strip()[:400]}")
        dba_pw = secrets.token_urlsafe(24)
        sql_dba = lambda sql, db="postgres": docker("exec", "-i", name, "psql", "-X", "-U", "dba", "-d", db, "-q", "-v", "ON_ERROR_STOP=1", stdin=sql)
        # the bootstrap superuser with no password where the source's has none (the image gives it one to start)
        boot_none = f"\nALTER ROLE \"{boot}\" PASSWORD NULL;" if fp.get(("password", boot)) == "-" else ""
        out = sql_dba("\n".join(own) + boot_none + f"\nALTER ROLE dba PASSWORD '{dba_pw}';\n")
        if out.returncode:
            raise SystemExit(f"FAIL  the bootstrap superuser's and dba's settings in {name}: {out.stderr.strip()[:400]}")
        # schema_forge made with the server's own locale (the dump names the source's by its own name), then restored
        docker("cp", data, f"{name}:/tmp/schema_forge.dump")
        script = docker("exec", name, "pg_restore", "--create", "-f", "-", "/tmp/schema_forge.dump")
        docker("exec", name, "rm", "-f", "/tmp/schema_forge.dump")
        if script.returncode:
            raise SystemExit(f"FAIL  reading the copied schema_forge: {script.stderr.strip()[:400]}")
        made = re.subn(r"^(CREATE DATABASE schema_forge WITH TEMPLATE = template0 ENCODING = '[^']+')[^;]*;", r"\1;", script.stdout, count=1, flags=re.M)
        if not made[1]:
            raise SystemExit("FAIL  the copied schema_forge has no CREATE DATABASE line in the form expected")
        out = sql_dba(made[0])
        if out.returncode:
            raise SystemExit(f"FAIL  restoring schema_forge into {name}: {out.stderr.strip()[:400]}")
        # the default databases owned as the source's are (the owner's are dba's, the image's its superuser's)
        for (section, db), line in fp.items():
            if section == "database" and db in ("postgres", "template0", "template1"):
                owner = dict(kv.split("=", 1) for kv in line.split(" ") if "=" in kv)["owner"]
                out = sql_dba(f'ALTER DATABASE {db} OWNER TO "{owner}";')
                if out.returncode:
                    raise SystemExit(f"FAIL  the owner of database {db} in {name}: {out.stderr.strip()[:300]}")
        # every database's grants as the source holds them, in their order
        for (section, db), acl in fp.items():
            if section == "database-acl" and db in ("postgres", "template1", "template0", "schema_forge"):
                value = "NULL" if acl == "-" else "'" + acl.replace("'", "''") + "'::aclitem[]"
                out = sql_dba(f"UPDATE pg_database SET datacl = {value} WHERE datname = '{db}';")
                if out.returncode:
                    raise SystemExit(f"FAIL  the grants of database {db} in {name}: {out.stderr.strip()[:300]}")
        server = {"name": name, "host": "127.0.0.1", "port": port, "user": "dba", "password": dba_pw}
        # every parameter the source has, set where the copy's differs, then the server restarted to take them
        mine = {k: v for k, v in fingerprint_settings(server).items()}
        sets, refused = [], []
        for (section, key), value in fp.items():
            if section == "setting" and key not in PLACES and mine.get(key, (None,))[0] != value and mine.get(key, (None, "internal"))[1] != "internal":
                # one at a time: a setting this server refuses is named, and the comparison after fails on it by name
                out = sql_dba(f"ALTER SYSTEM SET \"{key}\" TO '{value.replace(chr(39), chr(39) * 2)}';\n")
                if out.returncode:
                    refused.append(f"{key} = {value}: {out.stderr.strip().splitlines()[0] if out.stderr.strip() else 'refused'}")
                else:
                    sets.append(key)
        if sets:
            docker("restart", name)
            wait_ready_dba(server)
        for r in refused:
            say(f"  FAIL  the copy's server refuses a setting of the source: {r}")
        say(f"  made: {len(order)} roles in the source's order, schema_forge restored, {len(sets)} parameters set as the source's"
            + (f", {len(refused)} refused" if refused else "") + (f" ({', '.join(sets)})" if sets else ""))
    finally:
        shutil.rmtree(work, ignore_errors=True)
    # the copy's accounts file is the source's: the service accounts' passwords are the same
    accounts = os.path.join(STATE_DIR, f"{which}-accounts.env")
    shutil.copyfile(source["accounts"], accounts)
    os.chmod(accounts, 0o600)
    server["accounts"] = accounts
    state[which] = {"name": name, "port": port, "password": dba_pw, "accounts": accounts, "made_from": source["name"],
                    "made_at": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())}
    save_state(state)
    differ, named = compare(fp, fingerprint(server), source["name"], name)
    if not report(differ, named, source["name"], name, fp):
        raise SystemExit(f"FAIL  the copy {name} is not exact; it is kept to read")
    return server


def fingerprint_settings(server):
    out = {}
    for line in psql(server, "SELECT name || '|' || coalesce(setting, '') || '|' || context FROM pg_settings;", db="postgres").splitlines():
        name, setting, context = line.split("|")
        out[name] = (setting, context)
    return out


def wait_ready_dba(server):
    for _ in range(480):
        r = run(["psql", "-X", "-At", "-c", "SELECT 1"], server, db="postgres")
        if r.returncode == 0 and r.stdout.strip() == "1":
            return
        time.sleep(0.25)
    raise SystemExit(f"FAIL  {server['name']} did not come back after its restart")


def container(state, which):
    s = state.get(which)
    if not s or docker("inspect", "-f", "{{.State.Running}}", s["name"]).stdout.strip() != "true":
        return None
    return {"name": s["name"], "host": "127.0.0.1", "port": s["port"], "user": "dba", "password": s["password"], "accounts": s["accounts"]}


SEED_FILE = os.path.expanduser(arg("--seed", os.path.join(os.path.dirname(os.path.dirname(HERE)), "schema", "deployment_seed.toml")))

# the tables that hold a design's rows: every table with a design column, whatever plugin made it
DESIGN_TABLES = r"""
SELECT c.oid::regclass::text FROM pg_class c JOIN pg_attribute a ON a.attrelid = c.oid
 WHERE c.relkind = 'r' AND a.attname = 'design' AND a.attnum > 0 AND NOT a.attisdropped
   AND c.relnamespace NOT IN ('pg_catalog'::regnamespace, 'information_schema'::regnamespace)
 ORDER BY 1;
"""


def seed_spec():
    import tomllib
    spec = tomllib.load(open(SEED_FILE, "rb"))
    return list(spec.get("designs", [])), list(spec.get("tables", []))


def columns(server, table):
    return psql(server, f"SELECT string_agg(quote_ident(attname), ', ' ORDER BY attnum) FROM pg_attribute "
                        f"WHERE attrelid = '{table}'::regclass AND attnum > 0 AND NOT attisdropped;").strip()


def seed_dump(server, path):
    """The seed read from a store into a script that loads it back: (the script's path, {table: rows})."""
    designs, tables = seed_spec()
    parts, counts = ["SET session_replication_role = replica;"], {}
    if designs:
        names = ", ".join("'" + d.replace("'", "''") + "'" for d in designs)
        found = psql(server, f"SELECT string_agg(id::text, ',') || '|' || count(*) FROM cortex.designs WHERE name IN ({names});").strip()
        ids, n = found.split("|")
        if int(n) != len(designs):
            raise SystemExit(f"FAIL  the seed names {len(designs)} designs, the store holds {n} of them: nothing changed")
        where = {"cortex.designs": f"id IN ({', '.join(repr(i) for i in ids.split(','))})"}
        for t in psql(server, DESIGN_TABLES).split():
            where[t] = f"design IN ({', '.join(repr(i) for i in ids.split(','))})"
    else:
        where = {}
    for t in tables:
        where[t] = "true"
    for t, cond in where.items():
        cols = columns(server, t)
        rows = run(["psql", "-X", "-v", "ON_ERROR_STOP=1", "-c", f"COPY (SELECT {cols} FROM {t} WHERE {cond}) TO STDOUT"], server)
        if rows.returncode:
            raise SystemExit(f"FAIL  dumping the seed of {t}: {rows.stderr.strip()[:300]}: nothing changed")
        # only a table holding seed rows is loaded and counted: a table the new schema no longer has, holding none, is
        # no loss; one holding some fails the load by its name, before anything is lost silently
        n = len(rows.stdout.splitlines())
        if n:
            counts[t] = n
            parts.append(f"COPY {t} ({cols}) FROM stdin;\n{rows.stdout}\\.")
    secret_write(path, "\n".join(parts) + "\n")
    say(f"  the seed dumped: {len(designs)} designs, {len(tables)} tables whole; {sum(counts.values())} rows in {len(counts)} tables"
        + "".join(f"\n    {t}: {n}" for t, n in sorted(counts.items())))
    return counts


def seed_load(server, path, counts):
    """The seed loaded back as the superuser, triggers off (the rows are whole, as they were), each table's rows counted."""
    out = run(["psql", "-X", "-q", "-v", "ON_ERROR_STOP=1", "-1"], server, stdin=open(path).read())
    if out.returncode:
        raise SystemExit(f"FAIL  loading the seed into {server['name']}: {out.stderr.strip()[:500]}")
    designs, _ = seed_spec()
    ids = None
    if designs:
        names = ", ".join("'" + d.replace("'", "''") + "'" for d in designs)
        ids = psql(server, f"SELECT string_agg(quote_literal(id::text), ',') FROM cortex.designs WHERE name IN ({names});").strip()
    for t, n in counts.items():
        cond = "true" if t in seed_spec()[1] else (f"id IN ({ids})" if t == "cortex.designs" else f"design IN ({ids})")
        have = int(psql(server, f"SELECT count(*) FROM {t} WHERE {cond};").strip())
        if have != n:
            raise SystemExit(f"FAIL  the seed in {server['name']}: {t} holds {have} rows of it, {n} were dumped")
    say(f"  the seed loaded: {sum(counts.values())} rows, every table's count the dumped one")


BARE_DATABASES = {"postgres", "template0", "template1"}


def erase(server):
    """What the deployment owns, erased: schema_forge, and every role but the server's own superuser (oid 10) and dba,
    what each owns or was granted going with it. The server's default databases (postgres, template0, template1) are
    never touched: they are the server's, as its install made them. A database the server holds beyond those is never
    dropped: erase stops naming it."""
    other = [d for d in psql(server, "SELECT datname FROM pg_database ORDER BY 1;", db="postgres").split() if d not in BARE_DATABASES | {"schema_forge"}]
    if other:
        raise SystemExit(f"FAIL  {server['name']} holds databases this deployment does not own ({', '.join(other)}): nothing erased; move them off this server first")
    roles = psql(server, "SELECT rolname FROM pg_roles WHERE rolname !~ '^pg_' AND oid <> 10 AND rolname <> 'dba' ORDER BY oid;", db="postgres").split()
    psql(server, "DROP DATABASE IF EXISTS schema_forge WITH (FORCE);", db="postgres")
    for r in roles:
        for d in ("postgres", "template1"):
            psql(server, f'DROP OWNED BY "{r}" CASCADE;', db=d)
        psql(server, f'DROP ROLE "{r}";', db="postgres")
    say(f"  erased: schema_forge and {len(roles)} roles ({', '.join(roles) or 'none'}); the default databases untouched")


def verify_bare(server):
    """Nothing of the deployment's left: the server's own superuser and dba the only roles, its default databases the
    only databases (as its install made them, never touched); each listed in the log."""
    roles = psql(server, "SELECT string_agg(rolname, ' ' ORDER BY oid) FROM pg_roles WHERE rolname !~ '^pg_';", db="postgres").split()
    boot = psql(server, "SELECT rolname FROM pg_authid WHERE oid = 10;", db="postgres").strip()
    dbs = set(psql(server, "SELECT datname FROM pg_database;", db="postgres").split())
    ok = sorted(roles) == sorted({boot, "dba"}) and dbs == BARE_DATABASES
    say(f"  {'pass' if ok else 'FAIL'}  bare: roles {' '.join(roles)}; databases {' '.join(sorted(dbs))}")
    if not ok:
        raise SystemExit(f"FAIL  {server['name']} is not bare after the erase: nothing installed")


def confirm_drop(ask=getpass.getpass):
    """The owner's go for the erase: read without echo, so a password typed here by mistake is never shown; drop
    alone goes on."""
    return ask("type drop to go on (not shown): ").strip().upper() == "DROP"


def apply(server, confirm):
    """The deployment on a store, step by step, each logged: the seed dumped; everything erased and the server verified
    bare; the source installed whole; the seed loaded; the store checked against the repository."""
    say(f"== deploying the source to {server['name']}: the seed kept, everything else erased and made afresh")
    if not confirm:
        say(f"  everything on {server['name']} but its own superuser and dba is erased, schema_forge with it (the seed is dumped first)")
        if not confirm_drop():
            raise SystemExit("nothing dropped: the answer was not drop")
    seed = os.path.join(STATE_DIR, f"seed-{secrets.token_hex(4)}.sql")
    had_store = psql(server, "SELECT count(*) FROM pg_database WHERE datname = 'schema_forge';", db="postgres").strip() == "1"
    counts = seed_dump(server, seed) if had_store else {}
    erase(server)
    verify_bare(server)
    env = dict({k: v for k, v in os.environ.items() if k not in ("PGPASSWORD", "SF_LOCAL_PASSWORD", "SF_CONFIRM")}, SF_ROOT_PASSWORD=server["password"])
    code = program([sys.executable, os.path.join(HERE, "schema_forge_install.py"), "--host", server["host"], "--port", str(server["port"]),
                    "--user", "dba", "--accounts-file", server["accounts"]], env)
    if code:
        raise SystemExit(f"FAIL  the install on {server['name']} exited {code}; the seed is kept in {seed}")
    if counts:
        seed_load(server, seed, counts)
    if os.path.exists(seed):
        os.remove(seed)
    code = program([sys.executable, os.path.join(HERE, "store_drift_check.py"), "--host", server["host"], "--port", str(server["port"]), "--user", "dba"],
                   dict({k: v for k, v in os.environ.items() if k not in ("SF_ROOT_PASSWORD", "SF_LOCAL_PASSWORD")}, PGPASSWORD=server["password"]))
    if code:
        raise SystemExit(f"FAIL  {server['name']} differs from the repository after the deployment")
    return counts


def git(*a):
    return subprocess.run(["git", *a], cwd=HERE, capture_output=True, text=True).stdout.strip()


def on_main_clean():
    """The commit applied: main's, clean and the same as origin's (or, with --any-branch, any branch's, clean)."""
    head = git("rev-parse", "HEAD")
    # what is deployed is the committed source alone, on any branch: no change to a tracked file, and no file under
    # schema/ git does not track (the install reads schema/ from disk, so a new file there would be installed)
    if git("status", "--porcelain", "--untracked-files=no") or git("status", "--porcelain", "--untracked-files=all", "--", os.path.join(os.path.dirname(os.path.dirname(HERE)), "schema")):
        raise SystemExit("FAIL  this checkout has changes not committed: nothing changed")
    if "--any-branch" in ARGS:
        return head
    branch = git("rev-parse", "--abbrev-ref", "HEAD")
    if branch != "main":
        raise SystemExit(f"FAIL  run it from main after the merge; this checkout is on {branch}: nothing changed")
    git("fetch", "-q", "origin", "main")
    if git("rev-parse", "origin/main") != head:
        raise SystemExit("FAIL  main is not origin's main: git pull first: nothing changed")
    return head


def local_store():
    host, port = arg("--local-host", "127.0.0.1"), int(arg("--local-port", "5432"))
    password = os.environ.get("SF_LOCAL_PASSWORD") or getpass.getpass(f"password of dba on {host}:{port}: ")
    return {"name": f"the local store {host}:{port}", "host": host, "port": port, "user": "dba", "password": password, "accounts": ACCOUNTS}


def drop(state, which):
    s = state.pop(which, None)
    if s:
        docker("rm", "-f", "-v", s["name"])
        try:
            os.remove(s["accounts"])
        except OSError:
            pass


def promote(state):
    """after becomes before: renamed to before's name, on its own port kept; before and tested dropped."""
    drop(state, "before")
    drop(state, "tested")
    after = state.pop("after")
    docker("rename", after["name"], PREFIX + "before")
    new_accounts = os.path.join(STATE_DIR, "before-accounts.env")
    os.replace(after["accounts"], new_accounts)
    after.update(name=PREFIX + "before", accounts=new_accounts)
    state["before"] = after
    save_state(state)


def copy_before(state, local):
    """The local store copied into before, afresh, proved identical; tested and after dropped. Reads the store only."""
    if "--local-port" not in ARGS:
        # the owner's own server: the image can be made it in every way that can be set, checked before anything is
        # made (its proof stands a container in for the local store, so the Homebrew install is not its local one)
        say("== the container's server against the local one (tools/local/server_match_check.py)")
        if program([sys.executable, os.path.join(HERE, "server_match_check.py")], dict(os.environ)):
            raise SystemExit("FAIL  the container cannot be made the local server: nothing copied")
    drop(state, "tested")
    drop(state, "after")
    copy(local, "before", state)


def test_change(state, head):
    """The change tested on a copy of before, behind two gates: the source's schema QA before any copy is made, and
    the tested copy's after the deployment to it, before the owner's store is touched. Marks tested with the commit."""
    before = container(state, "before")
    # the first gate: the source is definitions alone, and installed afresh it is the lock, object by object and dump
    # line by line (tools/local/installed_schema_lock.py), so the lock every later step compares with is the source's
    say("== the source is the lock: schema/ installed afresh, against schema/dump (tools/local/installed_schema_lock.py)")
    if program([sys.executable, os.path.join(HERE, "installed_schema_lock.py")], dict(os.environ)):
        raise SystemExit("FAIL  the source installed is not the lock: nothing copied, nothing deployed. Write the lock from the source "
                         "(python3 tools/local/installed_schema_lock.py --write) and commit it with the change")
    # the next gate: the source itself, installed into a container of its own, read by the schema QA, before any copy
    if not schema_qa("the source", ["--source"]):
        raise SystemExit("FAIL  the source has schema QA findings open: nothing copied, nothing deployed. Fix the source, or the owner "
                         "accepts a finding, with its reason, in schema/schema_consistency_accepted.toml")
    drop(state, "tested")
    tested = copy(before, "tested", state)
    apply(tested, confirm=True)
    # the second gate: the tested copy, as its own reader, before the owner's store is touched
    t = state["tested"]
    if not schema_qa(t["name"], ["--host", "127.0.0.1", "--port", str(t["port"]), "--accounts-file", t["accounts"]]):
        raise SystemExit(f"FAIL  {t['name']} has schema QA findings open: it is not marked tested, the owner's run refuses to deploy")
    state["tested"].update(applied=True, commit=head)
    save_state(state)


def against_source(after):
    """The critical link: the store as deployed (after, a fresh dump of it) against the source itself, not the lock.
    The source is first proved definitions alone (tools/sf/source_loader.py refuses any ALTER but row security's),
    then installed afresh into a container of its own from schema/, exactly as the installer installs it, and every
    object of after is compared with its own there, field by field, and after's whole schema-only dump with its.
    Answers whether every object and the dump are the source's."""
    say("== the store against the source itself: schema/ installed afresh into a container of its own")
    files = source_loader.manifest()  # [(file, sql)]; stops the run on any ALTER but row security's
    alters = sum(1 for _, sql in files for l in sql.splitlines() if l.lstrip().upper().startswith("ALTER "))
    say(f"  pass  the source is definitions alone: {len(files)} files of schema/schema_load_order.txt (CREATE with their comments, "
        f"rows, grants and policies); no ALTER but the {alters} that turn row security on, which CREATE TABLE cannot")
    with Store(PREFIX + "source") as src:
        made = source_loader.install_all(src)
        src_objects = store_inventory.parse(src.sql(store_inventory.lines_sql(), user="cortex_reader")[1])
        src_dump = normal(src.dump())
    say(f"  the source installed: {len(made)} roles, {len(src_objects)} objects, its schema-only dump {len(src_dump.splitlines())} lines")
    store_objects = store_inventory.parse(psql(after, store_inventory.lines_sql()))
    kinds = {}
    for kind, _ in src_objects:
        kinds[kind] = kinds.get(kind, 0) + 1
    say(f"  compared, object by object, each field of each: {len(src_objects)} objects of the source against {len(store_objects)} of "
        f"{after['name']} (" + ", ".join(f"{n} {k}s" for k, n in sorted(kinds.items(), key=lambda kv: -kv[1])) + ")")
    lines = store_inventory.differences(store_objects, src_objects)
    r = run(["pg_dump", "--schema-only"], after)
    if r.returncode:
        raise SystemExit(f"FAIL  dumping {after['name']}: {r.stderr.strip()[:500]}")
    dump_diff = list(difflib.unified_diff(src_dump.splitlines(), normal(r.stdout).splitlines(), "the source", after["name"], lineterm="", n=0))
    for l in lines:
        say(f"    {l}")
    for l in dump_diff[:200]:
        say(f"    dump {l}")
    objects_ok, dump_ok = not lines, not dump_diff
    say(f"  {'pass' if objects_ok else 'FAIL'}  every object of {after['name']} is the source's"
        + ("" if objects_ok else f": {sum(1 for l in lines if not l.startswith(' '))} differ"))
    say(f"  {'pass' if dump_ok else 'FAIL'}  {after['name']}'s schema-only dump is the source's, line for line ({len(src_dump.splitlines())} lines)"
        + ("" if dump_ok else f": {sum(1 for l in dump_diff if l.startswith('@@'))} places differ"))
    return objects_ok and dump_ok


def verify(state, local, before):
    """The circle's last step (the owner's run ends with it) and the owner's check any time, deploying nothing:
      1. a fresh dump of the local store into after, compared with before in every way (identical, or it fails);
      2. the local store against the lock written from schema/, object by object (tools/local/store_drift_check.py);
      3. after against the source itself: the source proved definitions alone, installed afresh into a container of
         its own, every object and the whole schema-only dump compared (against_source);
      4. after read by the schema QA and the product against the spec;
      5. the deep QA of the local store through each service account (tools/local/installed_schema_qa.py), and the
         store proved left as it was after it;
      6. last, the spec's words against the schema (tools/spec_schema_check.py): advisory, printed, never failing a
         store already deployed: a finding there is the spec's to fix.
    Steps 1 to 5 each pass, or the verify fails. A pass keeps before alone, rotating forward; a failure keeps both."""
    drop(state, "after")
    after = copy(local, "after", state)
    b, f = fingerprint(before), fingerprint(after)
    differ, named = compare(b, f, before["name"], after["name"])
    same = report(differ, named, before["name"], after["name"], b)
    say(f"== the local store against the source files (tools/local/store_drift_check.py)")
    exact = program([sys.executable, os.path.join(HERE, "store_drift_check.py"), "--host", local["host"], "--port", str(local["port"]), "--user", "dba"],
                    dict({k: v for k, v in os.environ.items() if k not in ("SF_ROOT_PASSWORD", "SF_LOCAL_PASSWORD")}, PGPASSWORD=local["password"])) == 0
    source_ok = against_source(after)
    qa_ok = schema_qa(after["name"], ["--host", "127.0.0.1", "--port", str(after["port"]), "--accounts-file", after["accounts"]])
    # the deep QA on the local store itself, through its own service accounts and the accounts file's passwords: every
    # role, every grant against the policy, behaviour tried as each account in a QA design it deletes at the end; then
    # the store proved left as it was (its fingerprint against after's, taken before the QA ran)
    say(f"== the deep QA of the local store, signed in as each service account (tools/local/installed_schema_qa.py)")
    if same and exact and source_ok:
        deep_ok = program([sys.executable, os.path.join(HERE, "installed_schema_qa.py"), "--host", local["host"], "--port", str(local["port"]),
                           "--accounts-file", local["accounts"]], dict(os.environ)) == 0
        differ, named = compare(f, fingerprint(local), after["name"], local["name"])
        left_ok = report(differ, named, after["name"], local["name"])
        say(f"  {'pass' if left_ok else 'FAIL'}  the deep QA left the local store as it was")
    else:
        # the deep QA writes (a QA design, deleted after): it runs only on a store proved what was deployed, never on one
        # already found to differ, which is reported above and left exactly as it is
        deep_ok = left_ok = False
        say("  not run: the local store already differs from what was deployed (above); it is not written to, only reported")
    say("== advisory: the spec against the schema (tools/spec_schema_check.py)")
    spec_ok = program([sys.executable, os.path.join(os.path.dirname(HERE), "spec_schema_check.py")], dict(os.environ)) == 0
    save_state(state)
    ok = same and exact and source_ok and qa_ok and deep_ok and left_ok
    say(f"{'pass' if ok else 'FAIL'}  verify: {after['name']}, a fresh dump of the local store, "
        f"{'identical to' if same else 'NOT identical to'} {before['name']}; the local store {'exactly' if exact else 'NOT'} the lock; "
        f"{after['name']} {'exactly' if source_ok else 'NOT'} the source installed afresh; schema QA {'clean' if qa_ok else 'FAIL'}; "
        f"the deep QA {'pass' if deep_ok else 'FAIL'}, the store {'left as it was' if left_ok else 'NOT left as it was'}")
    say(f"{'pass' if spec_ok else 'ADVISORY'}  the spec against the schema: "
        + ("every name and count the spec gives is the store's" if spec_ok else "the spec says what the store does not hold: the spec is to fix, the store stands"))
    # rotate forward: a verify that passed leaves before alone (the store as deployed, the next run's starting point);
    # after, identical to it, goes. A verify that failed keeps both, to read
    if ok:
        drop(state, "after")
        save_state(state)
        say(f"  kept  {before['name']} (127.0.0.1:{before['port']}), the store as it is, for the next run; {after['name']} dropped, "
            f"identical to it; every log kept in {LOG_DIR}")
    else:
        say(f"  kept  {before['name']} and {after['name']}, to read what differs")
    return ok


def main():
    os.makedirs(STATE_DIR, mode=0o700, exist_ok=True)
    state = load_state()
    if "--status" in ARGS:
        for which in ("before", "tested", "after"):
            s = state.get(which)
            say(f"  {which}: " + (f"{s['name']} on 127.0.0.1:{s['port']}, made {s['made_at']} from {s['made_from']}"
                                   + (f", the change of {s['commit'][:7]} applied" if s.get("applied") else "") if s else "none"))
        return 0
    if "--test" in ARGS:
        head = on_main_clean()
        if not container(state, "before"):
            raise SystemExit("FAIL  no before container: the owner's first run of python3 tools/local/schema_update.py makes it")
        stage(2)
        test_change(state, head)
        say(f"pass  tested: before with the change of {head[:7]} applied, every check passed; the owner may run python3 tools/local/schema_update.py")
        return 0
    head = on_main_clean()
    local = local_store()
    before = container(state, "before")
    if "--verify" in ARGS:
        if not before:
            raise SystemExit("FAIL  no before container to compare with: the owner's first run of python3 tools/local/schema_update.py makes it")
        stage(4)
        return 0 if verify(state, local, before) else 1
    if "--circle" in ARGS:
        # the whole circle in one run, the dba password given once and drop typed once: before copied afresh from the
        # local store, the change tested on a copy of it, then deployed to the local store and verified (below)
        stage(1)
        copy_before(state, local)
        say("pass  before: the local store copied and proved identical; nothing was applied to it")
        stage(2)
        test_change(state, head)
        say(f"pass  tested: before with the change of {head[:7]} applied, every check passed; the local store next")
        before = container(state, "before")
    elif not before or "--copy" in ARGS:
        stage(1)
        copy_before(state, local)
        say("pass  before: the local store copied and proved identical; nothing was applied to it. Next: python3 tools/local/schema_update.py --test")
        return 0
    stage(3)
    tested = container(state, "tested")
    if not tested or not state["tested"].get("applied") or state["tested"].get("commit") != head:
        raise SystemExit(f"FAIL  the change of {head[:7]} is not tested yet (tested: {state.get('tested', {}).get('commit', 'none')}): "
                         "python3 tools/local/schema_update.py --test runs first: nothing changed")
    # the local store must still be before: else what was tested is not what is applied
    a, b = fingerprint(before), fingerprint(local)
    differ, named = compare(a, b, before["name"], local["name"])
    if not report(differ, named, before["name"], local["name"], a):
        raise SystemExit("FAIL  the local store changed since it was copied: nothing applied. To copy it afresh: "
                         "python3 tools/local/schema_update.py --copy (reads the store only), then --test again")
    # the owner's store asks to type drop; SF_CONFIRM=DROP only for this tool's proof, on a container
    seed_tables = apply(local, confirm=os.environ.get("SF_CONFIRM") == "DROP" and "--local-port" in ARGS)
    drop(state, "after")
    after = copy(local, "after", state)
    t, f = fingerprint(tested), fingerprint(after)
    differ, named = compare(t, f, tested["name"], after["name"], fresh=True)
    if not report(differ, named, tested["name"], after["name"], t):
        raise SystemExit("FAIL  the local store after the change is not what was tested: every container kept to read")
    # the seed, table by table: every row the local store held of it before the deploy, held again after, whole, ids
    # and times included (the hash of each table's rows whole, as before held them). It compares the whole table, so
    # it holds while the store holds the seed alone (the owner, 2026-12-04: only the sample kept until capture works);
    # a store holding other designs would show them dropped, as the deploy drops them
    bf_seed = fingerprint(before)
    say(f"== the seed, table by table: {before['name']} (the store before) against {after['name']} (the store after), every row whole, ids included")
    lost = []
    for table, n in sorted(seed_tables.items()):
        x, y = bf_seed.get(("rows", table)), f.get(("rows", table))
        same_rows = bool(x and y) and x.split()[:2] == y.split()[:2]
        say(f"  {'pass' if same_rows else 'FAIL'}  {table}: {n} rows dumped; before {x.split()[0] if x else 'none'} rows, after "
            f"{y.split()[0] if y else 'none'}, {'the same rows whole' if same_rows else 'NOT the same rows'}")
        if not same_rows:
            lost.append(table)
    if lost:
        raise SystemExit(f"FAIL  the seed's rows are not what the store held before in {', '.join(lost)}: every container kept to read")
    say(f"pass  the seed: {len(seed_tables)} tables, {sum(seed_tables.values())} rows, each the same whole as before the deploy")
    # the owner's step: before (the store as it was, copied before the deploy) against after (a fresh dump of the store
    # now): they differ by the change alone, so before against after must differ exactly as before against tested did:
    # the store took the change tested took, and nothing else (none at all when the source did not change)
    bf = fingerprint(before)
    by_tested, _ = compare(bf, t, before["name"], tested["name"], fresh=True)
    by_after, _ = compare(bf, f, before["name"], after["name"], fresh=True)

    def plain(lines):
        # tested and after are each installed afresh: a table's rows the install writes (a new table's seed, such as
        # workspace.workspaces) carry ids and times each install makes. Their rows value is the count, then the hash of
        # the rows whole, without their timestamps, and without their timestamps and uuids (ROWS_SQL); as compare's ids
        # rule, a copy's rows are compared by their count and the last hash alone
        out = []
        for l in lines:
            l = l.replace(tested["name"], "<the copy>").replace(after["name"], "<the copy>")
            if l.startswith("rows "):
                l = re.sub(r"<the copy> '(\d+) \S+ \S+ (\S+)'", r"<the copy> '\1 (whole) (without times) \2'", l)
            out.append(l)
        return sorted(out)

    say(f"== {before['name']}, the store before, against {after['name']}, the store after: {len(by_after)} differences "
        f"(against {tested['name']}, the tested change: {len(by_tested)})")
    for l in by_after:
        say(f"  {l}")
    if plain(by_tested) != plain(by_after):
        for l in sorted(set(plain(by_after)) ^ set(plain(by_tested))):
            say(f"  FAIL  {l}")
        raise SystemExit(f"FAIL  {before['name']} against {after['name']} is not the change tested: every container kept to read")
    say(f"pass  {before['name']} against {after['name']}: exactly the change tested, nothing else")
    # the same deep QA on the copy taken after local, before it becomes before for the next change
    if not schema_qa(after["name"], ["--host", "127.0.0.1", "--port", str(after["port"]), "--accounts-file", after["accounts"]]):
        raise SystemExit(f"FAIL  {after['name']} has schema QA findings open: it is not made before; every container kept to read")
    promote(state)
    # the owner's store itself, as its own reader (it passed on tested; this proves the store too)
    if not schema_qa(local["name"], ["--host", local["host"], "--port", str(local["port"]), "--accounts-file", local["accounts"]]):
        raise SystemExit("FAIL  the local store is deployed and identical to the tested copy, but has schema QA findings open the tested copy did not")
    say(f"pass  the local store has the change of {head[:7]}, identical to the tested copy and clean of schema QA; "
        f"{PREFIX}before is it now, for the next change")
    # the circle's last step: the verify, on the store as deployed (before is it now)
    stage(4)
    if not verify(state, local, container(state, "before")):
        raise SystemExit("FAIL  the verify after the deployment failed: every container kept to read")
    return 0


if __name__ == "__main__":
    try:
        code = main()
    except SystemExit as stop:
        if isinstance(stop.code, str):
            log(stop.code)
        code = stop.code
    if isinstance(code, str):
        print(code, flush=True)
        code = 1
    stages_summary(code or 0)
    if LOG is not None:
        print(f"  the log: {LOG.name}", flush=True)
    sys.exit(code)
