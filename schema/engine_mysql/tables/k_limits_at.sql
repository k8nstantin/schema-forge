--
-- Name: k_limits_at; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.k_limits_at (
    id uuid DEFAULT uuidv7() NOT NULL,
    subject uuid NOT NULL,
    build uuid NOT NULL,
    state text NOT NULL,
    written_by uuid NOT NULL,
    harvest uuid,
    passage uuid,
    superseded_by uuid,
    value bigint,
    unit text,
    at_limit_run uuid,
    past_limit_run uuid,
    CONSTRAINT k_limits_at_check CHECK (((state <> 'documented'::text) OR (passage IS NOT NULL))),
    CONSTRAINT k_limits_at_check1 CHECK (((state <> 'proven'::text) OR ((at_limit_run IS NOT NULL) AND (past_limit_run IS NOT NULL)))),
    CONSTRAINT k_limits_at_check2 CHECK (((state <> 'absent'::text) OR (harvest IS NOT NULL))),
    CONSTRAINT k_limits_at_check3 CHECK (((state <> 'contradicted'::text) OR ((passage IS NOT NULL) AND (at_limit_run IS NOT NULL)))),
    CONSTRAINT k_limits_at_check4 CHECK (((state = 'absent'::text) = (value IS NULL))),
    CONSTRAINT k_limits_at_check5 CHECK (((value IS NULL) = (unit IS NULL))),
    CONSTRAINT k_limits_at_check6 CHECK ((superseded_by IS DISTINCT FROM id)),
    CONSTRAINT k_limits_at_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT k_limits_at_state_check CHECK ((state = ANY (ARRAY['proven'::text, 'documented'::text, 'contradicted'::text, 'absent'::text]))),
    CONSTRAINT k_limits_at_unit_check CHECK ((unit = ANY (ARRAY['characters'::text, 'bytes'::text, 'columns'::text, 'indexes'::text, 'parts'::text, 'levels'::text, 'items'::text]))),
    CONSTRAINT k_limits_at_value_check CHECK ((value >= 0))
);


ALTER TABLE engine_mysql.k_limits_at OWNER TO engine_mysql_owner;

--
-- Name: TABLE k_limits_at; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.k_limits_at IS 'a hard limit as of one build, with its value and unit, proven by a probe at it and one past it, or documented';

--
-- Name: COLUMN k_limits_at.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_limits_at.id IS 'a UUIDv7 made with its row';

--
-- Name: COLUMN k_limits_at.subject; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_limits_at.subject IS 'the subject it is a fact of (knowledge.subjects)';

--
-- Name: COLUMN k_limits_at.build; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_limits_at.build IS 'the build it is a fact of';

--
-- Name: COLUMN k_limits_at.state; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_limits_at.state IS 'proven: the build''s own server said so; documented: only a document says so; contradicted: a document says otherwise, the server''s value kept here; absent: a complete harvest of the build does not list it';

--
-- Name: COLUMN k_limits_at.written_by; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_limits_at.written_by IS 'the refresher''s stage run that wrote it';

--
-- Name: COLUMN k_limits_at.harvest; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_limits_at.harvest IS 'the harvest that listed it, or, when absent, the complete harvest that did not';

--
-- Name: COLUMN k_limits_at.passage; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_limits_at.passage IS 'the passage that documents it, or contradicts the server';

--
-- Name: COLUMN k_limits_at.superseded_by; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_limits_at.superseded_by IS 'the newer row that replaces it; NULL for the fact in force';

--
-- Name: COLUMN k_limits_at.value; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_limits_at.value IS 'the limit''s value on the build';

--
-- Name: COLUMN k_limits_at.unit; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_limits_at.unit IS 'what it counts';

--
-- Name: COLUMN k_limits_at.at_limit_run; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_limits_at.at_limit_run IS 'the probe run at the limit, which the server accepts';

--
-- Name: COLUMN k_limits_at.past_limit_run; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_limits_at.past_limit_run IS 'the probe run one past it, which the server refuses: together the proof of the limit';

--
-- Data for Name: k_limits_at; Type: TABLE DATA; Schema: engine_mysql; Owner: engine_mysql_owner
--

COPY engine_mysql.k_limits_at (id, subject, build, state, written_by, harvest, passage, superseded_by, value, unit, at_limit_run, past_limit_run) FROM stdin;
\.

--
-- Name: k_limits_at k_limits_at_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_limits_at
    ADD CONSTRAINT k_limits_at_pkey PRIMARY KEY (id);

--
-- Name: k_limits_at_in_force; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE UNIQUE INDEX k_limits_at_in_force ON engine_mysql.k_limits_at USING btree (subject, build) WHERE (superseded_by IS NULL);

--
-- Name: k_limits_at k_limits_at_at_limit_run_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_limits_at
    ADD CONSTRAINT k_limits_at_at_limit_run_fkey FOREIGN KEY (at_limit_run) REFERENCES knowledge.probe_runs(id);

--
-- Name: k_limits_at k_limits_at_build_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_limits_at
    ADD CONSTRAINT k_limits_at_build_fkey FOREIGN KEY (build) REFERENCES knowledge.builds(id);

--
-- Name: k_limits_at k_limits_at_harvest_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_limits_at
    ADD CONSTRAINT k_limits_at_harvest_fkey FOREIGN KEY (harvest) REFERENCES knowledge.harvests(id);

--
-- Name: k_limits_at k_limits_at_passage_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_limits_at
    ADD CONSTRAINT k_limits_at_passage_fkey FOREIGN KEY (passage) REFERENCES knowledge.passages(id);

--
-- Name: k_limits_at k_limits_at_past_limit_run_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_limits_at
    ADD CONSTRAINT k_limits_at_past_limit_run_fkey FOREIGN KEY (past_limit_run) REFERENCES knowledge.probe_runs(id);

--
-- Name: k_limits_at k_limits_at_subject_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_limits_at
    ADD CONSTRAINT k_limits_at_subject_fkey FOREIGN KEY (subject) REFERENCES knowledge.subjects(id);

--
-- Name: k_limits_at k_limits_at_superseded_by_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_limits_at
    ADD CONSTRAINT k_limits_at_superseded_by_fkey FOREIGN KEY (superseded_by) REFERENCES engine_mysql.k_limits_at(id) DEFERRABLE INITIALLY DEFERRED;

--
-- Name: k_limits_at k_limits_at_written_by_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_limits_at
    ADD CONSTRAINT k_limits_at_written_by_fkey FOREIGN KEY (written_by) REFERENCES knowledge.stage_runs(id);

--
-- Name: TABLE k_limits_at; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT SELECT ON TABLE engine_mysql.k_limits_at TO cortex_service;
GRANT SELECT ON TABLE engine_mysql.k_limits_at TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.k_limits_at TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.k_limits_at TO engine_mysql_service;
GRANT INSERT,DELETE,UPDATE ON TABLE engine_mysql.k_limits_at TO cortex_owner;
GRANT SELECT,REFERENCES ON TABLE engine_mysql.k_limits_at TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_limits_at TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_limits_at TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_limits_at TO knowledge_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_limits_at TO knowledge_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_limits_at TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_limits_at TO ui_service;
RESET SESSION AUTHORIZATION;

