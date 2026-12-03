-- engine_mysql.resource_groups: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE engine_mysql_owner;

CREATE TABLE engine_mysql.resource_groups (
    id uuid NOT NULL,
    design uuid NOT NULL,
    type text NOT NULL,
    enabled boolean DEFAULT true NOT NULL,
    vcpus text,
    thread_priority integer DEFAULT 0 NOT NULL,
    CONSTRAINT resource_groups_type_check CHECK ((type = ANY (ARRAY['SYSTEM'::text, 'USER'::text]))),
    CONSTRAINT resource_groups_design_id_key UNIQUE (design, id),
    CONSTRAINT resource_groups_pkey PRIMARY KEY (id),
    CONSTRAINT resource_groups_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT resource_groups_design_id_fkey FOREIGN KEY (design, id) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED
);

COMMENT ON TABLE engine_mysql.resource_groups IS 'a resource group made on the server (CREATE RESOURCE GROUP, 8.0 and later), not one MySQL ships.';

COMMENT ON COLUMN engine_mysql.resource_groups.id IS 'its cortex object';

COMMENT ON COLUMN engine_mysql.resource_groups.design IS 'the design';

COMMENT ON COLUMN engine_mysql.resource_groups.type IS 'TYPE';

COMMENT ON COLUMN engine_mysql.resource_groups.enabled IS 'ENABLE or DISABLE';

COMMENT ON COLUMN engine_mysql.resource_groups.vcpus IS 'VCPU, as written (0-3,5); NULL for every CPU';

COMMENT ON COLUMN engine_mysql.resource_groups.thread_priority IS 'THREAD_PRIORITY';

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON engine_mysql.resource_groups FOR EACH ROW EXECUTE FUNCTION cortex.log_row();

ALTER TABLE engine_mysql.resource_groups ENABLE ROW LEVEL SECURITY;

CREATE POLICY everyone ON engine_mysql.resource_groups TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

CREATE POLICY own_engine ON engine_mysql.resource_groups USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

GRANT SELECT ON TABLE engine_mysql.resource_groups TO cortex_service;
GRANT SELECT ON TABLE engine_mysql.resource_groups TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.resource_groups TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.resource_groups TO engine_mysql_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.resource_groups TO cortex_owner;

RESET ROLE;
