-- workspace.connections: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE workspace_owner;

CREATE TABLE workspace.connections (
    id uuid DEFAULT uuidv7() NOT NULL,
    name text NOT NULL,
    engine text NOT NULL,
    comment text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT connections_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT connections_name_check CHECK (((length(name) >= 1) AND (length(name) <= 100))),
    CONSTRAINT connections_name_key UNIQUE (name),
    CONSTRAINT connections_pkey PRIMARY KEY (id),
    CONSTRAINT connections_engine_fkey FOREIGN KEY (engine) REFERENCES cortex.engines(id)
);

COMMENT ON TABLE workspace.connections IS 'every connection of the workspace to a source, never a design''s: that it exists and its engine; where the source is and how it signs in are the engine''s, a row of its own table with the same id';

COMMENT ON COLUMN workspace.connections.id IS 'a UUIDv7 made with its row: how everything names the connection, the engine''s row among them';

COMMENT ON COLUMN workspace.connections.name IS 'as people call it (shop on the laptop); unique in the workspace';

COMMENT ON COLUMN workspace.connections.engine IS 'the engine the person picked, whose plugin owns everything else of the connection (mysql)';

COMMENT ON COLUMN workspace.connections.comment IS 'what it is for, in a sentence or two';

COMMENT ON COLUMN workspace.connections.created_at IS 'when it was made';

CREATE INDEX connections_engine ON workspace.connections USING btree (engine);

ALTER TABLE workspace.connections ENABLE ROW LEVEL SECURITY;

CREATE POLICY everyone ON workspace.connections TO cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

CREATE POLICY own_engine ON workspace.connections USING ((engine IN ( SELECT cortex.engines_of(CURRENT_USER) AS engines_of))) WITH CHECK ((engine IN ( SELECT cortex.engines_of(CURRENT_USER) AS engines_of)));

GRANT SELECT ON TABLE workspace.connections TO cortex_service;
GRANT SELECT ON TABLE workspace.connections TO cortex_agent;
GRANT SELECT ON TABLE workspace.connections TO cortex_reader;
GRANT REFERENCES ON TABLE workspace.connections TO insight_owner;
GRANT REFERENCES ON TABLE workspace.connections TO knowledge_owner;
GRANT REFERENCES ON TABLE workspace.connections TO ui_owner;
GRANT REFERENCES ON TABLE workspace.connections TO engine_mysql_owner;
GRANT SELECT,INSERT,DELETE ON TABLE workspace.connections TO engine_mysql_service;
GRANT REFERENCES ON TABLE workspace.connections TO sonar_owner;
GRANT SELECT ON TABLE workspace.connections TO sonar_service;
-- the cortex's owner passes an engine's account its rights on its connections when it plugs in (cortex.plug_in,
-- cortex.open_to)
GRANT SELECT,INSERT,DELETE,UPDATE,REFERENCES ON TABLE workspace.connections TO cortex_owner WITH GRANT OPTION;

GRANT UPDATE(name) ON TABLE workspace.connections TO engine_mysql_service;

GRANT UPDATE(comment) ON TABLE workspace.connections TO engine_mysql_service;

RESET ROLE;
