-- sonar.index_activity: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file).
-- Partitioned by capture: a statistics capture's own table is made by sonar.open_capture and dropped by sonar.drop_capture
SET ROLE sonar_owner;

CREATE TABLE sonar.index_activity (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    capture uuid NOT NULL,
    index uuid NOT NULL,
    reads bigint NOT NULL,
    since timestamp with time zone,
    CONSTRAINT index_activity_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT index_activity_reads_check CHECK ((reads >= 0)),
    CONSTRAINT index_activity_capture_index_key UNIQUE (capture, index),
    CONSTRAINT index_activity_pkey PRIMARY KEY (capture, id),
    CONSTRAINT index_activity_capture_fkey FOREIGN KEY (capture) REFERENCES sonar.captures(id) ON DELETE CASCADE,
    CONSTRAINT index_activity_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT index_activity_design_index_fkey FOREIGN KEY (design, index) REFERENCES cortex.indexes(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED
) PARTITION BY LIST (capture);

COMMENT ON TABLE sonar.index_activity IS 'how often an index was read since the server''s counters started, read by a statistics capture (its table its own, compared over time): an index not read is a candidate to look at, never to drop on that alone';

COMMENT ON COLUMN sonar.index_activity.id IS 'a UUIDv7 made with its row';

COMMENT ON COLUMN sonar.index_activity.design IS 'the design the index is of';

COMMENT ON COLUMN sonar.index_activity.capture IS 'the statistics capture that read it: its partition';

COMMENT ON COLUMN sonar.index_activity.index IS 'the index';

COMMENT ON COLUMN sonar.index_activity.reads IS 'how many times it was read';

COMMENT ON COLUMN sonar.index_activity.since IS 'since when the server counted';

CREATE INDEX index_activity_index ON sonar.index_activity USING btree (design, index);

ALTER TABLE sonar.index_activity ENABLE ROW LEVEL SECURITY;

CREATE POLICY everyone ON sonar.index_activity TO cortex_owner, cortex_service, cortex_agent, cortex_reader, sonar_service USING (true) WITH CHECK (true);

CREATE POLICY own_engine ON sonar.index_activity USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

GRANT SELECT,INSERT ON TABLE sonar.index_activity TO sonar_service;
GRANT SELECT ON TABLE sonar.index_activity TO cortex_service;
GRANT SELECT ON TABLE sonar.index_activity TO cortex_agent;
GRANT SELECT ON TABLE sonar.index_activity TO cortex_reader;

RESET ROLE;
