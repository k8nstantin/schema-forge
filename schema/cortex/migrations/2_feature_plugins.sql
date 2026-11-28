-- cortex version 2: a feature plugin, one with no engine (ui, the canvas's state), plugs in like an engine's and is
-- fenced to every design instead of one engine's (task SF-158, step 1; decision upgrade-by-migration). Every statement
-- adds or replaces; nothing an earlier version made is dropped or renamed (rule the-schema-grows-by-versions).

-- every migration applied is recorded with the SHA-256 of its file, so a file changed after it was applied is refused
ALTER TABLE cortex.schema_migrations ADD COLUMN checksum TEXT CHECK (checksum ~ '^[0-9a-f]{64}$');
COMMENT ON COLUMN cortex.schema_migrations.checksum IS 'the SHA-256 of the migration file applied, so a file changed after it was applied is refused; NULL for version 1, the table files';

-- an object and its namespace, as one key: what a feature's row that must stay in its object's namespace references
-- (ui.object_places: an area holds only its own namespace's objects)
ALTER TABLE cortex.objects ADD CONSTRAINT objects_design_id_namespace_key UNIQUE (design, id, namespace);

-- the fence's set: an engine's plugin's account gets its engine's designs; a feature's account, every design
CREATE OR REPLACE FUNCTION cortex.designs_of(asking name) RETURNS SETOF uuid LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, cortex AS $$
  SELECT g.id FROM cortex.designs g JOIN cortex.engines e ON e.id = g.engine JOIN cortex.plugins p ON p.id = e.plugin
   WHERE p.account = designs_of.asking
  UNION ALL
  SELECT g.id FROM cortex.designs g
   WHERE EXISTS (SELECT 1 FROM cortex.plugins f WHERE f.kind = 'feature' AND f.account = designs_of.asking)
$$;

-- step 4, the cortex's side: as version 1, and a feature's account reads the model and writes none of it (an engine's
-- import writes the model; a feature only its own rows, and its operations under the app's turn)
CREATE OR REPLACE FUNCTION cortex.plug_in(plugin text) RETURNS void LANGUAGE plpgsql SET search_path = pg_catalog, cortex AS $$
DECLARE
  p     cortex.plugins;
  model text[] := ARRAY['namespaces', 'objects', 'columns', 'indexes', 'index_parts', 'constraints', 'constraint_columns', 'dependencies'];
  design_tables text[] := ARRAY['designs', 'branches', 'turns', 'operations', 'row_changes', 'locked_versions',
                                'namespaces', 'objects', 'columns', 'indexes', 'index_parts', 'constraints', 'constraint_columns', 'dependencies'];
BEGIN
  SELECT * INTO STRICT p FROM cortex.plugins WHERE id = plugin;
  IF p.kind = 'core' THEN
    EXECUTE 'REVOKE ALL ON SCHEMA cortex FROM PUBLIC';
    EXECUTE 'GRANT USAGE ON SCHEMA cortex TO cortex_service, cortex_agent, cortex_reader';
    EXECUTE 'REVOKE ALL ON ALL TABLES IN SCHEMA cortex FROM PUBLIC';
    EXECUTE 'GRANT SELECT ON ALL TABLES IN SCHEMA cortex TO cortex_service, cortex_agent, cortex_reader';
    EXECUTE 'GRANT INSERT, UPDATE, DELETE ON cortex.designs, cortex.branches TO cortex_service';
    EXECUTE 'GRANT INSERT ON cortex.locked_versions TO cortex_service';
    EXECUTE 'GRANT INSERT, UPDATE ON cortex.turns TO cortex_service, cortex_agent';
    EXECUTE 'GRANT INSERT ON cortex.operations TO cortex_service, cortex_agent';
    EXECUTE 'GRANT INSERT, UPDATE, DELETE ON ' || (SELECT string_agg('cortex.' || m, ', ') FROM unnest(model) m) || ' TO cortex_service, cortex_agent';
    PERFORM cortex.attach_history('cortex', model);
    PERFORM cortex.fence('cortex', design_tables);
    EXECUTE 'REVOKE ALL ON ALL FUNCTIONS IN SCHEMA cortex FROM PUBLIC';
    EXECUTE 'GRANT EXECUTE ON FUNCTION cortex.undo(uuid) TO cortex_service, cortex_agent';
    EXECUTE 'GRANT EXECUTE ON FUNCTION cortex.designs_of(name) TO cortex_service, cortex_agent, cortex_reader';
    RETURN;
  END IF;
  PERFORM cortex.check_plugin(plugin);
  EXECUTE format('GRANT USAGE ON SCHEMA cortex TO %I', p.account);
  EXECUTE format('GRANT SELECT ON cortex.engines, cortex.engine_versions, cortex.engine_flavors, cortex.object_kinds, cortex.designs TO %I', p.account);
  EXECUTE format('GRANT SELECT, INSERT ON cortex.operations TO %I', p.account);
  IF p.kind = 'feature' THEN
    EXECUTE 'GRANT SELECT ON ' || (SELECT string_agg('cortex.' || m, ', ') FROM unnest(model) m) || format(' TO %I', p.account);
  ELSE
    EXECUTE 'GRANT SELECT, INSERT, UPDATE, DELETE ON ' || (SELECT string_agg('cortex.' || m, ', ') FROM unnest(model) m) || format(' TO %I', p.account);
  END IF;
  EXECUTE format('GRANT EXECUTE ON FUNCTION cortex.designs_of(name) TO %I', p.account);
END $$;

COMMENT ON FUNCTION cortex.designs_of(name) IS 'the designs whose rows the asking account may see: an engine plugin''s service account its engine''s, a feature''s every design; the fence of row-level security, worked out once per statement';
COMMENT ON FUNCTION cortex.plug_in(plugin text) IS 'the cortex''s side of plugging in: the cortex''s own grants, history and fence; or a plugin''s tables checked and its service account given its rights on the cortex (a feature''s: the model read, never written)';
