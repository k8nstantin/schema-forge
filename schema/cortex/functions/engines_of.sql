SET ROLE cortex_owner;

CREATE FUNCTION cortex.engines_of(asking name) RETURNS SETOF text
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'cortex'
    AS $$
  SELECT e.id FROM cortex.engines e JOIN cortex.plugins p ON p.id = e.plugin WHERE p.account = engines_of.asking
$$;

COMMENT ON FUNCTION cortex.engines_of(asking name) IS 'the engines whose plugin''s service account is asking: the fence of a workspace''s connections, worked out once per statement';

REVOKE ALL ON FUNCTION cortex.engines_of(asking name) FROM PUBLIC;
GRANT ALL ON FUNCTION cortex.engines_of(asking name) TO cortex_service;
GRANT ALL ON FUNCTION cortex.engines_of(asking name) TO cortex_agent;
GRANT ALL ON FUNCTION cortex.engines_of(asking name) TO cortex_reader;
GRANT ALL ON FUNCTION cortex.engines_of(asking name) TO insight_service;
GRANT ALL ON FUNCTION cortex.engines_of(asking name) TO knowledge_service;
GRANT ALL ON FUNCTION cortex.engines_of(asking name) TO ui_service;
GRANT ALL ON FUNCTION cortex.engines_of(asking name) TO engine_mysql_service;

RESET ROLE;
