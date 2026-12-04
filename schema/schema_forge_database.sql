-- The database schema_forge: made with the server's own locale (only its encoding is the source's, so a copy's server
-- and the owner's store make it alike), owned by cortex_owner, reached only by the service accounts. Run in the
-- server's postgres database (tools/sf/source_loader.py).

CREATE DATABASE schema_forge WITH OWNER = cortex_owner TEMPLATE = template0 ENCODING = 'UTF8';

REVOKE CONNECT,TEMPORARY ON DATABASE schema_forge FROM PUBLIC;
GRANT CONNECT ON DATABASE schema_forge TO cortex_service;
GRANT CONNECT ON DATABASE schema_forge TO cortex_agent;
GRANT CONNECT ON DATABASE schema_forge TO cortex_reader;
GRANT CONNECT ON DATABASE schema_forge TO insight_service;
GRANT CONNECT ON DATABASE schema_forge TO knowledge_service;
GRANT CONNECT ON DATABASE schema_forge TO ui_service;
GRANT CONNECT ON DATABASE schema_forge TO engine_mysql_service;
GRANT CONNECT ON DATABASE schema_forge TO sonar_service;
GRANT CONNECT ON DATABASE schema_forge TO workspace_service;
