--
-- Name: fit_plugin(text); Type: FUNCTION; Schema: cortex; Owner: cortex_owner
--

CREATE FUNCTION cortex.fit_plugin(plugin text) RETURNS void
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog', 'cortex'
    AS $$
DECLARE
  p     cortex.plugins;
  o     cortex.plugins;
  tabs  text[];
  conns text[];
  globs text[];
  t     text;
  mine  text;
BEGIN
  SELECT * INTO STRICT p FROM cortex.plugins WHERE id = plugin;
  IF current_user <> p.namespace || '_owner' THEN
    RAISE EXCEPTION 'fit_plugin %: run it as %, the owner of %', plugin, p.namespace || '_owner', p.namespace;
  END IF;
  SELECT coalesce(array_agg(name ORDER BY name) FILTER (WHERE NOT global AND extends IS DISTINCT FROM 'workspace_connections'), '{}'),
         coalesce(array_agg(name ORDER BY name) FILTER (WHERE extends = 'workspace_connections'), '{}'),
         coalesce(array_agg(name ORDER BY name) FILTER (WHERE global), '{}')
    INTO tabs, conns, globs FROM cortex.plugin_tables WHERE plugin_tables.plugin = fit_plugin.plugin;
  EXECUTE format('REVOKE ALL ON SCHEMA %I FROM PUBLIC', p.namespace);
  EXECUTE format('GRANT USAGE ON SCHEMA %I TO cortex_service, cortex_agent, cortex_reader, %I', p.namespace, p.account);
  EXECUTE format('REVOKE ALL ON ALL TABLES IN SCHEMA %I FROM PUBLIC', p.namespace);
  EXECUTE format('REVOKE ALL ON ALL FUNCTIONS IN SCHEMA %I FROM PUBLIC', p.namespace);
  EXECUTE format('GRANT SELECT ON ALL TABLES IN SCHEMA %I TO cortex_service, cortex_agent, cortex_reader', p.namespace);
  EXECUTE format('GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA %I TO %I', p.namespace, p.account);
  -- the cortex's owner, for cortex.undo alone (it signs in as nobody; undo runs as it for the app and the agent)
  EXECUTE format('GRANT USAGE ON SCHEMA %I TO cortex_owner', p.namespace);
  EXECUTE format('GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA %I TO cortex_owner', p.namespace);
  IF p.logged THEN
    PERFORM cortex.attach_history(p.namespace, tabs);
  END IF;
  PERFORM cortex.fence(p.namespace, tabs);
  mine := 'id IN (SELECT id FROM cortex.workspace_connections WHERE engine IN (SELECT cortex.engines_of(current_user)))';
  FOREACH t IN ARRAY conns LOOP
    EXECUTE format('ALTER TABLE %I.%I ENABLE ROW LEVEL SECURITY', p.namespace, t);
    EXECUTE format('DROP POLICY IF EXISTS everyone ON %I.%I', p.namespace, t);
    EXECUTE format('CREATE POLICY everyone ON %I.%I TO cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true)', p.namespace, t);
    EXECUTE format('DROP POLICY IF EXISTS own_engine ON %I.%I', p.namespace, t);
    EXECUTE format('CREATE POLICY own_engine ON %I.%I TO PUBLIC USING (%s) WITH CHECK (%s)', p.namespace, t, mine, mine);
  END LOOP;
  -- a global table: the cortex's owner may pass on reading and referencing it, and passes them now to every plugin
  -- already plugged in; one plugged in later gets them from cortex.open_to and cortex.plug_in
  IF cardinality(globs) > 0 THEN
    EXECUTE format('GRANT USAGE ON SCHEMA %I TO cortex_owner WITH GRANT OPTION', p.namespace);
    FOREACH t IN ARRAY globs LOOP
      EXECUTE format('GRANT SELECT, REFERENCES ON %I.%I TO cortex_owner WITH GRANT OPTION', p.namespace, t);
    END LOOP;
    PERFORM cortex.share_globals(plugin);
  END IF;
END $$;


ALTER FUNCTION cortex.fit_plugin(plugin text) OWNER TO cortex_owner;

--
-- Name: FUNCTION fit_plugin(plugin text); Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON FUNCTION cortex.fit_plugin(plugin text) IS 'the plugin''s side of plugging in, run as its owner: its tables written by its service account alone, read by the cortex''s accounts; a design''s fenced by design and logged unless the plugin is derived; a connection''s fenced by engine, never logged; a global one neither, its reading and referencing held by cortex_owner with grant option, to be passed to every plugin';

--
-- Name: FUNCTION fit_plugin(plugin text); Type: ACL; Schema: cortex; Owner: cortex_owner
--

REVOKE ALL ON FUNCTION cortex.fit_plugin(plugin text) FROM PUBLIC;
GRANT ALL ON FUNCTION cortex.fit_plugin(plugin text) TO insight_owner;
GRANT ALL ON FUNCTION cortex.fit_plugin(plugin text) TO knowledge_owner;
GRANT ALL ON FUNCTION cortex.fit_plugin(plugin text) TO ui_owner;
GRANT ALL ON FUNCTION cortex.fit_plugin(plugin text) TO engine_mysql_owner;

