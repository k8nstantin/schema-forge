--
-- Name: subjects; Type: TABLE; Schema: knowledge; Owner: knowledge_owner
--

CREATE TABLE knowledge.subjects (
    id uuid DEFAULT uuidv7() NOT NULL,
    kind uuid NOT NULL,
    name text NOT NULL,
    first_seen uuid NOT NULL,
    CONSTRAINT subjects_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT subjects_name_check CHECK ((length(name) >= 1))
);


ALTER TABLE knowledge.subjects OWNER TO knowledge_owner;

--
-- Name: TABLE subjects; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON TABLE knowledge.subjects IS 'one thing facts are about (the system variable event_scheduler, the privilege SET_ANY_DEFINER), named as the engine names it, unique within its kind; made by the refresher the first time a harvest, a probe or a source meets it.';

--
-- Name: COLUMN subjects.id; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.subjects.id IS 'a UUIDv7 made with its row';

--
-- Name: COLUMN subjects.kind; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.subjects.kind IS 'its kind';

--
-- Name: COLUMN subjects.name; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.subjects.name IS 'as the engine names it, exactly (event_scheduler)';

--
-- Name: COLUMN subjects.first_seen; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.subjects.first_seen IS 'the stage run that first met it';

--
-- Data for Name: subjects; Type: TABLE DATA; Schema: knowledge; Owner: knowledge_owner
--

COPY knowledge.subjects (id, kind, name, first_seen) FROM stdin;
\.

--
-- Name: subjects subjects_kind_name_key; Type: CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.subjects
    ADD CONSTRAINT subjects_kind_name_key UNIQUE (kind, name);

--
-- Name: subjects subjects_pkey; Type: CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.subjects
    ADD CONSTRAINT subjects_pkey PRIMARY KEY (id);

--
-- Name: subjects subjects_first_seen_fkey; Type: FK CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.subjects
    ADD CONSTRAINT subjects_first_seen_fkey FOREIGN KEY (first_seen) REFERENCES knowledge.stage_runs(id);

--
-- Name: subjects subjects_kind_fkey; Type: FK CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.subjects
    ADD CONSTRAINT subjects_kind_fkey FOREIGN KEY (kind) REFERENCES knowledge.subject_kinds(id);

--
-- Name: TABLE subjects; Type: ACL; Schema: knowledge; Owner: knowledge_owner
--

GRANT SELECT ON TABLE knowledge.subjects TO cortex_service;
GRANT SELECT ON TABLE knowledge.subjects TO cortex_agent;
GRANT SELECT ON TABLE knowledge.subjects TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE knowledge.subjects TO knowledge_service;
GRANT INSERT,DELETE,UPDATE ON TABLE knowledge.subjects TO cortex_owner;
GRANT SELECT,REFERENCES ON TABLE knowledge.subjects TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.subjects TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.subjects TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.subjects TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.subjects TO ui_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.subjects TO engine_mysql_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.subjects TO engine_mysql_service;
RESET SESSION AUTHORIZATION;

