-- engine_mysql.instances: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE engine_mysql_owner;

CREATE TABLE engine_mysql.instances (
    id uuid NOT NULL,
    design uuid NOT NULL,
    version text NOT NULL,
    character_set text NOT NULL,
    "collation" text NOT NULL,
    lower_case_table_names integer NOT NULL,
    sql_mode text NOT NULL,
    flavor_options jsonb DEFAULT '{}'::jsonb NOT NULL,
    CONSTRAINT instances_flavor_options_check CHECK ((jsonb_typeof(flavor_options) = 'object'::text)),
    CONSTRAINT instances_lower_case_table_names_check CHECK ((lower_case_table_names = ANY (ARRAY[0, 1, 2]))),
    CONSTRAINT instances_version_check CHECK ((length(version) >= 1)),
    CONSTRAINT instances_design_id_key UNIQUE (design, id),
    CONSTRAINT instances_pkey PRIMARY KEY (id),
    CONSTRAINT instances_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT instances_design_id_fkey FOREIGN KEY (design, id) REFERENCES cortex.namespaces(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED
);

COMMENT ON TABLE engine_mysql.instances IS 'the MySQL server a design is of: the top namespace, which holds the server''s own objects (accounts, roles, tablespaces, spatial reference systems, servers, resource groups, components, loadable functions, libraries'' server, dictionaries) and every database under it.';

COMMENT ON COLUMN engine_mysql.instances.id IS 'its cortex namespace';

COMMENT ON COLUMN engine_mysql.instances.design IS 'the design';

COMMENT ON COLUMN engine_mysql.instances.version IS 'the server''s full version as it gives it (8.0.46, 8.0.46-37 for Percona)';

COMMENT ON COLUMN engine_mysql.instances.character_set IS 'the server''s default character set (character_set_server)';

COMMENT ON COLUMN engine_mysql.instances."collation" IS 'the server''s default collation (collation_server)';

COMMENT ON COLUMN engine_mysql.instances.lower_case_table_names IS 'how the server stores and compares names, fixed when it was made';

COMMENT ON COLUMN engine_mysql.instances.sql_mode IS 'the server''s default SQL mode';

COMMENT ON COLUMN engine_mysql.instances.flavor_options IS 'what only its flavor says of the server, by the keys its flavor declares';

CREATE CONSTRAINT TRIGGER check_flavor AFTER INSERT OR UPDATE ON engine_mysql.instances DEFERRABLE INITIALLY IMMEDIATE FOR EACH ROW EXECUTE FUNCTION engine_mysql.check_flavor();

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON engine_mysql.instances FOR EACH ROW EXECUTE FUNCTION cortex.log_row();

ALTER TABLE engine_mysql.instances ENABLE ROW LEVEL SECURITY;

CREATE POLICY everyone ON engine_mysql.instances TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

CREATE POLICY own_engine ON engine_mysql.instances USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

GRANT SELECT ON TABLE engine_mysql.instances TO cortex_service;
GRANT SELECT ON TABLE engine_mysql.instances TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.instances TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.instances TO engine_mysql_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.instances TO cortex_owner;

RESET ROLE;
