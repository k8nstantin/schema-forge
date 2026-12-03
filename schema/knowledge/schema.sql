--
-- Name: knowledge; Type: SCHEMA; Schema: -; Owner: knowledge_owner
--

CREATE SCHEMA knowledge;


ALTER SCHEMA knowledge OWNER TO knowledge_owner;

--
-- Name: SCHEMA knowledge; Type: ACL; Schema: -; Owner: knowledge_owner
--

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

