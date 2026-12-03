--
-- Name: loadable_functions; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.loadable_functions (
    id uuid NOT NULL,
    design uuid NOT NULL,
    returns text NOT NULL,
    aggregate boolean DEFAULT false NOT NULL,
    library text NOT NULL,
    CONSTRAINT loadable_functions_library_check CHECK ((length(library) >= 1)),
    CONSTRAINT loadable_functions_returns_check CHECK ((returns = ANY (ARRAY['STRING'::text, 'INTEGER'::text, 'REAL'::text, 'DECIMAL'::text])))
);


ALTER TABLE engine_mysql.loadable_functions OWNER TO engine_mysql_owner;

--
-- Name: TABLE loadable_functions; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.loadable_functions IS 'a loadable function installed on the server (CREATE FUNCTION ... SONAME): what it returns and the library it is in.';

--
-- Name: COLUMN loadable_functions.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.loadable_functions.id IS 'its cortex object';

--
-- Name: COLUMN loadable_functions.design; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.loadable_functions.design IS 'the design';

--
-- Name: COLUMN loadable_functions.returns; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.loadable_functions.returns IS 'RETURNS';

--
-- Name: COLUMN loadable_functions.aggregate; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.loadable_functions.aggregate IS 'AGGREGATE';

--
-- Name: COLUMN loadable_functions.library; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.loadable_functions.library IS 'SONAME, the library file';

--
-- Data for Name: loadable_functions; Type: TABLE DATA; Schema: engine_mysql; Owner: engine_mysql_owner
--

COPY engine_mysql.loadable_functions (id, design, returns, aggregate, library) FROM stdin;
\.

--
-- Name: loadable_functions loadable_functions_design_id_key; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.loadable_functions
    ADD CONSTRAINT loadable_functions_design_id_key UNIQUE (design, id);

--
-- Name: loadable_functions loadable_functions_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.loadable_functions
    ADD CONSTRAINT loadable_functions_pkey PRIMARY KEY (id);

--
-- Name: loadable_functions log_row; Type: TRIGGER; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON engine_mysql.loadable_functions FOR EACH ROW EXECUTE FUNCTION cortex.log_row();

--
-- Name: loadable_functions loadable_functions_design_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.loadable_functions
    ADD CONSTRAINT loadable_functions_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: loadable_functions loadable_functions_design_id_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.loadable_functions
    ADD CONSTRAINT loadable_functions_design_id_fkey FOREIGN KEY (design, id) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: loadable_functions everyone; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY everyone ON engine_mysql.loadable_functions TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

--
-- Name: loadable_functions; Type: ROW SECURITY; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE engine_mysql.loadable_functions ENABLE ROW LEVEL SECURITY;

--
-- Name: loadable_functions own_engine; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY own_engine ON engine_mysql.loadable_functions USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

--
-- Name: TABLE loadable_functions; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT SELECT ON TABLE engine_mysql.loadable_functions TO cortex_service;
GRANT SELECT ON TABLE engine_mysql.loadable_functions TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.loadable_functions TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.loadable_functions TO engine_mysql_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.loadable_functions TO cortex_owner;

