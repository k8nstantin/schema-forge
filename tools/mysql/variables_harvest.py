#!/usr/bin/env python3
"""Harvests every system variable of each MySQL version from that version's own server, started fresh in a container
(so a value is the image's default; the helper starts it with --log-bin-trust-function-creators=1, which the output
names). For each variable it records what the server itself says, never a document:

  - scope: global, session or both: the server's answer to the SET probes below ("is a GLOBAL variable", "is a SESSION
    variable"), since SHOW SESSION VARIABLES also lists the global-only ones
  - the default value, global and session
  - its range and where its value came from, from performance_schema.variables_info (8.0 and later only)
  - whether it can be changed while the server runs: proven by a probe on the throwaway server, SET GLOBAL (and SET
    SESSION) of the variable to its own value; no error = settable at runtime; otherwise the server's own error text
    is kept as the proof (e.g. "Variable 'x' is a read only variable")

and a category, which is ours (grouped by the variable's name, labelled so in the output), not the server's.

  python3 tools/mysql/variables_harvest.py --out FILE [--only mysql:8.0,mysql:8.4]
  python3 tools/mysql/variables_harvest.py --recategorize FILE     (regroup a harvest by the rules here; no server)

Writes {image: {"version": ..., "options": [...], "variables": {name: {...}}}} as JSON; prints one summary line per server.
"""
import json
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
from sf.server_containers import MySQL  # noqa: E402
from sf.store_container import docker  # noqa: E402

SERVERS = ["mysql:5.7", "mysql:8.0", "mysql:8.4", "mysql:9.7"]
STARTED_WITH = ["--log-bin-trust-function-creators=1"]
ERR = re.compile(r"^ERROR (\d+) \(([0-9A-Z]{5})\) at line (\d+): (.*)$")
NAME = re.compile(r"^[A-Za-z0-9_]+$")

# our grouping, by name; the first rule that matches wins, so the narrow ones come first
CATEGORIES = [
    ("InnoDB storage", r"^(innodb_|ignore_builtin_innodb)"),
    ("Security and access", r"^(read_only|super_read_only|offline_mode|auto_generate_certs|activate_mandatory_roles)$"),
    ("Memory and caches", r"^(global_connection_memory|locked_in_memory|connection_memory)"),
    ("Connections and network", r"^(session_track_|create_admin_listener_thread)"),
    ("Locking and MyISAM", r"^(concurrent_insert|delay_key_write|low_priority|max_write_lock|max_delayed|delayed_|lock_wait|table_lock|metadata_locks|myisam|preload|key_|bulk_insert|flush|keep_files_on_create|sync_frm|external_locking|skip_external_locking)"),
    ("Replication and binary log", r"^(binlog_|log_bin|sync_binlog|gtid_|enforce_gtid|master_|slave_|replica_|relay_|rpl_|source_|group_replication|server_id|server_uuid|log_replica|log_slave|sync_master|sync_relay|sync_source|skip_slave|skip_replica|init_replica|init_slave|max_binlog|expire_logs_days|rbr_exec_mode|replication_|max_relay)"),
    ("Performance Schema", r"^performance_schema"),
    ("Security and access", r"(^ssl_|^tls_|password|^authentication|_authentication|^caching_sha2|^sha256|^require_secure|^admin_ssl|^admin_tls|^activate_all_roles|^mandatory_roles|^partial_revokes|^secure_|^local_infile|^automatic_sp_privileges|^check_proxy|^proxy_user|^external_user|^skip_show_database|^disconnect_on_expired|^generated_random|^block_encryption|^keyring|^default_table_encryption|^table_encryption)"),
    ("Text: character sets and names", r"^(character_set|collation_|lower_case_|default_collation|character_sets_dir)"),
    ("Time", r"^(time_zone|system_time_zone|explicit_defaults_for_timestamp|timestamp|default_week_format|date_format|datetime_format|time_format|lc_time_names)"),
    ("Scheduling", r"^event_scheduler"),
    ("Optimizer", r"^(optimizer_|eq_range_index_dive|range_optimizer|max_seeks_for_key|max_join_size|cte_max|histogram_|internal_tmp|use_secondary_engine|secondary_engine|select_into|max_points_in_geometry|parser_max|max_length_for_sort|max_sort_length|enable_secondary_engine|external_table_|multi_range_count)"),
    ("SQL behaviour", r"^(sql_|autocommit|transaction_|tx_|completion_type|foreign_key_checks|unique_checks|big_tables|div_precision|max_execution_time|max_error_count|max_sp_recursion|old_alter_table|show_create_table|updatable_views|auto_increment|default_storage_engine|default_tmp_storage_engine|disabled_storage_engines|end_markers|insert_id|last_insert_id|identity|new$|old$|old_passwords|regexp_|group_concat|ft_|cte_|windowing|print_identified|show_gipk|generated_invisible|innodb$|create_admin|require_row_format|explain_|resultset|block_size|avoid_temporal_upgrade|xa_detach_on_prepare|restrict_fk_on_non_standard_key|enable_cascade_triggers|max_insert_delayed_threads)"),
    ("Connections and network", r"(_timeout$|^max_connections|^max_user_connections|^max_connect_errors|^max_allowed_packet|^thread_|^back_log|^port$|^bind_address|^socket$|^skip_networking|^skip_name_resolve|^admin_|^mysqlx|^net_|^init_connect|^max_prepared|^host_cache|^protocol_compression|^skip_external_locking|^report_|^named_pipe|^shared_memory|^offline_mode|^connection_|^create_admin_listener|^extra_)"),
    ("Memory and caches", r"(_buffer_size$|_cache_size$|_buffer$|^table_open_cache|^table_definition_cache|^tmp_table_size|^max_heap_table_size|^key_|^query_cache|^query_alloc|^query_prealloc|^range_alloc|^transaction_alloc|^transaction_prealloc|^stored_program_cache|^schema_definition_cache|^tablespace_definition_cache|^temptable_|^max_tmp_tables|^open_files_limit|^large_|^parser_|^host_cache_size|^bulk_insert)"),
    ("Logging and diagnostics", r"^(log_|general_log|slow_|long_query_time|min_examined_row_limit|binlog$|terminology_use|profiling|core_file|debug|log$|max_digest_length|sql_log_off|show_old_temporals)"),
    ("Files and paths", r"(^datadir|^basedir|^tmpdir|^plugin_dir|^pid_file|_dir$|_file$|^lc_messages|^init_file|^persisted_globals|^persist_|^ignore_db_dirs)"),
    ("Server identity and features", r"^(version|hostname|license|have_|protocol_version|server_|lc_|default_password|character_set_system|immediate_server|original_|pseudo_|rand_|warning_count|error_count|statement_id|session_track|ngram_|mecab|resultset_metadata|information_schema_stats|stored_program|skip_|ft_|check_|build_id|container_aware|show_compatibility_56)"),
]


def category(name):
    for label, pattern in CATEGORIES:
        if re.search(pattern, name):
            return label
    return "Other"


END = "sf-probe-end"


def probe(server, statements):
    """Runs one statement per line with --force; returns {line: (errno, sqlstate, message)} for each that failed.
    A statement with no error counts as accepted only if the client ran the whole script: the last line selects a
    marker that must come back, and any stderr line that is not a statement's error (or the client's warning) stops
    the harvest, so a client that died part way never turns the statements it did not run into proofs."""
    r = docker("exec", "-i", server.name, "mysql", "-uroot", server.CLIENT, "--force", "-N", "-B",
               stdin="".join(s + "\n" for s in statements) + f"SELECT '{END}';\n")
    errors, stray = {}, []
    for line in r.stderr.splitlines():
        m = ERR.match(line.strip())
        if m:
            errors[int(m.group(3))] = (int(m.group(1)), m.group(2), m.group(4))
        elif line.strip() and not line.startswith("mysql: [Warning]"):
            stray.append(line.strip())
    if stray or END not in r.stdout.split():
        raise SystemExit(f"{server.image}: the probe script did not run to its end: {stray[:3] or 'no end marker'}")
    if len(statements) + 1 in errors:
        raise SystemExit(f"{server.image}: the end marker itself failed: {errors[len(statements) + 1]}")
    return errors


def harvest(image):
    """The sweep on a fresh server of image, started and removed here."""
    with MySQL(image, name="sf-variables") as s:
        return sweep(s)


def sweep(s):
    """The system-variable sweep on a server already running (s, a sf.server_containers.MySQL), so one fresh server
    serves every kind's sweep (tools/mysql/mysql_harvest.py). The probes run last, since PERSIST_ONLY writes the
    server's persisted settings: a caller runs this after every read-only sweep of the same server."""
    image = s.image
    version = s.json("SELECT JSON_ARRAY(VERSION(), @@version_comment)")
    glob = {r[0]: r[1] if len(r) > 1 else "" for r in s.rows(["SHOW GLOBAL VARIABLES"])}
    sess = {r[0]: r[1] if len(r) > 1 else "" for r in s.rows(["SHOW SESSION VARIABLES"])}
    info = {}
    try:
        for name, source, lo, hi in s.json("SELECT JSON_ARRAYAGG(JSON_ARRAY(VARIABLE_NAME, VARIABLE_SOURCE, MIN_VALUE, MAX_VALUE)) "
                                            "FROM performance_schema.variables_info") or []:
            info[name] = {"source": source, "min": lo, "max": hi}
    except Exception as e:  # 5.7 has no variables_info
        info = {"_absent": str(e)[:200]}
    names = sorted(set(glob) | set(sess))
    bad = [n for n in names if not NAME.match(n)]
    if bad:
        raise SystemExit(f"{image}: variable names the probe cannot write unquoted: {bad[:5]}")
    # SET of each variable to its own value, one per line; global ones first, then session ones
    lines, what = [], []
    for n in names:
        if n in glob:
            lines.append(f"SET GLOBAL {n} = @@GLOBAL.{n};")
            what.append((n, "global"))
    for n in names:
        if n in sess:
            lines.append(f"SET SESSION {n} = @@SESSION.{n};")
            what.append((n, "session"))
    errors = probe(s, lines)
    # a read-only global variable may still be set for the next start with SET PERSIST_ONLY (8.0 and later); the
    # server refuses some ("a non persistent read only variable"), so each is probed too
    ro = [n for k, (n, kind) in enumerate(what, 1) if kind == "global" and errors.get(k) and "read only" in errors[k][2]]
    persist_only = probe(s, [f"SET PERSIST_ONLY {n} = @@GLOBAL.{n};" for n in ro]) if "_absent" not in info else None
    alive = s.json("SELECT JSON_ARRAY(1)")
    out = {}
    for n in names:
        scope = "both" if n in glob and n in sess else "global" if n in glob else "session"
        v = {"scope": scope, "global": glob.get(n), "session": sess.get(n), "category": category(n)}
        if n in info:
            v.update(info[n])
        out[n] = v
    for k, (n, kind) in enumerate(what, 1):
        e = errors.get(k)
        out[n]["set_" + kind] = True if e is None else {"errno": e[0], "sqlstate": e[1], "message": e[2]}
    if persist_only is not None:
        for k, n in enumerate(ro, 1):
            e = persist_only.get(k)
            out[n]["persist_only"] = True if e is None else {"errno": e[0], "sqlstate": e[1], "message": e[2]}
    # SHOW SESSION VARIABLES lists the global-only ones too, so the scope is the server's answer to the SET probes
    for n, v in out.items():
        g, se = v.get("set_global"), v.get("set_session")
        if isinstance(g, dict) and "is a SESSION variable" in g["message"]:
            v["scope"] = "session"
        elif isinstance(se, dict) and "is a GLOBAL variable" in se["message"]:
            v["scope"] = "global"
        elif isinstance(g, dict) and isinstance(se, dict) and "read only" in g["message"] and "read only" in se["message"]:
            v["scope"] = "unknown"  # read only both ways (5.7 says so before the scope): the probe cannot tell
    return {"version": version, "options": STARTED_WITH, "category_source": "ours, by the variable's name",
            "probe": "SET GLOBAL|SESSION <name> = <its own value>, on a fresh throwaway server",
            "still_answering_after_probe": bool(alive), "variables": out}


def main(argv):
    if "--recategorize" in argv:  # regroup a harvest by the rules above, no server started
        path = argv[argv.index("--recategorize") + 1]
        with open(path) as f:
            data = json.load(f)
        for h in data.values():
            for n, v in h["variables"].items():
                v["category"] = category(n)
        with open(path, "w") as f:
            json.dump(data, f, indent=1, sort_keys=True)
        print(f"regrouped {path}")
        return 0
    if "--out" not in argv:
        print(__doc__)
        return 2
    path = argv[argv.index("--out") + 1]
    only = argv[argv.index("--only") + 1].split(",") if "--only" in argv else SERVERS
    data = {}
    if os.path.exists(path):
        with open(path) as f:
            data = json.load(f)
    for image in only:
        h = harvest(image)
        data[image] = h
        with open(path, "w") as f:
            json.dump(data, f, indent=1, sort_keys=True)
        vs = list(h["variables"].values())
        runtime = [v for v in vs if v.get("set_global") is True or v.get("set_session") is True]
        ro = [v for v in vs if v not in runtime and any(isinstance(v.get(k), dict) and "read only" in v[k]["message"]
                                                       for k in ("set_global", "set_session"))]
        untested = len(vs) - len(runtime) - len(ro)
        po = sum(1 for v in ro if v.get("persist_only") is True)
        tried = any("persist_only" in v for v in ro)
        print(f"{image} {h['version'][0]}: {len(vs)} variables; settable at runtime {len(runtime)}; read only {len(ro)} "
              f"({f'of them PERSIST_ONLY accepted {po}' if tried else 'PERSIST_ONLY not on this version, not tried'}); "
              f"not settled by the probe {untested}; "
              f"answering after the probe: {h['still_answering_after_probe']}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
