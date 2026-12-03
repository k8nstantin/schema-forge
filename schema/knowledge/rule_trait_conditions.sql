-- knowledge.rule_trait_conditions: a rule's condition on a design's object: a registered trait (a column of its design tables) compared with a value; conditions of one group all hold, and any group holding fires the rule.
CREATE TABLE knowledge.rule_trait_conditions (
  id     UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),     -- a UUIDv7 made with its row
  rule   UUID NOT NULL REFERENCES knowledge.rules (id) ON DELETE CASCADE,                     -- the rule
  grp    INTEGER NOT NULL CHECK (grp >= 1),                                                   -- its group within the rule
  trait  UUID NOT NULL REFERENCES knowledge.traits (id),                                      -- the trait tested
  test   TEXT NOT NULL CHECK (test IN ('equals', 'not_equals', 'starts_with', 'contains_item', 'matches', 'is_null', 'not_null', 'any')),  -- how it is compared; contains_item: the value is one item of a comma-separated list (a flag of sql_mode); matches: the value, a POSIX regular expression, matches it (a body naming PASSWORD()); any: every object of the trait's kind
  value  TEXT,                                                                                -- the value compared with; NULL for is_null, not_null and any
  UNIQUE (rule, grp, trait, test, value),
  CHECK ((test IN ('equals', 'not_equals', 'starts_with', 'contains_item', 'matches')) = (value IS NOT NULL))
);
