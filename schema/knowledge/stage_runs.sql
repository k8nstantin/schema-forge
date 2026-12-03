-- knowledge.stage_runs: one stage of one refresh (finding builds, a harvest, the probes, reading the source or the manual, inferring, proving the whole, packing), on one build or none, with its tool, its count and how it ended; every row of evidence and every fact names the stage run that wrote it.
CREATE TABLE knowledge.stage_runs (
  id          UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),                     -- a UUIDv7 made with its row
  refresh     UUID NOT NULL REFERENCES knowledge.refreshes (id),                                                   -- the refresh it is part of
  stage       TEXT NOT NULL CHECK (stage IN ('find_builds', 'harvest', 'probe', 'read_source', 'read_manual',
                                             'infer', 'prove_whole', 'pack')),                                     -- which stage
  build       UUID REFERENCES knowledge.builds (id),                                                               -- the build it ran on; NULL for a stage of no one build (finding builds, packing)
  tool        TEXT NOT NULL CHECK (tool ~ '^tools/[a-z0-9_/]+\.py( [a-z0-9_:.,-]+)?$'),                             -- the tool and what it was asked for (tools/mysql/variables_harvest.py system_variable)
  started_at  TIMESTAMPTZ NOT NULL DEFAULT now(),                                                                  -- when it began
  ended_at    TIMESTAMPTZ,                                                                                         -- when it ended; NULL while it runs
  outcome     TEXT NOT NULL DEFAULT 'running' CHECK (outcome IN ('running', 'passed', 'failed')),                  -- running; passed: its checks passed and its rows are written; failed: a check failed or it stopped, and nothing of it is a fact
  rows        INTEGER CHECK (rows >= 0),                                                                           -- how many rows it wrote; NULL while it runs
  errno       INTEGER,                                                                                             -- a server's error that stopped it, as the server gave it; NULL otherwise
  sqlstate    TEXT CHECK (sqlstate ~ '^[0-9A-Z]{5}$'),                                                             -- that error's SQLSTATE
  message     TEXT CHECK (length(message) >= 1),                                                                   -- what stopped it, in the server's or the tool's own words; NULL when it passed
  CHECK ((outcome = 'running') = (ended_at IS NULL)),
  CHECK (outcome <> 'passed' OR rows IS NOT NULL),
  CHECK (outcome <> 'failed' OR message IS NOT NULL),
  CHECK ((errno IS NULL) = (sqlstate IS NULL))
);

CREATE INDEX stage_runs_refresh ON knowledge.stage_runs (refresh);
