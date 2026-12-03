-- knowledge.passages: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE knowledge_owner;

CREATE TABLE knowledge.passages (
    id uuid DEFAULT uuidv7() NOT NULL,
    source uuid NOT NULL,
    "position" integer NOT NULL,
    text text NOT NULL,
    sha256 text NOT NULL,
    embedding extensions.vector,
    embedded_by text,
    CONSTRAINT passages_check CHECK (((embedding IS NULL) = (embedded_by IS NULL))),
    CONSTRAINT passages_embedded_by_check CHECK ((length(embedded_by) >= 1)),
    CONSTRAINT passages_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT passages_position_check CHECK (("position" >= 1)),
    CONSTRAINT passages_sha256_check CHECK ((sha256 ~ '^[0-9a-f]{64}$'::text)),
    CONSTRAINT passages_text_check CHECK ((length(text) >= 1)),
    CONSTRAINT passages_pkey PRIMARY KEY (id),
    CONSTRAINT passages_source_position_key UNIQUE (source, "position"),
    CONSTRAINT passages_source_fkey FOREIGN KEY (source) REFERENCES knowledge.sources(id)
);

COMMENT ON TABLE knowledge.passages IS 'one passage of a source, its text exactly as read, with its hash and, where vectors are on, its embedding (decision knowledge-vectors); a passage documents a fact, it never proves one.';

COMMENT ON COLUMN knowledge.passages.id IS 'a UUIDv7 made with its row';

COMMENT ON COLUMN knowledge.passages.source IS 'the source it is part of';

COMMENT ON COLUMN knowledge.passages."position" IS 'its place in the source';

COMMENT ON COLUMN knowledge.passages.text IS 'its text, exactly as read';

COMMENT ON COLUMN knowledge.passages.sha256 IS 'its text''s hash';

COMMENT ON COLUMN knowledge.passages.embedding IS 'its embedding, a pgvector vector of the model''s dimensions; NULL until made';

COMMENT ON COLUMN knowledge.passages.embedded_by IS 'the embedding model that made it; NULL with no embedding';

GRANT SELECT ON TABLE knowledge.passages TO cortex_service;
GRANT SELECT ON TABLE knowledge.passages TO cortex_agent;
GRANT SELECT ON TABLE knowledge.passages TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE knowledge.passages TO knowledge_service;
GRANT INSERT,DELETE,UPDATE ON TABLE knowledge.passages TO cortex_owner;
GRANT SELECT,REFERENCES ON TABLE knowledge.passages TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.passages TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.passages TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.passages TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.passages TO ui_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.passages TO engine_mysql_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.passages TO engine_mysql_service;
RESET SESSION AUTHORIZATION;

RESET ROLE;
