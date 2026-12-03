-- engine_mysql.tablespaces: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE engine_mysql_owner;

CREATE TABLE engine_mysql.tablespaces (
    id uuid NOT NULL,
    design uuid NOT NULL,
    engine text DEFAULT 'InnoDB'::text NOT NULL,
    file_name text NOT NULL,
    file_block_size integer,
    encryption boolean,
    autoextend_size text,
    engine_attribute text,
    CONSTRAINT tablespaces_file_block_size_check CHECK ((file_block_size > 0)),
    CONSTRAINT tablespaces_file_name_check CHECK ((length(file_name) >= 1)),
    CONSTRAINT tablespaces_design_id_key UNIQUE (design, id),
    CONSTRAINT tablespaces_pkey PRIMARY KEY (id),
    CONSTRAINT tablespaces_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT tablespaces_design_id_fkey FOREIGN KEY (design, id) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED
);

COMMENT ON TABLE engine_mysql.tablespaces IS 'a general tablespace of the server (CREATE TABLESPACE): its engine, file and options; the tables in it name it.';

COMMENT ON COLUMN engine_mysql.tablespaces.id IS 'its cortex object';

COMMENT ON COLUMN engine_mysql.tablespaces.design IS 'the design';

COMMENT ON COLUMN engine_mysql.tablespaces.engine IS 'its storage engine';

COMMENT ON COLUMN engine_mysql.tablespaces.file_name IS 'ADD DATAFILE, as written (ts1.ibd)';

COMMENT ON COLUMN engine_mysql.tablespaces.file_block_size IS 'FILE_BLOCK_SIZE, where written';

COMMENT ON COLUMN engine_mysql.tablespaces.encryption IS 'ENCRYPTION, where written';

COMMENT ON COLUMN engine_mysql.tablespaces.autoextend_size IS 'AUTOEXTEND_SIZE, where written (8.0.23 and later)';

COMMENT ON COLUMN engine_mysql.tablespaces.engine_attribute IS 'ENGINE_ATTRIBUTE, where written';

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON engine_mysql.tablespaces FOR EACH ROW EXECUTE FUNCTION cortex.log_row();

ALTER TABLE engine_mysql.tablespaces ENABLE ROW LEVEL SECURITY;

CREATE POLICY everyone ON engine_mysql.tablespaces TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

CREATE POLICY own_engine ON engine_mysql.tablespaces USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

GRANT SELECT ON TABLE engine_mysql.tablespaces TO cortex_service;
GRANT SELECT ON TABLE engine_mysql.tablespaces TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.tablespaces TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.tablespaces TO engine_mysql_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.tablespaces TO cortex_owner;

RESET ROLE;
