-- knowledge.subject_kinds: the kinds of thing an engine's facts are about (a system variable, a privilege, a reserved word, a character set), each in a dimension and held by one typed table of its engine; declared by the engine's seeds.
CREATE TABLE knowledge.subject_kinds (
  id          UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),     -- a UUIDv7 made with its row
  engine      TEXT NOT NULL REFERENCES cortex.engines (id) ON DELETE CASCADE,                      -- the engine
  key         TEXT NOT NULL CHECK (key ~ '^[a-z][a-z0-9_]*$'),                                     -- as the engine names it (system_variable)
  name        TEXT NOT NULL CHECK (length(name) >= 1),                                             -- as people say it (System variable)
  dimension   UUID NOT NULL REFERENCES knowledge.dimensions (id),                                  -- the dimension a change of it belongs to (server.settings)
  facts       TEXT NOT NULL CHECK (facts ~ '^[a-z][a-z0-9_]*\.[a-z][a-z0-9_]*$'),                  -- the engine's typed table holding its facts (engine_mysql.k_variables_at)
  UNIQUE (engine, key)
);
