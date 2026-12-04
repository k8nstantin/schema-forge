-- cortex.designs: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE cortex_owner;

CREATE TABLE cortex.designs (
    id uuid DEFAULT uuidv7() NOT NULL,
    name text NOT NULL,
    engine text NOT NULL,
    engine_version text NOT NULL,
    flavor text NOT NULL,
    comment text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT designs_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT designs_name_check CHECK (((length(name) >= 1) AND (length(name) <= 100))),
    CONSTRAINT designs_id_engine_key UNIQUE (id, engine),
    CONSTRAINT designs_name_key UNIQUE (name),
    CONSTRAINT designs_pkey PRIMARY KEY (id),
    CONSTRAINT designs_engine_engine_version_fkey FOREIGN KEY (engine, engine_version) REFERENCES cortex.engine_versions(engine, version),
    CONSTRAINT designs_engine_fkey FOREIGN KEY (engine) REFERENCES cortex.engines(id),
    CONSTRAINT designs_engine_flavor_fkey FOREIGN KEY (engine, flavor) REFERENCES cortex.engine_flavors(engine, flavor)
);

COMMENT ON TABLE cortex.designs IS 'every design people work on: one engine, version and flavor; everything of it is rows of these tables and its plugin''s that point at it, never a database, a schema or a table of its own.';

COMMENT ON COLUMN cortex.designs.id IS 'a UUIDv7 made with its row, never changed: how everything names the design';

COMMENT ON COLUMN cortex.designs.name IS 'as people call it (shop); a rename changes this and nothing else';

COMMENT ON COLUMN cortex.designs.engine IS 'the engine it is made for (mysql)';

COMMENT ON COLUMN cortex.designs.engine_version IS 'the engine''s version it is made for (8.4)';

COMMENT ON COLUMN cortex.designs.flavor IS 'the engine''s flavor it is made for (mysql, percona, aurora)';

COMMENT ON COLUMN cortex.designs.comment IS 'what it is for, in a sentence or two';

COMMENT ON COLUMN cortex.designs.created_at IS 'when it was made';

CREATE INDEX designs_engine_engine_version ON cortex.designs USING btree (engine, engine_version);

CREATE INDEX designs_engine_flavor ON cortex.designs USING btree (engine, flavor);

CREATE CONSTRAINT TRIGGER check_design AFTER INSERT OR UPDATE OF engine_version, flavor ON cortex.designs DEFERRABLE INITIALLY IMMEDIATE FOR EACH ROW EXECUTE FUNCTION cortex.check_design();

CREATE TRIGGER notify_design_deleted AFTER DELETE ON cortex.designs FOR EACH ROW EXECUTE FUNCTION cortex.notify_design_deleted();

ALTER TABLE cortex.designs ENABLE ROW LEVEL SECURITY;

CREATE POLICY everyone ON cortex.designs TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

CREATE POLICY own_engine ON cortex.designs USING ((id IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((id IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.designs TO cortex_service;
GRANT SELECT ON TABLE cortex.designs TO cortex_agent;
GRANT SELECT ON TABLE cortex.designs TO cortex_reader;
GRANT REFERENCES ON TABLE cortex.designs TO insight_owner;
GRANT SELECT ON TABLE cortex.designs TO insight_service;
GRANT REFERENCES ON TABLE cortex.designs TO knowledge_owner;
GRANT SELECT ON TABLE cortex.designs TO knowledge_service;
GRANT REFERENCES ON TABLE cortex.designs TO ui_owner;
GRANT SELECT ON TABLE cortex.designs TO ui_service;
GRANT REFERENCES ON TABLE cortex.designs TO engine_mysql_owner;
GRANT REFERENCES ON TABLE cortex.designs TO sonar_owner;
GRANT REFERENCES ON TABLE cortex.designs TO workspace_owner;
GRANT SELECT ON TABLE cortex.designs TO engine_mysql_service;

RESET ROLE;
