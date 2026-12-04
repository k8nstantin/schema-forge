SET ROLE cortex_owner;

CREATE FUNCTION cortex.engines_of(asking name) RETURNS SETOF text
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'cortex'
    AS $$
  SELECT e.id FROM cortex.engines e JOIN cortex.plugins p ON p.id = e.plugin
   WHERE p.account = engines_of.asking OR (p.namespace || '_owner') = engines_of.asking
$$;

COMMENT ON FUNCTION cortex.engines_of(asking name) IS 'the engines whose plugin''s service account or owner is asking: the fence of the workspace''s connections and of Sonar''s captures, worked out once per statement (an engine''s owner asks from its populate functions, which run as it)';

REVOKE ALL ON FUNCTION cortex.engines_of(asking name) FROM PUBLIC;
GRANT ALL ON FUNCTION cortex.engines_of(asking name) TO cortex_service;
GRANT ALL ON FUNCTION cortex.engines_of(asking name) TO cortex_agent;
GRANT ALL ON FUNCTION cortex.engines_of(asking name) TO cortex_reader;
GRANT ALL ON FUNCTION cortex.engines_of(asking name) TO insight_service;
GRANT ALL ON FUNCTION cortex.engines_of(asking name) TO knowledge_service;
GRANT ALL ON FUNCTION cortex.engines_of(asking name) TO ui_service;
GRANT ALL ON FUNCTION cortex.engines_of(asking name) TO engine_mysql_service;
GRANT ALL ON FUNCTION cortex.engines_of(asking name) TO engine_mysql_owner;
GRANT ALL ON FUNCTION cortex.engines_of(asking name) TO sonar_service;
GRANT ALL ON FUNCTION cortex.engines_of(asking name) TO workspace_service;

RESET ROLE;
