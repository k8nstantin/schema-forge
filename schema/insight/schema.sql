--
-- Name: insight; Type: SCHEMA; Schema: -; Owner: insight_owner
--

CREATE SCHEMA insight;


ALTER SCHEMA insight OWNER TO insight_owner;

--
-- Name: SCHEMA insight; Type: ACL; Schema: -; Owner: insight_owner
--

GRANT USAGE ON SCHEMA insight TO cortex_owner;
GRANT USAGE ON SCHEMA insight TO cortex_service;
GRANT USAGE ON SCHEMA insight TO cortex_agent;
GRANT USAGE ON SCHEMA insight TO cortex_reader;
GRANT USAGE ON SCHEMA insight TO insight_service;

