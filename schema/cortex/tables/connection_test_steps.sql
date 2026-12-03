--
-- Name: connection_test_steps; Type: TABLE; Schema: cortex; Owner: cortex_owner
--

CREATE TABLE cortex.connection_test_steps (
    id uuid DEFAULT uuidv7() NOT NULL,
    test uuid NOT NULL,
    "position" integer NOT NULL,
    step text NOT NULL,
    outcome text NOT NULL,
    said text NOT NULL,
    CONSTRAINT connection_test_steps_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT connection_test_steps_outcome_check CHECK ((outcome = ANY (ARRAY['passed'::text, 'warned'::text, 'failed'::text, 'skipped'::text]))),
    CONSTRAINT connection_test_steps_position_check CHECK ((("position" >= 1) AND ("position" <= 5))),
    CONSTRAINT connection_test_steps_said_check CHECK ((length(said) >= 1)),
    CONSTRAINT connection_test_steps_step_check CHECK ((step = ANY (ARRAY['reach'::text, 'secure'::text, 'sign_in'::text, 'version'::text, 'rights'::text])))
);


ALTER TABLE cortex.connection_test_steps OWNER TO cortex_owner;

--
-- Name: TABLE connection_test_steps; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON TABLE cortex.connection_test_steps IS 'the five steps of a connection''s test, every engine''s, each with its outcome and what it said';

--
-- Name: COLUMN connection_test_steps.id; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.connection_test_steps.id IS 'a UUIDv7 made with its row';

--
-- Name: COLUMN connection_test_steps.test; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.connection_test_steps.test IS 'the test';

--
-- Name: COLUMN connection_test_steps."position"; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.connection_test_steps."position" IS 'its place in the test: 1 first';

--
-- Name: COLUMN connection_test_steps.step; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.connection_test_steps.step IS 'which of the five: reach, secure, sign_in, version, rights';

--
-- Name: COLUMN connection_test_steps.outcome; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.connection_test_steps.outcome IS 'passed, warned, failed, or skipped after a step that failed';

--
-- Name: COLUMN connection_test_steps.said; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.connection_test_steps.said IS 'what it found, in words, never a secret';

--
-- Data for Name: connection_test_steps; Type: TABLE DATA; Schema: cortex; Owner: cortex_owner
--

COPY cortex.connection_test_steps (id, test, "position", step, outcome, said) FROM stdin;
\.

--
-- Name: connection_test_steps connection_test_steps_pkey; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.connection_test_steps
    ADD CONSTRAINT connection_test_steps_pkey PRIMARY KEY (id);

--
-- Name: connection_test_steps connection_test_steps_test_position_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.connection_test_steps
    ADD CONSTRAINT connection_test_steps_test_position_key UNIQUE (test, "position");

--
-- Name: connection_test_steps connection_test_steps_test_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.connection_test_steps
    ADD CONSTRAINT connection_test_steps_test_fkey FOREIGN KEY (test) REFERENCES cortex.connection_tests(id) ON DELETE CASCADE;

--
-- Name: TABLE connection_test_steps; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT SELECT,INSERT ON TABLE cortex.connection_test_steps TO cortex_service;
GRANT SELECT ON TABLE cortex.connection_test_steps TO cortex_agent;
GRANT SELECT ON TABLE cortex.connection_test_steps TO cortex_reader;

