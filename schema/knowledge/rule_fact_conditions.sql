-- knowledge.rule_fact_conditions: a rule's condition on a fact: of one subject, or of every subject of a kind a design trait's value names (the setting, privilege or collation the design uses); its aspect differs between the builds, becomes or was a value, is absent after or before, or, on the design's own build, is or is not a value; conditions of one group all hold, and any group holding fires the rule.
CREATE TABLE knowledge.rule_fact_conditions (
  id            UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),     -- a UUIDv7 made with its row
  rule          UUID NOT NULL REFERENCES knowledge.rules (id) ON DELETE CASCADE,                     -- the rule
  grp           INTEGER NOT NULL CHECK (grp >= 1),                                                   -- its group within the rule
  subject       UUID REFERENCES knowledge.subjects (id),                                             -- the one subject (the system variable event_scheduler); NULL when the subject is named by a trait's value
  subject_kind  UUID REFERENCES knowledge.subject_kinds (id),                                        -- the kind of subject a trait's value names (system_variable); NULL with one subject
  by_trait      UUID REFERENCES knowledge.traits (id),                                               -- the design trait whose value is the subject's name (an instance setting's name, a privilege, a table's collation): one rule for every subject the design uses; NULL with one subject
  aspect        TEXT NOT NULL CHECK (aspect ~ '^[a-z][a-z0-9_]*$'),                                  -- its aspect (default_global, present)
  test          TEXT NOT NULL CHECK (test IN ('differs', 'becomes', 'was', 'absent_after', 'absent_before', 'is', 'is_not')),  -- across a move between builds: differs, becomes the value after, was the value before, is not on the build after, was not on the build before; on the design's own build (a move on one server: set, grant, drop_account): is, or is not, the value
  value         TEXT,                                                                                -- the value for becomes, was, is and is_not; NULL otherwise
  UNIQUE NULLS NOT DISTINCT (rule, grp, subject, subject_kind, by_trait, aspect, test),
  CHECK ((test IN ('becomes', 'was', 'is', 'is_not')) = (value IS NOT NULL)),
  CHECK ((subject IS NOT NULL AND subject_kind IS NULL AND by_trait IS NULL) OR (subject IS NULL AND subject_kind IS NOT NULL AND by_trait IS NOT NULL))
);
