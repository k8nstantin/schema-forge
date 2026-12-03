-- The cortex's version 7: a global plugin table (issue #201; decision knowledge-global-tables). The engine's knowledge
-- (docs/engine_knowledge.xml) is of no design: every design reads the same facts. Such a table is declared global in
-- cortex.plugin_tables, keyed by its id alone, has no design column, is never fenced and never logged per design (the
-- knowledge owner keeps its own log), is read by the cortex's accounts and every plugin's service account, and may be
-- referenced by every plugin's owner, so an engine's typed facts extend the shared spine. The cortex brokers those
-- rights as it brokers its own: the table's owner lets cortex_owner pass them on, and cortex_owner gives them to every
-- plugin plugged in, before and after. Every statement adds or replaces (rule the-schema-grows-by-versions).

ALTER TABLE cortex.plugin_tables ADD COLUMN global BOOLEAN NOT NULL DEFAULT false;
COMMENT ON COLUMN cortex.plugin_tables.global IS 'true for a table of no design (the engine''s knowledge): keyed by id alone, never fenced or logged per design, read by every plugin''s service account and referenced by every plugin''s owner; false for a design''s or a connection''s';
ALTER TABLE cortex.plugin_tables ADD CONSTRAINT plugin_tables_global_extends CHECK (NOT global OR extends IS NULL);

-- every table is a plug: of a design, keyed (design, id); a connection's, keyed by id and extending
-- cortex.workspace_connections; or global, keyed by id alone, of no design
CREATE OR REPLACE FUNCTION cortex.check_plugin(plugin text) RETURNS void LANGUAGE plpgsql SET search_path = pg_catalog, cortex AS $$
DECLARE
  ns text := (SELECT namespace FROM cortex.plugins WHERE id = plugin);
  t  record;
BEGIN
  FOR t IN SELECT c.oid, c.relname, pt.name AS registered, pt.extends, pt.global FROM pg_class c
             LEFT JOIN cortex.plugin_tables pt ON pt.plugin = check_plugin.plugin AND pt.name = c.relname
            WHERE c.relnamespace = ns::regnamespace AND c.relkind = 'r' LOOP
    IF t.registered IS NULL THEN
      RAISE EXCEPTION '%.% is not in cortex.plugin_tables', ns, t.relname;
    END IF;
    IF t.global THEN
      IF NOT EXISTS (SELECT 1 FROM pg_attribute WHERE attrelid = t.oid AND attname = 'id' AND atttypid = 'uuid'::regtype AND attnotnull)
         OR EXISTS (SELECT 1 FROM pg_attribute WHERE attrelid = t.oid AND attname = 'design' AND NOT attisdropped) THEN
        RAISE EXCEPTION '%.% is global: it needs id UUID NOT NULL and no design', ns, t.relname;
      END IF;
      IF NOT EXISTS (SELECT 1 FROM pg_constraint k WHERE k.conrelid = t.oid AND k.contype = 'p'
                        AND k.conkey = ARRAY[(SELECT attnum FROM pg_attribute WHERE attrelid = t.oid AND attname = 'id')]::int2[]) THEN
        RAISE EXCEPTION '%.% is global but is not keyed by id', ns, t.relname;
      END IF;
      CONTINUE;
    END IF;
    IF t.extends = 'workspace_connections' THEN
      IF NOT EXISTS (SELECT 1 FROM pg_attribute WHERE attrelid = t.oid AND attname = 'id' AND atttypid = 'uuid'::regtype AND attnotnull)
         OR EXISTS (SELECT 1 FROM pg_attribute WHERE attrelid = t.oid AND attname = 'design' AND NOT attisdropped) THEN
        RAISE EXCEPTION '%.% extends cortex.workspace_connections: it needs id UUID NOT NULL and no design', ns, t.relname;
      END IF;
      IF NOT EXISTS (SELECT 1 FROM pg_constraint k WHERE k.conrelid = t.oid AND k.contype = 'p'
                        AND k.conkey = ARRAY[(SELECT attnum FROM pg_attribute WHERE attrelid = t.oid AND attname = 'id')]::int2[])
         OR NOT EXISTS (SELECT 1 FROM pg_constraint k WHERE k.conrelid = t.oid AND k.contype = 'f' AND k.confdeltype = 'c'
                           AND k.confrelid = 'cortex.workspace_connections'::regclass
                           AND k.conkey = ARRAY[(SELECT attnum FROM pg_attribute WHERE attrelid = t.oid AND attname = 'id')]::int2[]) THEN
        RAISE EXCEPTION '%.% extends cortex.workspace_connections but is not keyed by id with a FOREIGN KEY (id) to it ON DELETE CASCADE', ns, t.relname;
      END IF;
      CONTINUE;
    END IF;
    IF (SELECT count(*) FROM pg_attribute WHERE attrelid = t.oid AND attname IN ('id', 'design') AND atttypid = 'uuid'::regtype AND attnotnull) <> 2 THEN
      RAISE EXCEPTION '%.% needs id and design, both UUID NOT NULL', ns, t.relname;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint k WHERE k.conrelid = t.oid AND k.contype = 'u'
                      AND k.conkey = ARRAY[(SELECT attnum FROM pg_attribute WHERE attrelid = t.oid AND attname = 'design'),
                                           (SELECT attnum FROM pg_attribute WHERE attrelid = t.oid AND attname = 'id')]::int2[]) THEN
      RAISE EXCEPTION '%.% needs UNIQUE (design, id)', ns, t.relname;
    END IF;
    IF t.extends IS NOT NULL AND NOT EXISTS (SELECT 1 FROM pg_constraint k WHERE k.conrelid = t.oid AND k.contype = 'f'
         AND k.confrelid = ('cortex.' || t.extends)::regclass
         AND k.conkey = ARRAY[(SELECT attnum FROM pg_attribute WHERE attrelid = t.oid AND attname = 'design'),
                              (SELECT attnum FROM pg_attribute WHERE attrelid = t.oid AND attname = 'id')]::int2[]) THEN
      RAISE EXCEPTION '%.% extends cortex.% but has no FOREIGN KEY (design, id) to it', ns, t.relname, t.extends;
    END IF;
  END LOOP;
  IF EXISTS (SELECT 1 FROM cortex.plugin_tables pt WHERE pt.plugin = check_plugin.plugin
              AND to_regclass(format('%I.%I', ns, pt.name)) IS NULL) THEN
    RAISE EXCEPTION 'cortex.plugin_tables names a table % lacks', ns;
  END IF;
END $$;
COMMENT ON FUNCTION cortex.check_plugin(text) IS 'refuses a plugin whose namespace holds a table that is not a plug: unregistered; not of a design keyed (design, id) and extending what it says; extending a workspace''s connection but not keyed by id with a foreign key to it ON DELETE CASCADE; or global but not keyed by id alone, or with a design';

-- one global table given to every plugin but its own, in one order (the features, then the engines, each by id), as
-- cortex_owner, which holds the rights with grant option from the table's owner: what cortex_owner gave before is
-- taken back first, so the table's grants read the same however the store came to hold its plugins (a fresh install
-- and an upgrade dump alike, decision schema-dump)
CREATE FUNCTION cortex.grant_global(ns text, t text) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, cortex AS $$
DECLARE
  o cortex.plugins;
BEGIN
  FOR o IN SELECT * FROM cortex.plugins WHERE kind <> 'core' AND namespace <> ns ORDER BY kind = 'engine', id LOOP
    EXECUTE format('REVOKE SELECT, REFERENCES ON %I.%I FROM %I, %I', ns, t, o.owner, o.account);
    EXECUTE format('REVOKE USAGE ON SCHEMA %I FROM %I, %I', ns, o.owner, o.account);
  END LOOP;
  FOR o IN SELECT * FROM cortex.plugins WHERE kind <> 'core' AND namespace <> ns ORDER BY kind = 'engine', id LOOP
    EXECUTE format('GRANT USAGE ON SCHEMA %I TO %I, %I', ns, o.owner, o.account);
    EXECUTE format('GRANT REFERENCES ON %I.%I TO %I', ns, t, o.owner);
    EXECUTE format('GRANT SELECT ON %I.%I TO %I', ns, t, o.account);
  END LOOP;
END $$;
COMMENT ON FUNCTION cortex.grant_global(text, text) IS 'gives one global table to every plugin but its own (REFERENCES to its owner, SELECT to its service account) in one order, features then engines by id, as cortex_owner, taking back what it gave before so the grants read the same on every path';
REVOKE ALL ON FUNCTION cortex.grant_global(text, text) FROM PUBLIC;

-- every other plugin's global table given again, now with this plugin among those it is given to
CREATE FUNCTION cortex.open_globals(plugin text) RETURNS void LANGUAGE plpgsql SET search_path = pg_catalog, cortex AS $$
DECLARE
  g record;
BEGIN
  FOR g IN SELECT o.namespace, pt.name FROM cortex.plugin_tables pt JOIN cortex.plugins o ON o.id = pt.plugin
            WHERE pt.global AND pt.plugin <> open_globals.plugin
              AND to_regclass(format('%I.%I', o.namespace, pt.name)) IS NOT NULL ORDER BY o.namespace, pt.name LOOP
    PERFORM cortex.grant_global(g.namespace, g.name);
  END LOOP;
END $$;
COMMENT ON FUNCTION cortex.open_globals(text) IS 'gives every other plugin''s global table again, in one order, so this plugin''s owner may reference it and its service account read it';
REVOKE ALL ON FUNCTION cortex.open_globals(text) FROM PUBLIC;

-- the other way: one plugin's global tables given to every plugin already plugged in, by cortex_owner, once their owner
-- has let it pass them on (cortex.fit_plugin calls it, run as that owner)
CREATE FUNCTION cortex.share_globals(plugin text) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, cortex AS $$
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
COMMENT ON FUNCTION cortex.share_globals(text) IS 'gives one plugin''s global tables to every other plugin already plugged in (REFERENCES to its owner, SELECT to its service account), as cortex_owner, which holds them with grant option from their owner';
REVOKE ALL ON FUNCTION cortex.share_globals(text) FROM PUBLIC;

-- a global table a plugin's migration adds, registered as register_table registers a design's: refused unless run as
-- the plugin's owner for a table of its namespace it owns, then checked as plug_in checks a plugin's tables
CREATE FUNCTION cortex.register_global_table(plugin text, name text, comment text) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, cortex AS $$
DECLARE
  p cortex.plugins;
BEGIN
  SELECT * INTO STRICT p FROM cortex.plugins WHERE id = register_global_table.plugin;
  IF current_setting('role') IS DISTINCT FROM p.owner THEN
    RAISE EXCEPTION 'register_global_table %: run it as %, the owner of %', plugin, p.owner, p.namespace USING ERRCODE = 'insufficient_privilege';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_class c WHERE c.relnamespace = p.namespace::regnamespace AND c.relname = register_global_table.name
                    AND c.relkind = 'r' AND c.relowner = p.owner::regrole) THEN
    RAISE EXCEPTION 'register_global_table %: %.% is not a table of %', plugin, p.namespace, name, p.owner USING ERRCODE = 'insufficient_privilege';
  END IF;
  INSERT INTO cortex.plugin_tables (plugin, name, extends, global, comment) VALUES (register_global_table.plugin, register_global_table.name, NULL, true, register_global_table.comment);
  PERFORM cortex.check_plugin(register_global_table.plugin);
END $$;
COMMENT ON FUNCTION cortex.register_global_table(text, text, text) IS 'registers a global table a plugin''s migration adds, as a row of cortex.plugin_tables: refused unless run as the plugin''s owner for a table of its namespace it owns, and checked as plug_in checks a plugin''s tables';
REVOKE ALL ON FUNCTION cortex.register_global_table(text, text, text) FROM PUBLIC;

-- step 2: as version 6, and the declarations a global table may reference (an engine, its versions and flavors, its
-- kinds of object), and every global table of the plugins already plugged in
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
  EXECUTE format('GRANT EXECUTE ON FUNCTION cortex.register_table(text, text, text, text) TO %I', p.namespace || '_owner');
  EXECUTE format('GRANT EXECUTE ON FUNCTION cortex.register_global_table(text, text, text), cortex.share_globals(text) TO %I', p.namespace || '_owner');
  PERFORM cortex.open_globals(plugin);
END $$;
COMMENT ON FUNCTION cortex.open_to(text) IS 'what a plugin''s owner needs of the cortex to build on it: to see it, to reference the tables its own extend (a workspace''s connection, the engines'' declarations and every other plugin''s global table among them), and to register a table its migration adds';

-- step 5: as version 6, and a global table neither logged nor fenced: read by every account the cortex names, its
-- rights to read and reference held by cortex_owner with grant option and given to every plugin already plugged in
CREATE OR REPLACE FUNCTION cortex.fit_plugin(plugin text) RETURNS void LANGUAGE plpgsql SET search_path = pg_catalog, cortex AS $$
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
COMMENT ON FUNCTION cortex.fit_plugin(text) IS 'the plugin''s side of plugging in, run as its owner, again by a migration that adds a table: its tables written by its service account alone, read by the cortex''s accounts; a design''s fenced by design and logged unless the plugin is derived; a connection''s fenced by engine, never logged; a global one neither, its reading and referencing held by cortex_owner with grant option, to be passed to every plugin';

-- step 4: as version 6, and the plugin's owner and account given every other plugin's global tables (cortex.open_globals)
CREATE OR REPLACE FUNCTION cortex.plug_in(plugin text) RETURNS void LANGUAGE plpgsql SET search_path = pg_catalog, cortex AS $$
DECLARE
  p     cortex.plugins;
  model text[] := ARRAY['namespaces', 'objects', 'columns', 'indexes', 'index_parts', 'constraints', 'constraint_columns', 'dependencies'];
  design_tables text[] := ARRAY['designs', 'branches', 'turns', 'operations', 'row_changes', 'locked_versions',
                                'namespaces', 'objects', 'columns', 'indexes', 'index_parts', 'constraints', 'constraint_columns', 'dependencies',
                                'workspace_design_connections', 'source_reads', 'source_read_steps', 'source_read_counts'];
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
    EXECUTE 'GRANT EXECUTE ON FUNCTION cortex.engines_of(name) TO cortex_service, cortex_agent, cortex_reader';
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
    EXECUTE format('GRANT SELECT, INSERT, DELETE ON cortex.workspace_connections TO %I', p.account);
    EXECUTE format('GRANT UPDATE (name, comment) ON cortex.workspace_connections TO %I', p.account);
  END IF;
  EXECUTE format('GRANT EXECUTE ON FUNCTION cortex.designs_of(name) TO %I', p.account);
  EXECUTE format('GRANT EXECUTE ON FUNCTION cortex.engines_of(name) TO %I', p.account);
  PERFORM cortex.open_globals(plugin);
END $$;
COMMENT ON FUNCTION cortex.plug_in(plugin text) IS 'the cortex''s side of plugging in: the cortex''s own grants, history and fence; or a plugin''s tables checked and its service account given its rights on the cortex (a feature''s: the model read, never written; an engine''s: its own engine''s connections written) and every other plugin''s global tables to read';

-- every plugin already plugged in is given the engines' declarations to reference, as one plugged in from now on is
DO $$
DECLARE
  p cortex.plugins;
BEGIN
  FOR p IN SELECT * FROM cortex.plugins WHERE kind <> 'core' ORDER BY kind = 'engine', id LOOP
    EXECUTE format('GRANT REFERENCES ON cortex.engines, cortex.engine_versions, cortex.engine_flavors, cortex.object_kinds TO %I', p.owner);
    EXECUTE format('GRANT EXECUTE ON FUNCTION cortex.register_global_table(text, text, text), cortex.share_globals(text) TO %I', p.owner);
  END LOOP;
END $$;
