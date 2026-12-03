--
-- Name: index_parts; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.index_parts (
    id uuid NOT NULL,
    design uuid NOT NULL,
    prefix_length integer NOT NULL,
    CONSTRAINT index_parts_prefix_length_check CHECK ((prefix_length >= 1))
);


ALTER TABLE engine_mysql.index_parts OWNER TO engine_mysql_owner;

--
-- Name: TABLE index_parts; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.index_parts IS 'what MySQL says of an index part beyond the cortex: the length of a prefix.';

--
-- Name: COLUMN index_parts.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.index_parts.id IS 'its cortex index part';

--
-- Name: COLUMN index_parts.design; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.index_parts.design IS 'the design';

--
-- Name: COLUMN index_parts.prefix_length; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.index_parts.prefix_length IS 'the length of the column''s prefix indexed (name(20)), in characters or bytes as MySQL counts it';

--
-- Data for Name: index_parts; Type: TABLE DATA; Schema: engine_mysql; Owner: engine_mysql_owner
--

COPY engine_mysql.index_parts (id, design, prefix_length) FROM stdin;
\.

--
-- Name: index_parts index_parts_design_id_key; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.index_parts
    ADD CONSTRAINT index_parts_design_id_key UNIQUE (design, id);

--
-- Name: index_parts index_parts_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.index_parts
    ADD CONSTRAINT index_parts_pkey PRIMARY KEY (id);

--
-- Name: index_parts log_row; Type: TRIGGER; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON engine_mysql.index_parts FOR EACH ROW EXECUTE FUNCTION cortex.log_row();

--
-- Name: index_parts index_parts_design_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.index_parts
    ADD CONSTRAINT index_parts_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: index_parts index_parts_design_id_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.index_parts
    ADD CONSTRAINT index_parts_design_id_fkey FOREIGN KEY (design, id) REFERENCES cortex.index_parts(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: index_parts everyone; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY everyone ON engine_mysql.index_parts TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

--
-- Name: index_parts; Type: ROW SECURITY; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE engine_mysql.index_parts ENABLE ROW LEVEL SECURITY;

--
-- Name: index_parts own_engine; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY own_engine ON engine_mysql.index_parts USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

--
-- Name: TABLE index_parts; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT SELECT ON TABLE engine_mysql.index_parts TO cortex_service;
GRANT SELECT ON TABLE engine_mysql.index_parts TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.index_parts TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.index_parts TO engine_mysql_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.index_parts TO cortex_owner;

