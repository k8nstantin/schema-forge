--
-- Name: components; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.components (
    id uuid NOT NULL,
    design uuid NOT NULL,
    urn text NOT NULL,
    CONSTRAINT components_urn_check CHECK ((urn ~ '^file://'::text))
);


ALTER TABLE engine_mysql.components OWNER TO engine_mysql_owner;

--
-- Name: TABLE components; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.components IS 'a component installed on the server (INSTALL COMPONENT, 8.0 and later), by its URN.';

--
-- Name: COLUMN components.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.components.id IS 'its cortex object';

--
-- Name: COLUMN components.design; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.components.design IS 'the design';

--
-- Name: COLUMN components.urn; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.components.urn IS 'its URN, as installed (file://component_validate_password)';

--
-- Data for Name: components; Type: TABLE DATA; Schema: engine_mysql; Owner: engine_mysql_owner
--

COPY engine_mysql.components (id, design, urn) FROM stdin;
\.

--
-- Name: components components_design_id_key; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.components
    ADD CONSTRAINT components_design_id_key UNIQUE (design, id);

--
-- Name: components components_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.components
    ADD CONSTRAINT components_pkey PRIMARY KEY (id);

--
-- Name: components log_row; Type: TRIGGER; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON engine_mysql.components FOR EACH ROW EXECUTE FUNCTION cortex.log_row();

--
-- Name: components components_design_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.components
    ADD CONSTRAINT components_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: components components_design_id_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.components
    ADD CONSTRAINT components_design_id_fkey FOREIGN KEY (design, id) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: components; Type: ROW SECURITY; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE engine_mysql.components ENABLE ROW LEVEL SECURITY;

--
-- Name: components everyone; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY everyone ON engine_mysql.components TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

--
-- Name: components own_engine; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY own_engine ON engine_mysql.components USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

--
-- Name: TABLE components; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT SELECT ON TABLE engine_mysql.components TO cortex_service;
GRANT SELECT ON TABLE engine_mysql.components TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.components TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.components TO engine_mysql_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.components TO cortex_owner;

