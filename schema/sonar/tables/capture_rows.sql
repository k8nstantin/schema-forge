-- sonar.capture_rows: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file).
-- Partitioned by capture: a capture's own table is made by sonar.open_capture and dropped by sonar.drop_capture
SET ROLE sonar_owner;

CREATE TABLE sonar.capture_rows (
    id uuid DEFAULT uuidv7() NOT NULL,
    capture uuid NOT NULL,
    item uuid NOT NULL,
    "position" integer NOT NULL,
    namespace text,
    object_name text,
    part text,
    "row" jsonb NOT NULL,
    CONSTRAINT capture_rows_check CHECK (((part IS NULL) OR (object_name IS NOT NULL))),
    CONSTRAINT capture_rows_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT capture_rows_namespace_check CHECK ((length(namespace) >= 1)),
    CONSTRAINT capture_rows_object_name_check CHECK ((length(object_name) >= 1)),
    CONSTRAINT capture_rows_part_check CHECK ((length(part) >= 1)),
    CONSTRAINT capture_rows_position_check CHECK (("position" >= 1)),
    CONSTRAINT capture_rows_row_check CHECK ((jsonb_typeof("row") = 'object'::text)),
    CONSTRAINT capture_rows_capture_item_position_key UNIQUE (capture, item, "position"),
    CONSTRAINT capture_rows_pkey PRIMARY KEY (capture, id),
    CONSTRAINT capture_rows_capture_item_fkey FOREIGN KEY (capture, item) REFERENCES sonar.capture_items(capture, id) ON DELETE CASCADE
) PARTITION BY LIST (capture);

COMMENT ON TABLE sonar.capture_rows IS 'what the source answered, a row of its answer a row here: the server''s row exactly as it came (jsonb: its columns differ between versions and engines), with what it is of, typed, to find it; the evidence a schema is populated from, never the model the app reads. Partitioned by capture: each capture''s rows are a table of their own, this table the one over them all; its keys hold the capture, as a partitioned table''s must (docs/reading_a_source.xml)';

COMMENT ON COLUMN sonar.capture_rows.id IS 'a UUIDv7 made with its row';

COMMENT ON COLUMN sonar.capture_rows.capture IS 'the capture: its partition';

COMMENT ON COLUMN sonar.capture_rows.item IS 'the item whose answer it is';

COMMENT ON COLUMN sonar.capture_rows."position" IS 'its place in the item''s answer: 1 first';

COMMENT ON COLUMN sonar.capture_rows.namespace IS 'the database it is of, as the source names it; NULL for the server''s own';

COMMENT ON COLUMN sonar.capture_rows.object_name IS 'the object it is of (a table, a view, a routine), by its name as the source gives it; NULL for a database''s own row';

COMMENT ON COLUMN sonar.capture_rows.part IS 'the part of the object it is of (a column, an index, a key, a partition); NULL for the object''s own row';

COMMENT ON COLUMN sonar.capture_rows."row" IS 'the row, exactly as the source returned it: each column by the name the source gave it, its value as the source wrote it (text, number or null)';

CREATE INDEX capture_rows_object ON sonar.capture_rows USING btree (capture, namespace, object_name, part);

ALTER TABLE sonar.capture_rows ENABLE ROW LEVEL SECURITY;

CREATE POLICY everyone ON sonar.capture_rows TO cortex_owner, cortex_service, cortex_agent, cortex_reader, sonar_service USING (true) WITH CHECK (true);

CREATE POLICY own_engine ON sonar.capture_rows USING ((capture IN ( SELECT c.id FROM sonar.captures c WHERE (c.engine IN ( SELECT cortex.engines_of(CURRENT_USER) AS engines_of))))) WITH CHECK ((capture IN ( SELECT c.id FROM sonar.captures c WHERE (c.engine IN ( SELECT cortex.engines_of(CURRENT_USER) AS engines_of)))));

GRANT SELECT,INSERT ON TABLE sonar.capture_rows TO sonar_service;
GRANT SELECT ON TABLE sonar.capture_rows TO cortex_service;
GRANT SELECT ON TABLE sonar.capture_rows TO cortex_agent;
GRANT SELECT ON TABLE sonar.capture_rows TO cortex_reader;
GRANT SELECT ON TABLE sonar.capture_rows TO engine_mysql_owner;
GRANT SELECT ON TABLE sonar.capture_rows TO engine_mysql_service;

RESET ROLE;
