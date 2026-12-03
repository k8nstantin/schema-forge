--
-- Name: partitionings; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.partitionings (
    id uuid NOT NULL,
    design uuid NOT NULL,
    method text NOT NULL,
    expression text,
    key_algorithm integer,
    partition_count integer,
    sub_method text,
    sub_expression text,
    sub_key_algorithm integer,
    subpartition_count integer,
    CONSTRAINT partitionings_check CHECK ((((sub_method IS NULL) = (sub_expression IS NULL)) OR (sub_method ~~ '%KEY'::text))),
    CONSTRAINT partitionings_key_algorithm_check CHECK ((key_algorithm = ANY (ARRAY[1, 2]))),
    CONSTRAINT partitionings_method_check CHECK ((method = ANY (ARRAY['RANGE'::text, 'RANGE COLUMNS'::text, 'LIST'::text, 'LIST COLUMNS'::text, 'HASH'::text, 'LINEAR HASH'::text, 'KEY'::text, 'LINEAR KEY'::text]))),
    CONSTRAINT partitionings_partition_count_check CHECK ((partition_count >= 1)),
    CONSTRAINT partitionings_sub_key_algorithm_check CHECK ((sub_key_algorithm = ANY (ARRAY[1, 2]))),
    CONSTRAINT partitionings_sub_method_check CHECK ((sub_method = ANY (ARRAY['HASH'::text, 'LINEAR HASH'::text, 'KEY'::text, 'LINEAR KEY'::text]))),
    CONSTRAINT partitionings_subpartition_count_check CHECK ((subpartition_count >= 1))
);


ALTER TABLE engine_mysql.partitionings OWNER TO engine_mysql_owner;

--
-- Name: TABLE partitionings; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.partitionings IS 'how a table is partitioned, and its subpartitions: one row per partitioned table, with the same id as the table.';

--
-- Name: COLUMN partitionings.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.partitionings.id IS 'its table''s cortex object';

--
-- Name: COLUMN partitionings.design; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.partitionings.design IS 'the design';

--
-- Name: COLUMN partitionings.method; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.partitionings.method IS 'PARTITION BY';

--
-- Name: COLUMN partitionings.expression; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.partitionings.expression IS 'the expression or column list it partitions by, as the server writes it';

--
-- Name: COLUMN partitionings.key_algorithm; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.partitionings.key_algorithm IS 'ALGORITHM of a KEY partitioning, where written';

--
-- Name: COLUMN partitionings.partition_count; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.partitionings.partition_count IS 'PARTITIONS n, where the server writes the count and not each partition';

--
-- Name: COLUMN partitionings.sub_method; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.partitionings.sub_method IS 'SUBPARTITION BY, where written';

--
-- Name: COLUMN partitionings.sub_expression; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.partitionings.sub_expression IS 'what it subpartitions by';

--
-- Name: COLUMN partitionings.sub_key_algorithm; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.partitionings.sub_key_algorithm IS 'ALGORITHM of a KEY subpartitioning, where written';

--
-- Name: COLUMN partitionings.subpartition_count; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.partitionings.subpartition_count IS 'SUBPARTITIONS n, where written';

--
-- Data for Name: partitionings; Type: TABLE DATA; Schema: engine_mysql; Owner: engine_mysql_owner
--

COPY engine_mysql.partitionings (id, design, method, expression, key_algorithm, partition_count, sub_method, sub_expression, sub_key_algorithm, subpartition_count) FROM stdin;
\.

--
-- Name: partitionings partitionings_design_id_key; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.partitionings
    ADD CONSTRAINT partitionings_design_id_key UNIQUE (design, id);

--
-- Name: partitionings partitionings_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.partitionings
    ADD CONSTRAINT partitionings_pkey PRIMARY KEY (id);

--
-- Name: partitionings check_flavor; Type: TRIGGER; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE CONSTRAINT TRIGGER check_flavor AFTER INSERT OR UPDATE ON engine_mysql.partitionings DEFERRABLE INITIALLY IMMEDIATE FOR EACH ROW EXECUTE FUNCTION engine_mysql.check_flavor();

--
-- Name: partitionings log_row; Type: TRIGGER; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON engine_mysql.partitionings FOR EACH ROW EXECUTE FUNCTION cortex.log_row();

--
-- Name: partitionings partitionings_design_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.partitionings
    ADD CONSTRAINT partitionings_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: partitionings partitionings_design_id_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.partitionings
    ADD CONSTRAINT partitionings_design_id_fkey FOREIGN KEY (design, id) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: partitionings everyone; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY everyone ON engine_mysql.partitionings TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

--
-- Name: partitionings own_engine; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY own_engine ON engine_mysql.partitionings USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

--
-- Name: partitionings; Type: ROW SECURITY; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE engine_mysql.partitionings ENABLE ROW LEVEL SECURITY;

--
-- Name: TABLE partitionings; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT SELECT ON TABLE engine_mysql.partitionings TO cortex_service;
GRANT SELECT ON TABLE engine_mysql.partitionings TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.partitionings TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.partitionings TO engine_mysql_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.partitionings TO cortex_owner;

