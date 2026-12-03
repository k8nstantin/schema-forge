-- cortex.object_activity: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE cortex_owner;

CREATE TABLE cortex.object_activity (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    read uuid NOT NULL,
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
    CONSTRAINT object_activity_design_id_key UNIQUE (design, id),
    CONSTRAINT object_activity_pkey PRIMARY KEY (id),
    CONSTRAINT object_activity_read_object_key UNIQUE (read, object),
    CONSTRAINT object_activity_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT object_activity_design_object_fkey FOREIGN KEY (design, object) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT object_activity_design_read_fkey FOREIGN KEY (design, read) REFERENCES cortex.source_reads(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED
);

COMMENT ON TABLE cortex.object_activity IS 'what an object did since the server''s counters started, read at an extract (the activity layer): a table''s reads and writes, a routine''s executions';

COMMENT ON COLUMN cortex.object_activity.id IS 'a UUIDv7 made with its row';

COMMENT ON COLUMN cortex.object_activity.design IS 'the design';

COMMENT ON COLUMN cortex.object_activity.read IS 'the extract that read it';

COMMENT ON COLUMN cortex.object_activity.object IS 'the object';

COMMENT ON COLUMN cortex.object_activity.reads IS 'rows or reads, as the server counts them, for a table; NULL otherwise';

COMMENT ON COLUMN cortex.object_activity.inserts IS 'rows inserted, for a table';

COMMENT ON COLUMN cortex.object_activity.updates IS 'rows updated, for a table';

COMMENT ON COLUMN cortex.object_activity.deletes IS 'rows deleted, for a table';

COMMENT ON COLUMN cortex.object_activity.executions IS 'times run, for a routine, a trigger or an event';

COMMENT ON COLUMN cortex.object_activity.since IS 'since when the server counted: its start, or its last reset';

CREATE INDEX object_activity_object ON cortex.object_activity USING btree (design, object);

CREATE INDEX object_activity_read ON cortex.object_activity USING btree (design, read);

ALTER TABLE cortex.object_activity ENABLE ROW LEVEL SECURITY;

CREATE POLICY everyone ON cortex.object_activity TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

CREATE POLICY own_engine ON cortex.object_activity USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

GRANT SELECT,INSERT ON TABLE cortex.object_activity TO cortex_service;
GRANT SELECT ON TABLE cortex.object_activity TO cortex_agent;
GRANT SELECT ON TABLE cortex.object_activity TO cortex_reader;

RESET ROLE;
