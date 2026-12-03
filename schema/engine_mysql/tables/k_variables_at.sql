--
-- Name: k_variables_at; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.k_variables_at (
    id uuid DEFAULT uuidv7() NOT NULL,
    subject uuid NOT NULL,
    build uuid NOT NULL,
    state text NOT NULL,
    written_by uuid NOT NULL,
    harvest uuid,
    passage uuid,
    superseded_by uuid,
    default_global text,
    default_session text,
    per_server boolean,
    scope text,
    min_value text,
    max_value text,
    value_source text,
    set_global_run uuid,
    set_session_run uuid,
    persist_only_run uuid,
    deprecated boolean,
    deprecation_run uuid,
    data_type text,
    documentation text,
    CONSTRAINT k_variables_at_check CHECK (((state <> 'documented'::text) OR (passage IS NOT NULL))),
    CONSTRAINT k_variables_at_check1 CHECK (((state <> ALL (ARRAY['proven'::text, 'absent'::text])) OR (harvest IS NOT NULL))),
    CONSTRAINT k_variables_at_check2 CHECK (((state <> 'contradicted'::text) OR ((passage IS NOT NULL) AND (harvest IS NOT NULL)))),
    CONSTRAINT k_variables_at_check3 CHECK (((state <> 'absent'::text) OR (num_nonnulls(default_global, default_session, scope, set_global_run, set_session_run, persist_only_run, deprecated, deprecation_run, data_type, documentation) = 0))),
    CONSTRAINT k_variables_at_check4 CHECK (((deprecation_run IS NULL) OR (deprecated IS NOT NULL))),
    CONSTRAINT k_variables_at_check5 CHECK (((state = 'absent'::text) OR (scope IS NOT NULL))),
    CONSTRAINT k_variables_at_check6 CHECK ((superseded_by IS DISTINCT FROM id)),
    CONSTRAINT k_variables_at_data_type_check CHECK ((data_type = ANY (ARRAY['Integer'::text, 'Numeric'::text, 'String'::text, 'Enumeration'::text, 'Boolean'::text, 'Set'::text]))),
    CONSTRAINT k_variables_at_documentation_check CHECK ((length(documentation) >= 1)),
    CONSTRAINT k_variables_at_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT k_variables_at_scope_check CHECK ((scope = ANY (ARRAY['global'::text, 'session'::text, 'both'::text, 'unknown'::text]))),
    CONSTRAINT k_variables_at_state_check CHECK ((state = ANY (ARRAY['proven'::text, 'documented'::text, 'contradicted'::text, 'absent'::text]))),
    CONSTRAINT k_variables_at_value_source_check CHECK ((length(value_source) >= 1))
);


ALTER TABLE engine_mysql.k_variables_at OWNER TO engine_mysql_owner;

--
-- Name: TABLE k_variables_at; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.k_variables_at IS 'a system variable as of one build: its defaults, scope, range, where its value comes from, and the probe runs that proved whether it changes while the server runs';

--
-- Name: COLUMN k_variables_at.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_variables_at.id IS 'a UUIDv7 made with its row';

--
-- Name: COLUMN k_variables_at.subject; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_variables_at.subject IS 'the system variable (knowledge.subjects)';

--
-- Name: COLUMN k_variables_at.build; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_variables_at.build IS 'the build it is a fact of';

--
-- Name: COLUMN k_variables_at.state; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_variables_at.state IS 'proven: the build''s own server said so; documented: only a document says so; contradicted: a document says otherwise, the server''s value kept here; absent: a complete harvest of the build does not list it';

--
-- Name: COLUMN k_variables_at.written_by; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_variables_at.written_by IS 'the refresher''s stage run that wrote it';

--
-- Name: COLUMN k_variables_at.harvest; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_variables_at.harvest IS 'the harvest that listed it, or, when absent, the complete harvest that did not';

--
-- Name: COLUMN k_variables_at.passage; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_variables_at.passage IS 'the passage that documents it, or contradicts the server';

--
-- Name: COLUMN k_variables_at.superseded_by; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_variables_at.superseded_by IS 'the newer row that replaces it; NULL for the fact in force';

--
-- Name: COLUMN k_variables_at.default_global; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_variables_at.default_global IS 'its global value on a fresh server of the build, exactly as SHOW GLOBAL VARIABLES gives it; NULL for a session-only variable';

--
-- Name: COLUMN k_variables_at.default_session; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_variables_at.default_session IS 'its session value on a fresh server, exactly as SHOW SESSION VARIABLES gives it';

--
-- Name: COLUMN k_variables_at.per_server; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_variables_at.per_server IS 'true when two fresh servers of the build gave different values (the host''s name, the server''s uuid, a file named after it, the time): each server''s own, not a default';

--
-- Name: COLUMN k_variables_at.scope; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_variables_at.scope IS 'global, session or both, by the server''s answers to SET GLOBAL and SET SESSION; unknown where both answer read only and the server cannot tell (5.7)';

--
-- Name: COLUMN k_variables_at.min_value; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_variables_at.min_value IS 'its minimum, from performance_schema.variables_info (8.0 and later); NULL where the server states none';

--
-- Name: COLUMN k_variables_at.max_value; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_variables_at.max_value IS 'its maximum, likewise';

--
-- Name: COLUMN k_variables_at.value_source; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_variables_at.value_source IS 'where its value came from on the fresh server (COMPILED, GLOBAL, COMMAND_LINE...), from performance_schema.variables_info; NULL on 5.7';

--
-- Name: COLUMN k_variables_at.set_global_run; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_variables_at.set_global_run IS 'the probe run of SET GLOBAL to its own value: accepted means it changes while the server runs';

--
-- Name: COLUMN k_variables_at.set_session_run; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_variables_at.set_session_run IS 'the probe run of SET SESSION to its own value';

--
-- Name: COLUMN k_variables_at.persist_only_run; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_variables_at.persist_only_run IS 'for a read-only variable on 8.0 and later, the probe run of SET PERSIST_ONLY to its own value: accepted means it may be set for the next start';

--
-- Name: COLUMN k_variables_at.deprecated; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_variables_at.deprecated IS 'true when setting it makes the build warn it is deprecated (warning 1287); NULL until probed';

--
-- Name: COLUMN k_variables_at.deprecation_run; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_variables_at.deprecation_run IS 'the probe run that set it and read the warnings back';

--
-- Name: COLUMN k_variables_at.data_type; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_variables_at.data_type IS 'its type as the build declares it (performance_schema.variables_metadata.DATA_TYPE, 9.7 and later): Integer, Numeric, String, Enumeration, Boolean or Set; NULL where the build does not say';

--
-- Name: COLUMN k_variables_at.documentation; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_variables_at.documentation IS 'what it does, as the build documents it (variables_metadata.DOCUMENTATION, 9.7 and later); NULL where the build does not say';

--
-- Data for Name: k_variables_at; Type: TABLE DATA; Schema: engine_mysql; Owner: engine_mysql_owner
--

COPY engine_mysql.k_variables_at (id, subject, build, state, written_by, harvest, passage, superseded_by, default_global, default_session, per_server, scope, min_value, max_value, value_source, set_global_run, set_session_run, persist_only_run, deprecated, deprecation_run, data_type, documentation) FROM stdin;
\.

--
-- Name: k_variables_at k_variables_at_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_variables_at
    ADD CONSTRAINT k_variables_at_pkey PRIMARY KEY (id);

--
-- Name: k_variables_at_in_force; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE UNIQUE INDEX k_variables_at_in_force ON engine_mysql.k_variables_at USING btree (subject, build) WHERE (superseded_by IS NULL);

--
-- Name: k_variables_at k_variables_at_build_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_variables_at
    ADD CONSTRAINT k_variables_at_build_fkey FOREIGN KEY (build) REFERENCES knowledge.builds(id);

--
-- Name: k_variables_at k_variables_at_deprecation_run_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_variables_at
    ADD CONSTRAINT k_variables_at_deprecation_run_fkey FOREIGN KEY (deprecation_run) REFERENCES knowledge.probe_runs(id);

--
-- Name: k_variables_at k_variables_at_harvest_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_variables_at
    ADD CONSTRAINT k_variables_at_harvest_fkey FOREIGN KEY (harvest) REFERENCES knowledge.harvests(id);

--
-- Name: k_variables_at k_variables_at_passage_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_variables_at
    ADD CONSTRAINT k_variables_at_passage_fkey FOREIGN KEY (passage) REFERENCES knowledge.passages(id);

--
-- Name: k_variables_at k_variables_at_persist_only_run_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_variables_at
    ADD CONSTRAINT k_variables_at_persist_only_run_fkey FOREIGN KEY (persist_only_run) REFERENCES knowledge.probe_runs(id);

--
-- Name: k_variables_at k_variables_at_set_global_run_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_variables_at
    ADD CONSTRAINT k_variables_at_set_global_run_fkey FOREIGN KEY (set_global_run) REFERENCES knowledge.probe_runs(id);

--
-- Name: k_variables_at k_variables_at_set_session_run_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_variables_at
    ADD CONSTRAINT k_variables_at_set_session_run_fkey FOREIGN KEY (set_session_run) REFERENCES knowledge.probe_runs(id);

--
-- Name: k_variables_at k_variables_at_subject_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_variables_at
    ADD CONSTRAINT k_variables_at_subject_fkey FOREIGN KEY (subject) REFERENCES knowledge.subjects(id);

--
-- Name: k_variables_at k_variables_at_superseded_by_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_variables_at
    ADD CONSTRAINT k_variables_at_superseded_by_fkey FOREIGN KEY (superseded_by) REFERENCES engine_mysql.k_variables_at(id) DEFERRABLE INITIALLY DEFERRED;

--
-- Name: k_variables_at k_variables_at_written_by_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_variables_at
    ADD CONSTRAINT k_variables_at_written_by_fkey FOREIGN KEY (written_by) REFERENCES knowledge.stage_runs(id);

--
-- Name: TABLE k_variables_at; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT SELECT ON TABLE engine_mysql.k_variables_at TO cortex_service;
GRANT SELECT ON TABLE engine_mysql.k_variables_at TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.k_variables_at TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.k_variables_at TO engine_mysql_service;
GRANT INSERT,DELETE,UPDATE ON TABLE engine_mysql.k_variables_at TO cortex_owner;
GRANT SELECT,REFERENCES ON TABLE engine_mysql.k_variables_at TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_variables_at TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_variables_at TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_variables_at TO knowledge_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_variables_at TO knowledge_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_variables_at TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_variables_at TO ui_service;
RESET SESSION AUTHORIZATION;

