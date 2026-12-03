-- engine_mysql's version 4: the design tables its catalog map (engines/mysql/catalog_map.toml) needs and version 3 lacked
-- (rule structures-first): the plugins installed on an instance, its settings, the column histograms of its tables, and
-- its replication (channels, filters, failover sources, the group's member actions). Each column is a column of MySQL's
-- own catalog on 5.7, 8.0, 8.4 or 9.7 (tools/knowledge/catalog_columns_report.py), NULL on a version without it. No
-- column holds a secret: a replication channel's password is never kept.

-- a plugin installed on the instance: an object of its own kind (mysql/plugin), named as installed
CREATE TABLE engine_mysql.plugins (
  id            UUID NOT NULL PRIMARY KEY,
  design        UUID NOT NULL REFERENCES cortex.designs (id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
  library       TEXT NOT NULL CHECK (length(library) >= 1),
  load_option   TEXT NOT NULL DEFAULT 'ON' CHECK (load_option IN ('ON', 'OFF', 'FORCE', 'FORCE_PLUS_PERMANENT')),
  installed_by  TEXT NOT NULL CHECK (installed_by IN ('install_plugin', 'plugin_load')),
  UNIQUE (design, id),
  FOREIGN KEY (design, id) REFERENCES cortex.objects (design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED
);
COMMENT ON TABLE engine_mysql.plugins IS 'a plugin installed on the instance (INSTALL PLUGIN, in mysql.plugin; or loaded at start with --plugin-load), named as installed; a plugin the build ships compiled in is knowledge (engine_mysql.k_plugins_at)';
COMMENT ON COLUMN engine_mysql.plugins.id IS 'its cortex object';
COMMENT ON COLUMN engine_mysql.plugins.design IS 'the design';
COMMENT ON COLUMN engine_mysql.plugins.library IS 'SONAME, the library file it is loaded from (mysql.plugin.dl)';
COMMENT ON COLUMN engine_mysql.plugins.load_option IS 'how the server loads it at start (INFORMATION_SCHEMA.PLUGINS.LOAD_OPTION): ON, OFF, FORCE or FORCE_PLUS_PERMANENT';
COMMENT ON COLUMN engine_mysql.plugins.installed_by IS 'install_plugin: INSTALL PLUGIN, kept in mysql.plugin; plugin_load: the --plugin-load or --plugin-load-add option';
-- each table registered as soon as it is made: the cortex checks every table of the namespace is registered
SELECT cortex.register_table('mysql', 'plugins', 'objects', 'a plugin installed on the instance');
SELECT cortex.register_object_kind('mysql', 'plugin', 'Plugin', false, 'plugins', NULL);

-- a setting the instance is configured with, one row per system variable not left at the build's default
CREATE TABLE engine_mysql.instance_settings (
  id           UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),
  design       UUID NOT NULL REFERENCES cortex.designs (id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
  instance     UUID NOT NULL,
  name         TEXT NOT NULL CHECK (name ~ '^[a-z][a-z0-9_]*(\.[a-z0-9_]+)?$'),
  value        TEXT,
  how          TEXT NOT NULL CHECK (how IN ('persist', 'persist_only', 'config_file', 'command_line', 'set_global')),
  config_path  TEXT CHECK (length(config_path) >= 1),
  attributes   JSONB NOT NULL DEFAULT '{}' CHECK (jsonb_typeof(attributes) = 'object'),
  UNIQUE (design, id),
  UNIQUE (design, instance, name) DEFERRABLE INITIALLY DEFERRED,
  CHECK ((how = 'config_file') = (config_path IS NOT NULL)),
  FOREIGN KEY (design, instance) REFERENCES engine_mysql.instances (design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED
);
COMMENT ON TABLE engine_mysql.instance_settings IS 'a system variable the instance is configured with, not left at its build''s default: its value and how it is set (SET PERSIST, SET PERSIST_ONLY, an option file, the command line, or SET GLOBAL until the next start)';
COMMENT ON COLUMN engine_mysql.instance_settings.id IS 'a UUIDv7 made with its row';
COMMENT ON COLUMN engine_mysql.instance_settings.design IS 'the design';
COMMENT ON COLUMN engine_mysql.instance_settings.instance IS 'the instance it is a setting of';
COMMENT ON COLUMN engine_mysql.instance_settings.name IS 'the variable, as the server names it (innodb_buffer_pool_size; a component''s with its prefix, validate_password.length)';
COMMENT ON COLUMN engine_mysql.instance_settings.value IS 'its value as the server gives it (persisted_variables.VARIABLE_VALUE, or the global value); NULL where the server gives NULL';
COMMENT ON COLUMN engine_mysql.instance_settings.how IS 'how it is set, from performance_schema.variables_info.VARIABLE_SOURCE: persist (PERSISTED, SET PERSIST), persist_only (SET PERSIST_ONLY, taking effect at the next start), config_file (EXPLICIT), command_line (COMMAND_LINE), set_global (DYNAMIC: SET GLOBAL, lost at the next start)';
COMMENT ON COLUMN engine_mysql.instance_settings.config_path IS 'the option file it is set in (variables_info.VARIABLE_PATH), exactly when it is set in one';
COMMENT ON COLUMN engine_mysql.instance_settings.attributes IS 'its attributes (performance_schema.global_variable_attributes, 9.7: SET GLOBAL ... with attributes), by name; empty where it has none';
SELECT cortex.register_table('mysql', 'instance_settings', NULL, 'a system variable the instance is configured with');

-- a column's histogram (ANALYZE TABLE ... UPDATE HISTOGRAM, 8.0 and later): how it is asked for, not its buckets
CREATE TABLE engine_mysql.histograms (
  id           UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),
  design       UUID NOT NULL REFERENCES cortex.designs (id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
  "column"     UUID NOT NULL,
  buckets      INTEGER NOT NULL CHECK (buckets BETWEEN 1 AND 1024),
  auto_update  BOOLEAN,
  UNIQUE (design, id),
  UNIQUE (design, "column") DEFERRABLE INITIALLY DEFERRED,
  FOREIGN KEY (design, "column") REFERENCES cortex.columns (design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED
);
COMMENT ON TABLE engine_mysql.histograms IS 'a column''s histogram as asked for (ANALYZE TABLE ... UPDATE HISTOGRAM ON column WITH n BUCKETS [AUTO UPDATE], 8.0 and later): the bucket count and how it is kept; its buckets are statistics of the data, never kept';
COMMENT ON COLUMN engine_mysql.histograms.id IS 'a UUIDv7 made with its row';
COMMENT ON COLUMN engine_mysql.histograms.design IS 'the design';
COMMENT ON COLUMN engine_mysql.histograms."column" IS 'the column it is of';
COMMENT ON COLUMN engine_mysql.histograms.buckets IS 'WITH n BUCKETS (the histogram''s number-of-buckets-specified)';
COMMENT ON COLUMN engine_mysql.histograms.auto_update IS 'AUTO UPDATE: true; MANUAL UPDATE: false (its auto-update, 8.4 and later); NULL before 8.4, which has neither';
SELECT cortex.register_table('mysql', 'histograms', NULL, 'a column''s histogram as asked for');

-- a replication channel of the instance (CHANGE REPLICATION SOURCE TO ... FOR CHANNEL): where it replicates from and how
CREATE TABLE engine_mysql.replication_channels (
  id                                      UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),
  design                                  UUID NOT NULL REFERENCES cortex.designs (id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
  instance                                UUID NOT NULL,
  channel_name                            TEXT NOT NULL DEFAULT '',
  host                                    TEXT,
  port                                    INTEGER CHECK (port BETWEEN 0 AND 65535),
  user_name                               TEXT,
  network_interface                       TEXT,
  network_namespace                       TEXT,
  auto_position                           BOOLEAN NOT NULL DEFAULT false,
  ssl_allowed                             TEXT CHECK (ssl_allowed IN ('YES', 'NO', 'IGNORED')),
  ssl_ca_file                             TEXT,
  ssl_ca_path                             TEXT,
  ssl_certificate                         TEXT,
  ssl_cipher                              TEXT,
  ssl_key                                 TEXT,
  ssl_verify_server_certificate           BOOLEAN,
  ssl_crl_file                            TEXT,
  ssl_crl_path                            TEXT,
  tls_version                             TEXT,
  tls_ciphersuites                        TEXT,
  public_key_path                         TEXT,
  get_public_key                          BOOLEAN,
  connection_retry_interval               INTEGER CHECK (connection_retry_interval >= 0),
  connection_retry_count                  BIGINT CHECK (connection_retry_count >= 0),
  heartbeat_interval                      NUMERIC(10, 3) CHECK (heartbeat_interval >= 0),
  compression_algorithms                  TEXT,
  zstd_compression_level                  INTEGER,
  source_connection_auto_failover         BOOLEAN,
  gtid_only                               BOOLEAN,
  desired_delay                           INTEGER CHECK (desired_delay >= 0),
  privilege_checks_user                   TEXT,
  require_row_format                      BOOLEAN,
  require_table_primary_key_check         TEXT CHECK (require_table_primary_key_check IN ('STREAM', 'ON', 'OFF', 'GENERATE')),
  assign_gtids_to_anonymous_transactions  TEXT CHECK (assign_gtids_to_anonymous_transactions ~ '^(OFF|LOCAL|[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})$'),
  UNIQUE (design, id),
  UNIQUE (design, instance, channel_name) DEFERRABLE INITIALLY DEFERRED,
  FOREIGN KEY (design, instance) REFERENCES engine_mysql.instances (design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED
);
COMMENT ON TABLE engine_mysql.replication_channels IS 'a replication channel of the instance (CHANGE REPLICATION SOURCE TO, CHANGE MASTER TO on 5.7, FOR CHANNEL): its source and how it connects and applies, as performance_schema.replication_connection_configuration and replication_applier_configuration give it; never its password';
COMMENT ON COLUMN engine_mysql.replication_channels.id IS 'a UUIDv7 made with its row';
COMMENT ON COLUMN engine_mysql.replication_channels.design IS 'the design';
COMMENT ON COLUMN engine_mysql.replication_channels.instance IS 'the instance that replicates';
COMMENT ON COLUMN engine_mysql.replication_channels.channel_name IS 'FOR CHANNEL; empty for the default channel';
COMMENT ON COLUMN engine_mysql.replication_channels.host IS 'SOURCE_HOST';
COMMENT ON COLUMN engine_mysql.replication_channels.port IS 'SOURCE_PORT';
COMMENT ON COLUMN engine_mysql.replication_channels.user_name IS 'SOURCE_USER; its SOURCE_PASSWORD is never kept';
COMMENT ON COLUMN engine_mysql.replication_channels.network_interface IS 'SOURCE_BIND';
COMMENT ON COLUMN engine_mysql.replication_channels.network_namespace IS 'NETWORK_NAMESPACE (8.0 and later)';
COMMENT ON COLUMN engine_mysql.replication_channels.auto_position IS 'SOURCE_AUTO_POSITION: GTID auto-positioning';
COMMENT ON COLUMN engine_mysql.replication_channels.ssl_allowed IS 'SOURCE_SSL: YES, NO, or IGNORED where the server has no SSL';
COMMENT ON COLUMN engine_mysql.replication_channels.ssl_ca_file IS 'SOURCE_SSL_CA';
COMMENT ON COLUMN engine_mysql.replication_channels.ssl_ca_path IS 'SOURCE_SSL_CAPATH';
COMMENT ON COLUMN engine_mysql.replication_channels.ssl_certificate IS 'SOURCE_SSL_CERT';
COMMENT ON COLUMN engine_mysql.replication_channels.ssl_cipher IS 'SOURCE_SSL_CIPHER';
COMMENT ON COLUMN engine_mysql.replication_channels.ssl_key IS 'SOURCE_SSL_KEY';
COMMENT ON COLUMN engine_mysql.replication_channels.ssl_verify_server_certificate IS 'SOURCE_SSL_VERIFY_SERVER_CERT';
COMMENT ON COLUMN engine_mysql.replication_channels.ssl_crl_file IS 'SOURCE_SSL_CRL';
COMMENT ON COLUMN engine_mysql.replication_channels.ssl_crl_path IS 'SOURCE_SSL_CRLPATH';
COMMENT ON COLUMN engine_mysql.replication_channels.tls_version IS 'SOURCE_TLS_VERSION';
COMMENT ON COLUMN engine_mysql.replication_channels.tls_ciphersuites IS 'SOURCE_TLS_CIPHERSUITES (8.0 and later)';
COMMENT ON COLUMN engine_mysql.replication_channels.public_key_path IS 'SOURCE_PUBLIC_KEY_PATH (8.0 and later)';
COMMENT ON COLUMN engine_mysql.replication_channels.get_public_key IS 'GET_SOURCE_PUBLIC_KEY (8.0 and later)';
COMMENT ON COLUMN engine_mysql.replication_channels.connection_retry_interval IS 'SOURCE_CONNECT_RETRY, in seconds';
COMMENT ON COLUMN engine_mysql.replication_channels.connection_retry_count IS 'SOURCE_RETRY_COUNT';
COMMENT ON COLUMN engine_mysql.replication_channels.heartbeat_interval IS 'SOURCE_HEARTBEAT_PERIOD, in seconds';
COMMENT ON COLUMN engine_mysql.replication_channels.compression_algorithms IS 'SOURCE_COMPRESSION_ALGORITHMS (8.0 and later)';
COMMENT ON COLUMN engine_mysql.replication_channels.zstd_compression_level IS 'SOURCE_ZSTD_COMPRESSION_LEVEL (8.0 and later)';
COMMENT ON COLUMN engine_mysql.replication_channels.source_connection_auto_failover IS 'SOURCE_CONNECTION_AUTO_FAILOVER (8.0 and later)';
COMMENT ON COLUMN engine_mysql.replication_channels.gtid_only IS 'GTID_ONLY (8.0 and later)';
COMMENT ON COLUMN engine_mysql.replication_channels.desired_delay IS 'SOURCE_DELAY, in seconds';
COMMENT ON COLUMN engine_mysql.replication_channels.privilege_checks_user IS 'PRIVILEGE_CHECKS_USER, the account the applier checks privileges as (8.0 and later)';
COMMENT ON COLUMN engine_mysql.replication_channels.require_row_format IS 'REQUIRE_ROW_FORMAT (8.0 and later)';
COMMENT ON COLUMN engine_mysql.replication_channels.require_table_primary_key_check IS 'REQUIRE_TABLE_PRIMARY_KEY_CHECK: STREAM, ON, OFF or GENERATE (8.0 and later)';
COMMENT ON COLUMN engine_mysql.replication_channels.assign_gtids_to_anonymous_transactions IS 'ASSIGN_GTIDS_TO_ANONYMOUS_TRANSACTIONS: OFF, LOCAL, or the UUID it assigns them (8.0 and later)';
SELECT cortex.register_table('mysql', 'replication_channels', NULL, 'a replication channel of the instance');

-- a replication filter (CHANGE REPLICATION FILTER, or a --replicate-* option): global, or a channel's
CREATE TABLE engine_mysql.replication_filters (
  id             UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),
  design         UUID NOT NULL REFERENCES cortex.designs (id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
  instance       UUID NOT NULL,
  channel        UUID,
  filter_name    TEXT NOT NULL CHECK (filter_name IN ('REPLICATE_DO_DB', 'REPLICATE_IGNORE_DB', 'REPLICATE_DO_TABLE', 'REPLICATE_IGNORE_TABLE',
                                                      'REPLICATE_WILD_DO_TABLE', 'REPLICATE_WILD_IGNORE_TABLE', 'REPLICATE_REWRITE_DB')),
  rule           TEXT NOT NULL,
  configured_by  TEXT NOT NULL CHECK (configured_by IN ('startup_options', 'change_replication_filter')),
  UNIQUE (design, id),
  UNIQUE NULLS NOT DISTINCT (design, instance, channel, filter_name),
  FOREIGN KEY (design, instance) REFERENCES engine_mysql.instances (design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
  FOREIGN KEY (design, channel) REFERENCES engine_mysql.replication_channels (design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED
);
COMMENT ON TABLE engine_mysql.replication_filters IS 'a replication filter of the instance, for every channel or one (performance_schema.replication_applier_global_filters and replication_applier_filters, 8.0 and later)';
COMMENT ON COLUMN engine_mysql.replication_filters.id IS 'a UUIDv7 made with its row';
COMMENT ON COLUMN engine_mysql.replication_filters.design IS 'the design';
COMMENT ON COLUMN engine_mysql.replication_filters.instance IS 'the instance it filters for';
COMMENT ON COLUMN engine_mysql.replication_filters.channel IS 'the channel it filters; NULL for a global filter, every channel''s';
COMMENT ON COLUMN engine_mysql.replication_filters.filter_name IS 'the filter (REPLICATE_DO_DB, REPLICATE_IGNORE_TABLE, REPLICATE_REWRITE_DB, ...)';
COMMENT ON COLUMN engine_mysql.replication_filters.rule IS 'its rule, exactly as the server gives it (FILTER_RULE)';
COMMENT ON COLUMN engine_mysql.replication_filters.configured_by IS 'startup_options: a --replicate-* option; change_replication_filter: the statement';
SELECT cortex.register_table('mysql', 'replication_filters', NULL, 'a replication filter of the instance');

-- a source a channel fails over to (asynchronous_connection_failover_add_source), or a managed group it follows
CREATE TABLE engine_mysql.replication_failover_sources (
  id                 UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),
  design             UUID NOT NULL REFERENCES cortex.designs (id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
  channel            UUID NOT NULL,
  kind               TEXT NOT NULL CHECK (kind IN ('source', 'managed_group')),
  host               TEXT,
  port               INTEGER CHECK (port BETWEEN 0 AND 65535),
  network_namespace  TEXT NOT NULL DEFAULT '',
  weight             SMALLINT CHECK (weight BETWEEN 1 AND 100),
  managed_name       TEXT NOT NULL DEFAULT '',
  managed_type       TEXT CHECK (managed_type IN ('GroupReplication')),
  primary_weight     SMALLINT CHECK (primary_weight BETWEEN 1 AND 100),
  secondary_weight   SMALLINT CHECK (secondary_weight BETWEEN 1 AND 100),
  UNIQUE (design, id),
  UNIQUE NULLS NOT DISTINCT (design, channel, kind, host, port, network_namespace, managed_name),
  CHECK (kind <> 'source' OR (host IS NOT NULL AND port IS NOT NULL AND weight IS NOT NULL AND managed_type IS NULL AND primary_weight IS NULL AND secondary_weight IS NULL)),
  CHECK (kind <> 'managed_group' OR (managed_name <> '' AND managed_type IS NOT NULL AND primary_weight IS NOT NULL AND secondary_weight IS NOT NULL
                                     AND host IS NULL AND port IS NULL AND weight IS NULL)),
  FOREIGN KEY (design, channel) REFERENCES engine_mysql.replication_channels (design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED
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
SELECT cortex.register_table('mysql', 'replication_failover_sources', NULL, 'a source or managed group a channel fails over to');

-- an action a group replication member takes at an event (group_replication_enable_member_action, 8.0 and later)
CREATE TABLE engine_mysql.group_replication_actions (
  id              UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),
  design          UUID NOT NULL REFERENCES cortex.designs (id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
  instance        UUID NOT NULL,
  name            TEXT NOT NULL CHECK (length(name) >= 1),
  event           TEXT NOT NULL CHECK (length(event) >= 1),
  enabled         BOOLEAN NOT NULL,
  type            TEXT NOT NULL CHECK (length(type) >= 1),
  priority        SMALLINT NOT NULL CHECK (priority BETWEEN 1 AND 100),
  error_handling  TEXT NOT NULL CHECK (error_handling IN ('IGNORE', 'CRITICAL')),
  UNIQUE (design, id),
  UNIQUE (design, instance, name, event) DEFERRABLE INITIALLY DEFERRED,
  FOREIGN KEY (design, instance) REFERENCES engine_mysql.instances (design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED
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

SELECT cortex.register_table('mysql', 'group_replication_actions', NULL, 'an action a group replication member takes');

SELECT cortex.fit_plugin('mysql');
