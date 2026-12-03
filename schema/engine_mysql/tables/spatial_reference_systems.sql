-- engine_mysql.spatial_reference_systems: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE engine_mysql_owner;

CREATE TABLE engine_mysql.spatial_reference_systems (
    id uuid NOT NULL,
    design uuid NOT NULL,
    srs_id bigint NOT NULL,
    definition text NOT NULL,
    organization text,
    organization_coordsys_id bigint,
    description text,
    CONSTRAINT spatial_reference_systems_definition_check CHECK ((length(definition) >= 1)),
    CONSTRAINT spatial_reference_systems_srs_id_check CHECK ((srs_id >= 0)),
    CONSTRAINT spatial_reference_systems_design_id_key UNIQUE (design, id),
    CONSTRAINT spatial_reference_systems_pkey PRIMARY KEY (id),
    CONSTRAINT spatial_reference_systems_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT spatial_reference_systems_design_id_fkey FOREIGN KEY (design, id) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED
);

COMMENT ON TABLE engine_mysql.spatial_reference_systems IS 'a spatial reference system made on the server (CREATE SPATIAL REFERENCE SYSTEM, 8.0 and later), not one MySQL ships.';

COMMENT ON COLUMN engine_mysql.spatial_reference_systems.id IS 'its cortex object; its name is the cortex object''s';

COMMENT ON COLUMN engine_mysql.spatial_reference_systems.design IS 'the design';

COMMENT ON COLUMN engine_mysql.spatial_reference_systems.srs_id IS 'its SRID';

COMMENT ON COLUMN engine_mysql.spatial_reference_systems.definition IS 'DEFINITION, its WKT';

COMMENT ON COLUMN engine_mysql.spatial_reference_systems.organization IS 'ORGANIZATION, where written';

COMMENT ON COLUMN engine_mysql.spatial_reference_systems.organization_coordsys_id IS 'the organization''s IDENTIFIED BY, where written';

COMMENT ON COLUMN engine_mysql.spatial_reference_systems.description IS 'DESCRIPTION, where written';

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON engine_mysql.spatial_reference_systems FOR EACH ROW EXECUTE FUNCTION cortex.log_row();

ALTER TABLE engine_mysql.spatial_reference_systems ENABLE ROW LEVEL SECURITY;

CREATE POLICY everyone ON engine_mysql.spatial_reference_systems TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

CREATE POLICY own_engine ON engine_mysql.spatial_reference_systems USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

GRANT SELECT ON TABLE engine_mysql.spatial_reference_systems TO cortex_service;
GRANT SELECT ON TABLE engine_mysql.spatial_reference_systems TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.spatial_reference_systems TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.spatial_reference_systems TO engine_mysql_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.spatial_reference_systems TO cortex_owner;

RESET ROLE;
