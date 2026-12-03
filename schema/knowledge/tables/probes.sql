--
-- Name: probes; Type: TABLE; Schema: knowledge; Owner: knowledge_owner
--

CREATE TABLE knowledge.probes (
    id uuid DEFAULT uuidv7() NOT NULL,
    key text NOT NULL,
    kind uuid NOT NULL,
    aspect text NOT NULL,
    statements text NOT NULL,
    accepted_means text NOT NULL,
    refused_means text NOT NULL,
    CONSTRAINT probes_accepted_means_check CHECK ((length(accepted_means) >= 1)),
    CONSTRAINT probes_aspect_check CHECK ((aspect ~ '^[a-z][a-z0-9_]*$'::text)),
    CONSTRAINT probes_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT probes_key_check CHECK ((key ~ '^[a-z][a-z0-9_.]*$'::text)),
    CONSTRAINT probes_refused_means_check CHECK ((length(refused_means) >= 1)),
    CONSTRAINT probes_statements_check CHECK ((length(statements) >= 1))
);


ALTER TABLE knowledge.probes OWNER TO knowledge_owner;

--
-- Name: TABLE probes; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON TABLE knowledge.probes IS 'one test the refresher runs on every build, kept as data: its statements, the subject it tests, and what each outcome means, so a fact a catalog cannot state is proven on the server itself.';

--
-- Name: COLUMN probes.id; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.probes.id IS 'a UUIDv7 made with its row';

--
-- Name: COLUMN probes.key; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.probes.key IS 'as tools name it (variable.set_global, keyword.reserved)';

--
-- Name: COLUMN probes.kind; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.probes.kind IS 'the kind of subject it tests';

--
-- Name: COLUMN probes.aspect; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.probes.aspect IS 'what of the subject it tests (settable_global, reserved)';

--
-- Name: COLUMN probes.statements; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.probes.statements IS 'the statements it sends, {subject} standing for the subject''s name (SET GLOBAL {subject} = @@GLOBAL.{subject};)';

--
-- Name: COLUMN probes.accepted_means; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.probes.accepted_means IS 'what it proves when the server accepts it';

--
-- Name: COLUMN probes.refused_means; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.probes.refused_means IS 'what it proves when the server refuses it';

--
-- Data for Name: probes; Type: TABLE DATA; Schema: knowledge; Owner: knowledge_owner
--

COPY knowledge.probes (id, key, kind, aspect, statements, accepted_means, refused_means) FROM stdin;
\.

--
-- Name: probes probes_key_key; Type: CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.probes
    ADD CONSTRAINT probes_key_key UNIQUE (key);

--
-- Name: probes probes_kind_aspect_key; Type: CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.probes
    ADD CONSTRAINT probes_kind_aspect_key UNIQUE (kind, aspect);

--
-- Name: probes probes_pkey; Type: CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.probes
    ADD CONSTRAINT probes_pkey PRIMARY KEY (id);

--
-- Name: probes probes_kind_fkey; Type: FK CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.probes
    ADD CONSTRAINT probes_kind_fkey FOREIGN KEY (kind) REFERENCES knowledge.subject_kinds(id);

--
-- Name: TABLE probes; Type: ACL; Schema: knowledge; Owner: knowledge_owner
--

GRANT SELECT ON TABLE knowledge.probes TO cortex_service;
GRANT SELECT ON TABLE knowledge.probes TO cortex_agent;
GRANT SELECT ON TABLE knowledge.probes TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE knowledge.probes TO knowledge_service;
GRANT INSERT,DELETE,UPDATE ON TABLE knowledge.probes TO cortex_owner;
GRANT SELECT,REFERENCES ON TABLE knowledge.probes TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.probes TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.probes TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.probes TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.probes TO ui_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.probes TO engine_mysql_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.probes TO engine_mysql_service;
RESET SESSION AUTHORIZATION;

