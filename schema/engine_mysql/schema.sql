CREATE SCHEMA engine_mysql AUTHORIZATION engine_mysql_owner;

COMMENT ON SCHEMA engine_mysql IS 'MySQL''s engine plugin, for MySQL 5.7, 8.0, 8.4 and 9.7 and its flavors: what only MySQL knows of a design, each table extending the cortex row of its kind with the same id; its connections'' details; and MySQL''s knowledge base, the facts of each build (the k_*_at tables) with their evidence (decisions service-plugins and knowledge-owner; docs/mysql_engine.xml, docs/engine_knowledge.xml)';

GRANT USAGE ON SCHEMA engine_mysql TO cortex_owner WITH GRANT OPTION;
GRANT USAGE ON SCHEMA engine_mysql TO cortex_service;
GRANT USAGE ON SCHEMA engine_mysql TO cortex_agent;
GRANT USAGE ON SCHEMA engine_mysql TO cortex_reader;
GRANT USAGE ON SCHEMA engine_mysql TO engine_mysql_service;
SET SESSION AUTHORIZATION cortex_owner;
GRANT USAGE ON SCHEMA engine_mysql TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT USAGE ON SCHEMA engine_mysql TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT USAGE ON SCHEMA engine_mysql TO knowledge_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT USAGE ON SCHEMA engine_mysql TO knowledge_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT USAGE ON SCHEMA engine_mysql TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT USAGE ON SCHEMA engine_mysql TO ui_service;
RESET SESSION AUTHORIZATION;
