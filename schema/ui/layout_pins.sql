-- ui.layout_pins: where a person fixed a table in a drawing, the one place a worked-out layout keeps; every other place is worked out afresh (decision canvas-state).
CREATE TABLE ui.layout_pins (
  id       UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),                 -- a UUIDv7 made with its row
  design   UUID NOT NULL REFERENCES cortex.designs (id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,    -- the design
  object   UUID NOT NULL,                                                                                   -- the table pinned
  drawing  TEXT NOT NULL CHECK (drawing IN ('family', 'table')),                                            -- the drawing it is pinned in: a family's link diagram, or a table's
  family   TEXT CHECK (length(family) >= 1),                                                                -- for a family's drawing, the family's name as the shape gives it; NULL for a table's
  centre   UUID,                                                                                            -- for a table's drawing, the table in its middle; NULL for a family's
  x        NUMERIC NOT NULL,                                                                                -- across, in the drawing's units, from its left
  y        NUMERIC NOT NULL,                                                                                -- down, in the drawing's units, from its top
  UNIQUE (design, id),
  CHECK ((drawing = 'family') = (family IS NOT NULL) AND (drawing = 'table') = (centre IS NOT NULL)),
  UNIQUE NULLS NOT DISTINCT (design, object, drawing, family, centre) DEFERRABLE INITIALLY DEFERRED,
  FOREIGN KEY (design, object) REFERENCES cortex.objects (design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
  FOREIGN KEY (design, centre) REFERENCES cortex.objects (design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED
);

CREATE INDEX layout_pins_object ON ui.layout_pins (design, object);
CREATE INDEX layout_pins_centre ON ui.layout_pins (design, centre);
