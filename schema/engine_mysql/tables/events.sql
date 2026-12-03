-- engine_mysql.events: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE engine_mysql_owner;

CREATE TABLE engine_mysql.events (
    id uuid NOT NULL,
    design uuid NOT NULL,
    execute_at text,
    interval_value text,
    interval_field text,
    starts text,
    ends text,
    on_completion text DEFAULT 'NOT PRESERVE'::text NOT NULL,
    status text DEFAULT 'ENABLE'::text NOT NULL,
    body text NOT NULL,
    definer text NOT NULL,
    time_zone text NOT NULL,
    sql_mode text NOT NULL,
    character_set_client text NOT NULL,
    collation_connection text NOT NULL,
    database_collation text NOT NULL,
    CONSTRAINT events_check CHECK (((execute_at IS NULL) <> (interval_value IS NULL))),
    CONSTRAINT events_on_completion_check CHECK ((on_completion = ANY (ARRAY['PRESERVE'::text, 'NOT PRESERVE'::text]))),
    CONSTRAINT events_status_check CHECK ((status = ANY (ARRAY['ENABLE'::text, 'DISABLE'::text, 'DISABLE ON SLAVE'::text, 'DISABLE ON REPLICA'::text]))),
    CONSTRAINT events_design_id_key UNIQUE (design, id),
    CONSTRAINT events_pkey PRIMARY KEY (id),
    CONSTRAINT events_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT events_design_id_fkey FOREIGN KEY (design, id) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED
);

COMMENT ON TABLE engine_mysql.events IS 'a scheduled event: its schedule, what it does once it completes, its body as the server holds it, and the context it was made in.';

COMMENT ON COLUMN engine_mysql.events.id IS 'its cortex object';

COMMENT ON COLUMN engine_mysql.events.design IS 'the design';

COMMENT ON COLUMN engine_mysql.events.execute_at IS 'AT, for an event that runs once, as written; NULL for a recurring one';

COMMENT ON COLUMN engine_mysql.events.interval_value IS 'EVERY''s number, as written; NULL for one that runs once';

COMMENT ON COLUMN engine_mysql.events.interval_field IS 'EVERY''s unit (DAY, HOUR, MINUTE_SECOND)';

COMMENT ON COLUMN engine_mysql.events.starts IS 'STARTS, as written; NULL for none';

COMMENT ON COLUMN engine_mysql.events.ends IS 'ENDS, as written; NULL for none';

COMMENT ON COLUMN engine_mysql.events.on_completion IS 'ON COMPLETION';

COMMENT ON COLUMN engine_mysql.events.status IS 'its status as written';

COMMENT ON COLUMN engine_mysql.events.body IS 'its body, exactly as SHOW CREATE EVENT writes it';

COMMENT ON COLUMN engine_mysql.events.definer IS 'DEFINER, as written';

COMMENT ON COLUMN engine_mysql.events.time_zone IS 'the time zone it was made in';

COMMENT ON COLUMN engine_mysql.events.sql_mode IS 'the SQL mode it was made under';

COMMENT ON COLUMN engine_mysql.events.character_set_client IS 'the client character set it was made with';

COMMENT ON COLUMN engine_mysql.events.collation_connection IS 'the connection collation it was made with';

COMMENT ON COLUMN engine_mysql.events.database_collation IS 'its database''s collation when it was made';

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON engine_mysql.events FOR EACH ROW EXECUTE FUNCTION cortex.log_row();

ALTER TABLE engine_mysql.events ENABLE ROW LEVEL SECURITY;

CREATE POLICY everyone ON engine_mysql.events TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

CREATE POLICY own_engine ON engine_mysql.events USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

GRANT SELECT ON TABLE engine_mysql.events TO cortex_service;
GRANT SELECT ON TABLE engine_mysql.events TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.events TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.events TO engine_mysql_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.events TO cortex_owner;

RESET ROLE;
