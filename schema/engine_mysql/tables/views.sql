-- engine_mysql.views: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE engine_mysql_owner;

CREATE TABLE engine_mysql.views (
    id uuid NOT NULL,
    design uuid NOT NULL,
    definition text NOT NULL,
    algorithm text NOT NULL,
    definer text NOT NULL,
    security text NOT NULL,
    check_option text,
    character_set_client text NOT NULL,
    collation_connection text NOT NULL,
    duality boolean DEFAULT false NOT NULL,
    flavor_options jsonb DEFAULT '{}'::jsonb NOT NULL,
    CONSTRAINT views_algorithm_check CHECK ((algorithm = ANY (ARRAY['UNDEFINED'::text, 'MERGE'::text, 'TEMPTABLE'::text]))),
    CONSTRAINT views_check_option_check CHECK ((check_option = ANY (ARRAY['CASCADED'::text, 'LOCAL'::text]))),
    CONSTRAINT views_definition_check CHECK ((length(definition) >= 1)),
    CONSTRAINT views_flavor_options_check CHECK ((jsonb_typeof(flavor_options) = 'object'::text)),
    CONSTRAINT views_security_check CHECK ((security = ANY (ARRAY['DEFINER'::text, 'INVOKER'::text]))),
    CONSTRAINT views_design_id_key UNIQUE (design, id),
    CONSTRAINT views_pkey PRIMARY KEY (id),
    CONSTRAINT views_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT views_design_id_fkey FOREIGN KEY (design, id) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED
);

COMMENT ON TABLE engine_mysql.views IS 'a view: its query as the server holds it, and how it runs; the tables and views it reads are its cortex dependencies, its columns the cortex''s.';

COMMENT ON COLUMN engine_mysql.views.id IS 'its cortex object';

COMMENT ON COLUMN engine_mysql.views.design IS 'the design';

COMMENT ON COLUMN engine_mysql.views.definition IS 'its query, exactly as SHOW CREATE VIEW writes it';

COMMENT ON COLUMN engine_mysql.views.algorithm IS 'ALGORITHM';

COMMENT ON COLUMN engine_mysql.views.definer IS 'DEFINER, as written (`app`@`%`)';

COMMENT ON COLUMN engine_mysql.views.security IS 'SQL SECURITY';

COMMENT ON COLUMN engine_mysql.views.check_option IS 'WITH ... CHECK OPTION; NULL for none';

COMMENT ON COLUMN engine_mysql.views.character_set_client IS 'the client character set it was made with';

COMMENT ON COLUMN engine_mysql.views.collation_connection IS 'the connection collation it was made with';

COMMENT ON COLUMN engine_mysql.views.duality IS 'true for a JSON duality view (9.7)';

COMMENT ON COLUMN engine_mysql.views.flavor_options IS 'what only its flavor says of it, by the keys its flavor declares';

CREATE CONSTRAINT TRIGGER check_flavor AFTER INSERT OR UPDATE ON engine_mysql.views DEFERRABLE INITIALLY IMMEDIATE FOR EACH ROW EXECUTE FUNCTION engine_mysql.check_flavor();

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON engine_mysql.views FOR EACH ROW EXECUTE FUNCTION cortex.log_row();

ALTER TABLE engine_mysql.views ENABLE ROW LEVEL SECURITY;

CREATE POLICY everyone ON engine_mysql.views TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

CREATE POLICY own_engine ON engine_mysql.views USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

GRANT SELECT ON TABLE engine_mysql.views TO cortex_service;
GRANT SELECT ON TABLE engine_mysql.views TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.views TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.views TO engine_mysql_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.views TO cortex_owner;

RESET ROLE;
