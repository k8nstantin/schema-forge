-- cortex.indexes: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE cortex_owner;

CREATE TABLE cortex.indexes (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    object uuid NOT NULL,
    "position" integer NOT NULL,
    name text NOT NULL,
    "unique" boolean DEFAULT false NOT NULL,
    method text,
    condition text,
    comment text,
    CONSTRAINT indexes_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT indexes_name_check CHECK ((length(name) >= 1)),
    CONSTRAINT indexes_position_check CHECK (("position" >= 1)),
    CONSTRAINT indexes_design_id_key UNIQUE (design, id),
    CONSTRAINT indexes_object_name_key UNIQUE (object, name) DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT indexes_object_position_key UNIQUE (object, "position") DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT indexes_pkey PRIMARY KEY (id),
    CONSTRAINT indexes_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT indexes_design_object_fkey FOREIGN KEY (design, object) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED
);

COMMENT ON TABLE cortex.indexes IS 'the indexes of a table, in the order the server lists them, with what every engine says of an index; what only one engine says is its plugin''s, with the same id.';

COMMENT ON COLUMN cortex.indexes.id IS 'a UUIDv7 made with its row, kept when the name changes';

COMMENT ON COLUMN cortex.indexes.design IS 'the design';

COMMENT ON COLUMN cortex.indexes.object IS 'the table it is on';

COMMENT ON COLUMN cortex.indexes."position" IS 'its place among the table''s indexes, as the server lists them';

COMMENT ON COLUMN cortex.indexes.name IS 'as the engine names it';

COMMENT ON COLUMN cortex.indexes."unique" IS 'true when no two rows may share its values';

COMMENT ON COLUMN cortex.indexes.method IS 'how it is built, in the engine''s words (BTREE, FULLTEXT, gin); NULL for the engine''s default';

COMMENT ON COLUMN cortex.indexes.condition IS 'the rows a partial index covers, as the engine writes it; NULL for all';

COMMENT ON COLUMN cortex.indexes.comment IS 'what it is for: written into its SQL';

CREATE INDEX indexes_object ON cortex.indexes USING btree (design, object);

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON cortex.indexes FOR EACH ROW EXECUTE FUNCTION cortex.log_row();

ALTER TABLE cortex.indexes ENABLE ROW LEVEL SECURITY;

CREATE POLICY everyone ON cortex.indexes TO cortex_owner, cortex_service, cortex_agent, cortex_reader, sonar_service USING (true) WITH CHECK (true);

CREATE POLICY own_engine ON cortex.indexes USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.indexes TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.indexes TO cortex_agent;
GRANT SELECT ON TABLE cortex.indexes TO cortex_reader;
GRANT REFERENCES ON TABLE cortex.indexes TO insight_owner;
GRANT SELECT ON TABLE cortex.indexes TO insight_service;
GRANT REFERENCES ON TABLE cortex.indexes TO knowledge_owner;
GRANT SELECT ON TABLE cortex.indexes TO knowledge_service;
GRANT REFERENCES ON TABLE cortex.indexes TO ui_owner;
GRANT SELECT ON TABLE cortex.indexes TO ui_service;
GRANT REFERENCES ON TABLE cortex.indexes TO engine_mysql_owner;
GRANT REFERENCES ON TABLE cortex.indexes TO sonar_owner;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.indexes TO engine_mysql_service;
GRANT SELECT ON TABLE cortex.indexes TO sonar_service;

RESET ROLE;
