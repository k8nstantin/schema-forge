-- sonar.captures: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE sonar_owner;

CREATE TABLE sonar.captures (
    id uuid DEFAULT uuidv7() NOT NULL,
    workspace uuid NOT NULL,
    kind text NOT NULL,
    engine text NOT NULL,
    source text NOT NULL,
    connection uuid,
    dump_name text,
    dump_sha256 text,
    source_version text,
    flavor text,
    source_identity text,
    account text,
    state text DEFAULT 'probing'::text NOT NULL,
    why text,
    started_at timestamp with time zone DEFAULT now() NOT NULL,
    ended_at timestamp with time zone,
    sharing text DEFAULT 'private'::text NOT NULL,
    design uuid,
    CONSTRAINT captures_check CHECK ((((source = 'dump'::text) = (dump_name IS NOT NULL)) AND ((dump_name IS NULL) = (dump_sha256 IS NULL)))),
    CONSTRAINT captures_check1 CHECK (((source = 'connection'::text) OR (connection IS NULL))),
    CONSTRAINT captures_check2 CHECK (((state = ANY (ARRAY['probing'::text, 'listed'::text, 'reading'::text, 'paused'::text])) = (ended_at IS NULL))),
    CONSTRAINT captures_check3 CHECK (((state = ANY (ARRAY['paused'::text, 'failed'::text, 'cancelled'::text])) = (why IS NOT NULL))),
    CONSTRAINT captures_check4 CHECK (((design IS NULL) OR (state = 'captured'::text))),
    CONSTRAINT captures_dump_name_check CHECK ((length(dump_name) >= 1)),
    CONSTRAINT captures_dump_sha256_check CHECK ((dump_sha256 ~ '^[0-9a-f]{64}$'::text)),
    CONSTRAINT captures_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT captures_sharing_check CHECK ((sharing = ANY (ARRAY['private'::text, 'shared'::text, 'global'::text]))),
    CONSTRAINT captures_source_check CHECK ((source = ANY (ARRAY['connection'::text, 'dump'::text]))),
    CONSTRAINT captures_state_check CHECK ((state = ANY (ARRAY['probing'::text, 'listed'::text, 'reading'::text, 'paused'::text, 'captured'::text, 'failed'::text, 'cancelled'::text]))),
    CONSTRAINT captures_why_check CHECK ((length(why) >= 1)),
    CONSTRAINT captures_pkey PRIMARY KEY (id),
    CONSTRAINT captures_connection_fkey FOREIGN KEY (connection) REFERENCES workspace.connections(id) ON DELETE SET NULL,
    CONSTRAINT captures_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE SET NULL,
    CONSTRAINT captures_engine_fkey FOREIGN KEY (engine) REFERENCES cortex.engines(id),
    CONSTRAINT captures_engine_flavor_fkey FOREIGN KEY (engine, flavor) REFERENCES cortex.engine_flavors(engine, flavor),
    CONSTRAINT captures_kind_fkey FOREIGN KEY (kind) REFERENCES sonar.capture_kinds(id),
    CONSTRAINT captures_workspace_fkey FOREIGN KEY (workspace) REFERENCES workspace.workspaces(id) ON DELETE CASCADE
);

COMMENT ON TABLE sonar.captures IS 'one capture Sonar made: a read of a source, from a saved connection or a dump, of one kind; what the source answered is its rows (sonar.capture_rows, a table of its own), the plan it followed its items, the settings it ran with rows of sonar.workspace_settings; a workspace''s, shared as it says (docs/reading_a_source.xml)';

COMMENT ON COLUMN sonar.captures.id IS 'a UUIDv7 made with its row';

COMMENT ON COLUMN sonar.captures.workspace IS 'the workspace it belongs to';

COMMENT ON COLUMN sonar.captures.kind IS 'what it reads, as sonar.capture_kinds declares it';

COMMENT ON COLUMN sonar.captures.engine IS 'the engine that read it';

COMMENT ON COLUMN sonar.captures.source IS 'connection: read from a server through a saved connection; dump: a dump file replayed into a throwaway server of its version, then read';

COMMENT ON COLUMN sonar.captures.connection IS 'the connection it was read through; NULL for a dump, or once the connection is removed (the capture is kept)';

COMMENT ON COLUMN sonar.captures.dump_name IS 'the dump file''s name, a dump''s';

COMMENT ON COLUMN sonar.captures.dump_sha256 IS 'the dump file''s SHA-256, so the same file is known again';

COMMENT ON COLUMN sonar.captures.source_version IS 'the version the source gave, as it gave it';

COMMENT ON COLUMN sonar.captures.flavor IS 'the flavour the engine found it to be';

COMMENT ON COLUMN sonar.captures.source_identity IS 'the source''s own identity as it gives it (MySQL: @@server_uuid); NULL for a source that gives none';

COMMENT ON COLUMN sonar.captures.account IS 'the account it read as, as the source named it; never a secret';

COMMENT ON COLUMN sonar.captures.state IS 'probing, listed (its plan made, nothing read), reading, paused, captured, failed, cancelled';

COMMENT ON COLUMN sonar.captures.why IS 'why it paused, failed or was cancelled, in words; never a secret';

COMMENT ON COLUMN sonar.captures.started_at IS 'when it began';

COMMENT ON COLUMN sonar.captures.ended_at IS 'when it ended; NULL while it runs or is paused';

COMMENT ON COLUMN sonar.captures.sharing IS 'private: its workspace''s; shared: workspaces it is shared with; global: every workspace (shared and global come with workspaces of their own)';

COMMENT ON COLUMN sonar.captures.design IS 'the schema populated from it; NULL until one is, or once that schema is deleted';

CREATE INDEX captures_connection ON sonar.captures USING btree (connection);

CREATE INDEX captures_design ON sonar.captures USING btree (design);

CREATE INDEX captures_engine_flavor ON sonar.captures USING btree (engine, flavor);

CREATE INDEX captures_kind ON sonar.captures USING btree (kind);

CREATE INDEX captures_workspace ON sonar.captures USING btree (workspace);

ALTER TABLE sonar.captures ENABLE ROW LEVEL SECURITY;

CREATE POLICY everyone ON sonar.captures TO cortex_owner, cortex_service, cortex_agent, cortex_reader, sonar_service USING (true) WITH CHECK (true);

CREATE POLICY own_engine ON sonar.captures USING ((engine IN ( SELECT cortex.engines_of(CURRENT_USER) AS engines_of))) WITH CHECK ((engine IN ( SELECT cortex.engines_of(CURRENT_USER) AS engines_of)));

-- no DELETE: a capture is dropped whole by sonar.drop_capture alone, its own tables with it
GRANT SELECT,INSERT ON TABLE sonar.captures TO sonar_service;
GRANT SELECT ON TABLE sonar.captures TO cortex_service;
GRANT SELECT ON TABLE sonar.captures TO cortex_agent;
GRANT SELECT ON TABLE sonar.captures TO cortex_reader;
GRANT SELECT,REFERENCES ON TABLE sonar.captures TO engine_mysql_owner;
GRANT SELECT ON TABLE sonar.captures TO engine_mysql_service;
GRANT REFERENCES ON TABLE sonar.captures TO insight_owner;
GRANT REFERENCES ON TABLE sonar.captures TO knowledge_owner;
GRANT REFERENCES ON TABLE sonar.captures TO ui_owner;

GRANT UPDATE(source_version) ON TABLE sonar.captures TO sonar_service;

GRANT UPDATE(flavor) ON TABLE sonar.captures TO sonar_service;

GRANT UPDATE(source_identity) ON TABLE sonar.captures TO sonar_service;

GRANT UPDATE(account) ON TABLE sonar.captures TO sonar_service;

GRANT UPDATE(state) ON TABLE sonar.captures TO sonar_service;

GRANT UPDATE(why) ON TABLE sonar.captures TO sonar_service;

GRANT UPDATE(ended_at) ON TABLE sonar.captures TO sonar_service;

GRANT UPDATE(sharing) ON TABLE sonar.captures TO sonar_service;

GRANT UPDATE(design) ON TABLE sonar.captures TO sonar_service;

RESET ROLE;
