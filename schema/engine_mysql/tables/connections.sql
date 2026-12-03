-- engine_mysql.connections: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE engine_mysql_owner;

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
    CONSTRAINT connections_password_kept_check2 CHECK (((password_kept = 'env'::text) = (password_env IS NOT NULL))),
    CONSTRAINT connections_ca_file_check2 CHECK (((ca_file IS NULL) OR (tls = 'verified'::text))),
    CONSTRAINT connections_host_check CHECK (((length(host) >= 1) AND (length(host) <= 255))),
    CONSTRAINT connections_password_env_check CHECK ((password_env ~ '^[A-Z_][A-Z0-9_]*$'::text)),
    CONSTRAINT connections_password_kept_check CHECK ((password_kept = ANY (ARRAY['keychain'::text, 'env'::text]))),
    CONSTRAINT connections_port_check CHECK (((port >= 1) AND (port <= 65535))),
    CONSTRAINT connections_socket_check CHECK ((length(socket) >= 1)),
    CONSTRAINT connections_tls_check CHECK ((tls = ANY (ARRAY['off'::text, 'required'::text, 'verified'::text]))),
    CONSTRAINT connections_user_name_check CHECK ((length(user_name) >= 1)),
    CONSTRAINT connections_pkey PRIMARY KEY (id),
    CONSTRAINT connections_id_fkey FOREIGN KEY (id) REFERENCES cortex.workspace_connections(id) ON DELETE CASCADE
);

COMMENT ON TABLE engine_mysql.connections IS 'MySQL''s connection to a server (MySQL, Percona Server, RDS, Aurora, Cloud SQL): where it is and how this app signs in, never a secret; the rest of the connection is cortex.workspace_connections'' row with the same id';

COMMENT ON COLUMN engine_mysql.connections.id IS 'the connection: its cortex.workspace_connections row''s id, removed with it';

COMMENT ON COLUMN engine_mysql.connections.host IS 'the server''s host name or address; NULL with a socket';

COMMENT ON COLUMN engine_mysql.connections.port IS 'the server''s port; NULL with a socket';

COMMENT ON COLUMN engine_mysql.connections.socket IS 'the server''s Unix socket, a path; NULL with a host and port';

COMMENT ON COLUMN engine_mysql.connections.user_name IS 'the account this app signs in as, the person''s choice, root included';

COMMENT ON COLUMN engine_mysql.connections.password_kept IS 'where its password is kept: keychain (the operating system''s, entry schema-forge/<id>/password) or env (an environment variable serve starts with)';

COMMENT ON COLUMN engine_mysql.connections.password_env IS 'the environment variable that holds the password, exactly when it is kept in the environment';

COMMENT ON COLUMN engine_mysql.connections.tls IS 'off; required: encrypted, the certificate not checked; verified: the certificate checked';

COMMENT ON COLUMN engine_mysql.connections.ca_file IS 'the certificate authority bundle a verified connection is checked against, a path; NULL: the web''s roots';

ALTER TABLE engine_mysql.connections ENABLE ROW LEVEL SECURITY;

CREATE POLICY everyone ON engine_mysql.connections TO cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

CREATE POLICY own_engine ON engine_mysql.connections USING ((id IN ( SELECT workspace_connections.id
   FROM cortex.workspace_connections
  WHERE (workspace_connections.engine IN ( SELECT cortex.engines_of(CURRENT_USER) AS engines_of))))) WITH CHECK ((id IN ( SELECT workspace_connections.id
   FROM cortex.workspace_connections
  WHERE (workspace_connections.engine IN ( SELECT cortex.engines_of(CURRENT_USER) AS engines_of)))));

GRANT SELECT ON TABLE engine_mysql.connections TO cortex_service;
GRANT SELECT ON TABLE engine_mysql.connections TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.connections TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.connections TO engine_mysql_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.connections TO cortex_owner;

RESET ROLE;
