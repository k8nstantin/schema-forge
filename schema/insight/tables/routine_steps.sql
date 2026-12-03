--
-- Name: routine_steps; Type: TABLE; Schema: insight; Owner: insight_owner
--

CREATE TABLE insight.routine_steps (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    object uuid NOT NULL,
    "position" integer NOT NULL,
    parent uuid,
    branch text,
    statement text NOT NULL,
    line integer NOT NULL,
    on_table uuid,
    uses_index uuid,
    scans boolean,
    calls uuid,
    on_error boolean DEFAULT false NOT NULL,
    CONSTRAINT routine_steps_branch_check CHECK ((length(branch) >= 1)),
    CONSTRAINT routine_steps_check CHECK (((parent IS NULL) = (branch IS NULL))),
    CONSTRAINT routine_steps_check1 CHECK ((NOT (scans AND (uses_index IS NOT NULL)))),
    CONSTRAINT routine_steps_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT routine_steps_line_check CHECK ((line >= 1)),
    CONSTRAINT routine_steps_position_check CHECK (("position" >= 1)),
    CONSTRAINT routine_steps_statement_check CHECK ((length(statement) >= 1))
);


ALTER TABLE insight.routine_steps OWNER TO insight_owner;

--
-- Name: TABLE routine_steps; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON TABLE insight.routine_steps IS 'a step of a routine''s body, read from the body, in order: its statement, the branch it is in, the table it reads or writes, the index it can use or the scan it makes, the routine it calls, and whether it runs on an error';

--
-- Name: COLUMN routine_steps.id; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON COLUMN insight.routine_steps.id IS 'a UUIDv7 made with its row';

--
-- Name: COLUMN routine_steps.design; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON COLUMN insight.routine_steps.design IS 'the design';

--
-- Name: COLUMN routine_steps.object; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON COLUMN insight.routine_steps.object IS 'the routine (a procedure, a function, a trigger''s or an event''s body)';

--
-- Name: COLUMN routine_steps."position"; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON COLUMN insight.routine_steps."position" IS 'its place in the body: 1 first';

--
-- Name: COLUMN routine_steps.parent; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON COLUMN insight.routine_steps.parent IS 'the step whose branch it is in; NULL at the top';

--
-- Name: COLUMN routine_steps.branch; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON COLUMN insight.routine_steps.branch IS 'the branch''s condition, as written (RequestID = 6; else); NULL at the top';

--
-- Name: COLUMN routine_steps.statement; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON COLUMN insight.routine_steps.statement IS 'its statement, as written';

--
-- Name: COLUMN routine_steps.line; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON COLUMN insight.routine_steps.line IS 'the line of the body it starts on';

--
-- Name: COLUMN routine_steps.on_table; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON COLUMN insight.routine_steps.on_table IS 'the table it reads or writes; NULL for none, or a name not in the design';

--
-- Name: COLUMN routine_steps.uses_index; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON COLUMN insight.routine_steps.uses_index IS 'the index its condition can use; NULL where none can';

--
-- Name: COLUMN routine_steps.scans; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON COLUMN insight.routine_steps.scans IS 'true when it reads a table with no index its condition can use; NULL where it reads no table';

--
-- Name: COLUMN routine_steps.calls; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON COLUMN insight.routine_steps.calls IS 'the routine it calls; NULL for none';

--
-- Name: COLUMN routine_steps.on_error; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON COLUMN insight.routine_steps.on_error IS 'true for a step that runs on an error (a handler''s)';

--
-- Data for Name: routine_steps; Type: TABLE DATA; Schema: insight; Owner: insight_owner
--

COPY insight.routine_steps (id, design, object, "position", parent, branch, statement, line, on_table, uses_index, scans, calls, on_error) FROM stdin;
\.

--
-- Name: routine_steps routine_steps_design_id_key; Type: CONSTRAINT; Schema: insight; Owner: insight_owner
--

ALTER TABLE ONLY insight.routine_steps
    ADD CONSTRAINT routine_steps_design_id_key UNIQUE (design, id);

--
-- Name: routine_steps routine_steps_design_object_position_key; Type: CONSTRAINT; Schema: insight; Owner: insight_owner
--

ALTER TABLE ONLY insight.routine_steps
    ADD CONSTRAINT routine_steps_design_object_position_key UNIQUE (design, object, "position");

--
-- Name: routine_steps routine_steps_pkey; Type: CONSTRAINT; Schema: insight; Owner: insight_owner
--

ALTER TABLE ONLY insight.routine_steps
    ADD CONSTRAINT routine_steps_pkey PRIMARY KEY (id);

--
-- Name: routine_steps routine_steps_design_calls_fkey; Type: FK CONSTRAINT; Schema: insight; Owner: insight_owner
--

ALTER TABLE ONLY insight.routine_steps
    ADD CONSTRAINT routine_steps_design_calls_fkey FOREIGN KEY (design, calls) REFERENCES cortex.objects(design, id) ON DELETE SET NULL (calls) DEFERRABLE INITIALLY DEFERRED;

--
-- Name: routine_steps routine_steps_design_fkey; Type: FK CONSTRAINT; Schema: insight; Owner: insight_owner
--

ALTER TABLE ONLY insight.routine_steps
    ADD CONSTRAINT routine_steps_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: routine_steps routine_steps_design_object_fkey; Type: FK CONSTRAINT; Schema: insight; Owner: insight_owner
--

ALTER TABLE ONLY insight.routine_steps
    ADD CONSTRAINT routine_steps_design_object_fkey FOREIGN KEY (design, object) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: routine_steps routine_steps_design_on_table_fkey; Type: FK CONSTRAINT; Schema: insight; Owner: insight_owner
--

ALTER TABLE ONLY insight.routine_steps
    ADD CONSTRAINT routine_steps_design_on_table_fkey FOREIGN KEY (design, on_table) REFERENCES cortex.objects(design, id) ON DELETE SET NULL (on_table) DEFERRABLE INITIALLY DEFERRED;

--
-- Name: routine_steps routine_steps_design_parent_fkey; Type: FK CONSTRAINT; Schema: insight; Owner: insight_owner
--

ALTER TABLE ONLY insight.routine_steps
    ADD CONSTRAINT routine_steps_design_parent_fkey FOREIGN KEY (design, parent) REFERENCES insight.routine_steps(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: routine_steps routine_steps_design_uses_index_fkey; Type: FK CONSTRAINT; Schema: insight; Owner: insight_owner
--

ALTER TABLE ONLY insight.routine_steps
    ADD CONSTRAINT routine_steps_design_uses_index_fkey FOREIGN KEY (design, uses_index) REFERENCES cortex.indexes(design, id) ON DELETE SET NULL (uses_index) DEFERRABLE INITIALLY DEFERRED;

--
-- Name: routine_steps everyone; Type: POLICY; Schema: insight; Owner: insight_owner
--

CREATE POLICY everyone ON insight.routine_steps TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

--
-- Name: routine_steps own_engine; Type: POLICY; Schema: insight; Owner: insight_owner
--

CREATE POLICY own_engine ON insight.routine_steps USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

--
-- Name: routine_steps; Type: ROW SECURITY; Schema: insight; Owner: insight_owner
--

ALTER TABLE insight.routine_steps ENABLE ROW LEVEL SECURITY;

--
-- Name: TABLE routine_steps; Type: ACL; Schema: insight; Owner: insight_owner
--

GRANT SELECT ON TABLE insight.routine_steps TO cortex_service;
GRANT SELECT ON TABLE insight.routine_steps TO cortex_agent;
GRANT SELECT ON TABLE insight.routine_steps TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE insight.routine_steps TO insight_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE insight.routine_steps TO cortex_owner;

