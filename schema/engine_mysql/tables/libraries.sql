--
-- Name: libraries; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.libraries (
    id uuid NOT NULL,
    design uuid NOT NULL,
    language text DEFAULT 'JAVASCRIPT'::text NOT NULL,
    source text NOT NULL,
    sql_mode text NOT NULL,
    CONSTRAINT libraries_language_check CHECK ((language = 'JAVASCRIPT'::text))
);


ALTER TABLE engine_mysql.libraries OWNER TO engine_mysql_owner;

--
-- Name: TABLE libraries; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.libraries IS 'a JavaScript library of a database (CREATE LIBRARY, 9.7): its language, source as the server holds it, and the SQL mode it was made under; the routines that use it name it as a cortex dependency (library).';

--
-- Name: COLUMN libraries.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.libraries.id IS 'its cortex object';

--
-- Name: COLUMN libraries.design; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.libraries.design IS 'the design';

--
-- Name: COLUMN libraries.language; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.libraries.language IS 'LANGUAGE';

--
-- Name: COLUMN libraries.source; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.libraries.source IS 'its source between AS $$ and $$, exactly as the server holds it';

--
-- Name: COLUMN libraries.sql_mode; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.libraries.sql_mode IS 'the SQL mode it was made under';

--
-- Data for Name: libraries; Type: TABLE DATA; Schema: engine_mysql; Owner: engine_mysql_owner
--

COPY engine_mysql.libraries (id, design, language, source, sql_mode) FROM stdin;
\.

--
-- Name: libraries libraries_design_id_key; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.libraries
    ADD CONSTRAINT libraries_design_id_key UNIQUE (design, id);

--
-- Name: libraries libraries_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.libraries
    ADD CONSTRAINT libraries_pkey PRIMARY KEY (id);

--
-- Name: libraries log_row; Type: TRIGGER; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON engine_mysql.libraries FOR EACH ROW EXECUTE FUNCTION cortex.log_row();

--
-- Name: libraries libraries_design_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.libraries
    ADD CONSTRAINT libraries_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: libraries libraries_design_id_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.libraries
    ADD CONSTRAINT libraries_design_id_fkey FOREIGN KEY (design, id) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: libraries everyone; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY everyone ON engine_mysql.libraries TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

--
-- Name: libraries; Type: ROW SECURITY; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE engine_mysql.libraries ENABLE ROW LEVEL SECURITY;

--
-- Name: libraries own_engine; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY own_engine ON engine_mysql.libraries USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

--
-- Name: TABLE libraries; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT SELECT ON TABLE engine_mysql.libraries TO cortex_service;
GRANT SELECT ON TABLE engine_mysql.libraries TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.libraries TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.libraries TO engine_mysql_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.libraries TO cortex_owner;

