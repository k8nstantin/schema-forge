-- engine_mysql.routines: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE engine_mysql_owner;

CREATE TABLE engine_mysql.routines (
    id uuid NOT NULL,
    design uuid NOT NULL,
    parameter_list text DEFAULT ''::text NOT NULL,
    returns text,
    deterministic boolean DEFAULT false NOT NULL,
    data_access text DEFAULT 'CONTAINS SQL'::text NOT NULL,
    security text DEFAULT 'DEFINER'::text NOT NULL,
    definer text NOT NULL,
    language text DEFAULT 'SQL'::text NOT NULL,
    body text NOT NULL,
    sql_mode text NOT NULL,
    character_set_client text NOT NULL,
    collation_connection text NOT NULL,
    database_collation text NOT NULL,
    flavor_options jsonb DEFAULT '{}'::jsonb NOT NULL,
    CONSTRAINT routines_data_access_check CHECK ((data_access = ANY (ARRAY['CONTAINS SQL'::text, 'NO SQL'::text, 'READS SQL DATA'::text, 'MODIFIES SQL DATA'::text]))),
    CONSTRAINT routines_flavor_options_check CHECK ((jsonb_typeof(flavor_options) = 'object'::text)),
    CONSTRAINT routines_language_check CHECK ((language = ANY (ARRAY['SQL'::text, 'JAVASCRIPT'::text]))),
    CONSTRAINT routines_security_check CHECK ((security = ANY (ARRAY['DEFINER'::text, 'INVOKER'::text]))),
    CONSTRAINT routines_design_id_key UNIQUE (design, id),
    CONSTRAINT routines_pkey PRIMARY KEY (id),
    CONSTRAINT routines_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT routines_design_id_fkey FOREIGN KEY (design, id) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED
);

COMMENT ON TABLE engine_mysql.routines IS 'a stored procedure or function (its kind is the cortex object''s): what it returns, how it runs, its body exactly as the server holds it, and the context it was made in; its parameters are engine_mysql.routine_parameters, the libraries it uses its cortex dependencies.';

COMMENT ON COLUMN engine_mysql.routines.id IS 'its cortex object';

COMMENT ON COLUMN engine_mysql.routines.design IS 'the design';

COMMENT ON COLUMN engine_mysql.routines.parameter_list IS 'its parameter list exactly as written, between the parentheses: MySQL keeps it as typed (its parameters, parsed, are engine_mysql.routine_parameters)';

COMMENT ON COLUMN engine_mysql.routines.returns IS 'a function''s RETURNS type, as written; NULL for a procedure';

COMMENT ON COLUMN engine_mysql.routines.deterministic IS 'DETERMINISTIC';

COMMENT ON COLUMN engine_mysql.routines.data_access IS 'what it does with data';

COMMENT ON COLUMN engine_mysql.routines.security IS 'SQL SECURITY';

COMMENT ON COLUMN engine_mysql.routines.definer IS 'DEFINER, as written (`app`@`%`)';

COMMENT ON COLUMN engine_mysql.routines.language IS 'LANGUAGE (JAVASCRIPT, 9.7)';

COMMENT ON COLUMN engine_mysql.routines.body IS 'its body, exactly as SHOW CREATE writes it';

COMMENT ON COLUMN engine_mysql.routines.sql_mode IS 'the SQL mode it was made under';

COMMENT ON COLUMN engine_mysql.routines.character_set_client IS 'the client character set it was made with';

COMMENT ON COLUMN engine_mysql.routines.collation_connection IS 'the connection collation it was made with';

COMMENT ON COLUMN engine_mysql.routines.database_collation IS 'its database''s collation when it was made';

COMMENT ON COLUMN engine_mysql.routines.flavor_options IS 'what only its flavor says of it, by the keys its flavor declares';

CREATE CONSTRAINT TRIGGER check_flavor AFTER INSERT OR UPDATE ON engine_mysql.routines DEFERRABLE INITIALLY IMMEDIATE FOR EACH ROW EXECUTE FUNCTION engine_mysql.check_flavor();

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON engine_mysql.routines FOR EACH ROW EXECUTE FUNCTION cortex.log_row();

ALTER TABLE engine_mysql.routines ENABLE ROW LEVEL SECURITY;

CREATE POLICY everyone ON engine_mysql.routines TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

CREATE POLICY own_engine ON engine_mysql.routines USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

GRANT SELECT ON TABLE engine_mysql.routines TO cortex_service;
GRANT SELECT ON TABLE engine_mysql.routines TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.routines TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.routines TO engine_mysql_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.routines TO cortex_owner;

RESET ROLE;
