-- sonar.population_items: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file).
-- Partitioned by capture: a capture's own table is made by sonar.open_capture and dropped by sonar.drop_capture
SET ROLE sonar_owner;

CREATE TABLE sonar.population_items (
    id uuid DEFAULT uuidv7() NOT NULL,
    capture uuid NOT NULL,
    population uuid NOT NULL,
    "position" integer NOT NULL,
    step text NOT NULL,
    namespace text,
    object_name text,
    statement text NOT NULL,
    expected jsonb NOT NULL,
    written jsonb,
    difference jsonb,
    state text DEFAULT 'planned'::text NOT NULL,
    tries integer DEFAULT 0 NOT NULL,
    error text,
    done_at timestamp with time zone,
    CONSTRAINT population_items_check CHECK (((state = 'done'::text) = ((written IS NOT NULL) AND (difference IS NULL) AND (written = expected)))),
    CONSTRAINT population_items_check1 CHECK (((state = 'failed'::text) = ((difference IS NOT NULL) OR (error IS NOT NULL)))),
    CONSTRAINT population_items_check2 CHECK (((state = ANY (ARRAY['planned'::text, 'skipped'::text])) = (done_at IS NULL))),
    CONSTRAINT population_items_difference_check CHECK ((jsonb_typeof(difference) = 'object'::text)),
    CONSTRAINT population_items_error_check CHECK ((length(error) >= 1)),
    CONSTRAINT population_items_expected_check CHECK ((jsonb_typeof(expected) = 'object'::text)),
    CONSTRAINT population_items_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT population_items_namespace_check CHECK ((length(namespace) >= 1)),
    CONSTRAINT population_items_object_name_check CHECK ((length(object_name) >= 1)),
    CONSTRAINT population_items_position_check CHECK (("position" >= 1)),
    CONSTRAINT population_items_state_check CHECK ((state = ANY (ARRAY['planned'::text, 'done'::text, 'failed'::text, 'skipped'::text]))),
    CONSTRAINT population_items_statement_check CHECK ((length(statement) >= 1)),
    CONSTRAINT population_items_step_check CHECK ((step ~ '^[a-z][a-z0-9_]*$'::text)),
    CONSTRAINT population_items_tries_check CHECK ((tries >= 0)),
    CONSTRAINT population_items_written_check CHECK ((jsonb_typeof(written) = 'object'::text)),
    CONSTRAINT population_items_capture_population_position_key UNIQUE (capture, population, "position"),
    CONSTRAINT population_items_pkey PRIMARY KEY (capture, id),
    CONSTRAINT population_items_capture_population_fkey FOREIGN KEY (capture, population) REFERENCES sonar.populations(capture, id) ON DELETE CASCADE
) PARTITION BY LIST (capture);

COMMENT ON TABLE sonar.population_items IS 'the list of a populate, an item a row: one object (or one step''s rows), the statement that writes it, the counts it is to have and what was written, verified, done only when they are the same; what the terminal types and the gears turn by. Partitioned by capture, as the capture''s rows are (docs/reading_a_source.xml)';

COMMENT ON COLUMN sonar.population_items.id IS 'a UUIDv7 made with its row';

COMMENT ON COLUMN sonar.population_items.capture IS 'the capture it populates from: its partition';

COMMENT ON COLUMN sonar.population_items.population IS 'the populate';

COMMENT ON COLUMN sonar.population_items."position" IS 'its place in the list: 1 first';

COMMENT ON COLUMN sonar.population_items.step IS 'the step it belongs to, as its engine declares it in sonar.steps (a gear)';

COMMENT ON COLUMN sonar.population_items.namespace IS 'the database of the object it writes';

COMMENT ON COLUMN sonar.population_items.object_name IS 'the object it writes, by its name as the source gives it; NULL for a step''s rows not of one object';

COMMENT ON COLUMN sonar.population_items.statement IS 'the statement that writes it, exactly as run in the store: what the terminal types';

COMMENT ON COLUMN sonar.population_items.expected IS 'the counts it is to write ({"columns": 12, "keys": 3, "indexes": 4}), read from the capture when the list was made';

COMMENT ON COLUMN sonar.population_items.written IS 'the counts written, counted in the store after it was written';

COMMENT ON COLUMN sonar.population_items.difference IS 'what differs between expected and written, by what is counted; NULL when they are equal';

COMMENT ON COLUMN sonar.population_items.state IS 'planned; done (written and verified the same as expected); failed (a difference, or an error); skipped';

COMMENT ON COLUMN sonar.population_items.tries IS 'how many times it was run';

COMMENT ON COLUMN sonar.population_items.error IS 'the store''s error when it failed to write, in its words';

COMMENT ON COLUMN sonar.population_items.done_at IS 'when it ended';

CREATE INDEX population_items_population ON sonar.population_items USING btree (population);

CREATE INDEX population_items_state ON sonar.population_items USING btree (capture, population, state);

ALTER TABLE sonar.population_items ENABLE ROW LEVEL SECURITY;

CREATE POLICY everyone ON sonar.population_items TO cortex_owner, cortex_service, cortex_agent, cortex_reader, sonar_service USING (true) WITH CHECK (true);

GRANT SELECT,INSERT ON TABLE sonar.population_items TO sonar_service;
GRANT SELECT ON TABLE sonar.population_items TO cortex_service;
GRANT SELECT ON TABLE sonar.population_items TO cortex_agent;
GRANT SELECT ON TABLE sonar.population_items TO cortex_reader;
GRANT SELECT ON TABLE sonar.population_items TO engine_mysql_owner;

GRANT UPDATE(written) ON TABLE sonar.population_items TO sonar_service;

GRANT UPDATE(difference) ON TABLE sonar.population_items TO sonar_service;

GRANT UPDATE(state) ON TABLE sonar.population_items TO sonar_service;

GRANT UPDATE(tries) ON TABLE sonar.population_items TO sonar_service;

GRANT UPDATE(error) ON TABLE sonar.population_items TO sonar_service;

GRANT UPDATE(done_at) ON TABLE sonar.population_items TO sonar_service;

RESET ROLE;
