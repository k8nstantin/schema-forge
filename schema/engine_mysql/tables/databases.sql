--
-- Name: databases; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.databases (
    id uuid NOT NULL,
    design uuid NOT NULL,
    character_set text NOT NULL,
    "collation" text NOT NULL,
    encryption boolean,
    read_only boolean,
    flavor_options jsonb DEFAULT '{}'::jsonb NOT NULL,
    CONSTRAINT databases_flavor_options_check CHECK ((jsonb_typeof(flavor_options) = 'object'::text))
);


ALTER TABLE engine_mysql.databases OWNER TO engine_mysql_owner;

--
-- Name: TABLE databases; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.databases IS 'a database (a schema, in MySQL''s words) of the server: a namespace under its instance, with what MySQL says of it.';

--
-- Name: COLUMN databases.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.databases.id IS 'its cortex namespace';

--
-- Name: COLUMN databases.design; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.databases.design IS 'the design';

--
-- Name: COLUMN databases.character_set; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.databases.character_set IS 'its default character set (utf8mb4)';

--
-- Name: COLUMN databases."collation"; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.databases."collation" IS 'its default collation (utf8mb4_0900_ai_ci)';

--
-- Name: COLUMN databases.encryption; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.databases.encryption IS 'its default encryption (DEFAULT ENCRYPTION, 8.0.16 and later); NULL before';

--
-- Name: COLUMN databases.read_only; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.databases.read_only IS 'true when made read only (READ ONLY, 8.0.22 and later); NULL before';

--
-- Name: COLUMN databases.flavor_options; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.databases.flavor_options IS 'what only its flavor says of it, by the keys its flavor declares';

--
-- Data for Name: databases; Type: TABLE DATA; Schema: engine_mysql; Owner: engine_mysql_owner
--

COPY engine_mysql.databases (id, design, character_set, "collation", encryption, read_only, flavor_options) FROM stdin;
\.

--
-- Name: databases databases_design_id_key; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.databases
    ADD CONSTRAINT databases_design_id_key UNIQUE (design, id);

--
-- Name: databases databases_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.databases
    ADD CONSTRAINT databases_pkey PRIMARY KEY (id);

--
-- Name: databases check_flavor; Type: TRIGGER; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE CONSTRAINT TRIGGER check_flavor AFTER INSERT OR UPDATE ON engine_mysql.databases DEFERRABLE INITIALLY IMMEDIATE FOR EACH ROW EXECUTE FUNCTION engine_mysql.check_flavor();

--
-- Name: databases log_row; Type: TRIGGER; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON engine_mysql.databases FOR EACH ROW EXECUTE FUNCTION cortex.log_row();

--
-- Name: databases databases_design_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.databases
    ADD CONSTRAINT databases_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: databases databases_design_id_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.databases
    ADD CONSTRAINT databases_design_id_fkey FOREIGN KEY (design, id) REFERENCES cortex.namespaces(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: databases; Type: ROW SECURITY; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE engine_mysql.databases ENABLE ROW LEVEL SECURITY;

--
-- Name: databases everyone; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY everyone ON engine_mysql.databases TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

--
-- Name: databases own_engine; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY own_engine ON engine_mysql.databases USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

--
-- Name: TABLE databases; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT SELECT ON TABLE engine_mysql.databases TO cortex_service;
GRANT SELECT ON TABLE engine_mysql.databases TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.databases TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.databases TO engine_mysql_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.databases TO cortex_owner;

