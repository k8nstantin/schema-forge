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
  deprecated       BOOLEAN,
  deprecation_run  UUID REFERENCES knowledge.probe_runs (id),
  data_type        TEXT CHECK (data_type IN ('Integer', 'Numeric', 'String', 'Enumeration', 'Boolean', 'Set')),
  documentation    TEXT CHECK (length(documentation) >= 1),
  CHECK (state <> 'documented' OR passage IS NOT NULL),
  CHECK (state NOT IN ('proven', 'absent') OR harvest IS NOT NULL),
  CHECK (state <> 'contradicted' OR (passage IS NOT NULL AND harvest IS NOT NULL)),
  CHECK (state <> 'absent' OR num_nonnulls(default_global, default_session, scope, set_global_run, set_session_run, persist_only_run, deprecated, deprecation_run, data_type, documentation) = 0),
  CHECK (deprecation_run IS NULL OR deprecated IS NOT NULL),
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
COMMENT ON COLUMN engine_mysql.k_variables_at.deprecated IS 'true when setting it makes the build warn it is deprecated (warning 1287); NULL until probed';
COMMENT ON COLUMN engine_mysql.k_variables_at.deprecation_run IS 'the probe run that set it and read the warnings back';
COMMENT ON COLUMN engine_mysql.k_variables_at.data_type IS 'its type as the build declares it (performance_schema.variables_metadata.DATA_TYPE, 9.7 and later): Integer, Numeric, String, Enumeration, Boolean or Set; NULL where the build does not say';
COMMENT ON COLUMN engine_mysql.k_variables_at.documentation IS 'what it does, as the build documents it (variables_metadata.DOCUMENTATION, 9.7 and later); NULL where the build does not say';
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
  dynamic        BOOLEAN,
  CHECK (state <> 'documented' OR passage IS NOT NULL),
  CHECK (state NOT IN ('proven', 'absent') OR harvest IS NOT NULL),
  CHECK (state <> 'contradicted' OR (passage IS NOT NULL AND harvest IS NOT NULL)),
  CHECK (state <> 'absent' OR num_nonnulls(context, description, dynamic) = 0),
  CHECK (superseded_by IS DISTINCT FROM id)
);
COMMENT ON COLUMN engine_mysql.k_privileges_at.context IS 'where it applies, as SHOW PRIVILEGES gives it (Server Admin, Tables, Databases,Tables...)';
COMMENT ON COLUMN engine_mysql.k_privileges_at.description IS 'what it allows, as SHOW PRIVILEGES words it';
COMMENT ON COLUMN engine_mysql.k_privileges_at.dynamic IS 'true for a dynamic privilege (granted in mysql.global_grants, 8.0 and later), false for a static one (a column of mysql.user); NULL until read';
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

-- engine_mysql.k_components_at: a server component as of one build (8.0 and later), as mysql.component lists it on a fresh server.
CREATE TABLE engine_mysql.k_components_at (
  id             UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),
  subject        UUID NOT NULL REFERENCES knowledge.subjects (id),
  build          UUID NOT NULL REFERENCES knowledge.builds (id),
  state          TEXT NOT NULL CHECK (state IN ('proven', 'documented', 'contradicted', 'absent')),
  written_by     UUID NOT NULL REFERENCES knowledge.stage_runs (id),
  harvest        UUID REFERENCES knowledge.harvests (id),
  passage        UUID REFERENCES knowledge.passages (id),
  superseded_by  UUID REFERENCES engine_mysql.k_components_at (id) DEFERRABLE INITIALLY DEFERRED,
  installed      BOOLEAN,
  CHECK (state <> 'documented' OR passage IS NOT NULL),
  CHECK (state NOT IN ('proven', 'absent') OR harvest IS NOT NULL),
  CHECK (state <> 'contradicted' OR (passage IS NOT NULL AND harvest IS NOT NULL)),
  CHECK ((state = 'absent') = (installed IS NULL)),
  CHECK (superseded_by IS DISTINCT FROM id)
);
COMMENT ON COLUMN engine_mysql.k_components_at.installed IS 'true when a fresh server of the build has it installed (in mysql.component); false when it ships but is not installed';
CREATE UNIQUE INDEX k_components_at_in_force ON engine_mysql.k_components_at (subject, build) WHERE superseded_by IS NULL;
SELECT cortex.register_global_table('mysql', 'k_components_at', 'a server component as of one build');

-- engine_mysql.k_status_variables_at: a status variable as of one build: there or not, global or session, as SHOW STATUS lists it.
CREATE TABLE engine_mysql.k_status_variables_at (
  id             UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),
  subject        UUID NOT NULL REFERENCES knowledge.subjects (id),
  build          UUID NOT NULL REFERENCES knowledge.builds (id),
  state          TEXT NOT NULL CHECK (state IN ('proven', 'documented', 'contradicted', 'absent')),
  written_by     UUID NOT NULL REFERENCES knowledge.stage_runs (id),
  harvest        UUID REFERENCES knowledge.harvests (id),
  passage        UUID REFERENCES knowledge.passages (id),
  superseded_by  UUID REFERENCES engine_mysql.k_status_variables_at (id) DEFERRABLE INITIALLY DEFERRED,
  scope          TEXT CHECK (scope IN ('global', 'session', 'both')),
  CHECK (state <> 'documented' OR passage IS NOT NULL),
  CHECK (state NOT IN ('proven', 'absent') OR harvest IS NOT NULL),
  CHECK (state <> 'contradicted' OR (passage IS NOT NULL AND harvest IS NOT NULL)),
  CHECK ((state = 'absent') = (scope IS NULL)),
  CHECK (superseded_by IS DISTINCT FROM id)
);
COMMENT ON COLUMN engine_mysql.k_status_variables_at.scope IS 'global, session or both, as SHOW GLOBAL STATUS and SHOW SESSION STATUS list it';
CREATE UNIQUE INDEX k_status_variables_at_in_force ON engine_mysql.k_status_variables_at (subject, build) WHERE superseded_by IS NULL;
SELECT cortex.register_global_table('mysql', 'k_status_variables_at', 'a status variable as of one build');

-- engine_mysql.k_accounts_at: an account a fresh server of one build ships with (root, mysql.sys, mysql.session, mysql.infoschema), with its plugin and whether it is locked.
CREATE TABLE engine_mysql.k_accounts_at (
  id             UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),
  subject        UUID NOT NULL REFERENCES knowledge.subjects (id),
  build          UUID NOT NULL REFERENCES knowledge.builds (id),
  state          TEXT NOT NULL CHECK (state IN ('proven', 'documented', 'contradicted', 'absent')),
  written_by     UUID NOT NULL REFERENCES knowledge.stage_runs (id),
  harvest        UUID REFERENCES knowledge.harvests (id),
  passage        UUID REFERENCES knowledge.passages (id),
  superseded_by  UUID REFERENCES engine_mysql.k_accounts_at (id) DEFERRABLE INITIALLY DEFERRED,
  plugin         TEXT,
  locked         BOOLEAN,
  CHECK (state <> 'documented' OR passage IS NOT NULL),
  CHECK (state NOT IN ('proven', 'absent') OR harvest IS NOT NULL),
  CHECK (state <> 'contradicted' OR (passage IS NOT NULL AND harvest IS NOT NULL)),
  CHECK ((state = 'absent') = (plugin IS NULL)),
  CHECK (superseded_by IS DISTINCT FROM id)
);
COMMENT ON COLUMN engine_mysql.k_accounts_at.plugin IS 'its authentication plugin on a fresh server of the build';
COMMENT ON COLUMN engine_mysql.k_accounts_at.locked IS 'true when it is locked on a fresh server';
CREATE UNIQUE INDEX k_accounts_at_in_force ON engine_mysql.k_accounts_at (subject, build) WHERE superseded_by IS NULL;
SELECT cortex.register_global_table('mysql', 'k_accounts_at', 'an account a fresh server of one build ships with');

-- engine_mysql.k_time_zones_at: a named time zone as of one build: loaded on a fresh server or not (mysql.time_zone_name).
CREATE TABLE engine_mysql.k_time_zones_at (
  id             UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),
  subject        UUID NOT NULL REFERENCES knowledge.subjects (id),
  build          UUID NOT NULL REFERENCES knowledge.builds (id),
  state          TEXT NOT NULL CHECK (state IN ('proven', 'documented', 'contradicted', 'absent')),
  written_by     UUID NOT NULL REFERENCES knowledge.stage_runs (id),
  harvest        UUID REFERENCES knowledge.harvests (id),
  passage        UUID REFERENCES knowledge.passages (id),
  superseded_by  UUID REFERENCES engine_mysql.k_time_zones_at (id) DEFERRABLE INITIALLY DEFERRED,
  uses_leap_seconds BOOLEAN,
  CHECK (state <> 'documented' OR passage IS NOT NULL),
  CHECK (state NOT IN ('proven', 'absent') OR harvest IS NOT NULL),
  CHECK (state <> 'contradicted' OR (passage IS NOT NULL AND harvest IS NOT NULL)),
  CHECK (state <> 'absent' OR uses_leap_seconds IS NULL),
  CHECK (superseded_by IS DISTINCT FROM id)
);
COMMENT ON COLUMN engine_mysql.k_time_zones_at.uses_leap_seconds IS 'its Use_leap_seconds in mysql.time_zone on a fresh server; NULL where not read';
CREATE UNIQUE INDEX k_time_zones_at_in_force ON engine_mysql.k_time_zones_at (subject, build) WHERE superseded_by IS NULL;
SELECT cortex.register_global_table('mysql', 'k_time_zones_at', 'a named time zone as of one build, loaded or not');

-- engine_mysql.k_limits_at: a hard limit as of one build (the longest name of a table, columns in a table, bytes in an index key, a row's size), with its value and unit, proven by a probe at the limit and one past it, or documented.
CREATE TABLE engine_mysql.k_limits_at (
  id             UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),
  subject        UUID NOT NULL REFERENCES knowledge.subjects (id),
  build          UUID NOT NULL REFERENCES knowledge.builds (id),
  state          TEXT NOT NULL CHECK (state IN ('proven', 'documented', 'contradicted', 'absent')),
  written_by     UUID NOT NULL REFERENCES knowledge.stage_runs (id),
  harvest        UUID REFERENCES knowledge.harvests (id),
  passage        UUID REFERENCES knowledge.passages (id),
  superseded_by  UUID REFERENCES engine_mysql.k_limits_at (id) DEFERRABLE INITIALLY DEFERRED,
  value          BIGINT CHECK (value >= 0),
  unit           TEXT CHECK (unit IN ('characters', 'bytes', 'columns', 'indexes', 'parts', 'levels', 'items')),
  at_limit_run   UUID REFERENCES knowledge.probe_runs (id),
  past_limit_run UUID REFERENCES knowledge.probe_runs (id),
  CHECK (state <> 'documented' OR passage IS NOT NULL),
  CHECK (state <> 'proven' OR (at_limit_run IS NOT NULL AND past_limit_run IS NOT NULL)),
  CHECK (state <> 'absent' OR harvest IS NOT NULL),
  CHECK (state <> 'contradicted' OR (passage IS NOT NULL AND at_limit_run IS NOT NULL)),
  CHECK ((state = 'absent') = (value IS NULL)),
  CHECK ((value IS NULL) = (unit IS NULL)),
  CHECK (superseded_by IS DISTINCT FROM id)
);
COMMENT ON COLUMN engine_mysql.k_limits_at.value IS 'the limit''s value on the build';
COMMENT ON COLUMN engine_mysql.k_limits_at.unit IS 'what it counts';
COMMENT ON COLUMN engine_mysql.k_limits_at.at_limit_run IS 'the probe run at the limit, which the server accepts';
COMMENT ON COLUMN engine_mysql.k_limits_at.past_limit_run IS 'the probe run one past it, which the server refuses: together the proof of the limit';
CREATE UNIQUE INDEX k_limits_at_in_force ON engine_mysql.k_limits_at (subject, build) WHERE superseded_by IS NULL;
SELECT cortex.register_global_table('mysql', 'k_limits_at', 'a hard limit as of one build, proven at and past it');

-- engine_mysql.k_syntax_at: a statement or clause as of one build (a CHECK constraint, an invisible column, a functional index, JSON_TABLE, a common table expression, a window function), accepted or refused by the build's own server, and whether it is enforced or read back as written.
CREATE TABLE engine_mysql.k_syntax_at (
  id             UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),
  subject        UUID NOT NULL REFERENCES knowledge.subjects (id),
  build          UUID NOT NULL REFERENCES knowledge.builds (id),
  state          TEXT NOT NULL CHECK (state IN ('proven', 'documented', 'contradicted', 'absent')),
  written_by     UUID NOT NULL REFERENCES knowledge.stage_runs (id),
  harvest        UUID REFERENCES knowledge.harvests (id),
  passage        UUID REFERENCES knowledge.passages (id),
  superseded_by  UUID REFERENCES engine_mysql.k_syntax_at (id) DEFERRABLE INITIALLY DEFERRED,
  accepted       BOOLEAN,
  effect         TEXT CHECK (effect IN ('enforced', 'parsed_ignored', 'read_back_changed', 'as_written')),
  probe_run      UUID REFERENCES knowledge.probe_runs (id),
  CHECK (state <> 'documented' OR passage IS NOT NULL),
  CHECK (state <> 'proven' OR probe_run IS NOT NULL),
  CHECK (state <> 'contradicted' OR (passage IS NOT NULL AND probe_run IS NOT NULL)),
  CHECK (state <> 'absent'),
  CHECK (accepted IS NOT NULL),
  CHECK (effect IS NULL OR accepted),
  CHECK (superseded_by IS DISTINCT FROM id)
);
COMMENT ON COLUMN engine_mysql.k_syntax_at.accepted IS 'true when the build''s server accepts it; false when it refuses it (a refusal is a fact too, so syntax is never absent)';
COMMENT ON COLUMN engine_mysql.k_syntax_at.effect IS 'for one accepted: enforced; parsed and ignored (a CHECK constraint before 8.0.16); read back changed; read back as written';
COMMENT ON COLUMN engine_mysql.k_syntax_at.probe_run IS 'the probe run that sent it and read the result back';
CREATE UNIQUE INDEX k_syntax_at_in_force ON engine_mysql.k_syntax_at (subject, build) WHERE superseded_by IS NULL;
SELECT cortex.register_global_table('mysql', 'k_syntax_at', 'a statement or clause as of one build, accepted or refused, and its effect');

-- engine_mysql.k_catalog_columns_at: a column of the server's own catalog as of one build (INFORMATION_SCHEMA, performance_schema, mysql: ROUTINES.ROUTINE_BODY), so a reader asks each version only what it has.
CREATE TABLE engine_mysql.k_catalog_columns_at (
  id             UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),
  subject        UUID NOT NULL REFERENCES knowledge.subjects (id),
  build          UUID NOT NULL REFERENCES knowledge.builds (id),
  state          TEXT NOT NULL CHECK (state IN ('proven', 'documented', 'contradicted', 'absent')),
  written_by     UUID NOT NULL REFERENCES knowledge.stage_runs (id),
  harvest        UUID REFERENCES knowledge.harvests (id),
  passage        UUID REFERENCES knowledge.passages (id),
  superseded_by  UUID REFERENCES engine_mysql.k_catalog_columns_at (id) DEFERRABLE INITIALLY DEFERRED,
  column_type    TEXT,
  position       INTEGER CHECK (position >= 1),
  CHECK (state <> 'documented' OR passage IS NOT NULL),
  CHECK (state NOT IN ('proven', 'absent') OR harvest IS NOT NULL),
  CHECK (state <> 'contradicted' OR (passage IS NOT NULL AND harvest IS NOT NULL)),
  CHECK ((state = 'absent') = (column_type IS NULL)),
  CHECK (superseded_by IS DISTINCT FROM id)
);
COMMENT ON COLUMN engine_mysql.k_catalog_columns_at.column_type IS 'its type as INFORMATION_SCHEMA.COLUMNS gives it on the build';
COMMENT ON COLUMN engine_mysql.k_catalog_columns_at.position IS 'its place in its table on the build';
CREATE UNIQUE INDEX k_catalog_columns_at_in_force ON engine_mysql.k_catalog_columns_at (subject, build) WHERE superseded_by IS NULL;
SELECT cortex.register_global_table('mysql', 'k_catalog_columns_at', 'a column of the server''s own catalog as of one build');

-- engine_mysql.k_help_topics_at: a topic of the server's own help as of one build (mysql.help_topic, help_category, help_keyword, help_relation).
CREATE TABLE engine_mysql.k_help_topics_at (
  id               UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),
  subject          UUID NOT NULL REFERENCES knowledge.subjects (id),
  build            UUID NOT NULL REFERENCES knowledge.builds (id),
  state            TEXT NOT NULL CHECK (state IN ('proven', 'documented', 'contradicted', 'absent')),
  written_by       UUID NOT NULL REFERENCES knowledge.stage_runs (id),
  harvest          UUID REFERENCES knowledge.harvests (id),
  passage          UUID REFERENCES knowledge.passages (id),
  superseded_by    UUID REFERENCES engine_mysql.k_help_topics_at (id) DEFERRABLE INITIALLY DEFERRED,
  category         TEXT,
  parent_category  TEXT,
  description      TEXT,
  example          TEXT,
  url              TEXT,
  keywords         TEXT[],
  CHECK (state <> 'documented' OR passage IS NOT NULL),
  CHECK (state NOT IN ('proven', 'absent') OR harvest IS NOT NULL),
  CHECK (state <> 'contradicted' OR (passage IS NOT NULL AND harvest IS NOT NULL)),
  CHECK ((state = 'absent') = (category IS NULL)),
  CHECK (state <> 'absent' OR num_nonnulls(parent_category, description, example, url, keywords) = 0),
  CHECK (superseded_by IS DISTINCT FROM id)
);
COMMENT ON COLUMN engine_mysql.k_help_topics_at.category IS 'its help category, as the build names it (mysql.help_category.name)';
COMMENT ON COLUMN engine_mysql.k_help_topics_at.parent_category IS 'its category''s parent category; NULL at the top';
COMMENT ON COLUMN engine_mysql.k_help_topics_at.description IS 'its text, its syntax and what it does, exactly as the build ships it';
COMMENT ON COLUMN engine_mysql.k_help_topics_at.example IS 'its example, exactly as the build ships it; empty where it has none';
COMMENT ON COLUMN engine_mysql.k_help_topics_at.url IS 'the manual page it points to, as the build gives it';
COMMENT ON COLUMN engine_mysql.k_help_topics_at.keywords IS 'the help keywords that find it (mysql.help_relation), sorted';
CREATE UNIQUE INDEX k_help_topics_at_in_force ON engine_mysql.k_help_topics_at (subject, build) WHERE superseded_by IS NULL;
SELECT cortex.register_global_table('mysql', 'k_help_topics_at', 'a topic of the server''s own help as of one build');

-- engine_mysql.k_ps_setup_at: a performance_schema setup entry as of one build (an instrument, consumer, thread, logger, meter, metric, actor, object or timer), as a fresh server has it.
CREATE TABLE engine_mysql.k_ps_setup_at (
  id             UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),
  subject        UUID NOT NULL REFERENCES knowledge.subjects (id),
  build          UUID NOT NULL REFERENCES knowledge.builds (id),
  state          TEXT NOT NULL CHECK (state IN ('proven', 'documented', 'contradicted', 'absent')),
  written_by     UUID NOT NULL REFERENCES knowledge.stage_runs (id),
  harvest        UUID REFERENCES knowledge.harvests (id),
  passage        UUID REFERENCES knowledge.passages (id),
  superseded_by  UUID REFERENCES engine_mysql.k_ps_setup_at (id) DEFERRABLE INITIALLY DEFERRED,
  setup          TEXT CHECK (setup IN ('instrument', 'consumer', 'thread', 'logger', 'meter', 'metric', 'actor', 'object', 'timer')),
  enabled        BOOLEAN,
  timed          BOOLEAN,
  history        BOOLEAN,
  properties     TEXT,
  flags          TEXT,
  volatility     INTEGER,
  documentation  TEXT,
  level          TEXT CHECK (level IN ('none', 'error', 'warn', 'info', 'debug')),
  frequency      INTEGER CHECK (frequency >= 0),
  meter          TEXT,
  metric_type    TEXT,
  num_type       TEXT CHECK (num_type IN ('INTEGER', 'DOUBLE')),
  unit           TEXT,
  description    TEXT,
  timer_name     TEXT,
  CHECK (state <> 'documented' OR passage IS NOT NULL),
  CHECK (state NOT IN ('proven', 'absent') OR harvest IS NOT NULL),
  CHECK (state <> 'contradicted' OR (passage IS NOT NULL AND harvest IS NOT NULL)),
  CHECK ((state = 'absent') = (setup IS NULL)),
  CHECK (state <> 'absent' OR num_nonnulls(enabled, timed, history, properties, flags, volatility, documentation, level, frequency, meter,
                                           metric_type, num_type, unit, description, timer_name) = 0),
  CHECK (superseded_by IS DISTINCT FROM id)
);
COMMENT ON COLUMN engine_mysql.k_ps_setup_at.setup IS 'which setup table it is of: instrument (setup_instruments), consumer, thread, logger, meter, metric (8.4 and later), actor, object, timer (5.7); the subject is named "<setup> <its name>" (instrument wait/io/file/sql/binlog)';
COMMENT ON COLUMN engine_mysql.k_ps_setup_at.enabled IS 'ENABLED on a fresh server; NULL where the setup has none (a logger, a metric, a timer)';
COMMENT ON COLUMN engine_mysql.k_ps_setup_at.timed IS 'TIMED on a fresh server (an instrument, an object); NULL where the build gives none';
COMMENT ON COLUMN engine_mysql.k_ps_setup_at.history IS 'HISTORY on a fresh server (a thread, an actor)';
COMMENT ON COLUMN engine_mysql.k_ps_setup_at.properties IS 'PROPERTIES as the build lists them (an instrument, a thread; 8.0 and later)';
COMMENT ON COLUMN engine_mysql.k_ps_setup_at.flags IS 'FLAGS as the build lists them (an instrument; 8.0 and later)';
COMMENT ON COLUMN engine_mysql.k_ps_setup_at.volatility IS 'VOLATILITY (an instrument, a thread; 8.0 and later)';
COMMENT ON COLUMN engine_mysql.k_ps_setup_at.documentation IS 'what it measures, as the build documents it (an instrument, a thread; 8.0 and later); NULL where none';
COMMENT ON COLUMN engine_mysql.k_ps_setup_at.level IS 'a logger''s LEVEL on a fresh server (8.4 and later)';
COMMENT ON COLUMN engine_mysql.k_ps_setup_at.frequency IS 'a meter''s FREQUENCY in seconds (8.4 and later)';
COMMENT ON COLUMN engine_mysql.k_ps_setup_at.meter IS 'a metric''s meter (8.4 and later)';
COMMENT ON COLUMN engine_mysql.k_ps_setup_at.metric_type IS 'a metric''s METRIC_TYPE as the build gives it (8.4 and later)';
COMMENT ON COLUMN engine_mysql.k_ps_setup_at.num_type IS 'a metric''s NUM_TYPE: INTEGER or DOUBLE (8.4 and later)';
COMMENT ON COLUMN engine_mysql.k_ps_setup_at.unit IS 'a metric''s UNIT, as the build gives it (8.4 and later)';
COMMENT ON COLUMN engine_mysql.k_ps_setup_at.description IS 'a logger''s, meter''s or metric''s DESCRIPTION (8.4 and later)';
COMMENT ON COLUMN engine_mysql.k_ps_setup_at.timer_name IS 'a timer''s TIMER_NAME on a fresh server (5.7''s setup_timers)';
CREATE UNIQUE INDEX k_ps_setup_at_in_force ON engine_mysql.k_ps_setup_at (subject, build) WHERE superseded_by IS NULL;
SELECT cortex.register_global_table('mysql', 'k_ps_setup_at', 'a performance_schema setup entry as of one build');

-- engine_mysql.k_costs_at: an optimizer cost constant as of one build (mysql.server_cost, mysql.engine_cost), as a fresh server has it.
CREATE TABLE engine_mysql.k_costs_at (
  id             UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),
  subject        UUID NOT NULL REFERENCES knowledge.subjects (id),
  build          UUID NOT NULL REFERENCES knowledge.builds (id),
  state          TEXT NOT NULL CHECK (state IN ('proven', 'documented', 'contradicted', 'absent')),
  written_by     UUID NOT NULL REFERENCES knowledge.stage_runs (id),
  harvest        UUID REFERENCES knowledge.harvests (id),
  passage        UUID REFERENCES knowledge.passages (id),
  superseded_by  UUID REFERENCES engine_mysql.k_costs_at (id) DEFERRABLE INITIALLY DEFERRED,
  applies_to     TEXT CHECK (applies_to IN ('server', 'engine')),
  engine_name    TEXT,
  device_type    INTEGER,
  cost_value     TEXT,
  default_value  TEXT,
  comment        TEXT,
  CHECK (state <> 'documented' OR passage IS NOT NULL),
  CHECK (state NOT IN ('proven', 'absent') OR harvest IS NOT NULL),
  CHECK (state <> 'contradicted' OR (passage IS NOT NULL AND harvest IS NOT NULL)),
  CHECK ((state = 'absent') = (applies_to IS NULL)),
  CHECK (state <> 'absent' OR num_nonnulls(engine_name, device_type, cost_value, default_value, comment) = 0),
  CHECK ((applies_to = 'engine') = (engine_name IS NOT NULL AND device_type IS NOT NULL)),
  CHECK (superseded_by IS DISTINCT FROM id)
);
COMMENT ON COLUMN engine_mysql.k_costs_at.applies_to IS 'server (mysql.server_cost) or engine (mysql.engine_cost); the subject is its cost_name';
COMMENT ON COLUMN engine_mysql.k_costs_at.engine_name IS 'an engine cost''s engine_name (default for every engine); NULL for a server cost';
COMMENT ON COLUMN engine_mysql.k_costs_at.device_type IS 'an engine cost''s device_type; NULL for a server cost';
COMMENT ON COLUMN engine_mysql.k_costs_at.cost_value IS 'cost_value on a fresh server, as it prints; NULL where the build uses its default';
COMMENT ON COLUMN engine_mysql.k_costs_at.default_value IS 'default_value as it prints (8.0 and later); NULL where the build does not show it';
COMMENT ON COLUMN engine_mysql.k_costs_at.comment IS 'its comment on a fresh server; NULL where none';
CREATE UNIQUE INDEX k_costs_at_in_force ON engine_mysql.k_costs_at (subject, build) WHERE superseded_by IS NULL;
SELECT cortex.register_global_table('mysql', 'k_costs_at', 'an optimizer cost constant as of one build');

-- engine_mysql.k_innodb_metrics_at: an InnoDB metric as of one build (INFORMATION_SCHEMA.INNODB_METRICS), with whether a fresh server has it enabled.
CREATE TABLE engine_mysql.k_innodb_metrics_at (
  id             UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),
  subject        UUID NOT NULL REFERENCES knowledge.subjects (id),
  build          UUID NOT NULL REFERENCES knowledge.builds (id),
  state          TEXT NOT NULL CHECK (state IN ('proven', 'documented', 'contradicted', 'absent')),
  written_by     UUID NOT NULL REFERENCES knowledge.stage_runs (id),
  harvest        UUID REFERENCES knowledge.harvests (id),
  passage        UUID REFERENCES knowledge.passages (id),
  superseded_by  UUID REFERENCES engine_mysql.k_innodb_metrics_at (id) DEFERRABLE INITIALLY DEFERRED,
  subsystem      TEXT,
  metric_type    TEXT,
  description    TEXT,
  enabled        BOOLEAN,
  CHECK (state <> 'documented' OR passage IS NOT NULL),
  CHECK (state NOT IN ('proven', 'absent') OR harvest IS NOT NULL),
  CHECK (state <> 'contradicted' OR (passage IS NOT NULL AND harvest IS NOT NULL)),
  CHECK ((state = 'absent') = (subsystem IS NULL)),
  CHECK (state <> 'absent' OR num_nonnulls(metric_type, description, enabled) = 0),
  CHECK (superseded_by IS DISTINCT FROM id)
);
COMMENT ON COLUMN engine_mysql.k_innodb_metrics_at.subsystem IS 'the part of InnoDB it counts (SUBSYSTEM)';
COMMENT ON COLUMN engine_mysql.k_innodb_metrics_at.metric_type IS 'its TYPE: counter, value, status_counter, set_owner or set_member';
COMMENT ON COLUMN engine_mysql.k_innodb_metrics_at.description IS 'what it counts, as the build words it (COMMENT)';
COMMENT ON COLUMN engine_mysql.k_innodb_metrics_at.enabled IS 'true when a fresh server of the build has it enabled (STATUS)';
CREATE UNIQUE INDEX k_innodb_metrics_at_in_force ON engine_mysql.k_innodb_metrics_at (subject, build) WHERE superseded_by IS NULL;
SELECT cortex.register_global_table('mysql', 'k_innodb_metrics_at', 'an InnoDB metric as of one build');

-- engine_mysql.k_stopwords_at: a word of InnoDB's default full-text stopword list as of one build (INFORMATION_SCHEMA.INNODB_FT_DEFAULT_STOPWORD).
CREATE TABLE engine_mysql.k_stopwords_at (
  id             UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),
  subject        UUID NOT NULL REFERENCES knowledge.subjects (id),
  build          UUID NOT NULL REFERENCES knowledge.builds (id),
  state          TEXT NOT NULL CHECK (state IN ('proven', 'documented', 'contradicted', 'absent')),
  written_by     UUID NOT NULL REFERENCES knowledge.stage_runs (id),
  harvest        UUID REFERENCES knowledge.harvests (id),
  passage        UUID REFERENCES knowledge.passages (id),
  superseded_by  UUID REFERENCES engine_mysql.k_stopwords_at (id) DEFERRABLE INITIALLY DEFERRED,
  in_default     BOOLEAN,
  CHECK (state <> 'documented' OR passage IS NOT NULL),
  CHECK (state NOT IN ('proven', 'absent') OR harvest IS NOT NULL),
  CHECK (state <> 'contradicted' OR (passage IS NOT NULL AND harvest IS NOT NULL)),
  CHECK ((state = 'absent') = (in_default IS NULL)),
  CHECK (superseded_by IS DISTINCT FROM id)
);
COMMENT ON COLUMN engine_mysql.k_stopwords_at.in_default IS 'true: the build''s default InnoDB full-text stopword list has the word';
CREATE UNIQUE INDEX k_stopwords_at_in_force ON engine_mysql.k_stopwords_at (subject, build) WHERE superseded_by IS NULL;
SELECT cortex.register_global_table('mysql', 'k_stopwords_at', 'a word of InnoDB''s default full-text stopwords as of one build');

-- engine_mysql.k_spatial_systems_at: a spatial reference system the build ships (INFORMATION_SCHEMA.ST_SPATIAL_REFERENCE_SYSTEMS, 8.0 and later), named by its SRID.
CREATE TABLE engine_mysql.k_spatial_systems_at (
  id               UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),
  subject          UUID NOT NULL REFERENCES knowledge.subjects (id),
  build            UUID NOT NULL REFERENCES knowledge.builds (id),
  state            TEXT NOT NULL CHECK (state IN ('proven', 'documented', 'contradicted', 'absent')),
  written_by       UUID NOT NULL REFERENCES knowledge.stage_runs (id),
  harvest          UUID REFERENCES knowledge.harvests (id),
  passage          UUID REFERENCES knowledge.passages (id),
  superseded_by    UUID REFERENCES engine_mysql.k_spatial_systems_at (id) DEFERRABLE INITIALLY DEFERRED,
  srs_name         TEXT,
  organization     TEXT,
  organization_id  BIGINT CHECK (organization_id >= 0),
  definition       TEXT,
  description      TEXT,
  CHECK (state <> 'documented' OR passage IS NOT NULL),
  CHECK (state NOT IN ('proven', 'absent') OR harvest IS NOT NULL),
  CHECK (state <> 'contradicted' OR (passage IS NOT NULL AND harvest IS NOT NULL)),
  CHECK ((state = 'absent') = (srs_name IS NULL)),
  CHECK (state <> 'absent' OR num_nonnulls(organization, organization_id, definition, description) = 0),
  CHECK (superseded_by IS DISTINCT FROM id)
);
COMMENT ON COLUMN engine_mysql.k_spatial_systems_at.srs_name IS 'SRS_NAME as the build gives it; the subject is its SRS_ID';
COMMENT ON COLUMN engine_mysql.k_spatial_systems_at.organization IS 'ORGANIZATION that defines it (EPSG); NULL where none';
COMMENT ON COLUMN engine_mysql.k_spatial_systems_at.organization_id IS 'ORGANIZATION_COORDSYS_ID; NULL where none';
COMMENT ON COLUMN engine_mysql.k_spatial_systems_at.definition IS 'DEFINITION, exactly as the build gives it';
COMMENT ON COLUMN engine_mysql.k_spatial_systems_at.description IS 'DESCRIPTION; NULL where none';
CREATE UNIQUE INDEX k_spatial_systems_at_in_force ON engine_mysql.k_spatial_systems_at (subject, build) WHERE superseded_by IS NULL;
SELECT cortex.register_global_table('mysql', 'k_spatial_systems_at', 'a spatial reference system the build ships');

-- engine_mysql.k_units_at: a unit of measure as of one build (INFORMATION_SCHEMA.ST_UNITS_OF_MEASURE, 8.0 and later).
CREATE TABLE engine_mysql.k_units_at (
  id                 UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),
  subject            UUID NOT NULL REFERENCES knowledge.subjects (id),
  build              UUID NOT NULL REFERENCES knowledge.builds (id),
  state              TEXT NOT NULL CHECK (state IN ('proven', 'documented', 'contradicted', 'absent')),
  written_by         UUID NOT NULL REFERENCES knowledge.stage_runs (id),
  harvest            UUID REFERENCES knowledge.harvests (id),
  passage            UUID REFERENCES knowledge.passages (id),
  superseded_by      UUID REFERENCES engine_mysql.k_units_at (id) DEFERRABLE INITIALLY DEFERRED,
  unit_type          TEXT,
  conversion_factor  TEXT,
  description        TEXT,
  CHECK (state <> 'documented' OR passage IS NOT NULL),
  CHECK (state NOT IN ('proven', 'absent') OR harvest IS NOT NULL),
  CHECK (state <> 'contradicted' OR (passage IS NOT NULL AND harvest IS NOT NULL)),
  CHECK ((state = 'absent') = (unit_type IS NULL)),
  CHECK (state <> 'absent' OR num_nonnulls(conversion_factor, description) = 0),
  CHECK (superseded_by IS DISTINCT FROM id)
);
COMMENT ON COLUMN engine_mysql.k_units_at.unit_type IS 'UNIT_TYPE as the build gives it (LINEAR); the subject is its UNIT_NAME';
COMMENT ON COLUMN engine_mysql.k_units_at.conversion_factor IS 'CONVERSION_FACTOR to the metre, exactly as the build prints it';
COMMENT ON COLUMN engine_mysql.k_units_at.description IS 'DESCRIPTION as the build gives it';
CREATE UNIQUE INDEX k_units_at_in_force ON engine_mysql.k_units_at (subject, build) WHERE superseded_by IS NULL;
SELECT cortex.register_global_table('mysql', 'k_units_at', 'a unit of measure as of one build');

-- engine_mysql.k_optimizer_switches_at: a flag of optimizer_switch as of one build, on or off on a fresh server.
CREATE TABLE engine_mysql.k_optimizer_switches_at (
  id             UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),
  subject        UUID NOT NULL REFERENCES knowledge.subjects (id),
  build          UUID NOT NULL REFERENCES knowledge.builds (id),
  state          TEXT NOT NULL CHECK (state IN ('proven', 'documented', 'contradicted', 'absent')),
  written_by     UUID NOT NULL REFERENCES knowledge.stage_runs (id),
  harvest        UUID REFERENCES knowledge.harvests (id),
  passage        UUID REFERENCES knowledge.passages (id),
  superseded_by  UUID REFERENCES engine_mysql.k_optimizer_switches_at (id) DEFERRABLE INITIALLY DEFERRED,
  default_on     BOOLEAN,
  CHECK (state <> 'documented' OR passage IS NOT NULL),
  CHECK (state NOT IN ('proven', 'absent') OR harvest IS NOT NULL),
  CHECK (state <> 'contradicted' OR (passage IS NOT NULL AND harvest IS NOT NULL)),
  CHECK ((state = 'absent') = (default_on IS NULL)),
  CHECK (superseded_by IS DISTINCT FROM id)
);
COMMENT ON COLUMN engine_mysql.k_optimizer_switches_at.default_on IS 'true when the flag is on in a fresh server''s @@GLOBAL.optimizer_switch';
CREATE UNIQUE INDEX k_optimizer_switches_at_in_force ON engine_mysql.k_optimizer_switches_at (subject, build) WHERE superseded_by IS NULL;
SELECT cortex.register_global_table('mysql', 'k_optimizer_switches_at', 'an optimizer_switch flag as of one build');

-- engine_mysql.k_builtin_routines_at: a procedure or function a fresh server of one build ships in sys or mysql (INFORMATION_SCHEMA.ROUTINES), named schema.routine.
CREATE TABLE engine_mysql.k_builtin_routines_at (
  id             UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),
  subject        UUID NOT NULL REFERENCES knowledge.subjects (id),
  build          UUID NOT NULL REFERENCES knowledge.builds (id),
  state          TEXT NOT NULL CHECK (state IN ('proven', 'documented', 'contradicted', 'absent')),
  written_by     UUID NOT NULL REFERENCES knowledge.stage_runs (id),
  harvest        UUID REFERENCES knowledge.harvests (id),
  passage        UUID REFERENCES knowledge.passages (id),
  superseded_by  UUID REFERENCES engine_mysql.k_builtin_routines_at (id) DEFERRABLE INITIALLY DEFERRED,
  routine_type   TEXT CHECK (routine_type IN ('PROCEDURE', 'FUNCTION')),
  returns        TEXT,
  security       TEXT CHECK (security IN ('DEFINER', 'INVOKER')),
  definer        TEXT,
  data_access    TEXT CHECK (data_access IN ('CONTAINS SQL', 'NO SQL', 'READS SQL DATA', 'MODIFIES SQL DATA')),
  deterministic  BOOLEAN,
  CHECK (state <> 'documented' OR passage IS NOT NULL),
  CHECK (state NOT IN ('proven', 'absent') OR harvest IS NOT NULL),
  CHECK (state <> 'contradicted' OR (passage IS NOT NULL AND harvest IS NOT NULL)),
  CHECK ((state = 'absent') = (routine_type IS NULL)),
  CHECK (state <> 'absent' OR num_nonnulls(returns, security, definer, data_access, deterministic) = 0),
  CHECK (superseded_by IS DISTINCT FROM id)
);
COMMENT ON COLUMN engine_mysql.k_builtin_routines_at.routine_type IS 'PROCEDURE or FUNCTION';
COMMENT ON COLUMN engine_mysql.k_builtin_routines_at.returns IS 'a function''s return type as the build gives it (DTD_IDENTIFIER); NULL for a procedure';
COMMENT ON COLUMN engine_mysql.k_builtin_routines_at.security IS 'SQL SECURITY: DEFINER or INVOKER';
COMMENT ON COLUMN engine_mysql.k_builtin_routines_at.definer IS 'its DEFINER as the build ships it (mysql.sys@localhost)';
COMMENT ON COLUMN engine_mysql.k_builtin_routines_at.data_access IS 'its SQL data access as declared: CONTAINS SQL, NO SQL, READS SQL DATA or MODIFIES SQL DATA';
COMMENT ON COLUMN engine_mysql.k_builtin_routines_at.deterministic IS 'true when declared DETERMINISTIC';
CREATE UNIQUE INDEX k_builtin_routines_at_in_force ON engine_mysql.k_builtin_routines_at (subject, build) WHERE superseded_by IS NULL;
SELECT cortex.register_global_table('mysql', 'k_builtin_routines_at', 'a routine a fresh server ships in sys or mysql as of one build');

-- engine_mysql.k_sys_config_at: a setting of the sys schema as a fresh server of one build ships it (sys.sys_config).
CREATE TABLE engine_mysql.k_sys_config_at (
  id             UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),
  subject        UUID NOT NULL REFERENCES knowledge.subjects (id),
  build          UUID NOT NULL REFERENCES knowledge.builds (id),
  state          TEXT NOT NULL CHECK (state IN ('proven', 'documented', 'contradicted', 'absent')),
  written_by     UUID NOT NULL REFERENCES knowledge.stage_runs (id),
  harvest        UUID REFERENCES knowledge.harvests (id),
  passage        UUID REFERENCES knowledge.passages (id),
  superseded_by  UUID REFERENCES engine_mysql.k_sys_config_at (id) DEFERRABLE INITIALLY DEFERRED,
  default_value  TEXT,
  CHECK (state <> 'documented' OR passage IS NOT NULL),
  CHECK (state NOT IN ('proven', 'absent') OR harvest IS NOT NULL),
  CHECK (state <> 'contradicted' OR (passage IS NOT NULL AND harvest IS NOT NULL)),
  CHECK ((state = 'absent') = (default_value IS NULL)),
  CHECK (superseded_by IS DISTINCT FROM id)
);
COMMENT ON COLUMN engine_mysql.k_sys_config_at.default_value IS 'its value on a fresh server (sys.sys_config.value); the subject is its variable';
CREATE UNIQUE INDEX k_sys_config_at_in_force ON engine_mysql.k_sys_config_at (subject, build) WHERE superseded_by IS NULL;
SELECT cortex.register_global_table('mysql', 'k_sys_config_at', 'a setting of the sys schema as of one build');

-- engine_mysql.k_account_grants_at: a grant a fresh server of one build holds for the accounts it ships (INFORMATION_SCHEMA.USER_, SCHEMA_ and TABLE_PRIVILEGES, mysql.global_grants), named grantee privilege ON object.
CREATE TABLE engine_mysql.k_account_grants_at (
  id             UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),
  subject        UUID NOT NULL REFERENCES knowledge.subjects (id),
  build          UUID NOT NULL REFERENCES knowledge.builds (id),
  state          TEXT NOT NULL CHECK (state IN ('proven', 'documented', 'contradicted', 'absent')),
  written_by     UUID NOT NULL REFERENCES knowledge.stage_runs (id),
  harvest        UUID REFERENCES knowledge.harvests (id),
  passage        UUID REFERENCES knowledge.passages (id),
  superseded_by  UUID REFERENCES engine_mysql.k_account_grants_at (id) DEFERRABLE INITIALLY DEFERRED,
  grantee        TEXT,
  on_object      TEXT,
  privilege      TEXT,
  grantable      BOOLEAN,
  CHECK (state <> 'documented' OR passage IS NOT NULL),
  CHECK (state NOT IN ('proven', 'absent') OR harvest IS NOT NULL),
  CHECK (state <> 'contradicted' OR (passage IS NOT NULL AND harvest IS NOT NULL)),
  CHECK ((state = 'absent') = (grantee IS NULL)),
  CHECK (state <> 'absent' OR num_nonnulls(on_object, privilege, grantable) = 0),
  CHECK (state = 'absent' OR num_nonnulls(on_object, privilege, grantable) = 3),
  CHECK (superseded_by IS DISTINCT FROM id)
);
COMMENT ON COLUMN engine_mysql.k_account_grants_at.grantee IS 'the account, as the build writes it (''mysql.sys''@''localhost'')';
COMMENT ON COLUMN engine_mysql.k_account_grants_at.on_object IS 'what it is granted on: *.*, a schema.*, or a schema.table';
COMMENT ON COLUMN engine_mysql.k_account_grants_at.privilege IS 'the privilege, as the build names it (SELECT, SYSTEM_USER)';
COMMENT ON COLUMN engine_mysql.k_account_grants_at.grantable IS 'true when held WITH GRANT OPTION';
CREATE UNIQUE INDEX k_account_grants_at_in_force ON engine_mysql.k_account_grants_at (subject, build) WHERE superseded_by IS NULL;
SELECT cortex.register_global_table('mysql', 'k_account_grants_at', 'a grant a fresh server holds as of one build');

-- engine_mysql.k_startup_options_at: a command-line option of one build's server (mysqld --verbose --help), with its default.
CREATE TABLE engine_mysql.k_startup_options_at (
  id             UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),
  subject        UUID NOT NULL REFERENCES knowledge.subjects (id),
  build          UUID NOT NULL REFERENCES knowledge.builds (id),
  state          TEXT NOT NULL CHECK (state IN ('proven', 'documented', 'contradicted', 'absent')),
  written_by     UUID NOT NULL REFERENCES knowledge.stage_runs (id),
  harvest        UUID REFERENCES knowledge.harvests (id),
  passage        UUID REFERENCES knowledge.passages (id),
  superseded_by  UUID REFERENCES engine_mysql.k_startup_options_at (id) DEFERRABLE INITIALLY DEFERRED,
  argument       TEXT CHECK (argument IN ('none', 'number', 'name')),
  default_value  TEXT,
  description    TEXT,
  is_variable    BOOLEAN,
  CHECK (state <> 'documented' OR passage IS NOT NULL),
  CHECK (state NOT IN ('proven', 'absent') OR harvest IS NOT NULL),
  CHECK (state <> 'contradicted' OR (passage IS NOT NULL AND harvest IS NOT NULL)),
  CHECK ((state = 'absent') = (argument IS NULL)),
  CHECK (state <> 'absent' OR num_nonnulls(default_value, description, is_variable) = 0),
  CHECK (superseded_by IS DISTINCT FROM id)
);
COMMENT ON COLUMN engine_mysql.k_startup_options_at.argument IS 'what it takes: none (a switch), number (--name=#) or name (--name=name); the subject is its name as mysqld writes it (admin-port)';
COMMENT ON COLUMN engine_mysql.k_startup_options_at.default_value IS 'its value after reading options on a fresh server, as mysqld prints it; NULL where it prints (No default value)';
COMMENT ON COLUMN engine_mysql.k_startup_options_at.description IS 'what it does, as mysqld words it';
COMMENT ON COLUMN engine_mysql.k_startup_options_at.is_variable IS 'true when the build also has it as a system variable (its dashes read as underscores)';
CREATE UNIQUE INDEX k_startup_options_at_in_force ON engine_mysql.k_startup_options_at (subject, build) WHERE superseded_by IS NULL;
SELECT cortex.register_global_table('mysql', 'k_startup_options_at', 'a command-line option of one build''s server');

-- each table's comment, and the comments of the columns every fact table shares
COMMENT ON TABLE engine_mysql.k_variables_at IS 'a system variable as of one build: its defaults, scope, range, where its value comes from, and the probe runs that proved whether it changes while the server runs';
COMMENT ON TABLE engine_mysql.k_privileges_at IS 'a privilege as of one build, as SHOW PRIVILEGES lists it';
COMMENT ON TABLE engine_mysql.k_keywords_at IS 'a word as of one build, reserved or not: from INFORMATION_SCHEMA.KEYWORDS on 8.0 and later; 5.7 has no such table and its probe is not built';
COMMENT ON TABLE engine_mysql.k_charsets_at IS 'a character set as of one build, as INFORMATION_SCHEMA.CHARACTER_SETS lists it';
COMMENT ON TABLE engine_mysql.k_collations_at IS 'a collation as of one build, as INFORMATION_SCHEMA.COLLATIONS lists it';
COMMENT ON TABLE engine_mysql.k_storage_engines_at IS 'a storage engine as of one build, as INFORMATION_SCHEMA.ENGINES lists it';
COMMENT ON TABLE engine_mysql.k_plugins_at IS 'a server plugin as of one build, as INFORMATION_SCHEMA.PLUGINS lists it on a fresh server';
COMMENT ON TABLE engine_mysql.k_sql_mode_flags_at IS 'a sql_mode flag as of one build: accepted or not, and part of the default mode or not';
COMMENT ON TABLE engine_mysql.k_errors_at IS 'a server error as of one build: its number, SQLSTATE and message as the server words it';
COMMENT ON TABLE engine_mysql.k_functions_at IS 'a function as of one build: there or not, deprecated or not';
COMMENT ON TABLE engine_mysql.k_types_at IS 'a data type as of one build: there or not, deprecated or not, and what it is read back as';
COMMENT ON TABLE engine_mysql.k_components_at IS 'a server component as of one build (8.0 and later), as mysql.component lists it on a fresh server';
COMMENT ON TABLE engine_mysql.k_status_variables_at IS 'a status variable as of one build: there or not, global or session, as SHOW STATUS lists it';
COMMENT ON TABLE engine_mysql.k_accounts_at IS 'an account a fresh server of one build ships with, with its plugin and whether it is locked';
COMMENT ON TABLE engine_mysql.k_time_zones_at IS 'a named time zone as of one build: loaded on a fresh server or not';
COMMENT ON TABLE engine_mysql.k_limits_at IS 'a hard limit as of one build, with its value and unit, proven by a probe at it and one past it, or documented';
COMMENT ON TABLE engine_mysql.k_syntax_at IS 'a statement or clause as of one build, accepted or refused by the build''s own server, and its effect';
COMMENT ON TABLE engine_mysql.k_catalog_columns_at IS 'a column of the server''s own catalog as of one build, so a reader asks each version only what it has';
COMMENT ON TABLE engine_mysql.k_help_topics_at IS 'a topic of the server''s own help as of one build: its category, text, example, manual page and keywords, exactly as the build ships them';
COMMENT ON TABLE engine_mysql.k_ps_setup_at IS 'a performance_schema setup entry as of one build (instrument, consumer, thread, logger, meter, metric, actor, object, timer), as a fresh server has it';
COMMENT ON TABLE engine_mysql.k_costs_at IS 'an optimizer cost constant as of one build (mysql.server_cost, mysql.engine_cost), with its value on a fresh server and its default';
COMMENT ON TABLE engine_mysql.k_innodb_metrics_at IS 'an InnoDB metric as of one build (INFORMATION_SCHEMA.INNODB_METRICS), with whether a fresh server has it enabled; its counts are live, never kept';
COMMENT ON TABLE engine_mysql.k_stopwords_at IS 'a word of InnoDB''s default full-text stopword list as of one build';
COMMENT ON TABLE engine_mysql.k_spatial_systems_at IS 'a spatial reference system the build ships (8.0 and later), named by its SRID';
COMMENT ON TABLE engine_mysql.k_units_at IS 'a unit of measure as of one build (8.0 and later), with its conversion factor';
COMMENT ON TABLE engine_mysql.k_optimizer_switches_at IS 'a flag of optimizer_switch as of one build, on or off on a fresh server';
COMMENT ON TABLE engine_mysql.k_builtin_routines_at IS 'a procedure or function a fresh server of one build ships in sys or mysql, named schema.routine';
COMMENT ON TABLE engine_mysql.k_sys_config_at IS 'a setting of the sys schema as a fresh server of one build ships it';
COMMENT ON TABLE engine_mysql.k_account_grants_at IS 'a grant a fresh server of one build holds for the accounts it ships, named grantee privilege ON object';
COMMENT ON TABLE engine_mysql.k_startup_options_at IS 'a command-line option of one build''s server (mysqld --verbose --help), what it takes and its default';
DO $$
DECLARE
  t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['k_privileges_at', 'k_keywords_at', 'k_charsets_at', 'k_collations_at', 'k_storage_engines_at',
                           'k_plugins_at', 'k_sql_mode_flags_at', 'k_errors_at', 'k_functions_at', 'k_types_at',
                           'k_components_at', 'k_status_variables_at', 'k_accounts_at', 'k_time_zones_at', 'k_limits_at',
                           'k_syntax_at', 'k_catalog_columns_at', 'k_help_topics_at', 'k_ps_setup_at', 'k_costs_at',
                           'k_innodb_metrics_at', 'k_stopwords_at', 'k_spatial_systems_at', 'k_units_at',
                           'k_optimizer_switches_at', 'k_builtin_routines_at', 'k_sys_config_at', 'k_account_grants_at',
                           'k_startup_options_at'] LOOP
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
