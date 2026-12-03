-- cortex.engine_versions: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE cortex_owner;

CREATE TABLE cortex.engine_versions (
    id text NOT NULL,
    engine text NOT NULL,
    version text NOT NULL,
    name text NOT NULL,
    "position" numeric NOT NULL,
    CONSTRAINT engine_versions_check CHECK ((id = ((engine || '/'::text) || version))),
    CONSTRAINT engine_versions_name_check CHECK ((length(name) >= 1)),
    CONSTRAINT engine_versions_position_check CHECK (("position" > (0)::numeric)),
    CONSTRAINT engine_versions_version_check CHECK ((version ~ '^[0-9A-Za-z][0-9A-Za-z.\-]*$'::text)),
    CONSTRAINT engine_versions_engine_position_key UNIQUE (engine, "position"),
    CONSTRAINT engine_versions_engine_version_key UNIQUE (engine, version),
    CONSTRAINT engine_versions_pkey PRIMARY KEY (id),
    CONSTRAINT engine_versions_engine_fkey FOREIGN KEY (engine) REFERENCES cortex.engines(id) ON DELETE CASCADE
);

COMMENT ON TABLE cortex.engine_versions IS 'the versions of each engine''s database a design may be made for, oldest first.';

COMMENT ON COLUMN cortex.engine_versions.id IS '<engine>/<version>: mysql/8.4';

COMMENT ON COLUMN cortex.engine_versions.engine IS 'the engine';

COMMENT ON COLUMN cortex.engine_versions.version IS 'as the engine names it (5.7, 18)';

COMMENT ON COLUMN cortex.engine_versions.name IS 'as people say it (MySQL 8.4)';

COMMENT ON COLUMN cortex.engine_versions."position" IS 'its place among the engine''s versions, oldest first: versions compare by it';

COPY cortex.engine_versions (id, engine, version, name, "position") FROM stdin;
mysql/5.7	mysql	5.7	MySQL 5.7	1
mysql/8.0	mysql	8.0	MySQL 8.0	2
mysql/8.4	mysql	8.4	MySQL 8.4	3
mysql/9.7	mysql	9.7	MySQL 9.7	4
\.

GRANT SELECT ON TABLE cortex.engine_versions TO cortex_service;
GRANT SELECT ON TABLE cortex.engine_versions TO cortex_agent;
GRANT SELECT ON TABLE cortex.engine_versions TO cortex_reader;
GRANT REFERENCES ON TABLE cortex.engine_versions TO insight_owner;
GRANT SELECT ON TABLE cortex.engine_versions TO insight_service;
GRANT REFERENCES ON TABLE cortex.engine_versions TO knowledge_owner;
GRANT SELECT ON TABLE cortex.engine_versions TO knowledge_service;
GRANT REFERENCES ON TABLE cortex.engine_versions TO ui_owner;
GRANT SELECT ON TABLE cortex.engine_versions TO ui_service;
GRANT REFERENCES ON TABLE cortex.engine_versions TO engine_mysql_owner;
GRANT SELECT ON TABLE cortex.engine_versions TO engine_mysql_service;

RESET ROLE;
