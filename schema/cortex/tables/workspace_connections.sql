-- cortex.workspace_connections: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE cortex_owner;

CREATE TABLE cortex.workspace_connections (
    id uuid DEFAULT uuidv7() NOT NULL,
    name text NOT NULL,
    engine text NOT NULL,
    comment text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT workspace_connections_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT workspace_connections_name_check CHECK (((length(name) >= 1) AND (length(name) <= 100))),
    CONSTRAINT workspace_connections_name_key UNIQUE (name),
    CONSTRAINT workspace_connections_pkey PRIMARY KEY (id),
    CONSTRAINT workspace_connections_engine_fkey FOREIGN KEY (engine) REFERENCES cortex.engines(id)
);

COMMENT ON TABLE cortex.workspace_connections IS 'every connection of the workspace to a source, never a design''s: that it exists and its engine; where the source is and how it signs in are the engine''s, a row of its own table with the same id';

COMMENT ON COLUMN cortex.workspace_connections.id IS 'a UUIDv7 made with its row: how everything names the connection, the engine''s row among them';

COMMENT ON COLUMN cortex.workspace_connections.name IS 'as people call it (shop on the laptop); unique in the workspace';

COMMENT ON COLUMN cortex.workspace_connections.engine IS 'the engine the person picked, whose plugin owns everything else of the connection (mysql)';

COMMENT ON COLUMN cortex.workspace_connections.comment IS 'what it is for, in a sentence or two';

COMMENT ON COLUMN cortex.workspace_connections.created_at IS 'when it was made';

CREATE INDEX workspace_connections_engine ON cortex.workspace_connections USING btree (engine);

CREATE TRIGGER check_connection_not_read BEFORE DELETE ON cortex.workspace_connections FOR EACH ROW EXECUTE FUNCTION cortex.check_connection_not_read();

ALTER TABLE cortex.workspace_connections ENABLE ROW LEVEL SECURITY;

CREATE POLICY everyone ON cortex.workspace_connections TO cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

CREATE POLICY own_engine ON cortex.workspace_connections USING ((engine IN ( SELECT cortex.engines_of(CURRENT_USER) AS engines_of))) WITH CHECK ((engine IN ( SELECT cortex.engines_of(CURRENT_USER) AS engines_of)));

GRANT SELECT ON TABLE cortex.workspace_connections TO cortex_service;
GRANT SELECT ON TABLE cortex.workspace_connections TO cortex_agent;
GRANT SELECT ON TABLE cortex.workspace_connections TO cortex_reader;
GRANT REFERENCES ON TABLE cortex.workspace_connections TO insight_owner;
GRANT REFERENCES ON TABLE cortex.workspace_connections TO knowledge_owner;
GRANT REFERENCES ON TABLE cortex.workspace_connections TO ui_owner;
GRANT REFERENCES ON TABLE cortex.workspace_connections TO engine_mysql_owner;
GRANT SELECT,INSERT,DELETE ON TABLE cortex.workspace_connections TO engine_mysql_service;

GRANT UPDATE(name) ON TABLE cortex.workspace_connections TO engine_mysql_service;

GRANT UPDATE(comment) ON TABLE cortex.workspace_connections TO engine_mysql_service;

RESET ROLE;
