-- knowledge.verifications: one self-check of one stage run (two fresh servers agree, the count matches the server's own, the probe script reached its end, the source matches the harvest), passed or failed, with what it found; a stage writes its rows only when all of its checks passed.
CREATE TABLE knowledge.verifications (
  id         UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),     -- a UUIDv7 made with its row
  stage_run  UUID NOT NULL REFERENCES knowledge.stage_runs (id),                                  -- the stage run it checked
  check_key  TEXT NOT NULL CHECK (check_key ~ '^[a-z][a-z0-9_]*$'),                               -- which check (two_runs_agree, count_matches_server, script_reached_end, source_matches_harvest)
  passed     BOOLEAN NOT NULL,                                                                    -- whether it passed
  found      TEXT NOT NULL CHECK (length(found) >= 1),                                            -- what it found, in words and numbers (655 = 655; 0 probe results differ; 3 lines not reached)
  checked_at TIMESTAMPTZ NOT NULL DEFAULT now(),                                                  -- when
  UNIQUE (stage_run, check_key)
);
