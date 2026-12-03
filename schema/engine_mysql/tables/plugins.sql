--
-- Name: plugins; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.plugins (
    id uuid NOT NULL,
    design uuid NOT NULL,
    library text NOT NULL,
    load_option text DEFAULT 'ON'::text NOT NULL,
    installed_by text NOT NULL,
    CONSTRAINT plugins_installed_by_check CHECK ((installed_by = ANY (ARRAY['install_plugin'::text, 'plugin_load'::text]))),
    CONSTRAINT plugins_library_check CHECK ((length(library) >= 1)),
    CONSTRAINT plugins_load_option_check CHECK ((load_option = ANY (ARRAY['ON'::text, 'OFF'::text, 'FORCE'::text, 'FORCE_PLUS_PERMANENT'::text])))
);


ALTER TABLE engine_mysql.plugins OWNER TO engine_mysql_owner;

--
-- Name: TABLE plugins; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.plugins IS 'a plugin installed on the instance (INSTALL PLUGIN, in mysql.plugin; or loaded at start with --plugin-load), named as installed; a plugin the build ships compiled in is knowledge (engine_mysql.k_plugins_at)';

--
-- Name: COLUMN plugins.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.plugins.id IS 'its cortex object';

--
-- Name: COLUMN plugins.design; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.plugins.design IS 'the design';

--
-- Name: COLUMN plugins.library; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.plugins.library IS 'SONAME, the library file it is loaded from (mysql.plugin.dl)';

--
-- Name: COLUMN plugins.load_option; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.plugins.load_option IS 'how the server loads it at start (INFORMATION_SCHEMA.PLUGINS.LOAD_OPTION): ON, OFF, FORCE or FORCE_PLUS_PERMANENT';

--
-- Name: COLUMN plugins.installed_by; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.plugins.installed_by IS 'install_plugin: INSTALL PLUGIN, kept in mysql.plugin; plugin_load: the --plugin-load or --plugin-load-add option';

--
-- Data for Name: plugins; Type: TABLE DATA; Schema: engine_mysql; Owner: engine_mysql_owner
--

COPY engine_mysql.plugins (id, design, library, load_option, installed_by) FROM stdin;
\.

--
-- Name: plugins plugins_design_id_key; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.plugins
    ADD CONSTRAINT plugins_design_id_key UNIQUE (design, id);

--
-- Name: plugins plugins_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.plugins
    ADD CONSTRAINT plugins_pkey PRIMARY KEY (id);

--
-- Name: plugins log_row; Type: TRIGGER; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON engine_mysql.plugins FOR EACH ROW EXECUTE FUNCTION cortex.log_row();

--
-- Name: plugins plugins_design_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.plugins
    ADD CONSTRAINT plugins_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: plugins plugins_design_id_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.plugins
    ADD CONSTRAINT plugins_design_id_fkey FOREIGN KEY (design, id) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: plugins everyone; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY everyone ON engine_mysql.plugins TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

--
-- Name: plugins own_engine; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY own_engine ON engine_mysql.plugins USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

--
-- Name: plugins; Type: ROW SECURITY; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE engine_mysql.plugins ENABLE ROW LEVEL SECURITY;

--
-- Name: TABLE plugins; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT SELECT ON TABLE engine_mysql.plugins TO cortex_service;
GRANT SELECT ON TABLE engine_mysql.plugins TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.plugins TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.plugins TO engine_mysql_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.plugins TO cortex_owner;

