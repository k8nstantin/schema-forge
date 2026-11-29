-- ui.pinned_notes: a note a person or the agent pins to the design, a namespace or an object, shown where it is pinned.
CREATE TABLE ui.pinned_notes (
  id         UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),                 -- a UUIDv7 made with its row: when it was written
  design     UUID NOT NULL REFERENCES cortex.designs (id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,    -- the design
  namespace  UUID,                                                                                            -- the namespace it is pinned to; NULL when pinned to an object or the design
  object     UUID,                                                                                            -- the object it is pinned to; NULL when pinned to a namespace or the design
  body       TEXT NOT NULL CHECK (length(body) >= 1),                                                         -- what it says
  author     TEXT NOT NULL CHECK (length(author) >= 1),                                                       -- who wrote it: a person's name, or the agent's
  position   NUMERIC NOT NULL CHECK (position > 0),                                                           -- its place among the notes pinned to the same thing
  UNIQUE (design, id),
  CHECK (namespace IS NULL OR object IS NULL),
  UNIQUE NULLS NOT DISTINCT (design, namespace, object, position) DEFERRABLE INITIALLY DEFERRED,
  FOREIGN KEY (design, namespace) REFERENCES cortex.namespaces (design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
  FOREIGN KEY (design, object) REFERENCES cortex.objects (design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED
);

CREATE INDEX pinned_notes_namespace ON ui.pinned_notes (design, namespace);
CREATE INDEX pinned_notes_object ON ui.pinned_notes (design, object);
