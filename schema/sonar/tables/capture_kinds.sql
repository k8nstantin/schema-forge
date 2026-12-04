-- sonar.capture_kinds: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE sonar_owner;

CREATE TABLE sonar.capture_kinds (
    id text NOT NULL,
    name text NOT NULL,
    meaning text NOT NULL,
    "position" numeric NOT NULL,
    CONSTRAINT capture_kinds_id_check CHECK ((id ~ '^[a-z][a-z0-9_]*$'::text)),
    CONSTRAINT capture_kinds_meaning_check CHECK ((length(meaning) >= 1)),
    CONSTRAINT capture_kinds_name_check CHECK ((length(name) >= 1)),
    CONSTRAINT capture_kinds_position_check CHECK (("position" > (0)::numeric)),
    CONSTRAINT capture_kinds_pkey PRIMARY KEY (id),
    CONSTRAINT capture_kinds_position_key UNIQUE ("position")
);

COMMENT ON TABLE sonar.capture_kinds IS 'the kinds of capture Sonar makes, each a read of its own; a new kind is a row (docs/reading_a_source.xml)';

COMMENT ON COLUMN sonar.capture_kinds.id IS 'its id (schema, statistics)';

COMMENT ON COLUMN sonar.capture_kinds.name IS 'as people say it';

COMMENT ON COLUMN sonar.capture_kinds.meaning IS 'what it reads, in words';

COMMENT ON COLUMN sonar.capture_kinds."position" IS 'its place in the list: lowest first';

ALTER TABLE sonar.capture_kinds ENABLE ROW LEVEL SECURITY;

CREATE POLICY everyone ON sonar.capture_kinds TO cortex_owner, cortex_service, cortex_agent, cortex_reader, sonar_service USING (true) WITH CHECK (true);

GRANT SELECT ON TABLE sonar.capture_kinds TO cortex_service;
GRANT SELECT ON TABLE sonar.capture_kinds TO sonar_service;
GRANT SELECT ON TABLE sonar.capture_kinds TO cortex_agent;
GRANT SELECT ON TABLE sonar.capture_kinds TO cortex_reader;

COPY sonar.capture_kinds (id, name, meaning, "position") FROM stdin;
schema	Schema	the definitions: every object, its columns, keys, indexes and what only its engine keeps; no data and no statistics	1
statistics	Statistics	what the server measures of each object: rows, sizes, index use; read on its own, never with a schema	2
\.

RESET ROLE;
