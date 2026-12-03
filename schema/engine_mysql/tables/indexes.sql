--
-- Name: indexes; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.indexes (
    id uuid NOT NULL,
    design uuid NOT NULL,
    kind text DEFAULT 'index'::text NOT NULL,
    parser text,
    key_block_size integer,
    invisible boolean DEFAULT false NOT NULL,
    engine_attribute text,
    secondary_engine_attribute text,
    flavor_options jsonb DEFAULT '{}'::jsonb NOT NULL,
    CONSTRAINT indexes_check CHECK (((parser IS NULL) OR (kind = 'fulltext'::text))),
    CONSTRAINT indexes_flavor_options_check CHECK ((jsonb_typeof(flavor_options) = 'object'::text)),
    CONSTRAINT indexes_key_block_size_check CHECK ((key_block_size > 0)),
    CONSTRAINT indexes_kind_check CHECK ((kind = ANY (ARRAY['index'::text, 'fulltext'::text, 'spatial'::text])))
);


ALTER TABLE engine_mysql.indexes OWNER TO engine_mysql_owner;

--
-- Name: TABLE indexes; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.indexes IS 'what MySQL says of an index beyond the cortex (its method, BTREE or HASH, and its uniqueness are the cortex''s).';

--
-- Name: COLUMN indexes.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.indexes.id IS 'its cortex index';

--
-- Name: COLUMN indexes.design; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.indexes.design IS 'the design';

--
-- Name: COLUMN indexes.kind; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.indexes.kind IS 'a plain index, a FULLTEXT or a SPATIAL one';

--
-- Name: COLUMN indexes.parser; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.indexes.parser IS 'a FULLTEXT index''s WITH PARSER (ngram); NULL for none';

--
-- Name: COLUMN indexes.key_block_size; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.indexes.key_block_size IS 'KEY_BLOCK_SIZE, where written';

--
-- Name: COLUMN indexes.invisible; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.indexes.invisible IS 'true when INVISIBLE (8.0 and later)';

--
-- Name: COLUMN indexes.engine_attribute; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.indexes.engine_attribute IS 'ENGINE_ATTRIBUTE, where written';

--
-- Name: COLUMN indexes.secondary_engine_attribute; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.indexes.secondary_engine_attribute IS 'SECONDARY_ENGINE_ATTRIBUTE, where written';

--
-- Name: COLUMN indexes.flavor_options; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.indexes.flavor_options IS 'what only its flavor says of it, by the keys its flavor declares';

--
-- Data for Name: indexes; Type: TABLE DATA; Schema: engine_mysql; Owner: engine_mysql_owner
--

COPY engine_mysql.indexes (id, design, kind, parser, key_block_size, invisible, engine_attribute, secondary_engine_attribute, flavor_options) FROM stdin;
\.

--
-- Name: indexes indexes_design_id_key; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.indexes
    ADD CONSTRAINT indexes_design_id_key UNIQUE (design, id);

--
-- Name: indexes indexes_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.indexes
    ADD CONSTRAINT indexes_pkey PRIMARY KEY (id);

--
-- Name: indexes check_flavor; Type: TRIGGER; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE CONSTRAINT TRIGGER check_flavor AFTER INSERT OR UPDATE ON engine_mysql.indexes DEFERRABLE INITIALLY IMMEDIATE FOR EACH ROW EXECUTE FUNCTION engine_mysql.check_flavor();

--
-- Name: indexes log_row; Type: TRIGGER; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON engine_mysql.indexes FOR EACH ROW EXECUTE FUNCTION cortex.log_row();

--
-- Name: indexes indexes_design_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.indexes
    ADD CONSTRAINT indexes_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: indexes indexes_design_id_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.indexes
    ADD CONSTRAINT indexes_design_id_fkey FOREIGN KEY (design, id) REFERENCES cortex.indexes(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: indexes everyone; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY everyone ON engine_mysql.indexes TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

--
-- Name: indexes; Type: ROW SECURITY; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE engine_mysql.indexes ENABLE ROW LEVEL SECURITY;

--
-- Name: indexes own_engine; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY own_engine ON engine_mysql.indexes USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

--
-- Name: TABLE indexes; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT SELECT ON TABLE engine_mysql.indexes TO cortex_service;
GRANT SELECT ON TABLE engine_mysql.indexes TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.indexes TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.indexes TO engine_mysql_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.indexes TO cortex_owner;

