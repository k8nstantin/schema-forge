-- engine_mysql.libraries: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE engine_mysql_owner;

CREATE TABLE engine_mysql.libraries (
    id uuid NOT NULL,
    design uuid NOT NULL,
    language text DEFAULT 'JAVASCRIPT'::text NOT NULL,
    source text NOT NULL,
    sql_mode text NOT NULL,
    CONSTRAINT libraries_language_check CHECK ((language = 'JAVASCRIPT'::text)),
    CONSTRAINT libraries_design_id_key UNIQUE (design, id),
    CONSTRAINT libraries_pkey PRIMARY KEY (id),
    CONSTRAINT libraries_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT libraries_design_id_fkey FOREIGN KEY (design, id) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED
);

COMMENT ON TABLE engine_mysql.libraries IS 'a JavaScript library of a database (CREATE LIBRARY, 9.7): its language, source as the server holds it, and the SQL mode it was made under; the routines that use it name it as a cortex dependency (library).';

COMMENT ON COLUMN engine_mysql.libraries.id IS 'its cortex object';

COMMENT ON COLUMN engine_mysql.libraries.design IS 'the design';

COMMENT ON COLUMN engine_mysql.libraries.language IS 'LANGUAGE';

COMMENT ON COLUMN engine_mysql.libraries.source IS 'its source between AS $$ and $$, exactly as the server holds it';

COMMENT ON COLUMN engine_mysql.libraries.sql_mode IS 'the SQL mode it was made under';

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON engine_mysql.libraries FOR EACH ROW EXECUTE FUNCTION cortex.log_row();

ALTER TABLE engine_mysql.libraries ENABLE ROW LEVEL SECURITY;

CREATE POLICY everyone ON engine_mysql.libraries TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

CREATE POLICY own_engine ON engine_mysql.libraries USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

GRANT SELECT ON TABLE engine_mysql.libraries TO cortex_service;
GRANT SELECT ON TABLE engine_mysql.libraries TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.libraries TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.libraries TO engine_mysql_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.libraries TO cortex_owner;

RESET ROLE;
