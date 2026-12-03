--
-- Name: cortex; Type: SCHEMA; Schema: -; Owner: cortex_owner
--

CREATE SCHEMA cortex;


ALTER SCHEMA cortex OWNER TO cortex_owner;

--
-- Name: SCHEMA cortex; Type: ACL; Schema: -; Owner: cortex_owner
--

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

