--
-- Name: privileges; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.privileges (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    grantee uuid NOT NULL,
    privilege text NOT NULL,
    level text NOT NULL,
    database_name text,
    object uuid,
    object_name text,
    routine_kind text,
    column_name text,
    proxied uuid,
    grant_option boolean DEFAULT false NOT NULL,
    proxied_user text,
    proxied_host text,
    CONSTRAINT privileges_check CHECK (((level = ANY (ARRAY['global'::text, 'proxy'::text])) = (database_name IS NULL))),
    CONSTRAINT privileges_check1 CHECK (((level = ANY (ARRAY['table'::text, 'column'::text, 'routine'::text])) = (object_name IS NOT NULL))),
    CONSTRAINT privileges_check2 CHECK (((level = 'column'::text) = (column_name IS NOT NULL))),
    CONSTRAINT privileges_check3 CHECK (((level = 'routine'::text) = (routine_kind IS NOT NULL))),
    CONSTRAINT privileges_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT privileges_level_check CHECK ((level = ANY (ARRAY['global'::text, 'database'::text, 'table'::text, 'column'::text, 'routine'::text, 'proxy'::text]))),
    CONSTRAINT privileges_privilege_check CHECK ((privilege ~ '^[A-Z][A-Z0-9_ ]*$'::text)),
    CONSTRAINT privileges_proxy_target CHECK (
CASE
    WHEN (level = 'proxy'::text) THEN ((num_nonnulls(proxied, proxied_user) = 1) AND ((proxied_host IS NULL) = (proxied_user IS NULL)))
    ELSE (num_nonnulls(proxied, proxied_user, proxied_host) = 0)
END),
    CONSTRAINT privileges_routine_kind_check CHECK ((routine_kind = ANY (ARRAY['PROCEDURE'::text, 'FUNCTION'::text])))
);


ALTER TABLE engine_mysql.privileges OWNER TO engine_mysql_owner;

--
-- Name: TABLE privileges; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.privileges IS 'one privilege granted to an account or role, at its level: the server (*.*), a database, a table, a column of it, a routine, or a proxied account; with GRANT OPTION. Static and dynamic privileges by name.';

--
-- Name: COLUMN privileges.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.privileges.id IS 'a UUIDv7 made with its row';

--
-- Name: COLUMN privileges.design; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.privileges.design IS 'the design';

--
-- Name: COLUMN privileges.grantee; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.privileges.grantee IS 'the account or role';

--
-- Name: COLUMN privileges.privilege; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.privileges.privilege IS 'as the server names it (SELECT, ALTER ROUTINE, BACKUP_ADMIN)';

--
-- Name: COLUMN privileges.level; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.privileges.level IS 'where it is granted';

--
-- Name: COLUMN privileges.database_name; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.privileges.database_name IS 'the database, at the database, table, column and routine levels, as written (wildcards allowed at the database level)';

--
-- Name: COLUMN privileges.object; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.privileges.object IS 'the table or routine of the design it is granted on; NULL where it names one outside the design';

--
-- Name: COLUMN privileges.object_name; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.privileges.object_name IS 'the table or routine''s name, as written, at those levels';

--
-- Name: COLUMN privileges.routine_kind; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.privileges.routine_kind IS 'at the routine level, which kind of routine it names';

--
-- Name: COLUMN privileges.column_name; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.privileges.column_name IS 'the column, at the column level';

--
-- Name: COLUMN privileges.proxied; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.privileges.proxied IS 'the account a PROXY privilege lets it act as';

--
-- Name: COLUMN privileges.grant_option; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.privileges.grant_option IS 'WITH GRANT OPTION';

--
-- Name: COLUMN privileges.proxied_user; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.privileges.proxied_user IS 'for a PROXY privilege naming an account not in the design, its user name; NULL otherwise';

--
-- Name: COLUMN privileges.proxied_host; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.privileges.proxied_host IS 'for a PROXY privilege naming an account not in the design, its host; NULL otherwise';

--
-- Data for Name: privileges; Type: TABLE DATA; Schema: engine_mysql; Owner: engine_mysql_owner
--

COPY engine_mysql.privileges (id, design, grantee, privilege, level, database_name, object, object_name, routine_kind, column_name, proxied, grant_option, proxied_user, proxied_host) FROM stdin;
\.

--
-- Name: privileges privileges_design_id_key; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.privileges
    ADD CONSTRAINT privileges_design_id_key UNIQUE (design, id);

--
-- Name: privileges privileges_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.privileges
    ADD CONSTRAINT privileges_pkey PRIMARY KEY (id);

--
-- Name: privileges_grantee; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX privileges_grantee ON engine_mysql.privileges USING btree (design, grantee);

--
-- Name: privileges_object; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX privileges_object ON engine_mysql.privileges USING btree (design, object);

--
-- Name: privileges_proxied; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX privileges_proxied ON engine_mysql.privileges USING btree (design, proxied);

--
-- Name: privileges check_flavor; Type: TRIGGER; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE CONSTRAINT TRIGGER check_flavor AFTER INSERT OR UPDATE ON engine_mysql.privileges DEFERRABLE INITIALLY IMMEDIATE FOR EACH ROW EXECUTE FUNCTION engine_mysql.check_flavor();

--
-- Name: privileges log_row; Type: TRIGGER; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON engine_mysql.privileges FOR EACH ROW EXECUTE FUNCTION cortex.log_row();

--
-- Name: privileges privileges_design_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.privileges
    ADD CONSTRAINT privileges_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: privileges privileges_design_grantee_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.privileges
    ADD CONSTRAINT privileges_design_grantee_fkey FOREIGN KEY (design, grantee) REFERENCES engine_mysql.accounts(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: privileges privileges_design_object_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.privileges
    ADD CONSTRAINT privileges_design_object_fkey FOREIGN KEY (design, object) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: privileges privileges_design_proxied_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.privileges
    ADD CONSTRAINT privileges_design_proxied_fkey FOREIGN KEY (design, proxied) REFERENCES engine_mysql.accounts(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: privileges everyone; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY everyone ON engine_mysql.privileges TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

--
-- Name: privileges own_engine; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY own_engine ON engine_mysql.privileges USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

--
-- Name: privileges; Type: ROW SECURITY; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE engine_mysql.privileges ENABLE ROW LEVEL SECURITY;

--
-- Name: TABLE privileges; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT SELECT ON TABLE engine_mysql.privileges TO cortex_service;
GRANT SELECT ON TABLE engine_mysql.privileges TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.privileges TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.privileges TO engine_mysql_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.privileges TO cortex_owner;

