-- knowledge.refreshes: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE knowledge_owner;

CREATE TABLE knowledge.refreshes (
    id uuid DEFAULT uuidv7() NOT NULL,
    asked_by text NOT NULL,
    reason text NOT NULL,
    tools text NOT NULL,
    started_at timestamp with time zone DEFAULT now() NOT NULL,
    ended_at timestamp with time zone,
    outcome text DEFAULT 'running'::text NOT NULL,
    CONSTRAINT refreshes_asked_by_check CHECK ((length(asked_by) >= 1)),
    CONSTRAINT refreshes_check CHECK (((outcome = 'running'::text) = (ended_at IS NULL))),
    CONSTRAINT refreshes_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT refreshes_outcome_check CHECK ((outcome = ANY (ARRAY['running'::text, 'stored'::text, 'failed'::text]))),
    CONSTRAINT refreshes_reason_check CHECK ((length(reason) >= 1)),
    CONSTRAINT refreshes_tools_check CHECK ((length(tools) >= 1)),
    CONSTRAINT refreshes_pkey PRIMARY KEY (id)
);

COMMENT ON TABLE knowledge.refreshes IS 'one run of the refresher, the one process that writes the knowledge, asked for by a person (harvesting is costly, so it runs on demand only): who asked, why, the tools'' versions, and how it ended.';

COMMENT ON COLUMN knowledge.refreshes.id IS 'a UUIDv7 made with its row: refreshes order by it';

COMMENT ON COLUMN knowledge.refreshes.asked_by IS 'who asked for it, as they sign in (an account, a person''s name)';

COMMENT ON COLUMN knowledge.refreshes.reason IS 'what it was asked for (new release 8.4.14; again for 8.0.46)';

COMMENT ON COLUMN knowledge.refreshes.tools IS 'the repository commit its tools ran from, so any fact can be made again the same way';

COMMENT ON COLUMN knowledge.refreshes.started_at IS 'when it began';

COMMENT ON COLUMN knowledge.refreshes.ended_at IS 'when it ended; NULL while it runs';

COMMENT ON COLUMN knowledge.refreshes.outcome IS 'running; stored: every stage passed its checks and wrote its rows; failed: a stage did not, and wrote nothing';

CREATE UNIQUE INDEX refreshes_one_running ON knowledge.refreshes USING btree ((true)) WHERE (outcome = 'running'::text);

GRANT SELECT ON TABLE knowledge.refreshes TO cortex_service;
GRANT SELECT ON TABLE knowledge.refreshes TO cortex_agent;
GRANT SELECT ON TABLE knowledge.refreshes TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE knowledge.refreshes TO knowledge_service;
GRANT INSERT,DELETE,UPDATE ON TABLE knowledge.refreshes TO cortex_owner;
GRANT SELECT,REFERENCES ON TABLE knowledge.refreshes TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.refreshes TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.refreshes TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.refreshes TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.refreshes TO ui_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.refreshes TO engine_mysql_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.refreshes TO engine_mysql_service;
RESET SESSION AUTHORIZATION;

RESET ROLE;
