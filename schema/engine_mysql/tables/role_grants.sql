-- engine_mysql.role_grants: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE engine_mysql_owner;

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
    CONSTRAINT role_grants_role_target_check CHECK (((num_nonnulls(role, role_user) = 1) AND ((role_host IS NULL) = (role_user IS NULL)))),
    CONSTRAINT role_grants_design_id_key UNIQUE (design, id),
    CONSTRAINT role_grants_grantee_role_key UNIQUE (grantee, role) DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT role_grants_pkey PRIMARY KEY (id),
    CONSTRAINT role_grants_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT role_grants_design_grantee_fkey FOREIGN KEY (design, grantee) REFERENCES engine_mysql.accounts(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT role_grants_design_role_fkey FOREIGN KEY (design, role) REFERENCES engine_mysql.accounts(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED
);

COMMENT ON TABLE engine_mysql.role_grants IS 'a role granted to an account or another role (8.0 and later), with ADMIN OPTION, and whether it is one of the account''s default roles.';

COMMENT ON COLUMN engine_mysql.role_grants.id IS 'a UUIDv7 made with its row';

COMMENT ON COLUMN engine_mysql.role_grants.design IS 'the design';

COMMENT ON COLUMN engine_mysql.role_grants.grantee IS 'the account or role it is granted to';

COMMENT ON COLUMN engine_mysql.role_grants.role IS 'the role granted, in the design; NULL when it is one the design does not hold, named by role_user and role_host';

COMMENT ON COLUMN engine_mysql.role_grants.admin_option IS 'WITH ADMIN OPTION';

COMMENT ON COLUMN engine_mysql.role_grants.is_default IS 'true when it is one of the grantee''s DEFAULT ROLE';

COMMENT ON COLUMN engine_mysql.role_grants.role_user IS 'for a role not in the design, its user name, as the server holds it; NULL otherwise';

COMMENT ON COLUMN engine_mysql.role_grants.role_host IS 'for a role not in the design, its host, as the server holds it; NULL otherwise';

CREATE INDEX role_grants_grantee ON engine_mysql.role_grants USING btree (design, grantee);

CREATE UNIQUE INDEX role_grants_grantee_role_name ON engine_mysql.role_grants USING btree (grantee, role_user, role_host) WHERE (role IS NULL);

CREATE INDEX role_grants_role ON engine_mysql.role_grants USING btree (design, role);

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON engine_mysql.role_grants FOR EACH ROW EXECUTE FUNCTION cortex.log_row();

ALTER TABLE engine_mysql.role_grants ENABLE ROW LEVEL SECURITY;

CREATE POLICY everyone ON engine_mysql.role_grants TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

CREATE POLICY own_engine ON engine_mysql.role_grants USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

GRANT SELECT ON TABLE engine_mysql.role_grants TO cortex_service;
GRANT SELECT ON TABLE engine_mysql.role_grants TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.role_grants TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.role_grants TO engine_mysql_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.role_grants TO cortex_owner;

RESET ROLE;
