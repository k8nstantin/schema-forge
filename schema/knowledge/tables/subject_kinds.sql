--
-- Name: subject_kinds; Type: TABLE; Schema: knowledge; Owner: knowledge_owner
--

CREATE TABLE knowledge.subject_kinds (
    id uuid DEFAULT uuidv7() NOT NULL,
    engine text NOT NULL,
    key text NOT NULL,
    name text NOT NULL,
    dimension uuid NOT NULL,
    facts text NOT NULL,
    CONSTRAINT subject_kinds_facts_check CHECK ((facts ~ '^[a-z][a-z0-9_]*\.[a-z][a-z0-9_]*$'::text)),
    CONSTRAINT subject_kinds_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT subject_kinds_key_check CHECK ((key ~ '^[a-z][a-z0-9_]*$'::text)),
    CONSTRAINT subject_kinds_name_check CHECK ((length(name) >= 1))
);


ALTER TABLE knowledge.subject_kinds OWNER TO knowledge_owner;

--
-- Name: TABLE subject_kinds; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON TABLE knowledge.subject_kinds IS 'the kinds of thing an engine''s facts are about (a system variable, a privilege, a reserved word, a character set), each in a dimension and held by one typed table of its engine; declared by the engine''s seeds.';

--
-- Name: COLUMN subject_kinds.id; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.subject_kinds.id IS 'a UUIDv7 made with its row';

--
-- Name: COLUMN subject_kinds.engine; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.subject_kinds.engine IS 'the engine';

--
-- Name: COLUMN subject_kinds.key; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.subject_kinds.key IS 'as the engine names it (system_variable)';

--
-- Name: COLUMN subject_kinds.name; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.subject_kinds.name IS 'as people say it (System variable)';

--
-- Name: COLUMN subject_kinds.dimension; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.subject_kinds.dimension IS 'the dimension a change of it belongs to (server.settings)';

--
-- Name: COLUMN subject_kinds.facts; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.subject_kinds.facts IS 'the engine''s typed table holding its facts (engine_mysql.k_variables_at)';

--
-- Data for Name: subject_kinds; Type: TABLE DATA; Schema: knowledge; Owner: knowledge_owner
--

COPY knowledge.subject_kinds (id, engine, key, name, dimension, facts) FROM stdin;
\.

--
-- Name: subject_kinds subject_kinds_engine_key_key; Type: CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.subject_kinds
    ADD CONSTRAINT subject_kinds_engine_key_key UNIQUE (engine, key);

--
-- Name: subject_kinds subject_kinds_pkey; Type: CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.subject_kinds
    ADD CONSTRAINT subject_kinds_pkey PRIMARY KEY (id);

--
-- Name: subject_kinds subject_kinds_dimension_fkey; Type: FK CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.subject_kinds
    ADD CONSTRAINT subject_kinds_dimension_fkey FOREIGN KEY (dimension) REFERENCES knowledge.dimensions(id);

--
-- Name: subject_kinds subject_kinds_engine_fkey; Type: FK CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.subject_kinds
    ADD CONSTRAINT subject_kinds_engine_fkey FOREIGN KEY (engine) REFERENCES cortex.engines(id) ON DELETE CASCADE;

--
-- Name: TABLE subject_kinds; Type: ACL; Schema: knowledge; Owner: knowledge_owner
--

GRANT SELECT ON TABLE knowledge.subject_kinds TO cortex_service;
GRANT SELECT ON TABLE knowledge.subject_kinds TO cortex_agent;
GRANT SELECT ON TABLE knowledge.subject_kinds TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE knowledge.subject_kinds TO knowledge_service;
GRANT INSERT,DELETE,UPDATE ON TABLE knowledge.subject_kinds TO cortex_owner;
GRANT SELECT,REFERENCES ON TABLE knowledge.subject_kinds TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.subject_kinds TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.subject_kinds TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.subject_kinds TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.subject_kinds TO ui_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.subject_kinds TO engine_mysql_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.subject_kinds TO engine_mysql_service;
RESET SESSION AUTHORIZATION;

