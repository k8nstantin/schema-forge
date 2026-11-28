-- ui.custom_perspectives: a perspective a person or the agent chose and saved, by name: its tables, in its order, with their colours (decision canvas-state; drawn after the first canvas).
CREATE TABLE ui.custom_perspectives (
  id           UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),                 -- a UUIDv7 made with its row, kept when the name changes
  design       UUID NOT NULL REFERENCES cortex.designs (id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,    -- the design
  name         TEXT NOT NULL CHECK (length(name) >= 1),                                                         -- as people call it (checkout path)
  description  TEXT,                                                                                            -- what it is for; NULL when not written
  position     NUMERIC NOT NULL CHECK (position > 0),                                                           -- its place among the design's perspectives
  UNIQUE (design, id),
  UNIQUE (design, name) DEFERRABLE INITIALLY DEFERRED,
  UNIQUE (design, position) DEFERRABLE INITIALLY DEFERRED
);
