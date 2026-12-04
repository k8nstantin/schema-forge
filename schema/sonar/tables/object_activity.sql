-- sonar.object_activity: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file).
-- Partitioned by capture: a statistics capture's own table is made by sonar.open_capture and dropped by sonar.drop_capture
SET ROLE sonar_owner;

CREATE TABLE sonar.object_activity (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    capture uuid NOT NULL,
    object uuid NOT NULL,
    reads bigint,
    inserts bigint,
    updates bigint,
    deletes bigint,
    executions bigint,
    since timestamp with time zone,
    CONSTRAINT object_activity_deletes_check CHECK ((deletes >= 0)),
    CONSTRAINT object_activity_executions_check CHECK ((executions >= 0)),
    CONSTRAINT object_activity_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT object_activity_inserts_check CHECK ((inserts >= 0)),
    CONSTRAINT object_activity_reads_check CHECK ((reads >= 0)),
    CONSTRAINT object_activity_updates_check CHECK ((updates >= 0)),
    CONSTRAINT object_activity_capture_object_key UNIQUE (capture, object),
    CONSTRAINT object_activity_pkey PRIMARY KEY (capture, id),
    CONSTRAINT object_activity_capture_fkey FOREIGN KEY (capture) REFERENCES sonar.captures(id) ON DELETE CASCADE,
    CONSTRAINT object_activity_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT object_activity_design_object_fkey FOREIGN KEY (design, object) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED
) PARTITION BY LIST (capture);

COMMENT ON TABLE sonar.object_activity IS 'what an object did since the server''s counters started, read by a statistics capture (its table its own, compared over time): a table''s reads and writes, a routine''s executions';

COMMENT ON COLUMN sonar.object_activity.id IS 'a UUIDv7 made with its row';

COMMENT ON COLUMN sonar.object_activity.design IS 'the design the object is of';

COMMENT ON COLUMN sonar.object_activity.capture IS 'the statistics capture that read it: its partition';

COMMENT ON COLUMN sonar.object_activity.object IS 'the object';

COMMENT ON COLUMN sonar.object_activity.reads IS 'rows or reads, as the server counts them, for a table; NULL otherwise';

COMMENT ON COLUMN sonar.object_activity.inserts IS 'rows inserted, for a table';

COMMENT ON COLUMN sonar.object_activity.updates IS 'rows updated, for a table';

COMMENT ON COLUMN sonar.object_activity.deletes IS 'rows deleted, for a table';

COMMENT ON COLUMN sonar.object_activity.executions IS 'times run, for a routine, a trigger or an event';

COMMENT ON COLUMN sonar.object_activity.since IS 'since when the server counted: its start, or its last reset';

CREATE INDEX object_activity_object ON sonar.object_activity USING btree (design, object);

ALTER TABLE sonar.object_activity ENABLE ROW LEVEL SECURITY;

CREATE POLICY everyone ON sonar.object_activity TO cortex_owner, cortex_service, cortex_agent, cortex_reader, sonar_service USING (true) WITH CHECK (true);

CREATE POLICY own_engine ON sonar.object_activity USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

GRANT SELECT,INSERT ON TABLE sonar.object_activity TO sonar_service;
GRANT SELECT ON TABLE sonar.object_activity TO cortex_service;
GRANT SELECT ON TABLE sonar.object_activity TO cortex_agent;
GRANT SELECT ON TABLE sonar.object_activity TO cortex_reader;

RESET ROLE;
