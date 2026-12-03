--
-- Name: columns; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.columns (
    id uuid NOT NULL,
    design uuid NOT NULL,
    character_set text,
    default_is_expression boolean DEFAULT false NOT NULL,
    on_update text,
    auto_increment boolean DEFAULT false NOT NULL,
    invisible boolean DEFAULT false NOT NULL,
    srid integer,
    column_format text,
    storage text,
    compression_dictionary uuid,
    engine_attribute text,
    secondary_engine_attribute text,
    flavor_options jsonb DEFAULT '{}'::jsonb NOT NULL,
    compression_dictionary_name text,
    CONSTRAINT columns_column_format_check CHECK ((column_format = ANY (ARRAY['FIXED'::text, 'DYNAMIC'::text, 'DEFAULT'::text, 'COMPRESSED'::text]))),
    CONSTRAINT columns_compression_dictionary_name_check CHECK ((length(compression_dictionary_name) >= 1)),
    CONSTRAINT columns_compression_target CHECK (((num_nonnulls(compression_dictionary, compression_dictionary_name) = 0) OR ((num_nonnulls(compression_dictionary, compression_dictionary_name) = 1) AND (column_format = 'COMPRESSED'::text)))),
    CONSTRAINT columns_flavor_options_check CHECK ((jsonb_typeof(flavor_options) = 'object'::text)),
    CONSTRAINT columns_storage_check CHECK ((storage = ANY (ARRAY['DISK'::text, 'MEMORY'::text])))
);


ALTER TABLE engine_mysql.columns OWNER TO engine_mysql_owner;

--
-- Name: TABLE columns; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.columns IS 'what MySQL says of a column beyond the cortex (its type with UNSIGNED and ZEROFILL is the cortex''s type, as COLUMN_TYPE writes it).';

--
-- Name: COLUMN columns.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.columns.id IS 'its cortex column';

--
-- Name: COLUMN columns.design; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.columns.design IS 'the design';

--
-- Name: COLUMN columns.character_set; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.columns.character_set IS 'its character set where written; NULL for its table''s';

--
-- Name: COLUMN columns.default_is_expression; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.columns.default_is_expression IS 'true when its default is an expression written in parentheses or CURRENT_TIMESTAMP, not a literal';

--
-- Name: COLUMN columns.on_update; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.columns.on_update IS 'ON UPDATE, as written (CURRENT_TIMESTAMP(3)); NULL for none';

--
-- Name: COLUMN columns.auto_increment; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.columns.auto_increment IS 'true for the column the server numbers';

--
-- Name: COLUMN columns.invisible; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.columns.invisible IS 'true when INVISIBLE (8.0.23 and later)';

--
-- Name: COLUMN columns.srid; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.columns.srid IS 'SRID of a spatial column, where written (8.0 and later)';

--
-- Name: COLUMN columns.column_format; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.columns.column_format IS 'COLUMN_FORMAT, where written (COMPRESSED is Percona''s)';

--
-- Name: COLUMN columns.storage; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.columns.storage IS 'STORAGE, where written';

--
-- Name: COLUMN columns.compression_dictionary; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.columns.compression_dictionary IS 'Percona: the dictionary a COMPRESSED column is compressed with; NULL for none';

--
-- Name: COLUMN columns.engine_attribute; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.columns.engine_attribute IS 'ENGINE_ATTRIBUTE, a JSON text, where written';

--
-- Name: COLUMN columns.secondary_engine_attribute; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.columns.secondary_engine_attribute IS 'SECONDARY_ENGINE_ATTRIBUTE, where written';

--
-- Name: COLUMN columns.flavor_options; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.columns.flavor_options IS 'what only its flavor says of it, by the keys its flavor declares';

--
-- Name: COLUMN columns.compression_dictionary_name; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.columns.compression_dictionary_name IS 'Percona: for a dictionary not in the design, its name, as the server holds it; NULL otherwise';

--
-- Data for Name: columns; Type: TABLE DATA; Schema: engine_mysql; Owner: engine_mysql_owner
--

COPY engine_mysql.columns (id, design, character_set, default_is_expression, on_update, auto_increment, invisible, srid, column_format, storage, compression_dictionary, engine_attribute, secondary_engine_attribute, flavor_options, compression_dictionary_name) FROM stdin;
\.

--
-- Name: columns columns_design_id_key; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.columns
    ADD CONSTRAINT columns_design_id_key UNIQUE (design, id);

--
-- Name: columns columns_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.columns
    ADD CONSTRAINT columns_pkey PRIMARY KEY (id);

--
-- Name: columns_compression_dictionary; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX columns_compression_dictionary ON engine_mysql.columns USING btree (design, compression_dictionary);

--
-- Name: columns check_flavor; Type: TRIGGER; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE CONSTRAINT TRIGGER check_flavor AFTER INSERT OR UPDATE ON engine_mysql.columns DEFERRABLE INITIALLY IMMEDIATE FOR EACH ROW EXECUTE FUNCTION engine_mysql.check_flavor();

--
-- Name: columns log_row; Type: TRIGGER; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON engine_mysql.columns FOR EACH ROW EXECUTE FUNCTION cortex.log_row();

--
-- Name: columns columns_design_compression_dictionary_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.columns
    ADD CONSTRAINT columns_design_compression_dictionary_fkey FOREIGN KEY (design, compression_dictionary) REFERENCES cortex.objects(design, id) ON DELETE RESTRICT DEFERRABLE INITIALLY DEFERRED;

--
-- Name: columns columns_design_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.columns
    ADD CONSTRAINT columns_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: columns columns_design_id_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.columns
    ADD CONSTRAINT columns_design_id_fkey FOREIGN KEY (design, id) REFERENCES cortex.columns(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: columns; Type: ROW SECURITY; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE engine_mysql.columns ENABLE ROW LEVEL SECURITY;

--
-- Name: columns everyone; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY everyone ON engine_mysql.columns TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

--
-- Name: columns own_engine; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY own_engine ON engine_mysql.columns USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

--
-- Name: TABLE columns; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT SELECT ON TABLE engine_mysql.columns TO cortex_service;
GRANT SELECT ON TABLE engine_mysql.columns TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.columns TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.columns TO engine_mysql_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.columns TO cortex_owner;

