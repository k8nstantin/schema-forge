-- engine_mysql.accounts: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE engine_mysql_owner;

CREATE TABLE engine_mysql.accounts (
    id uuid NOT NULL,
    design uuid NOT NULL,
    user_name text NOT NULL,
    host text NOT NULL,
    auth_plugin text,
    auth_string text,
    ssl_type text,
    ssl_cipher text,
    x509_issuer text,
    x509_subject text,
    max_queries_per_hour integer DEFAULT 0 NOT NULL,
    max_updates_per_hour integer DEFAULT 0 NOT NULL,
    max_connections_per_hour integer DEFAULT 0 NOT NULL,
    max_user_connections integer DEFAULT 0 NOT NULL,
    password_expire text,
    password_history text,
    password_reuse_interval text,
    password_require_current text,
    failed_login_attempts integer,
    password_lock_time text,
    locked boolean DEFAULT false NOT NULL,
    attributes jsonb,
    CONSTRAINT accounts_max_connections_per_hour_check CHECK ((max_connections_per_hour >= 0)),
    CONSTRAINT accounts_max_queries_per_hour_check CHECK ((max_queries_per_hour >= 0)),
    CONSTRAINT accounts_max_updates_per_hour_check CHECK ((max_updates_per_hour >= 0)),
    CONSTRAINT accounts_max_user_connections_check CHECK ((max_user_connections >= 0)),
    CONSTRAINT accounts_ssl_type_check CHECK ((ssl_type = ANY (ARRAY['NONE'::text, 'SSL'::text, 'X509'::text, 'SPECIFIED'::text]))),
    CONSTRAINT accounts_design_id_key UNIQUE (design, id),
    CONSTRAINT accounts_pkey PRIMARY KEY (id),
    CONSTRAINT accounts_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT accounts_design_id_fkey FOREIGN KEY (design, id) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED
);

COMMENT ON TABLE engine_mysql.accounts IS 'an account of the server, or a role (its kind is the cortex object''s: account or role): how it signs in, its password''s hash exactly as the server keeps it (never the password), and its limits and policies.';

COMMENT ON COLUMN engine_mysql.accounts.id IS 'its cortex object; its name is user@host';

COMMENT ON COLUMN engine_mysql.accounts.design IS 'the design';

COMMENT ON COLUMN engine_mysql.accounts.user_name IS 'the user part, as written (may be empty: the anonymous account)';

COMMENT ON COLUMN engine_mysql.accounts.host IS 'the host part, as written (%)';

COMMENT ON COLUMN engine_mysql.accounts.auth_plugin IS 'IDENTIFIED WITH, the plugin';

COMMENT ON COLUMN engine_mysql.accounts.auth_string IS 'IDENTIFIED WITH ... AS, the password''s hash exactly as the server keeps it (a 0x hex literal where it is binary), written back so the account signs in as before; NULL for an account without a password; never the password itself, which no server gives';

COMMENT ON COLUMN engine_mysql.accounts.ssl_type IS 'REQUIRE';

COMMENT ON COLUMN engine_mysql.accounts.ssl_cipher IS 'REQUIRE CIPHER, where written';

COMMENT ON COLUMN engine_mysql.accounts.x509_issuer IS 'REQUIRE ISSUER, where written';

COMMENT ON COLUMN engine_mysql.accounts.x509_subject IS 'REQUIRE SUBJECT, where written';

COMMENT ON COLUMN engine_mysql.accounts.max_queries_per_hour IS 'WITH MAX_QUERIES_PER_HOUR; 0 for no limit';

COMMENT ON COLUMN engine_mysql.accounts.max_updates_per_hour IS 'WITH MAX_UPDATES_PER_HOUR';

COMMENT ON COLUMN engine_mysql.accounts.max_connections_per_hour IS 'WITH MAX_CONNECTIONS_PER_HOUR';

COMMENT ON COLUMN engine_mysql.accounts.max_user_connections IS 'WITH MAX_USER_CONNECTIONS';

COMMENT ON COLUMN engine_mysql.accounts.password_expire IS 'PASSWORD EXPIRE, as written (DEFAULT, NEVER, INTERVAL 90 DAY); NULL where not written';

COMMENT ON COLUMN engine_mysql.accounts.password_history IS 'PASSWORD HISTORY, where written (8.0 and later)';

COMMENT ON COLUMN engine_mysql.accounts.password_reuse_interval IS 'PASSWORD REUSE INTERVAL, where written';

COMMENT ON COLUMN engine_mysql.accounts.password_require_current IS 'PASSWORD REQUIRE CURRENT, where written';

COMMENT ON COLUMN engine_mysql.accounts.failed_login_attempts IS 'FAILED_LOGIN_ATTEMPTS, where written (8.0.19 and later)';

COMMENT ON COLUMN engine_mysql.accounts.password_lock_time IS 'PASSWORD_LOCK_TIME, where written (a number of days or UNBOUNDED)';

COMMENT ON COLUMN engine_mysql.accounts.locked IS 'ACCOUNT LOCK';

COMMENT ON COLUMN engine_mysql.accounts.attributes IS 'its ATTRIBUTE or COMMENT, a JSON value as the server keeps it (8.0.21 and later)';

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON engine_mysql.accounts FOR EACH ROW EXECUTE FUNCTION cortex.log_row();

ALTER TABLE engine_mysql.accounts ENABLE ROW LEVEL SECURITY;

CREATE POLICY everyone ON engine_mysql.accounts TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

CREATE POLICY own_engine ON engine_mysql.accounts USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

GRANT SELECT ON TABLE engine_mysql.accounts TO cortex_service;
GRANT SELECT ON TABLE engine_mysql.accounts TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.accounts TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.accounts TO engine_mysql_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.accounts TO cortex_owner;

RESET ROLE;
