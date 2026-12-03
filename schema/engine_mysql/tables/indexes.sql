-- engine_mysql.indexes: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE engine_mysql_owner;

CREATE TABLE engine_mysql.indexes (
    id uuid NOT NULL,
    design uuid NOT NULL,
    kind text DEFAULT 'index'::text NOT NULL,
    parser text,
    key_block_size integer,
    invisible boolean DEFAULT false NOT NULL,
    engine_attribute text,
    secondary_engine_attribute text,
    flavor_options jsonb DEFAULT '{}'::jsonb NOT NULL,
    CONSTRAINT indexes_check CHECK (((parser IS NULL) OR (kind = 'fulltext'::text))),
    CONSTRAINT indexes_flavor_options_check CHECK ((jsonb_typeof(flavor_options) = 'object'::text)),
    CONSTRAINT indexes_key_block_size_check CHECK ((key_block_size > 0)),
    CONSTRAINT indexes_kind_check CHECK ((kind = ANY (ARRAY['index'::text, 'fulltext'::text, 'spatial'::text]))),
    CONSTRAINT indexes_design_id_key UNIQUE (design, id),
    CONSTRAINT indexes_pkey PRIMARY KEY (id),
    CONSTRAINT indexes_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT indexes_design_id_fkey FOREIGN KEY (design, id) REFERENCES cortex.indexes(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED
);

COMMENT ON TABLE engine_mysql.indexes IS 'what MySQL says of an index beyond the cortex (its method, BTREE or HASH, and its uniqueness are the cortex''s).';

COMMENT ON COLUMN engine_mysql.indexes.id IS 'its cortex index';

COMMENT ON COLUMN engine_mysql.indexes.design IS 'the design';

COMMENT ON COLUMN engine_mysql.indexes.kind IS 'a plain index, a FULLTEXT or a SPATIAL one';

COMMENT ON COLUMN engine_mysql.indexes.parser IS 'a FULLTEXT index''s WITH PARSER (ngram); NULL for none';

COMMENT ON COLUMN engine_mysql.indexes.key_block_size IS 'KEY_BLOCK_SIZE, where written';

COMMENT ON COLUMN engine_mysql.indexes.invisible IS 'true when INVISIBLE (8.0 and later)';

COMMENT ON COLUMN engine_mysql.indexes.engine_attribute IS 'ENGINE_ATTRIBUTE, where written';

COMMENT ON COLUMN engine_mysql.indexes.secondary_engine_attribute IS 'SECONDARY_ENGINE_ATTRIBUTE, where written';

COMMENT ON COLUMN engine_mysql.indexes.flavor_options IS 'what only its flavor says of it, by the keys its flavor declares';

CREATE CONSTRAINT TRIGGER check_flavor AFTER INSERT OR UPDATE ON engine_mysql.indexes DEFERRABLE INITIALLY IMMEDIATE FOR EACH ROW EXECUTE FUNCTION engine_mysql.check_flavor();

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON engine_mysql.indexes FOR EACH ROW EXECUTE FUNCTION cortex.log_row();

ALTER TABLE engine_mysql.indexes ENABLE ROW LEVEL SECURITY;

CREATE POLICY everyone ON engine_mysql.indexes TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

CREATE POLICY own_engine ON engine_mysql.indexes USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

GRANT SELECT ON TABLE engine_mysql.indexes TO cortex_service;
GRANT SELECT ON TABLE engine_mysql.indexes TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.indexes TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.indexes TO engine_mysql_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.indexes TO cortex_owner;

RESET ROLE;
