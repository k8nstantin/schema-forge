-- knowledge.traits: a column of an engine's design tables a rule may test (a table's collation, the sql_mode a routine was made under, an event's time zone, a privilege an account holds, a setting of the instance), registered by the engine with how its table reaches what is judged, so every trait condition names a real column and the evaluator joins it without a special case.
CREATE TABLE knowledge.traits (
  id           UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),     -- a UUIDv7 made with its row
  engine       TEXT NOT NULL REFERENCES cortex.engines (id) ON DELETE CASCADE,                      -- the engine whose design tables hold it
  object_kind  TEXT REFERENCES cortex.object_kinds (id) ON DELETE CASCADE,                          -- the kind of object it belongs to (mysql/event); NULL for a trait of the whole instance (joins_by design)
  key          TEXT NOT NULL CHECK (key ~ '^[a-z][a-z0-9_]*$'),                                     -- as rules name it (time_zone)
  table_name   TEXT NOT NULL CHECK (table_name ~ '^[a-z][a-z0-9_]*\.[a-z][a-z0-9_]*$'),            -- the table holding it (engine_mysql.events; cortex.objects for what every object has)
  column_name  TEXT NOT NULL CHECK (column_name ~ '^[a-z][a-z0-9_]*$'),                            -- its column (time_zone)
  joins_by     TEXT NOT NULL DEFAULT 'id' CHECK (joins_by IN ('id', 'object', 'grantee', 'design')),  -- how a row of its table reaches what is judged: id (the row is the object, its id the object's), object (its object column), grantee (its grantee column, the account), design (its design: one instance per design)
  UNIQUE NULLS NOT DISTINCT (engine, object_kind, key),
  CHECK (split_part(object_kind, '/', 1) = engine),
  CHECK ((joins_by = 'design') = (object_kind IS NULL))
);
