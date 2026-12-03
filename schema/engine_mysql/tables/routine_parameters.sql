--
-- Name: routine_parameters; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.routine_parameters (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    routine uuid NOT NULL,
    "position" integer NOT NULL,
    mode text,
    name text NOT NULL,
    type text NOT NULL,
    CONSTRAINT routine_parameters_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT routine_parameters_mode_check CHECK ((mode = ANY (ARRAY['IN'::text, 'OUT'::text, 'INOUT'::text]))),
    CONSTRAINT routine_parameters_name_check CHECK ((length(name) >= 1)),
    CONSTRAINT routine_parameters_position_check CHECK (("position" >= 1)),
    CONSTRAINT routine_parameters_type_check CHECK ((length(type) >= 1))
);


ALTER TABLE engine_mysql.routine_parameters OWNER TO engine_mysql_owner;

--
-- Name: TABLE routine_parameters; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.routine_parameters IS 'the parameters of a procedure or function, in order, each as written.';

--
-- Name: COLUMN routine_parameters.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.routine_parameters.id IS 'a UUIDv7 made with its row';

--
-- Name: COLUMN routine_parameters.design; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.routine_parameters.design IS 'the design';

--
-- Name: COLUMN routine_parameters.routine; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.routine_parameters.routine IS 'the routine';

--
-- Name: COLUMN routine_parameters."position"; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.routine_parameters."position" IS 'its place: 1 first';

--
-- Name: COLUMN routine_parameters.mode; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.routine_parameters.mode IS 'IN, OUT or INOUT, for a procedure''s; NULL for a function''s';

--
-- Name: COLUMN routine_parameters.name; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.routine_parameters.name IS 'as written';

--
-- Name: COLUMN routine_parameters.type; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.routine_parameters.type IS 'its type as PARAMETERS.DTD_IDENTIFIER gives it (varchar(64)); the routine''s parameter list as written is engine_mysql.routines.parameter_list';

--
-- Data for Name: routine_parameters; Type: TABLE DATA; Schema: engine_mysql; Owner: engine_mysql_owner
--

COPY engine_mysql.routine_parameters (id, design, routine, "position", mode, name, type) FROM stdin;
\.

--
-- Name: routine_parameters routine_parameters_design_id_key; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.routine_parameters
    ADD CONSTRAINT routine_parameters_design_id_key UNIQUE (design, id);

--
-- Name: routine_parameters routine_parameters_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.routine_parameters
    ADD CONSTRAINT routine_parameters_pkey PRIMARY KEY (id);

--
-- Name: routine_parameters routine_parameters_routine_position_key; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.routine_parameters
    ADD CONSTRAINT routine_parameters_routine_position_key UNIQUE (routine, "position") DEFERRABLE INITIALLY DEFERRED;

--
-- Name: routine_parameters_routine; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX routine_parameters_routine ON engine_mysql.routine_parameters USING btree (design, routine);

--
-- Name: routine_parameters log_row; Type: TRIGGER; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON engine_mysql.routine_parameters FOR EACH ROW EXECUTE FUNCTION cortex.log_row();

--
-- Name: routine_parameters routine_parameters_design_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.routine_parameters
    ADD CONSTRAINT routine_parameters_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: routine_parameters routine_parameters_design_routine_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.routine_parameters
    ADD CONSTRAINT routine_parameters_design_routine_fkey FOREIGN KEY (design, routine) REFERENCES engine_mysql.routines(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: routine_parameters everyone; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY everyone ON engine_mysql.routine_parameters TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

--
-- Name: routine_parameters own_engine; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY own_engine ON engine_mysql.routine_parameters USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

--
-- Name: routine_parameters; Type: ROW SECURITY; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE engine_mysql.routine_parameters ENABLE ROW LEVEL SECURITY;

--
-- Name: TABLE routine_parameters; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT SELECT ON TABLE engine_mysql.routine_parameters TO cortex_service;
GRANT SELECT ON TABLE engine_mysql.routine_parameters TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.routine_parameters TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.routine_parameters TO engine_mysql_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.routine_parameters TO cortex_owner;

