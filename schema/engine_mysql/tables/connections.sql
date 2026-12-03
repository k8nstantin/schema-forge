--
-- Name: connections; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.connections (
    id uuid NOT NULL,
    host text,
    port integer,
    socket text,
    user_name text NOT NULL,
    password_kept text NOT NULL,
    password_env text,
    tls text NOT NULL,
    ca_file text,
    CONSTRAINT connections_ca_file_check CHECK ((length(ca_file) >= 1)),
    CONSTRAINT connections_check CHECK ((((host IS NOT NULL) AND (port IS NOT NULL) AND (socket IS NULL)) OR ((host IS NULL) AND (port IS NULL) AND (socket IS NOT NULL)))),
    CONSTRAINT connections_check1 CHECK (((password_kept = 'env'::text) = (password_env IS NOT NULL))),
    CONSTRAINT connections_check2 CHECK (((ca_file IS NULL) OR (tls = 'verified'::text))),
    CONSTRAINT connections_host_check CHECK (((length(host) >= 1) AND (length(host) <= 255))),
    CONSTRAINT connections_password_env_check CHECK ((password_env ~ '^[A-Z_][A-Z0-9_]*$'::text)),
    CONSTRAINT connections_password_kept_check CHECK ((password_kept = ANY (ARRAY['keychain'::text, 'env'::text]))),
    CONSTRAINT connections_port_check CHECK (((port >= 1) AND (port <= 65535))),
    CONSTRAINT connections_socket_check CHECK ((length(socket) >= 1)),
    CONSTRAINT connections_tls_check CHECK ((tls = ANY (ARRAY['off'::text, 'required'::text, 'verified'::text]))),
    CONSTRAINT connections_user_name_check CHECK ((length(user_name) >= 1))
);


ALTER TABLE engine_mysql.connections OWNER TO engine_mysql_owner;

--
-- Name: TABLE connections; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.connections IS 'MySQL''s connection to a server (MySQL, Percona Server, RDS, Aurora, Cloud SQL): where it is and how this app signs in, never a secret; the rest of the connection is cortex.workspace_connections'' row with the same id';

--
-- Name: COLUMN connections.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.connections.id IS 'the connection: its cortex.workspace_connections row''s id, removed with it';

--
-- Name: COLUMN connections.host; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.connections.host IS 'the server''s host name or address; NULL with a socket';

--
-- Name: COLUMN connections.port; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.connections.port IS 'the server''s port; NULL with a socket';

--
-- Name: COLUMN connections.socket; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.connections.socket IS 'the server''s Unix socket, a path; NULL with a host and port';

--
-- Name: COLUMN connections.user_name; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.connections.user_name IS 'the account this app signs in as, the person''s choice, root included';

--
-- Name: COLUMN connections.password_kept; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.connections.password_kept IS 'where its password is kept: keychain (the operating system''s, entry schema-forge/<id>/password) or env (an environment variable serve starts with)';

--
-- Name: COLUMN connections.password_env; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.connections.password_env IS 'the environment variable that holds the password, exactly when it is kept in the environment';

--
-- Name: COLUMN connections.tls; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.connections.tls IS 'off; required: encrypted, the certificate not checked; verified: the certificate checked';

--
-- Name: COLUMN connections.ca_file; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.connections.ca_file IS 'the certificate authority bundle a verified connection is checked against, a path; NULL: the web''s roots';

--
-- Data for Name: connections; Type: TABLE DATA; Schema: engine_mysql; Owner: engine_mysql_owner
--

COPY engine_mysql.connections (id, host, port, socket, user_name, password_kept, password_env, tls, ca_file) FROM stdin;
\.

--
-- Name: connections connections_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.connections
    ADD CONSTRAINT connections_pkey PRIMARY KEY (id);

--
-- Name: connections connections_id_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.connections
    ADD CONSTRAINT connections_id_fkey FOREIGN KEY (id) REFERENCES cortex.workspace_connections(id) ON DELETE CASCADE;

--
-- Name: connections; Type: ROW SECURITY; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE engine_mysql.connections ENABLE ROW LEVEL SECURITY;

--
-- Name: connections everyone; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY everyone ON engine_mysql.connections TO cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

--
-- Name: connections own_engine; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY own_engine ON engine_mysql.connections USING ((id IN ( SELECT workspace_connections.id
   FROM cortex.workspace_connections
  WHERE (workspace_connections.engine IN ( SELECT cortex.engines_of(CURRENT_USER) AS engines_of))))) WITH CHECK ((id IN ( SELECT workspace_connections.id
   FROM cortex.workspace_connections
  WHERE (workspace_connections.engine IN ( SELECT cortex.engines_of(CURRENT_USER) AS engines_of)))));

--
-- Name: TABLE connections; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT SELECT ON TABLE engine_mysql.connections TO cortex_service;
GRANT SELECT ON TABLE engine_mysql.connections TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.connections TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.connections TO engine_mysql_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.connections TO cortex_owner;

