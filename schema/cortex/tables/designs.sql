--
-- Name: designs; Type: TABLE; Schema: cortex; Owner: cortex_owner
--

CREATE TABLE cortex.designs (
    id uuid DEFAULT uuidv7() NOT NULL,
    name text NOT NULL,
    engine text NOT NULL,
    engine_version text NOT NULL,
    flavor text NOT NULL,
    comment text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT designs_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT designs_name_check CHECK (((length(name) >= 1) AND (length(name) <= 100)))
);


ALTER TABLE cortex.designs OWNER TO cortex_owner;

--
-- Name: TABLE designs; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON TABLE cortex.designs IS 'every design people work on: one engine, version and flavor; everything of it is rows of these tables and its plugin''s that point at it, never a database, a schema or a table of its own.';

--
-- Name: COLUMN designs.id; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.designs.id IS 'a UUIDv7 made with its row, never changed: how everything names the design';

--
-- Name: COLUMN designs.name; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.designs.name IS 'as people call it (shop); a rename changes this and nothing else';

--
-- Name: COLUMN designs.engine; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.designs.engine IS 'the engine it is made for (mysql)';

--
-- Name: COLUMN designs.engine_version; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.designs.engine_version IS 'the engine''s version it is made for (8.4)';

--
-- Name: COLUMN designs.flavor; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.designs.flavor IS 'the engine''s flavor it is made for (mysql, percona, aurora)';

--
-- Name: COLUMN designs.comment; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.designs.comment IS 'what it is for, in a sentence or two';

--
-- Name: COLUMN designs.created_at; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.designs.created_at IS 'when it was made';

--
-- Data for Name: designs; Type: TABLE DATA; Schema: cortex; Owner: cortex_owner
--

COPY cortex.designs (id, name, engine, engine_version, flavor, comment, created_at) FROM stdin;
\.

--
-- Name: designs designs_id_engine_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.designs
    ADD CONSTRAINT designs_id_engine_key UNIQUE (id, engine);

--
-- Name: designs designs_name_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.designs
    ADD CONSTRAINT designs_name_key UNIQUE (name);

--
-- Name: designs designs_pkey; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.designs
    ADD CONSTRAINT designs_pkey PRIMARY KEY (id);

--
-- Name: designs check_design; Type: TRIGGER; Schema: cortex; Owner: cortex_owner
--

CREATE CONSTRAINT TRIGGER check_design AFTER INSERT OR UPDATE OF engine_version, flavor ON cortex.designs DEFERRABLE INITIALLY IMMEDIATE FOR EACH ROW EXECUTE FUNCTION cortex.check_design();

--
-- Name: designs notify_design_deleted; Type: TRIGGER; Schema: cortex; Owner: cortex_owner
--

CREATE TRIGGER notify_design_deleted AFTER DELETE ON cortex.designs FOR EACH ROW EXECUTE FUNCTION cortex.notify_design_deleted();

--
-- Name: designs designs_engine_engine_version_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.designs
    ADD CONSTRAINT designs_engine_engine_version_fkey FOREIGN KEY (engine, engine_version) REFERENCES cortex.engine_versions(engine, version);

--
-- Name: designs designs_engine_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.designs
    ADD CONSTRAINT designs_engine_fkey FOREIGN KEY (engine) REFERENCES cortex.engines(id);

--
-- Name: designs designs_engine_flavor_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.designs
    ADD CONSTRAINT designs_engine_flavor_fkey FOREIGN KEY (engine, flavor) REFERENCES cortex.engine_flavors(engine, flavor);

--
-- Name: designs; Type: ROW SECURITY; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE cortex.designs ENABLE ROW LEVEL SECURITY;

--
-- Name: designs everyone; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY everyone ON cortex.designs TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

--
-- Name: designs own_engine; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY own_engine ON cortex.designs USING ((id IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((id IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

--
-- Name: TABLE designs; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.designs TO cortex_service;
GRANT SELECT ON TABLE cortex.designs TO cortex_agent;
GRANT SELECT ON TABLE cortex.designs TO cortex_reader;
GRANT REFERENCES ON TABLE cortex.designs TO insight_owner;
GRANT SELECT ON TABLE cortex.designs TO insight_service;
GRANT REFERENCES ON TABLE cortex.designs TO knowledge_owner;
GRANT SELECT ON TABLE cortex.designs TO knowledge_service;
GRANT REFERENCES ON TABLE cortex.designs TO ui_owner;
GRANT SELECT ON TABLE cortex.designs TO ui_service;
GRANT REFERENCES ON TABLE cortex.designs TO engine_mysql_owner;
GRANT SELECT ON TABLE cortex.designs TO engine_mysql_service;

