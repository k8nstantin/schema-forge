--
-- Name: ui; Type: SCHEMA; Schema: -; Owner: ui_owner
--

CREATE SCHEMA ui;


ALTER SCHEMA ui OWNER TO ui_owner;

--
-- Name: SCHEMA ui; Type: ACL; Schema: -; Owner: ui_owner
--

GRANT USAGE ON SCHEMA ui TO cortex_owner;
GRANT USAGE ON SCHEMA ui TO cortex_service;
GRANT USAGE ON SCHEMA ui TO cortex_agent;
GRANT USAGE ON SCHEMA ui TO cortex_reader;
GRANT USAGE ON SCHEMA ui TO ui_service;

