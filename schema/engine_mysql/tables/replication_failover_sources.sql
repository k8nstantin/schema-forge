--
-- Name: replication_failover_sources; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.replication_failover_sources (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    channel uuid NOT NULL,
    kind text NOT NULL,
    host text,
    port integer,
    network_namespace text DEFAULT ''::text NOT NULL,
    weight smallint,
    managed_name text DEFAULT ''::text NOT NULL,
    managed_type text,
    primary_weight smallint,
    secondary_weight smallint,
    CONSTRAINT replication_failover_sources_check CHECK (((kind <> 'source'::text) OR ((host IS NOT NULL) AND (port IS NOT NULL) AND (weight IS NOT NULL) AND (managed_type IS NULL) AND (primary_weight IS NULL) AND (secondary_weight IS NULL)))),
    CONSTRAINT replication_failover_sources_check1 CHECK (((kind <> 'managed_group'::text) OR ((managed_name <> ''::text) AND (managed_type IS NOT NULL) AND (primary_weight IS NOT NULL) AND (secondary_weight IS NOT NULL) AND (host IS NULL) AND (port IS NULL) AND (weight IS NULL)))),
    CONSTRAINT replication_failover_sources_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT replication_failover_sources_kind_check CHECK ((kind = ANY (ARRAY['source'::text, 'managed_group'::text]))),
    CONSTRAINT replication_failover_sources_managed_type_check CHECK ((managed_type = 'GroupReplication'::text)),
    CONSTRAINT replication_failover_sources_port_check CHECK (((port >= 0) AND (port <= 65535))),
    CONSTRAINT replication_failover_sources_primary_weight_check CHECK (((primary_weight >= 1) AND (primary_weight <= 100))),
    CONSTRAINT replication_failover_sources_secondary_weight_check CHECK (((secondary_weight >= 1) AND (secondary_weight <= 100))),
    CONSTRAINT replication_failover_sources_weight_check CHECK (((weight >= 1) AND (weight <= 100)))
);


ALTER TABLE engine_mysql.replication_failover_sources OWNER TO engine_mysql_owner;

--
-- Name: TABLE replication_failover_sources; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.replication_failover_sources IS 'a source a channel may fail over to, or a managed group whose members it follows (mysql.replication_asynchronous_connection_failover and its _managed table, 8.0 and later)';

--
-- Name: COLUMN replication_failover_sources.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_failover_sources.id IS 'a UUIDv7 made with its row';

--
-- Name: COLUMN replication_failover_sources.design; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_failover_sources.design IS 'the design';

--
-- Name: COLUMN replication_failover_sources.channel; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_failover_sources.channel IS 'the channel that fails over';

--
-- Name: COLUMN replication_failover_sources.kind; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_failover_sources.kind IS 'source: one server (asynchronous_connection_failover_add_source); managed_group: a group (asynchronous_connection_failover_add_managed)';

--
-- Name: COLUMN replication_failover_sources.host; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_failover_sources.host IS 'a source''s host; NULL for a managed group';

--
-- Name: COLUMN replication_failover_sources.port; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_failover_sources.port IS 'a source''s port; NULL for a managed group';

--
-- Name: COLUMN replication_failover_sources.network_namespace; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_failover_sources.network_namespace IS 'a source''s network namespace; empty for none';

--
-- Name: COLUMN replication_failover_sources.weight; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_failover_sources.weight IS 'a source''s weight, 1 to 100, the higher preferred; NULL for a managed group';

--
-- Name: COLUMN replication_failover_sources.managed_name; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_failover_sources.managed_name IS 'the managed group''s name (its group replication UUID); a source the server keeps for a managed group carries its name; empty for none';

--
-- Name: COLUMN replication_failover_sources.managed_type; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_failover_sources.managed_type IS 'a managed group''s type: GroupReplication; NULL for a source';

--
-- Name: COLUMN replication_failover_sources.primary_weight; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_failover_sources.primary_weight IS 'a managed group''s weight for its primary (Primary_weight)';

--
-- Name: COLUMN replication_failover_sources.secondary_weight; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_failover_sources.secondary_weight IS 'a managed group''s weight for its secondaries (Secondary_weight)';

--
-- Data for Name: replication_failover_sources; Type: TABLE DATA; Schema: engine_mysql; Owner: engine_mysql_owner
--

COPY engine_mysql.replication_failover_sources (id, design, channel, kind, host, port, network_namespace, weight, managed_name, managed_type, primary_weight, secondary_weight) FROM stdin;
\.

--
-- Name: replication_failover_sources replication_failover_sources_design_channel_kind_host_port__key; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.replication_failover_sources
    ADD CONSTRAINT replication_failover_sources_design_channel_kind_host_port__key UNIQUE NULLS NOT DISTINCT (design, channel, kind, host, port, network_namespace, managed_name);

--
-- Name: replication_failover_sources replication_failover_sources_design_id_key; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.replication_failover_sources
    ADD CONSTRAINT replication_failover_sources_design_id_key UNIQUE (design, id);

--
-- Name: replication_failover_sources replication_failover_sources_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.replication_failover_sources
    ADD CONSTRAINT replication_failover_sources_pkey PRIMARY KEY (id);

--
-- Name: replication_failover_sources log_row; Type: TRIGGER; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON engine_mysql.replication_failover_sources FOR EACH ROW EXECUTE FUNCTION cortex.log_row();

--
-- Name: replication_failover_sources replication_failover_sources_design_channel_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.replication_failover_sources
    ADD CONSTRAINT replication_failover_sources_design_channel_fkey FOREIGN KEY (design, channel) REFERENCES engine_mysql.replication_channels(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: replication_failover_sources replication_failover_sources_design_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.replication_failover_sources
    ADD CONSTRAINT replication_failover_sources_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: replication_failover_sources everyone; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY everyone ON engine_mysql.replication_failover_sources TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

--
-- Name: replication_failover_sources own_engine; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY own_engine ON engine_mysql.replication_failover_sources USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

--
-- Name: replication_failover_sources; Type: ROW SECURITY; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE engine_mysql.replication_failover_sources ENABLE ROW LEVEL SECURITY;

--
-- Name: TABLE replication_failover_sources; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT SELECT ON TABLE engine_mysql.replication_failover_sources TO cortex_service;
GRANT SELECT ON TABLE engine_mysql.replication_failover_sources TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.replication_failover_sources TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.replication_failover_sources TO engine_mysql_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.replication_failover_sources TO cortex_owner;

