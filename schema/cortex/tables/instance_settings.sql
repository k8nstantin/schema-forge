-- cortex.instance_settings: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE cortex_owner;

CREATE TABLE cortex.instance_settings (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    instance uuid NOT NULL,
    name text NOT NULL,
    value text,
    how text NOT NULL,
    config_path text,
    attributes jsonb DEFAULT '{}'::jsonb NOT NULL,
    CONSTRAINT instance_settings_attributes_check CHECK ((jsonb_typeof(attributes) = 'object'::text)),
    CONSTRAINT instance_settings_check CHECK (((how = 'config_file'::text) = (config_path IS NOT NULL))),
    CONSTRAINT instance_settings_config_path_check CHECK ((length(config_path) >= 1)),
    CONSTRAINT instance_settings_how_check CHECK ((how = ANY (ARRAY['runtime'::text, 'persist'::text, 'persist_only'::text, 'config_file'::text, 'command_line'::text]))),
    CONSTRAINT instance_settings_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT instance_settings_name_check CHECK ((length(name) >= 1)),
    CONSTRAINT instance_settings_design_id_key UNIQUE (design, id),
    CONSTRAINT instance_settings_design_instance_name_key UNIQUE (design, instance, name) DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT instance_settings_pkey PRIMARY KEY (id),
    CONSTRAINT instance_settings_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT instance_settings_design_instance_fkey FOREIGN KEY (design, instance) REFERENCES cortex.namespaces(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED
);

COMMENT ON TABLE cortex.instance_settings IS 'a setting an instance is configured with, not left at its build''s default, in every engine''s words alike: its value and how it is set';

COMMENT ON COLUMN cortex.instance_settings.id IS 'a UUIDv7 made with its row';

COMMENT ON COLUMN cortex.instance_settings.design IS 'the design';

COMMENT ON COLUMN cortex.instance_settings.instance IS 'the instance: the design''s top namespace, the server';

COMMENT ON COLUMN cortex.instance_settings.name IS 'the setting, as the engine names it (innodb_buffer_pool_size, validate_password.length; shared_buffers)';

COMMENT ON COLUMN cortex.instance_settings.value IS 'its value as the server gives it; NULL where the server gives NULL';

COMMENT ON COLUMN cortex.instance_settings.how IS 'how it is set: runtime (lost at the next start: MySQL SET GLOBAL), persist (kept and in effect: MySQL SET PERSIST, PostgreSQL ALTER SYSTEM and a reload), persist_only (kept for the next start: MySQL SET PERSIST_ONLY, PostgreSQL ALTER SYSTEM of a setting read at start), config_file (an option file: MySQL''s my.cnf, PostgreSQL''s postgresql.conf), command_line';

COMMENT ON COLUMN cortex.instance_settings.config_path IS 'the option file it is set in, exactly when it is set in one';

COMMENT ON COLUMN cortex.instance_settings.attributes IS 'what else the engine says of it, by name (MySQL 9.7''s variable attributes); empty where nothing';

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON cortex.instance_settings FOR EACH ROW EXECUTE FUNCTION cortex.log_row();

ALTER TABLE cortex.instance_settings ENABLE ROW LEVEL SECURITY;

CREATE POLICY everyone ON cortex.instance_settings TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

CREATE POLICY own_engine ON cortex.instance_settings USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.instance_settings TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.instance_settings TO cortex_agent;
GRANT SELECT ON TABLE cortex.instance_settings TO cortex_reader;
GRANT SELECT ON TABLE cortex.instance_settings TO insight_service;
GRANT SELECT ON TABLE cortex.instance_settings TO knowledge_service;
GRANT SELECT ON TABLE cortex.instance_settings TO ui_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.instance_settings TO engine_mysql_service;

RESET ROLE;
