-- knowledge.probe_runs: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE knowledge_owner;

CREATE TABLE knowledge.probe_runs (
    id uuid DEFAULT uuidv7() NOT NULL,
    stage_run uuid NOT NULL,
    probe uuid NOT NULL,
    subject uuid NOT NULL,
    build uuid NOT NULL,
    outcome text NOT NULL,
    errno integer,
    sqlstate text,
    message text,
    read_back text,
    ran_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT probe_runs_check CHECK (((outcome = 'refused'::text) = ((errno IS NOT NULL) AND (message IS NOT NULL)))),
    CONSTRAINT probe_runs_errno_check CHECK (((errno IS NULL) = (sqlstate IS NULL))),
    CONSTRAINT probe_runs_outcome_check2 CHECK (((outcome = 'changed'::text) = (read_back IS NOT NULL))),
    CONSTRAINT probe_runs_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT probe_runs_message_check CHECK ((length(message) >= 1)),
    CONSTRAINT probe_runs_outcome_check CHECK ((outcome = ANY (ARRAY['accepted'::text, 'refused'::text, 'changed'::text, 'lost'::text]))),
    CONSTRAINT probe_runs_sqlstate_check CHECK ((sqlstate ~ '^[0-9A-Z]{5}$'::text)),
    CONSTRAINT probe_runs_pkey PRIMARY KEY (id),
    CONSTRAINT probe_runs_stage_run_probe_subject_build_key UNIQUE (stage_run, probe, subject, build),
    CONSTRAINT probe_runs_build_fkey FOREIGN KEY (build) REFERENCES knowledge.builds(id),
    CONSTRAINT probe_runs_probe_fkey FOREIGN KEY (probe) REFERENCES knowledge.probes(id),
    CONSTRAINT probe_runs_stage_run_fkey FOREIGN KEY (stage_run) REFERENCES knowledge.stage_runs(id),
    CONSTRAINT probe_runs_subject_fkey FOREIGN KEY (subject) REFERENCES knowledge.subjects(id)
);

COMMENT ON TABLE knowledge.probe_runs IS 'one run of one probe on one subject on one build, with the server''s own answer: accepted, refused (its errno, SQLSTATE and message, exactly), changed on read-back, or the connection lost; appended, never changed.';

COMMENT ON COLUMN knowledge.probe_runs.id IS 'a UUIDv7 made with its row';

COMMENT ON COLUMN knowledge.probe_runs.stage_run IS 'the stage run that ran it';

COMMENT ON COLUMN knowledge.probe_runs.probe IS 'the probe';

COMMENT ON COLUMN knowledge.probe_runs.subject IS 'the subject it ran on';

COMMENT ON COLUMN knowledge.probe_runs.build IS 'the build it ran on';

COMMENT ON COLUMN knowledge.probe_runs.outcome IS 'accepted; refused with an error; changed: accepted, but read back otherwise than sent; lost: the connection dropped';

COMMENT ON COLUMN knowledge.probe_runs.errno IS 'the server''s error number when refused';

COMMENT ON COLUMN knowledge.probe_runs.sqlstate IS 'its SQLSTATE';

COMMENT ON COLUMN knowledge.probe_runs.message IS 'the server''s message, exactly as it gave it';

COMMENT ON COLUMN knowledge.probe_runs.read_back IS 'what was read back when it changed';

COMMENT ON COLUMN knowledge.probe_runs.ran_at IS 'when';

CREATE INDEX probe_runs_build ON knowledge.probe_runs USING btree (build);

CREATE INDEX probe_runs_probe ON knowledge.probe_runs USING btree (probe);

CREATE INDEX probe_runs_subject ON knowledge.probe_runs USING btree (subject, build);

GRANT SELECT ON TABLE knowledge.probe_runs TO cortex_service;
GRANT SELECT ON TABLE knowledge.probe_runs TO cortex_agent;
GRANT SELECT ON TABLE knowledge.probe_runs TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE knowledge.probe_runs TO knowledge_service;
GRANT INSERT,DELETE,UPDATE ON TABLE knowledge.probe_runs TO cortex_owner;
GRANT SELECT,REFERENCES ON TABLE knowledge.probe_runs TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.probe_runs TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.probe_runs TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.probe_runs TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.probe_runs TO ui_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.probe_runs TO engine_mysql_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.probe_runs TO engine_mysql_service;
RESET SESSION AUTHORIZATION;

RESET ROLE;
