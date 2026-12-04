-- cortex.engines: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE cortex_owner;

CREATE TABLE cortex.engines (
    id text NOT NULL,
    plugin text NOT NULL,
    name text NOT NULL,
    CONSTRAINT engines_id_check CHECK ((id ~ '^[a-z][a-z0-9_]*$'::text)),
    CONSTRAINT engines_name_check CHECK ((length(name) >= 1)),
    CONSTRAINT engines_pkey PRIMARY KEY (id),
    CONSTRAINT engines_plugin_fkey FOREIGN KEY (plugin) REFERENCES cortex.plugins(id) ON DELETE CASCADE
);

COMMENT ON TABLE cortex.engines IS 'the databases designs are made for, each brought by its plugin.';

COMMENT ON COLUMN cortex.engines.id IS 'as the registry knows it (mysql)';

COMMENT ON COLUMN cortex.engines.plugin IS 'the plugin that brings it';

COMMENT ON COLUMN cortex.engines.name IS 'as people say it (MySQL)';

COPY cortex.engines (id, plugin, name) FROM stdin;
mysql	mysql	MySQL
\.

CREATE INDEX engines_plugin ON cortex.engines USING btree (plugin);

GRANT SELECT ON TABLE cortex.engines TO cortex_service;
GRANT SELECT ON TABLE cortex.engines TO cortex_agent;
GRANT SELECT ON TABLE cortex.engines TO cortex_reader;
GRANT REFERENCES ON TABLE cortex.engines TO insight_owner;
GRANT SELECT ON TABLE cortex.engines TO insight_service;
GRANT REFERENCES ON TABLE cortex.engines TO knowledge_owner;
GRANT SELECT ON TABLE cortex.engines TO knowledge_service;
GRANT REFERENCES ON TABLE cortex.engines TO ui_owner;
GRANT SELECT ON TABLE cortex.engines TO ui_service;
GRANT REFERENCES ON TABLE cortex.engines TO engine_mysql_owner;
GRANT REFERENCES ON TABLE cortex.engines TO sonar_owner;
GRANT REFERENCES ON TABLE cortex.engines TO workspace_owner;
GRANT SELECT ON TABLE cortex.engines TO engine_mysql_service;

RESET ROLE;
