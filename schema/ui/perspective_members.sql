-- ui.perspective_members: the objects a custom perspective shows, in its order, each with the colour it is drawn in there.
CREATE TABLE ui.perspective_members (
  id           UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),                 -- a UUIDv7 made with its row
  design       UUID NOT NULL REFERENCES cortex.designs (id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,    -- the design
  perspective  UUID NOT NULL,                                                                                   -- the perspective it is in
  object       UUID NOT NULL,                                                                                   -- the object it shows
  position     NUMERIC NOT NULL CHECK (position > 0),                                                           -- its place in the perspective
  colour       TEXT CHECK (colour ~ '^#[0-9a-f]{6}$'),                                                          -- the colour it is drawn in there, as #rrggbb; NULL for its family's
  UNIQUE (design, id),
  UNIQUE (design, perspective, object) DEFERRABLE INITIALLY DEFERRED,
  UNIQUE (design, perspective, position) DEFERRABLE INITIALLY DEFERRED,
  FOREIGN KEY (design, perspective) REFERENCES ui.custom_perspectives (design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
  FOREIGN KEY (design, object) REFERENCES cortex.objects (design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED
);

CREATE INDEX perspective_members_object ON ui.perspective_members (design, object);
