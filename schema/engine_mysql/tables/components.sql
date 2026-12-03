-- engine_mysql.components: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE engine_mysql_owner;

CREATE TABLE engine_mysql.components (
    id uuid NOT NULL,
    design uuid NOT NULL,
    urn text NOT NULL,
    CONSTRAINT components_urn_check CHECK ((urn ~ '^file://'::text)),
    CONSTRAINT components_design_id_key UNIQUE (design, id),
    CONSTRAINT components_pkey PRIMARY KEY (id),
    CONSTRAINT components_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT components_design_id_fkey FOREIGN KEY (design, id) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED
);

COMMENT ON TABLE engine_mysql.components IS 'a component installed on the server (INSTALL COMPONENT, 8.0 and later), by its URN.';

COMMENT ON COLUMN engine_mysql.components.id IS 'its cortex object';

COMMENT ON COLUMN engine_mysql.components.design IS 'the design';

COMMENT ON COLUMN engine_mysql.components.urn IS 'its URN, as installed (file://component_validate_password)';

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON engine_mysql.components FOR EACH ROW EXECUTE FUNCTION cortex.log_row();

ALTER TABLE engine_mysql.components ENABLE ROW LEVEL SECURITY;

CREATE POLICY everyone ON engine_mysql.components TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

CREATE POLICY own_engine ON engine_mysql.components USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

GRANT SELECT ON TABLE engine_mysql.components TO cortex_service;
GRANT SELECT ON TABLE engine_mysql.components TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.components TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.components TO engine_mysql_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.components TO cortex_owner;

RESET ROLE;
