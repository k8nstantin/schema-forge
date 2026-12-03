-- knowledge's seeds: what it declares to the cortex, loaded by cortex_owner when it is plugged in: its tables as global
-- plugs (decision knowledge-global-tables). It declares no engine and writes no row of its own: the dimensions
-- (schema/knowledge/knowledge_dimensions.toml) and each engine's subject kinds, traits and probes are written by the
-- refresher, knowledge's only writer.

INSERT INTO cortex.plugin_tables (plugin, name, extends, global, comment) VALUES
  ('knowledge', 'dimensions', NULL, true, 'what a change can come from, each hard or soft'),
  ('knowledge', 'builds', NULL, true, 'every server build the knowledge has met, with its image''s digest'),
  ('knowledge', 'refreshes', NULL, true, 'one run of the refresher, asked for by a person'),
  ('knowledge', 'stage_runs', NULL, true, 'one stage of one refresh, on one build or none'),
  ('knowledge', 'verifications', NULL, true, 'one self-check of one stage run, passed or failed'),
  ('knowledge', 'subject_kinds', NULL, true, 'the kinds of thing an engine''s facts are about'),
  ('knowledge', 'subjects', NULL, true, 'one thing facts are about, as the engine names it'),
  ('knowledge', 'subject_categories', NULL, true, 'what a subject governs, our grouping'),
  ('knowledge', 'sources', NULL, true, 'one document or source file read as evidence'),
  ('knowledge', 'passages', NULL, true, 'one passage of a source, with its embedding where vectors are on'),
  ('knowledge', 'harvests', NULL, true, 'one sweep of one kind on one build, and whether it was complete'),
  ('knowledge', 'probes', NULL, true, 'one test run on every build, kept as data'),
  ('knowledge', 'probe_runs', NULL, true, 'one run of one probe on one subject on one build, with the server''s answer'),
  ('knowledge', 'traits', NULL, true, 'a design column a rule may test'),
  ('knowledge', 'rules', NULL, true, 'one rule of an engine, as a row'),
  ('knowledge', 'rule_fact_conditions', NULL, true, 'a rule''s condition on a fact across the move'),
  ('knowledge', 'rule_trait_conditions', NULL, true, 'a rule''s condition on a design''s object'),
  ('knowledge', 'rule_move_conditions', NULL, true, 'a rule''s condition on the move itself'),
  ('knowledge', 'rule_evidence', NULL, true, 'what a rule rests on'),
  ('knowledge', 'rule_crossings', NULL, true, 'one rule leading into another dimension'),
  ('knowledge', 'hops', NULL, true, 'one move between two version lines, by one method');
