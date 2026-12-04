-- sonar.population_checks: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file).
-- Partitioned by capture: a capture's own table is made by sonar.open_capture and dropped by sonar.drop_capture
SET ROLE sonar_owner;

CREATE TABLE sonar.population_checks (
    id uuid DEFAULT uuidv7() NOT NULL,
    capture uuid NOT NULL,
    population uuid NOT NULL,
    "position" integer NOT NULL,
    namespace text,
    kind text NOT NULL,
    object_name text NOT NULL,
    statement text,
    source jsonb,
    store jsonb,
    result text,
    difference jsonb,
    checked_at timestamp with time zone,
    CONSTRAINT population_checks_check CHECK (((result IS NULL) = (checked_at IS NULL))),
    CONSTRAINT population_checks_check1 CHECK (((result <> 'match'::text) OR ((source IS NOT NULL) AND (store IS NOT NULL) AND (source = store) AND (difference IS NULL)))),
    CONSTRAINT population_checks_check2 CHECK (((result <> 'missing'::text) OR ((source IS NOT NULL) AND (store IS NULL)))),
    CONSTRAINT population_checks_check3 CHECK (((result <> 'extra'::text) OR ((source IS NULL) AND (store IS NOT NULL)))),
    CONSTRAINT population_checks_check4 CHECK (((result <> 'differs'::text) OR ((source IS NOT NULL) AND (store IS NOT NULL) AND (difference IS NOT NULL)))),
    CONSTRAINT population_checks_difference_check CHECK ((jsonb_typeof(difference) = 'object'::text)),
    CONSTRAINT population_checks_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT population_checks_kind_check CHECK ((kind ~ '^[a-z][a-z0-9_]*$'::text)),
    CONSTRAINT population_checks_namespace_check CHECK ((length(namespace) >= 1)),
    CONSTRAINT population_checks_object_name_check CHECK ((length(object_name) >= 1)),
    CONSTRAINT population_checks_position_check CHECK (("position" >= 1)),
    CONSTRAINT population_checks_result_check CHECK ((result = ANY (ARRAY['match'::text, 'missing'::text, 'extra'::text, 'differs'::text]))),
    CONSTRAINT population_checks_source_check CHECK ((jsonb_typeof(source) = 'object'::text)),
    CONSTRAINT population_checks_statement_check CHECK ((length(statement) >= 1)),
    CONSTRAINT population_checks_store_check CHECK ((jsonb_typeof(store) = 'object'::text)),
    CONSTRAINT population_checks_capture_population_position_key UNIQUE (capture, population, "position"),
    CONSTRAINT population_checks_pkey PRIMARY KEY (capture, id),
    CONSTRAINT population_checks_capture_population_fkey FOREIGN KEY (capture, population) REFERENCES sonar.populations(capture, id) ON DELETE CASCADE
) PARTITION BY LIST (capture);

COMMENT ON TABLE sonar.population_checks IS 'the check after a populate: the original source asked again, object by object, and each object of the source and of the schema checked against the other, a row each, in the order checked; what the terminal types for the last stage. Partitioned by capture, as the capture''s rows are (docs/reading_a_source.xml)';

COMMENT ON COLUMN sonar.population_checks.id IS 'a UUIDv7 made with its row';

COMMENT ON COLUMN sonar.population_checks.capture IS 'the capture the populate came from: its partition';

COMMENT ON COLUMN sonar.population_checks.population IS 'the populate it checks';

COMMENT ON COLUMN sonar.population_checks."position" IS 'its place in the check: 1 first';

COMMENT ON COLUMN sonar.population_checks.namespace IS 'the database of the object';

COMMENT ON COLUMN sonar.population_checks.kind IS 'the object''s kind, as its engine names it (table, view, procedure)';

COMMENT ON COLUMN sonar.population_checks.object_name IS 'the object, by its name as the source gives it';

COMMENT ON COLUMN sonar.population_checks.statement IS 'the statement sent to the source to check it, exactly as sent; NULL for an object only the store has';

COMMENT ON COLUMN sonar.population_checks.source IS 'what the source has of it now, counted ({"columns": 12, "keys": 3}); NULL when the source has it not';

COMMENT ON COLUMN sonar.population_checks.store IS 'what the store holds of it, counted the same way; NULL when the store has it not';

COMMENT ON COLUMN sonar.population_checks.result IS 'match; missing (in the source, not the store); extra (in the store, not the source); differs (both, their counts not the same); NULL until checked';

COMMENT ON COLUMN sonar.population_checks.difference IS 'what differs, by what is counted; a differs''s alone';

COMMENT ON COLUMN sonar.population_checks.checked_at IS 'when it was checked: the moment the source was asked';

CREATE INDEX population_checks_population ON sonar.population_checks USING btree (population);

CREATE INDEX population_checks_result ON sonar.population_checks USING btree (capture, population, result);

ALTER TABLE sonar.population_checks ENABLE ROW LEVEL SECURITY;

CREATE POLICY everyone ON sonar.population_checks TO cortex_owner, cortex_service, cortex_agent, cortex_reader, sonar_service USING (true) WITH CHECK (true);

GRANT SELECT,INSERT ON TABLE sonar.population_checks TO sonar_service;
GRANT SELECT ON TABLE sonar.population_checks TO cortex_service;
GRANT SELECT ON TABLE sonar.population_checks TO cortex_agent;
GRANT SELECT ON TABLE sonar.population_checks TO cortex_reader;
GRANT SELECT ON TABLE sonar.population_checks TO engine_mysql_owner;

GRANT UPDATE(statement) ON TABLE sonar.population_checks TO sonar_service;

GRANT UPDATE(source) ON TABLE sonar.population_checks TO sonar_service;

GRANT UPDATE(store) ON TABLE sonar.population_checks TO sonar_service;

GRANT UPDATE(result) ON TABLE sonar.population_checks TO sonar_service;

GRANT UPDATE(difference) ON TABLE sonar.population_checks TO sonar_service;

GRANT UPDATE(checked_at) ON TABLE sonar.population_checks TO sonar_service;

RESET ROLE;
