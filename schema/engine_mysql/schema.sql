--
-- Name: engine_mysql; Type: SCHEMA; Schema: -; Owner: engine_mysql_owner
--

CREATE SCHEMA engine_mysql;


ALTER SCHEMA engine_mysql OWNER TO engine_mysql_owner;

--
-- Name: SCHEMA engine_mysql; Type: ACL; Schema: -; Owner: engine_mysql_owner
--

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

