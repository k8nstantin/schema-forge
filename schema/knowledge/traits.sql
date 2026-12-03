-- knowledge.traits: a column of an engine's design tables a rule may test (a table's collation, the sql_mode a routine was made under, an event's time zone, an object's kind), registered by the engine so every trait condition names a real column of a real kind of object.
CREATE TABLE knowledge.traits (
  id           UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),     -- a UUIDv7 made with its row
  engine       TEXT NOT NULL REFERENCES cortex.engines (id) ON DELETE CASCADE,                      -- the engine whose design tables hold it
  object_kind  TEXT NOT NULL REFERENCES cortex.object_kinds (id) ON DELETE CASCADE,                 -- the kind of object it belongs to (mysql/event)
  key          TEXT NOT NULL CHECK (key ~ '^[a-z][a-z0-9_]*$'),                                     -- as rules name it (time_zone)
  table_name   TEXT NOT NULL CHECK (table_name ~ '^[a-z][a-z0-9_]*\.[a-z][a-z0-9_]*$'),            -- the table holding it (engine_mysql.events; cortex.objects for what every object has)
  column_name  TEXT NOT NULL CHECK (column_name ~ '^[a-z][a-z0-9_]*$'),                            -- its column (time_zone)
  UNIQUE (engine, object_kind, key),
  CHECK (split_part(object_kind, '/', 1) = engine)
);
