-- engine_mysql.columns: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE engine_mysql_owner;

CREATE TABLE engine_mysql.columns (
    id uuid NOT NULL,
    design uuid NOT NULL,
    character_set text,
    default_is_expression boolean DEFAULT false NOT NULL,
    on_update text,
    auto_increment boolean DEFAULT false NOT NULL,
    invisible boolean DEFAULT false NOT NULL,
    srid integer,
    column_format text,
    storage text,
    compression_dictionary uuid,
    engine_attribute text,
    secondary_engine_attribute text,
    flavor_options jsonb DEFAULT '{}'::jsonb NOT NULL,
    compression_dictionary_name text,
    CONSTRAINT columns_column_format_check CHECK ((column_format = ANY (ARRAY['FIXED'::text, 'DYNAMIC'::text, 'DEFAULT'::text, 'COMPRESSED'::text]))),
    CONSTRAINT columns_compression_dictionary_name_check CHECK ((length(compression_dictionary_name) >= 1)),
    CONSTRAINT columns_compression_target_check CHECK (((num_nonnulls(compression_dictionary, compression_dictionary_name) = 0) OR ((num_nonnulls(compression_dictionary, compression_dictionary_name) = 1) AND (column_format = 'COMPRESSED'::text)))),
    CONSTRAINT columns_flavor_options_check CHECK ((jsonb_typeof(flavor_options) = 'object'::text)),
    CONSTRAINT columns_storage_check CHECK ((storage = ANY (ARRAY['DISK'::text, 'MEMORY'::text]))),
    CONSTRAINT columns_design_id_key UNIQUE (design, id),
    CONSTRAINT columns_pkey PRIMARY KEY (id),
    CONSTRAINT columns_design_compression_dictionary_fkey FOREIGN KEY (design, compression_dictionary) REFERENCES cortex.objects(design, id) ON DELETE RESTRICT DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT columns_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT columns_design_id_fkey FOREIGN KEY (design, id) REFERENCES cortex.columns(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED
);

COMMENT ON TABLE engine_mysql.columns IS 'what MySQL says of a column beyond the cortex (its type with UNSIGNED and ZEROFILL is the cortex''s type, as COLUMN_TYPE writes it).';

COMMENT ON COLUMN engine_mysql.columns.id IS 'its cortex column';

COMMENT ON COLUMN engine_mysql.columns.design IS 'the design';

COMMENT ON COLUMN engine_mysql.columns.character_set IS 'its character set where written; NULL for its table''s';

COMMENT ON COLUMN engine_mysql.columns.default_is_expression IS 'true when its default is an expression written in parentheses or CURRENT_TIMESTAMP, not a literal';

COMMENT ON COLUMN engine_mysql.columns.on_update IS 'ON UPDATE, as written (CURRENT_TIMESTAMP(3)); NULL for none';

COMMENT ON COLUMN engine_mysql.columns.auto_increment IS 'true for the column the server numbers';

COMMENT ON COLUMN engine_mysql.columns.invisible IS 'true when INVISIBLE (8.0.23 and later)';

COMMENT ON COLUMN engine_mysql.columns.srid IS 'SRID of a spatial column, where written (8.0 and later)';

COMMENT ON COLUMN engine_mysql.columns.column_format IS 'COLUMN_FORMAT, where written (COMPRESSED is Percona''s)';

COMMENT ON COLUMN engine_mysql.columns.storage IS 'STORAGE, where written';

COMMENT ON COLUMN engine_mysql.columns.compression_dictionary IS 'Percona: the dictionary a COMPRESSED column is compressed with; NULL for none';

COMMENT ON COLUMN engine_mysql.columns.engine_attribute IS 'ENGINE_ATTRIBUTE, a JSON text, where written';

COMMENT ON COLUMN engine_mysql.columns.secondary_engine_attribute IS 'SECONDARY_ENGINE_ATTRIBUTE, where written';

COMMENT ON COLUMN engine_mysql.columns.flavor_options IS 'what only its flavor says of it, by the keys its flavor declares';

COMMENT ON COLUMN engine_mysql.columns.compression_dictionary_name IS 'Percona: for a dictionary not in the design, its name, as the server holds it; NULL otherwise';

CREATE INDEX columns_compression_dictionary ON engine_mysql.columns USING btree (design, compression_dictionary);

CREATE CONSTRAINT TRIGGER check_flavor AFTER INSERT OR UPDATE ON engine_mysql.columns DEFERRABLE INITIALLY IMMEDIATE FOR EACH ROW EXECUTE FUNCTION engine_mysql.check_flavor();

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON engine_mysql.columns FOR EACH ROW EXECUTE FUNCTION cortex.log_row();

ALTER TABLE engine_mysql.columns ENABLE ROW LEVEL SECURITY;

CREATE POLICY everyone ON engine_mysql.columns TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

CREATE POLICY own_engine ON engine_mysql.columns USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

GRANT SELECT ON TABLE engine_mysql.columns TO cortex_service;
GRANT SELECT ON TABLE engine_mysql.columns TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.columns TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.columns TO engine_mysql_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.columns TO cortex_owner;

RESET ROLE;
