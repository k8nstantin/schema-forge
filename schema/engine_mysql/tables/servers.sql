--
-- Name: servers; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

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
    CONSTRAINT servers_port_check CHECK (((port >= 0) AND (port <= 65535)))
);


ALTER TABLE engine_mysql.servers OWNER TO engine_mysql_owner;

--
-- Name: TABLE servers; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.servers IS 'a server a FEDERATED table connects through (CREATE SERVER): where it is and as whom, never its password.';

--
-- Name: COLUMN servers.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.servers.id IS 'its cortex object';

--
-- Name: COLUMN servers.design; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.servers.design IS 'the design';

--
-- Name: COLUMN servers.wrapper; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.servers.wrapper IS 'FOREIGN DATA WRAPPER';

--
-- Name: COLUMN servers.host; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.servers.host IS 'HOST';

--
-- Name: COLUMN servers.port; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.servers.port IS 'PORT';

--
-- Name: COLUMN servers.socket; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.servers.socket IS 'SOCKET';

--
-- Name: COLUMN servers.database_name; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.servers.database_name IS 'DATABASE';

--
-- Name: COLUMN servers.user_name; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.servers.user_name IS 'USER; its PASSWORD is never kept';

--
-- Name: COLUMN servers.owner; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.servers.owner IS 'OWNER';

--
-- Data for Name: servers; Type: TABLE DATA; Schema: engine_mysql; Owner: engine_mysql_owner
--

COPY engine_mysql.servers (id, design, wrapper, host, port, socket, database_name, user_name, owner) FROM stdin;
\.

--
-- Name: servers servers_design_id_key; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.servers
    ADD CONSTRAINT servers_design_id_key UNIQUE (design, id);

--
-- Name: servers servers_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.servers
    ADD CONSTRAINT servers_pkey PRIMARY KEY (id);

--
-- Name: servers log_row; Type: TRIGGER; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON engine_mysql.servers FOR EACH ROW EXECUTE FUNCTION cortex.log_row();

--
-- Name: servers servers_design_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.servers
    ADD CONSTRAINT servers_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: servers servers_design_id_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.servers
    ADD CONSTRAINT servers_design_id_fkey FOREIGN KEY (design, id) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: servers everyone; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY everyone ON engine_mysql.servers TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

--
-- Name: servers own_engine; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY own_engine ON engine_mysql.servers USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

--
-- Name: servers; Type: ROW SECURITY; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE engine_mysql.servers ENABLE ROW LEVEL SECURITY;

--
-- Name: TABLE servers; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT SELECT ON TABLE engine_mysql.servers TO cortex_service;
GRANT SELECT ON TABLE engine_mysql.servers TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.servers TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.servers TO engine_mysql_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.servers TO cortex_owner;

