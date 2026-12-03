--
-- Name: compression_dictionaries; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.compression_dictionaries (
    id uuid NOT NULL,
    design uuid NOT NULL,
    data text NOT NULL
);


ALTER TABLE engine_mysql.compression_dictionaries OWNER TO engine_mysql_owner;

--
-- Name: TABLE compression_dictionaries; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.compression_dictionaries IS 'Percona Server''s compression dictionary (CREATE COMPRESSION_DICTIONARY): the data compressed columns are compressed with; refused on every other flavor.';

--
-- Name: COLUMN compression_dictionaries.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.compression_dictionaries.id IS 'its cortex object';

--
-- Name: COLUMN compression_dictionaries.design; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.compression_dictionaries.design IS 'the design';

--
-- Name: COLUMN compression_dictionaries.data; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.compression_dictionaries.data IS 'its data, as written';

--
-- Data for Name: compression_dictionaries; Type: TABLE DATA; Schema: engine_mysql; Owner: engine_mysql_owner
--

COPY engine_mysql.compression_dictionaries (id, design, data) FROM stdin;
\.

--
-- Name: compression_dictionaries compression_dictionaries_design_id_key; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.compression_dictionaries
    ADD CONSTRAINT compression_dictionaries_design_id_key UNIQUE (design, id);

--
-- Name: compression_dictionaries compression_dictionaries_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.compression_dictionaries
    ADD CONSTRAINT compression_dictionaries_pkey PRIMARY KEY (id);

--
-- Name: compression_dictionaries log_row; Type: TRIGGER; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON engine_mysql.compression_dictionaries FOR EACH ROW EXECUTE FUNCTION cortex.log_row();

--
-- Name: compression_dictionaries compression_dictionaries_design_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.compression_dictionaries
    ADD CONSTRAINT compression_dictionaries_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: compression_dictionaries compression_dictionaries_design_id_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.compression_dictionaries
    ADD CONSTRAINT compression_dictionaries_design_id_fkey FOREIGN KEY (design, id) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: compression_dictionaries; Type: ROW SECURITY; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE engine_mysql.compression_dictionaries ENABLE ROW LEVEL SECURITY;

--
-- Name: compression_dictionaries everyone; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY everyone ON engine_mysql.compression_dictionaries TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

--
-- Name: compression_dictionaries own_engine; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY own_engine ON engine_mysql.compression_dictionaries USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

--
-- Name: TABLE compression_dictionaries; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT SELECT ON TABLE engine_mysql.compression_dictionaries TO cortex_service;
GRANT SELECT ON TABLE engine_mysql.compression_dictionaries TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.compression_dictionaries TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.compression_dictionaries TO engine_mysql_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.compression_dictionaries TO cortex_owner;

