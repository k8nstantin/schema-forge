--
-- Name: histograms; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.histograms (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    "column" uuid NOT NULL,
    buckets integer NOT NULL,
    auto_update boolean,
    CONSTRAINT histograms_buckets_check CHECK (((buckets >= 1) AND (buckets <= 1024))),
    CONSTRAINT histograms_id_check CHECK ((uuid_extract_version(id) = 7))
);


ALTER TABLE engine_mysql.histograms OWNER TO engine_mysql_owner;

--
-- Name: TABLE histograms; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.histograms IS 'a column''s histogram as asked for (ANALYZE TABLE ... UPDATE HISTOGRAM ON column WITH n BUCKETS [AUTO UPDATE], 8.0 and later): the bucket count and how it is kept; its buckets are statistics of the data, never kept';

--
-- Name: COLUMN histograms.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.histograms.id IS 'a UUIDv7 made with its row';

--
-- Name: COLUMN histograms.design; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.histograms.design IS 'the design';

--
-- Name: COLUMN histograms."column"; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.histograms."column" IS 'the column it is of';

--
-- Name: COLUMN histograms.buckets; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.histograms.buckets IS 'WITH n BUCKETS (the histogram''s number-of-buckets-specified)';

--
-- Name: COLUMN histograms.auto_update; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.histograms.auto_update IS 'AUTO UPDATE: true; MANUAL UPDATE: false (its auto-update, 8.4 and later); NULL before 8.4, which has neither';

--
-- Data for Name: histograms; Type: TABLE DATA; Schema: engine_mysql; Owner: engine_mysql_owner
--

COPY engine_mysql.histograms (id, design, "column", buckets, auto_update) FROM stdin;
\.

--
-- Name: histograms histograms_design_column_key; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.histograms
    ADD CONSTRAINT histograms_design_column_key UNIQUE (design, "column") DEFERRABLE INITIALLY DEFERRED;

--
-- Name: histograms histograms_design_id_key; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.histograms
    ADD CONSTRAINT histograms_design_id_key UNIQUE (design, id);

--
-- Name: histograms histograms_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.histograms
    ADD CONSTRAINT histograms_pkey PRIMARY KEY (id);

--
-- Name: histograms log_row; Type: TRIGGER; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON engine_mysql.histograms FOR EACH ROW EXECUTE FUNCTION cortex.log_row();

--
-- Name: histograms histograms_design_column_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.histograms
    ADD CONSTRAINT histograms_design_column_fkey FOREIGN KEY (design, "column") REFERENCES cortex.columns(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: histograms histograms_design_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.histograms
    ADD CONSTRAINT histograms_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: histograms everyone; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY everyone ON engine_mysql.histograms TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

--
-- Name: histograms; Type: ROW SECURITY; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE engine_mysql.histograms ENABLE ROW LEVEL SECURITY;

--
-- Name: histograms own_engine; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY own_engine ON engine_mysql.histograms USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

--
-- Name: TABLE histograms; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT SELECT ON TABLE engine_mysql.histograms TO cortex_service;
GRANT SELECT ON TABLE engine_mysql.histograms TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.histograms TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.histograms TO engine_mysql_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.histograms TO cortex_owner;

