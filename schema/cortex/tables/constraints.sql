-- cortex.constraints: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE cortex_owner;

CREATE TABLE cortex.constraints (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    object uuid NOT NULL,
    "position" integer NOT NULL,
    name text,
    kind text NOT NULL,
    expression text,
    to_object uuid,
    on_delete text,
    on_update text,
    enforced boolean DEFAULT true NOT NULL,
    "deferrable" boolean DEFAULT false NOT NULL,
    initially_deferred boolean DEFAULT false NOT NULL,
    to_namespace text,
    to_name text,
    CONSTRAINT constraints_check CHECK (((kind = 'check'::text) = (expression IS NOT NULL))),
    CONSTRAINT constraints_kind_check2 CHECK (((kind = 'foreign'::text) OR ((on_delete IS NULL) AND (on_update IS NULL)))),
    CONSTRAINT constraints_deferrable_check CHECK (("deferrable" OR (NOT initially_deferred))),
    CONSTRAINT constraints_foreign_target_check CHECK (
CASE
    WHEN (kind = 'foreign'::text) THEN ((num_nonnulls(to_object, to_name) = 1) AND ((to_namespace IS NULL) OR (to_name IS NOT NULL)))
    ELSE (num_nonnulls(to_object, to_name, to_namespace) = 0)
END),
    CONSTRAINT constraints_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT constraints_kind_check CHECK ((kind = ANY (ARRAY['primary'::text, 'unique'::text, 'check'::text, 'foreign'::text]))),
    CONSTRAINT constraints_on_delete_check CHECK ((on_delete = ANY (ARRAY['no_action'::text, 'restrict'::text, 'cascade'::text, 'set_null'::text, 'set_default'::text]))),
    CONSTRAINT constraints_on_update_check CHECK ((on_update = ANY (ARRAY['no_action'::text, 'restrict'::text, 'cascade'::text, 'set_null'::text, 'set_default'::text]))),
    CONSTRAINT constraints_position_check CHECK (("position" >= 1)),
    CONSTRAINT constraints_to_name_check CHECK ((length(to_name) >= 1)),
    CONSTRAINT constraints_to_namespace_check CHECK ((length(to_namespace) >= 1)),
    CONSTRAINT constraints_design_id_key UNIQUE (design, id),
    CONSTRAINT constraints_object_position_key UNIQUE (object, "position") DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT constraints_pkey PRIMARY KEY (id),
    CONSTRAINT constraints_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT constraints_design_object_fkey FOREIGN KEY (design, object) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT constraints_design_to_object_fkey FOREIGN KEY (design, to_object) REFERENCES cortex.objects(design, id) ON DELETE RESTRICT DEFERRABLE INITIALLY DEFERRED
);

COMMENT ON TABLE cortex.constraints IS 'a table''s primary key, unique keys, checks and foreign keys, with what every engine says of them; what only one engine has (an exclusion constraint, a NOT NULL constraint by name) is its plugin''s.';

COMMENT ON COLUMN cortex.constraints.id IS 'a UUIDv7 made with its row, kept when the name changes';

COMMENT ON COLUMN cortex.constraints.design IS 'the design';

COMMENT ON COLUMN cortex.constraints.object IS 'the table it is on';

COMMENT ON COLUMN cortex.constraints."position" IS 'its place among the table''s constraints, as the server lists them';

COMMENT ON COLUMN cortex.constraints.name IS 'its name; NULL where the engine gives it none';

COMMENT ON COLUMN cortex.constraints.kind IS 'what it is';

COMMENT ON COLUMN cortex.constraints.expression IS 'a check''s expression, as the engine writes it; NULL otherwise';

COMMENT ON COLUMN cortex.constraints.to_object IS 'the table a foreign key refers to; NULL otherwise';

COMMENT ON COLUMN cortex.constraints.on_delete IS 'what a foreign key does when the row it refers to is deleted; NULL otherwise';

COMMENT ON COLUMN cortex.constraints.on_update IS 'what a foreign key does when the key it refers to changes; NULL otherwise';

COMMENT ON COLUMN cortex.constraints.enforced IS 'false for one the database holds but does not enforce (NOT ENFORCED)';

COMMENT ON COLUMN cortex.constraints."deferrable" IS 'true when it may be checked at the end of a transaction';

COMMENT ON COLUMN cortex.constraints.initially_deferred IS 'true when it is checked at the end unless said otherwise';

COMMENT ON COLUMN cortex.constraints.to_namespace IS 'for a foreign key to a table not in the design, the namespace that holds it, as the server names it; NULL otherwise';

COMMENT ON COLUMN cortex.constraints.to_name IS 'for a foreign key to a table not in the design, its name, as the server holds it; NULL otherwise';

CREATE INDEX constraints_object ON cortex.constraints USING btree (design, object);

CREATE INDEX constraints_to_object ON cortex.constraints USING btree (design, to_object);

CREATE CONSTRAINT TRIGGER constraint_columns_target_matches AFTER INSERT OR UPDATE OF kind, to_object, to_name ON cortex.constraints DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN ((new.kind = 'foreign'::text)) EXECUTE FUNCTION cortex.constraint_columns_target_matches();

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON cortex.constraints FOR EACH ROW EXECUTE FUNCTION cortex.log_row();

ALTER TABLE cortex.constraints ENABLE ROW LEVEL SECURITY;

CREATE POLICY everyone ON cortex.constraints TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

CREATE POLICY own_engine ON cortex.constraints USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.constraints TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.constraints TO cortex_agent;
GRANT SELECT ON TABLE cortex.constraints TO cortex_reader;
GRANT REFERENCES ON TABLE cortex.constraints TO insight_owner;
GRANT SELECT ON TABLE cortex.constraints TO insight_service;
GRANT REFERENCES ON TABLE cortex.constraints TO knowledge_owner;
GRANT SELECT ON TABLE cortex.constraints TO knowledge_service;
GRANT REFERENCES ON TABLE cortex.constraints TO ui_owner;
GRANT SELECT ON TABLE cortex.constraints TO ui_service;
GRANT REFERENCES ON TABLE cortex.constraints TO engine_mysql_owner;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.constraints TO engine_mysql_service;

RESET ROLE;
