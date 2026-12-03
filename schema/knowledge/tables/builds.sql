-- knowledge.builds: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE knowledge_owner;

CREATE TABLE knowledge.builds (
    id uuid DEFAULT uuidv7() NOT NULL,
    engine_version text NOT NULL,
    flavor text NOT NULL,
    build text NOT NULL,
    image text NOT NULL,
    digest text NOT NULL,
    "position" numeric NOT NULL,
    found_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT builds_build_check CHECK ((build ~ '^[0-9]+(\.[0-9]+)+([.-][0-9A-Za-z]+)*$'::text)),
    CONSTRAINT builds_check CHECK ((split_part(engine_version, '/'::text, 1) = split_part(flavor, '/'::text, 1))),
    CONSTRAINT builds_build_check2 CHECK (((build = split_part(engine_version, '/'::text, 2)) OR (build ~~ (split_part(engine_version, '/'::text, 2) || '.%'::text)))),
    CONSTRAINT builds_digest_check CHECK ((digest ~ '^sha256:[0-9a-f]{64}$'::text)),
    CONSTRAINT builds_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT builds_image_check CHECK ((length(image) >= 1)),
    CONSTRAINT builds_position_check CHECK (("position" > (0)::numeric)),
    CONSTRAINT builds_digest_key UNIQUE (digest),
    CONSTRAINT builds_flavor_build_key UNIQUE (flavor, build),
    CONSTRAINT builds_flavor_position_key UNIQUE (flavor, "position"),
    CONSTRAINT builds_pkey PRIMARY KEY (id),
    CONSTRAINT builds_engine_version_fkey FOREIGN KEY (engine_version) REFERENCES cortex.engine_versions(id),
    CONSTRAINT builds_flavor_fkey FOREIGN KEY (flavor) REFERENCES cortex.engine_flavors(id)
);

COMMENT ON TABLE knowledge.builds IS 'every server build the knowledge has met, each the official image of one version of one flavor of an engine, with its image''s digest: what every fact, probe run and harvest is of.';

COMMENT ON COLUMN knowledge.builds.id IS 'a UUIDv7 made with its row';

COMMENT ON COLUMN knowledge.builds.engine_version IS 'the version line it belongs to (mysql/8.0)';

COMMENT ON COLUMN knowledge.builds.flavor IS 'the flavor (mysql/mysql, mysql/percona)';

COMMENT ON COLUMN knowledge.builds.build IS 'as the server names itself in VERSION() (8.0.46)';

COMMENT ON COLUMN knowledge.builds.image IS 'the image it was run from (mysql:8.0)';

COMMENT ON COLUMN knowledge.builds.digest IS 'the image''s content digest: a tag that moves to other content is another build';

COMMENT ON COLUMN knowledge.builds."position" IS 'its place among its flavor''s builds, oldest first: builds compare by it';

COMMENT ON COLUMN knowledge.builds.found_at IS 'when the knowledge first met it';

CREATE INDEX builds_engine_version ON knowledge.builds USING btree (engine_version);

GRANT SELECT ON TABLE knowledge.builds TO cortex_service;
GRANT SELECT ON TABLE knowledge.builds TO cortex_agent;
GRANT SELECT ON TABLE knowledge.builds TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE knowledge.builds TO knowledge_service;
GRANT INSERT,DELETE,UPDATE ON TABLE knowledge.builds TO cortex_owner;
GRANT SELECT,REFERENCES ON TABLE knowledge.builds TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.builds TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.builds TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.builds TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.builds TO ui_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.builds TO engine_mysql_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.builds TO engine_mysql_service;
RESET SESSION AUTHORIZATION;

RESET ROLE;
