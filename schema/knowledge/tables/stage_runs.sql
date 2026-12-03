-- knowledge.stage_runs: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE knowledge_owner;

CREATE TABLE knowledge.stage_runs (
    id uuid DEFAULT uuidv7() NOT NULL,
    refresh uuid NOT NULL,
    stage text NOT NULL,
    build uuid,
    tool text NOT NULL,
    started_at timestamp with time zone DEFAULT now() NOT NULL,
    ended_at timestamp with time zone,
    outcome text DEFAULT 'running'::text NOT NULL,
    rows integer,
    errno integer,
    sqlstate text,
    message text,
    CONSTRAINT stage_runs_check CHECK (((outcome = 'running'::text) = (ended_at IS NULL))),
    CONSTRAINT stage_runs_outcome_check2 CHECK (((outcome <> 'passed'::text) OR (rows IS NOT NULL))),
    CONSTRAINT stage_runs_outcome_check3 CHECK (((outcome <> 'failed'::text) OR (message IS NOT NULL))),
    CONSTRAINT stage_runs_errno_check CHECK (((errno IS NULL) = (sqlstate IS NULL))),
    CONSTRAINT stage_runs_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT stage_runs_message_check CHECK ((length(message) >= 1)),
    CONSTRAINT stage_runs_outcome_check CHECK ((outcome = ANY (ARRAY['running'::text, 'passed'::text, 'failed'::text]))),
    CONSTRAINT stage_runs_rows_check CHECK ((rows >= 0)),
    CONSTRAINT stage_runs_sqlstate_check CHECK ((sqlstate ~ '^[0-9A-Z]{5}$'::text)),
    CONSTRAINT stage_runs_stage_check CHECK ((stage = ANY (ARRAY['find_builds'::text, 'harvest'::text, 'probe'::text, 'read_source'::text, 'read_manual'::text, 'infer'::text, 'prove_whole'::text, 'pack'::text]))),
    CONSTRAINT stage_runs_tool_check CHECK ((tool ~ '^tools/[a-z0-9_/]+\.py( [a-z0-9_:.,-]+)?$'::text)),
    CONSTRAINT stage_runs_pkey PRIMARY KEY (id),
    CONSTRAINT stage_runs_build_fkey FOREIGN KEY (build) REFERENCES knowledge.builds(id),
    CONSTRAINT stage_runs_refresh_fkey FOREIGN KEY (refresh) REFERENCES knowledge.refreshes(id)
);

COMMENT ON TABLE knowledge.stage_runs IS 'one stage of one refresh (finding builds, a harvest, the probes, reading the source or the manual, inferring, proving the whole, packing), on one build or none, with its tool, its count and how it ended; every row of evidence and every fact names the stage run that wrote it.';

COMMENT ON COLUMN knowledge.stage_runs.id IS 'a UUIDv7 made with its row';

COMMENT ON COLUMN knowledge.stage_runs.refresh IS 'the refresh it is part of';

COMMENT ON COLUMN knowledge.stage_runs.stage IS 'which stage';

COMMENT ON COLUMN knowledge.stage_runs.build IS 'the build it ran on; NULL for a stage of no one build (finding builds, packing)';

COMMENT ON COLUMN knowledge.stage_runs.tool IS 'the tool and what it was asked for (tools/mysql/variables_harvest.py system_variable)';

COMMENT ON COLUMN knowledge.stage_runs.started_at IS 'when it began';

COMMENT ON COLUMN knowledge.stage_runs.ended_at IS 'when it ended; NULL while it runs';

COMMENT ON COLUMN knowledge.stage_runs.outcome IS 'running; passed: its checks passed and its rows are written; failed: a check failed or it stopped, and nothing of it is a fact';

COMMENT ON COLUMN knowledge.stage_runs.rows IS 'how many rows it wrote; NULL while it runs';

COMMENT ON COLUMN knowledge.stage_runs.errno IS 'a server''s error that stopped it, as the server gave it; NULL otherwise';

COMMENT ON COLUMN knowledge.stage_runs.sqlstate IS 'that error''s SQLSTATE';

COMMENT ON COLUMN knowledge.stage_runs.message IS 'what stopped it, in the server''s or the tool''s own words; NULL when it passed';

CREATE INDEX stage_runs_build ON knowledge.stage_runs USING btree (build);

CREATE INDEX stage_runs_refresh ON knowledge.stage_runs USING btree (refresh);

GRANT SELECT ON TABLE knowledge.stage_runs TO cortex_service;
GRANT SELECT ON TABLE knowledge.stage_runs TO cortex_agent;
GRANT SELECT ON TABLE knowledge.stage_runs TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE knowledge.stage_runs TO knowledge_service;
GRANT INSERT,DELETE,UPDATE ON TABLE knowledge.stage_runs TO cortex_owner;
GRANT SELECT,REFERENCES ON TABLE knowledge.stage_runs TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.stage_runs TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.stage_runs TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.stage_runs TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.stage_runs TO ui_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.stage_runs TO engine_mysql_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.stage_runs TO engine_mysql_service;
RESET SESSION AUTHORIZATION;

RESET ROLE;
