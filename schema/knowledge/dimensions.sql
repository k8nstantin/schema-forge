-- knowledge.dimensions: what a change can come from (the whale's teeth): a server's version, its settings, its accounts, a change to an object, another server; each hard (across versions of one engine) or soft (across flavors or engines), engine-neutral, seeded by the knowledge owner.
CREATE TABLE knowledge.dimensions (
  id        UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),     -- a UUIDv7 made with its row
  key       TEXT NOT NULL UNIQUE CHECK (key ~ '^[a-z][a-z_]*(\.[a-z][a-z_]*)?$'),                -- as rules and the screens name it (server.version, schema.change)
  family    TEXT NOT NULL CHECK (family IN ('server', 'schema', 'combined')),                    -- server: what the server is and how it is set; schema: what a design holds; combined: several at once
  name      TEXT NOT NULL CHECK (length(name) >= 1),                                             -- as people say it (Upgrade or downgrade)
  reach     TEXT NOT NULL CHECK (reach IN ('hard', 'soft')),                                     -- hard: across versions of one engine, in scope now; soft: across flavors or engines, later
  position  INTEGER NOT NULL UNIQUE CHECK (position >= 1)                                        -- its place in the list the screens show
);
