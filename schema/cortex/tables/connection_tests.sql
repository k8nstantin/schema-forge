--
-- Name: connection_tests; Type: TABLE; Schema: cortex; Owner: cortex_owner
--

CREATE TABLE cortex.connection_tests (
    id uuid DEFAULT uuidv7() NOT NULL,
    connection uuid NOT NULL,
    tested_at timestamp with time zone DEFAULT now() NOT NULL,
    passed boolean NOT NULL,
    source_version text,
    CONSTRAINT connection_tests_id_check CHECK ((uuid_extract_version(id) = 7))
);


ALTER TABLE cortex.connection_tests OWNER TO cortex_owner;

--
-- Name: TABLE connection_tests; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON TABLE cortex.connection_tests IS 'every test of a connection, written whole when it ends: whether it passed and the version the source gave';

--
-- Name: COLUMN connection_tests.id; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.connection_tests.id IS 'a UUIDv7 made with its row';

--
-- Name: COLUMN connection_tests.connection; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.connection_tests.connection IS 'the connection tested';

--
-- Name: COLUMN connection_tests.tested_at; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.connection_tests.tested_at IS 'when it ran';

--
-- Name: COLUMN connection_tests.passed; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.connection_tests.passed IS 'true when every step passed or warned';

--
-- Name: COLUMN connection_tests.source_version; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.connection_tests.source_version IS 'the version the source gave, as it gave it; NULL when it was not reached';

--
-- Data for Name: connection_tests; Type: TABLE DATA; Schema: cortex; Owner: cortex_owner
--

COPY cortex.connection_tests (id, connection, tested_at, passed, source_version) FROM stdin;
\.

--
-- Name: connection_tests connection_tests_pkey; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.connection_tests
    ADD CONSTRAINT connection_tests_pkey PRIMARY KEY (id);

--
-- Name: connection_tests_connection; Type: INDEX; Schema: cortex; Owner: cortex_owner
--

CREATE INDEX connection_tests_connection ON cortex.connection_tests USING btree (connection, tested_at);

--
-- Name: connection_tests connection_tests_connection_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.connection_tests
    ADD CONSTRAINT connection_tests_connection_fkey FOREIGN KEY (connection) REFERENCES cortex.workspace_connections(id) ON DELETE CASCADE;

--
-- Name: TABLE connection_tests; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT SELECT,INSERT ON TABLE cortex.connection_tests TO cortex_service;
GRANT SELECT ON TABLE cortex.connection_tests TO cortex_agent;
GRANT SELECT ON TABLE cortex.connection_tests TO cortex_reader;
GRANT REFERENCES ON TABLE cortex.connection_tests TO insight_owner;
GRANT REFERENCES ON TABLE cortex.connection_tests TO knowledge_owner;
GRANT REFERENCES ON TABLE cortex.connection_tests TO ui_owner;
GRANT REFERENCES ON TABLE cortex.connection_tests TO engine_mysql_owner;

