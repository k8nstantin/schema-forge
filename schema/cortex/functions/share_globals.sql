--
-- Name: share_globals(text); Type: FUNCTION; Schema: cortex; Owner: cortex_owner
--

CREATE FUNCTION cortex.share_globals(plugin text) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'cortex'
    AS $$
DECLARE
  p cortex.plugins;
  g text;
BEGIN
  SELECT * INTO STRICT p FROM cortex.plugins WHERE id = plugin;
  -- cortex_owner can give only what the tables' owner let it pass on, so a call by anyone else gives nothing more
  FOR g IN SELECT name FROM cortex.plugin_tables WHERE plugin_tables.plugin = share_globals.plugin AND global
             AND to_regclass(format('%I.%I', p.namespace, name)) IS NOT NULL ORDER BY name LOOP
    PERFORM cortex.grant_global(p.namespace, g);
  END LOOP;
END $$;


ALTER FUNCTION cortex.share_globals(plugin text) OWNER TO cortex_owner;

--
-- Name: FUNCTION share_globals(plugin text); Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON FUNCTION cortex.share_globals(plugin text) IS 'gives one plugin''s global tables to every other plugin already plugged in (REFERENCES to its owner, SELECT to its service account), as cortex_owner, which holds them with grant option from their owner';

--
-- Name: FUNCTION share_globals(plugin text); Type: ACL; Schema: cortex; Owner: cortex_owner
--

REVOKE ALL ON FUNCTION cortex.share_globals(plugin text) FROM PUBLIC;
GRANT ALL ON FUNCTION cortex.share_globals(plugin text) TO insight_owner;
GRANT ALL ON FUNCTION cortex.share_globals(plugin text) TO knowledge_owner;
GRANT ALL ON FUNCTION cortex.share_globals(plugin text) TO ui_owner;
GRANT ALL ON FUNCTION cortex.share_globals(plugin text) TO engine_mysql_owner;

