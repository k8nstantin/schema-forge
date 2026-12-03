--
-- Name: index_parts; Type: TABLE; Schema: cortex; Owner: cortex_owner
--

CREATE TABLE cortex.index_parts (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    index uuid NOT NULL,
    "position" integer NOT NULL,
    "column" uuid,
    expression text,
    descending boolean DEFAULT false NOT NULL,
    included boolean DEFAULT false NOT NULL,
    CONSTRAINT index_parts_check CHECK ((("column" IS NULL) <> (expression IS NULL))),
    CONSTRAINT index_parts_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT index_parts_position_check CHECK (("position" >= 1))
);


ALTER TABLE cortex.index_parts OWNER TO cortex_owner;

--
-- Name: TABLE index_parts; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON TABLE cortex.index_parts IS 'the parts of an index, in order: each a column of its table or an expression, in the order or only carried along.';

--
-- Name: COLUMN index_parts.id; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.index_parts.id IS 'a UUIDv7 made with its row';

--
-- Name: COLUMN index_parts.design; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.index_parts.design IS 'the design';

--
-- Name: COLUMN index_parts.index; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.index_parts.index IS 'the index';

--
-- Name: COLUMN index_parts."position"; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.index_parts."position" IS 'its place in the index: 1 first';

--
-- Name: COLUMN index_parts."column"; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.index_parts."column" IS 'the column indexed; NULL for an expression';

--
-- Name: COLUMN index_parts.expression; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.index_parts.expression IS 'the expression indexed, as the engine writes it; NULL for a column';

--
-- Name: COLUMN index_parts.descending; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.index_parts.descending IS 'true when held in descending order';

--
-- Name: COLUMN index_parts.included; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.index_parts.included IS 'true for a column carried without being part of the order (INCLUDE)';

--
-- Data for Name: index_parts; Type: TABLE DATA; Schema: cortex; Owner: cortex_owner
--

COPY cortex.index_parts (id, design, index, "position", "column", expression, descending, included) FROM stdin;
\.

--
-- Name: index_parts index_parts_design_id_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.index_parts
    ADD CONSTRAINT index_parts_design_id_key UNIQUE (design, id);

--
-- Name: index_parts index_parts_index_position_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.index_parts
    ADD CONSTRAINT index_parts_index_position_key UNIQUE (index, "position") DEFERRABLE INITIALLY DEFERRED;

--
-- Name: index_parts index_parts_pkey; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.index_parts
    ADD CONSTRAINT index_parts_pkey PRIMARY KEY (id);

--
-- Name: index_parts_column; Type: INDEX; Schema: cortex; Owner: cortex_owner
--

CREATE INDEX index_parts_column ON cortex.index_parts USING btree (design, "column");

--
-- Name: index_parts_index; Type: INDEX; Schema: cortex; Owner: cortex_owner
--

CREATE INDEX index_parts_index ON cortex.index_parts USING btree (design, index);

--
-- Name: index_parts log_row; Type: TRIGGER; Schema: cortex; Owner: cortex_owner
--

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON cortex.index_parts FOR EACH ROW EXECUTE FUNCTION cortex.log_row();

--
-- Name: index_parts index_parts_design_column_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.index_parts
    ADD CONSTRAINT index_parts_design_column_fkey FOREIGN KEY (design, "column") REFERENCES cortex.columns(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: index_parts index_parts_design_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.index_parts
    ADD CONSTRAINT index_parts_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: index_parts index_parts_design_index_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.index_parts
    ADD CONSTRAINT index_parts_design_index_fkey FOREIGN KEY (design, index) REFERENCES cortex.indexes(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: index_parts everyone; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY everyone ON cortex.index_parts TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

--
-- Name: index_parts; Type: ROW SECURITY; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE cortex.index_parts ENABLE ROW LEVEL SECURITY;

--
-- Name: index_parts own_engine; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY own_engine ON cortex.index_parts USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

--
-- Name: TABLE index_parts; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.index_parts TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.index_parts TO cortex_agent;
GRANT SELECT ON TABLE cortex.index_parts TO cortex_reader;
GRANT REFERENCES ON TABLE cortex.index_parts TO insight_owner;
GRANT SELECT ON TABLE cortex.index_parts TO insight_service;
GRANT REFERENCES ON TABLE cortex.index_parts TO knowledge_owner;
GRANT SELECT ON TABLE cortex.index_parts TO knowledge_service;
GRANT REFERENCES ON TABLE cortex.index_parts TO ui_owner;
GRANT SELECT ON TABLE cortex.index_parts TO ui_service;
GRANT REFERENCES ON TABLE cortex.index_parts TO engine_mysql_owner;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.index_parts TO engine_mysql_service;

