-- engine_mysql.triggers: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE engine_mysql_owner;

CREATE TABLE engine_mysql.triggers (
    id uuid NOT NULL,
    design uuid NOT NULL,
    timing text NOT NULL,
    event text NOT NULL,
    action_order integer NOT NULL,
    body text NOT NULL,
    definer text NOT NULL,
    sql_mode text NOT NULL,
    character_set_client text NOT NULL,
    collation_connection text NOT NULL,
    database_collation text NOT NULL,
    CONSTRAINT triggers_action_order_check CHECK ((action_order >= 1)),
    CONSTRAINT triggers_event_check CHECK ((event = ANY (ARRAY['INSERT'::text, 'UPDATE'::text, 'DELETE'::text]))),
    CONSTRAINT triggers_timing_check CHECK ((timing = ANY (ARRAY['BEFORE'::text, 'AFTER'::text]))),
    CONSTRAINT triggers_design_id_key UNIQUE (design, id),
    CONSTRAINT triggers_pkey PRIMARY KEY (id),
    CONSTRAINT triggers_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT triggers_design_id_fkey FOREIGN KEY (design, id) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED
);

COMMENT ON TABLE engine_mysql.triggers IS 'a trigger: when it fires and its body as the server holds it, with the context it was made in; its table is its cortex object''s parent.';

COMMENT ON COLUMN engine_mysql.triggers.id IS 'its cortex object';

COMMENT ON COLUMN engine_mysql.triggers.design IS 'the design';

COMMENT ON COLUMN engine_mysql.triggers.timing IS 'BEFORE or AFTER';

COMMENT ON COLUMN engine_mysql.triggers.event IS 'the change it fires on';

COMMENT ON COLUMN engine_mysql.triggers.action_order IS 'its order among its table''s triggers of the same timing and event (FOLLOWS, PRECEDES)';

COMMENT ON COLUMN engine_mysql.triggers.body IS 'its body, exactly as SHOW CREATE TRIGGER writes it';

COMMENT ON COLUMN engine_mysql.triggers.definer IS 'DEFINER, as written';

COMMENT ON COLUMN engine_mysql.triggers.sql_mode IS 'the SQL mode it was made under';

COMMENT ON COLUMN engine_mysql.triggers.character_set_client IS 'the client character set it was made with';

COMMENT ON COLUMN engine_mysql.triggers.collation_connection IS 'the connection collation it was made with';

COMMENT ON COLUMN engine_mysql.triggers.database_collation IS 'its database''s collation when it was made';

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON engine_mysql.triggers FOR EACH ROW EXECUTE FUNCTION cortex.log_row();

ALTER TABLE engine_mysql.triggers ENABLE ROW LEVEL SECURITY;

CREATE POLICY everyone ON engine_mysql.triggers TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

CREATE POLICY own_engine ON engine_mysql.triggers USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

GRANT SELECT ON TABLE engine_mysql.triggers TO cortex_service;
GRANT SELECT ON TABLE engine_mysql.triggers TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.triggers TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.triggers TO engine_mysql_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.triggers TO cortex_owner;

RESET ROLE;
