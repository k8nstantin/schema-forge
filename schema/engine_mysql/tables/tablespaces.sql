--
-- Name: tablespaces; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.tablespaces (
    id uuid NOT NULL,
    design uuid NOT NULL,
    engine text DEFAULT 'InnoDB'::text NOT NULL,
    file_name text NOT NULL,
    file_block_size integer,
    encryption boolean,
    autoextend_size text,
    engine_attribute text,
    CONSTRAINT tablespaces_file_block_size_check CHECK ((file_block_size > 0)),
    CONSTRAINT tablespaces_file_name_check CHECK ((length(file_name) >= 1))
);


ALTER TABLE engine_mysql.tablespaces OWNER TO engine_mysql_owner;

--
-- Name: TABLE tablespaces; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.tablespaces IS 'a general tablespace of the server (CREATE TABLESPACE): its engine, file and options; the tables in it name it.';

--
-- Name: COLUMN tablespaces.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.tablespaces.id IS 'its cortex object';

--
-- Name: COLUMN tablespaces.design; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.tablespaces.design IS 'the design';

--
-- Name: COLUMN tablespaces.engine; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.tablespaces.engine IS 'its storage engine';

--
-- Name: COLUMN tablespaces.file_name; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.tablespaces.file_name IS 'ADD DATAFILE, as written (ts1.ibd)';

--
-- Name: COLUMN tablespaces.file_block_size; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.tablespaces.file_block_size IS 'FILE_BLOCK_SIZE, where written';

--
-- Name: COLUMN tablespaces.encryption; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.tablespaces.encryption IS 'ENCRYPTION, where written';

--
-- Name: COLUMN tablespaces.autoextend_size; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.tablespaces.autoextend_size IS 'AUTOEXTEND_SIZE, where written (8.0.23 and later)';

--
-- Name: COLUMN tablespaces.engine_attribute; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.tablespaces.engine_attribute IS 'ENGINE_ATTRIBUTE, where written';

--
-- Data for Name: tablespaces; Type: TABLE DATA; Schema: engine_mysql; Owner: engine_mysql_owner
--

COPY engine_mysql.tablespaces (id, design, engine, file_name, file_block_size, encryption, autoextend_size, engine_attribute) FROM stdin;
\.

--
-- Name: tablespaces tablespaces_design_id_key; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.tablespaces
    ADD CONSTRAINT tablespaces_design_id_key UNIQUE (design, id);

--
-- Name: tablespaces tablespaces_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.tablespaces
    ADD CONSTRAINT tablespaces_pkey PRIMARY KEY (id);

--
-- Name: tablespaces log_row; Type: TRIGGER; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON engine_mysql.tablespaces FOR EACH ROW EXECUTE FUNCTION cortex.log_row();

--
-- Name: tablespaces tablespaces_design_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.tablespaces
    ADD CONSTRAINT tablespaces_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: tablespaces tablespaces_design_id_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.tablespaces
    ADD CONSTRAINT tablespaces_design_id_fkey FOREIGN KEY (design, id) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: tablespaces everyone; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY everyone ON engine_mysql.tablespaces TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

--
-- Name: tablespaces own_engine; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY own_engine ON engine_mysql.tablespaces USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

--
-- Name: tablespaces; Type: ROW SECURITY; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE engine_mysql.tablespaces ENABLE ROW LEVEL SECURITY;

--
-- Name: TABLE tablespaces; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT SELECT ON TABLE engine_mysql.tablespaces TO cortex_service;
GRANT SELECT ON TABLE engine_mysql.tablespaces TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.tablespaces TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.tablespaces TO engine_mysql_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.tablespaces TO cortex_owner;

