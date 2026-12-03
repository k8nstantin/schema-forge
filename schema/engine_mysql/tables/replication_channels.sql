--
-- Name: replication_channels; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.replication_channels (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    instance uuid NOT NULL,
    channel_name text DEFAULT ''::text NOT NULL,
    host text,
    port integer,
    user_name text,
    network_interface text,
    network_namespace text,
    auto_position boolean DEFAULT false NOT NULL,
    ssl_allowed text,
    ssl_ca_file text,
    ssl_ca_path text,
    ssl_certificate text,
    ssl_cipher text,
    ssl_key text,
    ssl_verify_server_certificate boolean,
    ssl_crl_file text,
    ssl_crl_path text,
    tls_version text,
    tls_ciphersuites text,
    public_key_path text,
    get_public_key boolean,
    connection_retry_interval integer,
    connection_retry_count bigint,
    heartbeat_interval numeric(10,3),
    compression_algorithms text,
    zstd_compression_level integer,
    source_connection_auto_failover boolean,
    gtid_only boolean,
    desired_delay integer,
    privilege_checks_user text,
    require_row_format boolean,
    require_table_primary_key_check text,
    assign_gtids_to_anonymous_transactions text,
    CONSTRAINT replication_channels_assign_gtids_to_anonymous_transactio_check CHECK ((assign_gtids_to_anonymous_transactions ~ '^(OFF|LOCAL|[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})$'::text)),
    CONSTRAINT replication_channels_connection_retry_count_check CHECK ((connection_retry_count >= 0)),
    CONSTRAINT replication_channels_connection_retry_interval_check CHECK ((connection_retry_interval >= 0)),
    CONSTRAINT replication_channels_desired_delay_check CHECK ((desired_delay >= 0)),
    CONSTRAINT replication_channels_heartbeat_interval_check CHECK ((heartbeat_interval >= (0)::numeric)),
    CONSTRAINT replication_channels_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT replication_channels_port_check CHECK (((port >= 0) AND (port <= 65535))),
    CONSTRAINT replication_channels_require_table_primary_key_check_check CHECK ((require_table_primary_key_check = ANY (ARRAY['STREAM'::text, 'ON'::text, 'OFF'::text, 'GENERATE'::text]))),
    CONSTRAINT replication_channels_ssl_allowed_check CHECK ((ssl_allowed = ANY (ARRAY['YES'::text, 'NO'::text, 'IGNORED'::text])))
);


ALTER TABLE engine_mysql.replication_channels OWNER TO engine_mysql_owner;

--
-- Name: TABLE replication_channels; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.replication_channels IS 'a replication channel of the instance (CHANGE REPLICATION SOURCE TO, CHANGE MASTER TO on 5.7, FOR CHANNEL): its source and how it connects and applies, as performance_schema.replication_connection_configuration and replication_applier_configuration give it; never its password';

--
-- Name: COLUMN replication_channels.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_channels.id IS 'a UUIDv7 made with its row';

--
-- Name: COLUMN replication_channels.design; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_channels.design IS 'the design';

--
-- Name: COLUMN replication_channels.instance; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_channels.instance IS 'the instance that replicates';

--
-- Name: COLUMN replication_channels.channel_name; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_channels.channel_name IS 'FOR CHANNEL; empty for the default channel';

--
-- Name: COLUMN replication_channels.host; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_channels.host IS 'SOURCE_HOST';

--
-- Name: COLUMN replication_channels.port; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_channels.port IS 'SOURCE_PORT';

--
-- Name: COLUMN replication_channels.user_name; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_channels.user_name IS 'SOURCE_USER; its SOURCE_PASSWORD is never kept';

--
-- Name: COLUMN replication_channels.network_interface; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_channels.network_interface IS 'SOURCE_BIND';

--
-- Name: COLUMN replication_channels.network_namespace; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_channels.network_namespace IS 'NETWORK_NAMESPACE (8.0 and later)';

--
-- Name: COLUMN replication_channels.auto_position; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_channels.auto_position IS 'SOURCE_AUTO_POSITION: GTID auto-positioning';

--
-- Name: COLUMN replication_channels.ssl_allowed; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_channels.ssl_allowed IS 'SOURCE_SSL: YES, NO, or IGNORED where the server has no SSL';

--
-- Name: COLUMN replication_channels.ssl_ca_file; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_channels.ssl_ca_file IS 'SOURCE_SSL_CA';

--
-- Name: COLUMN replication_channels.ssl_ca_path; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_channels.ssl_ca_path IS 'SOURCE_SSL_CAPATH';

--
-- Name: COLUMN replication_channels.ssl_certificate; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_channels.ssl_certificate IS 'SOURCE_SSL_CERT';

--
-- Name: COLUMN replication_channels.ssl_cipher; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_channels.ssl_cipher IS 'SOURCE_SSL_CIPHER';

--
-- Name: COLUMN replication_channels.ssl_key; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_channels.ssl_key IS 'SOURCE_SSL_KEY';

--
-- Name: COLUMN replication_channels.ssl_verify_server_certificate; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_channels.ssl_verify_server_certificate IS 'SOURCE_SSL_VERIFY_SERVER_CERT';

--
-- Name: COLUMN replication_channels.ssl_crl_file; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_channels.ssl_crl_file IS 'SOURCE_SSL_CRL';

--
-- Name: COLUMN replication_channels.ssl_crl_path; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_channels.ssl_crl_path IS 'SOURCE_SSL_CRLPATH';

--
-- Name: COLUMN replication_channels.tls_version; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_channels.tls_version IS 'SOURCE_TLS_VERSION';

--
-- Name: COLUMN replication_channels.tls_ciphersuites; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_channels.tls_ciphersuites IS 'SOURCE_TLS_CIPHERSUITES (8.0 and later)';

--
-- Name: COLUMN replication_channels.public_key_path; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_channels.public_key_path IS 'SOURCE_PUBLIC_KEY_PATH (8.0 and later)';

--
-- Name: COLUMN replication_channels.get_public_key; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_channels.get_public_key IS 'GET_SOURCE_PUBLIC_KEY (8.0 and later)';

--
-- Name: COLUMN replication_channels.connection_retry_interval; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_channels.connection_retry_interval IS 'SOURCE_CONNECT_RETRY, in seconds';

--
-- Name: COLUMN replication_channels.connection_retry_count; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_channels.connection_retry_count IS 'SOURCE_RETRY_COUNT';

--
-- Name: COLUMN replication_channels.heartbeat_interval; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_channels.heartbeat_interval IS 'SOURCE_HEARTBEAT_PERIOD, in seconds';

--
-- Name: COLUMN replication_channels.compression_algorithms; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_channels.compression_algorithms IS 'SOURCE_COMPRESSION_ALGORITHMS (8.0 and later)';

--
-- Name: COLUMN replication_channels.zstd_compression_level; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_channels.zstd_compression_level IS 'SOURCE_ZSTD_COMPRESSION_LEVEL (8.0 and later)';

--
-- Name: COLUMN replication_channels.source_connection_auto_failover; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_channels.source_connection_auto_failover IS 'SOURCE_CONNECTION_AUTO_FAILOVER (8.0 and later)';

--
-- Name: COLUMN replication_channels.gtid_only; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_channels.gtid_only IS 'GTID_ONLY (8.0 and later)';

--
-- Name: COLUMN replication_channels.desired_delay; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_channels.desired_delay IS 'SOURCE_DELAY, in seconds';

--
-- Name: COLUMN replication_channels.privilege_checks_user; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_channels.privilege_checks_user IS 'PRIVILEGE_CHECKS_USER, the account the applier checks privileges as (8.0 and later)';

--
-- Name: COLUMN replication_channels.require_row_format; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_channels.require_row_format IS 'REQUIRE_ROW_FORMAT (8.0 and later)';

--
-- Name: COLUMN replication_channels.require_table_primary_key_check; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_channels.require_table_primary_key_check IS 'REQUIRE_TABLE_PRIMARY_KEY_CHECK: STREAM, ON, OFF or GENERATE (8.0 and later)';

--
-- Name: COLUMN replication_channels.assign_gtids_to_anonymous_transactions; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_channels.assign_gtids_to_anonymous_transactions IS 'ASSIGN_GTIDS_TO_ANONYMOUS_TRANSACTIONS: OFF, LOCAL, or the UUID it assigns them (8.0 and later)';

--
-- Data for Name: replication_channels; Type: TABLE DATA; Schema: engine_mysql; Owner: engine_mysql_owner
--

COPY engine_mysql.replication_channels (id, design, instance, channel_name, host, port, user_name, network_interface, network_namespace, auto_position, ssl_allowed, ssl_ca_file, ssl_ca_path, ssl_certificate, ssl_cipher, ssl_key, ssl_verify_server_certificate, ssl_crl_file, ssl_crl_path, tls_version, tls_ciphersuites, public_key_path, get_public_key, connection_retry_interval, connection_retry_count, heartbeat_interval, compression_algorithms, zstd_compression_level, source_connection_auto_failover, gtid_only, desired_delay, privilege_checks_user, require_row_format, require_table_primary_key_check, assign_gtids_to_anonymous_transactions) FROM stdin;
\.

--
-- Name: replication_channels replication_channels_design_id_key; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.replication_channels
    ADD CONSTRAINT replication_channels_design_id_key UNIQUE (design, id);

--
-- Name: replication_channels replication_channels_design_instance_channel_name_key; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.replication_channels
    ADD CONSTRAINT replication_channels_design_instance_channel_name_key UNIQUE (design, instance, channel_name) DEFERRABLE INITIALLY DEFERRED;

--
-- Name: replication_channels replication_channels_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.replication_channels
    ADD CONSTRAINT replication_channels_pkey PRIMARY KEY (id);

--
-- Name: replication_channels log_row; Type: TRIGGER; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON engine_mysql.replication_channels FOR EACH ROW EXECUTE FUNCTION cortex.log_row();

--
-- Name: replication_channels replication_channels_design_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.replication_channels
    ADD CONSTRAINT replication_channels_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: replication_channels replication_channels_design_instance_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.replication_channels
    ADD CONSTRAINT replication_channels_design_instance_fkey FOREIGN KEY (design, instance) REFERENCES engine_mysql.instances(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: replication_channels everyone; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY everyone ON engine_mysql.replication_channels TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

--
-- Name: replication_channels own_engine; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY own_engine ON engine_mysql.replication_channels USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

--
-- Name: replication_channels; Type: ROW SECURITY; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE engine_mysql.replication_channels ENABLE ROW LEVEL SECURITY;

--
-- Name: TABLE replication_channels; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT SELECT ON TABLE engine_mysql.replication_channels TO cortex_service;
GRANT SELECT ON TABLE engine_mysql.replication_channels TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.replication_channels TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.replication_channels TO engine_mysql_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.replication_channels TO cortex_owner;

