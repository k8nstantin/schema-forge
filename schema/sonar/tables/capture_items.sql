-- sonar.capture_items: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE sonar_owner;

CREATE TABLE sonar.capture_items (
    id uuid DEFAULT uuidv7() NOT NULL,
    capture uuid NOT NULL,
    "position" integer NOT NULL,
    step text NOT NULL,
    source text NOT NULL,
    statement text NOT NULL,
    namespace text,
    object_name text,
    state text DEFAULT 'planned'::text NOT NULL,
    tries integer DEFAULT 0 NOT NULL,
    rows_returned bigint,
    errno integer,
    sqlstate text,
    message text,
    read_at timestamp with time zone,
    CONSTRAINT capture_items_check CHECK (((state = 'done'::text) = (rows_returned IS NOT NULL))),
    CONSTRAINT capture_items_check1 CHECK (((state = 'refused'::text) = ((errno IS NOT NULL) AND (message IS NOT NULL)))),
    CONSTRAINT capture_items_check2 CHECK (((state = ANY (ARRAY['planned'::text, 'skipped'::text])) = (read_at IS NULL))),
    CONSTRAINT capture_items_check3 CHECK (((errno IS NULL) = (sqlstate IS NULL))),
    CONSTRAINT capture_items_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT capture_items_message_check CHECK ((length(message) >= 1)),
    CONSTRAINT capture_items_namespace_check CHECK ((length(namespace) >= 1)),
    CONSTRAINT capture_items_object_name_check CHECK ((length(object_name) >= 1)),
    CONSTRAINT capture_items_position_check CHECK (("position" >= 1)),
    CONSTRAINT capture_items_rows_returned_check CHECK ((rows_returned >= 0)),
    CONSTRAINT capture_items_source_check CHECK ((length(source) >= 1)),
    CONSTRAINT capture_items_sqlstate_check CHECK ((sqlstate ~ '^[0-9A-Z]{5}$'::text)),
    CONSTRAINT capture_items_state_check CHECK ((state = ANY (ARRAY['planned'::text, 'done'::text, 'gone'::text, 'refused'::text, 'skipped'::text]))),
    CONSTRAINT capture_items_statement_check CHECK ((length(statement) >= 1)),
    CONSTRAINT capture_items_step_check CHECK ((step ~ '^[a-z][a-z0-9_]*$'::text)),
    CONSTRAINT capture_items_tries_check CHECK ((tries >= 0)),
    CONSTRAINT capture_items_capture_id_key UNIQUE (capture, id),
    CONSTRAINT capture_items_capture_position_key UNIQUE (capture, "position"),
    CONSTRAINT capture_items_pkey PRIMARY KEY (id),
    CONSTRAINT capture_items_capture_fkey FOREIGN KEY (capture) REFERENCES sonar.captures(id) ON DELETE CASCADE
);

COMMENT ON TABLE sonar.capture_items IS 'the plan of a capture, an item a row: a catalog batch or one SHOW CREATE, in the order it is read, and how it ended; an item done is not read again when a stopped capture goes on (docs/reading_a_source.xml)';

COMMENT ON COLUMN sonar.capture_items.id IS 'a UUIDv7 made with its row';

COMMENT ON COLUMN sonar.capture_items.capture IS 'the capture';

COMMENT ON COLUMN sonar.capture_items."position" IS 'its place in the plan: 1 first';

COMMENT ON COLUMN sonar.capture_items.step IS 'the step it belongs to, as its engine declares it in sonar.steps (tables, views_routines)';

COMMENT ON COLUMN sonar.capture_items.source IS 'what it asks, in the engine''s names (information_schema.COLUMNS, SHOW CREATE VIEW)';

COMMENT ON COLUMN sonar.capture_items.statement IS 'the statement, exactly as it is sent';

COMMENT ON COLUMN sonar.capture_items.namespace IS 'the database it reads, as the source names it; NULL for the server''s own';

COMMENT ON COLUMN sonar.capture_items.object_name IS 'the one object it reads, by its name as the source gives it (a SHOW CREATE''s); NULL for a batch';

COMMENT ON COLUMN sonar.capture_items.state IS 'planned; done; gone (its object was dropped before it was read); refused (the source''s error below); skipped (left out by the person, or after the capture stopped)';

COMMENT ON COLUMN sonar.capture_items.tries IS 'how many times it was sent';

COMMENT ON COLUMN sonar.capture_items.rows_returned IS 'how many rows it returned, when done';

COMMENT ON COLUMN sonar.capture_items.errno IS 'the source''s error number, when refused';

COMMENT ON COLUMN sonar.capture_items.sqlstate IS 'its SQLSTATE';

COMMENT ON COLUMN sonar.capture_items.message IS 'the source''s message, exactly as it gave it';

COMMENT ON COLUMN sonar.capture_items.read_at IS 'when its answer came: the moment this part of the source was read';

CREATE INDEX capture_items_state ON sonar.capture_items USING btree (capture, state);

ALTER TABLE sonar.capture_items ENABLE ROW LEVEL SECURITY;

CREATE POLICY everyone ON sonar.capture_items TO cortex_owner, cortex_service, cortex_agent, cortex_reader, sonar_service USING (true) WITH CHECK (true);

CREATE POLICY own_engine ON sonar.capture_items USING ((capture IN ( SELECT c.id FROM sonar.captures c WHERE (c.engine IN ( SELECT cortex.engines_of(CURRENT_USER) AS engines_of))))) WITH CHECK ((capture IN ( SELECT c.id FROM sonar.captures c WHERE (c.engine IN ( SELECT cortex.engines_of(CURRENT_USER) AS engines_of)))));

GRANT SELECT,INSERT ON TABLE sonar.capture_items TO sonar_service;
GRANT SELECT ON TABLE sonar.capture_items TO cortex_service;
GRANT SELECT ON TABLE sonar.capture_items TO cortex_agent;
GRANT SELECT ON TABLE sonar.capture_items TO cortex_reader;
GRANT SELECT ON TABLE sonar.capture_items TO engine_mysql_owner;
GRANT SELECT ON TABLE sonar.capture_items TO engine_mysql_service;

GRANT UPDATE(state) ON TABLE sonar.capture_items TO sonar_service;

GRANT UPDATE(tries) ON TABLE sonar.capture_items TO sonar_service;

GRANT UPDATE(rows_returned) ON TABLE sonar.capture_items TO sonar_service;

GRANT UPDATE(errno) ON TABLE sonar.capture_items TO sonar_service;

GRANT UPDATE(sqlstate) ON TABLE sonar.capture_items TO sonar_service;

GRANT UPDATE(message) ON TABLE sonar.capture_items TO sonar_service;

GRANT UPDATE(read_at) ON TABLE sonar.capture_items TO sonar_service;

RESET ROLE;
