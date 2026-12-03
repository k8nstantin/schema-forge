--
-- Name: index_activity; Type: TABLE; Schema: cortex; Owner: cortex_owner
--

CREATE TABLE cortex.index_activity (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    read uuid NOT NULL,
    index uuid NOT NULL,
    reads bigint NOT NULL,
    since timestamp with time zone,
    CONSTRAINT index_activity_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT index_activity_reads_check CHECK ((reads >= 0))
);


ALTER TABLE cortex.index_activity OWNER TO cortex_owner;

--
-- Name: TABLE index_activity; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON TABLE cortex.index_activity IS 'how often an index was read since the server''s counters started, read at an extract (the activity layer): an index not read is a candidate to look at, never to drop on that alone';

--
-- Name: COLUMN index_activity.id; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.index_activity.id IS 'a UUIDv7 made with its row';

--
-- Name: COLUMN index_activity.design; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.index_activity.design IS 'the design';

--
-- Name: COLUMN index_activity.read; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.index_activity.read IS 'the extract that read it';

--
-- Name: COLUMN index_activity.index; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.index_activity.index IS 'the index';

--
-- Name: COLUMN index_activity.reads; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.index_activity.reads IS 'how many times it was read';

--
-- Name: COLUMN index_activity.since; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.index_activity.since IS 'since when the server counted';

--
-- Data for Name: index_activity; Type: TABLE DATA; Schema: cortex; Owner: cortex_owner
--

COPY cortex.index_activity (id, design, read, index, reads, since) FROM stdin;
\.

--
-- Name: index_activity index_activity_design_id_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.index_activity
    ADD CONSTRAINT index_activity_design_id_key UNIQUE (design, id);

--
-- Name: index_activity index_activity_pkey; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.index_activity
    ADD CONSTRAINT index_activity_pkey PRIMARY KEY (id);

--
-- Name: index_activity index_activity_read_index_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.index_activity
    ADD CONSTRAINT index_activity_read_index_key UNIQUE (read, index);

--
-- Name: index_activity index_activity_design_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.index_activity
    ADD CONSTRAINT index_activity_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: index_activity index_activity_design_index_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.index_activity
    ADD CONSTRAINT index_activity_design_index_fkey FOREIGN KEY (design, index) REFERENCES cortex.indexes(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: index_activity index_activity_design_read_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.index_activity
    ADD CONSTRAINT index_activity_design_read_fkey FOREIGN KEY (design, read) REFERENCES cortex.source_reads(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: index_activity everyone; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY everyone ON cortex.index_activity TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

--
-- Name: index_activity; Type: ROW SECURITY; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE cortex.index_activity ENABLE ROW LEVEL SECURITY;

--
-- Name: index_activity own_engine; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY own_engine ON cortex.index_activity USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

--
-- Name: TABLE index_activity; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT SELECT,INSERT ON TABLE cortex.index_activity TO cortex_service;
GRANT SELECT ON TABLE cortex.index_activity TO cortex_agent;
GRANT SELECT ON TABLE cortex.index_activity TO cortex_reader;

