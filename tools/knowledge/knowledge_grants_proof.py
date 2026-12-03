#!/usr/bin/env python3
"""Proves the knowledge's global tables (decision knowledge-global-tables) in a store installed exactly as the installer
installs it (tools/sf/plugin_installer.py install_all), in a PostgreSQL 18 container: knowledge_service writes the
knowledge owner's tables; engine_mysql_service writes MySQL's facts (engine_mysql's k_ tables), each pointing at
knowledge's rows; every other account reads both and writes neither; and the facts' own checks refuse a fact without
evidence, an absent fact that carries values, and two facts in force for one subject on one build. Prints a verdict per
check; exit 1 on any failure.

  python3 tools/knowledge/knowledge_grants_proof.py
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
from sf.plugin_installer import install_all  # noqa: E402
from sf.store_container import Store  # noqa: E402

FAILS = []


def check(ok, what, detail=""):
    print(f"  {'pass' if ok else 'FAIL'}  {what}" + ("" if ok else f": {detail.strip()[:300]}"))
    if not ok:
        FAILS.append(what)


def as_role(store, role, sql):
    return store.sql(f"BEGIN; SET ROLE {role}; {sql} COMMIT;", check=False)


def main():
    with Store(name="sf-knowledge-grants") as store:
        install_all(store)
        # knowledge_service writes the knowledge: a dimension, a refresh, a stage run, a build, a kind, a subject, a harvest
        rc, out, err = as_role(store, "knowledge_service", """
          INSERT INTO knowledge.dimensions (key, family, name, reach, position) VALUES ('server.settings', 'server', 'A server setting', 'hard', 14);
          INSERT INTO knowledge.refreshes (asked_by, reason, tools) VALUES ('proof', 'the grants proof', 'proof');
          INSERT INTO knowledge.stage_runs (refresh, stage, tool) SELECT id, 'harvest', 'tools/mysql/variables_harvest.py system_variable' FROM knowledge.refreshes;
          INSERT INTO knowledge.builds (engine_version, flavor, build, image, digest, position)
            VALUES ('mysql/8.0', 'mysql/mysql', '8.0.46', 'mysql:8.0', 'sha256:' || repeat('a', 64), 1);
          INSERT INTO knowledge.subject_kinds (engine, key, name, dimension, facts)
            SELECT 'mysql', 'system_variable', 'System variable', id, 'engine_mysql.k_variables_at' FROM knowledge.dimensions;
          INSERT INTO knowledge.subjects (kind, name, first_seen) SELECT k.id, 'event_scheduler', s.id FROM knowledge.subject_kinds k, knowledge.stage_runs s;
          INSERT INTO knowledge.subjects (kind, name, first_seen) SELECT k.id, 'expire_logs_days', s.id FROM knowledge.subject_kinds k, knowledge.stage_runs s;
          INSERT INTO knowledge.harvests (stage_run, build, kind, rows, server_count, complete)
            SELECT s.id, b.id, k.id, 655, 655, true FROM knowledge.stage_runs s, knowledge.builds b, knowledge.subject_kinds k;""")
        check(rc == 0, "knowledge_service writes the knowledge owner's tables", err)

        ids = "(SELECT id FROM knowledge.subjects WHERE name = '{0}'), (SELECT id FROM knowledge.builds), (SELECT id FROM knowledge.stage_runs), (SELECT id FROM knowledge.harvests)"
        rc, out, err = as_role(store, "engine_mysql_service", f"""
          INSERT INTO engine_mysql.k_variables_at (subject, build, written_by, harvest, state, default_global, default_session, scope)
            VALUES ({ids.format('event_scheduler')}, 'proven', 'ON', 'ON', 'global');
          INSERT INTO engine_mysql.k_variables_at (subject, build, written_by, harvest, state)
            VALUES ({ids.format('expire_logs_days')}, 'absent');""")
        check(rc == 0, "engine_mysql_service writes MySQL's facts, each pointing at knowledge's rows", err)

        # what each account may read, and the writes it is refused
        for role in ("cortex_service", "cortex_agent", "cortex_reader", "insight_service", "ui_service", "knowledge_service", "engine_mysql_service"):
            rc, out, err = as_role(store, role, "SELECT count(*) FROM knowledge.subjects; SELECT count(*) FROM engine_mysql.k_variables_at;")
            check(rc == 0 and out.split() == ["2", "2"], f"{role} reads knowledge.subjects and engine_mysql.k_variables_at (2 and 2 rows)", err or out)
        refused = [
            ("engine_mysql_service", "INSERT INTO knowledge.builds (engine_version, flavor, build, image, digest, position) VALUES ('mysql/8.4', 'mysql/mysql', '8.4.13', 'mysql:8.4', 'sha256:' || repeat('b', 64), 2);"),
            ("insight_service", "INSERT INTO knowledge.refreshes (asked_by, reason, tools) VALUES ('x', 'x', 'x');"),
            ("ui_service", "DELETE FROM engine_mysql.k_variables_at;"),
            ("knowledge_service", "UPDATE engine_mysql.k_variables_at SET state = 'documented';"),
            ("cortex_service", "DELETE FROM knowledge.subjects;"),
            ("cortex_agent", "INSERT INTO knowledge.dimensions (key, family, name, reach, position) VALUES ('x.y', 'server', 'x', 'hard', 99);"),
            ("cortex_reader", "UPDATE knowledge.builds SET image = 'x';"),
        ]
        for role, sql in refused:
            rc, out, err = as_role(store, role, sql)
            check(rc != 0 and "permission denied" in err, f"{role} may not: {sql.split(' (')[0].split(' SET')[0].split(';')[0]}", err or "it was let through")

        # the facts' own checks
        rc, out, err = as_role(store, "engine_mysql_service", f"""
          INSERT INTO engine_mysql.k_variables_at (subject, build, written_by, state, scope)
            VALUES ((SELECT id FROM knowledge.subjects WHERE name = 'event_scheduler'), (SELECT id FROM knowledge.builds), (SELECT id FROM knowledge.stage_runs), 'proven', 'global');""")
        check(rc != 0 and "check constraint" in err, "a proven fact with no evidence is refused", err or "it was let through")
        rc, out, err = as_role(store, "engine_mysql_service", f"""
          INSERT INTO engine_mysql.k_variables_at (subject, build, written_by, harvest, state, default_global)
            VALUES ({ids.format('expire_logs_days')}, 'absent', '10');""")
        check(rc != 0 and "check constraint" in err, "an absent fact that carries a value is refused", err or "it was let through")
        rc, out, err = as_role(store, "engine_mysql_service", f"""
          INSERT INTO engine_mysql.k_variables_at (subject, build, written_by, harvest, state, default_global, default_session, scope)
            VALUES ({ids.format('event_scheduler')}, 'proven', 'OFF', 'OFF', 'global');""")
        check(rc != 0 and "k_variables_at_in_force" in err, "a second fact in force for one subject on one build is refused", err or "it was let through")
        rc, out, err = as_role(store, "knowledge_service", "INSERT INTO knowledge.refreshes (asked_by, reason, tools) VALUES ('proof', 'a second at once', 'proof');")
        check(rc != 0 and "refreshes_one_running" in err, "a second refresh while one runs is refused", err or "it was let through")

        # pgvector (decision knowledge-vectors): the passages' embedding is a real vector, written by the refresher's
        # account and searched by distance by a reader; the extensions schema is used by all, created in by none
        typ = store.value("SELECT format_type(atttypid, atttypmod) FROM pg_attribute WHERE attrelid = 'knowledge.passages'::regclass AND attname = 'embedding';")
        check(typ == "extensions.vector", "knowledge.passages.embedding is pgvector's vector", typ)
        rc, out, err = as_role(store, "knowledge_service", """
          INSERT INTO knowledge.sources (kind, locator, sha256, read_by) SELECT 'manual', 'proof:page', repeat('c', 64), id FROM knowledge.stage_runs;
          INSERT INTO knowledge.passages (source, position, text, sha256, embedding, embedded_by)
            SELECT id, 1, 'event_scheduler is ON by default', repeat('d', 64), '[1,0,0]', 'proof' FROM knowledge.sources;
          INSERT INTO knowledge.passages (source, position, text, sha256, embedding, embedded_by)
            SELECT id, 2, 'time zones', repeat('e', 64), '[0,1,0]', 'proof' FROM knowledge.sources;""")
        check(rc == 0, "knowledge_service writes passages with their embeddings", err)
        rc, out, err = as_role(store, "cortex_reader", "SELECT position FROM knowledge.passages ORDER BY embedding OPERATOR(extensions.<=>) '[0.9,0.1,0]' LIMIT 1;")
        check(rc == 0 and out.strip() == "1", "a reader finds the nearest passage by cosine distance", err or out)
        # one rule for every subject a design uses: a fact condition named by a trait's value (an instance setting's
        # name), the trait joined by design; and the shapes the database refuses
        rc, out, err = as_role(store, "knowledge_service", """
          INSERT INTO knowledge.traits (engine, object_kind, key, table_name, column_name, joins_by) VALUES ('mysql', NULL, 'setting', 'engine_mysql.instance_settings', 'name', 'design');
          INSERT INTO knowledge.rules (engine, key, dimension, move, verdict, reach, sentence, state, proposed_by)
            SELECT 'mysql', 'proof.setting_gone', d.id, 'upgrade', 'breaks', 'hard', 'a setting the design persists is gone after the upgrade', 'proposed', s.id
            FROM knowledge.dimensions d, knowledge.stage_runs s;
          INSERT INTO knowledge.rule_fact_conditions (rule, grp, subject_kind, by_trait, aspect, test)
            SELECT r.id, 1, k.id, t.id, 'present', 'absent_after' FROM knowledge.rules r, knowledge.subject_kinds k, knowledge.traits t WHERE t.key = 'setting';
          INSERT INTO knowledge.rule_trait_conditions (rule, grp, trait, test, value) SELECT r.id, 1, t.id, 'contains_item', 'NO_AUTO_CREATE_USER' FROM knowledge.rules r, knowledge.traits t;""")
        check(rc == 0, "a rule for every setting a design persists: one fact condition named by a trait's value, the trait joined by design; a contains_item trait test", err)
        for what, sql in (
                ("a trait of the whole instance that names a kind of object", "INSERT INTO knowledge.traits (engine, object_kind, key, table_name, column_name, joins_by) VALUES ('mysql', 'mysql/table', 'x', 'engine_mysql.instances', 'sql_mode', 'design');"),
                ("a fact condition naming both one subject and a trait", "INSERT INTO knowledge.rule_fact_conditions (rule, grp, subject, subject_kind, by_trait, aspect, test) "
                 "SELECT r.id, 2, s.id, k.id, t.id, 'present', 'absent_after' FROM knowledge.rules r, knowledge.subjects s, knowledge.subject_kinds k, knowledge.traits t WHERE s.name = 'event_scheduler';"),
                ("a fact condition is on one build without its value", "INSERT INTO knowledge.rule_fact_conditions (rule, grp, subject, aspect, test) SELECT r.id, 3, s.id, 'scope', 'is' FROM knowledge.rules r, knowledge.subjects s WHERE s.name = 'event_scheduler';"),
                ("a contains_item trait test without its value", "INSERT INTO knowledge.rule_trait_conditions (rule, grp, trait, test) SELECT r.id, 2, t.id, 'contains_item' FROM knowledge.rules r, knowledge.traits t;")):
            rc, out, err = as_role(store, "knowledge_service", sql)
            check(rc != 0 and "check constraint" in err, f"refused: {what}", err or "it was let through")
        rc, out, err = as_role(store, "knowledge_owner", "CREATE TABLE extensions.v (i INT);")
        check(rc != 0 and "permission denied" in err, "no plugin's account or owner may create in the extensions schema (cortex_owner owns it, whoever installed)", err or "it was let through")
    print(f"{'FAIL' if FAILS else 'pass'}  knowledge grants: {len(FAILS)} findings")
    return 1 if FAILS else 0


if __name__ == "__main__":
    sys.exit(main())
