--
-- Name: designs_of(name); Type: FUNCTION; Schema: cortex; Owner: cortex_owner
--

CREATE FUNCTION cortex.designs_of(asking name) RETURNS SETOF uuid
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'cortex'
    AS $$
  SELECT g.id FROM cortex.designs g JOIN cortex.engines e ON e.id = g.engine JOIN cortex.plugins p ON p.id = e.plugin
   WHERE p.account = designs_of.asking
  UNION ALL
  SELECT g.id FROM cortex.designs g
   WHERE EXISTS (SELECT 1 FROM cortex.plugins f WHERE f.kind = 'feature' AND f.account = designs_of.asking)
$$;


ALTER FUNCTION cortex.designs_of(asking name) OWNER TO cortex_owner;

--
-- Name: FUNCTION designs_of(asking name); Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON FUNCTION cortex.designs_of(asking name) IS 'the designs whose rows the asking account may see: an engine plugin''s service account its engine''s, a feature''s every design; the fence of row-level security, worked out once per statement';

--
-- Name: FUNCTION designs_of(asking name); Type: ACL; Schema: cortex; Owner: cortex_owner
--

REVOKE ALL ON FUNCTION cortex.designs_of(asking name) FROM PUBLIC;
GRANT ALL ON FUNCTION cortex.designs_of(asking name) TO cortex_service;
GRANT ALL ON FUNCTION cortex.designs_of(asking name) TO cortex_agent;
GRANT ALL ON FUNCTION cortex.designs_of(asking name) TO cortex_reader;
GRANT ALL ON FUNCTION cortex.designs_of(asking name) TO insight_owner;
GRANT ALL ON FUNCTION cortex.designs_of(asking name) TO insight_service;
GRANT ALL ON FUNCTION cortex.designs_of(asking name) TO knowledge_owner;
GRANT ALL ON FUNCTION cortex.designs_of(asking name) TO knowledge_service;
GRANT ALL ON FUNCTION cortex.designs_of(asking name) TO ui_owner;
GRANT ALL ON FUNCTION cortex.designs_of(asking name) TO ui_service;
GRANT ALL ON FUNCTION cortex.designs_of(asking name) TO engine_mysql_owner;
GRANT ALL ON FUNCTION cortex.designs_of(asking name) TO engine_mysql_service;

