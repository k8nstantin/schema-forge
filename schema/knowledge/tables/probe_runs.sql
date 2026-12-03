--
-- Name: probe_runs; Type: TABLE; Schema: knowledge; Owner: knowledge_owner
--

CREATE TABLE knowledge.probe_runs (
    id uuid DEFAULT uuidv7() NOT NULL,
    stage_run uuid NOT NULL,
    probe uuid NOT NULL,
    subject uuid NOT NULL,
    build uuid NOT NULL,
    outcome text NOT NULL,
    errno integer,
    sqlstate text,
    message text,
    read_back text,
    ran_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT probe_runs_check CHECK (((outcome = 'refused'::text) = ((errno IS NOT NULL) AND (message IS NOT NULL)))),
    CONSTRAINT probe_runs_check1 CHECK (((errno IS NULL) = (sqlstate IS NULL))),
    CONSTRAINT probe_runs_check2 CHECK (((outcome = 'changed'::text) = (read_back IS NOT NULL))),
    CONSTRAINT probe_runs_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT probe_runs_message_check CHECK ((length(message) >= 1)),
    CONSTRAINT probe_runs_outcome_check CHECK ((outcome = ANY (ARRAY['accepted'::text, 'refused'::text, 'changed'::text, 'lost'::text]))),
    CONSTRAINT probe_runs_sqlstate_check CHECK ((sqlstate ~ '^[0-9A-Z]{5}$'::text))
);


ALTER TABLE knowledge.probe_runs OWNER TO knowledge_owner;

--
-- Name: TABLE probe_runs; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON TABLE knowledge.probe_runs IS 'one run of one probe on one subject on one build, with the server''s own answer: accepted, refused (its errno, SQLSTATE and message, exactly), changed on read-back, or the connection lost; appended, never changed.';

--
-- Name: COLUMN probe_runs.id; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.probe_runs.id IS 'a UUIDv7 made with its row';

--
-- Name: COLUMN probe_runs.stage_run; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.probe_runs.stage_run IS 'the stage run that ran it';

--
-- Name: COLUMN probe_runs.probe; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.probe_runs.probe IS 'the probe';

--
-- Name: COLUMN probe_runs.subject; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.probe_runs.subject IS 'the subject it ran on';

--
-- Name: COLUMN probe_runs.build; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.probe_runs.build IS 'the build it ran on';

--
-- Name: COLUMN probe_runs.outcome; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.probe_runs.outcome IS 'accepted; refused with an error; changed: accepted, but read back otherwise than sent; lost: the connection dropped';

--
-- Name: COLUMN probe_runs.errno; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.probe_runs.errno IS 'the server''s error number when refused';

--
-- Name: COLUMN probe_runs.sqlstate; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.probe_runs.sqlstate IS 'its SQLSTATE';

--
-- Name: COLUMN probe_runs.message; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.probe_runs.message IS 'the server''s message, exactly as it gave it';

--
-- Name: COLUMN probe_runs.read_back; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.probe_runs.read_back IS 'what was read back when it changed';

--
-- Name: COLUMN probe_runs.ran_at; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.probe_runs.ran_at IS 'when';

--
-- Data for Name: probe_runs; Type: TABLE DATA; Schema: knowledge; Owner: knowledge_owner
--

COPY knowledge.probe_runs (id, stage_run, probe, subject, build, outcome, errno, sqlstate, message, read_back, ran_at) FROM stdin;
\.

--
-- Name: probe_runs probe_runs_pkey; Type: CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.probe_runs
    ADD CONSTRAINT probe_runs_pkey PRIMARY KEY (id);

--
-- Name: probe_runs probe_runs_stage_run_probe_subject_build_key; Type: CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.probe_runs
    ADD CONSTRAINT probe_runs_stage_run_probe_subject_build_key UNIQUE (stage_run, probe, subject, build);

--
-- Name: probe_runs_subject; Type: INDEX; Schema: knowledge; Owner: knowledge_owner
--

CREATE INDEX probe_runs_subject ON knowledge.probe_runs USING btree (subject, build);

--
-- Name: probe_runs probe_runs_build_fkey; Type: FK CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.probe_runs
    ADD CONSTRAINT probe_runs_build_fkey FOREIGN KEY (build) REFERENCES knowledge.builds(id);

--
-- Name: probe_runs probe_runs_probe_fkey; Type: FK CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.probe_runs
    ADD CONSTRAINT probe_runs_probe_fkey FOREIGN KEY (probe) REFERENCES knowledge.probes(id);

--
-- Name: probe_runs probe_runs_stage_run_fkey; Type: FK CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.probe_runs
    ADD CONSTRAINT probe_runs_stage_run_fkey FOREIGN KEY (stage_run) REFERENCES knowledge.stage_runs(id);

--
-- Name: probe_runs probe_runs_subject_fkey; Type: FK CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.probe_runs
    ADD CONSTRAINT probe_runs_subject_fkey FOREIGN KEY (subject) REFERENCES knowledge.subjects(id);

--
-- Name: TABLE probe_runs; Type: ACL; Schema: knowledge; Owner: knowledge_owner
--

GRANT SELECT ON TABLE knowledge.probe_runs TO cortex_service;
GRANT SELECT ON TABLE knowledge.probe_runs TO cortex_agent;
GRANT SELECT ON TABLE knowledge.probe_runs TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE knowledge.probe_runs TO knowledge_service;
GRANT INSERT,DELETE,UPDATE ON TABLE knowledge.probe_runs TO cortex_owner;
GRANT SELECT,REFERENCES ON TABLE knowledge.probe_runs TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.probe_runs TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.probe_runs TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.probe_runs TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.probe_runs TO ui_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.probe_runs TO engine_mysql_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.probe_runs TO engine_mysql_service;
RESET SESSION AUTHORIZATION;

