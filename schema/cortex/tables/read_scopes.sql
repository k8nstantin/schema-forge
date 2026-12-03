-- cortex.read_scopes: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE cortex_owner;

CREATE TABLE cortex.read_scopes (
    id uuid DEFAULT uuidv7() NOT NULL,
    connection uuid NOT NULL,
    everything boolean NOT NULL,
    made_at timestamp with time zone DEFAULT now() NOT NULL,
    layers text[] DEFAULT '{definitions}'::text[] NOT NULL,
    CONSTRAINT read_scopes_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT read_scopes_layers_check CHECK (((layers <@ ARRAY['definitions'::text, 'size'::text, 'activity'::text, 'snapshot'::text]) AND ('definitions'::text = ANY (layers)))),
    CONSTRAINT read_scopes_pkey PRIMARY KEY (id),
    CONSTRAINT read_scopes_connection_fkey FOREIGN KEY (connection) REFERENCES cortex.workspace_connections(id) ON DELETE CASCADE
);

COMMENT ON TABLE cortex.read_scopes IS 'a choice of what to read from a connection: everything, or the kinds and objects chosen; never changed, a new choice is a new row';

COMMENT ON COLUMN cortex.read_scopes.id IS 'a UUIDv7 made with its row';

COMMENT ON COLUMN cortex.read_scopes.connection IS 'the connection it reads';

COMMENT ON COLUMN cortex.read_scopes.everything IS 'true: every object the engine reads at the server''s version, with no kinds and no objects';

COMMENT ON COLUMN cortex.read_scopes.made_at IS 'when it was chosen';

COMMENT ON COLUMN cortex.read_scopes.layers IS 'what the extract learns: definitions always; size (rows and bytes as the server estimates them), activity (reads and writes since the server started), snapshot (kept so the next extract can draw what grew)';

CREATE INDEX read_scopes_connection ON cortex.read_scopes USING btree (connection);

GRANT SELECT,INSERT ON TABLE cortex.read_scopes TO cortex_service;
GRANT SELECT ON TABLE cortex.read_scopes TO cortex_agent;
GRANT SELECT ON TABLE cortex.read_scopes TO cortex_reader;

RESET ROLE;
