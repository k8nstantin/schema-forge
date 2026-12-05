-- cortex.namespaces: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE cortex_owner;

CREATE TABLE cortex.namespaces (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    parent uuid,
    name text NOT NULL,
    "position" numeric NOT NULL,
    comment text,
    CONSTRAINT namespaces_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT namespaces_name_check CHECK ((length(name) >= 1)),
    CONSTRAINT namespaces_position_check CHECK (("position" > (0)::numeric)),
    CONSTRAINT namespaces_design_id_key UNIQUE (design, id),
    CONSTRAINT namespaces_design_parent_name_key UNIQUE NULLS NOT DISTINCT (design, parent, name) DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT namespaces_design_parent_position_key UNIQUE NULLS NOT DISTINCT (design, parent, "position") DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT namespaces_pkey PRIMARY KEY (id),
    CONSTRAINT namespaces_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT namespaces_design_parent_fkey FOREIGN KEY (design, parent) REFERENCES cortex.namespaces(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED
);

COMMENT ON TABLE cortex.namespaces IS 'the levels that hold objects, each under its parent or at the top: a MySQL database; a PostgreSQL database and its schemas.';

COMMENT ON COLUMN cortex.namespaces.id IS 'a UUIDv7 made with its row, kept when the name changes';

COMMENT ON COLUMN cortex.namespaces.design IS 'the design';

COMMENT ON COLUMN cortex.namespaces.parent IS 'the namespace it is in; NULL at the top';

COMMENT ON COLUMN cortex.namespaces.name IS 'as the engine names it (sales)';

COMMENT ON COLUMN cortex.namespaces."position" IS 'its place among its parent''s namespaces, in the order made or read; one put between two takes their midpoint';

COMMENT ON COLUMN cortex.namespaces.comment IS 'what it holds: written into its SQL';

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON cortex.namespaces FOR EACH ROW EXECUTE FUNCTION cortex.log_row();

ALTER TABLE cortex.namespaces ENABLE ROW LEVEL SECURITY;

CREATE POLICY everyone ON cortex.namespaces TO cortex_owner, cortex_service, cortex_agent, cortex_reader, sonar_service USING (true) WITH CHECK (true);

CREATE POLICY own_engine ON cortex.namespaces USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.namespaces TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.namespaces TO cortex_agent;
GRANT SELECT ON TABLE cortex.namespaces TO cortex_reader;
GRANT REFERENCES ON TABLE cortex.namespaces TO insight_owner;
GRANT SELECT ON TABLE cortex.namespaces TO insight_service;
GRANT REFERENCES ON TABLE cortex.namespaces TO knowledge_owner;
GRANT SELECT ON TABLE cortex.namespaces TO knowledge_service;
GRANT REFERENCES ON TABLE cortex.namespaces TO ui_owner;
GRANT SELECT ON TABLE cortex.namespaces TO ui_service;
GRANT REFERENCES ON TABLE cortex.namespaces TO engine_mysql_owner;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.namespaces TO engine_mysql_service;
GRANT REFERENCES ON TABLE cortex.namespaces TO sonar_owner;
GRANT SELECT ON TABLE cortex.namespaces TO sonar_service;

RESET ROLE;
