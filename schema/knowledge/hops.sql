-- knowledge.hops: one move between two version lines of an engine, up or down, by one method (in place, dump and load, replication), and whether it is supported, a rollback only, not supported, or not said; a route between any two lines is these hops in order, since no line may be skipped.
CREATE TABLE knowledge.hops (
  id            UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),                       -- a UUIDv7 made with its row
  from_version  TEXT NOT NULL REFERENCES cortex.engine_versions (id),                                                -- the line it leaves (mysql/8.0)
  to_version    TEXT NOT NULL REFERENCES cortex.engine_versions (id),                                                -- the line it reaches (mysql/8.4)
  method        TEXT NOT NULL CHECK (method IN ('in_place', 'dump_load', 'replication')),                            -- how it is made
  support       TEXT NOT NULL CHECK (support IN ('supported', 'rollback_only', 'not_supported', 'silent')),          -- supported; a rollback only, when nothing new was used; not supported; silent: no source says
  minimum_build TEXT CHECK (minimum_build ~ '^[0-9]+(\.[0-9]+)+$'),                                                  -- the oldest build of the line it leaves that may take it, where a source states one; NULL where none does
  sentence      TEXT NOT NULL CHECK (length(sentence) >= 1),                                                         -- what is known, as the screens show it
  passage       UUID REFERENCES knowledge.passages (id),                                                             -- the passage that says so; NULL when silent
  UNIQUE (from_version, to_version, method),
  CHECK (from_version <> to_version),
  CHECK (split_part(from_version, '/', 1) = split_part(to_version, '/', 1)),
  CHECK ((support = 'silent') = (passage IS NULL))
);
