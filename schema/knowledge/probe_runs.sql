-- knowledge.probe_runs: one run of one probe on one subject on one build, with the server's own answer: accepted, refused (its errno, SQLSTATE and message, exactly), changed on read-back, or the connection lost; appended, never changed.
CREATE TABLE knowledge.probe_runs (
  id         UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),     -- a UUIDv7 made with its row
  stage_run  UUID NOT NULL REFERENCES knowledge.stage_runs (id),                                  -- the stage run that ran it
  probe      UUID NOT NULL REFERENCES knowledge.probes (id),                                      -- the probe
  subject    UUID NOT NULL REFERENCES knowledge.subjects (id),                                    -- the subject it ran on
  build      UUID NOT NULL REFERENCES knowledge.builds (id),                                      -- the build it ran on
  outcome    TEXT NOT NULL CHECK (outcome IN ('accepted', 'refused', 'changed', 'lost')),          -- accepted; refused with an error; changed: accepted, but read back otherwise than sent; lost: the connection dropped
  errno      INTEGER,                                                                             -- the server's error number when refused
  sqlstate   TEXT CHECK (sqlstate ~ '^[0-9A-Z]{5}$'),                                             -- its SQLSTATE
  message    TEXT CHECK (length(message) >= 1),                                                   -- the server's message, exactly as it gave it
  read_back  TEXT,                                                                                -- what was read back when it changed
  ran_at     TIMESTAMPTZ NOT NULL DEFAULT now(),                                                  -- when
  UNIQUE (stage_run, probe, subject, build),
  CHECK ((outcome = 'refused') = (errno IS NOT NULL AND message IS NOT NULL)),
  CHECK ((errno IS NULL) = (sqlstate IS NULL)),
  CHECK ((outcome = 'changed') = (read_back IS NOT NULL))
);

CREATE INDEX probe_runs_subject ON knowledge.probe_runs (subject, build);
