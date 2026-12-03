-- knowledge.rule_evidence: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE knowledge_owner;

CREATE TABLE knowledge.rule_evidence (
    id uuid DEFAULT uuidv7() NOT NULL,
    rule uuid NOT NULL,
    probe_run uuid,
    passage uuid,
    harvest uuid,
    CONSTRAINT rule_evidence_check CHECK ((num_nonnulls(probe_run, passage, harvest) = 1)),
    CONSTRAINT rule_evidence_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT rule_evidence_pkey PRIMARY KEY (id),
    CONSTRAINT rule_evidence_harvest_fkey FOREIGN KEY (harvest) REFERENCES knowledge.harvests(id),
    CONSTRAINT rule_evidence_passage_fkey FOREIGN KEY (passage) REFERENCES knowledge.passages(id),
    CONSTRAINT rule_evidence_probe_run_fkey FOREIGN KEY (probe_run) REFERENCES knowledge.probe_runs(id),
    CONSTRAINT rule_evidence_rule_fkey FOREIGN KEY (rule) REFERENCES knowledge.rules(id) ON DELETE CASCADE
);

COMMENT ON TABLE knowledge.rule_evidence IS 'what a rule rests on, each one row of evidence: a probe run that proves it, a passage that documents it, or a harvest that lists what it depends on.';

COMMENT ON COLUMN knowledge.rule_evidence.id IS 'a UUIDv7 made with its row';

COMMENT ON COLUMN knowledge.rule_evidence.rule IS 'the rule';

COMMENT ON COLUMN knowledge.rule_evidence.probe_run IS 'a probe run that proves it';

COMMENT ON COLUMN knowledge.rule_evidence.passage IS 'a passage that documents it';

COMMENT ON COLUMN knowledge.rule_evidence.harvest IS 'a harvest it depends on';

CREATE INDEX rule_evidence_harvest ON knowledge.rule_evidence USING btree (harvest);

CREATE UNIQUE INDEX rule_evidence_one ON knowledge.rule_evidence USING btree (rule, COALESCE(probe_run, passage, harvest));

CREATE INDEX rule_evidence_passage ON knowledge.rule_evidence USING btree (passage);

CREATE INDEX rule_evidence_probe_run ON knowledge.rule_evidence USING btree (probe_run);

GRANT SELECT ON TABLE knowledge.rule_evidence TO cortex_service;
GRANT SELECT ON TABLE knowledge.rule_evidence TO cortex_agent;
GRANT SELECT ON TABLE knowledge.rule_evidence TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE knowledge.rule_evidence TO knowledge_service;
GRANT INSERT,DELETE,UPDATE ON TABLE knowledge.rule_evidence TO cortex_owner;
GRANT SELECT,REFERENCES ON TABLE knowledge.rule_evidence TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.rule_evidence TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.rule_evidence TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.rule_evidence TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.rule_evidence TO ui_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.rule_evidence TO engine_mysql_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.rule_evidence TO engine_mysql_service;
RESET SESSION AUTHORIZATION;

RESET ROLE;
