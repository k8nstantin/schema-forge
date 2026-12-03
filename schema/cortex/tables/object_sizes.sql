--
-- Name: object_sizes; Type: TABLE; Schema: cortex; Owner: cortex_owner
--

CREATE TABLE cortex.object_sizes (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    read uuid NOT NULL,
    object uuid NOT NULL,
    rows_estimate bigint,
    data_bytes bigint,
    index_bytes bigint,
    as_of timestamp with time zone,
    CONSTRAINT object_sizes_data_bytes_check CHECK ((data_bytes >= 0)),
    CONSTRAINT object_sizes_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT object_sizes_index_bytes_check CHECK ((index_bytes >= 0)),
    CONSTRAINT object_sizes_rows_estimate_check CHECK ((rows_estimate >= 0))
);


ALTER TABLE cortex.object_sizes OWNER TO cortex_owner;

--
-- Name: TABLE object_sizes; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON TABLE cortex.object_sizes IS 'an object''s size as the server estimated it at an extract (the size layer): rows and bytes, with the age of the estimate; never counted, never analysed';

--
-- Name: COLUMN object_sizes.id; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.object_sizes.id IS 'a UUIDv7 made with its row';

--
-- Name: COLUMN object_sizes.design; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.object_sizes.design IS 'the design';

--
-- Name: COLUMN object_sizes.read; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.object_sizes.read IS 'the extract that read it';

--
-- Name: COLUMN object_sizes.object; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.object_sizes.object IS 'the object (a table, a partitioned table)';

--
-- Name: COLUMN object_sizes.rows_estimate; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.object_sizes.rows_estimate IS 'its rows as the server estimates them; NULL where the server gives none';

--
-- Name: COLUMN object_sizes.data_bytes; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.object_sizes.data_bytes IS 'its data''s bytes as the server gives them';

--
-- Name: COLUMN object_sizes.index_bytes; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.object_sizes.index_bytes IS 'its indexes'' bytes as the server gives them';

--
-- Name: COLUMN object_sizes.as_of; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.object_sizes.as_of IS 'when the server last updated the estimate; NULL where it does not say';

--
-- Data for Name: object_sizes; Type: TABLE DATA; Schema: cortex; Owner: cortex_owner
--

COPY cortex.object_sizes (id, design, read, object, rows_estimate, data_bytes, index_bytes, as_of) FROM stdin;
\.

--
-- Name: object_sizes object_sizes_design_id_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.object_sizes
    ADD CONSTRAINT object_sizes_design_id_key UNIQUE (design, id);

--
-- Name: object_sizes object_sizes_pkey; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.object_sizes
    ADD CONSTRAINT object_sizes_pkey PRIMARY KEY (id);

--
-- Name: object_sizes object_sizes_read_object_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.object_sizes
    ADD CONSTRAINT object_sizes_read_object_key UNIQUE (read, object);

--
-- Name: object_sizes object_sizes_design_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.object_sizes
    ADD CONSTRAINT object_sizes_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: object_sizes object_sizes_design_object_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.object_sizes
    ADD CONSTRAINT object_sizes_design_object_fkey FOREIGN KEY (design, object) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: object_sizes object_sizes_design_read_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.object_sizes
    ADD CONSTRAINT object_sizes_design_read_fkey FOREIGN KEY (design, read) REFERENCES cortex.source_reads(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: object_sizes everyone; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY everyone ON cortex.object_sizes TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

--
-- Name: object_sizes; Type: ROW SECURITY; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE cortex.object_sizes ENABLE ROW LEVEL SECURITY;

--
-- Name: object_sizes own_engine; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY own_engine ON cortex.object_sizes USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

--
-- Name: TABLE object_sizes; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT SELECT,INSERT ON TABLE cortex.object_sizes TO cortex_service;
GRANT SELECT ON TABLE cortex.object_sizes TO cortex_agent;
GRANT SELECT ON TABLE cortex.object_sizes TO cortex_reader;

