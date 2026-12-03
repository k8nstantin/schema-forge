--
-- Name: k_builtin_routines_at; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.k_builtin_routines_at (
    id uuid DEFAULT uuidv7() NOT NULL,
    subject uuid NOT NULL,
    build uuid NOT NULL,
    state text NOT NULL,
    written_by uuid NOT NULL,
    harvest uuid,
    passage uuid,
    superseded_by uuid,
    routine_type text,
    returns text,
    security text,
    definer text,
    data_access text,
    deterministic boolean,
    CONSTRAINT k_builtin_routines_at_check CHECK (((state <> 'documented'::text) OR (passage IS NOT NULL))),
    CONSTRAINT k_builtin_routines_at_check1 CHECK (((state <> ALL (ARRAY['proven'::text, 'absent'::text])) OR (harvest IS NOT NULL))),
    CONSTRAINT k_builtin_routines_at_check2 CHECK (((state <> 'contradicted'::text) OR ((passage IS NOT NULL) AND (harvest IS NOT NULL)))),
    CONSTRAINT k_builtin_routines_at_check3 CHECK (((state = 'absent'::text) = (routine_type IS NULL))),
    CONSTRAINT k_builtin_routines_at_check4 CHECK (((state <> 'absent'::text) OR (num_nonnulls(returns, security, definer, data_access, deterministic) = 0))),
    CONSTRAINT k_builtin_routines_at_check5 CHECK ((superseded_by IS DISTINCT FROM id)),
    CONSTRAINT k_builtin_routines_at_data_access_check CHECK ((data_access = ANY (ARRAY['CONTAINS SQL'::text, 'NO SQL'::text, 'READS SQL DATA'::text, 'MODIFIES SQL DATA'::text]))),
    CONSTRAINT k_builtin_routines_at_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT k_builtin_routines_at_routine_type_check CHECK ((routine_type = ANY (ARRAY['PROCEDURE'::text, 'FUNCTION'::text]))),
    CONSTRAINT k_builtin_routines_at_security_check CHECK ((security = ANY (ARRAY['DEFINER'::text, 'INVOKER'::text]))),
    CONSTRAINT k_builtin_routines_at_state_check CHECK ((state = ANY (ARRAY['proven'::text, 'documented'::text, 'contradicted'::text, 'absent'::text])))
);


ALTER TABLE engine_mysql.k_builtin_routines_at OWNER TO engine_mysql_owner;

--
-- Name: TABLE k_builtin_routines_at; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.k_builtin_routines_at IS 'a procedure or function a fresh server of one build ships in sys or mysql, named schema.routine';

--
-- Name: COLUMN k_builtin_routines_at.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_builtin_routines_at.id IS 'a UUIDv7 made with its row';

--
-- Name: COLUMN k_builtin_routines_at.subject; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_builtin_routines_at.subject IS 'the subject it is a fact of (knowledge.subjects)';

--
-- Name: COLUMN k_builtin_routines_at.build; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_builtin_routines_at.build IS 'the build it is a fact of';

--
-- Name: COLUMN k_builtin_routines_at.state; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_builtin_routines_at.state IS 'proven: the build''s own server said so; documented: only a document says so; contradicted: a document says otherwise, the server''s value kept here; absent: a complete harvest of the build does not list it';

--
-- Name: COLUMN k_builtin_routines_at.written_by; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_builtin_routines_at.written_by IS 'the refresher''s stage run that wrote it';

--
-- Name: COLUMN k_builtin_routines_at.harvest; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_builtin_routines_at.harvest IS 'the harvest that listed it, or, when absent, the complete harvest that did not';

--
-- Name: COLUMN k_builtin_routines_at.passage; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_builtin_routines_at.passage IS 'the passage that documents it, or contradicts the server';

--
-- Name: COLUMN k_builtin_routines_at.superseded_by; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_builtin_routines_at.superseded_by IS 'the newer row that replaces it; NULL for the fact in force';

--
-- Name: COLUMN k_builtin_routines_at.routine_type; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_builtin_routines_at.routine_type IS 'PROCEDURE or FUNCTION';

--
-- Name: COLUMN k_builtin_routines_at.returns; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_builtin_routines_at.returns IS 'a function''s return type as the build gives it (DTD_IDENTIFIER); NULL for a procedure';

--
-- Name: COLUMN k_builtin_routines_at.security; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_builtin_routines_at.security IS 'SQL SECURITY: DEFINER or INVOKER';

--
-- Name: COLUMN k_builtin_routines_at.definer; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_builtin_routines_at.definer IS 'its DEFINER as the build ships it (mysql.sys@localhost)';

--
-- Name: COLUMN k_builtin_routines_at.data_access; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_builtin_routines_at.data_access IS 'its SQL data access as declared: CONTAINS SQL, NO SQL, READS SQL DATA or MODIFIES SQL DATA';

--
-- Name: COLUMN k_builtin_routines_at.deterministic; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_builtin_routines_at.deterministic IS 'true when declared DETERMINISTIC';

--
-- Data for Name: k_builtin_routines_at; Type: TABLE DATA; Schema: engine_mysql; Owner: engine_mysql_owner
--

COPY engine_mysql.k_builtin_routines_at (id, subject, build, state, written_by, harvest, passage, superseded_by, routine_type, returns, security, definer, data_access, deterministic) FROM stdin;
\.

--
-- Name: k_builtin_routines_at k_builtin_routines_at_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_builtin_routines_at
    ADD CONSTRAINT k_builtin_routines_at_pkey PRIMARY KEY (id);

--
-- Name: k_builtin_routines_at_in_force; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE UNIQUE INDEX k_builtin_routines_at_in_force ON engine_mysql.k_builtin_routines_at USING btree (subject, build) WHERE (superseded_by IS NULL);

--
-- Name: k_builtin_routines_at k_builtin_routines_at_build_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_builtin_routines_at
    ADD CONSTRAINT k_builtin_routines_at_build_fkey FOREIGN KEY (build) REFERENCES knowledge.builds(id);

--
-- Name: k_builtin_routines_at k_builtin_routines_at_harvest_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_builtin_routines_at
    ADD CONSTRAINT k_builtin_routines_at_harvest_fkey FOREIGN KEY (harvest) REFERENCES knowledge.harvests(id);

--
-- Name: k_builtin_routines_at k_builtin_routines_at_passage_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_builtin_routines_at
    ADD CONSTRAINT k_builtin_routines_at_passage_fkey FOREIGN KEY (passage) REFERENCES knowledge.passages(id);

--
-- Name: k_builtin_routines_at k_builtin_routines_at_subject_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_builtin_routines_at
    ADD CONSTRAINT k_builtin_routines_at_subject_fkey FOREIGN KEY (subject) REFERENCES knowledge.subjects(id);

--
-- Name: k_builtin_routines_at k_builtin_routines_at_superseded_by_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_builtin_routines_at
    ADD CONSTRAINT k_builtin_routines_at_superseded_by_fkey FOREIGN KEY (superseded_by) REFERENCES engine_mysql.k_builtin_routines_at(id) DEFERRABLE INITIALLY DEFERRED;

--
-- Name: k_builtin_routines_at k_builtin_routines_at_written_by_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_builtin_routines_at
    ADD CONSTRAINT k_builtin_routines_at_written_by_fkey FOREIGN KEY (written_by) REFERENCES knowledge.stage_runs(id);

--
-- Name: TABLE k_builtin_routines_at; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT SELECT ON TABLE engine_mysql.k_builtin_routines_at TO cortex_service;
GRANT SELECT ON TABLE engine_mysql.k_builtin_routines_at TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.k_builtin_routines_at TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.k_builtin_routines_at TO engine_mysql_service;
GRANT INSERT,DELETE,UPDATE ON TABLE engine_mysql.k_builtin_routines_at TO cortex_owner;
GRANT SELECT,REFERENCES ON TABLE engine_mysql.k_builtin_routines_at TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_builtin_routines_at TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_builtin_routines_at TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_builtin_routines_at TO knowledge_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_builtin_routines_at TO knowledge_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_builtin_routines_at TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_builtin_routines_at TO ui_service;
RESET SESSION AUTHORIZATION;

