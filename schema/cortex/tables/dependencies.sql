-- cortex.dependencies: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE cortex_owner;

CREATE TABLE cortex.dependencies (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    object uuid NOT NULL,
    uses uuid,
    "as" text NOT NULL,
    "position" integer DEFAULT 1 NOT NULL,
    uses_namespace text,
    uses_name text,
    uses_kind text,
    CONSTRAINT dependencies_as_check CHECK (("as" ~ '^[a-z][a-z0-9_]*$'::text)),
    CONSTRAINT dependencies_check CHECK ((object <> uses)),
    CONSTRAINT dependencies_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT dependencies_position_check CHECK (("position" >= 1)),
    CONSTRAINT dependencies_target_check CHECK (((num_nonnulls(uses, uses_name) = 1) AND ((uses_namespace IS NULL) OR (uses_name IS NOT NULL)) AND ((uses_kind IS NULL) = (uses_name IS NULL)))),
    CONSTRAINT dependencies_uses_name_check CHECK ((length(uses_name) >= 1)),
    CONSTRAINT dependencies_uses_namespace_check CHECK ((length(uses_namespace) >= 1)),
    CONSTRAINT dependencies_design_id_key UNIQUE (design, id),
    CONSTRAINT dependencies_object_uses_as_key UNIQUE (object, uses, "as") DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT dependencies_pkey PRIMARY KEY (id),
    CONSTRAINT dependencies_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT dependencies_design_object_fkey FOREIGN KEY (design, object) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT dependencies_design_uses_fkey FOREIGN KEY (design, uses) REFERENCES cortex.objects(design, id) ON DELETE RESTRICT DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT dependencies_uses_kind_fkey FOREIGN KEY (uses_kind) REFERENCES cortex.object_kinds(id)
);

COMMENT ON TABLE cortex.dependencies IS 'what an object uses, and as what (a view''s tables, a trigger''s function, a routine''s tables where the engine says): what the canvas draws as lineage and the agent follows as impact; a used object cannot go while what uses it stays.';

COMMENT ON COLUMN cortex.dependencies.id IS 'a UUIDv7 made with its row';

COMMENT ON COLUMN cortex.dependencies.design IS 'the design';

COMMENT ON COLUMN cortex.dependencies.object IS 'the object that uses';

COMMENT ON COLUMN cortex.dependencies.uses IS 'the object used, in the design; NULL when it is one the design does not hold, named by uses_name';

COMMENT ON COLUMN cortex.dependencies."as" IS 'the part it plays, as the engine names it (reads, calls, function, type, union)';

COMMENT ON COLUMN cortex.dependencies."position" IS 'its place among the object''s dependencies of the same part, where their order means something (a MERGE table''s tables); 1 where it does not';

COMMENT ON COLUMN cortex.dependencies.uses_namespace IS 'for an object used that is not in the design, the namespace that holds it; NULL for one of the server itself and otherwise';

COMMENT ON COLUMN cortex.dependencies.uses_name IS 'for an object used that is not in the design, its name, as the server holds it; NULL otherwise';

COMMENT ON COLUMN cortex.dependencies.uses_kind IS 'for an object used that is not in the design, its kind (mysql/table); NULL otherwise';

CREATE INDEX dependencies_object ON cortex.dependencies USING btree (design, object);

CREATE UNIQUE INDEX dependencies_object_uses_name_as ON cortex.dependencies USING btree (object, uses_namespace, uses_name, uses_kind, "as") NULLS NOT DISTINCT WHERE (uses IS NULL);

CREATE INDEX dependencies_uses ON cortex.dependencies USING btree (design, uses);

CREATE INDEX dependencies_uses_kind ON cortex.dependencies USING btree (uses_kind);

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON cortex.dependencies FOR EACH ROW EXECUTE FUNCTION cortex.log_row();

ALTER TABLE cortex.dependencies ENABLE ROW LEVEL SECURITY;

CREATE POLICY everyone ON cortex.dependencies TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

CREATE POLICY own_engine ON cortex.dependencies USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.dependencies TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.dependencies TO cortex_agent;
GRANT SELECT ON TABLE cortex.dependencies TO cortex_reader;
GRANT SELECT ON TABLE cortex.dependencies TO insight_service;
GRANT SELECT ON TABLE cortex.dependencies TO knowledge_service;
GRANT SELECT ON TABLE cortex.dependencies TO ui_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.dependencies TO engine_mysql_service;

RESET ROLE;
