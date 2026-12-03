-- knowledge.dimensions: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE knowledge_owner;

CREATE TABLE knowledge.dimensions (
    id uuid DEFAULT uuidv7() NOT NULL,
    key text NOT NULL,
    family text NOT NULL,
    name text NOT NULL,
    reach text NOT NULL,
    "position" integer NOT NULL,
    CONSTRAINT dimensions_family_check CHECK ((family = ANY (ARRAY['server'::text, 'schema'::text, 'combined'::text]))),
    CONSTRAINT dimensions_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT dimensions_key_check CHECK ((key ~ '^[a-z][a-z_]*(\.[a-z][a-z_]*)?$'::text)),
    CONSTRAINT dimensions_name_check CHECK ((length(name) >= 1)),
    CONSTRAINT dimensions_position_check CHECK (("position" >= 1)),
    CONSTRAINT dimensions_reach_check CHECK ((reach = ANY (ARRAY['hard'::text, 'soft'::text]))),
    CONSTRAINT dimensions_key_key UNIQUE (key),
    CONSTRAINT dimensions_pkey PRIMARY KEY (id),
    CONSTRAINT dimensions_position_key UNIQUE ("position")
);

COMMENT ON TABLE knowledge.dimensions IS 'what a change can come from (the whale''s teeth): a server''s version, its settings, its accounts, a change to an object, another server; each hard (across versions of one engine) or soft (across flavors or engines), engine-neutral, seeded by the knowledge owner.';

COMMENT ON COLUMN knowledge.dimensions.id IS 'a UUIDv7 made with its row';

COMMENT ON COLUMN knowledge.dimensions.key IS 'as rules and the screens name it (server.version, schema.change)';

COMMENT ON COLUMN knowledge.dimensions.family IS 'server: what the server is and how it is set; schema: what a design holds; combined: several at once';

COMMENT ON COLUMN knowledge.dimensions.name IS 'as people say it (Upgrade or downgrade)';

COMMENT ON COLUMN knowledge.dimensions.reach IS 'hard: across versions of one engine, in scope now; soft: across flavors or engines, later';

COMMENT ON COLUMN knowledge.dimensions."position" IS 'its place in the list the screens show';

GRANT SELECT ON TABLE knowledge.dimensions TO cortex_service;
GRANT SELECT ON TABLE knowledge.dimensions TO cortex_agent;
GRANT SELECT ON TABLE knowledge.dimensions TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE knowledge.dimensions TO knowledge_service;
GRANT INSERT,DELETE,UPDATE ON TABLE knowledge.dimensions TO cortex_owner;
GRANT SELECT,REFERENCES ON TABLE knowledge.dimensions TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.dimensions TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.dimensions TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.dimensions TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.dimensions TO ui_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.dimensions TO engine_mysql_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.dimensions TO engine_mysql_service;
RESET SESSION AUTHORIZATION;

RESET ROLE;
