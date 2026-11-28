-- ui.layout_pins: where a person fixed a table in a drawing, the one place a worked-out layout keeps; every other place is worked out afresh (decision canvas-state).
CREATE TABLE ui.layout_pins (
  id       UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),                 -- a UUIDv7 made with its row
  design   UUID NOT NULL REFERENCES cortex.designs (id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,    -- the design
  object   UUID NOT NULL,                                                                                   -- the table pinned
  drawing  TEXT NOT NULL CHECK (drawing IN ('family', 'table')),                                            -- the drawing it is pinned in: a family's link diagram, or a table's
  scope    TEXT NOT NULL CHECK (length(scope) >= 1),                                                        -- which one: the family's name for a family's drawing, the middle table's id for a table's
  x        NUMERIC NOT NULL,                                                                                -- across, in the drawing's units, from its left
  y        NUMERIC NOT NULL,                                                                                -- down, in the drawing's units, from its top
  UNIQUE (design, id),
  UNIQUE (design, object, drawing, scope) DEFERRABLE INITIALLY DEFERRED,
  FOREIGN KEY (design, object) REFERENCES cortex.objects (design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED
);

CREATE INDEX layout_pins_object ON ui.layout_pins (design, object);
