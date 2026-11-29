-- ui.subject_areas: the families a person names by hand in a namespace, beside those the shape works out from names (a family the shape finds needs no row).
CREATE TABLE ui.subject_areas (
  id         UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),                 -- a UUIDv7 made with its row, kept when the name changes
  design     UUID NOT NULL REFERENCES cortex.designs (id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,    -- the design
  namespace  UUID NOT NULL,                                                                                   -- the namespace whose tables it groups
  name       TEXT NOT NULL CHECK (length(name) >= 1),                                                         -- as people call it (billing)
  colour     TEXT CHECK (colour ~ '^#[0-9a-f]{6}$'),                                                          -- the colour it is drawn in, as #rrggbb; NULL for the palette's next
  position   NUMERIC NOT NULL CHECK (position > 0),                                                           -- its place among its namespace's areas; one put between two takes their midpoint
  UNIQUE (design, id),
  UNIQUE (design, id, namespace),
  UNIQUE (design, namespace, name) DEFERRABLE INITIALLY DEFERRED,
  UNIQUE (design, namespace, position) DEFERRABLE INITIALLY DEFERRED,
  FOREIGN KEY (design, namespace) REFERENCES cortex.namespaces (design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED
);

CREATE INDEX subject_areas_namespace ON ui.subject_areas (design, namespace);
