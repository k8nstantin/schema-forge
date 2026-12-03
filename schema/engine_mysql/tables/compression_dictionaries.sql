-- engine_mysql.compression_dictionaries: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE engine_mysql_owner;

CREATE TABLE engine_mysql.compression_dictionaries (
    id uuid NOT NULL,
    design uuid NOT NULL,
    data text NOT NULL,
    CONSTRAINT compression_dictionaries_design_id_key UNIQUE (design, id),
    CONSTRAINT compression_dictionaries_pkey PRIMARY KEY (id),
    CONSTRAINT compression_dictionaries_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT compression_dictionaries_design_id_fkey FOREIGN KEY (design, id) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED
);

COMMENT ON TABLE engine_mysql.compression_dictionaries IS 'Percona Server''s compression dictionary (CREATE COMPRESSION_DICTIONARY): the data compressed columns are compressed with; refused on every other flavor.';

COMMENT ON COLUMN engine_mysql.compression_dictionaries.id IS 'its cortex object';

COMMENT ON COLUMN engine_mysql.compression_dictionaries.design IS 'the design';

COMMENT ON COLUMN engine_mysql.compression_dictionaries.data IS 'its data, as written';

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON engine_mysql.compression_dictionaries FOR EACH ROW EXECUTE FUNCTION cortex.log_row();

ALTER TABLE engine_mysql.compression_dictionaries ENABLE ROW LEVEL SECURITY;

CREATE POLICY everyone ON engine_mysql.compression_dictionaries TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

CREATE POLICY own_engine ON engine_mysql.compression_dictionaries USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

GRANT SELECT ON TABLE engine_mysql.compression_dictionaries TO cortex_service;
GRANT SELECT ON TABLE engine_mysql.compression_dictionaries TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.compression_dictionaries TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.compression_dictionaries TO engine_mysql_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.compression_dictionaries TO cortex_owner;

RESET ROLE;
