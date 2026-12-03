-- knowledge.rule_fact_conditions: a rule's condition on a fact across the move: a subject's aspect differs between the builds, becomes or was a value; conditions of one group all hold, and any group holding fires the rule.
CREATE TABLE knowledge.rule_fact_conditions (
  id       UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),     -- a UUIDv7 made with its row
  rule     UUID NOT NULL REFERENCES knowledge.rules (id) ON DELETE CASCADE,                     -- the rule
  grp      INTEGER NOT NULL CHECK (grp >= 1),                                                   -- its group within the rule
  subject  UUID NOT NULL REFERENCES knowledge.subjects (id),                                    -- the subject (the system variable event_scheduler)
  aspect   TEXT NOT NULL CHECK (aspect ~ '^[a-z][a-z0-9_]*$'),                                  -- its aspect (default_global, present)
  test     TEXT NOT NULL CHECK (test IN ('differs', 'becomes', 'was', 'absent_after', 'absent_before')),  -- differs between the builds; becomes the value after; was the value before; is not on the build after; was not on the build before
  value    TEXT,                                                                                -- the value for becomes and was; NULL otherwise
  UNIQUE (rule, grp, subject, aspect, test),
  CHECK ((test IN ('becomes', 'was')) = (value IS NOT NULL))
);
