CREATE SCHEMA insight AUTHORIZATION insight_owner;

GRANT USAGE ON SCHEMA insight TO cortex_owner;
GRANT USAGE ON SCHEMA insight TO cortex_service;
GRANT USAGE ON SCHEMA insight TO cortex_agent;
GRANT USAGE ON SCHEMA insight TO cortex_reader;
GRANT USAGE ON SCHEMA insight TO insight_service;
