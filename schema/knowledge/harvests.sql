-- knowledge.harvests: one sweep of one kind of subject on one build, from the server's own catalog, with its count and whether it was complete: a complete harvest that does not list a subject is what makes "not on this build" a fact.
CREATE TABLE knowledge.harvests (
  id         UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),     -- a UUIDv7 made with its row
  stage_run  UUID NOT NULL REFERENCES knowledge.stage_runs (id),                                  -- the stage run that swept it
  build      UUID NOT NULL REFERENCES knowledge.builds (id),                                      -- the build swept
  kind       UUID NOT NULL REFERENCES knowledge.subject_kinds (id),                               -- the kind swept
  rows       INTEGER NOT NULL CHECK (rows >= 0),                                                  -- how many subjects it listed
  server_count INTEGER CHECK (server_count >= 0),                                                 -- how many the server says it has, counted on the server; NULL where the server cannot count them
  complete   BOOLEAN NOT NULL,                                                                    -- true when the sweep finished and its count matches the server's own
  UNIQUE (stage_run, build, kind),
  CHECK (NOT complete OR server_count IS NULL OR rows = server_count)
);
