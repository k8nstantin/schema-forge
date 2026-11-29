-- ui's seeds: what it declares to the cortex, loaded by cortex_owner when it is plugged in: its tables as plugs. It
-- declares no engine, version, flavor or kind: a feature belongs to no engine, and its rows are of every engine's designs.

INSERT INTO cortex.plugin_tables (plugin, name, extends, comment) VALUES
  ('ui', 'subject_areas', NULL, 'the families a person names by hand in a namespace'),
  ('ui', 'object_places', 'objects', 'an object put in a subject area of its own namespace by hand'),
  ('ui', 'layout_pins', NULL, 'where a person fixed a table in a drawing'),
  ('ui', 'pinned_notes', NULL, 'a note pinned to the design, a namespace or an object'),
  ('ui', 'custom_perspectives', NULL, 'a perspective a person or the agent chose and saved'),
  ('ui', 'perspective_members', NULL, 'the objects a custom perspective shows, in its order');
