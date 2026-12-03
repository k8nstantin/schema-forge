-- engine_mysql.servers: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE engine_mysql_owner;

CREATE TABLE engine_mysql.servers (
    id uuid NOT NULL,
    design uuid NOT NULL,
    wrapper text DEFAULT 'mysql'::text NOT NULL,
    host text,
    port integer,
    socket text,
    database_name text,
    user_name text,
    owner text,
    CONSTRAINT servers_port_check CHECK (((port >= 0) AND (port <= 65535))),
    CONSTRAINT servers_design_id_key UNIQUE (design, id),
    CONSTRAINT servers_pkey PRIMARY KEY (id),
    CONSTRAINT servers_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT servers_design_id_fkey FOREIGN KEY (design, id) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED
);

COMMENT ON TABLE engine_mysql.servers IS 'a server a FEDERATED table connects through (CREATE SERVER): where it is and as whom, never its password.';

COMMENT ON COLUMN engine_mysql.servers.id IS 'its cortex object';

COMMENT ON COLUMN engine_mysql.servers.design IS 'the design';

COMMENT ON COLUMN engine_mysql.servers.wrapper IS 'FOREIGN DATA WRAPPER';

COMMENT ON COLUMN engine_mysql.servers.host IS 'HOST';

COMMENT ON COLUMN engine_mysql.servers.port IS 'PORT';

COMMENT ON COLUMN engine_mysql.servers.socket IS 'SOCKET';

COMMENT ON COLUMN engine_mysql.servers.database_name IS 'DATABASE';

COMMENT ON COLUMN engine_mysql.servers.user_name IS 'USER; its PASSWORD is never kept';

COMMENT ON COLUMN engine_mysql.servers.owner IS 'OWNER';

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON engine_mysql.servers FOR EACH ROW EXECUTE FUNCTION cortex.log_row();

ALTER TABLE engine_mysql.servers ENABLE ROW LEVEL SECURITY;

CREATE POLICY everyone ON engine_mysql.servers TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

CREATE POLICY own_engine ON engine_mysql.servers USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

GRANT SELECT ON TABLE engine_mysql.servers TO cortex_service;
GRANT SELECT ON TABLE engine_mysql.servers TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.servers TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.servers TO engine_mysql_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.servers TO cortex_owner;

RESET ROLE;
