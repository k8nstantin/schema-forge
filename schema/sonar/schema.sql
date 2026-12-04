CREATE SCHEMA sonar AUTHORIZATION sonar_owner;

COMMENT ON SCHEMA sonar IS 'Sonar, the reading of sources: its captures of objects and of statistics and what they answered, each capture''s tables its own, the populates of objects into cortex and their checks against the source, the statistics'' measures, and its settings and steps; nothing points at it (docs/reading_a_source.xml)';

GRANT USAGE ON SCHEMA sonar TO cortex_owner;
GRANT USAGE ON SCHEMA sonar TO cortex_service;
GRANT USAGE ON SCHEMA sonar TO cortex_agent;
GRANT USAGE ON SCHEMA sonar TO cortex_reader;
GRANT USAGE ON SCHEMA sonar TO sonar_service;
GRANT USAGE ON SCHEMA sonar TO engine_mysql_owner;
GRANT USAGE ON SCHEMA sonar TO engine_mysql_service;
