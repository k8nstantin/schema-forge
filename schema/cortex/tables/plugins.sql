-- cortex.plugins: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE cortex_owner;

CREATE TABLE cortex.plugins (
    id text NOT NULL,
    kind text NOT NULL,
    namespace text NOT NULL,
    name text NOT NULL,
    owner text GENERATED ALWAYS AS ((namespace || '_owner'::text)) STORED,
    account text GENERATED ALWAYS AS ((namespace || '_service'::text)) STORED,
    logged boolean DEFAULT true NOT NULL,
    CONSTRAINT plugins_check CHECK (((kind <> 'engine'::text) OR (namespace = ('engine_'::text || id)))),
    CONSTRAINT plugins_kind_check2 CHECK (((kind <> 'core'::text) OR ((id = 'cortex'::text) AND (namespace = 'cortex'::text)))),
    CONSTRAINT plugins_id_check CHECK ((id ~ '^[a-z][a-z0-9_]*$'::text)),
    CONSTRAINT plugins_kind_check CHECK ((kind = ANY (ARRAY['core'::text, 'engine'::text, 'feature'::text]))),
    CONSTRAINT plugins_name_check CHECK ((length(name) >= 1)),
    CONSTRAINT plugins_namespace_check CHECK ((namespace ~ '^[a-z][a-z0-9_]*$'::text)),
    CONSTRAINT plugins_namespace_key UNIQUE (namespace),
    CONSTRAINT plugins_pkey PRIMARY KEY (id)
);

COMMENT ON TABLE cortex.plugins IS 'every plugin of schema_forge, the cortex among them: its kind, its namespace and its two roles, named after its namespace.';

COMMENT ON COLUMN cortex.plugins.id IS 'as the registry knows it (mysql)';

COMMENT ON COLUMN cortex.plugins.kind IS 'core: the cortex; engine: a database''s plugin; feature: one that adds tables of its own';

COMMENT ON COLUMN cortex.plugins.namespace IS 'the PostgreSQL schema its tables are in (engine_mysql)';

COMMENT ON COLUMN cortex.plugins.name IS 'as people say it (MySQL)';

COMMENT ON COLUMN cortex.plugins.owner IS 'the role that owns its namespace, never signing in (engine_mysql_owner)';

COMMENT ON COLUMN cortex.plugins.account IS 'its service account: the only writer of its namespace, fenced to its engine''s designs (engine_mysql_service)';

COMMENT ON COLUMN cortex.plugins.logged IS 'true when every change of its rows is an operation of a turn, logged in cortex.row_changes; false for a derived plugin, whose rows are worked out again from the design (insight), never logged';

COPY cortex.plugins (id, kind, namespace, name, logged) FROM stdin;
cortex	core	cortex	SchemaForge cortex	t
insight	feature	insight	Insight	f
knowledge	feature	knowledge	Knowledge	f
ui	feature	ui	Canvas	t
mysql	engine	engine_mysql	MySQL	t
\.

GRANT SELECT ON TABLE cortex.plugins TO cortex_service;
GRANT SELECT ON TABLE cortex.plugins TO cortex_agent;
GRANT SELECT ON TABLE cortex.plugins TO cortex_reader;
GRANT SELECT ON TABLE cortex.plugins TO insight_owner;
GRANT SELECT ON TABLE cortex.plugins TO knowledge_owner;
GRANT SELECT ON TABLE cortex.plugins TO ui_owner;
GRANT SELECT ON TABLE cortex.plugins TO engine_mysql_owner;

RESET ROLE;
