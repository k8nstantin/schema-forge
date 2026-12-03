-- engine_mysql.group_replication_actions: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE engine_mysql_owner;

CREATE TABLE engine_mysql.group_replication_actions (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    instance uuid NOT NULL,
    name text NOT NULL,
    event text NOT NULL,
    enabled boolean NOT NULL,
    type text NOT NULL,
    priority smallint NOT NULL,
    error_handling text NOT NULL,
    CONSTRAINT group_replication_actions_error_handling_check CHECK ((error_handling = ANY (ARRAY['IGNORE'::text, 'CRITICAL'::text]))),
    CONSTRAINT group_replication_actions_event_check CHECK ((length(event) >= 1)),
    CONSTRAINT group_replication_actions_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT group_replication_actions_name_check CHECK ((length(name) >= 1)),
    CONSTRAINT group_replication_actions_priority_check CHECK (((priority >= 1) AND (priority <= 100))),
    CONSTRAINT group_replication_actions_type_check CHECK ((length(type) >= 1)),
    CONSTRAINT group_replication_actions_design_id_key UNIQUE (design, id),
    CONSTRAINT group_replication_actions_design_instance_name_event_key UNIQUE (design, instance, name, event) DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT group_replication_actions_pkey PRIMARY KEY (id),
    CONSTRAINT group_replication_actions_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT group_replication_actions_design_instance_fkey FOREIGN KEY (design, instance) REFERENCES engine_mysql.instances(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED
);

COMMENT ON TABLE engine_mysql.group_replication_actions IS 'an action the instance takes as a group replication member at an event, as mysql.replication_group_member_actions keeps it (8.0 and later)';

COMMENT ON COLUMN engine_mysql.group_replication_actions.id IS 'a UUIDv7 made with its row';

COMMENT ON COLUMN engine_mysql.group_replication_actions.design IS 'the design';

COMMENT ON COLUMN engine_mysql.group_replication_actions.instance IS 'the member instance';

COMMENT ON COLUMN engine_mysql.group_replication_actions.name IS 'the action, as the server names it (mysql_disable_super_read_only_if_primary)';

COMMENT ON COLUMN engine_mysql.group_replication_actions.event IS 'the event it is taken at (AFTER_PRIMARY_ELECTION)';

COMMENT ON COLUMN engine_mysql.group_replication_actions.enabled IS 'true when it is taken';

COMMENT ON COLUMN engine_mysql.group_replication_actions.type IS 'its type as the server gives it (INTERNAL)';

COMMENT ON COLUMN engine_mysql.group_replication_actions.priority IS 'its order among the event''s actions, 1 to 100, the lower first';

COMMENT ON COLUMN engine_mysql.group_replication_actions.error_handling IS 'what a failure of it does: IGNORE, or CRITICAL (the member leaves the group)';

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON engine_mysql.group_replication_actions FOR EACH ROW EXECUTE FUNCTION cortex.log_row();

ALTER TABLE engine_mysql.group_replication_actions ENABLE ROW LEVEL SECURITY;

CREATE POLICY everyone ON engine_mysql.group_replication_actions TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

CREATE POLICY own_engine ON engine_mysql.group_replication_actions USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

GRANT SELECT ON TABLE engine_mysql.group_replication_actions TO cortex_service;
GRANT SELECT ON TABLE engine_mysql.group_replication_actions TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.group_replication_actions TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.group_replication_actions TO engine_mysql_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.group_replication_actions TO cortex_owner;

RESET ROLE;
