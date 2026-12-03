--
-- Name: source_read_steps; Type: TABLE; Schema: cortex; Owner: cortex_owner
--

CREATE TABLE cortex.source_read_steps (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    read uuid NOT NULL,
    "position" integer NOT NULL,
    step text NOT NULL,
    name text NOT NULL,
    state text DEFAULT 'running'::text NOT NULL,
    why text,
    statements integer DEFAULT 0 NOT NULL,
    last_statement text,
    started_at timestamp with time zone DEFAULT now() NOT NULL,
    ended_at timestamp with time zone,
    CONSTRAINT source_read_steps_check CHECK (((state = 'running'::text) = (ended_at IS NULL))),
    CONSTRAINT source_read_steps_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT source_read_steps_name_check CHECK ((length(name) >= 1)),
    CONSTRAINT source_read_steps_position_check CHECK (("position" >= 1)),
    CONSTRAINT source_read_steps_state_check CHECK ((state = ANY (ARRAY['running'::text, 'done'::text, 'skipped'::text, 'failed'::text]))),
    CONSTRAINT source_read_steps_statements_check CHECK ((statements >= 0)),
    CONSTRAINT source_read_steps_step_check CHECK ((step ~ '^[a-z][a-z0-9_]*$'::text))
);


ALTER TABLE cortex.source_read_steps OWNER TO cortex_owner;

--
-- Name: TABLE source_read_steps; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON TABLE cortex.source_read_steps IS 'the steps of a read, as its engine declares them, each as it went';

--
-- Name: COLUMN source_read_steps.id; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_read_steps.id IS 'a UUIDv7 made with its row';

--
-- Name: COLUMN source_read_steps.design; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_read_steps.design IS 'the design';

--
-- Name: COLUMN source_read_steps.read; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_read_steps.read IS 'the read';

--
-- Name: COLUMN source_read_steps."position"; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_read_steps."position" IS 'its place in the read: 1 first';

--
-- Name: COLUMN source_read_steps.step; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_read_steps.step IS 'the engine''s id for the step';

--
-- Name: COLUMN source_read_steps.name; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_read_steps.name IS 'the step, in words people understand';

--
-- Name: COLUMN source_read_steps.state; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_read_steps.state IS 'running, done, skipped, or failed';

--
-- Name: COLUMN source_read_steps.why; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_read_steps.why IS 'why it was skipped or failed, in words; NULL otherwise';

--
-- Name: COLUMN source_read_steps.statements; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_read_steps.statements IS 'how many statements it sent the source';

--
-- Name: COLUMN source_read_steps.last_statement; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_read_steps.last_statement IS 'the newest statement it sent, as sent';

--
-- Name: COLUMN source_read_steps.started_at; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_read_steps.started_at IS 'when it began';

--
-- Name: COLUMN source_read_steps.ended_at; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_read_steps.ended_at IS 'when it ended; NULL while it runs';

--
-- Data for Name: source_read_steps; Type: TABLE DATA; Schema: cortex; Owner: cortex_owner
--

COPY cortex.source_read_steps (id, design, read, "position", step, name, state, why, statements, last_statement, started_at, ended_at) FROM stdin;
\.

--
-- Name: source_read_steps source_read_steps_design_id_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.source_read_steps
    ADD CONSTRAINT source_read_steps_design_id_key UNIQUE (design, id);

--
-- Name: source_read_steps source_read_steps_pkey; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.source_read_steps
    ADD CONSTRAINT source_read_steps_pkey PRIMARY KEY (id);

--
-- Name: source_read_steps source_read_steps_read_position_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.source_read_steps
    ADD CONSTRAINT source_read_steps_read_position_key UNIQUE (read, "position");

--
-- Name: source_read_steps_read; Type: INDEX; Schema: cortex; Owner: cortex_owner
--

CREATE INDEX source_read_steps_read ON cortex.source_read_steps USING btree (design, read);

--
-- Name: source_read_steps source_read_steps_design_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.source_read_steps
    ADD CONSTRAINT source_read_steps_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: source_read_steps source_read_steps_design_read_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.source_read_steps
    ADD CONSTRAINT source_read_steps_design_read_fkey FOREIGN KEY (design, read) REFERENCES cortex.source_reads(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: source_read_steps everyone; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY everyone ON cortex.source_read_steps TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

--
-- Name: source_read_steps own_engine; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY own_engine ON cortex.source_read_steps USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

--
-- Name: source_read_steps; Type: ROW SECURITY; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE cortex.source_read_steps ENABLE ROW LEVEL SECURITY;

--
-- Name: TABLE source_read_steps; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT SELECT,INSERT ON TABLE cortex.source_read_steps TO cortex_service;
GRANT SELECT ON TABLE cortex.source_read_steps TO cortex_agent;
GRANT SELECT ON TABLE cortex.source_read_steps TO cortex_reader;

--
-- Name: COLUMN source_read_steps.state; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT UPDATE(state) ON TABLE cortex.source_read_steps TO cortex_service;

--
-- Name: COLUMN source_read_steps.why; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT UPDATE(why) ON TABLE cortex.source_read_steps TO cortex_service;

--
-- Name: COLUMN source_read_steps.statements; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT UPDATE(statements) ON TABLE cortex.source_read_steps TO cortex_service;

--
-- Name: COLUMN source_read_steps.last_statement; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT UPDATE(last_statement) ON TABLE cortex.source_read_steps TO cortex_service;

--
-- Name: COLUMN source_read_steps.ended_at; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT UPDATE(ended_at) ON TABLE cortex.source_read_steps TO cortex_service;

