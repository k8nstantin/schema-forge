-- The cortex's version 6: the app's way in (task SF-88, step 1; decision connection-profiles). A connection is its
-- engine's: the cortex keeps only that it exists (cortex.workspace_connections), and the engine where the source is and
-- how it signs in, in a table of its own namespace that extends that row, written by its own service account. A
-- connection's tests, a read's choice of what to read, and each read with its steps and counts are the cortex's. And a
-- reference to an object a read left out is kept by its name (decision exact-migration): a foreign key's table and
-- columns, a dependency's object. A design's deletion rings the bell, and cortex.undo reads an image logged before a
-- column was added through the table's present type. Every statement adds or replaces; the one check replaced is met by
-- every existing row (rule the-schema-grows-by-versions).

-- the plugin contract: a plugin's table may extend a workspace's connection
ALTER TABLE cortex.plugin_tables DROP CONSTRAINT plugin_tables_extends_check;
ALTER TABLE cortex.plugin_tables ADD CONSTRAINT plugin_tables_extends_check
  CHECK (extends IN ('namespaces', 'objects', 'columns', 'indexes', 'index_parts', 'constraints', 'constraint_columns', 'workspace_connections'));

-- the engines whose plugin's service account is asking: the fence of a connection, as cortex.designs_of is a design's
CREATE FUNCTION cortex.engines_of(asking name) RETURNS SETOF text LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, cortex AS $$
  SELECT e.id FROM cortex.engines e JOIN cortex.plugins p ON p.id = e.plugin WHERE p.account = engines_of.asking
$$;
COMMENT ON FUNCTION cortex.engines_of(name) IS 'the engines whose plugin''s service account is asking: the fence of a workspace''s connections, worked out once per statement';
REVOKE ALL ON FUNCTION cortex.engines_of(name) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION cortex.engines_of(name) TO cortex_service, cortex_agent, cortex_reader;

-- the connections: the workspace's, never a design's, never logged
CREATE TABLE cortex.workspace_connections (
  id          UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),
  name        TEXT NOT NULL UNIQUE CHECK (length(name) BETWEEN 1 AND 100),
  engine      TEXT NOT NULL REFERENCES cortex.engines (id),
  comment     TEXT,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX workspace_connections_engine ON cortex.workspace_connections (engine);
COMMENT ON TABLE cortex.workspace_connections IS 'every connection of the workspace to a source, never a design''s: that it exists and its engine; where the source is and how it signs in are the engine''s, a row of its own table with the same id';
COMMENT ON COLUMN cortex.workspace_connections.id IS 'a UUIDv7 made with its row: how everything names the connection, the engine''s row among them';
COMMENT ON COLUMN cortex.workspace_connections.name IS 'as people call it (shop on the laptop); unique in the workspace';
COMMENT ON COLUMN cortex.workspace_connections.engine IS 'the engine the person picked, whose plugin owns everything else of the connection (mysql)';
COMMENT ON COLUMN cortex.workspace_connections.comment IS 'what it is for, in a sentence or two';
COMMENT ON COLUMN cortex.workspace_connections.created_at IS 'when it was made';

-- fenced by engine, for reading and writing alike: an engine's service account sees and writes its own engine's
-- connections alone; the cortex's accounts see every one (decision fence-per-statement: one uncorrelated subquery)
ALTER TABLE cortex.workspace_connections ENABLE ROW LEVEL SECURITY;
CREATE POLICY everyone ON cortex.workspace_connections TO cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);
CREATE POLICY own_engine ON cortex.workspace_connections TO PUBLIC
  USING (engine IN (SELECT cortex.engines_of(current_user))) WITH CHECK (engine IN (SELECT cortex.engines_of(current_user)));

-- a connection's tests: written whole when one ends, by the app
CREATE TABLE cortex.connection_tests (
  id              UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),
  connection      UUID NOT NULL REFERENCES cortex.workspace_connections (id) ON DELETE CASCADE,
  tested_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
  passed          BOOLEAN NOT NULL,
  source_version  TEXT
);
CREATE INDEX connection_tests_connection ON cortex.connection_tests (connection, tested_at);
COMMENT ON TABLE cortex.connection_tests IS 'every test of a connection, written whole when it ends: whether it passed and the version the source gave';
COMMENT ON COLUMN cortex.connection_tests.id IS 'a UUIDv7 made with its row';
COMMENT ON COLUMN cortex.connection_tests.connection IS 'the connection tested';
COMMENT ON COLUMN cortex.connection_tests.tested_at IS 'when it ran';
COMMENT ON COLUMN cortex.connection_tests.passed IS 'true when every step passed or warned';
COMMENT ON COLUMN cortex.connection_tests.source_version IS 'the version the source gave, as it gave it; NULL when it was not reached';

CREATE TABLE cortex.connection_test_steps (
  id        UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),
  test      UUID NOT NULL REFERENCES cortex.connection_tests (id) ON DELETE CASCADE,
  position  INTEGER NOT NULL CHECK (position BETWEEN 1 AND 5),
  step      TEXT NOT NULL CHECK (step IN ('reach', 'secure', 'sign_in', 'version', 'rights')),
  outcome   TEXT NOT NULL CHECK (outcome IN ('passed', 'warned', 'failed', 'skipped')),
  said      TEXT NOT NULL CHECK (length(said) >= 1),
  UNIQUE (test, position)
);
COMMENT ON TABLE cortex.connection_test_steps IS 'the five steps of a connection''s test, every engine''s, each with its outcome and what it said';
COMMENT ON COLUMN cortex.connection_test_steps.id IS 'a UUIDv7 made with its row';
COMMENT ON COLUMN cortex.connection_test_steps.test IS 'the test';
COMMENT ON COLUMN cortex.connection_test_steps.position IS 'its place in the test: 1 first';
COMMENT ON COLUMN cortex.connection_test_steps.step IS 'which of the five: reach, secure, sign_in, version, rights';
COMMENT ON COLUMN cortex.connection_test_steps.outcome IS 'passed, warned, failed, or skipped after a step that failed';
COMMENT ON COLUMN cortex.connection_test_steps.said IS 'what it found, in words, never a secret';

-- what a read reads: everything, or the kinds and objects chosen; never updated, a new choice a new row
CREATE TABLE cortex.read_scopes (
  id          UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),
  connection  UUID NOT NULL REFERENCES cortex.workspace_connections (id) ON DELETE CASCADE,
  everything  BOOLEAN NOT NULL,
  made_at     TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX read_scopes_connection ON cortex.read_scopes (connection);
COMMENT ON TABLE cortex.read_scopes IS 'a choice of what to read from a connection: everything, or the kinds and objects chosen; never changed, a new choice is a new row';
COMMENT ON COLUMN cortex.read_scopes.id IS 'a UUIDv7 made with its row';
COMMENT ON COLUMN cortex.read_scopes.connection IS 'the connection it reads';
COMMENT ON COLUMN cortex.read_scopes.everything IS 'true: every object the engine reads at the server''s version, with no kinds and no objects';
COMMENT ON COLUMN cortex.read_scopes.made_at IS 'when it was chosen';

CREATE TABLE cortex.read_scope_kinds (
  id     UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),
  scope  UUID NOT NULL REFERENCES cortex.read_scopes (id) ON DELETE CASCADE,
  kind   TEXT NOT NULL REFERENCES cortex.object_kinds (id),
  UNIQUE (scope, kind)
);
COMMENT ON TABLE cortex.read_scope_kinds IS 'the kinds a choice reads; none: every kind';
COMMENT ON COLUMN cortex.read_scope_kinds.id IS 'a UUIDv7 made with its row';
COMMENT ON COLUMN cortex.read_scope_kinds.scope IS 'the choice';
COMMENT ON COLUMN cortex.read_scope_kinds.kind IS 'a kind, as cortex.object_kinds names it (mysql/table)';

CREATE TABLE cortex.read_scope_objects (
  id         UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),
  scope      UUID NOT NULL REFERENCES cortex.read_scopes (id) ON DELETE CASCADE,
  kind       TEXT REFERENCES cortex.object_kinds (id),
  namespace  TEXT CHECK (length(namespace) >= 1),
  name       TEXT CHECK (length(name) >= 1),
  pattern    TEXT CHECK (length(pattern) >= 1),
  CHECK (num_nonnulls(name, pattern) = 1),
  CHECK ((kind IS NOT NULL) = (name IS NOT NULL))
);
CREATE INDEX read_scope_objects_scope ON cortex.read_scope_objects (scope);
COMMENT ON TABLE cortex.read_scope_objects IS 'the objects a choice reads, each by its name or a pattern; none: every object; a whole database is its namespace with the pattern %';
COMMENT ON COLUMN cortex.read_scope_objects.id IS 'a UUIDv7 made with its row';
COMMENT ON COLUMN cortex.read_scope_objects.scope IS 'the choice';
COMMENT ON COLUMN cortex.read_scope_objects.kind IS 'the kind of the object named, since a table and a procedure may share a name (mysql/table); NULL with a pattern, which matches every kind chosen';
COMMENT ON COLUMN cortex.read_scope_objects.namespace IS 'the database that holds it; NULL for an object of the server itself, which no database holds (an account, a role, a tablespace)';
COMMENT ON COLUMN cortex.read_scope_objects.name IS 'the object''s name, as the server holds it; exactly one of name and pattern';
COMMENT ON COLUMN cortex.read_scope_objects.pattern IS 'a LIKE pattern of names; exactly one of name and pattern';

-- a choice of everything holds no kinds and no objects, refused at commit whoever writes them
CREATE FUNCTION cortex.check_read_scope_part() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, cortex AS $$
BEGIN
  IF EXISTS (SELECT 1 FROM cortex.read_scopes WHERE id = NEW.scope AND everything) THEN
    RAISE EXCEPTION 'read scope % reads everything: it holds no kinds and no objects', NEW.scope USING ERRCODE = 'check_violation';
  END IF;
  RETURN NULL;
END $$;
COMMENT ON FUNCTION cortex.check_read_scope_part() IS 'refuses, at commit, a kind or an object of a choice that reads everything';
REVOKE ALL ON FUNCTION cortex.check_read_scope_part() FROM PUBLIC;
CREATE CONSTRAINT TRIGGER check_read_scope_part AFTER INSERT OR UPDATE ON cortex.read_scope_kinds
  DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION cortex.check_read_scope_part();
CREATE CONSTRAINT TRIGGER check_read_scope_part AFTER INSERT OR UPDATE ON cortex.read_scope_objects
  DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION cortex.check_read_scope_part();

-- a design's connection and its newest choice, so a later read asks the same
CREATE TABLE cortex.workspace_design_connections (
  design      UUID NOT NULL PRIMARY KEY REFERENCES cortex.designs (id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
  connection  UUID NOT NULL REFERENCES cortex.workspace_connections (id) ON DELETE CASCADE,
  scope       UUID NOT NULL REFERENCES cortex.read_scopes (id) ON DELETE CASCADE,
  updated_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX workspace_design_connections_connection ON cortex.workspace_design_connections (connection);
CREATE INDEX workspace_design_connections_scope ON cortex.workspace_design_connections (scope);
COMMENT ON TABLE cortex.workspace_design_connections IS 'the connection a design is read from and its newest choice, so a later read asks the same';
COMMENT ON COLUMN cortex.workspace_design_connections.design IS 'the design';
COMMENT ON COLUMN cortex.workspace_design_connections.connection IS 'the connection it is read from';
COMMENT ON COLUMN cortex.workspace_design_connections.scope IS 'its newest choice of what to read';
COMMENT ON COLUMN cortex.workspace_design_connections.updated_at IS 'when it was last set';

-- every read of a source into a design; not logged, so it stays when its import turn is undone
CREATE TABLE cortex.source_reads (
  id               UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),
  design           UUID NOT NULL REFERENCES cortex.designs (id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
  connection       UUID REFERENCES cortex.workspace_connections (id) ON DELETE SET NULL,
  scope            UUID REFERENCES cortex.read_scopes (id) ON DELETE SET NULL,
  turn             UUID,
  started_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
  ended_at         TIMESTAMPTZ,
  outcome          TEXT NOT NULL DEFAULT 'running' CHECK (outcome IN ('running', 'stored', 'failed')),
  source_version   TEXT,
  flavor           TEXT,
  source_identity  TEXT,
  account          TEXT,
  connections      INTEGER NOT NULL CHECK (connections >= 1),
  objects          INTEGER CHECK (objects >= 0),
  statements       INTEGER CHECK (statements >= 0),
  error            TEXT,
  UNIQUE (design, id),
  CHECK ((outcome = 'running') = (ended_at IS NULL)),
  CHECK (outcome <> 'stored' OR turn IS NOT NULL),
  FOREIGN KEY (design, turn) REFERENCES cortex.turns (design, id) DEFERRABLE INITIALLY DEFERRED
);
-- one read runs per connection, held by the database
CREATE UNIQUE INDEX source_reads_one_running ON cortex.source_reads (connection) WHERE outcome = 'running';
CREATE INDEX source_reads_connection ON cortex.source_reads (connection);
CREATE INDEX source_reads_scope ON cortex.source_reads (scope);
CREATE INDEX source_reads_turn ON cortex.source_reads (design, turn);
COMMENT ON TABLE cortex.source_reads IS 'every read of a source into a design, as it runs and once it ended: what the source gave and how it went; never logged, so it outlives its connection and its import turn''s undo';
COMMENT ON COLUMN cortex.source_reads.id IS 'a UUIDv7 made with its row';
COMMENT ON COLUMN cortex.source_reads.design IS 'the design it reads into';
COMMENT ON COLUMN cortex.source_reads.connection IS 'the connection it read; NULL once that connection is removed, the read kept';
COMMENT ON COLUMN cortex.source_reads.scope IS 'what it was asked to read; NULL once its connection is removed';
COMMENT ON COLUMN cortex.source_reads.turn IS 'its import turn: NULL from the moment it claims its connection until the turn opens, never NULL once stored';
COMMENT ON COLUMN cortex.source_reads.started_at IS 'when it began';
COMMENT ON COLUMN cortex.source_reads.ended_at IS 'when it ended; NULL while it runs';
COMMENT ON COLUMN cortex.source_reads.outcome IS 'running, stored, or failed';
COMMENT ON COLUMN cortex.source_reads.source_version IS 'the version the source gave, as it gave it';
COMMENT ON COLUMN cortex.source_reads.flavor IS 'the flavor the engine found it to be';
COMMENT ON COLUMN cortex.source_reads.source_identity IS 'the source''s own identity as it gives it (MySQL: @@server_uuid), so two reads of one system are known as one; NULL for a source that gives none';
COMMENT ON COLUMN cortex.source_reads.account IS 'the account it read as, as the source named it';
COMMENT ON COLUMN cortex.source_reads.connections IS 'how many connections to the source it held at once';
COMMENT ON COLUMN cortex.source_reads.objects IS 'how many objects it stored';
COMMENT ON COLUMN cortex.source_reads.statements IS 'how many statements it sent the source';
COMMENT ON COLUMN cortex.source_reads.error IS 'where and why it failed, in words, never a secret; NULL unless it failed';

-- a connection is not removed while a read of it runs (the read's ON DELETE SET NULL would let the delete through)
CREATE FUNCTION cortex.check_connection_not_read() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, cortex AS $$
DECLARE
  r uuid := (SELECT id FROM cortex.source_reads WHERE connection = OLD.id AND outcome = 'running' LIMIT 1);
BEGIN
  IF r IS NOT NULL THEN
    RAISE EXCEPTION 'connection % is being read (source read %): remove it once the read ends', OLD.name, r USING ERRCODE = 'object_in_use';
  END IF;
  RETURN OLD;
END $$;
COMMENT ON FUNCTION cortex.check_connection_not_read() IS 'refuses to remove a connection while a read of it runs, naming the read: runs as the cortex''s owner, since the engine''s account that removes a connection may not read the reads';
REVOKE ALL ON FUNCTION cortex.check_connection_not_read() FROM PUBLIC;
CREATE TRIGGER check_connection_not_read BEFORE DELETE ON cortex.workspace_connections FOR EACH ROW EXECUTE FUNCTION cortex.check_connection_not_read();

CREATE TABLE cortex.source_read_steps (
  id              UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),
  design          UUID NOT NULL REFERENCES cortex.designs (id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
  read            UUID NOT NULL,
  position        INTEGER NOT NULL CHECK (position >= 1),
  step            TEXT NOT NULL CHECK (step ~ '^[a-z][a-z0-9_]*$'),
  name            TEXT NOT NULL CHECK (length(name) >= 1),
  state           TEXT NOT NULL DEFAULT 'running' CHECK (state IN ('running', 'done', 'skipped', 'failed')),
  why             TEXT,
  statements      INTEGER NOT NULL DEFAULT 0 CHECK (statements >= 0),
  last_statement  TEXT,
  started_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
  ended_at        TIMESTAMPTZ,
  UNIQUE (design, id),
  UNIQUE (read, position),
  CHECK ((state = 'running') = (ended_at IS NULL)),
  FOREIGN KEY (design, read) REFERENCES cortex.source_reads (design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED
);
CREATE INDEX source_read_steps_read ON cortex.source_read_steps (design, read);
COMMENT ON TABLE cortex.source_read_steps IS 'the steps of a read, as its engine declares them, each as it went';
COMMENT ON COLUMN cortex.source_read_steps.id IS 'a UUIDv7 made with its row';
COMMENT ON COLUMN cortex.source_read_steps.design IS 'the design';
COMMENT ON COLUMN cortex.source_read_steps.read IS 'the read';
COMMENT ON COLUMN cortex.source_read_steps.position IS 'its place in the read: 1 first';
COMMENT ON COLUMN cortex.source_read_steps.step IS 'the engine''s id for the step';
COMMENT ON COLUMN cortex.source_read_steps.name IS 'the step, in words people understand';
COMMENT ON COLUMN cortex.source_read_steps.state IS 'running, done, skipped, or failed';
COMMENT ON COLUMN cortex.source_read_steps.why IS 'why it was skipped or failed, in words; NULL otherwise';
COMMENT ON COLUMN cortex.source_read_steps.statements IS 'how many statements it sent the source';
COMMENT ON COLUMN cortex.source_read_steps.last_statement IS 'the newest statement it sent, as sent';
COMMENT ON COLUMN cortex.source_read_steps.started_at IS 'when it began';
COMMENT ON COLUMN cortex.source_read_steps.ended_at IS 'when it ended; NULL while it runs';

CREATE TABLE cortex.source_read_counts (
  id        UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),
  design    UUID NOT NULL REFERENCES cortex.designs (id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
  step      UUID NOT NULL,
  position  INTEGER NOT NULL CHECK (position >= 1),
  label     TEXT NOT NULL CHECK (length(label) >= 1),
  value     INTEGER NOT NULL CHECK (value >= 0),
  UNIQUE (design, id),
  UNIQUE (step, position),
  FOREIGN KEY (design, step) REFERENCES cortex.source_read_steps (design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED
);
CREATE INDEX source_read_counts_step ON cortex.source_read_counts (design, step);
COMMENT ON TABLE cortex.source_read_counts IS 'what a step of a read gathered, counted (tables, views, foreign keys)';
COMMENT ON COLUMN cortex.source_read_counts.id IS 'a UUIDv7 made with its row';
COMMENT ON COLUMN cortex.source_read_counts.design IS 'the design';
COMMENT ON COLUMN cortex.source_read_counts.step IS 'the step';
COMMENT ON COLUMN cortex.source_read_counts.position IS 'its place among the step''s counts';
COMMENT ON COLUMN cortex.source_read_counts.label IS 'what is counted, in words (tables)';
COMMENT ON COLUMN cortex.source_read_counts.value IS 'how many';

-- the read's tables keyed by design are fenced as the design's other tables are (migration 2)
SELECT cortex.fence('cortex', ARRAY['workspace_design_connections', 'source_reads', 'source_read_steps', 'source_read_counts']);

-- the grants (plug_in's GRANT ... ON ALL TABLES ran at install, before these tables; decision database-roles)
REVOKE ALL ON cortex.workspace_connections, cortex.connection_tests, cortex.connection_test_steps, cortex.read_scopes, cortex.read_scope_kinds,
  cortex.read_scope_objects, cortex.workspace_design_connections, cortex.source_reads, cortex.source_read_steps, cortex.source_read_counts FROM PUBLIC;
GRANT SELECT ON cortex.workspace_connections, cortex.connection_tests, cortex.connection_test_steps, cortex.read_scopes, cortex.read_scope_kinds,
  cortex.read_scope_objects, cortex.workspace_design_connections, cortex.source_reads, cortex.source_read_steps, cortex.source_read_counts
  TO cortex_service, cortex_agent, cortex_reader;
GRANT INSERT ON cortex.connection_tests, cortex.connection_test_steps, cortex.read_scopes, cortex.read_scope_kinds, cortex.read_scope_objects,
  cortex.workspace_design_connections, cortex.source_reads, cortex.source_read_steps, cortex.source_read_counts TO cortex_service;
GRANT UPDATE (connection, scope, updated_at) ON cortex.workspace_design_connections TO cortex_service;
GRANT UPDATE (turn, ended_at, outcome, source_version, flavor, source_identity, objects, statements, error) ON cortex.source_reads TO cortex_service;
GRANT UPDATE (state, why, statements, last_statement, ended_at) ON cortex.source_read_steps TO cortex_service;

-- a reference to an object a read left out, kept by its name, as the server holds it (decision exact-migration)
ALTER TABLE cortex.constraints ADD COLUMN to_namespace TEXT CHECK (length(to_namespace) >= 1);
ALTER TABLE cortex.constraints ADD COLUMN to_name TEXT CHECK (length(to_name) >= 1);
COMMENT ON COLUMN cortex.constraints.to_namespace IS 'for a foreign key to a table not in the design, the namespace that holds it, as the server names it; NULL otherwise';
COMMENT ON COLUMN cortex.constraints.to_name IS 'for a foreign key to a table not in the design, its name, as the server holds it; NULL otherwise';
ALTER TABLE cortex.constraints DROP CONSTRAINT constraints_check1;
ALTER TABLE cortex.constraints ADD CONSTRAINT constraints_foreign_target CHECK (
  CASE WHEN kind = 'foreign' THEN num_nonnulls(to_object, to_name) = 1 AND (to_namespace IS NULL OR to_name IS NOT NULL)
       ELSE num_nonnulls(to_object, to_name, to_namespace) = 0 END);

ALTER TABLE cortex.constraint_columns ADD COLUMN to_column_name TEXT CHECK (length(to_column_name) >= 1);
COMMENT ON COLUMN cortex.constraint_columns.to_column_name IS 'for a foreign key to a table not in the design, the name of the column it refers to; NULL otherwise';
ALTER TABLE cortex.constraint_columns ADD CONSTRAINT constraint_columns_target CHECK (to_column IS NULL OR to_column_name IS NULL);

ALTER TABLE cortex.dependencies ALTER COLUMN uses DROP NOT NULL;
ALTER TABLE cortex.dependencies ADD COLUMN uses_namespace TEXT CHECK (length(uses_namespace) >= 1);
ALTER TABLE cortex.dependencies ADD COLUMN uses_name TEXT CHECK (length(uses_name) >= 1);
ALTER TABLE cortex.dependencies ADD COLUMN uses_kind TEXT REFERENCES cortex.object_kinds (id);
COMMENT ON COLUMN cortex.dependencies.uses IS 'the object used, in the design; NULL when it is one the design does not hold, named by uses_name';
COMMENT ON COLUMN cortex.dependencies.uses_namespace IS 'for an object used that is not in the design, the namespace that holds it; NULL for one of the server itself and otherwise';
COMMENT ON COLUMN cortex.dependencies.uses_name IS 'for an object used that is not in the design, its name, as the server holds it; NULL otherwise';
COMMENT ON COLUMN cortex.dependencies.uses_kind IS 'for an object used that is not in the design, its kind (mysql/table); NULL otherwise';
ALTER TABLE cortex.dependencies ADD CONSTRAINT dependencies_target CHECK (
  num_nonnulls(uses, uses_name) = 1 AND (uses_namespace IS NULL OR uses_name IS NOT NULL) AND ((uses_kind IS NULL) = (uses_name IS NULL)));
-- UNIQUE (object, uses, "as") passes any number of rows whose uses is NULL: a reference by name is unique on its own
CREATE UNIQUE INDEX dependencies_object_uses_name_as ON cortex.dependencies (object, uses_namespace, uses_name, uses_kind, "as") NULLS NOT DISTINCT WHERE uses IS NULL;

-- a foreign key's column names its target as its constraint does: by id under to_object, by name under to_name
CREATE FUNCTION cortex.constraint_columns_target_matches() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, cortex AS $$
DECLARE
  k   uuid;
  one uuid;
  bad record;
BEGIN
  IF TG_TABLE_NAME = 'constraints' THEN
    k := NEW.id;
  ELSE
    k := NEW."constraint";
    one := NEW.id;
  END IF;
  SELECT c.name, cc.position, c.to_object IS NOT NULL AS by_id INTO bad
    FROM cortex.constraints c JOIN cortex.constraint_columns cc ON cc."constraint" = c.id
   WHERE c.id = k AND c.kind = 'foreign' AND (one IS NULL OR cc.id = one)
     AND CASE WHEN c.to_object IS NOT NULL THEN cc.to_column IS NULL OR cc.to_column_name IS NOT NULL
              ELSE cc.to_column_name IS NULL OR cc.to_column IS NOT NULL END
   LIMIT 1;
  IF FOUND THEN
    RAISE EXCEPTION 'foreign key %: its column % must name its target %', coalesce(bad.name, k::text), bad.position,
      CASE WHEN bad.by_id THEN 'by id (to_column), as the key names its table by id' ELSE 'by name (to_column_name), as the key names its table by name' END
      USING ERRCODE = 'check_violation';
  END IF;
  RETURN NULL;
END $$;
COMMENT ON FUNCTION cortex.constraint_columns_target_matches() IS 'refuses, at commit, a foreign key''s column that names its target otherwise than its constraint: by id under to_object, by name under to_name, never neither; runs as the cortex''s owner, so a plugin''s account that writes the rows need read nothing more';
REVOKE ALL ON FUNCTION cortex.constraint_columns_target_matches() FROM PUBLIC;
CREATE CONSTRAINT TRIGGER constraint_columns_target_matches AFTER INSERT OR UPDATE ON cortex.constraint_columns
  DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION cortex.constraint_columns_target_matches();
CREATE CONSTRAINT TRIGGER constraint_columns_target_matches AFTER INSERT OR UPDATE OF kind, to_object, to_name ON cortex.constraints
  DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (NEW.kind = 'foreign') EXECUTE FUNCTION cortex.constraint_columns_target_matches();

-- a design's deletion rings the bell, as a commit does: only when the deleting transaction commits
CREATE FUNCTION cortex.notify_design_deleted() RETURNS trigger LANGUAGE plpgsql SET search_path = pg_catalog, cortex AS $$
BEGIN
  PERFORM pg_notify('schema_forge_designs', OLD.id::text);
  RETURN NULL;
END $$;
COMMENT ON FUNCTION cortex.notify_design_deleted() IS 'rings schema_forge_designs with a design''s id when it is deleted, so every copy of it lets it go';
REVOKE ALL ON FUNCTION cortex.notify_design_deleted() FROM PUBLIC;
CREATE TRIGGER notify_design_deleted AFTER DELETE ON cortex.designs FOR EACH ROW EXECUTE FUNCTION cortex.notify_design_deleted();

-- the one way a plugin's migration registers a table it adds: run as the plugin's owner (the role its migration is run
-- as; inside this function current_user is the cortex's owner, so the role in effect is read from the setting role,
-- which only a member of a role can set), for a table of the plugin's namespace owned by that owner, checked as
-- plug_in checks a plugin's tables
CREATE FUNCTION cortex.register_table(plugin text, name text, extends text, comment text) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, cortex AS $$
DECLARE
  p cortex.plugins;
BEGIN
  SELECT * INTO STRICT p FROM cortex.plugins WHERE id = register_table.plugin;
  IF current_setting('role') IS DISTINCT FROM p.owner THEN
    RAISE EXCEPTION 'register_table %: run it as %, the owner of %', plugin, p.owner, p.namespace USING ERRCODE = 'insufficient_privilege';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_class c WHERE c.relnamespace = p.namespace::regnamespace AND c.relname = register_table.name
                    AND c.relkind = 'r' AND c.relowner = p.owner::regrole) THEN
    RAISE EXCEPTION 'register_table %: %.% is not a table of %', plugin, p.namespace, name, p.owner USING ERRCODE = 'insufficient_privilege';
  END IF;
  INSERT INTO cortex.plugin_tables (plugin, name, extends, comment) VALUES (register_table.plugin, register_table.name, register_table.extends, register_table.comment);
  PERFORM cortex.check_plugin(register_table.plugin);
END $$;
COMMENT ON FUNCTION cortex.register_table(text, text, text, text) IS 'registers a table a plugin''s migration adds, as a row of cortex.plugin_tables: refused unless run as the plugin''s owner for a table of its namespace it owns, and checked as plug_in checks a plugin''s tables';
REVOKE ALL ON FUNCTION cortex.register_table(text, text, text, text) FROM PUBLIC;

-- every table is a plug: of a design, keyed (design, id); or a connection's, keyed by id alone and extending
-- cortex.workspace_connections, removed with it
CREATE OR REPLACE FUNCTION cortex.check_plugin(plugin text) RETURNS void LANGUAGE plpgsql SET search_path = pg_catalog, cortex AS $$
DECLARE
  ns text := (SELECT namespace FROM cortex.plugins WHERE id = plugin);
  t  record;
BEGIN
  FOR t IN SELECT c.oid, c.relname, pt.name AS registered, pt.extends FROM pg_class c
             LEFT JOIN cortex.plugin_tables pt ON pt.plugin = check_plugin.plugin AND pt.name = c.relname
            WHERE c.relnamespace = ns::regnamespace AND c.relkind = 'r' LOOP
    IF t.registered IS NULL THEN
      RAISE EXCEPTION '%.% is not in cortex.plugin_tables', ns, t.relname;
    END IF;
    IF t.extends = 'workspace_connections' THEN
      IF NOT EXISTS (SELECT 1 FROM pg_attribute WHERE attrelid = t.oid AND attname = 'id' AND atttypid = 'uuid'::regtype AND attnotnull)
         OR EXISTS (SELECT 1 FROM pg_attribute WHERE attrelid = t.oid AND attname = 'design' AND NOT attisdropped) THEN
        RAISE EXCEPTION '%.% extends cortex.workspace_connections: it needs id UUID NOT NULL and no design', ns, t.relname;
      END IF;
      IF NOT EXISTS (SELECT 1 FROM pg_constraint k WHERE k.conrelid = t.oid AND k.contype = 'p'
                        AND k.conkey = ARRAY[(SELECT attnum FROM pg_attribute WHERE attrelid = t.oid AND attname = 'id')]::int2[])
         OR NOT EXISTS (SELECT 1 FROM pg_constraint k WHERE k.conrelid = t.oid AND k.contype = 'f' AND k.confdeltype = 'c'
                           AND k.confrelid = 'cortex.workspace_connections'::regclass
                           AND k.conkey = ARRAY[(SELECT attnum FROM pg_attribute WHERE attrelid = t.oid AND attname = 'id')]::int2[]) THEN
        RAISE EXCEPTION '%.% extends cortex.workspace_connections but is not keyed by id with a FOREIGN KEY (id) to it ON DELETE CASCADE', ns, t.relname;
      END IF;
      CONTINUE;
    END IF;
    IF (SELECT count(*) FROM pg_attribute WHERE attrelid = t.oid AND attname IN ('id', 'design') AND atttypid = 'uuid'::regtype AND attnotnull) <> 2 THEN
      RAISE EXCEPTION '%.% needs id and design, both UUID NOT NULL', ns, t.relname;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint k WHERE k.conrelid = t.oid AND k.contype = 'u'
                      AND k.conkey = ARRAY[(SELECT attnum FROM pg_attribute WHERE attrelid = t.oid AND attname = 'design'),
                                           (SELECT attnum FROM pg_attribute WHERE attrelid = t.oid AND attname = 'id')]::int2[]) THEN
      RAISE EXCEPTION '%.% needs UNIQUE (design, id)', ns, t.relname;
    END IF;
    IF t.extends IS NOT NULL AND NOT EXISTS (SELECT 1 FROM pg_constraint k WHERE k.conrelid = t.oid AND k.contype = 'f'
         AND k.confrelid = ('cortex.' || t.extends)::regclass
         AND k.conkey = ARRAY[(SELECT attnum FROM pg_attribute WHERE attrelid = t.oid AND attname = 'design'),
                              (SELECT attnum FROM pg_attribute WHERE attrelid = t.oid AND attname = 'id')]::int2[]) THEN
      RAISE EXCEPTION '%.% extends cortex.% but has no FOREIGN KEY (design, id) to it', ns, t.relname, t.extends;
    END IF;
  END LOOP;
  IF EXISTS (SELECT 1 FROM cortex.plugin_tables pt WHERE pt.plugin = check_plugin.plugin
              AND to_regclass(format('%I.%I', ns, pt.name)) IS NULL) THEN
    RAISE EXCEPTION 'cortex.plugin_tables names a table % lacks', ns;
  END IF;
END $$;
COMMENT ON FUNCTION cortex.check_plugin(text) IS 'refuses a plugin whose namespace holds a table that is not a plug: unregistered; not of a design keyed (design, id) and extending what it says; or, extending a workspace''s connection, not keyed by id with a foreign key to it ON DELETE CASCADE';

-- step 2: what a plugin's owner needs of the cortex to build on it: as version 1, and to reference a workspace's
-- connection and register a table its migration adds
CREATE OR REPLACE FUNCTION cortex.open_to(plugin text) RETURNS void LANGUAGE plpgsql SET search_path = pg_catalog, cortex AS $$
DECLARE
  p cortex.plugins;
BEGIN
  SELECT * INTO STRICT p FROM cortex.plugins WHERE id = plugin;
  EXECUTE format('GRANT USAGE ON SCHEMA cortex TO %I', p.namespace || '_owner');
  EXECUTE format('GRANT SELECT ON cortex.plugins, cortex.plugin_tables TO %I', p.namespace || '_owner');
  EXECUTE format('GRANT REFERENCES ON cortex.designs, cortex.namespaces, cortex.objects, cortex.columns, cortex.indexes, cortex.index_parts, cortex.constraints, cortex.constraint_columns TO %I',
                 p.namespace || '_owner');
  EXECUTE format('GRANT REFERENCES ON cortex.workspace_connections TO %I', p.namespace || '_owner');
  EXECUTE format('GRANT EXECUTE ON FUNCTION cortex.log_row(), cortex.designs_of(name), cortex.attach_history(text, text[]), cortex.fence(text, text[]), cortex.fit_plugin(text) TO %I',
                 p.namespace || '_owner');
  EXECUTE format('GRANT EXECUTE ON FUNCTION cortex.register_table(text, text, text, text) TO %I', p.namespace || '_owner');
END $$;
COMMENT ON FUNCTION cortex.open_to(text) IS 'what a plugin''s owner needs of the cortex to build on it: to see it, to reference the tables its own extend, a workspace''s connection among them, and to register a table its migration adds';

-- step 4, the cortex's side: as version 2, with the read's tables among the design's (fenced), and an engine's
-- service account given its own engine's connections to write
CREATE OR REPLACE FUNCTION cortex.plug_in(plugin text) RETURNS void LANGUAGE plpgsql SET search_path = pg_catalog, cortex AS $$
DECLARE
  p     cortex.plugins;
  model text[] := ARRAY['namespaces', 'objects', 'columns', 'indexes', 'index_parts', 'constraints', 'constraint_columns', 'dependencies'];
  design_tables text[] := ARRAY['designs', 'branches', 'turns', 'operations', 'row_changes', 'locked_versions',
                                'namespaces', 'objects', 'columns', 'indexes', 'index_parts', 'constraints', 'constraint_columns', 'dependencies',
                                'workspace_design_connections', 'source_reads', 'source_read_steps', 'source_read_counts'];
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
    -- its own engine's connections (the fence), written whole with its own table's row; never a connection's id,
    -- engine or created_at changed
    EXECUTE format('GRANT SELECT, INSERT, DELETE ON cortex.workspace_connections TO %I', p.account);
    EXECUTE format('GRANT UPDATE (name, comment) ON cortex.workspace_connections TO %I', p.account);
  END IF;
  EXECUTE format('GRANT EXECUTE ON FUNCTION cortex.designs_of(name) TO %I', p.account);
  EXECUTE format('GRANT EXECUTE ON FUNCTION cortex.engines_of(name) TO %I', p.account);
END $$;
COMMENT ON FUNCTION cortex.plug_in(plugin text) IS 'the cortex''s side of plugging in: the cortex''s own grants, history and fence; or a plugin''s tables checked and its service account given its rights on the cortex (a feature''s: the model read, never written; an engine''s: its own engine''s connections written)';

-- step 5, the plugin's side, run as its owner: as version 5, and a table extending a workspace's connection fenced by
-- engine, never logged; it may run again on a plugin already fitted, so a plugin's migration that adds a table fits it
CREATE OR REPLACE FUNCTION cortex.fit_plugin(plugin text) RETURNS void LANGUAGE plpgsql SET search_path = pg_catalog, cortex AS $$
DECLARE
  p     cortex.plugins;
  tabs  text[];
  conns text[];
  t     text;
  mine  text;
BEGIN
  SELECT * INTO STRICT p FROM cortex.plugins WHERE id = plugin;
  IF current_user <> p.namespace || '_owner' THEN
    RAISE EXCEPTION 'fit_plugin %: run it as %, the owner of %', plugin, p.namespace || '_owner', p.namespace;
  END IF;
  SELECT coalesce(array_agg(name ORDER BY name) FILTER (WHERE extends IS DISTINCT FROM 'workspace_connections'), '{}'),
         coalesce(array_agg(name ORDER BY name) FILTER (WHERE extends = 'workspace_connections'), '{}')
    INTO tabs, conns FROM cortex.plugin_tables WHERE plugin_tables.plugin = fit_plugin.plugin;
  EXECUTE format('REVOKE ALL ON SCHEMA %I FROM PUBLIC', p.namespace);
  EXECUTE format('GRANT USAGE ON SCHEMA %I TO cortex_service, cortex_agent, cortex_reader, %I', p.namespace, p.account);
  EXECUTE format('REVOKE ALL ON ALL TABLES IN SCHEMA %I FROM PUBLIC', p.namespace);
  EXECUTE format('REVOKE ALL ON ALL FUNCTIONS IN SCHEMA %I FROM PUBLIC', p.namespace);
  EXECUTE format('GRANT SELECT ON ALL TABLES IN SCHEMA %I TO cortex_service, cortex_agent, cortex_reader', p.namespace);
  EXECUTE format('GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA %I TO %I', p.namespace, p.account);
  -- the cortex's owner, for cortex.undo alone (it signs in as nobody; undo runs as it for the app and the agent)
  EXECUTE format('GRANT USAGE ON SCHEMA %I TO cortex_owner', p.namespace);
  EXECUTE format('GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA %I TO cortex_owner', p.namespace);
  IF p.logged THEN
    PERFORM cortex.attach_history(p.namespace, tabs);
  END IF;
  PERFORM cortex.fence(p.namespace, tabs);
  -- a connection's table: its engine's connections alone for its service account, every one for the cortex's accounts
  mine := 'id IN (SELECT id FROM cortex.workspace_connections WHERE engine IN (SELECT cortex.engines_of(current_user)))';
  FOREACH t IN ARRAY conns LOOP
    EXECUTE format('ALTER TABLE %I.%I ENABLE ROW LEVEL SECURITY', p.namespace, t);
    EXECUTE format('DROP POLICY IF EXISTS everyone ON %I.%I', p.namespace, t);
    EXECUTE format('CREATE POLICY everyone ON %I.%I TO cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true)', p.namespace, t);
    EXECUTE format('DROP POLICY IF EXISTS own_engine ON %I.%I', p.namespace, t);
    EXECUTE format('CREATE POLICY own_engine ON %I.%I TO PUBLIC USING (%s) WITH CHECK (%s)', p.namespace, t, mine, mine);
  END LOOP;
END $$;
COMMENT ON FUNCTION cortex.fit_plugin(text) IS 'the plugin''s side of plugging in, run as its owner, again by a migration that adds a table: its tables written by its service account alone, read by the cortex''s accounts; a design''s fenced by design and logged unless the plugin is derived; a connection''s fenced by engine, never logged';

-- every plugin already plugged in is given what open_to and plug_in now give, as one plugged in from now on is: its
-- owner a workspace's connection to reference and register_table; its service account cortex.engines_of, and an
-- engine's its own engine's connections. In the order plugins are plugged in (the features, then the engines, each by
-- id), so an upgraded store's grants are a fresh one's
DO $$
DECLARE
  p cortex.plugins;
BEGIN
  FOR p IN SELECT * FROM cortex.plugins WHERE kind <> 'core' ORDER BY kind = 'engine', id LOOP
    EXECUTE format('GRANT REFERENCES ON cortex.workspace_connections TO %I', p.owner);
    EXECUTE format('GRANT EXECUTE ON FUNCTION cortex.register_table(text, text, text, text) TO %I', p.owner);
    IF p.kind = 'engine' THEN
      EXECUTE format('GRANT SELECT, INSERT, DELETE ON cortex.workspace_connections TO %I', p.account);
      EXECUTE format('GRANT UPDATE (name, comment) ON cortex.workspace_connections TO %I', p.account);
    END IF;
    EXECUTE format('GRANT EXECUTE ON FUNCTION cortex.engines_of(name) TO %I', p.account);
  END LOOP;
END $$;

-- undo, as version 3, with two changes. Its check compares a row with its logged image read through the table's
-- present type, so a column added after the image was logged (any later version's) is NULL in both and a turn logged
-- before an upgrade is undone after it. And a table's list of columns is read only for a delete or an update, once per
-- table: an import's turn is all inserts, each undone by a DELETE that never uses it
CREATE OR REPLACE FUNCTION cortex.undo(turn uuid) RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, cortex AS $$
DECLARE
  op    uuid := nullif(current_setting('schema_forge.operation', true), '')::uuid;
  d     uuid := (SELECT design FROM cortex.turns WHERE id = undo.turn);
  gone  uuid[] := '{}';
  x     record;
  c     record;
  cols  text;
  known jsonb := '{}';
  n     integer := 0;
  current_row jsonb;
  image jsonb;
  later uuid;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM cortex.turns WHERE id = undo.turn AND state = 'committed') THEN
    RAISE EXCEPTION 'undo: turn % is not a committed turn', undo.turn;
  END IF;
  IF op IS NULL THEN
    RAISE EXCEPTION 'undo: outside an operation: set schema_forge.operation first' USING ERRCODE = 'insufficient_privilege';
  END IF;
  -- every row the turn changed must be as the turn left it (its last image of the row; none when it deleted the row),
  -- the image read through the table's present type
  FOR c IN SELECT DISTINCT ON (r.tab, r.row_id) r.tab, r.row_id, r.after
             FROM cortex.row_changes r JOIN cortex.operations o ON o.id = r.operation
            WHERE o.turn = undo.turn ORDER BY r.tab, r.row_id, r.id DESC LOOP
    EXECUTE format('SELECT to_jsonb(t) FROM %s t WHERE id = $1', c.tab) INTO current_row USING c.row_id;
    image := NULL;
    IF c.after IS NOT NULL THEN
      EXECUTE format('SELECT to_jsonb(jsonb_populate_record(NULL::%s, $1))', c.tab) INTO image USING c.after;
    END IF;
    IF current_row IS DISTINCT FROM image THEN
      SELECT o.turn INTO later FROM cortex.row_changes r JOIN cortex.operations o ON o.id = r.operation
       WHERE r.design = d AND r.tab = c.tab AND r.row_id = c.row_id AND o.turn <> undo.turn ORDER BY r.id DESC LIMIT 1;
      RAISE EXCEPTION 'undo: turn % changed a row of % that turn % has changed since: undo turn % first', undo.turn, c.tab, later, later
        USING ERRCODE = 'object_not_in_prerequisite_state';
    END IF;
  END LOOP;
  FOR c IN SELECT r.* FROM cortex.row_changes r JOIN cortex.operations o ON o.id = r.operation
            WHERE o.turn = undo.turn ORDER BY r.id DESC LOOP
    IF c.action = 'insert' THEN
      EXECUTE format('DELETE FROM %s WHERE id = $1', c.tab) USING c.row_id;
    ELSE
      cols := known ->> c.tab;
      IF cols IS NULL THEN
        SELECT string_agg(quote_ident(attname), ', ' ORDER BY attnum) INTO cols FROM pg_attribute
         WHERE attrelid = c.tab::regclass AND attnum > 0 AND NOT attisdropped AND attgenerated = '';
        known := known || jsonb_build_object(c.tab, cols);
      END IF;
      IF c.action = 'delete' THEN
        EXECUTE format('INSERT INTO %s (%s) SELECT %s FROM jsonb_populate_record(NULL::%s, $1)', c.tab, cols, cols, c.tab) USING c.before;
      ELSE
        EXECUTE format('UPDATE %s SET (%s) = (SELECT %s FROM jsonb_populate_record(NULL::%s, $1)) WHERE id = $2', c.tab, cols, cols, c.tab)
          USING c.before, c.row_id;
      END IF;
    END IF;
    n := n + 1;
  END LOOP;
  UPDATE cortex.operations SET undoes = undo.turn WHERE id = op;
  -- every turn's state from the undos in effect, newest first (the open turn, this undo's, is the newest)
  FOR x IN SELECT id, state FROM cortex.turns WHERE design = d AND state IN ('open', 'committed', 'undone')
            ORDER BY seq DESC NULLS FIRST LOOP
    IF x.id = ANY (gone) THEN
      IF x.state = 'committed' THEN
        UPDATE cortex.turns SET state = 'undone' WHERE id = x.id;
      END IF;
    ELSE
      IF x.state = 'undone' THEN
        UPDATE cortex.turns SET state = 'committed' WHERE id = x.id;
      END IF;
      gone := gone || ARRAY(SELECT o.undoes FROM cortex.operations o WHERE o.turn = x.id AND o.undoes IS NOT NULL);
    END IF;
  END LOOP;
  RETURN n;
END $$;
COMMENT ON FUNCTION cortex.undo(uuid) IS 'undoes a committed turn, refused while a later turn has changed one of its rows since (compared with its logged image read through the table''s present type): the inverse of each of its row changes, newest first, logged under the current operation, which records the turn undone; then marks every turn of the design undone or committed by whether an undo in effect undid it';
