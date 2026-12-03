--
-- Name: role_grants; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.role_grants (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    grantee uuid NOT NULL,
    role uuid,
    admin_option boolean DEFAULT false NOT NULL,
    is_default boolean DEFAULT false NOT NULL,
    role_user text,
    role_host text,
    CONSTRAINT role_grants_check CHECK ((grantee <> role)),
    CONSTRAINT role_grants_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT role_grants_role_target CHECK (((num_nonnulls(role, role_user) = 1) AND ((role_host IS NULL) = (role_user IS NULL))))
);


ALTER TABLE engine_mysql.role_grants OWNER TO engine_mysql_owner;

--
-- Name: TABLE role_grants; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.role_grants IS 'a role granted to an account or another role (8.0 and later), with ADMIN OPTION, and whether it is one of the account''s default roles.';

--
-- Name: COLUMN role_grants.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.role_grants.id IS 'a UUIDv7 made with its row';

--
-- Name: COLUMN role_grants.design; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.role_grants.design IS 'the design';

--
-- Name: COLUMN role_grants.grantee; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.role_grants.grantee IS 'the account or role it is granted to';

--
-- Name: COLUMN role_grants.role; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.role_grants.role IS 'the role granted, in the design; NULL when it is one the design does not hold, named by role_user and role_host';

--
-- Name: COLUMN role_grants.admin_option; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.role_grants.admin_option IS 'WITH ADMIN OPTION';

--
-- Name: COLUMN role_grants.is_default; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.role_grants.is_default IS 'true when it is one of the grantee''s DEFAULT ROLE';

--
-- Name: COLUMN role_grants.role_user; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.role_grants.role_user IS 'for a role not in the design, its user name, as the server holds it; NULL otherwise';

--
-- Name: COLUMN role_grants.role_host; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.role_grants.role_host IS 'for a role not in the design, its host, as the server holds it; NULL otherwise';

--
-- Data for Name: role_grants; Type: TABLE DATA; Schema: engine_mysql; Owner: engine_mysql_owner
--

COPY engine_mysql.role_grants (id, design, grantee, role, admin_option, is_default, role_user, role_host) FROM stdin;
\.

--
-- Name: role_grants role_grants_design_id_key; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.role_grants
    ADD CONSTRAINT role_grants_design_id_key UNIQUE (design, id);

--
-- Name: role_grants role_grants_grantee_role_key; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.role_grants
    ADD CONSTRAINT role_grants_grantee_role_key UNIQUE (grantee, role) DEFERRABLE INITIALLY DEFERRED;

--
-- Name: role_grants role_grants_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.role_grants
    ADD CONSTRAINT role_grants_pkey PRIMARY KEY (id);

--
-- Name: role_grants_grantee; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX role_grants_grantee ON engine_mysql.role_grants USING btree (design, grantee);

--
-- Name: role_grants_grantee_role_name; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE UNIQUE INDEX role_grants_grantee_role_name ON engine_mysql.role_grants USING btree (grantee, role_user, role_host) WHERE (role IS NULL);

--
-- Name: role_grants_role; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX role_grants_role ON engine_mysql.role_grants USING btree (design, role);

--
-- Name: role_grants log_row; Type: TRIGGER; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON engine_mysql.role_grants FOR EACH ROW EXECUTE FUNCTION cortex.log_row();

--
-- Name: role_grants role_grants_design_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.role_grants
    ADD CONSTRAINT role_grants_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: role_grants role_grants_design_grantee_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.role_grants
    ADD CONSTRAINT role_grants_design_grantee_fkey FOREIGN KEY (design, grantee) REFERENCES engine_mysql.accounts(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: role_grants role_grants_design_role_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.role_grants
    ADD CONSTRAINT role_grants_design_role_fkey FOREIGN KEY (design, role) REFERENCES engine_mysql.accounts(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: role_grants everyone; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY everyone ON engine_mysql.role_grants TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

--
-- Name: role_grants own_engine; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY own_engine ON engine_mysql.role_grants USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

--
-- Name: role_grants; Type: ROW SECURITY; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE engine_mysql.role_grants ENABLE ROW LEVEL SECURITY;

--
-- Name: TABLE role_grants; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT SELECT ON TABLE engine_mysql.role_grants TO cortex_service;
GRANT SELECT ON TABLE engine_mysql.role_grants TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.role_grants TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.role_grants TO engine_mysql_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.role_grants TO cortex_owner;

