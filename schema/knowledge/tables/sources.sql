-- knowledge.sources: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE knowledge_owner;

CREATE TABLE knowledge.sources (
    id uuid DEFAULT uuidv7() NOT NULL,
    kind text NOT NULL,
    locator text NOT NULL,
    engine_version text,
    sha256 text NOT NULL,
    read_by uuid NOT NULL,
    read_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT sources_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT sources_kind_check CHECK ((kind = ANY (ARRAY['manual'::text, 'release_notes'::text, 'source_code'::text, 'upgrade_checker'::text]))),
    CONSTRAINT sources_locator_check CHECK ((length(locator) >= 1)),
    CONSTRAINT sources_sha256_check CHECK ((sha256 ~ '^[0-9a-f]{64}$'::text)),
    CONSTRAINT sources_locator_sha256_key UNIQUE (locator, sha256),
    CONSTRAINT sources_pkey PRIMARY KEY (id),
    CONSTRAINT sources_engine_version_fkey FOREIGN KEY (engine_version) REFERENCES cortex.engine_versions(id),
    CONSTRAINT sources_read_by_fkey FOREIGN KEY (read_by) REFERENCES knowledge.stage_runs(id)
);

COMMENT ON TABLE knowledge.sources IS 'one document or file read as evidence (a manual page, a release note, a source file at a release''s tag, the upgrade checker''s report), with where it is and its content''s hash, so a changed page is read again and the old one kept.';

COMMENT ON COLUMN knowledge.sources.id IS 'a UUIDv7 made with its row';

COMMENT ON COLUMN knowledge.sources.kind IS 'what it is';

COMMENT ON COLUMN knowledge.sources.locator IS 'where: a page''s address, or a file''s path at a tag (mysql-server@mysql-8.0.46:sql/sys_vars.cc)';

COMMENT ON COLUMN knowledge.sources.engine_version IS 'the version it speaks of; NULL for one that speaks of several';

COMMENT ON COLUMN knowledge.sources.sha256 IS 'its content''s hash as read';

COMMENT ON COLUMN knowledge.sources.read_by IS 'the stage run that read it';

COMMENT ON COLUMN knowledge.sources.read_at IS 'when';

CREATE INDEX sources_engine_version ON knowledge.sources USING btree (engine_version);

CREATE INDEX sources_read_by ON knowledge.sources USING btree (read_by);

GRANT SELECT ON TABLE knowledge.sources TO cortex_service;
GRANT SELECT ON TABLE knowledge.sources TO cortex_agent;
GRANT SELECT ON TABLE knowledge.sources TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE knowledge.sources TO knowledge_service;
GRANT INSERT,DELETE,UPDATE ON TABLE knowledge.sources TO cortex_owner;
GRANT SELECT,REFERENCES ON TABLE knowledge.sources TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.sources TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.sources TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.sources TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.sources TO ui_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.sources TO engine_mysql_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.sources TO engine_mysql_service;
RESET SESSION AUTHORIZATION;

RESET ROLE;
