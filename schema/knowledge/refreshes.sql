-- knowledge.refreshes: one run of the refresher, the one process that writes the knowledge, asked for by a person (harvesting is costly, so it runs on demand only): who asked, why, the tools' versions, and how it ended.
CREATE TABLE knowledge.refreshes (
  id          UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),     -- a UUIDv7 made with its row: refreshes order by it
  asked_by    TEXT NOT NULL CHECK (length(asked_by) >= 1),                                         -- who asked for it, as they sign in (an account, a person's name)
  reason      TEXT NOT NULL CHECK (length(reason) >= 1),                                           -- what it was asked for (new release 8.4.14; again for 8.0.46)
  tools       TEXT NOT NULL CHECK (length(tools) >= 1),                                            -- the repository commit its tools ran from, so any fact can be made again the same way
  started_at  TIMESTAMPTZ NOT NULL DEFAULT now(),                                                  -- when it began
  ended_at    TIMESTAMPTZ,                                                                         -- when it ended; NULL while it runs
  outcome     TEXT NOT NULL DEFAULT 'running' CHECK (outcome IN ('running', 'stored', 'failed')),  -- running; stored: every stage passed its checks and wrote its rows; failed: a stage did not, and wrote nothing
  CHECK ((outcome = 'running') = (ended_at IS NULL))
);

CREATE UNIQUE INDEX refreshes_one_running ON knowledge.refreshes ((true)) WHERE outcome = 'running';
