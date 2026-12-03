-- cortex.index_parts: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE cortex_owner;

CREATE TABLE cortex.index_parts (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    index uuid NOT NULL,
    "position" integer NOT NULL,
    "column" uuid,
    expression text,
    descending boolean DEFAULT false NOT NULL,
    included boolean DEFAULT false NOT NULL,
    CONSTRAINT index_parts_check CHECK ((("column" IS NULL) <> (expression IS NULL))),
    CONSTRAINT index_parts_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT index_parts_position_check CHECK (("position" >= 1)),
    CONSTRAINT index_parts_design_id_key UNIQUE (design, id),
    CONSTRAINT index_parts_index_position_key UNIQUE (index, "position") DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT index_parts_pkey PRIMARY KEY (id),
    CONSTRAINT index_parts_design_column_fkey FOREIGN KEY (design, "column") REFERENCES cortex.columns(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT index_parts_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT index_parts_design_index_fkey FOREIGN KEY (design, index) REFERENCES cortex.indexes(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED
);

COMMENT ON TABLE cortex.index_parts IS 'the parts of an index, in order: each a column of its table or an expression, in the order or only carried along.';

COMMENT ON COLUMN cortex.index_parts.id IS 'a UUIDv7 made with its row';

COMMENT ON COLUMN cortex.index_parts.design IS 'the design';

COMMENT ON COLUMN cortex.index_parts.index IS 'the index';

COMMENT ON COLUMN cortex.index_parts."position" IS 'its place in the index: 1 first';

COMMENT ON COLUMN cortex.index_parts."column" IS 'the column indexed; NULL for an expression';

COMMENT ON COLUMN cortex.index_parts.expression IS 'the expression indexed, as the engine writes it; NULL for a column';

COMMENT ON COLUMN cortex.index_parts.descending IS 'true when held in descending order';

COMMENT ON COLUMN cortex.index_parts.included IS 'true for a column carried without being part of the order (INCLUDE)';

CREATE INDEX index_parts_column ON cortex.index_parts USING btree (design, "column");

CREATE INDEX index_parts_index ON cortex.index_parts USING btree (design, index);

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON cortex.index_parts FOR EACH ROW EXECUTE FUNCTION cortex.log_row();

ALTER TABLE cortex.index_parts ENABLE ROW LEVEL SECURITY;

CREATE POLICY everyone ON cortex.index_parts TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

CREATE POLICY own_engine ON cortex.index_parts USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.index_parts TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.index_parts TO cortex_agent;
GRANT SELECT ON TABLE cortex.index_parts TO cortex_reader;
GRANT REFERENCES ON TABLE cortex.index_parts TO insight_owner;
GRANT SELECT ON TABLE cortex.index_parts TO insight_service;
GRANT REFERENCES ON TABLE cortex.index_parts TO knowledge_owner;
GRANT SELECT ON TABLE cortex.index_parts TO knowledge_service;
GRANT REFERENCES ON TABLE cortex.index_parts TO ui_owner;
GRANT SELECT ON TABLE cortex.index_parts TO ui_service;
GRANT REFERENCES ON TABLE cortex.index_parts TO engine_mysql_owner;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.index_parts TO engine_mysql_service;

RESET ROLE;
