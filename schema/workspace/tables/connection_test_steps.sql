-- workspace.connection_test_steps: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE workspace_owner;

CREATE TABLE workspace.connection_test_steps (
    id uuid DEFAULT uuidv7() NOT NULL,
    test uuid NOT NULL,
    "position" integer NOT NULL,
    step text NOT NULL,
    outcome text NOT NULL,
    said text NOT NULL,
    CONSTRAINT connection_test_steps_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT connection_test_steps_outcome_check CHECK ((outcome = ANY (ARRAY['passed'::text, 'warned'::text, 'failed'::text, 'skipped'::text]))),
    CONSTRAINT connection_test_steps_position_check CHECK ((("position" >= 1) AND ("position" <= 5))),
    CONSTRAINT connection_test_steps_said_check CHECK ((length(said) >= 1)),
    CONSTRAINT connection_test_steps_step_check CHECK ((step = ANY (ARRAY['reach'::text, 'secure'::text, 'sign_in'::text, 'version'::text, 'rights'::text]))),
    CONSTRAINT connection_test_steps_pkey PRIMARY KEY (id),
    CONSTRAINT connection_test_steps_test_position_key UNIQUE (test, "position"),
    CONSTRAINT connection_test_steps_test_fkey FOREIGN KEY (test) REFERENCES workspace.connection_tests(id) ON DELETE CASCADE
);

COMMENT ON TABLE workspace.connection_test_steps IS 'the five steps of a connection''s test, every engine''s, each with its outcome and what it said';

COMMENT ON COLUMN workspace.connection_test_steps.id IS 'a UUIDv7 made with its row';

COMMENT ON COLUMN workspace.connection_test_steps.test IS 'the test';

COMMENT ON COLUMN workspace.connection_test_steps."position" IS 'its place in the test: 1 first';

COMMENT ON COLUMN workspace.connection_test_steps.step IS 'which of the five: reach, secure, sign_in, version, rights';

COMMENT ON COLUMN workspace.connection_test_steps.outcome IS 'passed, warned, failed, or skipped after a step that failed';

COMMENT ON COLUMN workspace.connection_test_steps.said IS 'what it found, in words, never a secret';

GRANT SELECT,INSERT ON TABLE workspace.connection_test_steps TO cortex_service;
GRANT SELECT ON TABLE workspace.connection_test_steps TO cortex_agent;
GRANT SELECT ON TABLE workspace.connection_test_steps TO cortex_reader;

RESET ROLE;
