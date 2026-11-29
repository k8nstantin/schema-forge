-- insight's seeds: what it declares to the cortex, loaded by cortex_owner when it is plugged in: its tables as plugs. It
-- declares no engine, version, flavor or kind: a feature belongs to no engine, and its rows are of every engine's designs.

INSERT INTO cortex.plugin_tables (plugin, name, extends, comment) VALUES
  ('insight', 'link_builds', NULL, 'when a design''s links were last worked out, and how many'),
  ('insight', 'links', NULL, 'one fact an object states about another, read from its body or taken from the model');
