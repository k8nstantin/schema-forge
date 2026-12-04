-- workspace.connection_test_rights: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE workspace_owner;

CREATE TABLE workspace.connection_test_rights (
    id uuid DEFAULT uuidv7() NOT NULL,
    test uuid NOT NULL,
    "position" integer NOT NULL,
    "grant" text NOT NULL,
    CONSTRAINT connection_test_rights_grant_check CHECK ((length("grant") >= 1)),
    CONSTRAINT connection_test_rights_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT connection_test_rights_position_check CHECK (("position" >= 1)),
    CONSTRAINT connection_test_rights_pkey PRIMARY KEY (id),
    CONSTRAINT connection_test_rights_test_position_key UNIQUE (test, "position"),
    CONSTRAINT connection_test_rights_test_fkey FOREIGN KEY (test) REFERENCES workspace.connection_tests(id) ON DELETE CASCADE
);

COMMENT ON TABLE workspace.connection_test_rights IS 'the grants the connection''s account holds, as the rights step of a test read them (SHOW GRANTS for MySQL), one statement each, never a secret';

COMMENT ON COLUMN workspace.connection_test_rights.id IS 'a UUIDv7 made with its row';

COMMENT ON COLUMN workspace.connection_test_rights.test IS 'the test that read it';

COMMENT ON COLUMN workspace.connection_test_rights."position" IS 'its place, as the server listed it';

COMMENT ON COLUMN workspace.connection_test_rights."grant" IS 'the grant, exactly as the server wrote it (GRANT SELECT, SHOW VIEW ON `shop`.* TO `reporter`@`%`)';

GRANT SELECT,INSERT ON TABLE workspace.connection_test_rights TO cortex_service;
GRANT SELECT ON TABLE workspace.connection_test_rights TO cortex_agent;
GRANT SELECT ON TABLE workspace.connection_test_rights TO cortex_reader;

RESET ROLE;
