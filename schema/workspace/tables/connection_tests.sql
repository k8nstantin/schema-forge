-- workspace.connection_tests: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE workspace_owner;

CREATE TABLE workspace.connection_tests (
    id uuid DEFAULT uuidv7() NOT NULL,
    connection uuid NOT NULL,
    tested_at timestamp with time zone DEFAULT now() NOT NULL,
    passed boolean NOT NULL,
    source_version text,
    CONSTRAINT connection_tests_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT connection_tests_pkey PRIMARY KEY (id),
    CONSTRAINT connection_tests_connection_fkey FOREIGN KEY (connection) REFERENCES workspace.connections(id) ON DELETE CASCADE
);

COMMENT ON TABLE workspace.connection_tests IS 'every test of a connection, written whole when it ends: whether it passed and the version the source gave';

COMMENT ON COLUMN workspace.connection_tests.id IS 'a UUIDv7 made with its row';

COMMENT ON COLUMN workspace.connection_tests.connection IS 'the connection tested';

COMMENT ON COLUMN workspace.connection_tests.tested_at IS 'when it ran';

COMMENT ON COLUMN workspace.connection_tests.passed IS 'true when every step passed or warned';

COMMENT ON COLUMN workspace.connection_tests.source_version IS 'the version the source gave, as it gave it; NULL when it was not reached';

CREATE INDEX connection_tests_connection ON workspace.connection_tests USING btree (connection, tested_at);

GRANT SELECT,INSERT ON TABLE workspace.connection_tests TO cortex_service;
GRANT SELECT ON TABLE workspace.connection_tests TO cortex_agent;
GRANT SELECT ON TABLE workspace.connection_tests TO cortex_reader;
GRANT REFERENCES ON TABLE workspace.connection_tests TO insight_owner;
GRANT REFERENCES ON TABLE workspace.connection_tests TO knowledge_owner;
GRANT REFERENCES ON TABLE workspace.connection_tests TO ui_owner;
GRANT REFERENCES ON TABLE workspace.connection_tests TO engine_mysql_owner;
GRANT REFERENCES ON TABLE workspace.connection_tests TO cortex_owner WITH GRANT OPTION;

RESET ROLE;
