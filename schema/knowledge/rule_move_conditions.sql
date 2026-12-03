-- knowledge.rule_move_conditions: a rule's condition on the move itself (the value a setting goes to, the method of an upgrade, the account dropped); conditions of one group all hold, and any group holding fires the rule.
CREATE TABLE knowledge.rule_move_conditions (
  id         UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),     -- a UUIDv7 made with its row
  rule       UUID NOT NULL REFERENCES knowledge.rules (id) ON DELETE CASCADE,                     -- the rule
  grp        INTEGER NOT NULL CHECK (grp >= 1),                                                   -- its group within the rule
  parameter  TEXT NOT NULL CHECK (parameter ~ '^[a-z][a-z0-9_]*$'),                               -- the move's parameter (to_value, method, account)
  test       TEXT NOT NULL CHECK (test IN ('equals', 'not_equals', 'in', 'not_in')),              -- how it is compared
  value      TEXT NOT NULL CHECK (length(value) >= 1),                                            -- the value; for in and not_in, values separated by commas (OFF,DISABLED)
  UNIQUE (rule, grp, parameter, test, value)
);
