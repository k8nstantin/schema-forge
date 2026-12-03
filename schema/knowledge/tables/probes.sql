-- knowledge.probes: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE knowledge_owner;

CREATE TABLE knowledge.probes (
    id uuid DEFAULT uuidv7() NOT NULL,
    key text NOT NULL,
    kind uuid NOT NULL,
    aspect text NOT NULL,
    statements text NOT NULL,
    accepted_means text NOT NULL,
    refused_means text NOT NULL,
    CONSTRAINT probes_accepted_means_check CHECK ((length(accepted_means) >= 1)),
    CONSTRAINT probes_aspect_check CHECK ((aspect ~ '^[a-z][a-z0-9_]*$'::text)),
    CONSTRAINT probes_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT probes_key_check CHECK ((key ~ '^[a-z][a-z0-9_.]*$'::text)),
    CONSTRAINT probes_refused_means_check CHECK ((length(refused_means) >= 1)),
    CONSTRAINT probes_statements_check CHECK ((length(statements) >= 1)),
    CONSTRAINT probes_key_key UNIQUE (key),
    CONSTRAINT probes_kind_aspect_key UNIQUE (kind, aspect),
    CONSTRAINT probes_pkey PRIMARY KEY (id),
    CONSTRAINT probes_kind_fkey FOREIGN KEY (kind) REFERENCES knowledge.subject_kinds(id)
);

COMMENT ON TABLE knowledge.probes IS 'one test the refresher runs on every build, kept as data: its statements, the subject it tests, and what each outcome means, so a fact a catalog cannot state is proven on the server itself.';

COMMENT ON COLUMN knowledge.probes.id IS 'a UUIDv7 made with its row';

COMMENT ON COLUMN knowledge.probes.key IS 'as tools name it (variable.set_global, keyword.reserved)';

COMMENT ON COLUMN knowledge.probes.kind IS 'the kind of subject it tests';

COMMENT ON COLUMN knowledge.probes.aspect IS 'what of the subject it tests (settable_global, reserved)';

COMMENT ON COLUMN knowledge.probes.statements IS 'the statements it sends, {subject} standing for the subject''s name (SET GLOBAL {subject} = @@GLOBAL.{subject};)';

COMMENT ON COLUMN knowledge.probes.accepted_means IS 'what it proves when the server accepts it';

COMMENT ON COLUMN knowledge.probes.refused_means IS 'what it proves when the server refuses it';

GRANT SELECT ON TABLE knowledge.probes TO cortex_service;
GRANT SELECT ON TABLE knowledge.probes TO cortex_agent;
GRANT SELECT ON TABLE knowledge.probes TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE knowledge.probes TO knowledge_service;
GRANT INSERT,DELETE,UPDATE ON TABLE knowledge.probes TO cortex_owner;
GRANT SELECT,REFERENCES ON TABLE knowledge.probes TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.probes TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.probes TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.probes TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.probes TO ui_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.probes TO engine_mysql_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.probes TO engine_mysql_service;
RESET SESSION AUTHORIZATION;

RESET ROLE;
