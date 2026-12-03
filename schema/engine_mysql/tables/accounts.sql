--
-- Name: accounts; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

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
    CONSTRAINT accounts_ssl_type_check CHECK ((ssl_type = ANY (ARRAY['NONE'::text, 'SSL'::text, 'X509'::text, 'SPECIFIED'::text])))
);


ALTER TABLE engine_mysql.accounts OWNER TO engine_mysql_owner;

--
-- Name: TABLE accounts; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.accounts IS 'an account of the server, or a role (its kind is the cortex object''s: account or role): how it signs in, its password''s hash exactly as the server keeps it (never the password), and its limits and policies.';

--
-- Name: COLUMN accounts.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.accounts.id IS 'its cortex object; its name is user@host';

--
-- Name: COLUMN accounts.design; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.accounts.design IS 'the design';

--
-- Name: COLUMN accounts.user_name; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.accounts.user_name IS 'the user part, as written (may be empty: the anonymous account)';

--
-- Name: COLUMN accounts.host; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.accounts.host IS 'the host part, as written (%)';

--
-- Name: COLUMN accounts.auth_plugin; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.accounts.auth_plugin IS 'IDENTIFIED WITH, the plugin';

--
-- Name: COLUMN accounts.auth_string; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.accounts.auth_string IS 'IDENTIFIED WITH ... AS, the password''s hash exactly as the server keeps it (a 0x hex literal where it is binary), written back so the account signs in as before; NULL for an account without a password; never the password itself, which no server gives';

--
-- Name: COLUMN accounts.ssl_type; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.accounts.ssl_type IS 'REQUIRE';

--
-- Name: COLUMN accounts.ssl_cipher; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.accounts.ssl_cipher IS 'REQUIRE CIPHER, where written';

--
-- Name: COLUMN accounts.x509_issuer; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.accounts.x509_issuer IS 'REQUIRE ISSUER, where written';

--
-- Name: COLUMN accounts.x509_subject; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.accounts.x509_subject IS 'REQUIRE SUBJECT, where written';

--
-- Name: COLUMN accounts.max_queries_per_hour; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.accounts.max_queries_per_hour IS 'WITH MAX_QUERIES_PER_HOUR; 0 for no limit';

--
-- Name: COLUMN accounts.max_updates_per_hour; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.accounts.max_updates_per_hour IS 'WITH MAX_UPDATES_PER_HOUR';

--
-- Name: COLUMN accounts.max_connections_per_hour; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.accounts.max_connections_per_hour IS 'WITH MAX_CONNECTIONS_PER_HOUR';

--
-- Name: COLUMN accounts.max_user_connections; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.accounts.max_user_connections IS 'WITH MAX_USER_CONNECTIONS';

--
-- Name: COLUMN accounts.password_expire; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.accounts.password_expire IS 'PASSWORD EXPIRE, as written (DEFAULT, NEVER, INTERVAL 90 DAY); NULL where not written';

--
-- Name: COLUMN accounts.password_history; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.accounts.password_history IS 'PASSWORD HISTORY, where written (8.0 and later)';

--
-- Name: COLUMN accounts.password_reuse_interval; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.accounts.password_reuse_interval IS 'PASSWORD REUSE INTERVAL, where written';

--
-- Name: COLUMN accounts.password_require_current; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.accounts.password_require_current IS 'PASSWORD REQUIRE CURRENT, where written';

--
-- Name: COLUMN accounts.failed_login_attempts; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.accounts.failed_login_attempts IS 'FAILED_LOGIN_ATTEMPTS, where written (8.0.19 and later)';

--
-- Name: COLUMN accounts.password_lock_time; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.accounts.password_lock_time IS 'PASSWORD_LOCK_TIME, where written (a number of days or UNBOUNDED)';

--
-- Name: COLUMN accounts.locked; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.accounts.locked IS 'ACCOUNT LOCK';

--
-- Name: COLUMN accounts.attributes; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.accounts.attributes IS 'its ATTRIBUTE or COMMENT, a JSON value as the server keeps it (8.0.21 and later)';

--
-- Data for Name: accounts; Type: TABLE DATA; Schema: engine_mysql; Owner: engine_mysql_owner
--

COPY engine_mysql.accounts (id, design, user_name, host, auth_plugin, auth_string, ssl_type, ssl_cipher, x509_issuer, x509_subject, max_queries_per_hour, max_updates_per_hour, max_connections_per_hour, max_user_connections, password_expire, password_history, password_reuse_interval, password_require_current, failed_login_attempts, password_lock_time, locked, attributes) FROM stdin;
\.

--
-- Name: accounts accounts_design_id_key; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.accounts
    ADD CONSTRAINT accounts_design_id_key UNIQUE (design, id);

--
-- Name: accounts accounts_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.accounts
    ADD CONSTRAINT accounts_pkey PRIMARY KEY (id);

--
-- Name: accounts log_row; Type: TRIGGER; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON engine_mysql.accounts FOR EACH ROW EXECUTE FUNCTION cortex.log_row();

--
-- Name: accounts accounts_design_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.accounts
    ADD CONSTRAINT accounts_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: accounts accounts_design_id_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.accounts
    ADD CONSTRAINT accounts_design_id_fkey FOREIGN KEY (design, id) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: accounts; Type: ROW SECURITY; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE engine_mysql.accounts ENABLE ROW LEVEL SECURITY;

--
-- Name: accounts everyone; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY everyone ON engine_mysql.accounts TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

--
-- Name: accounts own_engine; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY own_engine ON engine_mysql.accounts USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

--
-- Name: TABLE accounts; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT SELECT ON TABLE engine_mysql.accounts TO cortex_service;
GRANT SELECT ON TABLE engine_mysql.accounts TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.accounts TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.accounts TO engine_mysql_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.accounts TO cortex_owner;

