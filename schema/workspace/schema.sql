CREATE SCHEMA workspace AUTHORIZATION workspace_owner;

COMMENT ON SCHEMA workspace IS 'where the work is done: the workspaces, their connections and what each design is read from; later its people, their roles and what they share (docs/reading_a_source.xml)';

GRANT USAGE ON SCHEMA workspace TO cortex_owner WITH GRANT OPTION;
GRANT USAGE ON SCHEMA workspace TO cortex_service;
GRANT USAGE ON SCHEMA workspace TO cortex_agent;
GRANT USAGE ON SCHEMA workspace TO cortex_reader;
GRANT USAGE ON SCHEMA workspace TO workspace_service;
GRANT USAGE ON SCHEMA workspace TO sonar_owner;
GRANT USAGE ON SCHEMA workspace TO sonar_service;
GRANT USAGE ON SCHEMA workspace TO engine_mysql_owner;
GRANT USAGE ON SCHEMA workspace TO engine_mysql_service;
