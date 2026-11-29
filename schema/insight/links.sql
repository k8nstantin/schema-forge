-- insight.links: one fact an object states about another (what calls, reads, writes, makes, changes or drops what), read from its body with the line and the statement as evidence, or taken from the model; worked out again whenever a turn changes the design, never typed and never logged.
CREATE TABLE insight.links (
  id                UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),                                   -- a UUIDv7 made with its row
  design            UUID NOT NULL REFERENCES cortex.designs (id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,                      -- the design
  object            UUID NOT NULL,                                                                                                     -- the object that states it (a procedure, a trigger, a view, a table with a foreign key)
  verb              TEXT NOT NULL CHECK (verb IN ('calls', 'reads', 'writes', 'creates', 'alters', 'drops', 'on', 'references', 'uses')),  -- what it does to the other: calls a routine; reads, writes, creates, alters or drops a table; is on its table (a trigger); references it by a foreign key; uses it as the engine declares (a library, a MERGE table's tables)
  target            UUID,                                                                                                              -- the object it names, when the name resolves in the design; NULL when it does not, or when that object has gone since the links were worked out
  target_namespace  TEXT CHECK (length(target_namespace) >= 1),                                                                        -- the namespace of the name as the body gives it or implies it; NULL when the name says none and none is implied
  target_name       TEXT CHECK (length(target_name) >= 1),                                                                             -- the name as written, unquoted; NULL for a name built while it runs
  pattern           TEXT CHECK (length(pattern) >= 1),                                                                                 -- for a name built while it runs, a LIKE pattern of its fixed parts (log\_%): every table it can reach; NULL otherwise
  source            TEXT NOT NULL CHECK (source IN ('body', 'model')),                                                                 -- body: read from the object's definition; model: a dependency the engine declares, a foreign key or a trigger's table
  line              INTEGER CHECK (line >= 1),                                                                                         -- for a fact read from a body, the line of the body it is on; NULL for the model's
  statement         TEXT CHECK (length(statement) >= 1),                                                                               -- for a fact read from a body, the statement it is in, as written; NULL for the model's
  position          INTEGER NOT NULL CHECK (position >= 1),                                                                            -- its place among its object's links, in the order they were read
  UNIQUE (design, id),
  UNIQUE (design, object, position),
  CHECK (target IS NOT NULL OR target_name IS NOT NULL OR pattern IS NOT NULL),
  CHECK ((source = 'body') = (line IS NOT NULL AND statement IS NOT NULL)),
  CHECK (target_name IS NULL OR pattern IS NULL),
  FOREIGN KEY (design, object) REFERENCES cortex.objects (design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
  FOREIGN KEY (design, target) REFERENCES cortex.objects (design, id) ON DELETE SET NULL (target) DEFERRABLE INITIALLY DEFERRED
);

CREATE INDEX links_object ON insight.links (design, object);
CREATE INDEX links_target ON insight.links (design, target);
