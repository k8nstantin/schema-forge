CREATE SCHEMA cortex AUTHORIZATION cortex_owner;

COMMENT ON SCHEMA cortex IS 'the cortex, the information system every engine shares and that names none: designs and their history (branches, turns, operations, row changes, locked versions), the model every engine shares (namespaces, objects, columns, indexes, keys, dependencies) and the plugs every engine fits into (plugins, engines, versions, flavors, kinds of object) (decision cortex-and-engine-schemas)';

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
