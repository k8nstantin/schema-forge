--
-- Name: source_read_counts; Type: TABLE; Schema: cortex; Owner: cortex_owner
--

CREATE TABLE cortex.source_read_counts (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    step uuid NOT NULL,
    "position" integer NOT NULL,
    label text NOT NULL,
    value integer NOT NULL,
    CONSTRAINT source_read_counts_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT source_read_counts_label_check CHECK ((length(label) >= 1)),
    CONSTRAINT source_read_counts_position_check CHECK (("position" >= 1)),
    CONSTRAINT source_read_counts_value_check CHECK ((value >= 0))
);


ALTER TABLE cortex.source_read_counts OWNER TO cortex_owner;

--
-- Name: TABLE source_read_counts; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON TABLE cortex.source_read_counts IS 'what a step of a read gathered, counted (tables, views, foreign keys)';

--
-- Name: COLUMN source_read_counts.id; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_read_counts.id IS 'a UUIDv7 made with its row';

--
-- Name: COLUMN source_read_counts.design; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_read_counts.design IS 'the design';

--
-- Name: COLUMN source_read_counts.step; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_read_counts.step IS 'the step';

--
-- Name: COLUMN source_read_counts."position"; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_read_counts."position" IS 'its place among the step''s counts';

--
-- Name: COLUMN source_read_counts.label; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_read_counts.label IS 'what is counted, in words (tables)';

--
-- Name: COLUMN source_read_counts.value; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_read_counts.value IS 'how many';

--
-- Data for Name: source_read_counts; Type: TABLE DATA; Schema: cortex; Owner: cortex_owner
--

COPY cortex.source_read_counts (id, design, step, "position", label, value) FROM stdin;
\.

--
-- Name: source_read_counts source_read_counts_design_id_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.source_read_counts
    ADD CONSTRAINT source_read_counts_design_id_key UNIQUE (design, id);

--
-- Name: source_read_counts source_read_counts_pkey; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.source_read_counts
    ADD CONSTRAINT source_read_counts_pkey PRIMARY KEY (id);

--
-- Name: source_read_counts source_read_counts_step_position_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.source_read_counts
    ADD CONSTRAINT source_read_counts_step_position_key UNIQUE (step, "position");

--
-- Name: source_read_counts_step; Type: INDEX; Schema: cortex; Owner: cortex_owner
--

CREATE INDEX source_read_counts_step ON cortex.source_read_counts USING btree (design, step);

--
-- Name: source_read_counts source_read_counts_design_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.source_read_counts
    ADD CONSTRAINT source_read_counts_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: source_read_counts source_read_counts_design_step_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.source_read_counts
    ADD CONSTRAINT source_read_counts_design_step_fkey FOREIGN KEY (design, step) REFERENCES cortex.source_read_steps(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: source_read_counts everyone; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY everyone ON cortex.source_read_counts TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

--
-- Name: source_read_counts own_engine; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY own_engine ON cortex.source_read_counts USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

--
-- Name: source_read_counts; Type: ROW SECURITY; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE cortex.source_read_counts ENABLE ROW LEVEL SECURITY;

--
-- Name: TABLE source_read_counts; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT SELECT,INSERT ON TABLE cortex.source_read_counts TO cortex_service;
GRANT SELECT ON TABLE cortex.source_read_counts TO cortex_agent;
GRANT SELECT ON TABLE cortex.source_read_counts TO cortex_reader;

