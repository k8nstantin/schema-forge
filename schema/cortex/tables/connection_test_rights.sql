--
-- Name: connection_test_rights; Type: TABLE; Schema: cortex; Owner: cortex_owner
--

CREATE TABLE cortex.connection_test_rights (
    id uuid DEFAULT uuidv7() NOT NULL,
    test uuid NOT NULL,
    "position" integer NOT NULL,
    "grant" text NOT NULL,
    CONSTRAINT connection_test_rights_grant_check CHECK ((length("grant") >= 1)),
    CONSTRAINT connection_test_rights_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT connection_test_rights_position_check CHECK (("position" >= 1))
);


ALTER TABLE cortex.connection_test_rights OWNER TO cortex_owner;

--
-- Name: TABLE connection_test_rights; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON TABLE cortex.connection_test_rights IS 'the grants the connection''s account holds, as the rights step of a test read them (SHOW GRANTS for MySQL), one statement each, never a secret';

--
-- Name: COLUMN connection_test_rights.id; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.connection_test_rights.id IS 'a UUIDv7 made with its row';

--
-- Name: COLUMN connection_test_rights.test; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.connection_test_rights.test IS 'the test that read it';

--
-- Name: COLUMN connection_test_rights."position"; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.connection_test_rights."position" IS 'its place, as the server listed it';

--
-- Name: COLUMN connection_test_rights."grant"; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.connection_test_rights."grant" IS 'the grant, exactly as the server wrote it (GRANT SELECT, SHOW VIEW ON `shop`.* TO `reporter`@`%`)';

--
-- Data for Name: connection_test_rights; Type: TABLE DATA; Schema: cortex; Owner: cortex_owner
--

COPY cortex.connection_test_rights (id, test, "position", "grant") FROM stdin;
\.

--
-- Name: connection_test_rights connection_test_rights_pkey; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.connection_test_rights
    ADD CONSTRAINT connection_test_rights_pkey PRIMARY KEY (id);

--
-- Name: connection_test_rights connection_test_rights_test_position_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.connection_test_rights
    ADD CONSTRAINT connection_test_rights_test_position_key UNIQUE (test, "position");

--
-- Name: connection_test_rights connection_test_rights_test_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.connection_test_rights
    ADD CONSTRAINT connection_test_rights_test_fkey FOREIGN KEY (test) REFERENCES cortex.connection_tests(id) ON DELETE CASCADE;

--
-- Name: TABLE connection_test_rights; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT SELECT,INSERT ON TABLE cortex.connection_test_rights TO cortex_service;
GRANT SELECT ON TABLE cortex.connection_test_rights TO cortex_agent;
GRANT SELECT ON TABLE cortex.connection_test_rights TO cortex_reader;

