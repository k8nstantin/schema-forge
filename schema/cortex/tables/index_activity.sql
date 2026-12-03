-- cortex.index_activity: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE cortex_owner;

CREATE TABLE cortex.index_activity (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    read uuid NOT NULL,
    index uuid NOT NULL,
    reads bigint NOT NULL,
    since timestamp with time zone,
    CONSTRAINT index_activity_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT index_activity_reads_check CHECK ((reads >= 0)),
    CONSTRAINT index_activity_design_id_key UNIQUE (design, id),
    CONSTRAINT index_activity_pkey PRIMARY KEY (id),
    CONSTRAINT index_activity_read_index_key UNIQUE (read, index),
    CONSTRAINT index_activity_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT index_activity_design_index_fkey FOREIGN KEY (design, index) REFERENCES cortex.indexes(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT index_activity_design_read_fkey FOREIGN KEY (design, read) REFERENCES cortex.source_reads(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED
);

COMMENT ON TABLE cortex.index_activity IS 'how often an index was read since the server''s counters started, read at an extract (the activity layer): an index not read is a candidate to look at, never to drop on that alone';

COMMENT ON COLUMN cortex.index_activity.id IS 'a UUIDv7 made with its row';

COMMENT ON COLUMN cortex.index_activity.design IS 'the design';

COMMENT ON COLUMN cortex.index_activity.read IS 'the extract that read it';

COMMENT ON COLUMN cortex.index_activity.index IS 'the index';

COMMENT ON COLUMN cortex.index_activity.reads IS 'how many times it was read';

COMMENT ON COLUMN cortex.index_activity.since IS 'since when the server counted';

CREATE INDEX index_activity_index ON cortex.index_activity USING btree (design, index);

CREATE INDEX index_activity_read ON cortex.index_activity USING btree (design, read);

ALTER TABLE cortex.index_activity ENABLE ROW LEVEL SECURITY;

CREATE POLICY everyone ON cortex.index_activity TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

CREATE POLICY own_engine ON cortex.index_activity USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

GRANT SELECT,INSERT ON TABLE cortex.index_activity TO cortex_service;
GRANT SELECT ON TABLE cortex.index_activity TO cortex_agent;
GRANT SELECT ON TABLE cortex.index_activity TO cortex_reader;

RESET ROLE;
