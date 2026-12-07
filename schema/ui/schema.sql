CREATE SCHEMA ui AUTHORIZATION ui_owner;

COMMENT ON SCHEMA ui IS 'the UI''s own state, a feature apart from the cortex: what people keep of what it shows (a person''s categories), every change an operation of a turn, undone with the design (decision canvas-state; docs/ui_screens.xml)';

GRANT USAGE ON SCHEMA ui TO cortex_owner;
GRANT USAGE ON SCHEMA ui TO cortex_service;
GRANT USAGE ON SCHEMA ui TO cortex_agent;
GRANT USAGE ON SCHEMA ui TO cortex_reader;
GRANT USAGE ON SCHEMA ui TO ui_service;
