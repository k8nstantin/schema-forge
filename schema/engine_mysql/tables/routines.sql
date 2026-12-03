--
-- Name: routines; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.routines (
    id uuid NOT NULL,
    design uuid NOT NULL,
    parameter_list text DEFAULT ''::text NOT NULL,
    returns text,
    deterministic boolean DEFAULT false NOT NULL,
    data_access text DEFAULT 'CONTAINS SQL'::text NOT NULL,
    security text DEFAULT 'DEFINER'::text NOT NULL,
    definer text NOT NULL,
    language text DEFAULT 'SQL'::text NOT NULL,
    body text NOT NULL,
    sql_mode text NOT NULL,
    character_set_client text NOT NULL,
    collation_connection text NOT NULL,
    database_collation text NOT NULL,
    flavor_options jsonb DEFAULT '{}'::jsonb NOT NULL,
    CONSTRAINT routines_data_access_check CHECK ((data_access = ANY (ARRAY['CONTAINS SQL'::text, 'NO SQL'::text, 'READS SQL DATA'::text, 'MODIFIES SQL DATA'::text]))),
    CONSTRAINT routines_flavor_options_check CHECK ((jsonb_typeof(flavor_options) = 'object'::text)),
    CONSTRAINT routines_language_check CHECK ((language = ANY (ARRAY['SQL'::text, 'JAVASCRIPT'::text]))),
    CONSTRAINT routines_security_check CHECK ((security = ANY (ARRAY['DEFINER'::text, 'INVOKER'::text])))
);


ALTER TABLE engine_mysql.routines OWNER TO engine_mysql_owner;

--
-- Name: TABLE routines; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.routines IS 'a stored procedure or function (its kind is the cortex object''s): what it returns, how it runs, its body exactly as the server holds it, and the context it was made in; its parameters are engine_mysql.routine_parameters, the libraries it uses its cortex dependencies.';

--
-- Name: COLUMN routines.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.routines.id IS 'its cortex object';

--
-- Name: COLUMN routines.design; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.routines.design IS 'the design';

--
-- Name: COLUMN routines.parameter_list; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.routines.parameter_list IS 'its parameter list exactly as written, between the parentheses: MySQL keeps it as typed (its parameters, parsed, are engine_mysql.routine_parameters)';

--
-- Name: COLUMN routines.returns; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.routines.returns IS 'a function''s RETURNS type, as written; NULL for a procedure';

--
-- Name: COLUMN routines.deterministic; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.routines.deterministic IS 'DETERMINISTIC';

--
-- Name: COLUMN routines.data_access; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.routines.data_access IS 'what it does with data';

--
-- Name: COLUMN routines.security; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.routines.security IS 'SQL SECURITY';

--
-- Name: COLUMN routines.definer; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.routines.definer IS 'DEFINER, as written (`app`@`%`)';

--
-- Name: COLUMN routines.language; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.routines.language IS 'LANGUAGE (JAVASCRIPT, 9.7)';

--
-- Name: COLUMN routines.body; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.routines.body IS 'its body, exactly as SHOW CREATE writes it';

--
-- Name: COLUMN routines.sql_mode; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.routines.sql_mode IS 'the SQL mode it was made under';

--
-- Name: COLUMN routines.character_set_client; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.routines.character_set_client IS 'the client character set it was made with';

--
-- Name: COLUMN routines.collation_connection; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.routines.collation_connection IS 'the connection collation it was made with';

--
-- Name: COLUMN routines.database_collation; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.routines.database_collation IS 'its database''s collation when it was made';

--
-- Name: COLUMN routines.flavor_options; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.routines.flavor_options IS 'what only its flavor says of it, by the keys its flavor declares';

--
-- Data for Name: routines; Type: TABLE DATA; Schema: engine_mysql; Owner: engine_mysql_owner
--

COPY engine_mysql.routines (id, design, parameter_list, returns, deterministic, data_access, security, definer, language, body, sql_mode, character_set_client, collation_connection, database_collation, flavor_options) FROM stdin;
\.

--
-- Name: routines routines_design_id_key; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.routines
    ADD CONSTRAINT routines_design_id_key UNIQUE (design, id);

--
-- Name: routines routines_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.routines
    ADD CONSTRAINT routines_pkey PRIMARY KEY (id);

--
-- Name: routines check_flavor; Type: TRIGGER; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE CONSTRAINT TRIGGER check_flavor AFTER INSERT OR UPDATE ON engine_mysql.routines DEFERRABLE INITIALLY IMMEDIATE FOR EACH ROW EXECUTE FUNCTION engine_mysql.check_flavor();

--
-- Name: routines log_row; Type: TRIGGER; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON engine_mysql.routines FOR EACH ROW EXECUTE FUNCTION cortex.log_row();

--
-- Name: routines routines_design_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.routines
    ADD CONSTRAINT routines_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: routines routines_design_id_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.routines
    ADD CONSTRAINT routines_design_id_fkey FOREIGN KEY (design, id) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: routines everyone; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY everyone ON engine_mysql.routines TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

--
-- Name: routines own_engine; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY own_engine ON engine_mysql.routines USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

--
-- Name: routines; Type: ROW SECURITY; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE engine_mysql.routines ENABLE ROW LEVEL SECURITY;

--
-- Name: TABLE routines; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT SELECT ON TABLE engine_mysql.routines TO cortex_service;
GRANT SELECT ON TABLE engine_mysql.routines TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.routines TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.routines TO engine_mysql_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.routines TO cortex_owner;

