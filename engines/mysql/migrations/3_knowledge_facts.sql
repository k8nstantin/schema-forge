-- engine_mysql's version 3 (issue #201), run as engine_mysql_owner on the cortex's version 7: MySQL's knowledge, its
-- facts (docs/engine_knowledge.xml; decisions knowledge-owner, knowledge-proven, knowledge-builds). One typed table per
-- kind of subject, one row per subject per build. Every table is global (decision knowledge-global-tables): of no
-- design, keyed by id, read by every plugin's service account. Each row names its subject and build, how it is known,
-- the refresher's stage run that wrote it, and its evidence: a harvest (the build's own server listed it, or a
-- complete sweep of that build did not), a probe run, or a passage. State: proven (the build's own server said so, by
-- its catalog or a probe), documented (only a document says so), contradicted (a document says otherwise than the
-- server; the server's value is kept here, the passage beside it), absent (a complete harvest of the build does not list
-- it). A fact is never edited: a newer row supersedes it. Written by engine_mysql_service alone, through the refresher
-- (tools/knowledge/knowledge_refresh.py), on demand only. Every statement adds (rule the-schema-grows-by-versions).

-- the columns every fact table shares, and their checks, spelled out in each table so each stands alone

-- engine_mysql.k_variables_at: a system variable as of one build: its defaults, scope, range, where its value comes from, and the probe runs that proved whether it changes while the server runs.
CREATE TABLE engine_mysql.k_variables_at (
  id               UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),
  subject          UUID NOT NULL REFERENCES knowledge.subjects (id),
  build            UUID NOT NULL REFERENCES knowledge.builds (id),
  state            TEXT NOT NULL CHECK (state IN ('proven', 'documented', 'contradicted', 'absent')),
  written_by       UUID NOT NULL REFERENCES knowledge.stage_runs (id),
  harvest          UUID REFERENCES knowledge.harvests (id),
  passage          UUID REFERENCES knowledge.passages (id),
  superseded_by    UUID REFERENCES engine_mysql.k_variables_at (id) DEFERRABLE INITIALLY DEFERRED,
  default_global   TEXT,
  default_session  TEXT,
  per_server       BOOLEAN,
  scope            TEXT CHECK (scope IN ('global', 'session', 'both', 'unknown')),
  min_value        TEXT,
  max_value        TEXT,
  value_source     TEXT CHECK (length(value_source) >= 1),
  set_global_run   UUID REFERENCES knowledge.probe_runs (id),
  set_session_run  UUID REFERENCES knowledge.probe_runs (id),
  persist_only_run UUID REFERENCES knowledge.probe_runs (id),
  CHECK (state <> 'documented' OR passage IS NOT NULL),
  CHECK (state NOT IN ('proven', 'absent') OR harvest IS NOT NULL),
  CHECK (state <> 'contradicted' OR (passage IS NOT NULL AND harvest IS NOT NULL)),
  CHECK (state <> 'absent' OR num_nonnulls(default_global, default_session, scope, set_global_run, set_session_run, persist_only_run) = 0),
  CHECK (state = 'absent' OR scope IS NOT NULL),
  CHECK (superseded_by IS DISTINCT FROM id)
);
COMMENT ON COLUMN engine_mysql.k_variables_at.id IS 'a UUIDv7 made with its row';
COMMENT ON COLUMN engine_mysql.k_variables_at.subject IS 'the system variable (knowledge.subjects)';
COMMENT ON COLUMN engine_mysql.k_variables_at.build IS 'the build it is a fact of';
COMMENT ON COLUMN engine_mysql.k_variables_at.state IS 'proven: the build''s own server said so; documented: only a document says so; contradicted: a document says otherwise, the server''s value kept here; absent: a complete harvest of the build does not list it';
COMMENT ON COLUMN engine_mysql.k_variables_at.written_by IS 'the refresher''s stage run that wrote it';
COMMENT ON COLUMN engine_mysql.k_variables_at.harvest IS 'the harvest that listed it, or, when absent, the complete harvest that did not';
COMMENT ON COLUMN engine_mysql.k_variables_at.passage IS 'the passage that documents it, or contradicts the server';
COMMENT ON COLUMN engine_mysql.k_variables_at.superseded_by IS 'the newer row that replaces it; NULL for the fact in force';
COMMENT ON COLUMN engine_mysql.k_variables_at.default_global IS 'its global value on a fresh server of the build, exactly as SHOW GLOBAL VARIABLES gives it; NULL for a session-only variable';
COMMENT ON COLUMN engine_mysql.k_variables_at.default_session IS 'its session value on a fresh server, exactly as SHOW SESSION VARIABLES gives it';
COMMENT ON COLUMN engine_mysql.k_variables_at.per_server IS 'true when two fresh servers of the build gave different values (the host''s name, the server''s uuid, a file named after it, the time): each server''s own, not a default';
COMMENT ON COLUMN engine_mysql.k_variables_at.scope IS 'global, session or both, by the server''s answers to SET GLOBAL and SET SESSION; unknown where both answer read only and the server cannot tell (5.7)';
COMMENT ON COLUMN engine_mysql.k_variables_at.min_value IS 'its minimum, from performance_schema.variables_info (8.0 and later); NULL where the server states none';
COMMENT ON COLUMN engine_mysql.k_variables_at.max_value IS 'its maximum, likewise';
COMMENT ON COLUMN engine_mysql.k_variables_at.value_source IS 'where its value came from on the fresh server (COMPILED, GLOBAL, COMMAND_LINE...), from performance_schema.variables_info; NULL on 5.7';
COMMENT ON COLUMN engine_mysql.k_variables_at.set_global_run IS 'the probe run of SET GLOBAL to its own value: accepted means it changes while the server runs';
COMMENT ON COLUMN engine_mysql.k_variables_at.set_session_run IS 'the probe run of SET SESSION to its own value';
COMMENT ON COLUMN engine_mysql.k_variables_at.persist_only_run IS 'for a read-only variable on 8.0 and later, the probe run of SET PERSIST_ONLY to its own value: accepted means it may be set for the next start';
CREATE UNIQUE INDEX k_variables_at_in_force ON engine_mysql.k_variables_at (subject, build) WHERE superseded_by IS NULL;
SELECT cortex.register_global_table('mysql', 'k_variables_at', 'a system variable as of one build: defaults, scope, range, and whether it changes while the server runs, proven by probe');

-- engine_mysql.k_privileges_at: a privilege as of one build, as SHOW PRIVILEGES lists it.
CREATE TABLE engine_mysql.k_privileges_at (
  id             UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),
  subject        UUID NOT NULL REFERENCES knowledge.subjects (id),
  build          UUID NOT NULL REFERENCES knowledge.builds (id),
  state          TEXT NOT NULL CHECK (state IN ('proven', 'documented', 'contradicted', 'absent')),
  written_by     UUID NOT NULL REFERENCES knowledge.stage_runs (id),
  harvest        UUID REFERENCES knowledge.harvests (id),
  passage        UUID REFERENCES knowledge.passages (id),
  superseded_by  UUID REFERENCES engine_mysql.k_privileges_at (id) DEFERRABLE INITIALLY DEFERRED,
  context        TEXT,
  description    TEXT,
  CHECK (state <> 'documented' OR passage IS NOT NULL),
  CHECK (state NOT IN ('proven', 'absent') OR harvest IS NOT NULL),
  CHECK (state <> 'contradicted' OR (passage IS NOT NULL AND harvest IS NOT NULL)),
  CHECK (state <> 'absent' OR num_nonnulls(context, description) = 0),
  CHECK (superseded_by IS DISTINCT FROM id)
);
COMMENT ON COLUMN engine_mysql.k_privileges_at.context IS 'where it applies, as SHOW PRIVILEGES gives it (Server Admin, Tables, Databases,Tables...)';
COMMENT ON COLUMN engine_mysql.k_privileges_at.description IS 'what it allows, as SHOW PRIVILEGES words it';
CREATE UNIQUE INDEX k_privileges_at_in_force ON engine_mysql.k_privileges_at (subject, build) WHERE superseded_by IS NULL;
SELECT cortex.register_global_table('mysql', 'k_privileges_at', 'a privilege as of one build, as SHOW PRIVILEGES lists it');

-- engine_mysql.k_keywords_at: a word as of one build, reserved or not: from INFORMATION_SCHEMA.KEYWORDS on 8.0 and later, from a probe on 5.7, which lists none.
CREATE TABLE engine_mysql.k_keywords_at (
  id             UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),
  subject        UUID NOT NULL REFERENCES knowledge.subjects (id),
  build          UUID NOT NULL REFERENCES knowledge.builds (id),
  state          TEXT NOT NULL CHECK (state IN ('proven', 'documented', 'contradicted', 'absent')),
  written_by     UUID NOT NULL REFERENCES knowledge.stage_runs (id),
  harvest        UUID REFERENCES knowledge.harvests (id),
  passage        UUID REFERENCES knowledge.passages (id),
  superseded_by  UUID REFERENCES engine_mysql.k_keywords_at (id) DEFERRABLE INITIALLY DEFERRED,
  reserved       BOOLEAN,
  probe_run      UUID REFERENCES knowledge.probe_runs (id),
  CHECK (state <> 'documented' OR passage IS NOT NULL),
  CHECK (state NOT IN ('proven', 'absent') OR num_nonnulls(harvest, probe_run) >= 1),
  CHECK (state <> 'contradicted' OR (passage IS NOT NULL AND num_nonnulls(harvest, probe_run) >= 1)),
  CHECK ((state = 'absent') = (reserved IS NULL)),
  CHECK (superseded_by IS DISTINCT FROM id)
);
COMMENT ON COLUMN engine_mysql.k_keywords_at.reserved IS 'true when the word is reserved on the build: a name that is the word must be quoted';
COMMENT ON COLUMN engine_mysql.k_keywords_at.probe_run IS 'on 5.7, the probe run that tried the word as a name';
CREATE UNIQUE INDEX k_keywords_at_in_force ON engine_mysql.k_keywords_at (subject, build) WHERE superseded_by IS NULL;
SELECT cortex.register_global_table('mysql', 'k_keywords_at', 'a word as of one build, reserved or not');

-- engine_mysql.k_charsets_at: a character set as of one build, as INFORMATION_SCHEMA.CHARACTER_SETS lists it.
CREATE TABLE engine_mysql.k_charsets_at (
  id                 UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),
  subject            UUID NOT NULL REFERENCES knowledge.subjects (id),
  build              UUID NOT NULL REFERENCES knowledge.builds (id),
  state              TEXT NOT NULL CHECK (state IN ('proven', 'documented', 'contradicted', 'absent')),
  written_by         UUID NOT NULL REFERENCES knowledge.stage_runs (id),
  harvest            UUID REFERENCES knowledge.harvests (id),
  passage            UUID REFERENCES knowledge.passages (id),
  superseded_by      UUID REFERENCES engine_mysql.k_charsets_at (id) DEFERRABLE INITIALLY DEFERRED,
  default_collation  TEXT,
  description        TEXT,
  max_bytes          INTEGER CHECK (max_bytes >= 1),
  CHECK (state <> 'documented' OR passage IS NOT NULL),
  CHECK (state NOT IN ('proven', 'absent') OR harvest IS NOT NULL),
  CHECK (state <> 'contradicted' OR (passage IS NOT NULL AND harvest IS NOT NULL)),
  CHECK ((state = 'absent') = (default_collation IS NULL)),
  CHECK (superseded_by IS DISTINCT FROM id)
);
COMMENT ON COLUMN engine_mysql.k_charsets_at.default_collation IS 'its default collation on the build';
COMMENT ON COLUMN engine_mysql.k_charsets_at.description IS 'its description, as the server gives it';
COMMENT ON COLUMN engine_mysql.k_charsets_at.max_bytes IS 'the most bytes one character takes (MAXLEN)';
CREATE UNIQUE INDEX k_charsets_at_in_force ON engine_mysql.k_charsets_at (subject, build) WHERE superseded_by IS NULL;
SELECT cortex.register_global_table('mysql', 'k_charsets_at', 'a character set as of one build');

-- engine_mysql.k_collations_at: a collation as of one build, as INFORMATION_SCHEMA.COLLATIONS lists it.
CREATE TABLE engine_mysql.k_collations_at (
  id             UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),
  subject        UUID NOT NULL REFERENCES knowledge.subjects (id),
  build          UUID NOT NULL REFERENCES knowledge.builds (id),
  state          TEXT NOT NULL CHECK (state IN ('proven', 'documented', 'contradicted', 'absent')),
  written_by     UUID NOT NULL REFERENCES knowledge.stage_runs (id),
  harvest        UUID REFERENCES knowledge.harvests (id),
  passage        UUID REFERENCES knowledge.passages (id),
  superseded_by  UUID REFERENCES engine_mysql.k_collations_at (id) DEFERRABLE INITIALLY DEFERRED,
  charset        TEXT,
  collation_id   INTEGER CHECK (collation_id >= 0),
  is_default     BOOLEAN,
  is_compiled    BOOLEAN,
  sort_length    INTEGER CHECK (sort_length >= 0),
  pad_attribute  TEXT CHECK (pad_attribute IN ('PAD SPACE', 'NO PAD')),
  CHECK (state <> 'documented' OR passage IS NOT NULL),
  CHECK (state NOT IN ('proven', 'absent') OR harvest IS NOT NULL),
  CHECK (state <> 'contradicted' OR (passage IS NOT NULL AND harvest IS NOT NULL)),
  CHECK ((state = 'absent') = (charset IS NULL)),
  CHECK (superseded_by IS DISTINCT FROM id)
);
COMMENT ON COLUMN engine_mysql.k_collations_at.charset IS 'the character set it belongs to';
COMMENT ON COLUMN engine_mysql.k_collations_at.collation_id IS 'its number on the build (ID)';
COMMENT ON COLUMN engine_mysql.k_collations_at.is_default IS 'true when it is its character set''s default on the build';
COMMENT ON COLUMN engine_mysql.k_collations_at.is_compiled IS 'true when compiled into the server';
COMMENT ON COLUMN engine_mysql.k_collations_at.sort_length IS 'its SORTLEN';
COMMENT ON COLUMN engine_mysql.k_collations_at.pad_attribute IS 'PAD SPACE or NO PAD (8.0 and later); NULL on 5.7, which does not list it';
CREATE UNIQUE INDEX k_collations_at_in_force ON engine_mysql.k_collations_at (subject, build) WHERE superseded_by IS NULL;
SELECT cortex.register_global_table('mysql', 'k_collations_at', 'a collation as of one build');

-- engine_mysql.k_storage_engines_at: a storage engine as of one build, as INFORMATION_SCHEMA.ENGINES lists it.
CREATE TABLE engine_mysql.k_storage_engines_at (
  id             UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),
  subject        UUID NOT NULL REFERENCES knowledge.subjects (id),
  build          UUID NOT NULL REFERENCES knowledge.builds (id),
  state          TEXT NOT NULL CHECK (state IN ('proven', 'documented', 'contradicted', 'absent')),
  written_by     UUID NOT NULL REFERENCES knowledge.stage_runs (id),
  harvest        UUID REFERENCES knowledge.harvests (id),
  passage        UUID REFERENCES knowledge.passages (id),
  superseded_by  UUID REFERENCES engine_mysql.k_storage_engines_at (id) DEFERRABLE INITIALLY DEFERRED,
  support        TEXT CHECK (support IN ('DEFAULT', 'YES', 'NO', 'DISABLED')),
  description    TEXT,
  transactions   BOOLEAN,
  xa             BOOLEAN,
  savepoints     BOOLEAN,
  CHECK (state <> 'documented' OR passage IS NOT NULL),
  CHECK (state NOT IN ('proven', 'absent') OR harvest IS NOT NULL),
  CHECK (state <> 'contradicted' OR (passage IS NOT NULL AND harvest IS NOT NULL)),
  CHECK ((state = 'absent') = (support IS NULL)),
  CHECK (superseded_by IS DISTINCT FROM id)
);
COMMENT ON COLUMN engine_mysql.k_storage_engines_at.support IS 'DEFAULT, YES, NO or DISABLED on a fresh server of the build';
COMMENT ON COLUMN engine_mysql.k_storage_engines_at.description IS 'its comment, as the server gives it';
COMMENT ON COLUMN engine_mysql.k_storage_engines_at.transactions IS 'whether it supports transactions; NULL where the server says neither';
COMMENT ON COLUMN engine_mysql.k_storage_engines_at.xa IS 'whether it supports XA transactions; NULL where the server says neither';
COMMENT ON COLUMN engine_mysql.k_storage_engines_at.savepoints IS 'whether it supports savepoints; NULL where the server says neither';
CREATE UNIQUE INDEX k_storage_engines_at_in_force ON engine_mysql.k_storage_engines_at (subject, build) WHERE superseded_by IS NULL;
SELECT cortex.register_global_table('mysql', 'k_storage_engines_at', 'a storage engine as of one build');

-- engine_mysql.k_plugins_at: a server plugin as of one build, as INFORMATION_SCHEMA.PLUGINS lists it on a fresh server.
CREATE TABLE engine_mysql.k_plugins_at (
  id              UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),
  subject         UUID NOT NULL REFERENCES knowledge.subjects (id),
  build           UUID NOT NULL REFERENCES knowledge.builds (id),
  state           TEXT NOT NULL CHECK (state IN ('proven', 'documented', 'contradicted', 'absent')),
  written_by      UUID NOT NULL REFERENCES knowledge.stage_runs (id),
  harvest         UUID REFERENCES knowledge.harvests (id),
  passage         UUID REFERENCES knowledge.passages (id),
  superseded_by   UUID REFERENCES engine_mysql.k_plugins_at (id) DEFERRABLE INITIALLY DEFERRED,
  plugin_type     TEXT,
  plugin_version  TEXT,
  status          TEXT CHECK (status IN ('ACTIVE', 'INACTIVE', 'DISABLED', 'DELETING', 'DELETED')),
  library         TEXT,
  license         TEXT,
  load_option     TEXT,
  CHECK (state <> 'documented' OR passage IS NOT NULL),
  CHECK (state NOT IN ('proven', 'absent') OR harvest IS NOT NULL),
  CHECK (state <> 'contradicted' OR (passage IS NOT NULL AND harvest IS NOT NULL)),
  CHECK ((state = 'absent') = (plugin_type IS NULL)),
  CHECK (superseded_by IS DISTINCT FROM id)
);
COMMENT ON COLUMN engine_mysql.k_plugins_at.plugin_type IS 'its type (STORAGE ENGINE, AUTHENTICATION...)';
COMMENT ON COLUMN engine_mysql.k_plugins_at.plugin_version IS 'its version, as the server gives it';
COMMENT ON COLUMN engine_mysql.k_plugins_at.status IS 'its status on a fresh server of the build';
COMMENT ON COLUMN engine_mysql.k_plugins_at.library IS 'its library file; NULL for one built in';
COMMENT ON COLUMN engine_mysql.k_plugins_at.license IS 'its license, as the server gives it';
COMMENT ON COLUMN engine_mysql.k_plugins_at.load_option IS 'how it is loaded (ON, FORCE...)';
CREATE UNIQUE INDEX k_plugins_at_in_force ON engine_mysql.k_plugins_at (subject, build) WHERE superseded_by IS NULL;
SELECT cortex.register_global_table('mysql', 'k_plugins_at', 'a server plugin as of one build');

-- engine_mysql.k_sql_mode_flags_at: a sql_mode flag as of one build: accepted by the server or not, and part of its default mode or not.
CREATE TABLE engine_mysql.k_sql_mode_flags_at (
  id             UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),
  subject        UUID NOT NULL REFERENCES knowledge.subjects (id),
  build          UUID NOT NULL REFERENCES knowledge.builds (id),
  state          TEXT NOT NULL CHECK (state IN ('proven', 'documented', 'contradicted', 'absent')),
  written_by     UUID NOT NULL REFERENCES knowledge.stage_runs (id),
  harvest        UUID REFERENCES knowledge.harvests (id),
  passage        UUID REFERENCES knowledge.passages (id),
  superseded_by  UUID REFERENCES engine_mysql.k_sql_mode_flags_at (id) DEFERRABLE INITIALLY DEFERRED,
  in_default     BOOLEAN,
  probe_run      UUID REFERENCES knowledge.probe_runs (id),
  CHECK (state <> 'documented' OR passage IS NOT NULL),
  CHECK (state NOT IN ('proven', 'absent') OR num_nonnulls(harvest, probe_run) >= 1),
  CHECK (state <> 'contradicted' OR (passage IS NOT NULL AND num_nonnulls(harvest, probe_run) >= 1)),
  CHECK ((state = 'absent') = (in_default IS NULL)),
  CHECK (superseded_by IS DISTINCT FROM id)
);
COMMENT ON COLUMN engine_mysql.k_sql_mode_flags_at.in_default IS 'true when the build''s default sql_mode holds it';
COMMENT ON COLUMN engine_mysql.k_sql_mode_flags_at.probe_run IS 'the probe run that set the flag alone: refused means the build does not have it';
CREATE UNIQUE INDEX k_sql_mode_flags_at_in_force ON engine_mysql.k_sql_mode_flags_at (subject, build) WHERE superseded_by IS NULL;
SELECT cortex.register_global_table('mysql', 'k_sql_mode_flags_at', 'a sql_mode flag as of one build');

-- engine_mysql.k_errors_at: a server error as of one build: its number, SQLSTATE and message as the server words it.
CREATE TABLE engine_mysql.k_errors_at (
  id             UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),
  subject        UUID NOT NULL REFERENCES knowledge.subjects (id),
  build          UUID NOT NULL REFERENCES knowledge.builds (id),
  state          TEXT NOT NULL CHECK (state IN ('proven', 'documented', 'contradicted', 'absent')),
  written_by     UUID NOT NULL REFERENCES knowledge.stage_runs (id),
  harvest        UUID REFERENCES knowledge.harvests (id),
  passage        UUID REFERENCES knowledge.passages (id),
  superseded_by  UUID REFERENCES engine_mysql.k_errors_at (id) DEFERRABLE INITIALLY DEFERRED,
  errno          INTEGER CHECK (errno >= 1),
  sqlstate       TEXT CHECK (sqlstate ~ '^[0-9A-Z]{5}$'),
  message        TEXT CHECK (length(message) >= 1),
  CHECK (state <> 'documented' OR passage IS NOT NULL),
  CHECK (state NOT IN ('proven', 'absent') OR harvest IS NOT NULL),
  CHECK (state <> 'contradicted' OR (passage IS NOT NULL AND harvest IS NOT NULL)),
  CHECK ((state = 'absent') = (errno IS NULL)),
  CHECK (superseded_by IS DISTINCT FROM id)
);
COMMENT ON COLUMN engine_mysql.k_errors_at.errno IS 'its number';
COMMENT ON COLUMN engine_mysql.k_errors_at.sqlstate IS 'its SQLSTATE';
COMMENT ON COLUMN engine_mysql.k_errors_at.message IS 'its message as the build words it, its placeholders as the source writes them';
CREATE UNIQUE INDEX k_errors_at_in_force ON engine_mysql.k_errors_at (subject, build) WHERE superseded_by IS NULL;
SELECT cortex.register_global_table('mysql', 'k_errors_at', 'a server error as of one build');

-- engine_mysql.k_functions_at: a function as of one build: there or not, and deprecated or not.
CREATE TABLE engine_mysql.k_functions_at (
  id             UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),
  subject        UUID NOT NULL REFERENCES knowledge.subjects (id),
  build          UUID NOT NULL REFERENCES knowledge.builds (id),
  state          TEXT NOT NULL CHECK (state IN ('proven', 'documented', 'contradicted', 'absent')),
  written_by     UUID NOT NULL REFERENCES knowledge.stage_runs (id),
  harvest        UUID REFERENCES knowledge.harvests (id),
  passage        UUID REFERENCES knowledge.passages (id),
  superseded_by  UUID REFERENCES engine_mysql.k_functions_at (id) DEFERRABLE INITIALLY DEFERRED,
  deprecated     BOOLEAN,
  probe_run      UUID REFERENCES knowledge.probe_runs (id),
  CHECK (state <> 'documented' OR passage IS NOT NULL),
  CHECK (state NOT IN ('proven', 'absent') OR num_nonnulls(harvest, probe_run) >= 1),
  CHECK (state <> 'contradicted' OR (passage IS NOT NULL AND num_nonnulls(harvest, probe_run) >= 1)),
  CHECK (state <> 'absent' OR deprecated IS NULL),
  CHECK (superseded_by IS DISTINCT FROM id)
);
COMMENT ON COLUMN engine_mysql.k_functions_at.deprecated IS 'true when the build warns it is deprecated; NULL where nothing says';
COMMENT ON COLUMN engine_mysql.k_functions_at.probe_run IS 'the probe run that called it: refused means the build does not have it';
CREATE UNIQUE INDEX k_functions_at_in_force ON engine_mysql.k_functions_at (subject, build) WHERE superseded_by IS NULL;
SELECT cortex.register_global_table('mysql', 'k_functions_at', 'a function as of one build');

-- engine_mysql.k_types_at: a data type as of one build: there or not, deprecated or not, and what it is a synonym of.
CREATE TABLE engine_mysql.k_types_at (
  id             UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),
  subject        UUID NOT NULL REFERENCES knowledge.subjects (id),
  build          UUID NOT NULL REFERENCES knowledge.builds (id),
  state          TEXT NOT NULL CHECK (state IN ('proven', 'documented', 'contradicted', 'absent')),
  written_by     UUID NOT NULL REFERENCES knowledge.stage_runs (id),
  harvest        UUID REFERENCES knowledge.harvests (id),
  passage        UUID REFERENCES knowledge.passages (id),
  superseded_by  UUID REFERENCES engine_mysql.k_types_at (id) DEFERRABLE INITIALLY DEFERRED,
  deprecated     BOOLEAN,
  stored_as      TEXT,
  probe_run      UUID REFERENCES knowledge.probe_runs (id),
  CHECK (state <> 'documented' OR passage IS NOT NULL),
  CHECK (state NOT IN ('proven', 'absent') OR num_nonnulls(harvest, probe_run) >= 1),
  CHECK (state <> 'contradicted' OR (passage IS NOT NULL AND num_nonnulls(harvest, probe_run) >= 1)),
  CHECK (state <> 'absent' OR num_nonnulls(deprecated, stored_as) = 0),
  CHECK (superseded_by IS DISTINCT FROM id)
);
COMMENT ON COLUMN engine_mysql.k_types_at.deprecated IS 'true when the build warns it is deprecated; NULL where nothing says';
COMMENT ON COLUMN engine_mysql.k_types_at.stored_as IS 'what SHOW CREATE TABLE gives back for a column of it (a synonym read back as another type); NULL when the same';
COMMENT ON COLUMN engine_mysql.k_types_at.probe_run IS 'the probe run that made a column of it and read it back';
CREATE UNIQUE INDEX k_types_at_in_force ON engine_mysql.k_types_at (subject, build) WHERE superseded_by IS NULL;
SELECT cortex.register_global_table('mysql', 'k_types_at', 'a data type as of one build');

-- each table's comment, and the comments of the columns every fact table shares
COMMENT ON TABLE engine_mysql.k_variables_at IS 'a system variable as of one build: its defaults, scope, range, where its value comes from, and the probe runs that proved whether it changes while the server runs';
COMMENT ON TABLE engine_mysql.k_privileges_at IS 'a privilege as of one build, as SHOW PRIVILEGES lists it';
COMMENT ON TABLE engine_mysql.k_keywords_at IS 'a word as of one build, reserved or not: from INFORMATION_SCHEMA.KEYWORDS on 8.0 and later, from a probe on 5.7';
COMMENT ON TABLE engine_mysql.k_charsets_at IS 'a character set as of one build, as INFORMATION_SCHEMA.CHARACTER_SETS lists it';
COMMENT ON TABLE engine_mysql.k_collations_at IS 'a collation as of one build, as INFORMATION_SCHEMA.COLLATIONS lists it';
COMMENT ON TABLE engine_mysql.k_storage_engines_at IS 'a storage engine as of one build, as INFORMATION_SCHEMA.ENGINES lists it';
COMMENT ON TABLE engine_mysql.k_plugins_at IS 'a server plugin as of one build, as INFORMATION_SCHEMA.PLUGINS lists it on a fresh server';
COMMENT ON TABLE engine_mysql.k_sql_mode_flags_at IS 'a sql_mode flag as of one build: accepted or not, and part of the default mode or not';
COMMENT ON TABLE engine_mysql.k_errors_at IS 'a server error as of one build: its number, SQLSTATE and message as the server words it';
COMMENT ON TABLE engine_mysql.k_functions_at IS 'a function as of one build: there or not, deprecated or not';
COMMENT ON TABLE engine_mysql.k_types_at IS 'a data type as of one build: there or not, deprecated or not, and what it is read back as';
DO $$
DECLARE
  t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['k_privileges_at', 'k_keywords_at', 'k_charsets_at', 'k_collations_at', 'k_storage_engines_at',
                           'k_plugins_at', 'k_sql_mode_flags_at', 'k_errors_at', 'k_functions_at', 'k_types_at'] LOOP
    EXECUTE format('COMMENT ON COLUMN engine_mysql.%I.id IS %L', t, 'a UUIDv7 made with its row');
    EXECUTE format('COMMENT ON COLUMN engine_mysql.%I.subject IS %L', t, 'the subject it is a fact of (knowledge.subjects)');
    EXECUTE format('COMMENT ON COLUMN engine_mysql.%I.build IS %L', t, 'the build it is a fact of');
    EXECUTE format('COMMENT ON COLUMN engine_mysql.%I.state IS %L', t, 'proven: the build''s own server said so; documented: only a document says so; contradicted: a document says otherwise, the server''s value kept here; absent: a complete harvest of the build does not list it');
    EXECUTE format('COMMENT ON COLUMN engine_mysql.%I.written_by IS %L', t, 'the refresher''s stage run that wrote it');
    EXECUTE format('COMMENT ON COLUMN engine_mysql.%I.harvest IS %L', t, 'the harvest that listed it, or, when absent, the complete harvest that did not');
    EXECUTE format('COMMENT ON COLUMN engine_mysql.%I.passage IS %L', t, 'the passage that documents it, or contradicts the server');
    EXECUTE format('COMMENT ON COLUMN engine_mysql.%I.superseded_by IS %L', t, 'the newer row that replaces it; NULL for the fact in force');
  END LOOP;
END $$;

SELECT cortex.fit_plugin('mysql');
