-- insight's version 2: what the locked screens need worked out from a design's definitions (rule structures-first;
-- ui/screen_map.toml), every engine's alike and derived as the links are (never logged, worked out again from the
-- design): findings with their evidence (screens 1, 4, 10), each column as the bodies use it (screens 7, 15, 16), and a
-- routine's body as a flow (screen 8). A kind of finding or a verb is a word of an open vocabulary, so a new engine's
-- findings need no change here.

-- a finding: a fact the definitions show (a search with no index, an index repeating another, a disabled job)
CREATE TABLE insight.findings (
  id        UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),
  design    UUID NOT NULL REFERENCES cortex.designs (id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
  kind      TEXT NOT NULL CHECK (kind ~ '^[a-z][a-z0-9_]*$'),
  severity  TEXT NOT NULL CHECK (severity IN ('warn', 'info')),
  sentence  TEXT NOT NULL CHECK (length(sentence) >= 1),
  position  INTEGER NOT NULL CHECK (position >= 1),
  UNIQUE (design, id),
  UNIQUE (design, position)
);
COMMENT ON TABLE insight.findings IS 'a fact a design''s definitions show, worked out from them (a search every minute on a column with no index, an index repeating the primary key, a job switched off, no declared foreign keys), in the order the overview shows them';
COMMENT ON COLUMN insight.findings.id IS 'a UUIDv7 made with its row';
COMMENT ON COLUMN insight.findings.design IS 'the design';
COMMENT ON COLUMN insight.findings.kind IS 'what kind of finding, a word of an open vocabulary (unindexed_search, duplicate_index, disabled_event, no_foreign_keys)';
COMMENT ON COLUMN insight.findings.severity IS 'warn: worth acting on; info: worth knowing';
COMMENT ON COLUMN insight.findings.sentence IS 'what it says, as the screens show it';
COMMENT ON COLUMN insight.findings.position IS 'its place among the design''s findings: 1 first';
SELECT cortex.register_table('insight', 'findings', NULL, 'a fact a design''s definitions show');

CREATE TABLE insight.finding_objects (
  id        UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),
  design    UUID NOT NULL REFERENCES cortex.designs (id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
  finding   UUID NOT NULL,
  object    UUID NOT NULL,
  role      TEXT NOT NULL CHECK (role IN ('about', 'evidence')),
  position  INTEGER NOT NULL CHECK (position >= 1),
  UNIQUE (design, id),
  UNIQUE (finding, object, role),
  UNIQUE (finding, position),
  FOREIGN KEY (design, finding) REFERENCES insight.findings (design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
  FOREIGN KEY (design, object) REFERENCES cortex.objects (design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED
);
COMMENT ON TABLE insight.finding_objects IS 'an object a finding names: what it is about (the table with no index) or its evidence (the procedure that searches it)';
COMMENT ON COLUMN insight.finding_objects.id IS 'a UUIDv7 made with its row';
COMMENT ON COLUMN insight.finding_objects.design IS 'the design';
COMMENT ON COLUMN insight.finding_objects.finding IS 'the finding';
COMMENT ON COLUMN insight.finding_objects.object IS 'the object';
COMMENT ON COLUMN insight.finding_objects.role IS 'about: what the finding is about; evidence: what shows it';
COMMENT ON COLUMN insight.finding_objects.position IS 'its place among the finding''s objects';
SELECT cortex.register_table('insight', 'finding_objects', NULL, 'an object a finding names');

-- a column as a body uses it: the value it sets, the value it compares with, what it filters on
CREATE TABLE insight.column_uses (
  id         UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),
  design     UUID NOT NULL REFERENCES cortex.designs (id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
  "column"   UUID NOT NULL,
  object     UUID NOT NULL,
  verb       TEXT NOT NULL CHECK (verb ~ '^[a-z][a-z0-9_]*$'),
  value      TEXT,
  line       INTEGER NOT NULL CHECK (line >= 1),
  statement  TEXT NOT NULL CHECK (length(statement) >= 1),
  position   INTEGER NOT NULL CHECK (position >= 1),
  UNIQUE (design, id),
  UNIQUE (design, object, position),
  FOREIGN KEY (design, "column") REFERENCES cortex.columns (design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
  FOREIGN KEY (design, object) REFERENCES cortex.objects (design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED
);
COMMENT ON TABLE insight.column_uses IS 'a column as a body uses it, read from the body: what it sets the column to, what it compares it with, what it filters, orders or groups on; a column''s life is its sets in order';
COMMENT ON COLUMN insight.column_uses.id IS 'a UUIDv7 made with its row';
COMMENT ON COLUMN insight.column_uses.design IS 'the design';
COMMENT ON COLUMN insight.column_uses."column" IS 'the column used';
COMMENT ON COLUMN insight.column_uses.object IS 'the object whose body uses it (a procedure, a trigger, a view, an event)';
COMMENT ON COLUMN insight.column_uses.verb IS 'how, a word of an open vocabulary: sets, reads, compares, filters, orders, groups';
COMMENT ON COLUMN insight.column_uses.value IS 'the value it sets or compares with, exactly as written (''X'', 6); NULL where none is written';
COMMENT ON COLUMN insight.column_uses.line IS 'the line of the body it is on';
COMMENT ON COLUMN insight.column_uses.statement IS 'the statement it is in, as written';
COMMENT ON COLUMN insight.column_uses.position IS 'its place among the object''s column uses, in the order read';
SELECT cortex.register_table('insight', 'column_uses', NULL, 'a column as a body uses it');

-- a routine's body as a flow: its statements in order, branches inside, each with the index it can or cannot use
CREATE TABLE insight.routine_steps (
  id          UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),
  design      UUID NOT NULL REFERENCES cortex.designs (id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
  object      UUID NOT NULL,
  position    INTEGER NOT NULL CHECK (position >= 1),
  parent      UUID,
  branch      TEXT CHECK (length(branch) >= 1),
  statement   TEXT NOT NULL CHECK (length(statement) >= 1),
  line        INTEGER NOT NULL CHECK (line >= 1),
  on_table    UUID,
  uses_index  UUID,
  scans       BOOLEAN,
  calls       UUID,
  on_error    BOOLEAN NOT NULL DEFAULT false,
  UNIQUE (design, id),
  UNIQUE (design, object, position),
  CHECK ((parent IS NULL) = (branch IS NULL)),
  CHECK (NOT (scans AND uses_index IS NOT NULL)),
  FOREIGN KEY (design, object) REFERENCES cortex.objects (design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
  FOREIGN KEY (design, parent) REFERENCES insight.routine_steps (design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
  FOREIGN KEY (design, on_table) REFERENCES cortex.objects (design, id) ON DELETE SET NULL (on_table) DEFERRABLE INITIALLY DEFERRED,
  FOREIGN KEY (design, uses_index) REFERENCES cortex.indexes (design, id) ON DELETE SET NULL (uses_index) DEFERRABLE INITIALLY DEFERRED,
  FOREIGN KEY (design, calls) REFERENCES cortex.objects (design, id) ON DELETE SET NULL (calls) DEFERRABLE INITIALLY DEFERRED
);
COMMENT ON TABLE insight.routine_steps IS 'a step of a routine''s body, read from the body, in order: its statement, the branch it is in, the table it reads or writes, the index it can use or the scan it makes, the routine it calls, and whether it runs on an error';
COMMENT ON COLUMN insight.routine_steps.id IS 'a UUIDv7 made with its row';
COMMENT ON COLUMN insight.routine_steps.design IS 'the design';
COMMENT ON COLUMN insight.routine_steps.object IS 'the routine (a procedure, a function, a trigger''s or an event''s body)';
COMMENT ON COLUMN insight.routine_steps.position IS 'its place in the body: 1 first';
COMMENT ON COLUMN insight.routine_steps.parent IS 'the step whose branch it is in; NULL at the top';
COMMENT ON COLUMN insight.routine_steps.branch IS 'the branch''s condition, as written (RequestID = 6; else); NULL at the top';
COMMENT ON COLUMN insight.routine_steps.statement IS 'its statement, as written';
COMMENT ON COLUMN insight.routine_steps.line IS 'the line of the body it starts on';
COMMENT ON COLUMN insight.routine_steps.on_table IS 'the table it reads or writes; NULL for none, or a name not in the design';
COMMENT ON COLUMN insight.routine_steps.uses_index IS 'the index its condition can use; NULL where none can';
COMMENT ON COLUMN insight.routine_steps.scans IS 'true when it reads a table with no index its condition can use; NULL where it reads no table';
COMMENT ON COLUMN insight.routine_steps.calls IS 'the routine it calls; NULL for none';
COMMENT ON COLUMN insight.routine_steps.on_error IS 'true for a step that runs on an error (a handler''s)';
SELECT cortex.register_table('insight', 'routine_steps', NULL, 'a step of a routine''s body');

SELECT cortex.fit_plugin('insight');
