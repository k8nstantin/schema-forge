-- knowledge.verifications: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE knowledge_owner;

CREATE TABLE knowledge.verifications (
    id uuid DEFAULT uuidv7() NOT NULL,
    stage_run uuid NOT NULL,
    check_key text NOT NULL,
    passed boolean NOT NULL,
    found text NOT NULL,
    checked_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT verifications_check_key_check CHECK ((check_key ~ '^[a-z][a-z0-9_]*$'::text)),
    CONSTRAINT verifications_found_check CHECK ((length(found) >= 1)),
    CONSTRAINT verifications_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT verifications_pkey PRIMARY KEY (id),
    CONSTRAINT verifications_stage_run_check_key_key UNIQUE (stage_run, check_key),
    CONSTRAINT verifications_stage_run_fkey FOREIGN KEY (stage_run) REFERENCES knowledge.stage_runs(id)
);

COMMENT ON TABLE knowledge.verifications IS 'one self-check of one stage run (two fresh servers agree, the count matches the server''s own, the probe script reached its end, the source matches the harvest), passed or failed, with what it found; a stage writes its rows only when all of its checks passed.';

COMMENT ON COLUMN knowledge.verifications.id IS 'a UUIDv7 made with its row';

COMMENT ON COLUMN knowledge.verifications.stage_run IS 'the stage run it checked';

COMMENT ON COLUMN knowledge.verifications.check_key IS 'which check (two_runs_agree, count_matches_server, script_reached_end, source_matches_harvest)';

COMMENT ON COLUMN knowledge.verifications.passed IS 'whether it passed';

COMMENT ON COLUMN knowledge.verifications.found IS 'what it found, in words and numbers (655 = 655; 0 probe results differ; 3 lines not reached)';

COMMENT ON COLUMN knowledge.verifications.checked_at IS 'when';

GRANT SELECT ON TABLE knowledge.verifications TO cortex_service;
GRANT SELECT ON TABLE knowledge.verifications TO cortex_agent;
GRANT SELECT ON TABLE knowledge.verifications TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE knowledge.verifications TO knowledge_service;
GRANT INSERT,DELETE,UPDATE ON TABLE knowledge.verifications TO cortex_owner;
GRANT SELECT,REFERENCES ON TABLE knowledge.verifications TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.verifications TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.verifications TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.verifications TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.verifications TO ui_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.verifications TO engine_mysql_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.verifications TO engine_mysql_service;
RESET SESSION AUTHORIZATION;

RESET ROLE;
