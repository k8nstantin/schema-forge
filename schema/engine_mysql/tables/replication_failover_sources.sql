-- engine_mysql.replication_failover_sources: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE engine_mysql_owner;

CREATE TABLE engine_mysql.replication_failover_sources (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    channel uuid NOT NULL,
    kind text NOT NULL,
    host text,
    port integer,
    network_namespace text DEFAULT ''::text NOT NULL,
    weight smallint,
    managed_name text DEFAULT ''::text NOT NULL,
    managed_type text,
    primary_weight smallint,
    secondary_weight smallint,
    CONSTRAINT replication_failover_sources_check CHECK (((kind <> 'source'::text) OR ((host IS NOT NULL) AND (port IS NOT NULL) AND (weight IS NOT NULL) AND (managed_type IS NULL) AND (primary_weight IS NULL) AND (secondary_weight IS NULL)))),
    CONSTRAINT replication_failover_sources_kind_check2 CHECK (((kind <> 'managed_group'::text) OR ((managed_name <> ''::text) AND (managed_type IS NOT NULL) AND (primary_weight IS NOT NULL) AND (secondary_weight IS NOT NULL) AND (host IS NULL) AND (port IS NULL) AND (weight IS NULL)))),
    CONSTRAINT replication_failover_sources_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT replication_failover_sources_kind_check CHECK ((kind = ANY (ARRAY['source'::text, 'managed_group'::text]))),
    CONSTRAINT replication_failover_sources_managed_type_check CHECK ((managed_type = 'GroupReplication'::text)),
    CONSTRAINT replication_failover_sources_port_check CHECK (((port >= 0) AND (port <= 65535))),
    CONSTRAINT replication_failover_sources_primary_weight_check CHECK (((primary_weight >= 1) AND (primary_weight <= 100))),
    CONSTRAINT replication_failover_sources_secondary_weight_check CHECK (((secondary_weight >= 1) AND (secondary_weight <= 100))),
    CONSTRAINT replication_failover_sources_weight_check CHECK (((weight >= 1) AND (weight <= 100))),
    CONSTRAINT replication_failover_sources_design_channel_kind_host_port__key UNIQUE NULLS NOT DISTINCT (design, channel, kind, host, port, network_namespace, managed_name),
    CONSTRAINT replication_failover_sources_design_id_key UNIQUE (design, id),
    CONSTRAINT replication_failover_sources_pkey PRIMARY KEY (id),
    CONSTRAINT replication_failover_sources_design_channel_fkey FOREIGN KEY (design, channel) REFERENCES engine_mysql.replication_channels(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT replication_failover_sources_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED
);

COMMENT ON TABLE engine_mysql.replication_failover_sources IS 'a source a channel may fail over to, or a managed group whose members it follows (mysql.replication_asynchronous_connection_failover and its _managed table, 8.0 and later)';

COMMENT ON COLUMN engine_mysql.replication_failover_sources.id IS 'a UUIDv7 made with its row';

COMMENT ON COLUMN engine_mysql.replication_failover_sources.design IS 'the design';

COMMENT ON COLUMN engine_mysql.replication_failover_sources.channel IS 'the channel that fails over';

COMMENT ON COLUMN engine_mysql.replication_failover_sources.kind IS 'source: one server (asynchronous_connection_failover_add_source); managed_group: a group (asynchronous_connection_failover_add_managed)';

COMMENT ON COLUMN engine_mysql.replication_failover_sources.host IS 'a source''s host; NULL for a managed group';

COMMENT ON COLUMN engine_mysql.replication_failover_sources.port IS 'a source''s port; NULL for a managed group';

COMMENT ON COLUMN engine_mysql.replication_failover_sources.network_namespace IS 'a source''s network namespace; empty for none';

COMMENT ON COLUMN engine_mysql.replication_failover_sources.weight IS 'a source''s weight, 1 to 100, the higher preferred; NULL for a managed group';

COMMENT ON COLUMN engine_mysql.replication_failover_sources.managed_name IS 'the managed group''s name (its group replication UUID); a source the server keeps for a managed group carries its name; empty for none';

COMMENT ON COLUMN engine_mysql.replication_failover_sources.managed_type IS 'a managed group''s type: GroupReplication; NULL for a source';

COMMENT ON COLUMN engine_mysql.replication_failover_sources.primary_weight IS 'a managed group''s weight for its primary (Primary_weight)';

COMMENT ON COLUMN engine_mysql.replication_failover_sources.secondary_weight IS 'a managed group''s weight for its secondaries (Secondary_weight)';

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON engine_mysql.replication_failover_sources FOR EACH ROW EXECUTE FUNCTION cortex.log_row();

ALTER TABLE engine_mysql.replication_failover_sources ENABLE ROW LEVEL SECURITY;

CREATE POLICY everyone ON engine_mysql.replication_failover_sources TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

CREATE POLICY own_engine ON engine_mysql.replication_failover_sources USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

GRANT SELECT ON TABLE engine_mysql.replication_failover_sources TO cortex_service;
GRANT SELECT ON TABLE engine_mysql.replication_failover_sources TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.replication_failover_sources TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.replication_failover_sources TO engine_mysql_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.replication_failover_sources TO cortex_owner;

RESET ROLE;
