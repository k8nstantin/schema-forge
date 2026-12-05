-- cortex.objects: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE cortex_owner;

CREATE TABLE cortex.objects (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    engine text NOT NULL,
    namespace uuid NOT NULL,
    kind text NOT NULL,
    name text NOT NULL,
    signature text DEFAULT ''::text NOT NULL,
    parent uuid,
    "position" numeric NOT NULL,
    comment text,
    notes text,
    CONSTRAINT objects_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT objects_name_check CHECK ((length(name) >= 1)),
    CONSTRAINT objects_position_check CHECK (("position" > (0)::numeric)),
    CONSTRAINT objects_design_id_key UNIQUE (design, id),
    CONSTRAINT objects_namespace_kind_name_signature_key UNIQUE (namespace, kind, name, signature) DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT objects_namespace_position_key UNIQUE (namespace, "position") DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT objects_pkey PRIMARY KEY (id),
    CONSTRAINT objects_design_engine_fkey FOREIGN KEY (design, engine) REFERENCES cortex.designs(id, engine) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT objects_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT objects_design_namespace_fkey FOREIGN KEY (design, namespace) REFERENCES cortex.namespaces(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT objects_design_parent_fkey FOREIGN KEY (design, parent) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT objects_engine_kind_fkey FOREIGN KEY (engine, kind) REFERENCES cortex.object_kinds(engine, kind)
);

COMMENT ON TABLE cortex.objects IS 'everything a namespace holds, of a kind its design''s engine has (a table, a view, a routine, a trigger, an event, a type); what only its engine says of it is a row of its kind''s plugin table, with the same id.';

COMMENT ON COLUMN cortex.objects.id IS 'a UUIDv7 made with its row, kept when the name changes';

COMMENT ON COLUMN cortex.objects.design IS 'the design';

COMMENT ON COLUMN cortex.objects.engine IS 'its design''s engine: it ties the object''s kind to that engine''s kinds';

COMMENT ON COLUMN cortex.objects.namespace IS 'the namespace that holds it';

COMMENT ON COLUMN cortex.objects.kind IS 'one of its engine''s kinds (table)';

COMMENT ON COLUMN cortex.objects.name IS 'as the engine names it (orders)';

COMMENT ON COLUMN cortex.objects.signature IS 'what tells overloaded routines apart ((integer, text)); empty where the name is enough';

COMMENT ON COLUMN cortex.objects.parent IS 'the object it belongs to (a trigger''s table); NULL for none';

COMMENT ON COLUMN cortex.objects."position" IS 'its place among its namespace''s objects, in the order made or read; one put between two takes their midpoint';

COMMENT ON COLUMN cortex.objects.comment IS 'what it holds, in a sentence or two: written into its SQL';

COMMENT ON COLUMN cortex.objects.notes IS 'longer notes for people and the agent: never written into SQL';

CREATE INDEX objects_engine ON cortex.objects USING btree (design, engine);

CREATE INDEX objects_kind ON cortex.objects USING btree (engine, kind);

CREATE INDEX objects_namespace ON cortex.objects USING btree (design, namespace);

CREATE INDEX objects_parent ON cortex.objects USING btree (design, parent);

CREATE CONSTRAINT TRIGGER check_object AFTER INSERT OR UPDATE OF kind ON cortex.objects DEFERRABLE INITIALLY IMMEDIATE FOR EACH ROW EXECUTE FUNCTION cortex.check_object();

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON cortex.objects FOR EACH ROW EXECUTE FUNCTION cortex.log_row();

ALTER TABLE cortex.objects ENABLE ROW LEVEL SECURITY;

CREATE POLICY everyone ON cortex.objects TO cortex_owner, cortex_service, cortex_agent, cortex_reader, sonar_service USING (true) WITH CHECK (true);

CREATE POLICY own_engine ON cortex.objects USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.objects TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.objects TO cortex_agent;
GRANT SELECT ON TABLE cortex.objects TO cortex_reader;
GRANT REFERENCES ON TABLE cortex.objects TO insight_owner;
GRANT SELECT ON TABLE cortex.objects TO insight_service;
GRANT REFERENCES ON TABLE cortex.objects TO knowledge_owner;
GRANT SELECT ON TABLE cortex.objects TO knowledge_service;
GRANT REFERENCES ON TABLE cortex.objects TO ui_owner;
GRANT SELECT ON TABLE cortex.objects TO ui_service;
GRANT REFERENCES ON TABLE cortex.objects TO engine_mysql_owner;
GRANT REFERENCES ON TABLE cortex.objects TO sonar_owner;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.objects TO engine_mysql_service;
GRANT SELECT ON TABLE cortex.objects TO sonar_service;

RESET ROLE;
