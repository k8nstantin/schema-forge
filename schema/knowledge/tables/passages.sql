--
-- Name: passages; Type: TABLE; Schema: knowledge; Owner: knowledge_owner
--

CREATE TABLE knowledge.passages (
    id uuid DEFAULT uuidv7() NOT NULL,
    source uuid NOT NULL,
    "position" integer NOT NULL,
    text text NOT NULL,
    sha256 text NOT NULL,
    embedding extensions.vector,
    embedded_by text,
    CONSTRAINT passages_check CHECK (((embedding IS NULL) = (embedded_by IS NULL))),
    CONSTRAINT passages_embedded_by_check CHECK ((length(embedded_by) >= 1)),
    CONSTRAINT passages_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT passages_position_check CHECK (("position" >= 1)),
    CONSTRAINT passages_sha256_check CHECK ((sha256 ~ '^[0-9a-f]{64}$'::text)),
    CONSTRAINT passages_text_check CHECK ((length(text) >= 1))
);


ALTER TABLE knowledge.passages OWNER TO knowledge_owner;

--
-- Name: TABLE passages; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON TABLE knowledge.passages IS 'one passage of a source, its text exactly as read, with its hash and, where vectors are on, its embedding (decision knowledge-vectors); a passage documents a fact, it never proves one.';

--
-- Name: COLUMN passages.id; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.passages.id IS 'a UUIDv7 made with its row';

--
-- Name: COLUMN passages.source; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.passages.source IS 'the source it is part of';

--
-- Name: COLUMN passages."position"; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.passages."position" IS 'its place in the source';

--
-- Name: COLUMN passages.text; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.passages.text IS 'its text, exactly as read';

--
-- Name: COLUMN passages.sha256; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.passages.sha256 IS 'its text''s hash';

--
-- Name: COLUMN passages.embedding; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.passages.embedding IS 'its embedding, a pgvector vector of the model''s dimensions; NULL until made';

--
-- Name: COLUMN passages.embedded_by; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.passages.embedded_by IS 'the embedding model that made it; NULL with no embedding';

--
-- Data for Name: passages; Type: TABLE DATA; Schema: knowledge; Owner: knowledge_owner
--

COPY knowledge.passages (id, source, "position", text, sha256, embedding, embedded_by) FROM stdin;
\.

--
-- Name: passages passages_pkey; Type: CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.passages
    ADD CONSTRAINT passages_pkey PRIMARY KEY (id);

--
-- Name: passages passages_source_position_key; Type: CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.passages
    ADD CONSTRAINT passages_source_position_key UNIQUE (source, "position");

--
-- Name: passages passages_source_fkey; Type: FK CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.passages
    ADD CONSTRAINT passages_source_fkey FOREIGN KEY (source) REFERENCES knowledge.sources(id);

--
-- Name: TABLE passages; Type: ACL; Schema: knowledge; Owner: knowledge_owner
--

GRANT SELECT ON TABLE knowledge.passages TO cortex_service;
GRANT SELECT ON TABLE knowledge.passages TO cortex_agent;
GRANT SELECT ON TABLE knowledge.passages TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE knowledge.passages TO knowledge_service;
GRANT INSERT,DELETE,UPDATE ON TABLE knowledge.passages TO cortex_owner;
GRANT SELECT,REFERENCES ON TABLE knowledge.passages TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.passages TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.passages TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.passages TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.passages TO ui_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.passages TO engine_mysql_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.passages TO engine_mysql_service;
RESET SESSION AUTHORIZATION;

