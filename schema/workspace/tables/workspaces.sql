-- workspace.workspaces: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE workspace_owner;

CREATE TABLE workspace.workspaces (
    id uuid DEFAULT uuidv7() NOT NULL,
    name text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT workspaces_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT workspaces_name_check CHECK (((length(name) >= 1) AND (length(name) <= 100))),
    CONSTRAINT workspaces_name_key UNIQUE (name),
    CONSTRAINT workspaces_pkey PRIMARY KEY (id)
);

COMMENT ON TABLE workspace.workspaces IS 'a workspace: what its captures, connections and schemas belong to; one, written by the install, until there are users (docs/reading_a_source.xml)';

COMMENT ON COLUMN workspace.workspaces.id IS 'a UUIDv7 made with its row';

COMMENT ON COLUMN workspace.workspaces.name IS 'its name, as people call it';

COMMENT ON COLUMN workspace.workspaces.created_at IS 'when it was made';

ALTER TABLE workspace.workspaces ENABLE ROW LEVEL SECURITY;

CREATE POLICY everyone ON workspace.workspaces TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

GRANT SELECT ON TABLE workspace.workspaces TO cortex_service;
GRANT SELECT ON TABLE workspace.workspaces TO cortex_agent;
GRANT SELECT ON TABLE workspace.workspaces TO cortex_reader;
GRANT REFERENCES ON TABLE workspace.workspaces TO insight_owner;
GRANT REFERENCES ON TABLE workspace.workspaces TO knowledge_owner;
GRANT REFERENCES ON TABLE workspace.workspaces TO ui_owner;
GRANT REFERENCES ON TABLE workspace.workspaces TO engine_mysql_owner;
GRANT REFERENCES ON TABLE workspace.workspaces TO sonar_owner;

-- the rows the install writes: the one workspace
INSERT INTO workspace.workspaces (name) VALUES ('workspace');

RESET ROLE;
