-- ui's version 2: the UI's own state designed afresh from the locked screens (the full design agreed 2026-12-02; rule
-- structures-first; ui/screen_map.toml), the owner's order of 2026-12-03 ("ui tables old design has to go, start
-- fresh, use the screens we designed"). Of version 1's six tables no screen reads or keeps any: a map is laid out from
-- the design every time, so no position, pin or note is kept, and the perspectives became the screens' own. They are
-- dropped with their rows. What the screens keep is a person's categories (screen 11): kept with the schema, undoable,
-- an object in one category. The trail of a walk (screens 1, 6) is the viewer's own and stays in the UI.

DROP TABLE ui.perspective_members;
DROP TABLE ui.custom_perspectives;
DROP TABLE ui.pinned_notes;
DROP TABLE ui.layout_pins;
DROP TABLE ui.object_places;
DROP TABLE ui.subject_areas;
SELECT cortex.unregister_table('ui', t) FROM unnest(ARRAY['perspective_members', 'custom_perspectives', 'pinned_notes', 'layout_pins', 'object_places', 'subject_areas']) t;

-- a category a person makes on the map, by a lasso or by a rule on names
CREATE TABLE ui.categories (
  id              UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),
  design          UUID NOT NULL REFERENCES cortex.designs (id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
  name            TEXT NOT NULL CHECK (length(name) >= 1),
  colour          TEXT NOT NULL CHECK (colour ~ '^#[0-9A-Fa-f]{6}$'),
  made_by         TEXT NOT NULL CHECK (made_by IN ('lasso', 'rule')),
  rule            TEXT CHECK (length(rule) >= 1),
  case_sensitive  BOOLEAN,
  position        INTEGER NOT NULL CHECK (position >= 1),
  UNIQUE (design, id),
  UNIQUE (design, name) DEFERRABLE INITIALLY DEFERRED,
  UNIQUE (design, position) DEFERRABLE INITIALLY DEFERRED,
  CHECK ((made_by = 'rule') = (rule IS NOT NULL)),
  CHECK ((rule IS NULL) = (case_sensitive IS NULL))
);
COMMENT ON TABLE ui.categories IS 'a category a person makes on the map (screen 11), by a lasso or by a rule on names, with its colour; the map is then drawn by categories, each a column of its own; kept with the design and undone with it';
COMMENT ON COLUMN ui.categories.id IS 'a UUIDv7 made with its row';
COMMENT ON COLUMN ui.categories.design IS 'the design';
COMMENT ON COLUMN ui.categories.name IS 'its name, as the person gave it (Phone contact pipeline)';
COMMENT ON COLUMN ui.categories.colour IS 'its colour, #rrggbb';
COMMENT ON COLUMN ui.categories.made_by IS 'lasso: objects picked on the map; rule: every object whose name the rule matches';
COMMENT ON COLUMN ui.categories.rule IS 'for a rule, the rule as the person wrote it (name contains InActive); NULL for a lasso';
COMMENT ON COLUMN ui.categories.case_sensitive IS 'for a rule, whether letter case matters; NULL for a lasso';
COMMENT ON COLUMN ui.categories.position IS 'its place among the design''s categories, left to right on the map';
SELECT cortex.register_table('ui', 'categories', NULL, 'a category a person makes on the map');

CREATE TABLE ui.category_members (
  id        UUID NOT NULL PRIMARY KEY DEFAULT uuidv7() CHECK (uuid_extract_version(id) = 7),
  design    UUID NOT NULL REFERENCES cortex.designs (id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
  category  UUID NOT NULL,
  object    UUID NOT NULL,
  UNIQUE (design, id),
  UNIQUE (design, object) DEFERRABLE INITIALLY DEFERRED,
  FOREIGN KEY (design, category) REFERENCES ui.categories (design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
  FOREIGN KEY (design, object) REFERENCES cortex.objects (design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED
);
COMMENT ON TABLE ui.category_members IS 'an object in a category; an object is in one category at most, and goes from it when it goes from the design';
COMMENT ON COLUMN ui.category_members.id IS 'a UUIDv7 made with its row';
COMMENT ON COLUMN ui.category_members.design IS 'the design';
COMMENT ON COLUMN ui.category_members.category IS 'the category';
COMMENT ON COLUMN ui.category_members.object IS 'the object';
SELECT cortex.register_table('ui', 'category_members', NULL, 'an object in a category');

SELECT cortex.fit_plugin('ui');
