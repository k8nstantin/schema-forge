-- The cortex's version 5: a derived plugin (task SF-158, step 10; decision insight-layer). A plugin whose rows are
-- worked out from a design's own rows (insight: the links its objects' bodies state) is rebuilt from them, never
-- logged: a turn changes the design, and the plugin works its rows out again. Such a plugin's card says logged = false;
-- cortex.fit_plugin then fences its tables and gives them their grants as for any plugin, and puts no history on them.
-- Every statement adds or replaces (rule the-schema-grows-by-versions).

ALTER TABLE cortex.plugins ADD COLUMN logged BOOLEAN NOT NULL DEFAULT true;
COMMENT ON COLUMN cortex.plugins.logged IS 'true when every change of its rows is an operation of a turn, logged in cortex.row_changes; false for a derived plugin, whose rows are worked out again from the design (insight), never logged';

-- step 5: the plugin's side, run as its owner: as version 1, and history only on a logged plugin's tables
CREATE OR REPLACE FUNCTION cortex.fit_plugin(plugin text) RETURNS void LANGUAGE plpgsql SET search_path = pg_catalog, cortex AS $$
DECLARE
  p    cortex.plugins;
  tabs text[];
BEGIN
  SELECT * INTO STRICT p FROM cortex.plugins WHERE id = plugin;
  IF current_user <> p.namespace || '_owner' THEN
    RAISE EXCEPTION 'fit_plugin %: run it as %, the owner of %', plugin, p.namespace || '_owner', p.namespace;
  END IF;
  SELECT coalesce(array_agg(name ORDER BY name), '{}') INTO tabs FROM cortex.plugin_tables WHERE plugin_tables.plugin = fit_plugin.plugin;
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
END $$;

COMMENT ON FUNCTION cortex.fit_plugin(text) IS 'the plugin''s side of plugging in, run as its owner: its tables written by its service account alone, read by the cortex''s accounts, fenced, and logged unless the plugin is derived (cortex.plugins.logged)';
