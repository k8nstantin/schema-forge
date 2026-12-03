--
-- Name: subject_categories; Type: TABLE; Schema: knowledge; Owner: knowledge_owner
--

CREATE TABLE knowledge.subject_categories (
    id uuid DEFAULT uuidv7() NOT NULL,
    subject uuid NOT NULL,
    category text NOT NULL,
    written_by uuid NOT NULL,
    CONSTRAINT subject_categories_category_check CHECK ((length(category) >= 1)),
    CONSTRAINT subject_categories_id_check CHECK ((uuid_extract_version(id) = 7))
);


ALTER TABLE knowledge.subject_categories OWNER TO knowledge_owner;

--
-- Name: TABLE subject_categories; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON TABLE knowledge.subject_categories IS 'what a subject governs, our grouping and not the engine''s (a system variable under replication, InnoDB, security), declared by each engine and written by the refresher, so a screen groups any engine''s subjects without naming them.';

--
-- Name: COLUMN subject_categories.id; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.subject_categories.id IS 'a UUIDv7 made with its row';

--
-- Name: COLUMN subject_categories.subject; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.subject_categories.subject IS 'the subject (the system variable innodb_buffer_pool_size)';

--
-- Name: COLUMN subject_categories.category; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.subject_categories.category IS 'what it governs, as the screens name it (InnoDB)';

--
-- Name: COLUMN subject_categories.written_by; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.subject_categories.written_by IS 'the refresher''s stage run that wrote it, from the engine''s declaration';

--
-- Data for Name: subject_categories; Type: TABLE DATA; Schema: knowledge; Owner: knowledge_owner
--

COPY knowledge.subject_categories (id, subject, category, written_by) FROM stdin;
\.

--
-- Name: subject_categories subject_categories_pkey; Type: CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.subject_categories
    ADD CONSTRAINT subject_categories_pkey PRIMARY KEY (id);

--
-- Name: subject_categories subject_categories_subject_key; Type: CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.subject_categories
    ADD CONSTRAINT subject_categories_subject_key UNIQUE (subject);

--
-- Name: subject_categories subject_categories_subject_fkey; Type: FK CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.subject_categories
    ADD CONSTRAINT subject_categories_subject_fkey FOREIGN KEY (subject) REFERENCES knowledge.subjects(id);

--
-- Name: subject_categories subject_categories_written_by_fkey; Type: FK CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.subject_categories
    ADD CONSTRAINT subject_categories_written_by_fkey FOREIGN KEY (written_by) REFERENCES knowledge.stage_runs(id);

--
-- Name: TABLE subject_categories; Type: ACL; Schema: knowledge; Owner: knowledge_owner
--

GRANT SELECT ON TABLE knowledge.subject_categories TO cortex_service;
GRANT SELECT ON TABLE knowledge.subject_categories TO cortex_agent;
GRANT SELECT ON TABLE knowledge.subject_categories TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE knowledge.subject_categories TO knowledge_service;
GRANT INSERT,DELETE,UPDATE ON TABLE knowledge.subject_categories TO cortex_owner;
GRANT SELECT,REFERENCES ON TABLE knowledge.subject_categories TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.subject_categories TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.subject_categories TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.subject_categories TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.subject_categories TO ui_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.subject_categories TO engine_mysql_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.subject_categories TO engine_mysql_service;
RESET SESSION AUTHORIZATION;

