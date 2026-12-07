CREATE SCHEMA knowledge AUTHORIZATION knowledge_owner;

COMMENT ON SCHEMA knowledge IS 'the engines'' knowledge, shared and engine-neutral as the cortex is, global to every design: builds, dimensions, subjects, sources and passages, probes and their runs, harvests, the refresher''s own log, and the rules as rows; each engine''s typed facts are in its own schema (decisions knowledge-owner and knowledge-global-tables; docs/engine_knowledge.xml)';

GRANT USAGE ON SCHEMA knowledge TO cortex_owner WITH GRANT OPTION;
GRANT USAGE ON SCHEMA knowledge TO cortex_service;
GRANT USAGE ON SCHEMA knowledge TO cortex_agent;
GRANT USAGE ON SCHEMA knowledge TO cortex_reader;
GRANT USAGE ON SCHEMA knowledge TO knowledge_service;
SET SESSION AUTHORIZATION cortex_owner;
GRANT USAGE ON SCHEMA knowledge TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT USAGE ON SCHEMA knowledge TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT USAGE ON SCHEMA knowledge TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT USAGE ON SCHEMA knowledge TO ui_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT USAGE ON SCHEMA knowledge TO engine_mysql_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT USAGE ON SCHEMA knowledge TO engine_mysql_service;
RESET SESSION AUTHORIZATION;
