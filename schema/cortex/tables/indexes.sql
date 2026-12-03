--
-- Name: indexes; Type: TABLE; Schema: cortex; Owner: cortex_owner
--

CREATE TABLE cortex.indexes (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    object uuid NOT NULL,
    "position" integer NOT NULL,
    name text NOT NULL,
    "unique" boolean DEFAULT false NOT NULL,
    method text,
    condition text,
    comment text,
    CONSTRAINT indexes_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT indexes_name_check CHECK ((length(name) >= 1)),
    CONSTRAINT indexes_position_check CHECK (("position" >= 1))
);


ALTER TABLE cortex.indexes OWNER TO cortex_owner;

--
-- Name: TABLE indexes; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON TABLE cortex.indexes IS 'the indexes of a table, in the order the server lists them, with what every engine says of an index; what only one engine says is its plugin''s, with the same id.';

--
-- Name: COLUMN indexes.id; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.indexes.id IS 'a UUIDv7 made with its row, kept when the name changes';

--
-- Name: COLUMN indexes.design; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.indexes.design IS 'the design';

--
-- Name: COLUMN indexes.object; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.indexes.object IS 'the table it is on';

--
-- Name: COLUMN indexes."position"; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.indexes."position" IS 'its place among the table''s indexes, as the server lists them';

--
-- Name: COLUMN indexes.name; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.indexes.name IS 'as the engine names it';

--
-- Name: COLUMN indexes."unique"; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.indexes."unique" IS 'true when no two rows may share its values';

--
-- Name: COLUMN indexes.method; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.indexes.method IS 'how it is built, in the engine''s words (BTREE, FULLTEXT, gin); NULL for the engine''s default';

--
-- Name: COLUMN indexes.condition; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.indexes.condition IS 'the rows a partial index covers, as the engine writes it; NULL for all';

--
-- Name: COLUMN indexes.comment; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.indexes.comment IS 'what it is for: written into its SQL';

--
-- Data for Name: indexes; Type: TABLE DATA; Schema: cortex; Owner: cortex_owner
--

COPY cortex.indexes (id, design, object, "position", name, "unique", method, condition, comment) FROM stdin;
\.

--
-- Name: indexes indexes_design_id_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.indexes
    ADD CONSTRAINT indexes_design_id_key UNIQUE (design, id);

--
-- Name: indexes indexes_object_name_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.indexes
    ADD CONSTRAINT indexes_object_name_key UNIQUE (object, name) DEFERRABLE INITIALLY DEFERRED;

--
-- Name: indexes indexes_object_position_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.indexes
    ADD CONSTRAINT indexes_object_position_key UNIQUE (object, "position") DEFERRABLE INITIALLY DEFERRED;

--
-- Name: indexes indexes_pkey; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.indexes
    ADD CONSTRAINT indexes_pkey PRIMARY KEY (id);

--
-- Name: indexes_object; Type: INDEX; Schema: cortex; Owner: cortex_owner
--

CREATE INDEX indexes_object ON cortex.indexes USING btree (design, object);

--
-- Name: indexes log_row; Type: TRIGGER; Schema: cortex; Owner: cortex_owner
--

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON cortex.indexes FOR EACH ROW EXECUTE FUNCTION cortex.log_row();

--
-- Name: indexes indexes_design_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.indexes
    ADD CONSTRAINT indexes_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: indexes indexes_design_object_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.indexes
    ADD CONSTRAINT indexes_design_object_fkey FOREIGN KEY (design, object) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: indexes everyone; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY everyone ON cortex.indexes TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

--
-- Name: indexes; Type: ROW SECURITY; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE cortex.indexes ENABLE ROW LEVEL SECURITY;

--
-- Name: indexes own_engine; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY own_engine ON cortex.indexes USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

--
-- Name: TABLE indexes; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.indexes TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.indexes TO cortex_agent;
GRANT SELECT ON TABLE cortex.indexes TO cortex_reader;
GRANT REFERENCES ON TABLE cortex.indexes TO insight_owner;
GRANT SELECT ON TABLE cortex.indexes TO insight_service;
GRANT REFERENCES ON TABLE cortex.indexes TO knowledge_owner;
GRANT SELECT ON TABLE cortex.indexes TO knowledge_service;
GRANT REFERENCES ON TABLE cortex.indexes TO ui_owner;
GRANT SELECT ON TABLE cortex.indexes TO ui_service;
GRANT REFERENCES ON TABLE cortex.indexes TO engine_mysql_owner;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.indexes TO engine_mysql_service;

