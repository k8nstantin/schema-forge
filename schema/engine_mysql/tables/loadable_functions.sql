-- engine_mysql.loadable_functions: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE engine_mysql_owner;

CREATE TABLE engine_mysql.loadable_functions (
    id uuid NOT NULL,
    design uuid NOT NULL,
    returns text NOT NULL,
    aggregate boolean DEFAULT false NOT NULL,
    library text NOT NULL,
    CONSTRAINT loadable_functions_library_check CHECK ((length(library) >= 1)),
    CONSTRAINT loadable_functions_returns_check CHECK ((returns = ANY (ARRAY['STRING'::text, 'INTEGER'::text, 'REAL'::text, 'DECIMAL'::text]))),
    CONSTRAINT loadable_functions_design_id_key UNIQUE (design, id),
    CONSTRAINT loadable_functions_pkey PRIMARY KEY (id),
    CONSTRAINT loadable_functions_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT loadable_functions_design_id_fkey FOREIGN KEY (design, id) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED
);

COMMENT ON TABLE engine_mysql.loadable_functions IS 'a loadable function installed on the server (CREATE FUNCTION ... SONAME): what it returns and the library it is in.';

COMMENT ON COLUMN engine_mysql.loadable_functions.id IS 'its cortex object';

COMMENT ON COLUMN engine_mysql.loadable_functions.design IS 'the design';

COMMENT ON COLUMN engine_mysql.loadable_functions.returns IS 'RETURNS';

COMMENT ON COLUMN engine_mysql.loadable_functions.aggregate IS 'AGGREGATE';

COMMENT ON COLUMN engine_mysql.loadable_functions.library IS 'SONAME, the library file';

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON engine_mysql.loadable_functions FOR EACH ROW EXECUTE FUNCTION cortex.log_row();

ALTER TABLE engine_mysql.loadable_functions ENABLE ROW LEVEL SECURITY;

CREATE POLICY everyone ON engine_mysql.loadable_functions TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

CREATE POLICY own_engine ON engine_mysql.loadable_functions USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

GRANT SELECT ON TABLE engine_mysql.loadable_functions TO cortex_service;
GRANT SELECT ON TABLE engine_mysql.loadable_functions TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.loadable_functions TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.loadable_functions TO engine_mysql_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.loadable_functions TO cortex_owner;

RESET ROLE;
