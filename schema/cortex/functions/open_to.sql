SET ROLE cortex_owner;

CREATE FUNCTION cortex.open_to(plugin text) RETURNS void
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog', 'cortex'
    AS $$
DECLARE
  p cortex.plugins;
BEGIN
  SELECT * INTO STRICT p FROM cortex.plugins WHERE id = plugin;
  EXECUTE format('GRANT USAGE ON SCHEMA cortex TO %I', p.namespace || '_owner');
  EXECUTE format('GRANT SELECT ON cortex.plugins, cortex.plugin_tables TO %I', p.namespace || '_owner');
  EXECUTE format('GRANT REFERENCES ON cortex.designs, cortex.namespaces, cortex.objects, cortex.columns, cortex.indexes, cortex.index_parts, cortex.constraints, cortex.constraint_columns TO %I',
                 p.namespace || '_owner');
  EXECUTE format('GRANT USAGE ON SCHEMA workspace TO %I', p.namespace || '_owner');
  EXECUTE format('GRANT REFERENCES ON workspace.connections, workspace.connection_tests TO %I', p.namespace || '_owner');
  EXECUTE format('GRANT REFERENCES ON cortex.engines, cortex.engine_versions, cortex.engine_flavors, cortex.object_kinds TO %I', p.namespace || '_owner');
  EXECUTE format('GRANT EXECUTE ON FUNCTION cortex.log_row(), cortex.designs_of(name), cortex.attach_history(text, text[]), cortex.fence(text, text[]), cortex.fit_plugin(text) TO %I',
                 p.namespace || '_owner');
  EXECUTE format('GRANT EXECUTE ON FUNCTION cortex.share_globals(text) TO %I', p.namespace || '_owner');
  PERFORM cortex.open_globals(plugin);
END $$;

COMMENT ON FUNCTION cortex.open_to(plugin text) IS 'what a plugin''s owner needs of the cortex to build on it: to see it, to reference the tables its own extend (a workspace''s connection, an extract, a connection''s test, the engines'' declarations and every other plugin''s global table among them)';

REVOKE ALL ON FUNCTION cortex.open_to(plugin text) FROM PUBLIC;

RESET ROLE;
