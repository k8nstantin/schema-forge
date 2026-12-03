--
-- Name: hops; Type: TABLE; Schema: knowledge; Owner: knowledge_owner
--

CREATE TABLE knowledge.hops (
    id uuid DEFAULT uuidv7() NOT NULL,
    from_version text NOT NULL,
    to_version text NOT NULL,
    method text NOT NULL,
    support text NOT NULL,
    minimum_build text,
    sentence text NOT NULL,
    passage uuid,
    CONSTRAINT hops_check CHECK ((from_version <> to_version)),
    CONSTRAINT hops_check1 CHECK ((split_part(from_version, '/'::text, 1) = split_part(to_version, '/'::text, 1))),
    CONSTRAINT hops_check2 CHECK (((support = 'silent'::text) = (passage IS NULL))),
    CONSTRAINT hops_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT hops_method_check CHECK ((method = ANY (ARRAY['in_place'::text, 'dump_load'::text, 'replication'::text]))),
    CONSTRAINT hops_minimum_build_check CHECK ((minimum_build ~ '^[0-9]+(\.[0-9]+)+$'::text)),
    CONSTRAINT hops_sentence_check CHECK ((length(sentence) >= 1)),
    CONSTRAINT hops_support_check CHECK ((support = ANY (ARRAY['supported'::text, 'rollback_only'::text, 'not_supported'::text, 'silent'::text])))
);


ALTER TABLE knowledge.hops OWNER TO knowledge_owner;

--
-- Name: TABLE hops; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON TABLE knowledge.hops IS 'one move between two version lines of an engine, up or down, by one method (in place, dump and load, replication), and whether it is supported, a rollback only, not supported, or not said; a route between any two lines is these hops in order, since no line may be skipped.';

--
-- Name: COLUMN hops.id; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.hops.id IS 'a UUIDv7 made with its row';

--
-- Name: COLUMN hops.from_version; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.hops.from_version IS 'the line it leaves (mysql/8.0)';

--
-- Name: COLUMN hops.to_version; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.hops.to_version IS 'the line it reaches (mysql/8.4)';

--
-- Name: COLUMN hops.method; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.hops.method IS 'how it is made';

--
-- Name: COLUMN hops.support; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.hops.support IS 'supported; a rollback only, when nothing new was used; not supported; silent: no source says';

--
-- Name: COLUMN hops.minimum_build; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.hops.minimum_build IS 'the oldest build of the line it leaves that may take it, where a source states one; NULL where none does';

--
-- Name: COLUMN hops.sentence; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.hops.sentence IS 'what is known, as the screens show it';

--
-- Name: COLUMN hops.passage; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.hops.passage IS 'the passage that says so; NULL when silent';

--
-- Data for Name: hops; Type: TABLE DATA; Schema: knowledge; Owner: knowledge_owner
--

COPY knowledge.hops (id, from_version, to_version, method, support, minimum_build, sentence, passage) FROM stdin;
\.

--
-- Name: hops hops_from_version_to_version_method_key; Type: CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.hops
    ADD CONSTRAINT hops_from_version_to_version_method_key UNIQUE (from_version, to_version, method);

--
-- Name: hops hops_pkey; Type: CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.hops
    ADD CONSTRAINT hops_pkey PRIMARY KEY (id);

--
-- Name: hops hops_from_version_fkey; Type: FK CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.hops
    ADD CONSTRAINT hops_from_version_fkey FOREIGN KEY (from_version) REFERENCES cortex.engine_versions(id);

--
-- Name: hops hops_passage_fkey; Type: FK CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.hops
    ADD CONSTRAINT hops_passage_fkey FOREIGN KEY (passage) REFERENCES knowledge.passages(id);

--
-- Name: hops hops_to_version_fkey; Type: FK CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.hops
    ADD CONSTRAINT hops_to_version_fkey FOREIGN KEY (to_version) REFERENCES cortex.engine_versions(id);

--
-- Name: TABLE hops; Type: ACL; Schema: knowledge; Owner: knowledge_owner
--

GRANT SELECT ON TABLE knowledge.hops TO cortex_service;
GRANT SELECT ON TABLE knowledge.hops TO cortex_agent;
GRANT SELECT ON TABLE knowledge.hops TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE knowledge.hops TO knowledge_service;
GRANT INSERT,DELETE,UPDATE ON TABLE knowledge.hops TO cortex_owner;
GRANT SELECT,REFERENCES ON TABLE knowledge.hops TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.hops TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.hops TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.hops TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.hops TO ui_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.hops TO engine_mysql_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.hops TO engine_mysql_service;
RESET SESSION AUTHORIZATION;

