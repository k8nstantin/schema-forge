-- The cortex's version 9: what the locked screens need of the cortex (rule structures-first; ui/screen_map.toml): the
-- layers an extract pulls (screens 2, 14) and what the size and activity layers hold (screens 4, 5, 8, 14), every
-- statement it sends with the server's answer (screen 3), the grants an
-- account holds as read at a test (screens 12, 17), every change applied live on a server with the statements it ran
-- and the definition kept before it (screens 16, 17, 19), and a plugin's migration removing a table it dropped (ui's
-- old design gone, ui migration 2). Every engine's alike: nothing here names an engine.

-- what an extract learns besides the definitions, which it always reads
ALTER TABLE cortex.read_scopes ADD COLUMN layers TEXT[] NOT NULL DEFAULT '{definitions}'
  CHECK (layers <@ ARRAY['definitions', 'size', 'activity', 'snapshot'] AND 'definitions' = ANY (layers));
COMMENT ON COLUMN cortex.read_scopes.layers IS 'what the extract learns: definitions always; size (rows and bytes as the server estimates them), activity (reads and writes since the server started), snapshot (kept so the next extract can draw what grew)';

-- every statement an extract sends, in order, with the server's answer
CREATE TABLE cortex.source_read_statements (
  id             UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),
  design         UUID NOT NULL REFERENCES cortex.designs (id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
  read           UUID NOT NULL,
  step           UUID NOT NULL,
  position       INTEGER NOT NULL CHECK (position >= 1),
  statement      TEXT NOT NULL CHECK (length(statement) >= 1),
  outcome        TEXT NOT NULL CHECK (outcome IN ('answered', 'refused', 'lost')),
  rows_returned  BIGINT CHECK (rows_returned >= 0),
  errno          INTEGER,
  sqlstate       TEXT CHECK (sqlstate ~ '^[0-9A-Z]{5}$'),
  message        TEXT CHECK (length(message) >= 1),
  sent_at        TIMESTAMPTZ NOT NULL DEFAULT now(),
  answered_at    TIMESTAMPTZ,
  UNIQUE (design, id),
  UNIQUE (read, position),
  CHECK ((outcome = 'refused') = (errno IS NOT NULL AND message IS NOT NULL)),
  CHECK ((errno IS NULL) = (sqlstate IS NULL)),
  CHECK (outcome <> 'answered' OR rows_returned IS NOT NULL),
  FOREIGN KEY (design, read) REFERENCES cortex.source_reads (design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
  FOREIGN KEY (design, step) REFERENCES cortex.source_read_steps (design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED
);
COMMENT ON TABLE cortex.source_read_statements IS 'every statement an extract sends, in order, exactly as sent, with the server''s answer: the rows it returned, or its refusal in the server''s own words, or the connection lost; what the extract screen''s terminal types';
COMMENT ON COLUMN cortex.source_read_statements.id IS 'a UUIDv7 made with its row';
COMMENT ON COLUMN cortex.source_read_statements.design IS 'the design the extract fills';
COMMENT ON COLUMN cortex.source_read_statements.read IS 'the extract';
COMMENT ON COLUMN cortex.source_read_statements.step IS 'the step it was sent in';
COMMENT ON COLUMN cortex.source_read_statements.position IS 'its place among the extract''s statements: 1 first';
COMMENT ON COLUMN cortex.source_read_statements.statement IS 'the statement, exactly as sent';
COMMENT ON COLUMN cortex.source_read_statements.outcome IS 'answered; refused, with the server''s error; lost: the connection dropped';
COMMENT ON COLUMN cortex.source_read_statements.rows_returned IS 'how many rows it returned, when answered';
COMMENT ON COLUMN cortex.source_read_statements.errno IS 'the server''s error number when refused or lost';
COMMENT ON COLUMN cortex.source_read_statements.sqlstate IS 'its SQLSTATE';
COMMENT ON COLUMN cortex.source_read_statements.message IS 'the server''s message, exactly as it gave it';
COMMENT ON COLUMN cortex.source_read_statements.sent_at IS 'when it was sent';
COMMENT ON COLUMN cortex.source_read_statements.answered_at IS 'when the answer came; NULL while it runs';

-- the grants an account holds, as the rights step read them at a test
CREATE TABLE cortex.connection_test_rights (
  id        UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),
  test      UUID NOT NULL REFERENCES cortex.connection_tests (id) ON DELETE CASCADE,
  position  INTEGER NOT NULL CHECK (position >= 1),
  "grant"   TEXT NOT NULL CHECK (length("grant") >= 1),
  UNIQUE (test, position)
);
COMMENT ON TABLE cortex.connection_test_rights IS 'the grants the connection''s account holds, as the rights step of a test read them (SHOW GRANTS for MySQL), one statement each, never a secret';
COMMENT ON COLUMN cortex.connection_test_rights.id IS 'a UUIDv7 made with its row';
COMMENT ON COLUMN cortex.connection_test_rights.test IS 'the test that read it';
COMMENT ON COLUMN cortex.connection_test_rights.position IS 'its place, as the server listed it';
COMMENT ON COLUMN cortex.connection_test_rights."grant" IS 'the grant, exactly as the server wrote it (GRANT SELECT, SHOW VIEW ON `shop`.* TO `reporter`@`%`)';

-- a change applied live on the server a design was opened from (super mode), and every statement it ran
CREATE TABLE cortex.live_changes (
  id          UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),
  design      UUID NOT NULL REFERENCES cortex.designs (id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
  connection  UUID NOT NULL REFERENCES cortex.workspace_connections (id) ON DELETE RESTRICT,
  object      UUID,
  object_name TEXT NOT NULL CHECK (length(object_name) >= 1),
  what        TEXT NOT NULL CHECK (what IN ('create', 'change', 'alter', 'drop', 'owner', 'setting')),
  method      TEXT CHECK (method IN ('alter', 'recreate', 'runtime', 'persist', 'persist_only', 'config_file')),
  typed       TEXT CHECK (typed IN ('change', 'drop')),
  script      TEXT NOT NULL CHECK (length(script) >= 1),
  before      TEXT,
  outcome     TEXT NOT NULL DEFAULT 'running' CHECK (outcome IN ('running', 'applied', 'refused', 'lost')),
  errno       INTEGER,
  sqlstate    TEXT CHECK (sqlstate ~ '^[0-9A-Z]{5}$'),
  message     TEXT CHECK (length(message) >= 1),
  turn        UUID REFERENCES cortex.turns (id),
  started_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  ended_at    TIMESTAMPTZ,
  UNIQUE (design, id),
  CHECK ((outcome = 'running') = (ended_at IS NULL)),
  CHECK ((outcome = 'refused') = (errno IS NOT NULL AND message IS NOT NULL)),
  CHECK ((errno IS NULL) = (sqlstate IS NULL)),
  -- each written so a NULL cannot pass it: the word typed is required of a change, an alter and a drop, refused
  -- elsewhere; a setting's method is one of the four, any other change's method is not
  CHECK (what NOT IN ('change', 'alter') OR typed IS NOT DISTINCT FROM 'change'),
  CHECK (what <> 'drop' OR typed IS NOT DISTINCT FROM 'drop'),
  CHECK (what IN ('change', 'alter', 'drop') OR typed IS NULL),
  CHECK (what <> 'setting' OR method IS NOT DISTINCT FROM 'runtime' OR method IS NOT DISTINCT FROM 'persist'
         OR method IS NOT DISTINCT FROM 'persist_only' OR method IS NOT DISTINCT FROM 'config_file'),
  CHECK (what = 'setting' OR method IS NULL OR method IN ('alter', 'recreate')),
  FOREIGN KEY (design, object) REFERENCES cortex.objects (design, id) ON DELETE SET NULL (object) DEFERRABLE INITIALLY DEFERRED
);
COMMENT ON TABLE cortex.live_changes IS 'a change applied live on the server a design was opened from (super mode): what and how, the word typed to allow it, the script, the definition kept before anything ran so it can be put back, and how it ended in the server''s own words';
COMMENT ON COLUMN cortex.live_changes.id IS 'a UUIDv7 made with its row';
COMMENT ON COLUMN cortex.live_changes.design IS 'the design it was made from';
COMMENT ON COLUMN cortex.live_changes.connection IS 'the server it ran on: the connection the design was opened from';
COMMENT ON COLUMN cortex.live_changes.object IS 'the object changed; NULL for a setting, or once the object has gone from the design';
COMMENT ON COLUMN cortex.live_changes.object_name IS 'what was changed, by its name on the server (shop.place_order; a variable''s name for a setting)';
COMMENT ON COLUMN cortex.live_changes.what IS 'create, change (a routine, a view, an event), alter (a table), drop, owner (who it runs as or belongs to: MySQL''s DEFINER, PostgreSQL''s OWNER), or setting (a server setting)';
COMMENT ON COLUMN cortex.live_changes.method IS 'how, in every engine''s words alike: alter in place, or drop and recreate; for a setting runtime (lost at the next start: MySQL SET GLOBAL), persist (now and kept: MySQL SET PERSIST, PostgreSQL ALTER SYSTEM and a reload), persist_only (kept for the next start: MySQL SET PERSIST_ONLY, PostgreSQL ALTER SYSTEM of a setting read at start), config_file (the option file, then a restart)';
COMMENT ON COLUMN cortex.live_changes.typed IS 'the word typed to allow it: change for a change or an alter, drop for a drop; NULL where none is asked';
COMMENT ON COLUMN cortex.live_changes.script IS 'the whole script, exactly as run';
COMMENT ON COLUMN cortex.live_changes.before IS 'the definition kept before anything ran (SHOW CREATE), so the change can be put back with its own script; NULL where there was none';
COMMENT ON COLUMN cortex.live_changes.outcome IS 'running; applied; refused, with the server''s error; lost: the connection dropped part way';
COMMENT ON COLUMN cortex.live_changes.errno IS 'the server''s error number when refused or lost';
COMMENT ON COLUMN cortex.live_changes.sqlstate IS 'its SQLSTATE';
COMMENT ON COLUMN cortex.live_changes.message IS 'the server''s message, exactly as it gave it';
COMMENT ON COLUMN cortex.live_changes.turn IS 'the design''s turn that recorded the change in the design; NULL where the design was not changed';
COMMENT ON COLUMN cortex.live_changes.started_at IS 'when it started';
COMMENT ON COLUMN cortex.live_changes.ended_at IS 'when it ended; NULL while it runs';

CREATE TABLE cortex.live_change_statements (
  id          UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),
  design      UUID NOT NULL REFERENCES cortex.designs (id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
  change      UUID NOT NULL,
  position    INTEGER NOT NULL CHECK (position >= 1),
  statement   TEXT NOT NULL CHECK (length(statement) >= 1),
  outcome     TEXT NOT NULL CHECK (outcome IN ('answered', 'refused', 'lost')),
  errno       INTEGER,
  sqlstate    TEXT CHECK (sqlstate ~ '^[0-9A-Z]{5}$'),
  message     TEXT CHECK (length(message) >= 1),
  sent_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (design, id),
  UNIQUE (change, position),
  CHECK ((outcome = 'refused') = (errno IS NOT NULL AND message IS NOT NULL)),
  CHECK ((errno IS NULL) = (sqlstate IS NULL)),
  FOREIGN KEY (design, change) REFERENCES cortex.live_changes (design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED
);
COMMENT ON TABLE cortex.live_change_statements IS 'every statement a live change ran, in order, exactly as sent, with the server''s answer; the run log super mode shows';
COMMENT ON COLUMN cortex.live_change_statements.id IS 'a UUIDv7 made with its row';
COMMENT ON COLUMN cortex.live_change_statements.design IS 'the design';
COMMENT ON COLUMN cortex.live_change_statements.change IS 'the live change';
COMMENT ON COLUMN cortex.live_change_statements.position IS 'its place in the script: 1 first';
COMMENT ON COLUMN cortex.live_change_statements.statement IS 'the statement, exactly as sent';
COMMENT ON COLUMN cortex.live_change_statements.outcome IS 'answered; refused, with the server''s error; lost';
COMMENT ON COLUMN cortex.live_change_statements.errno IS 'the server''s error number when refused or lost';
COMMENT ON COLUMN cortex.live_change_statements.sqlstate IS 'its SQLSTATE';
COMMENT ON COLUMN cortex.live_change_statements.message IS 'the server''s message, exactly as it gave it';
COMMENT ON COLUMN cortex.live_change_statements.sent_at IS 'when it was sent';

-- the size and activity layers an extract pulls (screens 4, 5, 8, 14): every engine's, in its own words (MySQL's
-- information_schema.TABLES and performance_schema; PostgreSQL's pg_class sizes, pg_stat_user_tables and
-- pg_stat_statements), one row per object, index or statement per extract, so two extracts draw what grew
CREATE TABLE cortex.object_sizes (
  id             UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),
  design         UUID NOT NULL REFERENCES cortex.designs (id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
  read           UUID NOT NULL,
  object         UUID NOT NULL,
  rows_estimate  BIGINT CHECK (rows_estimate >= 0),
  data_bytes     BIGINT CHECK (data_bytes >= 0),
  index_bytes    BIGINT CHECK (index_bytes >= 0),
  as_of          TIMESTAMPTZ,
  UNIQUE (design, id),
  UNIQUE (read, object),
  FOREIGN KEY (design, read) REFERENCES cortex.source_reads (design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
  FOREIGN KEY (design, object) REFERENCES cortex.objects (design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED
);
COMMENT ON TABLE cortex.object_sizes IS 'an object''s size as the server estimated it at an extract (the size layer): rows and bytes, with the age of the estimate; never counted, never analysed';
COMMENT ON COLUMN cortex.object_sizes.id IS 'a UUIDv7 made with its row';
COMMENT ON COLUMN cortex.object_sizes.design IS 'the design';
COMMENT ON COLUMN cortex.object_sizes.read IS 'the extract that read it';
COMMENT ON COLUMN cortex.object_sizes.object IS 'the object (a table, a partitioned table)';
COMMENT ON COLUMN cortex.object_sizes.rows_estimate IS 'its rows as the server estimates them; NULL where the server gives none';
COMMENT ON COLUMN cortex.object_sizes.data_bytes IS 'its data''s bytes as the server gives them';
COMMENT ON COLUMN cortex.object_sizes.index_bytes IS 'its indexes'' bytes as the server gives them';
COMMENT ON COLUMN cortex.object_sizes.as_of IS 'when the server last updated the estimate; NULL where it does not say';

CREATE TABLE cortex.object_activity (
  id          UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),
  design      UUID NOT NULL REFERENCES cortex.designs (id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
  read        UUID NOT NULL,
  object      UUID NOT NULL,
  reads       BIGINT CHECK (reads >= 0),
  inserts     BIGINT CHECK (inserts >= 0),
  updates     BIGINT CHECK (updates >= 0),
  deletes     BIGINT CHECK (deletes >= 0),
  executions  BIGINT CHECK (executions >= 0),
  since       TIMESTAMPTZ,
  UNIQUE (design, id),
  UNIQUE (read, object),
  FOREIGN KEY (design, read) REFERENCES cortex.source_reads (design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
  FOREIGN KEY (design, object) REFERENCES cortex.objects (design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED
);
COMMENT ON TABLE cortex.object_activity IS 'what an object did since the server''s counters started, read at an extract (the activity layer): a table''s reads and writes, a routine''s executions';
COMMENT ON COLUMN cortex.object_activity.id IS 'a UUIDv7 made with its row';
COMMENT ON COLUMN cortex.object_activity.design IS 'the design';
COMMENT ON COLUMN cortex.object_activity.read IS 'the extract that read it';
COMMENT ON COLUMN cortex.object_activity.object IS 'the object';
COMMENT ON COLUMN cortex.object_activity.reads IS 'rows or reads, as the server counts them, for a table; NULL otherwise';
COMMENT ON COLUMN cortex.object_activity.inserts IS 'rows inserted, for a table';
COMMENT ON COLUMN cortex.object_activity.updates IS 'rows updated, for a table';
COMMENT ON COLUMN cortex.object_activity.deletes IS 'rows deleted, for a table';
COMMENT ON COLUMN cortex.object_activity.executions IS 'times run, for a routine, a trigger or an event';
COMMENT ON COLUMN cortex.object_activity.since IS 'since when the server counted: its start, or its last reset';

CREATE TABLE cortex.index_activity (
  id      UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),
  design  UUID NOT NULL REFERENCES cortex.designs (id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
  read    UUID NOT NULL,
  index   UUID NOT NULL,
  reads   BIGINT NOT NULL CHECK (reads >= 0),
  since   TIMESTAMPTZ,
  UNIQUE (design, id),
  UNIQUE (read, index),
  FOREIGN KEY (design, read) REFERENCES cortex.source_reads (design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
  FOREIGN KEY (design, index) REFERENCES cortex.indexes (design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED
);
COMMENT ON TABLE cortex.index_activity IS 'how often an index was read since the server''s counters started, read at an extract (the activity layer): an index not read is a candidate to look at, never to drop on that alone';
COMMENT ON COLUMN cortex.index_activity.id IS 'a UUIDv7 made with its row';
COMMENT ON COLUMN cortex.index_activity.design IS 'the design';
COMMENT ON COLUMN cortex.index_activity.read IS 'the extract that read it';
COMMENT ON COLUMN cortex.index_activity.index IS 'the index';
COMMENT ON COLUMN cortex.index_activity.reads IS 'how many times it was read';
COMMENT ON COLUMN cortex.index_activity.since IS 'since when the server counted';

CREATE TABLE cortex.statement_digests (
  id             UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),
  design         UUID NOT NULL REFERENCES cortex.designs (id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
  read           UUID NOT NULL,
  object         UUID,
  digest         TEXT NOT NULL CHECK (length(digest) >= 1),
  statement      TEXT NOT NULL CHECK (length(statement) >= 1),
  executions     BIGINT NOT NULL CHECK (executions >= 0),
  rows_examined  BIGINT CHECK (rows_examined >= 0),
  rows_returned  BIGINT CHECK (rows_returned >= 0),
  total_time_us  BIGINT CHECK (total_time_us >= 0),
  since          TIMESTAMPTZ,
  UNIQUE (design, id),
  UNIQUE NULLS NOT DISTINCT (read, object, digest),
  FOREIGN KEY (design, read) REFERENCES cortex.source_reads (design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
  FOREIGN KEY (design, object) REFERENCES cortex.objects (design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED
);
COMMENT ON TABLE cortex.statement_digests IS 'a statement shape the server counted since its counters started, read at an extract (the activity layer), with the routine that ran it where the server says: how often, rows examined against rows returned, the time it took';
COMMENT ON COLUMN cortex.statement_digests.id IS 'a UUIDv7 made with its row';
COMMENT ON COLUMN cortex.statement_digests.design IS 'the design';
COMMENT ON COLUMN cortex.statement_digests.read IS 'the extract that read it';
COMMENT ON COLUMN cortex.statement_digests.object IS 'the routine, trigger or event that ran it; NULL when the server does not say';
COMMENT ON COLUMN cortex.statement_digests.digest IS 'the server''s digest of the statement (MySQL''s DIGEST, PostgreSQL''s queryid)';
COMMENT ON COLUMN cortex.statement_digests.statement IS 'the statement''s shape, as the server gives it';
COMMENT ON COLUMN cortex.statement_digests.executions IS 'times run';
COMMENT ON COLUMN cortex.statement_digests.rows_examined IS 'rows examined in all, where the server counts them';
COMMENT ON COLUMN cortex.statement_digests.rows_returned IS 'rows returned in all';
COMMENT ON COLUMN cortex.statement_digests.total_time_us IS 'time taken in all, in microseconds';
COMMENT ON COLUMN cortex.statement_digests.since IS 'since when the server counted';

-- a setting an instance is configured with (screens 18, 19): every engine has them (MySQL's system variables,
-- PostgreSQL's settings), in neutral words; what each engine says of them as a build is its own knowledge (k_ tables)
CREATE TABLE cortex.instance_settings (
  id           UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),
  design       UUID NOT NULL REFERENCES cortex.designs (id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
  instance     UUID NOT NULL,
  name         TEXT NOT NULL CHECK (length(name) >= 1),
  value        TEXT,
  how          TEXT NOT NULL CHECK (how IN ('runtime', 'persist', 'persist_only', 'config_file', 'command_line')),
  config_path  TEXT CHECK (length(config_path) >= 1),
  attributes   JSONB NOT NULL DEFAULT '{}' CHECK (jsonb_typeof(attributes) = 'object'),
  UNIQUE (design, id),
  UNIQUE (design, instance, name) DEFERRABLE INITIALLY DEFERRED,
  CHECK ((how = 'config_file') = (config_path IS NOT NULL)),
  FOREIGN KEY (design, instance) REFERENCES cortex.namespaces (design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED
);
COMMENT ON TABLE cortex.instance_settings IS 'a setting an instance is configured with, not left at its build''s default, in every engine''s words alike: its value and how it is set';
COMMENT ON COLUMN cortex.instance_settings.id IS 'a UUIDv7 made with its row';
COMMENT ON COLUMN cortex.instance_settings.design IS 'the design';
COMMENT ON COLUMN cortex.instance_settings.instance IS 'the instance: the design''s top namespace, the server';
COMMENT ON COLUMN cortex.instance_settings.name IS 'the setting, as the engine names it (innodb_buffer_pool_size, validate_password.length; shared_buffers)';
COMMENT ON COLUMN cortex.instance_settings.value IS 'its value as the server gives it; NULL where the server gives NULL';
COMMENT ON COLUMN cortex.instance_settings.how IS 'how it is set: runtime (lost at the next start: MySQL SET GLOBAL), persist (kept and in effect: MySQL SET PERSIST, PostgreSQL ALTER SYSTEM and a reload), persist_only (kept for the next start: MySQL SET PERSIST_ONLY, PostgreSQL ALTER SYSTEM of a setting read at start), config_file (an option file: MySQL''s my.cnf, PostgreSQL''s postgresql.conf), command_line';
COMMENT ON COLUMN cortex.instance_settings.config_path IS 'the option file it is set in, exactly when it is set in one';
COMMENT ON COLUMN cortex.instance_settings.attributes IS 'what else the engine says of it, by name (MySQL 9.7''s variable attributes); empty where nothing';

-- fenced as the design's other tables are; read by the cortex's accounts, written by the app's
SELECT cortex.fence('cortex', ARRAY['source_read_statements', 'live_changes', 'live_change_statements', 'object_sizes', 'object_activity', 'index_activity',
                                    'statement_digests', 'instance_settings']);
REVOKE ALL ON cortex.source_read_statements, cortex.connection_test_rights, cortex.live_changes, cortex.live_change_statements,
  cortex.object_sizes, cortex.object_activity, cortex.index_activity, cortex.statement_digests, cortex.instance_settings FROM PUBLIC;
GRANT SELECT ON cortex.source_read_statements, cortex.connection_test_rights, cortex.live_changes, cortex.live_change_statements,
  cortex.object_sizes, cortex.object_activity, cortex.index_activity, cortex.statement_digests, cortex.instance_settings TO cortex_service, cortex_agent, cortex_reader;
GRANT INSERT ON cortex.source_read_statements, cortex.connection_test_rights, cortex.live_changes, cortex.live_change_statements,
  cortex.object_sizes, cortex.object_activity, cortex.index_activity, cortex.statement_digests TO cortex_service;
-- a design's settings are part of its model: logged and undone with it, written as the model is (by the app and the
-- agent in a turn, and by an engine's account, fenced to its engine's designs, when it reads them from a server; read
-- by a feature's); the run records above (statements, rights, live changes, sizes, activity) are records, never logged
SELECT cortex.attach_history('cortex', ARRAY['instance_settings']);
GRANT INSERT, UPDATE, DELETE ON cortex.instance_settings TO cortex_service, cortex_agent;
GRANT UPDATE (outcome, rows_returned, errno, sqlstate, message, answered_at) ON cortex.source_read_statements TO cortex_service;
GRANT UPDATE (outcome, errno, sqlstate, message, turn, ended_at) ON cortex.live_changes TO cortex_service;

-- step 4: as version 7, the model now holding an instance's settings, and the fence over the new design tables
CREATE OR REPLACE FUNCTION cortex.plug_in(plugin text) RETURNS void LANGUAGE plpgsql SET search_path = pg_catalog, cortex AS $$
DECLARE
  p     cortex.plugins;
  model text[] := ARRAY['namespaces', 'objects', 'columns', 'indexes', 'index_parts', 'constraints', 'constraint_columns', 'dependencies', 'instance_settings'];
  design_tables text[] := ARRAY['designs', 'branches', 'turns', 'operations', 'row_changes', 'locked_versions',
                                'namespaces', 'objects', 'columns', 'indexes', 'index_parts', 'constraints', 'constraint_columns', 'dependencies', 'instance_settings',
                                'workspace_design_connections', 'source_reads', 'source_read_steps', 'source_read_counts', 'source_read_statements',
                                'live_changes', 'live_change_statements', 'object_sizes', 'object_activity', 'index_activity', 'statement_digests'];
BEGIN
  SELECT * INTO STRICT p FROM cortex.plugins WHERE id = plugin;
  IF p.kind = 'core' THEN
    EXECUTE 'REVOKE ALL ON SCHEMA cortex FROM PUBLIC';
    EXECUTE 'GRANT USAGE ON SCHEMA cortex TO cortex_service, cortex_agent, cortex_reader';
    EXECUTE 'REVOKE ALL ON ALL TABLES IN SCHEMA cortex FROM PUBLIC';
    EXECUTE 'GRANT SELECT ON ALL TABLES IN SCHEMA cortex TO cortex_service, cortex_agent, cortex_reader';
    EXECUTE 'GRANT INSERT, UPDATE, DELETE ON cortex.designs, cortex.branches TO cortex_service';
    EXECUTE 'GRANT INSERT ON cortex.locked_versions TO cortex_service';
    EXECUTE 'GRANT INSERT, UPDATE ON cortex.turns TO cortex_service, cortex_agent';
    EXECUTE 'GRANT INSERT ON cortex.operations TO cortex_service, cortex_agent';
    EXECUTE 'GRANT INSERT, UPDATE, DELETE ON ' || (SELECT string_agg('cortex.' || m, ', ') FROM unnest(model) m) || ' TO cortex_service, cortex_agent';
    PERFORM cortex.attach_history('cortex', model);
    PERFORM cortex.fence('cortex', design_tables);
    EXECUTE 'REVOKE ALL ON ALL FUNCTIONS IN SCHEMA cortex FROM PUBLIC';
    EXECUTE 'GRANT EXECUTE ON FUNCTION cortex.undo(uuid) TO cortex_service, cortex_agent';
    EXECUTE 'GRANT EXECUTE ON FUNCTION cortex.designs_of(name) TO cortex_service, cortex_agent, cortex_reader';
    EXECUTE 'GRANT EXECUTE ON FUNCTION cortex.engines_of(name) TO cortex_service, cortex_agent, cortex_reader';
    RETURN;
  END IF;
  PERFORM cortex.check_plugin(plugin);
  EXECUTE format('GRANT USAGE ON SCHEMA cortex TO %I', p.account);
  EXECUTE format('GRANT SELECT ON cortex.engines, cortex.engine_versions, cortex.engine_flavors, cortex.object_kinds, cortex.designs TO %I', p.account);
  EXECUTE format('GRANT SELECT, INSERT ON cortex.operations TO %I', p.account);
  IF p.kind = 'feature' THEN
    EXECUTE 'GRANT SELECT ON ' || (SELECT string_agg('cortex.' || m, ', ') FROM unnest(model) m) || format(' TO %I', p.account);
  ELSE
    EXECUTE 'GRANT SELECT, INSERT, UPDATE, DELETE ON ' || (SELECT string_agg('cortex.' || m, ', ') FROM unnest(model) m) || format(' TO %I', p.account);
    EXECUTE format('GRANT SELECT, INSERT, DELETE ON cortex.workspace_connections TO %I', p.account);
    EXECUTE format('GRANT UPDATE (name, comment) ON cortex.workspace_connections TO %I', p.account);
  END IF;
  EXECUTE format('GRANT EXECUTE ON FUNCTION cortex.designs_of(name) TO %I', p.account);
  EXECUTE format('GRANT EXECUTE ON FUNCTION cortex.engines_of(name) TO %I', p.account);
  PERFORM cortex.open_globals(plugin);
END $$;
COMMENT ON FUNCTION cortex.plug_in(plugin text) IS 'the cortex''s side of plugging in: the cortex''s own grants, history and fence; or a plugin''s tables checked and its service account given its rights on the cortex (a feature''s: the model, an instance''s settings among it, read, never written; an engine''s: the model written, fenced to its engine''s designs, and its own engine''s connections) and every other plugin''s global tables to read';

-- a plugin's migration removes a table it dropped from its plugs
CREATE FUNCTION cortex.unregister_table(plugin text, name text) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, cortex AS $$
DECLARE
  p cortex.plugins;
BEGIN
  SELECT * INTO STRICT p FROM cortex.plugins WHERE id = unregister_table.plugin;
  IF current_setting('role') IS DISTINCT FROM p.owner THEN
    RAISE EXCEPTION 'unregister_table %: run it as %, the owner of %', plugin, p.owner, p.namespace USING ERRCODE = 'insufficient_privilege';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_class c WHERE c.relnamespace = p.namespace::regnamespace AND c.relname = unregister_table.name AND c.relkind = 'r') THEN
    RAISE EXCEPTION 'unregister_table %: drop %.% first', plugin, p.namespace, name USING ERRCODE = 'object_in_use';
  END IF;
  DELETE FROM cortex.plugin_tables pt WHERE pt.plugin = p.id AND pt.name = unregister_table.name;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'unregister_table %: % is not a registered table of %', plugin, name, plugin USING ERRCODE = 'undefined_table';
  END IF;
END $$;
COMMENT ON FUNCTION cortex.unregister_table(text, text) IS 'removes a table a plugin''s migration dropped from cortex.plugin_tables: refused unless run as the plugin''s owner, after the table is gone';
REVOKE ALL ON FUNCTION cortex.unregister_table(text, text) FROM PUBLIC;

-- step 2: as version 8, and the reads and tests an engine's layers and rights reference, and unregister_table
CREATE OR REPLACE FUNCTION cortex.open_to(plugin text) RETURNS void LANGUAGE plpgsql SET search_path = pg_catalog, cortex AS $$
DECLARE
  p cortex.plugins;
BEGIN
  SELECT * INTO STRICT p FROM cortex.plugins WHERE id = plugin;
  EXECUTE format('GRANT USAGE ON SCHEMA cortex TO %I', p.namespace || '_owner');
  EXECUTE format('GRANT SELECT ON cortex.plugins, cortex.plugin_tables TO %I', p.namespace || '_owner');
  EXECUTE format('GRANT REFERENCES ON cortex.designs, cortex.namespaces, cortex.objects, cortex.columns, cortex.indexes, cortex.index_parts, cortex.constraints, cortex.constraint_columns TO %I',
                 p.namespace || '_owner');
  EXECUTE format('GRANT REFERENCES ON cortex.workspace_connections, cortex.source_reads, cortex.connection_tests TO %I', p.namespace || '_owner');
  EXECUTE format('GRANT REFERENCES ON cortex.engines, cortex.engine_versions, cortex.engine_flavors, cortex.object_kinds TO %I', p.namespace || '_owner');
  EXECUTE format('GRANT EXECUTE ON FUNCTION cortex.log_row(), cortex.designs_of(name), cortex.attach_history(text, text[]), cortex.fence(text, text[]), cortex.fit_plugin(text) TO %I',
                 p.namespace || '_owner');
  EXECUTE format('GRANT EXECUTE ON FUNCTION cortex.register_table(text, text, text, text), cortex.register_object_kind(text, text, text, boolean, text, text), cortex.unregister_table(text, text) TO %I',
                 p.namespace || '_owner');
  EXECUTE format('GRANT EXECUTE ON FUNCTION cortex.register_global_table(text, text, text), cortex.share_globals(text) TO %I', p.namespace || '_owner');
  PERFORM cortex.open_globals(plugin);
END $$;
COMMENT ON FUNCTION cortex.open_to(text) IS 'what a plugin''s owner needs of the cortex to build on it: to see it, to reference the tables its own extend (a workspace''s connection, an extract, a connection''s test, the engines'' declarations and every other plugin''s global table among them), and to register or remove a table or register a kind of object its migration adds';

-- the plugins already plugged in, in a fresh install's order (features, then engines, each by id)
DO $$
DECLARE
  p cortex.plugins;
BEGIN
  FOR p IN SELECT * FROM cortex.plugins WHERE kind <> 'core' ORDER BY CASE kind WHEN 'feature' THEN 0 ELSE 1 END, id LOOP
    EXECUTE format('GRANT REFERENCES ON cortex.source_reads, cortex.connection_tests TO %I', p.namespace || '_owner');
    EXECUTE format('GRANT EXECUTE ON FUNCTION cortex.unregister_table(text, text) TO %I', p.namespace || '_owner');
    -- an instance's settings, as plug_in now gives the model: written by an engine's account, read by a feature's
    IF p.kind = 'feature' THEN
      EXECUTE format('GRANT SELECT ON cortex.instance_settings TO %I', p.account);
    ELSE
      EXECUTE format('GRANT SELECT, INSERT, UPDATE, DELETE ON cortex.instance_settings TO %I', p.account);
    END IF;
  END LOOP;
END $$;
