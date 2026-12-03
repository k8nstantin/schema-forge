-- cortex.constraint_columns: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE cortex_owner;

CREATE TABLE cortex.constraint_columns (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    "constraint" uuid NOT NULL,
    "position" integer NOT NULL,
    "column" uuid NOT NULL,
    to_column uuid,
    to_column_name text,
    CONSTRAINT constraint_columns_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT constraint_columns_position_check CHECK (("position" >= 1)),
    CONSTRAINT constraint_columns_target_check CHECK (((to_column IS NULL) OR (to_column_name IS NULL))),
    CONSTRAINT constraint_columns_to_column_name_check CHECK ((length(to_column_name) >= 1)),
    CONSTRAINT constraint_columns_constraint_position_key UNIQUE ("constraint", "position") DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT constraint_columns_design_id_key UNIQUE (design, id),
    CONSTRAINT constraint_columns_pkey PRIMARY KEY (id),
    CONSTRAINT constraint_columns_design_column_fkey FOREIGN KEY (design, "column") REFERENCES cortex.columns(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT constraint_columns_design_constraint_fkey FOREIGN KEY (design, "constraint") REFERENCES cortex.constraints(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT constraint_columns_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT constraint_columns_design_to_column_fkey FOREIGN KEY (design, to_column) REFERENCES cortex.columns(design, id) ON DELETE RESTRICT DEFERRABLE INITIALLY DEFERRED
);

COMMENT ON TABLE cortex.constraint_columns IS 'the columns of a key, in order; for a foreign key, each with the column of the other table it refers to.';

COMMENT ON COLUMN cortex.constraint_columns.id IS 'a UUIDv7 made with its row';

COMMENT ON COLUMN cortex.constraint_columns.design IS 'the design';

COMMENT ON COLUMN cortex.constraint_columns."constraint" IS 'the key';

COMMENT ON COLUMN cortex.constraint_columns."position" IS 'its place in the key: 1 first';

COMMENT ON COLUMN cortex.constraint_columns."column" IS 'a column of the key''s table';

COMMENT ON COLUMN cortex.constraint_columns.to_column IS 'for a foreign key, the column it refers to; NULL otherwise';

COMMENT ON COLUMN cortex.constraint_columns.to_column_name IS 'for a foreign key to a table not in the design, the name of the column it refers to; NULL otherwise';

CREATE INDEX constraint_columns_column ON cortex.constraint_columns USING btree (design, "column");

CREATE INDEX constraint_columns_constraint ON cortex.constraint_columns USING btree (design, "constraint");

CREATE INDEX constraint_columns_to_column ON cortex.constraint_columns USING btree (design, to_column);

CREATE CONSTRAINT TRIGGER constraint_columns_target_matches AFTER INSERT OR UPDATE ON cortex.constraint_columns DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION cortex.constraint_columns_target_matches();

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON cortex.constraint_columns FOR EACH ROW EXECUTE FUNCTION cortex.log_row();

ALTER TABLE cortex.constraint_columns ENABLE ROW LEVEL SECURITY;

CREATE POLICY everyone ON cortex.constraint_columns TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

CREATE POLICY own_engine ON cortex.constraint_columns USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.constraint_columns TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.constraint_columns TO cortex_agent;
GRANT SELECT ON TABLE cortex.constraint_columns TO cortex_reader;
GRANT REFERENCES ON TABLE cortex.constraint_columns TO insight_owner;
GRANT SELECT ON TABLE cortex.constraint_columns TO insight_service;
GRANT REFERENCES ON TABLE cortex.constraint_columns TO knowledge_owner;
GRANT SELECT ON TABLE cortex.constraint_columns TO knowledge_service;
GRANT REFERENCES ON TABLE cortex.constraint_columns TO ui_owner;
GRANT SELECT ON TABLE cortex.constraint_columns TO ui_service;
GRANT REFERENCES ON TABLE cortex.constraint_columns TO engine_mysql_owner;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.constraint_columns TO engine_mysql_service;

RESET ROLE;
