-- workspace.design_connections: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE workspace_owner;

CREATE TABLE workspace.design_connections (
    design uuid NOT NULL,
    connection uuid NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT design_connections_pkey PRIMARY KEY (design),
    CONSTRAINT design_connections_connection_fkey FOREIGN KEY (connection) REFERENCES workspace.connections(id) ON DELETE CASCADE,
    CONSTRAINT design_connections_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED
);

COMMENT ON TABLE workspace.design_connections IS 'the connection a design is read from, so a later capture reads it again from the same; what was read is the last capture''s own plan (sonar.capture_items)';

COMMENT ON COLUMN workspace.design_connections.design IS 'the design';

COMMENT ON COLUMN workspace.design_connections.connection IS 'the connection it is read from';

COMMENT ON COLUMN workspace.design_connections.updated_at IS 'when it was last set';

CREATE INDEX design_connections_connection ON workspace.design_connections USING btree (connection);

ALTER TABLE workspace.design_connections ENABLE ROW LEVEL SECURITY;

CREATE POLICY everyone ON workspace.design_connections TO cortex_owner, cortex_service, cortex_agent, cortex_reader, sonar_service USING (true) WITH CHECK (true);

CREATE POLICY own_engine ON workspace.design_connections USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

GRANT SELECT,INSERT ON TABLE workspace.design_connections TO sonar_service;
GRANT SELECT ON TABLE workspace.design_connections TO cortex_service;
GRANT SELECT ON TABLE workspace.design_connections TO cortex_agent;
GRANT SELECT ON TABLE workspace.design_connections TO cortex_reader;

GRANT UPDATE(connection) ON TABLE workspace.design_connections TO sonar_service;

GRANT UPDATE(updated_at) ON TABLE workspace.design_connections TO sonar_service;

RESET ROLE;
