-- cortex.columns: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE cortex_owner;

CREATE TABLE cortex.columns (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    object uuid NOT NULL,
    "position" integer NOT NULL,
    name text NOT NULL,
    type text NOT NULL,
    nullable boolean NOT NULL,
    default_value text,
    generated_expression text,
    generated_stored boolean,
    "collation" text,
    comment text,
    CONSTRAINT columns_check CHECK (((generated_expression IS NULL) = (generated_stored IS NULL))),
    CONSTRAINT columns_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT columns_name_check CHECK ((length(name) >= 1)),
    CONSTRAINT columns_position_check CHECK (("position" >= 1)),
    CONSTRAINT columns_type_check CHECK ((length(type) >= 1)),
    CONSTRAINT columns_design_id_key UNIQUE (design, id),
    CONSTRAINT columns_object_name_key UNIQUE (object, name) DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT columns_object_position_key UNIQUE (object, "position") DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT columns_pkey PRIMARY KEY (id),
    CONSTRAINT columns_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT columns_design_object_fkey FOREIGN KEY (design, object) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED
);

COMMENT ON TABLE cortex.columns IS 'the columns of an object that has them (a table, a view), in order, with what every engine says of a column; what only one engine says is its plugin''s, with the same id.';

COMMENT ON COLUMN cortex.columns.id IS 'a UUIDv7 made with its row, kept when the name changes';

COMMENT ON COLUMN cortex.columns.design IS 'the design';

COMMENT ON COLUMN cortex.columns.object IS 'the object it belongs to';

COMMENT ON COLUMN cortex.columns."position" IS 'its place in the object, as the server orders it: 1, 2, 3';

COMMENT ON COLUMN cortex.columns.name IS 'as the engine names it (total)';

COMMENT ON COLUMN cortex.columns.type IS 'its type as the engine writes it at the design''s version (decimal(12,2))';

COMMENT ON COLUMN cortex.columns.nullable IS 'true when it may hold null';

COMMENT ON COLUMN cortex.columns.default_value IS 'its default as the engine writes it: a literal quoted, an expression as written; NULL for none';

COMMENT ON COLUMN cortex.columns.generated_expression IS 'the expression it is computed from, as the engine writes it; NULL when not computed';

COMMENT ON COLUMN cortex.columns.generated_stored IS 'for a computed column, true when stored, false when computed as read; NULL otherwise';

COMMENT ON COLUMN cortex.columns."collation" IS 'its collation where it is not its object''s, as the engine names it; NULL for the object''s';

COMMENT ON COLUMN cortex.columns.comment IS 'what it holds: written into its SQL';

CREATE INDEX columns_object ON cortex.columns USING btree (design, object);

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON cortex.columns FOR EACH ROW EXECUTE FUNCTION cortex.log_row();

ALTER TABLE cortex.columns ENABLE ROW LEVEL SECURITY;

CREATE POLICY everyone ON cortex.columns TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

CREATE POLICY own_engine ON cortex.columns USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.columns TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.columns TO cortex_agent;
GRANT SELECT ON TABLE cortex.columns TO cortex_reader;
GRANT REFERENCES ON TABLE cortex.columns TO insight_owner;
GRANT SELECT ON TABLE cortex.columns TO insight_service;
GRANT REFERENCES ON TABLE cortex.columns TO knowledge_owner;
GRANT SELECT ON TABLE cortex.columns TO knowledge_service;
GRANT REFERENCES ON TABLE cortex.columns TO ui_owner;
GRANT SELECT ON TABLE cortex.columns TO ui_service;
GRANT REFERENCES ON TABLE cortex.columns TO engine_mysql_owner;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.columns TO engine_mysql_service;

RESET ROLE;
