-- sonar.object_sizes: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file).
-- Partitioned by capture: a statistics capture's own table is made by sonar.open_capture and dropped by sonar.drop_capture
SET ROLE sonar_owner;

CREATE TABLE sonar.object_sizes (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    capture uuid NOT NULL,
    object uuid NOT NULL,
    rows_estimate bigint,
    data_bytes bigint,
    index_bytes bigint,
    as_of timestamp with time zone,
    CONSTRAINT object_sizes_data_bytes_check CHECK ((data_bytes >= 0)),
    CONSTRAINT object_sizes_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT object_sizes_index_bytes_check CHECK ((index_bytes >= 0)),
    CONSTRAINT object_sizes_rows_estimate_check CHECK ((rows_estimate >= 0)),
    CONSTRAINT object_sizes_capture_object_key UNIQUE (capture, object),
    CONSTRAINT object_sizes_pkey PRIMARY KEY (capture, id),
    CONSTRAINT object_sizes_capture_fkey FOREIGN KEY (capture) REFERENCES sonar.captures(id) ON DELETE CASCADE,
    CONSTRAINT object_sizes_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT object_sizes_design_object_fkey FOREIGN KEY (design, object) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED
) PARTITION BY LIST (capture);

COMMENT ON TABLE sonar.object_sizes IS 'an object''s size as the server estimated it, read by a statistics capture (its table its own, compared over time): rows and bytes, with the age of the estimate; never counted, never analysed';

COMMENT ON COLUMN sonar.object_sizes.id IS 'a UUIDv7 made with its row';

COMMENT ON COLUMN sonar.object_sizes.design IS 'the design the object is of';

COMMENT ON COLUMN sonar.object_sizes.capture IS 'the statistics capture that read it: its partition';

COMMENT ON COLUMN sonar.object_sizes.object IS 'the object (a table, a partitioned table)';

COMMENT ON COLUMN sonar.object_sizes.rows_estimate IS 'its rows as the server estimates them; NULL where the server gives none';

COMMENT ON COLUMN sonar.object_sizes.data_bytes IS 'its data''s bytes as the server gives them';

COMMENT ON COLUMN sonar.object_sizes.index_bytes IS 'its indexes'' bytes as the server gives them';

COMMENT ON COLUMN sonar.object_sizes.as_of IS 'when the server last updated the estimate; NULL where it does not say';

CREATE INDEX object_sizes_object ON sonar.object_sizes USING btree (design, object);

ALTER TABLE sonar.object_sizes ENABLE ROW LEVEL SECURITY;

CREATE POLICY everyone ON sonar.object_sizes TO cortex_owner, cortex_service, cortex_agent, cortex_reader, sonar_service USING (true) WITH CHECK (true);

CREATE POLICY own_engine ON sonar.object_sizes USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

GRANT SELECT,INSERT ON TABLE sonar.object_sizes TO sonar_service;
GRANT SELECT ON TABLE sonar.object_sizes TO cortex_service;
GRANT SELECT ON TABLE sonar.object_sizes TO cortex_agent;
GRANT SELECT ON TABLE sonar.object_sizes TO cortex_reader;

RESET ROLE;
