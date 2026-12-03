-- cortex.workspace_design_connections: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE cortex_owner;

CREATE TABLE cortex.workspace_design_connections (
    design uuid NOT NULL,
    connection uuid NOT NULL,
    scope uuid NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT workspace_design_connections_pkey PRIMARY KEY (design),
    CONSTRAINT workspace_design_connections_connection_fkey FOREIGN KEY (connection) REFERENCES cortex.workspace_connections(id) ON DELETE CASCADE,
    CONSTRAINT workspace_design_connections_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT workspace_design_connections_scope_fkey FOREIGN KEY (scope) REFERENCES cortex.read_scopes(id) ON DELETE CASCADE
);

COMMENT ON TABLE cortex.workspace_design_connections IS 'the connection a design is read from and its newest choice, so a later read asks the same';

COMMENT ON COLUMN cortex.workspace_design_connections.design IS 'the design';

COMMENT ON COLUMN cortex.workspace_design_connections.connection IS 'the connection it is read from';

COMMENT ON COLUMN cortex.workspace_design_connections.scope IS 'its newest choice of what to read';

COMMENT ON COLUMN cortex.workspace_design_connections.updated_at IS 'when it was last set';

CREATE INDEX workspace_design_connections_connection ON cortex.workspace_design_connections USING btree (connection);

CREATE INDEX workspace_design_connections_scope ON cortex.workspace_design_connections USING btree (scope);

ALTER TABLE cortex.workspace_design_connections ENABLE ROW LEVEL SECURITY;

CREATE POLICY everyone ON cortex.workspace_design_connections TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

CREATE POLICY own_engine ON cortex.workspace_design_connections USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

GRANT SELECT,INSERT ON TABLE cortex.workspace_design_connections TO cortex_service;
GRANT SELECT ON TABLE cortex.workspace_design_connections TO cortex_agent;
GRANT SELECT ON TABLE cortex.workspace_design_connections TO cortex_reader;

GRANT UPDATE(connection) ON TABLE cortex.workspace_design_connections TO cortex_service;

GRANT UPDATE(scope) ON TABLE cortex.workspace_design_connections TO cortex_service;

GRANT UPDATE(updated_at) ON TABLE cortex.workspace_design_connections TO cortex_service;

RESET ROLE;
