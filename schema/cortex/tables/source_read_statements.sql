--
-- Name: source_read_statements; Type: TABLE; Schema: cortex; Owner: cortex_owner
--

CREATE TABLE cortex.source_read_statements (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    read uuid NOT NULL,
    step uuid NOT NULL,
    "position" integer NOT NULL,
    statement text NOT NULL,
    outcome text NOT NULL,
    rows_returned bigint,
    errno integer,
    sqlstate text,
    message text,
    sent_at timestamp with time zone DEFAULT now() NOT NULL,
    answered_at timestamp with time zone,
    CONSTRAINT source_read_statements_check CHECK (((outcome = 'refused'::text) = ((errno IS NOT NULL) AND (message IS NOT NULL)))),
    CONSTRAINT source_read_statements_check1 CHECK (((errno IS NULL) = (sqlstate IS NULL))),
    CONSTRAINT source_read_statements_check2 CHECK (((outcome <> 'answered'::text) OR (rows_returned IS NOT NULL))),
    CONSTRAINT source_read_statements_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT source_read_statements_message_check CHECK ((length(message) >= 1)),
    CONSTRAINT source_read_statements_outcome_check CHECK ((outcome = ANY (ARRAY['answered'::text, 'refused'::text, 'lost'::text]))),
    CONSTRAINT source_read_statements_position_check CHECK (("position" >= 1)),
    CONSTRAINT source_read_statements_rows_returned_check CHECK ((rows_returned >= 0)),
    CONSTRAINT source_read_statements_sqlstate_check CHECK ((sqlstate ~ '^[0-9A-Z]{5}$'::text)),
    CONSTRAINT source_read_statements_statement_check CHECK ((length(statement) >= 1))
);


ALTER TABLE cortex.source_read_statements OWNER TO cortex_owner;

--
-- Name: TABLE source_read_statements; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON TABLE cortex.source_read_statements IS 'every statement an extract sends, in order, exactly as sent, with the server''s answer: the rows it returned, or its refusal in the server''s own words, or the connection lost; what the extract screen''s terminal types';

--
-- Name: COLUMN source_read_statements.id; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_read_statements.id IS 'a UUIDv7 made with its row';

--
-- Name: COLUMN source_read_statements.design; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_read_statements.design IS 'the design the extract fills';

--
-- Name: COLUMN source_read_statements.read; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_read_statements.read IS 'the extract';

--
-- Name: COLUMN source_read_statements.step; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_read_statements.step IS 'the step it was sent in';

--
-- Name: COLUMN source_read_statements."position"; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_read_statements."position" IS 'its place among the extract''s statements: 1 first';

--
-- Name: COLUMN source_read_statements.statement; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_read_statements.statement IS 'the statement, exactly as sent';

--
-- Name: COLUMN source_read_statements.outcome; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_read_statements.outcome IS 'answered; refused, with the server''s error; lost: the connection dropped';

--
-- Name: COLUMN source_read_statements.rows_returned; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_read_statements.rows_returned IS 'how many rows it returned, when answered';

--
-- Name: COLUMN source_read_statements.errno; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_read_statements.errno IS 'the server''s error number when refused or lost';

--
-- Name: COLUMN source_read_statements.sqlstate; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_read_statements.sqlstate IS 'its SQLSTATE';

--
-- Name: COLUMN source_read_statements.message; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_read_statements.message IS 'the server''s message, exactly as it gave it';

--
-- Name: COLUMN source_read_statements.sent_at; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_read_statements.sent_at IS 'when it was sent';

--
-- Name: COLUMN source_read_statements.answered_at; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_read_statements.answered_at IS 'when the answer came; NULL while it runs';

--
-- Data for Name: source_read_statements; Type: TABLE DATA; Schema: cortex; Owner: cortex_owner
--

COPY cortex.source_read_statements (id, design, read, step, "position", statement, outcome, rows_returned, errno, sqlstate, message, sent_at, answered_at) FROM stdin;
\.

--
-- Name: source_read_statements source_read_statements_design_id_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.source_read_statements
    ADD CONSTRAINT source_read_statements_design_id_key UNIQUE (design, id);

--
-- Name: source_read_statements source_read_statements_pkey; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.source_read_statements
    ADD CONSTRAINT source_read_statements_pkey PRIMARY KEY (id);

--
-- Name: source_read_statements source_read_statements_read_position_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.source_read_statements
    ADD CONSTRAINT source_read_statements_read_position_key UNIQUE (read, "position");

--
-- Name: source_read_statements source_read_statements_design_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.source_read_statements
    ADD CONSTRAINT source_read_statements_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: source_read_statements source_read_statements_design_read_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.source_read_statements
    ADD CONSTRAINT source_read_statements_design_read_fkey FOREIGN KEY (design, read) REFERENCES cortex.source_reads(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: source_read_statements source_read_statements_design_step_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.source_read_statements
    ADD CONSTRAINT source_read_statements_design_step_fkey FOREIGN KEY (design, step) REFERENCES cortex.source_read_steps(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: source_read_statements everyone; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY everyone ON cortex.source_read_statements TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

--
-- Name: source_read_statements own_engine; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY own_engine ON cortex.source_read_statements USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

--
-- Name: source_read_statements; Type: ROW SECURITY; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE cortex.source_read_statements ENABLE ROW LEVEL SECURITY;

--
-- Name: TABLE source_read_statements; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT SELECT,INSERT ON TABLE cortex.source_read_statements TO cortex_service;
GRANT SELECT ON TABLE cortex.source_read_statements TO cortex_agent;
GRANT SELECT ON TABLE cortex.source_read_statements TO cortex_reader;

--
-- Name: COLUMN source_read_statements.outcome; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT UPDATE(outcome) ON TABLE cortex.source_read_statements TO cortex_service;

--
-- Name: COLUMN source_read_statements.rows_returned; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT UPDATE(rows_returned) ON TABLE cortex.source_read_statements TO cortex_service;

--
-- Name: COLUMN source_read_statements.errno; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT UPDATE(errno) ON TABLE cortex.source_read_statements TO cortex_service;

--
-- Name: COLUMN source_read_statements.sqlstate; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT UPDATE(sqlstate) ON TABLE cortex.source_read_statements TO cortex_service;

--
-- Name: COLUMN source_read_statements.message; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT UPDATE(message) ON TABLE cortex.source_read_statements TO cortex_service;

--
-- Name: COLUMN source_read_statements.answered_at; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT UPDATE(answered_at) ON TABLE cortex.source_read_statements TO cortex_service;

