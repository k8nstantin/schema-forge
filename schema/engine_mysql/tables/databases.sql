-- engine_mysql.databases: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE engine_mysql_owner;

CREATE TABLE engine_mysql.databases (
    id uuid NOT NULL,
    design uuid NOT NULL,
    character_set text NOT NULL,
    "collation" text NOT NULL,
    encryption boolean,
    read_only boolean,
    flavor_options jsonb DEFAULT '{}'::jsonb NOT NULL,
    CONSTRAINT databases_flavor_options_check CHECK ((jsonb_typeof(flavor_options) = 'object'::text)),
    CONSTRAINT databases_design_id_key UNIQUE (design, id),
    CONSTRAINT databases_pkey PRIMARY KEY (id),
    CONSTRAINT databases_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT databases_design_id_fkey FOREIGN KEY (design, id) REFERENCES cortex.namespaces(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED
);

COMMENT ON TABLE engine_mysql.databases IS 'a database (a schema, in MySQL''s words) of the server: a namespace under its instance, with what MySQL says of it.';

COMMENT ON COLUMN engine_mysql.databases.id IS 'its cortex namespace';

COMMENT ON COLUMN engine_mysql.databases.design IS 'the design';

COMMENT ON COLUMN engine_mysql.databases.character_set IS 'its default character set (utf8mb4)';

COMMENT ON COLUMN engine_mysql.databases."collation" IS 'its default collation (utf8mb4_0900_ai_ci)';

COMMENT ON COLUMN engine_mysql.databases.encryption IS 'its default encryption (DEFAULT ENCRYPTION, 8.0.16 and later); NULL before';

COMMENT ON COLUMN engine_mysql.databases.read_only IS 'true when made read only (READ ONLY, 8.0.22 and later); NULL before';

COMMENT ON COLUMN engine_mysql.databases.flavor_options IS 'what only its flavor says of it, by the keys its flavor declares';

CREATE CONSTRAINT TRIGGER check_flavor AFTER INSERT OR UPDATE ON engine_mysql.databases DEFERRABLE INITIALLY IMMEDIATE FOR EACH ROW EXECUTE FUNCTION engine_mysql.check_flavor();

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON engine_mysql.databases FOR EACH ROW EXECUTE FUNCTION cortex.log_row();

ALTER TABLE engine_mysql.databases ENABLE ROW LEVEL SECURITY;

CREATE POLICY everyone ON engine_mysql.databases TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

CREATE POLICY own_engine ON engine_mysql.databases USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

GRANT SELECT ON TABLE engine_mysql.databases TO cortex_service;
GRANT SELECT ON TABLE engine_mysql.databases TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.databases TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.databases TO engine_mysql_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.databases TO cortex_owner;

RESET ROLE;
