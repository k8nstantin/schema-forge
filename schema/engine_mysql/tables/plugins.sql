-- engine_mysql.plugins: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE engine_mysql_owner;

CREATE TABLE engine_mysql.plugins (
    id uuid NOT NULL,
    design uuid NOT NULL,
    library text NOT NULL,
    load_option text DEFAULT 'ON'::text NOT NULL,
    installed_by text NOT NULL,
    CONSTRAINT plugins_installed_by_check CHECK ((installed_by = ANY (ARRAY['install_plugin'::text, 'plugin_load'::text]))),
    CONSTRAINT plugins_library_check CHECK ((length(library) >= 1)),
    CONSTRAINT plugins_load_option_check CHECK ((load_option = ANY (ARRAY['ON'::text, 'OFF'::text, 'FORCE'::text, 'FORCE_PLUS_PERMANENT'::text]))),
    CONSTRAINT plugins_design_id_key UNIQUE (design, id),
    CONSTRAINT plugins_pkey PRIMARY KEY (id),
    CONSTRAINT plugins_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT plugins_design_id_fkey FOREIGN KEY (design, id) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED
);

COMMENT ON TABLE engine_mysql.plugins IS 'a plugin installed on the instance (INSTALL PLUGIN, in mysql.plugin; or loaded at start with --plugin-load), named as installed; a plugin the build ships compiled in is knowledge (engine_mysql.k_plugins_at)';

COMMENT ON COLUMN engine_mysql.plugins.id IS 'its cortex object';

COMMENT ON COLUMN engine_mysql.plugins.design IS 'the design';

COMMENT ON COLUMN engine_mysql.plugins.library IS 'SONAME, the library file it is loaded from (mysql.plugin.dl)';

COMMENT ON COLUMN engine_mysql.plugins.load_option IS 'how the server loads it at start (INFORMATION_SCHEMA.PLUGINS.LOAD_OPTION): ON, OFF, FORCE or FORCE_PLUS_PERMANENT';

COMMENT ON COLUMN engine_mysql.plugins.installed_by IS 'install_plugin: INSTALL PLUGIN, kept in mysql.plugin; plugin_load: the --plugin-load or --plugin-load-add option';

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON engine_mysql.plugins FOR EACH ROW EXECUTE FUNCTION cortex.log_row();

ALTER TABLE engine_mysql.plugins ENABLE ROW LEVEL SECURITY;

CREATE POLICY everyone ON engine_mysql.plugins TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

CREATE POLICY own_engine ON engine_mysql.plugins USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

GRANT SELECT ON TABLE engine_mysql.plugins TO cortex_service;
GRANT SELECT ON TABLE engine_mysql.plugins TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.plugins TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.plugins TO engine_mysql_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.plugins TO cortex_owner;

RESET ROLE;
