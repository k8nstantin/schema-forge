--
-- Name: replication_filters; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.replication_filters (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    instance uuid NOT NULL,
    channel uuid,
    filter_name text NOT NULL,
    rule text NOT NULL,
    configured_by text NOT NULL,
    CONSTRAINT replication_filters_configured_by_check CHECK ((configured_by = ANY (ARRAY['startup_options'::text, 'change_replication_filter'::text]))),
    CONSTRAINT replication_filters_filter_name_check CHECK ((filter_name = ANY (ARRAY['REPLICATE_DO_DB'::text, 'REPLICATE_IGNORE_DB'::text, 'REPLICATE_DO_TABLE'::text, 'REPLICATE_IGNORE_TABLE'::text, 'REPLICATE_WILD_DO_TABLE'::text, 'REPLICATE_WILD_IGNORE_TABLE'::text, 'REPLICATE_REWRITE_DB'::text]))),
    CONSTRAINT replication_filters_id_check CHECK ((uuid_extract_version(id) = 7))
);


ALTER TABLE engine_mysql.replication_filters OWNER TO engine_mysql_owner;

--
-- Name: TABLE replication_filters; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.replication_filters IS 'a replication filter of the instance, for every channel or one (performance_schema.replication_applier_global_filters and replication_applier_filters, 8.0 and later)';

--
-- Name: COLUMN replication_filters.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_filters.id IS 'a UUIDv7 made with its row';

--
-- Name: COLUMN replication_filters.design; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_filters.design IS 'the design';

--
-- Name: COLUMN replication_filters.instance; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_filters.instance IS 'the instance it filters for';

--
-- Name: COLUMN replication_filters.channel; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_filters.channel IS 'the channel it filters; NULL for a global filter, every channel''s';

--
-- Name: COLUMN replication_filters.filter_name; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_filters.filter_name IS 'the filter (REPLICATE_DO_DB, REPLICATE_IGNORE_TABLE, REPLICATE_REWRITE_DB, ...)';

--
-- Name: COLUMN replication_filters.rule; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_filters.rule IS 'its rule, exactly as the server gives it (FILTER_RULE)';

--
-- Name: COLUMN replication_filters.configured_by; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_filters.configured_by IS 'startup_options: a --replicate-* option; change_replication_filter: the statement';

--
-- Data for Name: replication_filters; Type: TABLE DATA; Schema: engine_mysql; Owner: engine_mysql_owner
--

COPY engine_mysql.replication_filters (id, design, instance, channel, filter_name, rule, configured_by) FROM stdin;
\.

--
-- Name: replication_filters replication_filters_design_id_key; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.replication_filters
    ADD CONSTRAINT replication_filters_design_id_key UNIQUE (design, id);

--
-- Name: replication_filters replication_filters_design_instance_channel_filter_name_key; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.replication_filters
    ADD CONSTRAINT replication_filters_design_instance_channel_filter_name_key UNIQUE NULLS NOT DISTINCT (design, instance, channel, filter_name);

--
-- Name: replication_filters replication_filters_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.replication_filters
    ADD CONSTRAINT replication_filters_pkey PRIMARY KEY (id);

--
-- Name: replication_filters log_row; Type: TRIGGER; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON engine_mysql.replication_filters FOR EACH ROW EXECUTE FUNCTION cortex.log_row();

--
-- Name: replication_filters replication_filters_design_channel_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.replication_filters
    ADD CONSTRAINT replication_filters_design_channel_fkey FOREIGN KEY (design, channel) REFERENCES engine_mysql.replication_channels(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: replication_filters replication_filters_design_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.replication_filters
    ADD CONSTRAINT replication_filters_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: replication_filters replication_filters_design_instance_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.replication_filters
    ADD CONSTRAINT replication_filters_design_instance_fkey FOREIGN KEY (design, instance) REFERENCES engine_mysql.instances(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: replication_filters everyone; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY everyone ON engine_mysql.replication_filters TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

--
-- Name: replication_filters own_engine; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY own_engine ON engine_mysql.replication_filters USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

--
-- Name: replication_filters; Type: ROW SECURITY; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE engine_mysql.replication_filters ENABLE ROW LEVEL SECURITY;

--
-- Name: TABLE replication_filters; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT SELECT ON TABLE engine_mysql.replication_filters TO cortex_service;
GRANT SELECT ON TABLE engine_mysql.replication_filters TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.replication_filters TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.replication_filters TO engine_mysql_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.replication_filters TO cortex_owner;

