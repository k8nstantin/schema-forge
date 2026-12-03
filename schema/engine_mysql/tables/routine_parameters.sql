-- engine_mysql.routine_parameters: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE engine_mysql_owner;

CREATE TABLE engine_mysql.routine_parameters (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    routine uuid NOT NULL,
    "position" integer NOT NULL,
    mode text,
    name text NOT NULL,
    type text NOT NULL,
    CONSTRAINT routine_parameters_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT routine_parameters_mode_check CHECK ((mode = ANY (ARRAY['IN'::text, 'OUT'::text, 'INOUT'::text]))),
    CONSTRAINT routine_parameters_name_check CHECK ((length(name) >= 1)),
    CONSTRAINT routine_parameters_position_check CHECK (("position" >= 1)),
    CONSTRAINT routine_parameters_type_check CHECK ((length(type) >= 1)),
    CONSTRAINT routine_parameters_design_id_key UNIQUE (design, id),
    CONSTRAINT routine_parameters_pkey PRIMARY KEY (id),
    CONSTRAINT routine_parameters_routine_position_key UNIQUE (routine, "position") DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT routine_parameters_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT routine_parameters_design_routine_fkey FOREIGN KEY (design, routine) REFERENCES engine_mysql.routines(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED
);

COMMENT ON TABLE engine_mysql.routine_parameters IS 'the parameters of a procedure or function, in order, each as written.';

COMMENT ON COLUMN engine_mysql.routine_parameters.id IS 'a UUIDv7 made with its row';

COMMENT ON COLUMN engine_mysql.routine_parameters.design IS 'the design';

COMMENT ON COLUMN engine_mysql.routine_parameters.routine IS 'the routine';

COMMENT ON COLUMN engine_mysql.routine_parameters."position" IS 'its place: 1 first';

COMMENT ON COLUMN engine_mysql.routine_parameters.mode IS 'IN, OUT or INOUT, for a procedure''s; NULL for a function''s';

COMMENT ON COLUMN engine_mysql.routine_parameters.name IS 'as written';

COMMENT ON COLUMN engine_mysql.routine_parameters.type IS 'its type as PARAMETERS.DTD_IDENTIFIER gives it (varchar(64)); the routine''s parameter list as written is engine_mysql.routines.parameter_list';

CREATE INDEX routine_parameters_routine ON engine_mysql.routine_parameters USING btree (design, routine);

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON engine_mysql.routine_parameters FOR EACH ROW EXECUTE FUNCTION cortex.log_row();

ALTER TABLE engine_mysql.routine_parameters ENABLE ROW LEVEL SECURITY;

CREATE POLICY everyone ON engine_mysql.routine_parameters TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

CREATE POLICY own_engine ON engine_mysql.routine_parameters USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

GRANT SELECT ON TABLE engine_mysql.routine_parameters TO cortex_service;
GRANT SELECT ON TABLE engine_mysql.routine_parameters TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.routine_parameters TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.routine_parameters TO engine_mysql_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.routine_parameters TO cortex_owner;

RESET ROLE;
