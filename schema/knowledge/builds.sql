-- knowledge.builds: every server build the knowledge has met, each the official image of one version of one flavor of an engine, with its image's digest: what every fact, probe run and harvest is of.
CREATE TABLE knowledge.builds (
  id              UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),                -- a UUIDv7 made with its row
  engine_version  TEXT NOT NULL REFERENCES cortex.engine_versions (id),                                          -- the version line it belongs to (mysql/8.0)
  flavor          TEXT NOT NULL REFERENCES cortex.engine_flavors (id),                                           -- the flavor (mysql/mysql, mysql/percona)
  build           TEXT NOT NULL CHECK (build ~ '^[0-9]+(\.[0-9]+)+([.-][0-9A-Za-z]+)*$'),                        -- as the server names itself in VERSION() (8.0.46)
  image           TEXT NOT NULL CHECK (length(image) >= 1),                                                      -- the image it was run from (mysql:8.0)
  digest          TEXT NOT NULL UNIQUE CHECK (digest ~ '^sha256:[0-9a-f]{64}$'),                                 -- the image's content digest: a tag that moves to other content is another build
  position        NUMERIC NOT NULL CHECK (position > 0),                                                         -- its place among its flavor's builds, oldest first: builds compare by it
  found_at        TIMESTAMPTZ NOT NULL DEFAULT now(),                                                            -- when the knowledge first met it
  UNIQUE (flavor, build),
  UNIQUE (flavor, position),
  CHECK (split_part(engine_version, '/', 1) = split_part(flavor, '/', 1)),
  CHECK (build = split_part(engine_version, '/', 2) OR build LIKE split_part(engine_version, '/', 2) || '.%')
);
