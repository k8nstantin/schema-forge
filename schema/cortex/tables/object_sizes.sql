-- cortex.object_sizes: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE cortex_owner;

CREATE TABLE cortex.object_sizes (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    read uuid NOT NULL,
    object uuid NOT NULL,
    rows_estimate bigint,
    data_bytes bigint,
    index_bytes bigint,
    as_of timestamp with time zone,
    CONSTRAINT object_sizes_data_bytes_check CHECK ((data_bytes >= 0)),
    CONSTRAINT object_sizes_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT object_sizes_index_bytes_check CHECK ((index_bytes >= 0)),
    CONSTRAINT object_sizes_rows_estimate_check CHECK ((rows_estimate >= 0)),
    CONSTRAINT object_sizes_design_id_key UNIQUE (design, id),
    CONSTRAINT object_sizes_pkey PRIMARY KEY (id),
    CONSTRAINT object_sizes_read_object_key UNIQUE (read, object),
    CONSTRAINT object_sizes_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT object_sizes_design_object_fkey FOREIGN KEY (design, object) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT object_sizes_design_read_fkey FOREIGN KEY (design, read) REFERENCES cortex.source_reads(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED
);

COMMENT ON TABLE cortex.object_sizes IS 'an object''s size as the server estimated it at an extract (the size layer): rows and bytes, with the age of the estimate; never counted, never analysed';

COMMENT ON COLUMN cortex.object_sizes.id IS 'a UUIDv7 made with its row';

COMMENT ON COLUMN cortex.object_sizes.design IS 'the design';

COMMENT ON COLUMN cortex.object_sizes.read IS 'the extract that read it';

COMMENT ON COLUMN cortex.object_sizes.object IS 'the object (a table, a partitioned table)';

COMMENT ON COLUMN cortex.object_sizes.rows_estimate IS 'its rows as the server estimates them; NULL where the server gives none';

COMMENT ON COLUMN cortex.object_sizes.data_bytes IS 'its data''s bytes as the server gives them';

COMMENT ON COLUMN cortex.object_sizes.index_bytes IS 'its indexes'' bytes as the server gives them';

COMMENT ON COLUMN cortex.object_sizes.as_of IS 'when the server last updated the estimate; NULL where it does not say';

CREATE INDEX object_sizes_object ON cortex.object_sizes USING btree (design, object);

CREATE INDEX object_sizes_read ON cortex.object_sizes USING btree (design, read);

ALTER TABLE cortex.object_sizes ENABLE ROW LEVEL SECURITY;

CREATE POLICY everyone ON cortex.object_sizes TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

CREATE POLICY own_engine ON cortex.object_sizes USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

GRANT SELECT,INSERT ON TABLE cortex.object_sizes TO cortex_service;
GRANT SELECT ON TABLE cortex.object_sizes TO cortex_agent;
GRANT SELECT ON TABLE cortex.object_sizes TO cortex_reader;

RESET ROLE;
