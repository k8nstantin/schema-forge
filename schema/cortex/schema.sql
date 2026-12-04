CREATE SCHEMA cortex AUTHORIZATION cortex_owner;

GRANT USAGE ON SCHEMA cortex TO cortex_service;
GRANT USAGE ON SCHEMA cortex TO cortex_agent;
GRANT USAGE ON SCHEMA cortex TO cortex_reader;
GRANT USAGE ON SCHEMA cortex TO insight_owner;
GRANT USAGE ON SCHEMA cortex TO insight_service;
GRANT USAGE ON SCHEMA cortex TO knowledge_owner;
GRANT USAGE ON SCHEMA cortex TO knowledge_service;
GRANT USAGE ON SCHEMA cortex TO ui_owner;
GRANT USAGE ON SCHEMA cortex TO ui_service;
GRANT USAGE ON SCHEMA cortex TO engine_mysql_owner;
GRANT USAGE ON SCHEMA cortex TO engine_mysql_service;
GRANT USAGE ON SCHEMA cortex TO sonar_owner;
GRANT USAGE ON SCHEMA cortex TO sonar_service;
GRANT USAGE ON SCHEMA cortex TO workspace_owner;
GRANT USAGE ON SCHEMA cortex TO workspace_service;
