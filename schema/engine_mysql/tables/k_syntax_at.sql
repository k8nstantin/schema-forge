--
-- Name: k_syntax_at; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.k_syntax_at (
    id uuid DEFAULT uuidv7() NOT NULL,
    subject uuid NOT NULL,
    build uuid NOT NULL,
    state text NOT NULL,
    written_by uuid NOT NULL,
    harvest uuid,
    passage uuid,
    superseded_by uuid,
    accepted boolean,
    effect text,
    probe_run uuid,
    CONSTRAINT k_syntax_at_accepted_check CHECK ((accepted IS NOT NULL)),
    CONSTRAINT k_syntax_at_check CHECK (((state <> 'documented'::text) OR (passage IS NOT NULL))),
    CONSTRAINT k_syntax_at_check1 CHECK (((state <> 'proven'::text) OR (probe_run IS NOT NULL))),
    CONSTRAINT k_syntax_at_check2 CHECK (((state <> 'contradicted'::text) OR ((passage IS NOT NULL) AND (probe_run IS NOT NULL)))),
    CONSTRAINT k_syntax_at_check3 CHECK (((effect IS NULL) OR accepted)),
    CONSTRAINT k_syntax_at_check4 CHECK ((superseded_by IS DISTINCT FROM id)),
    CONSTRAINT k_syntax_at_effect_check CHECK ((effect = ANY (ARRAY['enforced'::text, 'parsed_ignored'::text, 'read_back_changed'::text, 'as_written'::text]))),
    CONSTRAINT k_syntax_at_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT k_syntax_at_state_check CHECK ((state = ANY (ARRAY['proven'::text, 'documented'::text, 'contradicted'::text, 'absent'::text]))),
    CONSTRAINT k_syntax_at_state_check1 CHECK ((state <> 'absent'::text))
);


ALTER TABLE engine_mysql.k_syntax_at OWNER TO engine_mysql_owner;

--
-- Name: TABLE k_syntax_at; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.k_syntax_at IS 'a statement or clause as of one build, accepted or refused by the build''s own server, and its effect';

--
-- Name: COLUMN k_syntax_at.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_syntax_at.id IS 'a UUIDv7 made with its row';

--
-- Name: COLUMN k_syntax_at.subject; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_syntax_at.subject IS 'the subject it is a fact of (knowledge.subjects)';

--
-- Name: COLUMN k_syntax_at.build; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_syntax_at.build IS 'the build it is a fact of';

--
-- Name: COLUMN k_syntax_at.state; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_syntax_at.state IS 'proven: the build''s own server said so; documented: only a document says so; contradicted: a document says otherwise, the server''s value kept here; absent: a complete harvest of the build does not list it';

--
-- Name: COLUMN k_syntax_at.written_by; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_syntax_at.written_by IS 'the refresher''s stage run that wrote it';

--
-- Name: COLUMN k_syntax_at.harvest; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_syntax_at.harvest IS 'the harvest that listed it, or, when absent, the complete harvest that did not';

--
-- Name: COLUMN k_syntax_at.passage; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_syntax_at.passage IS 'the passage that documents it, or contradicts the server';

--
-- Name: COLUMN k_syntax_at.superseded_by; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_syntax_at.superseded_by IS 'the newer row that replaces it; NULL for the fact in force';

--
-- Name: COLUMN k_syntax_at.accepted; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_syntax_at.accepted IS 'true when the build''s server accepts it; false when it refuses it (a refusal is a fact too, so syntax is never absent)';

--
-- Name: COLUMN k_syntax_at.effect; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_syntax_at.effect IS 'for one accepted: enforced; parsed and ignored (a CHECK constraint before 8.0.16); read back changed; read back as written';

--
-- Name: COLUMN k_syntax_at.probe_run; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_syntax_at.probe_run IS 'the probe run that sent it and read the result back';

--
-- Data for Name: k_syntax_at; Type: TABLE DATA; Schema: engine_mysql; Owner: engine_mysql_owner
--

COPY engine_mysql.k_syntax_at (id, subject, build, state, written_by, harvest, passage, superseded_by, accepted, effect, probe_run) FROM stdin;
\.

--
-- Name: k_syntax_at k_syntax_at_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_syntax_at
    ADD CONSTRAINT k_syntax_at_pkey PRIMARY KEY (id);

--
-- Name: k_syntax_at_in_force; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE UNIQUE INDEX k_syntax_at_in_force ON engine_mysql.k_syntax_at USING btree (subject, build) WHERE (superseded_by IS NULL);

--
-- Name: k_syntax_at k_syntax_at_build_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_syntax_at
    ADD CONSTRAINT k_syntax_at_build_fkey FOREIGN KEY (build) REFERENCES knowledge.builds(id);

--
-- Name: k_syntax_at k_syntax_at_harvest_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_syntax_at
    ADD CONSTRAINT k_syntax_at_harvest_fkey FOREIGN KEY (harvest) REFERENCES knowledge.harvests(id);

--
-- Name: k_syntax_at k_syntax_at_passage_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_syntax_at
    ADD CONSTRAINT k_syntax_at_passage_fkey FOREIGN KEY (passage) REFERENCES knowledge.passages(id);

--
-- Name: k_syntax_at k_syntax_at_probe_run_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_syntax_at
    ADD CONSTRAINT k_syntax_at_probe_run_fkey FOREIGN KEY (probe_run) REFERENCES knowledge.probe_runs(id);

--
-- Name: k_syntax_at k_syntax_at_subject_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_syntax_at
    ADD CONSTRAINT k_syntax_at_subject_fkey FOREIGN KEY (subject) REFERENCES knowledge.subjects(id);

--
-- Name: k_syntax_at k_syntax_at_superseded_by_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_syntax_at
    ADD CONSTRAINT k_syntax_at_superseded_by_fkey FOREIGN KEY (superseded_by) REFERENCES engine_mysql.k_syntax_at(id) DEFERRABLE INITIALLY DEFERRED;

--
-- Name: k_syntax_at k_syntax_at_written_by_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_syntax_at
    ADD CONSTRAINT k_syntax_at_written_by_fkey FOREIGN KEY (written_by) REFERENCES knowledge.stage_runs(id);

--
-- Name: TABLE k_syntax_at; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT SELECT ON TABLE engine_mysql.k_syntax_at TO cortex_service;
GRANT SELECT ON TABLE engine_mysql.k_syntax_at TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.k_syntax_at TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.k_syntax_at TO engine_mysql_service;
GRANT INSERT,DELETE,UPDATE ON TABLE engine_mysql.k_syntax_at TO cortex_owner;
GRANT SELECT,REFERENCES ON TABLE engine_mysql.k_syntax_at TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_syntax_at TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_syntax_at TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_syntax_at TO knowledge_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_syntax_at TO knowledge_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_syntax_at TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_syntax_at TO ui_service;
RESET SESSION AUTHORIZATION;

