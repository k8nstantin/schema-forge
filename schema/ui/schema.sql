CREATE SCHEMA ui AUTHORIZATION ui_owner;

GRANT USAGE ON SCHEMA ui TO cortex_owner;
GRANT USAGE ON SCHEMA ui TO cortex_service;
GRANT USAGE ON SCHEMA ui TO cortex_agent;
GRANT USAGE ON SCHEMA ui TO cortex_reader;
GRANT USAGE ON SCHEMA ui TO ui_service;
