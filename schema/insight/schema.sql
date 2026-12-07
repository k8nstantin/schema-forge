CREATE SCHEMA insight AUTHORIZATION insight_owner;

COMMENT ON SCHEMA insight IS 'what is worked out about the model, a derived feature: rows worked out from each design and never logged, such as the links between objects read from their bodies with the line and statement as evidence (decision insight-layer)';

GRANT USAGE ON SCHEMA insight TO cortex_owner;
GRANT USAGE ON SCHEMA insight TO cortex_service;
GRANT USAGE ON SCHEMA insight TO cortex_agent;
GRANT USAGE ON SCHEMA insight TO cortex_reader;
GRANT USAGE ON SCHEMA insight TO insight_service;
