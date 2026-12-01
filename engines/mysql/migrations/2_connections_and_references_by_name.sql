-- engine_mysql's version 2 (task SF-88, step 1), run as engine_mysql_owner on the cortex's version 6. MySQL's
-- connection: the form a person fills in once they picked MySQL, the same for MySQL, Percona Server, RDS, Aurora and
-- Cloud SQL (decision connection-profiles). And its own references to another object, each by id until now, take a name
-- too, for an object the read left out (decision exact-migration). Every statement adds or replaces; each check replaced
-- is met by every existing row (rule the-schema-grows-by-versions).

-- a role granted to a chosen account that the read left out: by its user and host
ALTER TABLE engine_mysql.role_grants ALTER COLUMN role DROP NOT NULL;
ALTER TABLE engine_mysql.role_grants ADD COLUMN role_user TEXT;
ALTER TABLE engine_mysql.role_grants ADD COLUMN role_host TEXT;
COMMENT ON COLUMN engine_mysql.role_grants.role IS 'the role granted, in the design; NULL when it is one the design does not hold, named by role_user and role_host';
COMMENT ON COLUMN engine_mysql.role_grants.role_user IS 'for a role not in the design, its user name, as the server holds it; NULL otherwise';
COMMENT ON COLUMN engine_mysql.role_grants.role_host IS 'for a role not in the design, its host, as the server holds it; NULL otherwise';
ALTER TABLE engine_mysql.role_grants ADD CONSTRAINT role_grants_role_target CHECK (num_nonnulls(role, role_user) = 1 AND ((role_host IS NULL) = (role_user IS NULL)));
-- UNIQUE (grantee, role) passes any number of rows whose role is NULL: a role by name is unique on its own
CREATE UNIQUE INDEX role_grants_grantee_role_name ON engine_mysql.role_grants (grantee, role_user, role_host) WHERE role IS NULL;

-- the account a PROXY grant names, left out of the read: by its user and host
ALTER TABLE engine_mysql.privileges ADD COLUMN proxied_user TEXT;
ALTER TABLE engine_mysql.privileges ADD COLUMN proxied_host TEXT;
COMMENT ON COLUMN engine_mysql.privileges.proxied_user IS 'for a PROXY privilege naming an account not in the design, its user name; NULL otherwise';
COMMENT ON COLUMN engine_mysql.privileges.proxied_host IS 'for a PROXY privilege naming an account not in the design, its host; NULL otherwise';
ALTER TABLE engine_mysql.privileges DROP CONSTRAINT privileges_check4;
ALTER TABLE engine_mysql.privileges ADD CONSTRAINT privileges_proxy_target CHECK (
  CASE WHEN level = 'proxy' THEN num_nonnulls(proxied, proxied_user) = 1 AND ((proxied_host IS NULL) = (proxied_user IS NULL))
       ELSE num_nonnulls(proxied, proxied_user, proxied_host) = 0 END);

-- Percona: the dictionary of a COMPRESSED column, left out of the read: by its name
ALTER TABLE engine_mysql.columns ADD COLUMN compression_dictionary_name TEXT CHECK (length(compression_dictionary_name) >= 1);
COMMENT ON COLUMN engine_mysql.columns.compression_dictionary_name IS 'Percona: for a dictionary not in the design, its name, as the server holds it; NULL otherwise';
ALTER TABLE engine_mysql.columns DROP CONSTRAINT columns_check;
ALTER TABLE engine_mysql.columns ADD CONSTRAINT columns_compression_target CHECK (
  num_nonnulls(compression_dictionary, compression_dictionary_name) = 0
  OR (num_nonnulls(compression_dictionary, compression_dictionary_name) = 1 AND column_format = 'COMPRESSED'));

-- MySQL's connection: where the server is and how this app signs in to it. No column holds a secret: the password is
-- in the keychain (schema-forge/<id>/password, made by the app) or in the environment variable named
CREATE TABLE engine_mysql.connections (
  id             UUID NOT NULL PRIMARY KEY REFERENCES cortex.workspace_connections (id) ON DELETE CASCADE,
  host           TEXT CHECK (length(host) BETWEEN 1 AND 255),
  port           INTEGER CHECK (port BETWEEN 1 AND 65535),
  socket         TEXT CHECK (length(socket) >= 1),
  user_name      TEXT NOT NULL CHECK (length(user_name) >= 1),
  password_kept  TEXT NOT NULL CHECK (password_kept IN ('keychain', 'env')),
  password_env   TEXT CHECK (password_env ~ '^[A-Z_][A-Z0-9_]*$'),
  tls            TEXT NOT NULL CHECK (tls IN ('off', 'required', 'verified')),
  ca_file        TEXT CHECK (length(ca_file) >= 1),
  CHECK ((host IS NOT NULL AND port IS NOT NULL AND socket IS NULL) OR (host IS NULL AND port IS NULL AND socket IS NOT NULL)),
  CHECK ((password_kept = 'env') = (password_env IS NOT NULL)),
  CHECK (ca_file IS NULL OR tls = 'verified')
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

SELECT cortex.register_table('mysql', 'connections', 'workspace_connections', 'MySQL''s connection to a server: where it is and how this app signs in, never a secret');
SELECT cortex.fit_plugin('mysql');
