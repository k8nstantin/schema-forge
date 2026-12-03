--
-- Name: workspace_connections; Type: TABLE; Schema: cortex; Owner: cortex_owner
--

CREATE TABLE cortex.workspace_connections (
    id uuid DEFAULT uuidv7() NOT NULL,
    name text NOT NULL,
    engine text NOT NULL,
    comment text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT workspace_connections_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT workspace_connections_name_check CHECK (((length(name) >= 1) AND (length(name) <= 100)))
);


ALTER TABLE cortex.workspace_connections OWNER TO cortex_owner;

--
-- Name: TABLE workspace_connections; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON TABLE cortex.workspace_connections IS 'every connection of the workspace to a source, never a design''s: that it exists and its engine; where the source is and how it signs in are the engine''s, a row of its own table with the same id';

--
-- Name: COLUMN workspace_connections.id; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.workspace_connections.id IS 'a UUIDv7 made with its row: how everything names the connection, the engine''s row among them';

--
-- Name: COLUMN workspace_connections.name; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.workspace_connections.name IS 'as people call it (shop on the laptop); unique in the workspace';

--
-- Name: COLUMN workspace_connections.engine; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.workspace_connections.engine IS 'the engine the person picked, whose plugin owns everything else of the connection (mysql)';

--
-- Name: COLUMN workspace_connections.comment; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.workspace_connections.comment IS 'what it is for, in a sentence or two';

--
-- Name: COLUMN workspace_connections.created_at; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.workspace_connections.created_at IS 'when it was made';

--
-- Data for Name: workspace_connections; Type: TABLE DATA; Schema: cortex; Owner: cortex_owner
--

COPY cortex.workspace_connections (id, name, engine, comment, created_at) FROM stdin;
\.

--
-- Name: workspace_connections workspace_connections_name_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.workspace_connections
    ADD CONSTRAINT workspace_connections_name_key UNIQUE (name);

--
-- Name: workspace_connections workspace_connections_pkey; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.workspace_connections
    ADD CONSTRAINT workspace_connections_pkey PRIMARY KEY (id);

--
-- Name: workspace_connections_engine; Type: INDEX; Schema: cortex; Owner: cortex_owner
--

CREATE INDEX workspace_connections_engine ON cortex.workspace_connections USING btree (engine);

--
-- Name: workspace_connections check_connection_not_read; Type: TRIGGER; Schema: cortex; Owner: cortex_owner
--

CREATE TRIGGER check_connection_not_read BEFORE DELETE ON cortex.workspace_connections FOR EACH ROW EXECUTE FUNCTION cortex.check_connection_not_read();

--
-- Name: workspace_connections workspace_connections_engine_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.workspace_connections
    ADD CONSTRAINT workspace_connections_engine_fkey FOREIGN KEY (engine) REFERENCES cortex.engines(id);

--
-- Name: workspace_connections everyone; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY everyone ON cortex.workspace_connections TO cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

--
-- Name: workspace_connections own_engine; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY own_engine ON cortex.workspace_connections USING ((engine IN ( SELECT cortex.engines_of(CURRENT_USER) AS engines_of))) WITH CHECK ((engine IN ( SELECT cortex.engines_of(CURRENT_USER) AS engines_of)));

--
-- Name: workspace_connections; Type: ROW SECURITY; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE cortex.workspace_connections ENABLE ROW LEVEL SECURITY;

--
-- Name: TABLE workspace_connections; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT SELECT ON TABLE cortex.workspace_connections TO cortex_service;
GRANT SELECT ON TABLE cortex.workspace_connections TO cortex_agent;
GRANT SELECT ON TABLE cortex.workspace_connections TO cortex_reader;
GRANT REFERENCES ON TABLE cortex.workspace_connections TO insight_owner;
GRANT REFERENCES ON TABLE cortex.workspace_connections TO knowledge_owner;
GRANT REFERENCES ON TABLE cortex.workspace_connections TO ui_owner;
GRANT REFERENCES ON TABLE cortex.workspace_connections TO engine_mysql_owner;
GRANT SELECT,INSERT,DELETE ON TABLE cortex.workspace_connections TO engine_mysql_service;

--
-- Name: COLUMN workspace_connections.name; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT UPDATE(name) ON TABLE cortex.workspace_connections TO engine_mysql_service;

--
-- Name: COLUMN workspace_connections.comment; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT UPDATE(comment) ON TABLE cortex.workspace_connections TO engine_mysql_service;

