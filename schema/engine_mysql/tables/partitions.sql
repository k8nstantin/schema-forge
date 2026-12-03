--
-- Name: partitions; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.partitions (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    partitioning uuid NOT NULL,
    parent uuid,
    "position" integer NOT NULL,
    name text NOT NULL,
    "values" text,
    engine text,
    comment text,
    data_directory text,
    index_directory text,
    max_rows bigint,
    min_rows bigint,
    tablespace text,
    flavor_options jsonb DEFAULT '{}'::jsonb NOT NULL,
    CONSTRAINT partitions_flavor_options_check CHECK ((jsonb_typeof(flavor_options) = 'object'::text)),
    CONSTRAINT partitions_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT partitions_name_check CHECK ((length(name) >= 1)),
    CONSTRAINT partitions_position_check CHECK (("position" >= 1))
);


ALTER TABLE engine_mysql.partitions OWNER TO engine_mysql_owner;

--
-- Name: TABLE partitions; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.partitions IS 'the partitions of a partitioned table in order, and each one''s subpartitions under it, with the options each writes.';

--
-- Name: COLUMN partitions.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.partitions.id IS 'a UUIDv7 made with its row';

--
-- Name: COLUMN partitions.design; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.partitions.design IS 'the design';

--
-- Name: COLUMN partitions.partitioning; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.partitions.partitioning IS 'the table''s partitioning';

--
-- Name: COLUMN partitions.parent; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.partitions.parent IS 'for a subpartition, its partition; NULL for a partition';

--
-- Name: COLUMN partitions."position"; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.partitions."position" IS 'its place among its siblings, as the server orders them';

--
-- Name: COLUMN partitions.name; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.partitions.name IS 'as the server names it (p0)';

--
-- Name: COLUMN partitions."values"; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.partitions."values" IS 'VALUES LESS THAN (...) or VALUES IN (...), as written; NULL for HASH and KEY';

--
-- Name: COLUMN partitions.engine; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.partitions.engine IS 'ENGINE, where written';

--
-- Name: COLUMN partitions.comment; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.partitions.comment IS 'COMMENT, where written';

--
-- Name: COLUMN partitions.data_directory; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.partitions.data_directory IS 'DATA DIRECTORY, where written';

--
-- Name: COLUMN partitions.index_directory; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.partitions.index_directory IS 'INDEX DIRECTORY, where written';

--
-- Name: COLUMN partitions.max_rows; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.partitions.max_rows IS 'MAX_ROWS, where written';

--
-- Name: COLUMN partitions.min_rows; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.partitions.min_rows IS 'MIN_ROWS, where written';

--
-- Name: COLUMN partitions.tablespace; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.partitions.tablespace IS 'TABLESPACE, where written';

--
-- Name: COLUMN partitions.flavor_options; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.partitions.flavor_options IS 'what only its flavor says of it, by the keys its flavor declares';

--
-- Data for Name: partitions; Type: TABLE DATA; Schema: engine_mysql; Owner: engine_mysql_owner
--

COPY engine_mysql.partitions (id, design, partitioning, parent, "position", name, "values", engine, comment, data_directory, index_directory, max_rows, min_rows, tablespace, flavor_options) FROM stdin;
\.

--
-- Name: partitions partitions_design_id_key; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.partitions
    ADD CONSTRAINT partitions_design_id_key UNIQUE (design, id);

--
-- Name: partitions partitions_partitioning_name_key; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.partitions
    ADD CONSTRAINT partitions_partitioning_name_key UNIQUE (partitioning, name) DEFERRABLE INITIALLY DEFERRED;

--
-- Name: partitions partitions_partitioning_parent_position_key; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.partitions
    ADD CONSTRAINT partitions_partitioning_parent_position_key UNIQUE NULLS NOT DISTINCT (partitioning, parent, "position") DEFERRABLE INITIALLY DEFERRED;

--
-- Name: partitions partitions_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.partitions
    ADD CONSTRAINT partitions_pkey PRIMARY KEY (id);

--
-- Name: partitions_parent; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX partitions_parent ON engine_mysql.partitions USING btree (design, parent);

--
-- Name: partitions_partitioning; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX partitions_partitioning ON engine_mysql.partitions USING btree (design, partitioning);

--
-- Name: partitions check_flavor; Type: TRIGGER; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE CONSTRAINT TRIGGER check_flavor AFTER INSERT OR UPDATE ON engine_mysql.partitions DEFERRABLE INITIALLY IMMEDIATE FOR EACH ROW EXECUTE FUNCTION engine_mysql.check_flavor();

--
-- Name: partitions log_row; Type: TRIGGER; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON engine_mysql.partitions FOR EACH ROW EXECUTE FUNCTION cortex.log_row();

--
-- Name: partitions partitions_design_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.partitions
    ADD CONSTRAINT partitions_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: partitions partitions_design_parent_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.partitions
    ADD CONSTRAINT partitions_design_parent_fkey FOREIGN KEY (design, parent) REFERENCES engine_mysql.partitions(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: partitions partitions_design_partitioning_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.partitions
    ADD CONSTRAINT partitions_design_partitioning_fkey FOREIGN KEY (design, partitioning) REFERENCES engine_mysql.partitionings(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: partitions everyone; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY everyone ON engine_mysql.partitions TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

--
-- Name: partitions own_engine; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY own_engine ON engine_mysql.partitions USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

--
-- Name: partitions; Type: ROW SECURITY; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE engine_mysql.partitions ENABLE ROW LEVEL SECURITY;

--
-- Name: TABLE partitions; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT SELECT ON TABLE engine_mysql.partitions TO cortex_service;
GRANT SELECT ON TABLE engine_mysql.partitions TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.partitions TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.partitions TO engine_mysql_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.partitions TO cortex_owner;

