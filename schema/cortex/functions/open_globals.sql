--
-- Name: open_globals(text); Type: FUNCTION; Schema: cortex; Owner: cortex_owner
--

CREATE FUNCTION cortex.open_globals(plugin text) RETURNS void
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog', 'cortex'
    AS $$
DECLARE
  g record;
BEGIN
  FOR g IN SELECT o.namespace, pt.name FROM cortex.plugin_tables pt JOIN cortex.plugins o ON o.id = pt.plugin
            WHERE pt.global AND pt.plugin <> open_globals.plugin
              AND to_regclass(format('%I.%I', o.namespace, pt.name)) IS NOT NULL ORDER BY o.namespace, pt.name LOOP
    PERFORM cortex.grant_global(g.namespace, g.name);
  END LOOP;
END $$;


ALTER FUNCTION cortex.open_globals(plugin text) OWNER TO cortex_owner;

--
-- Name: FUNCTION open_globals(plugin text); Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON FUNCTION cortex.open_globals(plugin text) IS 'gives every other plugin''s global table again, in one order, so this plugin''s owner may reference it and its service account read it';

--
-- Name: FUNCTION open_globals(plugin text); Type: ACL; Schema: cortex; Owner: cortex_owner
--

REVOKE ALL ON FUNCTION cortex.open_globals(plugin text) FROM PUBLIC;

