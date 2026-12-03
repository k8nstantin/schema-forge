--
-- Name: workspace_design_connections; Type: TABLE; Schema: cortex; Owner: cortex_owner
--

CREATE TABLE cortex.workspace_design_connections (
    design uuid NOT NULL,
    connection uuid NOT NULL,
    scope uuid NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL
);


ALTER TABLE cortex.workspace_design_connections OWNER TO cortex_owner;

--
-- Name: TABLE workspace_design_connections; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON TABLE cortex.workspace_design_connections IS 'the connection a design is read from and its newest choice, so a later read asks the same';

--
-- Name: COLUMN workspace_design_connections.design; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.workspace_design_connections.design IS 'the design';

--
-- Name: COLUMN workspace_design_connections.connection; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.workspace_design_connections.connection IS 'the connection it is read from';

--
-- Name: COLUMN workspace_design_connections.scope; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.workspace_design_connections.scope IS 'its newest choice of what to read';

--
-- Name: COLUMN workspace_design_connections.updated_at; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.workspace_design_connections.updated_at IS 'when it was last set';

--
-- Data for Name: workspace_design_connections; Type: TABLE DATA; Schema: cortex; Owner: cortex_owner
--

COPY cortex.workspace_design_connections (design, connection, scope, updated_at) FROM stdin;
\.

--
-- Name: workspace_design_connections workspace_design_connections_pkey; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.workspace_design_connections
    ADD CONSTRAINT workspace_design_connections_pkey PRIMARY KEY (design);

--
-- Name: workspace_design_connections_connection; Type: INDEX; Schema: cortex; Owner: cortex_owner
--

CREATE INDEX workspace_design_connections_connection ON cortex.workspace_design_connections USING btree (connection);

--
-- Name: workspace_design_connections_scope; Type: INDEX; Schema: cortex; Owner: cortex_owner
--

CREATE INDEX workspace_design_connections_scope ON cortex.workspace_design_connections USING btree (scope);

--
-- Name: workspace_design_connections workspace_design_connections_connection_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.workspace_design_connections
    ADD CONSTRAINT workspace_design_connections_connection_fkey FOREIGN KEY (connection) REFERENCES cortex.workspace_connections(id) ON DELETE CASCADE;

--
-- Name: workspace_design_connections workspace_design_connections_design_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.workspace_design_connections
    ADD CONSTRAINT workspace_design_connections_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: workspace_design_connections workspace_design_connections_scope_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.workspace_design_connections
    ADD CONSTRAINT workspace_design_connections_scope_fkey FOREIGN KEY (scope) REFERENCES cortex.read_scopes(id) ON DELETE CASCADE;

--
-- Name: workspace_design_connections everyone; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY everyone ON cortex.workspace_design_connections TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

--
-- Name: workspace_design_connections own_engine; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY own_engine ON cortex.workspace_design_connections USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

--
-- Name: workspace_design_connections; Type: ROW SECURITY; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE cortex.workspace_design_connections ENABLE ROW LEVEL SECURITY;

--
-- Name: TABLE workspace_design_connections; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT SELECT,INSERT ON TABLE cortex.workspace_design_connections TO cortex_service;
GRANT SELECT ON TABLE cortex.workspace_design_connections TO cortex_agent;
GRANT SELECT ON TABLE cortex.workspace_design_connections TO cortex_reader;

--
-- Name: COLUMN workspace_design_connections.connection; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT UPDATE(connection) ON TABLE cortex.workspace_design_connections TO cortex_service;

--
-- Name: COLUMN workspace_design_connections.scope; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT UPDATE(scope) ON TABLE cortex.workspace_design_connections TO cortex_service;

--
-- Name: COLUMN workspace_design_connections.updated_at; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT UPDATE(updated_at) ON TABLE cortex.workspace_design_connections TO cortex_service;

