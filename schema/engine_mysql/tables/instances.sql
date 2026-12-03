--
-- Name: instances; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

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
    CONSTRAINT instances_version_check CHECK ((length(version) >= 1))
);


ALTER TABLE engine_mysql.instances OWNER TO engine_mysql_owner;

--
-- Name: TABLE instances; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.instances IS 'the MySQL server a design is of: the top namespace, which holds the server''s own objects (accounts, roles, tablespaces, spatial reference systems, servers, resource groups, components, loadable functions, libraries'' server, dictionaries) and every database under it.';

--
-- Name: COLUMN instances.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.instances.id IS 'its cortex namespace';

--
-- Name: COLUMN instances.design; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.instances.design IS 'the design';

--
-- Name: COLUMN instances.version; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.instances.version IS 'the server''s full version as it gives it (8.0.46, 8.0.46-37 for Percona)';

--
-- Name: COLUMN instances.character_set; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.instances.character_set IS 'the server''s default character set (character_set_server)';

--
-- Name: COLUMN instances."collation"; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.instances."collation" IS 'the server''s default collation (collation_server)';

--
-- Name: COLUMN instances.lower_case_table_names; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.instances.lower_case_table_names IS 'how the server stores and compares names, fixed when it was made';

--
-- Name: COLUMN instances.sql_mode; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.instances.sql_mode IS 'the server''s default SQL mode';

--
-- Name: COLUMN instances.flavor_options; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.instances.flavor_options IS 'what only its flavor says of the server, by the keys its flavor declares';

--
-- Data for Name: instances; Type: TABLE DATA; Schema: engine_mysql; Owner: engine_mysql_owner
--

COPY engine_mysql.instances (id, design, version, character_set, "collation", lower_case_table_names, sql_mode, flavor_options) FROM stdin;
\.

--
-- Name: instances instances_design_id_key; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.instances
    ADD CONSTRAINT instances_design_id_key UNIQUE (design, id);

--
-- Name: instances instances_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.instances
    ADD CONSTRAINT instances_pkey PRIMARY KEY (id);

--
-- Name: instances check_flavor; Type: TRIGGER; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE CONSTRAINT TRIGGER check_flavor AFTER INSERT OR UPDATE ON engine_mysql.instances DEFERRABLE INITIALLY IMMEDIATE FOR EACH ROW EXECUTE FUNCTION engine_mysql.check_flavor();

--
-- Name: instances log_row; Type: TRIGGER; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON engine_mysql.instances FOR EACH ROW EXECUTE FUNCTION cortex.log_row();

--
-- Name: instances instances_design_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.instances
    ADD CONSTRAINT instances_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: instances instances_design_id_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.instances
    ADD CONSTRAINT instances_design_id_fkey FOREIGN KEY (design, id) REFERENCES cortex.namespaces(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: instances everyone; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY everyone ON engine_mysql.instances TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

--
-- Name: instances; Type: ROW SECURITY; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE engine_mysql.instances ENABLE ROW LEVEL SECURITY;

--
-- Name: instances own_engine; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY own_engine ON engine_mysql.instances USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

--
-- Name: TABLE instances; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT SELECT ON TABLE engine_mysql.instances TO cortex_service;
GRANT SELECT ON TABLE engine_mysql.instances TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.instances TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.instances TO engine_mysql_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.instances TO cortex_owner;

