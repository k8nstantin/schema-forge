-- knowledge.hops: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE knowledge_owner;

CREATE TABLE knowledge.hops (
    id uuid DEFAULT uuidv7() NOT NULL,
    from_version text NOT NULL,
    to_version text NOT NULL,
    method text NOT NULL,
    support text NOT NULL,
    minimum_build text,
    sentence text NOT NULL,
    passage uuid,
    CONSTRAINT hops_check CHECK ((from_version <> to_version)),
    CONSTRAINT hops_from_version_check CHECK ((split_part(from_version, '/'::text, 1) = split_part(to_version, '/'::text, 1))),
    CONSTRAINT hops_support_check2 CHECK (((support = 'silent'::text) = (passage IS NULL))),
    CONSTRAINT hops_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT hops_method_check CHECK ((method = ANY (ARRAY['in_place'::text, 'dump_load'::text, 'replication'::text]))),
    CONSTRAINT hops_minimum_build_check CHECK ((minimum_build ~ '^[0-9]+(\.[0-9]+)+$'::text)),
    CONSTRAINT hops_sentence_check CHECK ((length(sentence) >= 1)),
    CONSTRAINT hops_support_check CHECK ((support = ANY (ARRAY['supported'::text, 'rollback_only'::text, 'not_supported'::text, 'silent'::text]))),
    CONSTRAINT hops_from_version_to_version_method_key UNIQUE (from_version, to_version, method),
    CONSTRAINT hops_pkey PRIMARY KEY (id),
    CONSTRAINT hops_from_version_fkey FOREIGN KEY (from_version) REFERENCES cortex.engine_versions(id),
    CONSTRAINT hops_passage_fkey FOREIGN KEY (passage) REFERENCES knowledge.passages(id),
    CONSTRAINT hops_to_version_fkey FOREIGN KEY (to_version) REFERENCES cortex.engine_versions(id)
);

COMMENT ON TABLE knowledge.hops IS 'one move between two version lines of an engine, up or down, by one method (in place, dump and load, replication), and whether it is supported, a rollback only, not supported, or not said; a route between any two lines is these hops in order, since no line may be skipped.';

COMMENT ON COLUMN knowledge.hops.id IS 'a UUIDv7 made with its row';

COMMENT ON COLUMN knowledge.hops.from_version IS 'the line it leaves (mysql/8.0)';

COMMENT ON COLUMN knowledge.hops.to_version IS 'the line it reaches (mysql/8.4)';

COMMENT ON COLUMN knowledge.hops.method IS 'how it is made';

COMMENT ON COLUMN knowledge.hops.support IS 'supported; a rollback only, when nothing new was used; not supported; silent: no source says';

COMMENT ON COLUMN knowledge.hops.minimum_build IS 'the oldest build of the line it leaves that may take it, where a source states one; NULL where none does';

COMMENT ON COLUMN knowledge.hops.sentence IS 'what is known, as the screens show it';

COMMENT ON COLUMN knowledge.hops.passage IS 'the passage that says so; NULL when silent';

CREATE INDEX hops_passage ON knowledge.hops USING btree (passage);

CREATE INDEX hops_to_version ON knowledge.hops USING btree (to_version);

GRANT SELECT ON TABLE knowledge.hops TO cortex_service;
GRANT SELECT ON TABLE knowledge.hops TO cortex_agent;
GRANT SELECT ON TABLE knowledge.hops TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE knowledge.hops TO knowledge_service;
GRANT INSERT,DELETE,UPDATE ON TABLE knowledge.hops TO cortex_owner;
GRANT SELECT,REFERENCES ON TABLE knowledge.hops TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.hops TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.hops TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.hops TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.hops TO ui_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.hops TO engine_mysql_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.hops TO engine_mysql_service;
RESET SESSION AUTHORIZATION;

RESET ROLE;
