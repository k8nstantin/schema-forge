--
-- Name: tables; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.tables (
    id uuid NOT NULL,
    design uuid NOT NULL,
    engine text NOT NULL,
    "collation" text NOT NULL,
    row_format text,
    auto_increment bigint,
    avg_row_length bigint,
    min_rows bigint,
    max_rows bigint,
    pack_keys text,
    checksum boolean,
    delay_key_write boolean,
    key_block_size integer,
    stats_persistent text,
    stats_auto_recalc text,
    stats_sample_pages text,
    compression text,
    encryption boolean,
    tablespace text,
    storage text,
    data_directory text,
    index_directory text,
    autoextend_size text,
    engine_attribute text,
    secondary_engine text,
    secondary_engine_attribute text,
    insert_method text,
    connection text,
    flavor_options jsonb DEFAULT '{}'::jsonb NOT NULL,
    CONSTRAINT tables_auto_increment_check CHECK ((auto_increment >= 1)),
    CONSTRAINT tables_check CHECK (((insert_method IS NULL) OR (engine = 'MRG_MYISAM'::text))),
    CONSTRAINT tables_engine_check CHECK ((length(engine) >= 1)),
    CONSTRAINT tables_flavor_options_check CHECK ((jsonb_typeof(flavor_options) = 'object'::text)),
    CONSTRAINT tables_insert_method_check CHECK ((insert_method = ANY (ARRAY['NO'::text, 'FIRST'::text, 'LAST'::text]))),
    CONSTRAINT tables_key_block_size_check CHECK ((key_block_size > 0)),
    CONSTRAINT tables_pack_keys_check CHECK ((pack_keys = ANY (ARRAY['0'::text, '1'::text, 'DEFAULT'::text]))),
    CONSTRAINT tables_stats_auto_recalc_check CHECK ((stats_auto_recalc = ANY (ARRAY['0'::text, '1'::text, 'DEFAULT'::text]))),
    CONSTRAINT tables_stats_persistent_check CHECK ((stats_persistent = ANY (ARRAY['0'::text, '1'::text, 'DEFAULT'::text]))),
    CONSTRAINT tables_storage_check CHECK ((storage = ANY (ARRAY['DISK'::text, 'MEMORY'::text])))
);


ALTER TABLE engine_mysql.tables OWNER TO engine_mysql_owner;

--
-- Name: TABLE tables; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.tables IS 'a table, with every table option MySQL 5.7 to 9.7 writes, each only where its statement writes it (SHOW CREATE TABLE); its columns, keys and indexes are the cortex''s, with their MySQL details beside them.';

--
-- Name: COLUMN tables.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.tables.id IS 'its cortex object';

--
-- Name: COLUMN tables.design; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.tables.design IS 'the design';

--
-- Name: COLUMN tables.engine; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.tables.engine IS 'its storage engine as the server names it (InnoDB, MyISAM, MRG_MYISAM, MEMORY, ARCHIVE, CSV, BLACKHOLE, FEDERATED)';

--
-- Name: COLUMN tables."collation"; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.tables."collation" IS 'its default collation; its character set is the collation''s';

--
-- Name: COLUMN tables.row_format; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.tables.row_format IS 'ROW_FORMAT, where written (DYNAMIC, COMPACT, COMPRESSED, REDUNDANT, FIXED)';

--
-- Name: COLUMN tables.auto_increment; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.tables.auto_increment IS 'the next AUTO_INCREMENT value the statement writes; NULL where not written';

--
-- Name: COLUMN tables.avg_row_length; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.tables.avg_row_length IS 'AVG_ROW_LENGTH, where written';

--
-- Name: COLUMN tables.min_rows; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.tables.min_rows IS 'MIN_ROWS, where written';

--
-- Name: COLUMN tables.max_rows; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.tables.max_rows IS 'MAX_ROWS, where written';

--
-- Name: COLUMN tables.pack_keys; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.tables.pack_keys IS 'PACK_KEYS, where written';

--
-- Name: COLUMN tables.checksum; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.tables.checksum IS 'CHECKSUM, where written';

--
-- Name: COLUMN tables.delay_key_write; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.tables.delay_key_write IS 'DELAY_KEY_WRITE, where written';

--
-- Name: COLUMN tables.key_block_size; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.tables.key_block_size IS 'KEY_BLOCK_SIZE, where written';

--
-- Name: COLUMN tables.stats_persistent; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.tables.stats_persistent IS 'STATS_PERSISTENT, where written';

--
-- Name: COLUMN tables.stats_auto_recalc; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.tables.stats_auto_recalc IS 'STATS_AUTO_RECALC, where written';

--
-- Name: COLUMN tables.stats_sample_pages; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.tables.stats_sample_pages IS 'STATS_SAMPLE_PAGES, where written (a number or DEFAULT)';

--
-- Name: COLUMN tables.compression; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.tables.compression IS 'COMPRESSION, where written (zlib, lz4, none)';

--
-- Name: COLUMN tables.encryption; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.tables.encryption IS 'ENCRYPTION, where written';

--
-- Name: COLUMN tables.tablespace; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.tables.tablespace IS 'TABLESPACE, where written: a tablespace of the server, or innodb_system, innodb_file_per_table';

--
-- Name: COLUMN tables.storage; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.tables.storage IS 'STORAGE with its tablespace, where written';

--
-- Name: COLUMN tables.data_directory; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.tables.data_directory IS 'DATA DIRECTORY, where written';

--
-- Name: COLUMN tables.index_directory; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.tables.index_directory IS 'INDEX DIRECTORY, where written';

--
-- Name: COLUMN tables.autoextend_size; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.tables.autoextend_size IS 'AUTOEXTEND_SIZE, where written (8.0.23 and later)';

--
-- Name: COLUMN tables.engine_attribute; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.tables.engine_attribute IS 'ENGINE_ATTRIBUTE, a JSON text, where written (8.0.21 and later)';

--
-- Name: COLUMN tables.secondary_engine; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.tables.secondary_engine IS 'SECONDARY_ENGINE, where written';

--
-- Name: COLUMN tables.secondary_engine_attribute; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.tables.secondary_engine_attribute IS 'SECONDARY_ENGINE_ATTRIBUTE, where written';

--
-- Name: COLUMN tables.insert_method; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.tables.insert_method IS 'a MERGE table''s INSERT_METHOD; its tables are its dependencies, in order';

--
-- Name: COLUMN tables.connection; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.tables.connection IS 'a FEDERATED table''s CONNECTION through a server: its name, and the remote table where named (server/table); a connection string is never kept, it may carry a password';

--
-- Name: COLUMN tables.flavor_options; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.tables.flavor_options IS 'what only its flavor says of it, by the keys its flavor declares';

--
-- Data for Name: tables; Type: TABLE DATA; Schema: engine_mysql; Owner: engine_mysql_owner
--

COPY engine_mysql.tables (id, design, engine, "collation", row_format, auto_increment, avg_row_length, min_rows, max_rows, pack_keys, checksum, delay_key_write, key_block_size, stats_persistent, stats_auto_recalc, stats_sample_pages, compression, encryption, tablespace, storage, data_directory, index_directory, autoextend_size, engine_attribute, secondary_engine, secondary_engine_attribute, insert_method, connection, flavor_options) FROM stdin;
\.

--
-- Name: tables tables_design_id_key; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.tables
    ADD CONSTRAINT tables_design_id_key UNIQUE (design, id);

--
-- Name: tables tables_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.tables
    ADD CONSTRAINT tables_pkey PRIMARY KEY (id);

--
-- Name: tables check_flavor; Type: TRIGGER; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE CONSTRAINT TRIGGER check_flavor AFTER INSERT OR UPDATE ON engine_mysql.tables DEFERRABLE INITIALLY IMMEDIATE FOR EACH ROW EXECUTE FUNCTION engine_mysql.check_flavor();

--
-- Name: tables log_row; Type: TRIGGER; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON engine_mysql.tables FOR EACH ROW EXECUTE FUNCTION cortex.log_row();

--
-- Name: tables tables_design_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.tables
    ADD CONSTRAINT tables_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: tables tables_design_id_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.tables
    ADD CONSTRAINT tables_design_id_fkey FOREIGN KEY (design, id) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: tables everyone; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY everyone ON engine_mysql.tables TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

--
-- Name: tables own_engine; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY own_engine ON engine_mysql.tables USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

--
-- Name: tables; Type: ROW SECURITY; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE engine_mysql.tables ENABLE ROW LEVEL SECURITY;

--
-- Name: TABLE tables; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT SELECT ON TABLE engine_mysql.tables TO cortex_service;
GRANT SELECT ON TABLE engine_mysql.tables TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.tables TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.tables TO engine_mysql_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.tables TO cortex_owner;

