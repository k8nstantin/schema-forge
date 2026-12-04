-- sonar.workspace_settings: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE sonar_owner;

CREATE TABLE sonar.workspace_settings (
    id uuid DEFAULT uuidv7() NOT NULL,
    workspace uuid NOT NULL,
    connection uuid,
    capture uuid,
    setting text NOT NULL,
    value_type text NOT NULL,
    value_integer bigint,
    value_number numeric,
    value_text text,
    value_boolean boolean,
    set_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT workspace_settings_check CHECK (((connection IS NULL) OR (capture IS NULL))),
    CONSTRAINT workspace_settings_check1 CHECK ((num_nonnulls(value_integer, value_number, value_text, value_boolean) = 1)),
    CONSTRAINT workspace_settings_check2 CHECK ((((value_type = 'integer'::text) = (value_integer IS NOT NULL)) AND ((value_type = 'number'::text) = (value_number IS NOT NULL)) AND ((value_type = 'text'::text) = (value_text IS NOT NULL)) AND ((value_type = 'boolean'::text) = (value_boolean IS NOT NULL)))),
    CONSTRAINT workspace_settings_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT workspace_settings_pkey PRIMARY KEY (id),
    CONSTRAINT workspace_settings_workspace_connection_capture_setting_key UNIQUE NULLS NOT DISTINCT (workspace, connection, capture, setting),
    CONSTRAINT workspace_settings_capture_fkey FOREIGN KEY (capture) REFERENCES sonar.captures(id) ON DELETE CASCADE,
    CONSTRAINT workspace_settings_connection_fkey FOREIGN KEY (connection) REFERENCES workspace.connections(id) ON DELETE CASCADE,
    CONSTRAINT workspace_settings_setting_value_type_fkey FOREIGN KEY (setting, value_type) REFERENCES sonar.settings(id, value_type) ON DELETE CASCADE,
    CONSTRAINT workspace_settings_workspace_fkey FOREIGN KEY (workspace) REFERENCES workspace.workspaces(id) ON DELETE CASCADE
);

COMMENT ON TABLE sonar.workspace_settings IS 'one value of a Sonar setting, typed as its setting declares, set in the app: a workspace''s default (no connection, no capture), a connection''s own (it wins over the workspace''s), or the value a capture ran with (copied when it starts, never changed); a setting with no row reads its declared default (docs/reading_a_source.xml)';

COMMENT ON COLUMN sonar.workspace_settings.id IS 'a UUIDv7 made with its row';

COMMENT ON COLUMN sonar.workspace_settings.workspace IS 'the workspace';

COMMENT ON COLUMN sonar.workspace_settings.connection IS 'the connection it is the value for; NULL: not one connection''s';

COMMENT ON COLUMN sonar.workspace_settings.capture IS 'the capture that ran with it; NULL: a default, not a capture''s';

COMMENT ON COLUMN sonar.workspace_settings.setting IS 'the setting, as sonar.settings declares it';

COMMENT ON COLUMN sonar.workspace_settings.value_type IS 'its setting''s type, carried so the key checks the value''s column';

COMMENT ON COLUMN sonar.workspace_settings.value_integer IS 'the value, an integer setting''s';

COMMENT ON COLUMN sonar.workspace_settings.value_number IS 'the value, a number setting''s';

COMMENT ON COLUMN sonar.workspace_settings.value_text IS 'the value, a text setting''s';

COMMENT ON COLUMN sonar.workspace_settings.value_boolean IS 'the value, a boolean setting''s';

COMMENT ON COLUMN sonar.workspace_settings.set_at IS 'when it was set';

CREATE INDEX workspace_settings_capture ON sonar.workspace_settings USING btree (capture);

CREATE INDEX workspace_settings_connection ON sonar.workspace_settings USING btree (connection);

CREATE INDEX workspace_settings_setting ON sonar.workspace_settings USING btree (setting, value_type);

ALTER TABLE sonar.workspace_settings ENABLE ROW LEVEL SECURITY;

CREATE POLICY everyone ON sonar.workspace_settings TO cortex_owner, cortex_service, cortex_agent, cortex_reader, sonar_service USING (true) WITH CHECK (true);

GRANT SELECT,INSERT,DELETE ON TABLE sonar.workspace_settings TO sonar_service;
GRANT SELECT ON TABLE sonar.workspace_settings TO cortex_service;
GRANT SELECT ON TABLE sonar.workspace_settings TO cortex_agent;
GRANT SELECT ON TABLE sonar.workspace_settings TO cortex_reader;

GRANT UPDATE(value_integer) ON TABLE sonar.workspace_settings TO sonar_service;

GRANT UPDATE(value_number) ON TABLE sonar.workspace_settings TO sonar_service;

GRANT UPDATE(value_text) ON TABLE sonar.workspace_settings TO sonar_service;

GRANT UPDATE(value_boolean) ON TABLE sonar.workspace_settings TO sonar_service;

GRANT UPDATE(set_at) ON TABLE sonar.workspace_settings TO sonar_service;

RESET ROLE;
