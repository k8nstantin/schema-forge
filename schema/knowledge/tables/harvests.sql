--
-- Name: harvests; Type: TABLE; Schema: knowledge; Owner: knowledge_owner
--

CREATE TABLE knowledge.harvests (
    id uuid DEFAULT uuidv7() NOT NULL,
    stage_run uuid NOT NULL,
    build uuid NOT NULL,
    kind uuid NOT NULL,
    rows integer NOT NULL,
    server_count integer,
    complete boolean NOT NULL,
    CONSTRAINT harvests_check CHECK (((NOT complete) OR (server_count IS NULL) OR (rows = server_count))),
    CONSTRAINT harvests_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT harvests_rows_check CHECK ((rows >= 0)),
    CONSTRAINT harvests_server_count_check CHECK ((server_count >= 0))
);


ALTER TABLE knowledge.harvests OWNER TO knowledge_owner;

--
-- Name: TABLE harvests; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON TABLE knowledge.harvests IS 'one sweep of one kind of subject on one build, from the server''s own catalog, with its count and whether it was complete: a complete harvest that does not list a subject is what makes "not on this build" a fact.';

--
-- Name: COLUMN harvests.id; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.harvests.id IS 'a UUIDv7 made with its row';

--
-- Name: COLUMN harvests.stage_run; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.harvests.stage_run IS 'the stage run that swept it';

--
-- Name: COLUMN harvests.build; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.harvests.build IS 'the build swept';

--
-- Name: COLUMN harvests.kind; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.harvests.kind IS 'the kind swept';

--
-- Name: COLUMN harvests.rows; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.harvests.rows IS 'how many subjects it listed';

--
-- Name: COLUMN harvests.server_count; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.harvests.server_count IS 'how many the server says it has, counted on the server; NULL where the server cannot count them';

--
-- Name: COLUMN harvests.complete; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.harvests.complete IS 'true when the sweep finished and its count matches the server''s own';

--
-- Data for Name: harvests; Type: TABLE DATA; Schema: knowledge; Owner: knowledge_owner
--

COPY knowledge.harvests (id, stage_run, build, kind, rows, server_count, complete) FROM stdin;
\.

--
-- Name: harvests harvests_pkey; Type: CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.harvests
    ADD CONSTRAINT harvests_pkey PRIMARY KEY (id);

--
-- Name: harvests harvests_stage_run_build_kind_key; Type: CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.harvests
    ADD CONSTRAINT harvests_stage_run_build_kind_key UNIQUE (stage_run, build, kind);

--
-- Name: harvests harvests_build_fkey; Type: FK CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.harvests
    ADD CONSTRAINT harvests_build_fkey FOREIGN KEY (build) REFERENCES knowledge.builds(id);

--
-- Name: harvests harvests_kind_fkey; Type: FK CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.harvests
    ADD CONSTRAINT harvests_kind_fkey FOREIGN KEY (kind) REFERENCES knowledge.subject_kinds(id);

--
-- Name: harvests harvests_stage_run_fkey; Type: FK CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.harvests
    ADD CONSTRAINT harvests_stage_run_fkey FOREIGN KEY (stage_run) REFERENCES knowledge.stage_runs(id);

--
-- Name: TABLE harvests; Type: ACL; Schema: knowledge; Owner: knowledge_owner
--

GRANT SELECT ON TABLE knowledge.harvests TO cortex_service;
GRANT SELECT ON TABLE knowledge.harvests TO cortex_agent;
GRANT SELECT ON TABLE knowledge.harvests TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE knowledge.harvests TO knowledge_service;
GRANT INSERT,DELETE,UPDATE ON TABLE knowledge.harvests TO cortex_owner;
GRANT SELECT,REFERENCES ON TABLE knowledge.harvests TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.harvests TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.harvests TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.harvests TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.harvests TO ui_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.harvests TO engine_mysql_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.harvests TO engine_mysql_service;
RESET SESSION AUTHORIZATION;

