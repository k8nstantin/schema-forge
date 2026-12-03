-- The cortex's version 8: an engine plugin's migration may add a kind of object (rule structures-first: engine_mysql's
-- complete schema adds plugins, mysql/plugin). An engine's kinds are rows of cortex.object_kinds its seeds write at
-- version 1; a kind a later version adds is registered by its migration, as a table is (cortex.register_table).

CREATE FUNCTION cortex.register_object_kind(plugin text, kind text, name text, has_columns boolean, details text, since text)
  RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, cortex AS $$
DECLARE
  p cortex.plugins;
BEGIN
  SELECT * INTO STRICT p FROM cortex.plugins WHERE id = register_object_kind.plugin;
  IF current_setting('role') IS DISTINCT FROM p.owner THEN
    RAISE EXCEPTION 'register_object_kind %: run it as %, the owner of %', plugin, p.owner, p.namespace USING ERRCODE = 'insufficient_privilege';
  END IF;
  IF p.kind <> 'engine' OR NOT EXISTS (SELECT 1 FROM cortex.engines e WHERE e.id = p.id) THEN
    RAISE EXCEPTION 'register_object_kind %: only an engine plugin declares kinds of object', plugin USING ERRCODE = 'insufficient_privilege';
  END IF;
  IF details IS NOT NULL AND NOT EXISTS (SELECT 1 FROM cortex.plugin_tables pt WHERE pt.plugin = p.id AND pt.name = register_object_kind.details) THEN
    RAISE EXCEPTION 'register_object_kind %: % is not a registered table of %', plugin, details, plugin USING ERRCODE = 'insufficient_privilege';
  END IF;
  INSERT INTO cortex.object_kinds (id, engine, kind, name, has_columns, details, position, since)
  VALUES (p.id || '/' || register_object_kind.kind, p.id, register_object_kind.kind, register_object_kind.name, register_object_kind.has_columns,
          register_object_kind.details, (SELECT coalesce(max(k.position), 0) + 1 FROM cortex.object_kinds k WHERE k.engine = p.id), register_object_kind.since);
END $$;
COMMENT ON FUNCTION cortex.register_object_kind(text, text, text, boolean, text, text) IS 'registers a kind of object an engine plugin''s migration adds, as a row of cortex.object_kinds after the engine''s last: refused unless run as the plugin''s owner, for an engine, with a details table the plugin registered';
REVOKE ALL ON FUNCTION cortex.register_object_kind(text, text, text, boolean, text, text) FROM PUBLIC;

-- step 2: as version 7, and register_object_kind given with register_table
CREATE OR REPLACE FUNCTION cortex.open_to(plugin text) RETURNS void LANGUAGE plpgsql SET search_path = pg_catalog, cortex AS $$
DECLARE
  p cortex.plugins;
BEGIN
  SELECT * INTO STRICT p FROM cortex.plugins WHERE id = plugin;
  EXECUTE format('GRANT USAGE ON SCHEMA cortex TO %I', p.namespace || '_owner');
  EXECUTE format('GRANT SELECT ON cortex.plugins, cortex.plugin_tables TO %I', p.namespace || '_owner');
  EXECUTE format('GRANT REFERENCES ON cortex.designs, cortex.namespaces, cortex.objects, cortex.columns, cortex.indexes, cortex.index_parts, cortex.constraints, cortex.constraint_columns TO %I',
                 p.namespace || '_owner');
  EXECUTE format('GRANT REFERENCES ON cortex.workspace_connections TO %I', p.namespace || '_owner');
  EXECUTE format('GRANT REFERENCES ON cortex.engines, cortex.engine_versions, cortex.engine_flavors, cortex.object_kinds TO %I', p.namespace || '_owner');
  EXECUTE format('GRANT EXECUTE ON FUNCTION cortex.log_row(), cortex.designs_of(name), cortex.attach_history(text, text[]), cortex.fence(text, text[]), cortex.fit_plugin(text) TO %I',
                 p.namespace || '_owner');
  EXECUTE format('GRANT EXECUTE ON FUNCTION cortex.register_table(text, text, text, text), cortex.register_object_kind(text, text, text, boolean, text, text) TO %I', p.namespace || '_owner');
  EXECUTE format('GRANT EXECUTE ON FUNCTION cortex.register_global_table(text, text, text), cortex.share_globals(text) TO %I', p.namespace || '_owner');
  PERFORM cortex.open_globals(plugin);
END $$;
COMMENT ON FUNCTION cortex.open_to(text) IS 'what a plugin''s owner needs of the cortex to build on it: to see it, to reference the tables its own extend (a workspace''s connection, the engines'' declarations and every other plugin''s global table among them), and to register a table or a kind of object its migration adds';

-- the plugins already plugged in: their owners may register a kind as a new one's may
DO $$
DECLARE
  p cortex.plugins;
BEGIN
  -- in the order a fresh install opens them (features, then engines, each by id), so an upgraded store's grants are a
  -- fresh one's
  FOR p IN SELECT * FROM cortex.plugins WHERE kind <> 'core' ORDER BY CASE kind WHEN 'feature' THEN 0 ELSE 1 END, id LOOP
    EXECUTE format('GRANT EXECUTE ON FUNCTION cortex.register_object_kind(text, text, text, boolean, text, text) TO %I', p.namespace || '_owner');
  END LOOP;
END $$;
