-- engine_mysql.index_parts: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE engine_mysql_owner;

CREATE TABLE engine_mysql.index_parts (
    id uuid NOT NULL,
    design uuid NOT NULL,
    prefix_length integer NOT NULL,
    CONSTRAINT index_parts_prefix_length_check CHECK ((prefix_length >= 1)),
    CONSTRAINT index_parts_design_id_key UNIQUE (design, id),
    CONSTRAINT index_parts_pkey PRIMARY KEY (id),
    CONSTRAINT index_parts_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT index_parts_design_id_fkey FOREIGN KEY (design, id) REFERENCES cortex.index_parts(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED
);

COMMENT ON TABLE engine_mysql.index_parts IS 'what MySQL says of an index part beyond the cortex: the length of a prefix.';

COMMENT ON COLUMN engine_mysql.index_parts.id IS 'its cortex index part';

COMMENT ON COLUMN engine_mysql.index_parts.design IS 'the design';

COMMENT ON COLUMN engine_mysql.index_parts.prefix_length IS 'the length of the column''s prefix indexed (name(20)), in characters or bytes as MySQL counts it';

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON engine_mysql.index_parts FOR EACH ROW EXECUTE FUNCTION cortex.log_row();

ALTER TABLE engine_mysql.index_parts ENABLE ROW LEVEL SECURITY;

CREATE POLICY everyone ON engine_mysql.index_parts TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

CREATE POLICY own_engine ON engine_mysql.index_parts USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

GRANT SELECT ON TABLE engine_mysql.index_parts TO cortex_service;
GRANT SELECT ON TABLE engine_mysql.index_parts TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.index_parts TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.index_parts TO engine_mysql_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.index_parts TO cortex_owner;

RESET ROLE;
