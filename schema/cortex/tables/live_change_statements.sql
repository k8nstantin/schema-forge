--
-- Name: live_change_statements; Type: TABLE; Schema: cortex; Owner: cortex_owner
--

CREATE TABLE cortex.live_change_statements (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    change uuid NOT NULL,
    "position" integer NOT NULL,
    statement text NOT NULL,
    outcome text NOT NULL,
    errno integer,
    sqlstate text,
    message text,
    sent_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT live_change_statements_check CHECK (((outcome = 'refused'::text) = ((errno IS NOT NULL) AND (message IS NOT NULL)))),
    CONSTRAINT live_change_statements_check1 CHECK (((errno IS NULL) = (sqlstate IS NULL))),
    CONSTRAINT live_change_statements_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT live_change_statements_message_check CHECK ((length(message) >= 1)),
    CONSTRAINT live_change_statements_outcome_check CHECK ((outcome = ANY (ARRAY['answered'::text, 'refused'::text, 'lost'::text]))),
    CONSTRAINT live_change_statements_position_check CHECK (("position" >= 1)),
    CONSTRAINT live_change_statements_sqlstate_check CHECK ((sqlstate ~ '^[0-9A-Z]{5}$'::text)),
    CONSTRAINT live_change_statements_statement_check CHECK ((length(statement) >= 1))
);


ALTER TABLE cortex.live_change_statements OWNER TO cortex_owner;

--
-- Name: TABLE live_change_statements; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON TABLE cortex.live_change_statements IS 'every statement a live change ran, in order, exactly as sent, with the server''s answer; the run log super mode shows';

--
-- Name: COLUMN live_change_statements.id; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.live_change_statements.id IS 'a UUIDv7 made with its row';

--
-- Name: COLUMN live_change_statements.design; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.live_change_statements.design IS 'the design';

--
-- Name: COLUMN live_change_statements.change; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.live_change_statements.change IS 'the live change';

--
-- Name: COLUMN live_change_statements."position"; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.live_change_statements."position" IS 'its place in the script: 1 first';

--
-- Name: COLUMN live_change_statements.statement; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.live_change_statements.statement IS 'the statement, exactly as sent';

--
-- Name: COLUMN live_change_statements.outcome; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.live_change_statements.outcome IS 'answered; refused, with the server''s error; lost';

--
-- Name: COLUMN live_change_statements.errno; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.live_change_statements.errno IS 'the server''s error number when refused or lost';

--
-- Name: COLUMN live_change_statements.sqlstate; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.live_change_statements.sqlstate IS 'its SQLSTATE';

--
-- Name: COLUMN live_change_statements.message; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.live_change_statements.message IS 'the server''s message, exactly as it gave it';

--
-- Name: COLUMN live_change_statements.sent_at; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.live_change_statements.sent_at IS 'when it was sent';

--
-- Data for Name: live_change_statements; Type: TABLE DATA; Schema: cortex; Owner: cortex_owner
--

COPY cortex.live_change_statements (id, design, change, "position", statement, outcome, errno, sqlstate, message, sent_at) FROM stdin;
\.

--
-- Name: live_change_statements live_change_statements_change_position_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.live_change_statements
    ADD CONSTRAINT live_change_statements_change_position_key UNIQUE (change, "position");

--
-- Name: live_change_statements live_change_statements_design_id_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.live_change_statements
    ADD CONSTRAINT live_change_statements_design_id_key UNIQUE (design, id);

--
-- Name: live_change_statements live_change_statements_pkey; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.live_change_statements
    ADD CONSTRAINT live_change_statements_pkey PRIMARY KEY (id);

--
-- Name: live_change_statements live_change_statements_design_change_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.live_change_statements
    ADD CONSTRAINT live_change_statements_design_change_fkey FOREIGN KEY (design, change) REFERENCES cortex.live_changes(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: live_change_statements live_change_statements_design_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.live_change_statements
    ADD CONSTRAINT live_change_statements_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: live_change_statements everyone; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY everyone ON cortex.live_change_statements TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

--
-- Name: live_change_statements; Type: ROW SECURITY; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE cortex.live_change_statements ENABLE ROW LEVEL SECURITY;

--
-- Name: live_change_statements own_engine; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY own_engine ON cortex.live_change_statements USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

--
-- Name: TABLE live_change_statements; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT SELECT,INSERT ON TABLE cortex.live_change_statements TO cortex_service;
GRANT SELECT ON TABLE cortex.live_change_statements TO cortex_agent;
GRANT SELECT ON TABLE cortex.live_change_statements TO cortex_reader;

