-- knowledge.rule_evidence: what a rule rests on, each one row of evidence: a probe run that proves it, a passage that documents it, or a harvest that lists what it depends on.
CREATE TABLE knowledge.rule_evidence (
  id         UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),     -- a UUIDv7 made with its row
  rule       UUID NOT NULL REFERENCES knowledge.rules (id) ON DELETE CASCADE,                     -- the rule
  probe_run  UUID REFERENCES knowledge.probe_runs (id),                                           -- a probe run that proves it
  passage    UUID REFERENCES knowledge.passages (id),                                             -- a passage that documents it
  harvest    UUID REFERENCES knowledge.harvests (id),                                             -- a harvest it depends on
  CHECK (num_nonnulls(probe_run, passage, harvest) = 1)
);

CREATE UNIQUE INDEX rule_evidence_one ON knowledge.rule_evidence (rule, coalesce(probe_run, passage, harvest));
