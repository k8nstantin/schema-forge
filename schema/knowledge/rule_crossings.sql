-- knowledge.rule_crossings: one rule leading into another dimension (a version moved by dump and load starts a fresh server, so the scheduling rule over its defaults applies too), so an answer follows a consequence across the teeth.
CREATE TABLE knowledge.rule_crossings (
  id        UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),     -- a UUIDv7 made with its row
  rule      UUID NOT NULL REFERENCES knowledge.rules (id) ON DELETE CASCADE,                     -- the rule that leads
  leads_to  UUID NOT NULL REFERENCES knowledge.rules (id) ON DELETE CASCADE,                     -- the rule it leads into
  why       TEXT NOT NULL CHECK (length(why) >= 1),                                              -- why, in one sentence (a dump and load starts a fresh server, whose defaults then apply)
  UNIQUE (rule, leads_to),
  CHECK (rule <> leads_to)
);
