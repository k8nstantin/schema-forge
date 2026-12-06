--
-- PostgreSQL database dump
--



SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET transaction_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;

--
-- Name: cortex; Type: SCHEMA; Schema: -; Owner: cortex_owner
--

CREATE SCHEMA cortex;


ALTER SCHEMA cortex OWNER TO cortex_owner;

--
-- Name: SCHEMA cortex; Type: COMMENT; Schema: -; Owner: cortex_owner
--

COMMENT ON SCHEMA cortex IS 'the cortex, the information system every engine shares and that names none: designs and their history (branches, turns, operations, row changes, locked versions), the model every engine shares (namespaces, objects, columns, indexes, keys, dependencies) and the plugs every engine fits into (plugins, engines, versions, flavors, kinds of object) (decision cortex-and-engine-schemas)';


--
-- Name: engine_mysql; Type: SCHEMA; Schema: -; Owner: engine_mysql_owner
--

CREATE SCHEMA engine_mysql;


ALTER SCHEMA engine_mysql OWNER TO engine_mysql_owner;

--
-- Name: SCHEMA engine_mysql; Type: COMMENT; Schema: -; Owner: engine_mysql_owner
--

COMMENT ON SCHEMA engine_mysql IS 'MySQL''s engine plugin, for MySQL 5.7, 8.0, 8.4 and 9.7 and its flavors: what only MySQL knows of a design, each table extending the cortex row of its kind with the same id; its connections'' details; and MySQL''s knowledge base, the facts of each build (the k_*_at tables) with their evidence (decisions service-plugins and knowledge-owner; docs/mysql_engine.xml, docs/engine_knowledge.xml)';


--
-- Name: extensions; Type: SCHEMA; Schema: -; Owner: cortex_owner
--

CREATE SCHEMA extensions;


ALTER SCHEMA extensions OWNER TO cortex_owner;

--
-- Name: SCHEMA extensions; Type: COMMENT; Schema: -; Owner: cortex_owner
--

COMMENT ON SCHEMA extensions IS 'the PostgreSQL extensions the store requires, kept apart from every owner''s tables: pgvector, whose vector type the knowledge''s passages use (decisions pgvector-bundled and knowledge-vectors)';


--
-- Name: insight; Type: SCHEMA; Schema: -; Owner: insight_owner
--

CREATE SCHEMA insight;


ALTER SCHEMA insight OWNER TO insight_owner;

--
-- Name: SCHEMA insight; Type: COMMENT; Schema: -; Owner: insight_owner
--

COMMENT ON SCHEMA insight IS 'what is worked out about the model, a derived feature: rows worked out from each design and never logged, such as the links between objects read from their bodies with the line and statement as evidence (decision insight-layer)';


--
-- Name: knowledge; Type: SCHEMA; Schema: -; Owner: knowledge_owner
--

CREATE SCHEMA knowledge;


ALTER SCHEMA knowledge OWNER TO knowledge_owner;

--
-- Name: SCHEMA knowledge; Type: COMMENT; Schema: -; Owner: knowledge_owner
--

COMMENT ON SCHEMA knowledge IS 'the engines'' knowledge, shared and engine-neutral as the cortex is, global to every design: builds, dimensions, subjects, sources and passages, probes and their runs, harvests, the refresher''s own log, and the rules as rows; each engine''s typed facts are in its own schema (decisions knowledge-owner and knowledge-global-tables; docs/engine_knowledge.xml)';


--
-- Name: sonar; Type: SCHEMA; Schema: -; Owner: sonar_owner
--

CREATE SCHEMA sonar;


ALTER SCHEMA sonar OWNER TO sonar_owner;

--
-- Name: SCHEMA sonar; Type: COMMENT; Schema: -; Owner: sonar_owner
--

COMMENT ON SCHEMA sonar IS 'Sonar, the reading of sources: its captures of objects and of statistics and what they answered, each capture''s tables its own, the populates of objects into cortex and their checks against the source, the statistics'' measures, and its settings and steps; nothing points at it (docs/reading_a_source.xml)';


--
-- Name: ui; Type: SCHEMA; Schema: -; Owner: ui_owner
--

CREATE SCHEMA ui;


ALTER SCHEMA ui OWNER TO ui_owner;

--
-- Name: SCHEMA ui; Type: COMMENT; Schema: -; Owner: ui_owner
--

COMMENT ON SCHEMA ui IS 'the UI''s own state, a feature apart from the cortex: what people keep of what it shows (a person''s categories), every change an operation of a turn, undone with the design (decision canvas-state; docs/ui_screens.xml)';


--
-- Name: workspace; Type: SCHEMA; Schema: -; Owner: workspace_owner
--

CREATE SCHEMA workspace;


ALTER SCHEMA workspace OWNER TO workspace_owner;

--
-- Name: SCHEMA workspace; Type: COMMENT; Schema: -; Owner: workspace_owner
--

COMMENT ON SCHEMA workspace IS 'where the work is done: the workspaces, their connections and what each design is read from; later its people, their roles and what they share (docs/reading_a_source.xml)';


--
-- Name: vector; Type: EXTENSION; Schema: -; Owner: -
--

CREATE EXTENSION IF NOT EXISTS vector WITH SCHEMA extensions;


--
-- Name: EXTENSION vector; Type: COMMENT; Schema: -; Owner: 
--

COMMENT ON EXTENSION vector IS 'vector data type and ivfflat and hnsw access methods';


--
-- Name: attach_history(text, text[]); Type: FUNCTION; Schema: cortex; Owner: cortex_owner
--

CREATE FUNCTION cortex.attach_history(ns text, tabs text[]) RETURNS void
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog', 'cortex'
    AS $$
DECLARE
  t text;
BEGIN
  FOREACH t IN ARRAY tabs LOOP
    EXECUTE format('DROP TRIGGER IF EXISTS log_row ON %I.%I', ns, t);
    EXECUTE format('CREATE TRIGGER log_row AFTER INSERT OR UPDATE OR DELETE ON %I.%I FOR EACH ROW EXECUTE FUNCTION cortex.log_row()', ns, t);
  END LOOP;
END $$;


ALTER FUNCTION cortex.attach_history(ns text, tabs text[]) OWNER TO cortex_owner;

--
-- Name: FUNCTION attach_history(ns text, tabs text[]); Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON FUNCTION cortex.attach_history(ns text, tabs text[]) IS 'puts cortex.log_row on every table named, so every change of their rows is logged';


--
-- Name: check_design(); Type: FUNCTION; Schema: cortex; Owner: cortex_owner
--

CREATE FUNCTION cortex.check_design() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'cortex'
    AS $$
BEGIN
  IF EXISTS (SELECT 1 FROM cortex.engine_flavors f WHERE f.engine = NEW.engine AND f.flavor = NEW.flavor
              AND coalesce(f.refuses -> 'versions', '[]') ? NEW.engine_version) THEN
    RAISE EXCEPTION '% does not run % %', (SELECT name FROM cortex.engine_flavors WHERE engine = NEW.engine AND flavor = NEW.flavor), NEW.engine, NEW.engine_version
      USING ERRCODE = 'check_violation';
  END IF;
  RETURN NULL;
END $$;


ALTER FUNCTION cortex.check_design() OWNER TO cortex_owner;

--
-- Name: FUNCTION check_design(); Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON FUNCTION cortex.check_design() IS 'refuses a design of a version its flavor does not run';


--
-- Name: check_object(); Type: FUNCTION; Schema: cortex; Owner: cortex_owner
--

CREATE FUNCTION cortex.check_object() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'cortex'
    AS $$
DECLARE
  bad record;
BEGIN
  SELECT d.engine_version, d.flavor, k.since, k."until", f.refuses INTO bad
    FROM cortex.designs d
    JOIN cortex.object_kinds k ON k.engine = d.engine AND k.kind = NEW.kind
    JOIN cortex.engine_versions v ON v.engine = d.engine AND v.version = d.engine_version
    JOIN cortex.engine_flavors f ON f.engine = d.engine AND f.flavor = d.flavor
    LEFT JOIN cortex.engine_versions s ON s.engine = d.engine AND s.version = k.since
    LEFT JOIN cortex.engine_versions u ON u.engine = d.engine AND u.version = k."until"
   WHERE d.id = NEW.design
     AND (v.position < s.position OR v.position > u.position OR coalesce(f.refuses -> 'kinds', '[]') ? NEW.kind);
  IF FOUND THEN
    IF bad.refuses -> 'kinds' ? NEW.kind THEN
      RAISE EXCEPTION '% refuses a % (%)', bad.flavor, NEW.kind, NEW.name USING ERRCODE = 'check_violation';
    END IF;
    RAISE EXCEPTION '% % has no % (from %, until %): %', NEW.engine, bad.engine_version, NEW.kind, coalesce(bad.since, 'the first'), coalesce(bad."until", 'the last'), NEW.name
      USING ERRCODE = 'check_violation';
  END IF;
  RETURN NULL;
END $$;


ALTER FUNCTION cortex.check_object() OWNER TO cortex_owner;

--
-- Name: FUNCTION check_object(); Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON FUNCTION cortex.check_object() IS 'refuses an object of a kind its design''s version lacks or its design''s flavor refuses';


--
-- Name: check_operation(); Type: FUNCTION; Schema: cortex; Owner: cortex_owner
--

CREATE FUNCTION cortex.check_operation() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'cortex'
    AS $$
DECLARE
  st text := (SELECT state FROM cortex.turns WHERE id = NEW.turn AND design = NEW.design);
BEGIN
  IF st IS DISTINCT FROM 'open' THEN
    RAISE EXCEPTION 'operation: turn % is not open (it is %): its holder opens a new turn', NEW.turn, coalesce(st, 'missing')
      USING ERRCODE = 'object_not_in_prerequisite_state';
  END IF;
  RETURN NEW;
END $$;


ALTER FUNCTION cortex.check_operation() OWNER TO cortex_owner;

--
-- Name: FUNCTION check_operation(); Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON FUNCTION cortex.check_operation() IS 'refuses an operation on a turn that is not open (decision turn-lease): runs as the cortex''s owner, since a plugin''s account may not read the turns';


--
-- Name: check_plugin(text); Type: FUNCTION; Schema: cortex; Owner: cortex_owner
--

CREATE FUNCTION cortex.check_plugin(plugin text) RETURNS void
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog', 'cortex'
    AS $$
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
        RAISE EXCEPTION '%.% extends workspace.connections: it needs id UUID NOT NULL and no design', ns, t.relname;
      END IF;
      IF NOT EXISTS (SELECT 1 FROM pg_constraint k WHERE k.conrelid = t.oid AND k.contype = 'p'
                        AND k.conkey = ARRAY[(SELECT attnum FROM pg_attribute WHERE attrelid = t.oid AND attname = 'id')]::int2[])
         OR NOT EXISTS (SELECT 1 FROM pg_constraint k WHERE k.conrelid = t.oid AND k.contype = 'f' AND k.confdeltype = 'c'
                           AND k.confrelid = 'workspace.connections'::regclass
                           AND k.conkey = ARRAY[(SELECT attnum FROM pg_attribute WHERE attrelid = t.oid AND attname = 'id')]::int2[]) THEN
        RAISE EXCEPTION '%.% extends workspace.connections but is not keyed by id with a FOREIGN KEY (id) to it ON DELETE CASCADE', ns, t.relname;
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


ALTER FUNCTION cortex.check_plugin(plugin text) OWNER TO cortex_owner;

--
-- Name: FUNCTION check_plugin(plugin text); Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON FUNCTION cortex.check_plugin(plugin text) IS 'refuses a plugin whose namespace holds a table that is not a plug: not in cortex.plugin_tables; not of a design keyed (design, id) and extending what it says; extending a workspace''s connection but not keyed by id with a foreign key to it ON DELETE CASCADE; or global but not keyed by id alone, or with a design';


--
-- Name: constraint_columns_target_matches(); Type: FUNCTION; Schema: cortex; Owner: cortex_owner
--

CREATE FUNCTION cortex.constraint_columns_target_matches() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'cortex'
    AS $$
DECLARE
  k   uuid;
  one uuid;
  bad record;
BEGIN
  IF TG_TABLE_NAME = 'constraints' THEN
    k := NEW.id;
  ELSE
    k := NEW."constraint";
    one := NEW.id;
  END IF;
  SELECT c.name, cc.position, c.to_object IS NOT NULL AS by_id INTO bad
    FROM cortex.constraints c JOIN cortex.constraint_columns cc ON cc."constraint" = c.id
   WHERE c.id = k AND c.kind = 'foreign' AND (one IS NULL OR cc.id = one)
     AND CASE WHEN c.to_object IS NOT NULL THEN cc.to_column IS NULL OR cc.to_column_name IS NOT NULL
              ELSE cc.to_column_name IS NULL OR cc.to_column IS NOT NULL END
   LIMIT 1;
  IF FOUND THEN
    RAISE EXCEPTION 'foreign key %: its column % must name its target %', coalesce(bad.name, k::text), bad.position,
      CASE WHEN bad.by_id THEN 'by id (to_column), as the key names its table by id' ELSE 'by name (to_column_name), as the key names its table by name' END
      USING ERRCODE = 'check_violation';
  END IF;
  RETURN NULL;
END $$;


ALTER FUNCTION cortex.constraint_columns_target_matches() OWNER TO cortex_owner;

--
-- Name: FUNCTION constraint_columns_target_matches(); Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON FUNCTION cortex.constraint_columns_target_matches() IS 'refuses, at commit, a foreign key''s column that names its target otherwise than its constraint: by id under to_object, by name under to_name, never neither; runs as the cortex''s owner, so a plugin''s account that writes the rows need read nothing more';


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
-- Name: engines_of(name); Type: FUNCTION; Schema: cortex; Owner: cortex_owner
--

CREATE FUNCTION cortex.engines_of(asking name) RETURNS SETOF text
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'cortex'
    AS $$
  SELECT e.id FROM cortex.engines e JOIN cortex.plugins p ON p.id = e.plugin
   WHERE p.account = engines_of.asking OR (p.namespace || '_owner') = engines_of.asking
$$;


ALTER FUNCTION cortex.engines_of(asking name) OWNER TO cortex_owner;

--
-- Name: FUNCTION engines_of(asking name); Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON FUNCTION cortex.engines_of(asking name) IS 'the engines whose plugin''s service account or owner is asking: the fence of the workspace''s connections and of Sonar''s captures, worked out once per statement (an engine''s owner asks from its populate functions, which run as it)';


--
-- Name: fence(text, text[]); Type: FUNCTION; Schema: cortex; Owner: cortex_owner
--

CREATE FUNCTION cortex.fence(ns text, tabs text[]) RETURNS void
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog', 'cortex'
    AS $$
DECLARE
  t   text;
  key text;
BEGIN
  FOREACH t IN ARRAY tabs LOOP
    key := CASE WHEN ns = 'cortex' AND t = 'designs' THEN 'id' ELSE 'design' END;
    EXECUTE format('ALTER TABLE %I.%I ENABLE ROW LEVEL SECURITY', ns, t);
    EXECUTE format('DROP POLICY IF EXISTS everyone ON %I.%I', ns, t);
    -- cortex_owner among them for cortex.undo, the one generic writer every engine's rows share, called by the app and the agent
    EXECUTE format('CREATE POLICY everyone ON %I.%I TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true)', ns, t);
    EXECUTE format('DROP POLICY IF EXISTS own_engine ON %I.%I', ns, t);
    EXECUTE format('CREATE POLICY own_engine ON %I.%I TO PUBLIC USING (%I IN (SELECT cortex.designs_of(current_user))) WITH CHECK (%I IN (SELECT cortex.designs_of(current_user)))', ns, t, key, key);
  END LOOP;
END $$;


ALTER FUNCTION cortex.fence(ns text, tabs text[]) OWNER TO cortex_owner;

--
-- Name: FUNCTION fence(ns text, tabs text[]); Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON FUNCTION cortex.fence(ns text, tabs text[]) IS 'row-level security on every table named: the cortex''s accounts see every design, a plugin''s service account only its engine''s';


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
  mine := 'id IN (SELECT id FROM workspace.connections WHERE engine IN (SELECT cortex.engines_of(current_user)))';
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
-- Name: grant_global(text, text); Type: FUNCTION; Schema: cortex; Owner: cortex_owner
--

CREATE FUNCTION cortex.grant_global(ns text, t text) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'cortex'
    AS $$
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


ALTER FUNCTION cortex.grant_global(ns text, t text) OWNER TO cortex_owner;

--
-- Name: FUNCTION grant_global(ns text, t text); Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON FUNCTION cortex.grant_global(ns text, t text) IS 'gives one global table to every plugin but its own (REFERENCES to its owner, SELECT to its service account) in one order, features then engines by id, as cortex_owner, taking back what it gave before so the grants read the same on every path';


--
-- Name: log_row(); Type: FUNCTION; Schema: cortex; Owner: cortex_owner
--

CREATE FUNCTION cortex.log_row() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'cortex'
    AS $$
DECLARE
  op   uuid := nullif(current_setting('schema_forge.operation', true), '')::uuid;
  old_row jsonb := CASE WHEN TG_OP <> 'INSERT' THEN to_jsonb(OLD) END;
  new_row jsonb := CASE WHEN TG_OP <> 'DELETE' THEN to_jsonb(NEW) END;
BEGIN
  IF TG_OP = 'DELETE' AND NOT EXISTS (SELECT 1 FROM cortex.designs WHERE id = (old_row ->> 'design')::uuid) THEN
    RETURN NULL;   -- its design is being deleted: the design's whole log goes with it
  END IF;
  IF op IS NULL THEN
    RAISE EXCEPTION 'a change to %.% outside an operation: set schema_forge.operation first', TG_TABLE_SCHEMA, TG_TABLE_NAME
      USING ERRCODE = 'insufficient_privilege';
  END IF;
  IF TG_OP = 'UPDATE' AND old_row = new_row THEN
    RETURN NULL;
  END IF;
  INSERT INTO cortex.row_changes (design, operation, tab, row_id, action, before, after)
  VALUES ((coalesce(new_row, old_row) ->> 'design')::uuid, op, TG_TABLE_SCHEMA || '.' || TG_TABLE_NAME,
          (coalesce(new_row, old_row) ->> 'id')::uuid, lower(TG_OP), old_row, new_row);
  RETURN NULL;
END $$;


ALTER FUNCTION cortex.log_row() OWNER TO cortex_owner;

--
-- Name: FUNCTION log_row(); Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON FUNCTION cortex.log_row() IS 'writes every change of a model or plugin row to cortex.row_changes under the session''s operation; refuses a change made outside one';


--
-- Name: notify_design_deleted(); Type: FUNCTION; Schema: cortex; Owner: cortex_owner
--

CREATE FUNCTION cortex.notify_design_deleted() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog', 'cortex'
    AS $$
BEGIN
  PERFORM pg_notify('schema_forge_designs', OLD.id::text);
  RETURN NULL;
END $$;


ALTER FUNCTION cortex.notify_design_deleted() OWNER TO cortex_owner;

--
-- Name: FUNCTION notify_design_deleted(); Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON FUNCTION cortex.notify_design_deleted() IS 'rings schema_forge_designs with a design''s id when it is deleted, so every copy of it lets it go';


--
-- Name: notify_turn(); Type: FUNCTION; Schema: cortex; Owner: cortex_owner
--

CREATE FUNCTION cortex.notify_turn() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'cortex'
    AS $$
BEGIN
  IF NEW.state = 'committed' AND OLD.state = 'open' THEN
    PERFORM pg_advisory_xact_lock(hashtextextended(NEW.design::text, 0));
    NEW.seq := coalesce((SELECT max(seq) FROM cortex.turns WHERE design = NEW.design), 0) + 1;
    PERFORM pg_notify('schema_forge_turns', NEW.design::text || ':' || NEW.seq);
  END IF;
  RETURN NEW;
END $$;


ALTER FUNCTION cortex.notify_turn() OWNER TO cortex_owner;

--
-- Name: FUNCTION notify_turn(); Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON FUNCTION cortex.notify_turn() IS 'numbers a turn in its design''s commit order as it commits, and rings schema_forge_turns with the design and the number';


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
-- Name: open_to(text); Type: FUNCTION; Schema: cortex; Owner: cortex_owner
--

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


ALTER FUNCTION cortex.open_to(plugin text) OWNER TO cortex_owner;

--
-- Name: FUNCTION open_to(plugin text); Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON FUNCTION cortex.open_to(plugin text) IS 'what a plugin''s owner needs of the cortex to build on it: to see it, to reference the tables its own extend (a workspace''s connection, an extract, a connection''s test, the engines'' declarations and every other plugin''s global table among them)';


--
-- Name: plug_in(text); Type: FUNCTION; Schema: cortex; Owner: cortex_owner
--

CREATE FUNCTION cortex.plug_in(plugin text) RETURNS void
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog', 'cortex'
    AS $$
DECLARE
  p     cortex.plugins;
  model text[] := ARRAY['namespaces', 'objects', 'columns', 'indexes', 'index_parts', 'constraints', 'constraint_columns', 'dependencies', 'instance_settings'];
  design_tables text[] := ARRAY['designs', 'branches', 'turns', 'operations', 'row_changes', 'locked_versions',
                                'namespaces', 'objects', 'columns', 'indexes', 'index_parts', 'constraints', 'constraint_columns', 'dependencies', 'instance_settings',
                                'live_changes', 'live_change_statements'];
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
    EXECUTE format('GRANT USAGE ON SCHEMA workspace TO %I', p.account);
    EXECUTE format('GRANT SELECT, INSERT, DELETE ON workspace.connections TO %I', p.account);
    EXECUTE format('GRANT UPDATE (name, comment) ON workspace.connections TO %I', p.account);
  END IF;
  EXECUTE format('GRANT EXECUTE ON FUNCTION cortex.designs_of(name) TO %I', p.account);
  EXECUTE format('GRANT EXECUTE ON FUNCTION cortex.engines_of(name) TO %I', p.account);
  PERFORM cortex.open_globals(plugin);
END $$;


ALTER FUNCTION cortex.plug_in(plugin text) OWNER TO cortex_owner;

--
-- Name: FUNCTION plug_in(plugin text); Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON FUNCTION cortex.plug_in(plugin text) IS 'the cortex''s side of plugging in: the cortex''s own grants, history and fence; or a plugin''s tables checked and its service account given its rights on the cortex (a feature''s: the model, an instance''s settings among it, read, never written; an engine''s: the model written, fenced to its engine''s designs, and its own engine''s connections) and every other plugin''s global tables to read';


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
-- Name: undo(uuid); Type: FUNCTION; Schema: cortex; Owner: cortex_owner
--

CREATE FUNCTION cortex.undo(turn uuid) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'cortex'
    AS $_$
DECLARE
  op    uuid := nullif(current_setting('schema_forge.operation', true), '')::uuid;
  d     uuid := (SELECT design FROM cortex.turns WHERE id = undo.turn);
  gone  uuid[] := '{}';
  x     record;
  c     record;
  cols  text;
  known jsonb := '{}';
  n     integer := 0;
  current_row jsonb;
  image jsonb;
  later uuid;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM cortex.turns WHERE id = undo.turn AND state = 'committed') THEN
    RAISE EXCEPTION 'undo: turn % is not a committed turn', undo.turn;
  END IF;
  IF op IS NULL THEN
    RAISE EXCEPTION 'undo: outside an operation: set schema_forge.operation first' USING ERRCODE = 'insufficient_privilege';
  END IF;
  -- every row the turn changed must be as the turn left it (its last image of the row; none when it deleted the row),
  -- the image read through the table's present type
  FOR c IN SELECT DISTINCT ON (r.tab, r.row_id) r.tab, r.row_id, r.after
             FROM cortex.row_changes r JOIN cortex.operations o ON o.id = r.operation
            WHERE o.turn = undo.turn ORDER BY r.tab, r.row_id, r.id DESC LOOP
    EXECUTE format('SELECT to_jsonb(t) FROM %s t WHERE id = $1', c.tab) INTO current_row USING c.row_id;
    image := NULL;
    IF c.after IS NOT NULL THEN
      EXECUTE format('SELECT to_jsonb(jsonb_populate_record(NULL::%s, $1))', c.tab) INTO image USING c.after;
    END IF;
    IF current_row IS DISTINCT FROM image THEN
      SELECT o.turn INTO later FROM cortex.row_changes r JOIN cortex.operations o ON o.id = r.operation
       WHERE r.design = d AND r.tab = c.tab AND r.row_id = c.row_id AND o.turn <> undo.turn ORDER BY r.id DESC LIMIT 1;
      RAISE EXCEPTION 'undo: turn % changed a row of % that turn % has changed since: undo turn % first', undo.turn, c.tab, later, later
        USING ERRCODE = 'object_not_in_prerequisite_state';
    END IF;
  END LOOP;
  FOR c IN SELECT r.* FROM cortex.row_changes r JOIN cortex.operations o ON o.id = r.operation
            WHERE o.turn = undo.turn ORDER BY r.id DESC LOOP
    IF c.action = 'insert' THEN
      EXECUTE format('DELETE FROM %s WHERE id = $1', c.tab) USING c.row_id;
    ELSE
      cols := known ->> c.tab;
      IF cols IS NULL THEN
        SELECT string_agg(quote_ident(attname), ', ' ORDER BY attnum) INTO cols FROM pg_attribute
         WHERE attrelid = c.tab::regclass AND attnum > 0 AND NOT attisdropped AND attgenerated = '';
        known := known || jsonb_build_object(c.tab, cols);
      END IF;
      IF c.action = 'delete' THEN
        EXECUTE format('INSERT INTO %s (%s) SELECT %s FROM jsonb_populate_record(NULL::%s, $1)', c.tab, cols, cols, c.tab) USING c.before;
      ELSE
        EXECUTE format('UPDATE %s SET (%s) = (SELECT %s FROM jsonb_populate_record(NULL::%s, $1)) WHERE id = $2', c.tab, cols, cols, c.tab)
          USING c.before, c.row_id;
      END IF;
    END IF;
    n := n + 1;
  END LOOP;
  UPDATE cortex.operations SET undoes = undo.turn WHERE id = op;
  -- every turn's state from the undos in effect, newest first (the open turn, this undo's, is the newest)
  FOR x IN SELECT id, state FROM cortex.turns WHERE design = d AND state IN ('open', 'committed', 'undone')
            ORDER BY seq DESC NULLS FIRST LOOP
    IF x.id = ANY (gone) THEN
      IF x.state = 'committed' THEN
        UPDATE cortex.turns SET state = 'undone' WHERE id = x.id;
      END IF;
    ELSE
      IF x.state = 'undone' THEN
        UPDATE cortex.turns SET state = 'committed' WHERE id = x.id;
      END IF;
      gone := gone || ARRAY(SELECT o.undoes FROM cortex.operations o WHERE o.turn = x.id AND o.undoes IS NOT NULL);
    END IF;
  END LOOP;
  RETURN n;
END $_$;


ALTER FUNCTION cortex.undo(turn uuid) OWNER TO cortex_owner;

--
-- Name: FUNCTION undo(turn uuid); Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON FUNCTION cortex.undo(turn uuid) IS 'undoes a committed turn, refused while a later turn has changed one of its rows since (compared with its logged image read through the table''s present type): the inverse of each of its row changes, newest first, logged under the current operation, which records the turn undone; then marks every turn of the design undone or committed by whether an undo in effect undid it';


--
-- Name: check_flavor(); Type: FUNCTION; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE FUNCTION engine_mysql.check_flavor() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog', 'engine_mysql'
    AS $$
DECLARE
  f        cortex.engine_flavors;
  row      jsonb := to_jsonb(NEW);
  allowed  jsonb;
  k        text;
BEGIN
  SELECT x.* INTO f FROM cortex.engine_flavors x JOIN cortex.designs d ON d.engine = x.engine AND d.flavor = x.flavor WHERE d.id = NEW.design;
  IF NOT FOUND THEN
    RETURN NULL;
  END IF;
  IF TG_TABLE_NAME = 'tables' AND EXISTS (SELECT 1 FROM jsonb_array_elements_text(coalesce(f.refuses -> 'engines', '[]')) e WHERE upper(e) = upper(row ->> 'engine')) THEN
    RAISE EXCEPTION '% refuses the storage engine %', f.name, row ->> 'engine' USING ERRCODE = 'check_violation';
  END IF;
  IF TG_TABLE_NAME = 'tables' THEN
    SELECT o INTO k FROM jsonb_array_elements_text(coalesce(f.refuses -> 'table_options', '[]')) o WHERE row -> o IS NOT NULL AND row -> o <> 'null' LIMIT 1;
    IF k IS NOT NULL THEN
      RAISE EXCEPTION '% refuses the table option %', f.name, upper(k) USING ERRCODE = 'check_violation';
    END IF;
  END IF;
  IF TG_TABLE_NAME = 'databases' AND coalesce(f.refuses -> 'database_names', '[]') ? (SELECT name FROM cortex.namespaces WHERE id = NEW.id) THEN
    RAISE EXCEPTION '% refuses a database named %', f.name, (SELECT name FROM cortex.namespaces WHERE id = NEW.id) USING ERRCODE = 'check_violation';
  END IF;
  IF TG_TABLE_NAME = 'partitionings' AND coalesce(f.refuses -> 'partition_methods', '[]') ? (row ->> 'method') THEN
    RAISE EXCEPTION '% refuses partitioning by %', f.name, row ->> 'method' USING ERRCODE = 'check_violation';
  END IF;
  IF TG_TABLE_NAME = 'privileges' AND coalesce(f.refuses -> 'privileges', '[]') ? (row ->> 'privilege') THEN
    RAISE EXCEPTION '% refuses the privilege %', f.name, row ->> 'privilege' USING ERRCODE = 'check_violation';
  END IF;
  IF row ? 'flavor_options' THEN
    allowed := coalesce(f.options -> TG_TABLE_NAME, '{}');
    FOR k IN SELECT jsonb_object_keys(row -> 'flavor_options') LOOP
      IF NOT allowed ? k THEN
        RAISE EXCEPTION '% declares no flavor option % on %', f.name, k, TG_TABLE_NAME USING ERRCODE = 'check_violation';
      END IF;
      IF jsonb_typeof(row -> 'flavor_options' -> k) <> (allowed ->> k) THEN
        RAISE EXCEPTION '% declares the flavor option % on % a %, not a %', f.name, k, TG_TABLE_NAME, allowed ->> k, jsonb_typeof(row -> 'flavor_options' -> k)
          USING ERRCODE = 'check_violation';
      END IF;
    END LOOP;
  END IF;
  RETURN NULL;
END $$;


ALTER FUNCTION engine_mysql.check_flavor() OWNER TO engine_mysql_owner;

--
-- Name: FUNCTION check_flavor(); Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON FUNCTION engine_mysql.check_flavor() IS 'refuses what a MySQL design''s flavor refuses (a storage engine, a partitioning method, a privilege) and any flavor_options key it does not declare, or of another type';


--
-- Name: analyze_capture(uuid); Type: FUNCTION; Schema: sonar; Owner: sonar_owner
--

CREATE FUNCTION sonar.analyze_capture(capture uuid) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'sonar'
    AS $$
DECLARE
  hex  text := replace(capture::text, '-', '');
  part text;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM sonar.captures c WHERE c.id = analyze_capture.capture) THEN
    RAISE EXCEPTION 'analyze_capture: no capture %', capture USING ERRCODE = 'foreign_key_violation';
  END IF;
  -- a capture's own tables are new, their statistics never gathered, so the planner joins them blind (found by Sonar's
  -- probe: a populate of 2,608 objects took 68 s before, 16.5 s after); only their owner may analyze them, so Sonar
  -- asks through this function, for its capture's tables alone
  FOR part IN SELECT p FROM sonar.capture_partitioned() p LOOP
    IF to_regclass(format('sonar.%I', part || '_' || hex)) IS NOT NULL THEN
      EXECUTE format('ANALYZE sonar.%I', part || '_' || hex);
    END IF;
  END LOOP;
END $$;


ALTER FUNCTION sonar.analyze_capture(capture uuid) OWNER TO sonar_owner;

--
-- Name: FUNCTION analyze_capture(capture uuid); Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON FUNCTION sonar.analyze_capture(capture uuid) IS 'gathers the planner''s statistics of a capture''s own tables (sonar.capture_partitioned), once its rows are landed and before they are populated, as their owner: Sonar''s account may not analyze a table it does not own';


--
-- Name: capture_partitioned(); Type: FUNCTION; Schema: sonar; Owner: sonar_owner
--

CREATE FUNCTION sonar.capture_partitioned() RETURNS SETOF text
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'sonar'
    AS $$
  SELECT c.relname::text FROM pg_partitioned_table pt
    JOIN pg_class c ON c.oid = pt.partrelid
    JOIN pg_namespace n ON n.oid = c.relnamespace
    JOIN pg_attribute a ON a.attrelid = c.oid AND a.attnum = pt.partattrs[0]
   WHERE n.nspname = 'sonar' AND pt.partstrat = 'l' AND pt.partnatts = 1 AND a.attname = 'capture'
   ORDER BY c.relname
$$;


ALTER FUNCTION sonar.capture_partitioned() OWNER TO sonar_owner;

--
-- Name: FUNCTION capture_partitioned(); Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON FUNCTION sonar.capture_partitioned() IS 'Sonar''s tables kept a capture to a table: every one declared PARTITION BY LIST (capture), read from the catalog, so open_capture and drop_capture name none';


--
-- Name: drop_capture(uuid); Type: FUNCTION; Schema: sonar; Owner: sonar_owner
--

CREATE FUNCTION sonar.drop_capture(capture uuid) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'sonar'
    AS $$
DECLARE
  hex  text := replace(capture::text, '-', '');
  part text;
  st   text := (SELECT c.state FROM sonar.captures c WHERE c.id = drop_capture.capture FOR UPDATE);
BEGIN
  -- a capture still reading is stopped first (cancelled), never dropped under its writer
  IF st IN ('probing', 'listed', 'reading', 'paused') THEN
    RAISE EXCEPTION 'drop_capture: capture % is %: cancel it first', capture, st USING ERRCODE = 'object_in_use';
  END IF;
  -- its own tables first (its populates' items and checks name their populate by the capture too); dropping a
  -- partition locks its parent for a moment (DETACH ... CONCURRENTLY cannot run in a function)
  FOR part IN SELECT p FROM sonar.capture_partitioned() p LOOP
    IF to_regclass(format('sonar.%I', part || '_' || hex)) IS NOT NULL THEN
      EXECUTE format('ALTER TABLE sonar.%I DETACH PARTITION sonar.%I', part, part || '_' || hex);
      EXECUTE format('DROP TABLE sonar.%I', part || '_' || hex);
    END IF;
  END LOOP;
  -- its populates are kept, marked: their capture gone, and when (both in one statement, as their check asks)
  UPDATE sonar.populations p SET capture = NULL, capture_dropped_at = now() WHERE p.capture = drop_capture.capture;
  DELETE FROM sonar.captures c WHERE c.id = drop_capture.capture;
END $$;


ALTER FUNCTION sonar.drop_capture(capture uuid) OWNER TO sonar_owner;

--
-- Name: FUNCTION drop_capture(capture uuid); Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON FUNCTION sonar.drop_capture(capture uuid) IS 'drops a capture that has ended whole: its own tables (sonar.capture_partitioned), its populates marked capture deleted (kept, with the schemas they made), then the capture, its items and the settings it ran with going with it by their keys; refuses one still reading (cancel it first); the one way such a table is dropped';


--
-- Name: open_capture(uuid); Type: FUNCTION; Schema: sonar; Owner: sonar_owner
--

CREATE FUNCTION sonar.open_capture(capture uuid) RETURNS text
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'sonar'
    AS $$
DECLARE
  hex  text := replace(capture::text, '-', '');
  part text;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM sonar.captures c WHERE c.id = open_capture.capture) THEN
    RAISE EXCEPTION 'open_capture: no capture %', capture USING ERRCODE = 'foreign_key_violation';
  END IF;
  -- every table of Sonar partitioned by a capture's id, found in the catalog, never listed here: a new one is a table
  -- declared PARTITION BY LIST (capture) in its file; IF NOT EXISTS: two calls at once make each once
  FOR part IN SELECT p FROM sonar.capture_partitioned() p LOOP
    EXECUTE format('CREATE TABLE IF NOT EXISTS sonar.%I PARTITION OF sonar.%I FOR VALUES IN (%L)', part || '_' || hex, part, capture);
  END LOOP;
  RETURN 'capture_rows_' || hex;
END $$;


ALTER FUNCTION sonar.open_capture(capture uuid) OWNER TO sonar_owner;

--
-- Name: FUNCTION open_capture(capture uuid); Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON FUNCTION sonar.open_capture(capture uuid) IS 'makes a capture''s own tables, a partition of each table of Sonar kept a capture to a table (sonar.capture_partitioned), each named for the capture (<table>_<its id, hex>); the one way a table is made outside the source''s files; a second call finds them made; returns its rows'' table''s name';


SET default_tablespace = '';

SET default_table_access_method = heap;

--
-- Name: branches; Type: TABLE; Schema: cortex; Owner: cortex_owner
--

CREATE TABLE cortex.branches (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    name text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT branches_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT branches_name_check CHECK (((length(name) >= 1) AND (length(name) <= 100)))
);


ALTER TABLE cortex.branches OWNER TO cortex_owner;

--
-- Name: TABLE branches; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON TABLE cortex.branches IS 'the lines of work of a design; a design has its first, main, from when it is made, and its head is its newest committed turn.';


--
-- Name: COLUMN branches.id; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.branches.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN branches.design; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.branches.design IS 'the design';


--
-- Name: COLUMN branches.name; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.branches.name IS 'as people call it (main)';


--
-- Name: COLUMN branches.created_at; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.branches.created_at IS 'when it was made';


--
-- Name: columns; Type: TABLE; Schema: cortex; Owner: cortex_owner
--

CREATE TABLE cortex.columns (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    object uuid NOT NULL,
    "position" integer NOT NULL,
    name text NOT NULL,
    type text NOT NULL,
    nullable boolean NOT NULL,
    default_value text,
    generated_expression text,
    generated_stored boolean,
    "collation" text,
    comment text,
    CONSTRAINT columns_check CHECK (((generated_expression IS NULL) = (generated_stored IS NULL))),
    CONSTRAINT columns_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT columns_name_check CHECK ((length(name) >= 1)),
    CONSTRAINT columns_position_check CHECK (("position" >= 1)),
    CONSTRAINT columns_type_check CHECK ((length(type) >= 1))
);


ALTER TABLE cortex.columns OWNER TO cortex_owner;

--
-- Name: TABLE columns; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON TABLE cortex.columns IS 'the columns of an object that has them (a table, a view), in order, with what every engine says of a column; what only one engine says is its plugin''s, with the same id.';


--
-- Name: COLUMN columns.id; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.columns.id IS 'a UUIDv7 made with its row, kept when the name changes';


--
-- Name: COLUMN columns.design; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.columns.design IS 'the design';


--
-- Name: COLUMN columns.object; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.columns.object IS 'the object it belongs to';


--
-- Name: COLUMN columns."position"; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.columns."position" IS 'its place in the object, as the server orders it: 1, 2, 3';


--
-- Name: COLUMN columns.name; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.columns.name IS 'as the engine names it (total)';


--
-- Name: COLUMN columns.type; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.columns.type IS 'its type as the engine writes it at the design''s version (decimal(12,2))';


--
-- Name: COLUMN columns.nullable; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.columns.nullable IS 'true when it may hold null';


--
-- Name: COLUMN columns.default_value; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.columns.default_value IS 'its default as the engine writes it: a literal quoted, an expression as written; NULL for none';


--
-- Name: COLUMN columns.generated_expression; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.columns.generated_expression IS 'the expression it is computed from, as the engine writes it; NULL when not computed';


--
-- Name: COLUMN columns.generated_stored; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.columns.generated_stored IS 'for a computed column, true when stored, false when computed as read; NULL otherwise';


--
-- Name: COLUMN columns."collation"; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.columns."collation" IS 'its collation where it is not its object''s, as the engine names it; NULL for the object''s';


--
-- Name: COLUMN columns.comment; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.columns.comment IS 'what it holds: written into its SQL';


--
-- Name: constraint_columns; Type: TABLE; Schema: cortex; Owner: cortex_owner
--

CREATE TABLE cortex.constraint_columns (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    "constraint" uuid NOT NULL,
    "position" integer NOT NULL,
    "column" uuid NOT NULL,
    to_column uuid,
    to_column_name text,
    CONSTRAINT constraint_columns_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT constraint_columns_position_check CHECK (("position" >= 1)),
    CONSTRAINT constraint_columns_target_check CHECK (((to_column IS NULL) OR (to_column_name IS NULL))),
    CONSTRAINT constraint_columns_to_column_name_check CHECK ((length(to_column_name) >= 1))
);


ALTER TABLE cortex.constraint_columns OWNER TO cortex_owner;

--
-- Name: TABLE constraint_columns; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON TABLE cortex.constraint_columns IS 'the columns of a key, in order; for a foreign key, each with the column of the other table it refers to.';


--
-- Name: COLUMN constraint_columns.id; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.constraint_columns.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN constraint_columns.design; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.constraint_columns.design IS 'the design';


--
-- Name: COLUMN constraint_columns."constraint"; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.constraint_columns."constraint" IS 'the key';


--
-- Name: COLUMN constraint_columns."position"; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.constraint_columns."position" IS 'its place in the key: 1 first';


--
-- Name: COLUMN constraint_columns."column"; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.constraint_columns."column" IS 'a column of the key''s table';


--
-- Name: COLUMN constraint_columns.to_column; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.constraint_columns.to_column IS 'for a foreign key, the column it refers to; NULL otherwise';


--
-- Name: COLUMN constraint_columns.to_column_name; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.constraint_columns.to_column_name IS 'for a foreign key to a table not in the design, the name of the column it refers to; NULL otherwise';


--
-- Name: constraints; Type: TABLE; Schema: cortex; Owner: cortex_owner
--

CREATE TABLE cortex.constraints (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    object uuid NOT NULL,
    "position" integer NOT NULL,
    name text,
    kind text NOT NULL,
    expression text,
    to_object uuid,
    on_delete text,
    on_update text,
    enforced boolean DEFAULT true NOT NULL,
    "deferrable" boolean DEFAULT false NOT NULL,
    initially_deferred boolean DEFAULT false NOT NULL,
    to_namespace text,
    to_name text,
    CONSTRAINT constraints_check CHECK (((kind = 'check'::text) = (expression IS NOT NULL))),
    CONSTRAINT constraints_deferrable_check CHECK (("deferrable" OR (NOT initially_deferred))),
    CONSTRAINT constraints_foreign_target_check CHECK (
CASE
    WHEN (kind = 'foreign'::text) THEN ((num_nonnulls(to_object, to_name) = 1) AND ((to_namespace IS NULL) OR (to_name IS NOT NULL)))
    ELSE (num_nonnulls(to_object, to_name, to_namespace) = 0)
END),
    CONSTRAINT constraints_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT constraints_kind_check CHECK ((kind = ANY (ARRAY['primary'::text, 'unique'::text, 'check'::text, 'foreign'::text]))),
    CONSTRAINT constraints_kind_check2 CHECK (((kind = 'foreign'::text) OR ((on_delete IS NULL) AND (on_update IS NULL)))),
    CONSTRAINT constraints_on_delete_check CHECK ((on_delete = ANY (ARRAY['no_action'::text, 'restrict'::text, 'cascade'::text, 'set_null'::text, 'set_default'::text]))),
    CONSTRAINT constraints_on_update_check CHECK ((on_update = ANY (ARRAY['no_action'::text, 'restrict'::text, 'cascade'::text, 'set_null'::text, 'set_default'::text]))),
    CONSTRAINT constraints_position_check CHECK (("position" >= 1)),
    CONSTRAINT constraints_to_name_check CHECK ((length(to_name) >= 1)),
    CONSTRAINT constraints_to_namespace_check CHECK ((length(to_namespace) >= 1))
);


ALTER TABLE cortex.constraints OWNER TO cortex_owner;

--
-- Name: TABLE constraints; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON TABLE cortex.constraints IS 'a table''s primary key, unique keys, checks and foreign keys, with what every engine says of them; what only one engine has (an exclusion constraint, a NOT NULL constraint by name) is its plugin''s.';


--
-- Name: COLUMN constraints.id; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.constraints.id IS 'a UUIDv7 made with its row, kept when the name changes';


--
-- Name: COLUMN constraints.design; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.constraints.design IS 'the design';


--
-- Name: COLUMN constraints.object; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.constraints.object IS 'the table it is on';


--
-- Name: COLUMN constraints."position"; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.constraints."position" IS 'its place among the table''s constraints, as the server lists them';


--
-- Name: COLUMN constraints.name; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.constraints.name IS 'its name; NULL where the engine gives it none';


--
-- Name: COLUMN constraints.kind; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.constraints.kind IS 'what it is';


--
-- Name: COLUMN constraints.expression; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.constraints.expression IS 'a check''s expression, as the engine writes it; NULL otherwise';


--
-- Name: COLUMN constraints.to_object; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.constraints.to_object IS 'the table a foreign key refers to; NULL otherwise';


--
-- Name: COLUMN constraints.on_delete; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.constraints.on_delete IS 'what a foreign key does when the row it refers to is deleted; NULL otherwise';


--
-- Name: COLUMN constraints.on_update; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.constraints.on_update IS 'what a foreign key does when the key it refers to changes; NULL otherwise';


--
-- Name: COLUMN constraints.enforced; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.constraints.enforced IS 'false for one the database holds but does not enforce (NOT ENFORCED)';


--
-- Name: COLUMN constraints."deferrable"; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.constraints."deferrable" IS 'true when it may be checked at the end of a transaction';


--
-- Name: COLUMN constraints.initially_deferred; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.constraints.initially_deferred IS 'true when it is checked at the end unless said otherwise';


--
-- Name: COLUMN constraints.to_namespace; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.constraints.to_namespace IS 'for a foreign key to a table not in the design, the namespace that holds it, as the server names it; NULL otherwise';


--
-- Name: COLUMN constraints.to_name; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.constraints.to_name IS 'for a foreign key to a table not in the design, its name, as the server holds it; NULL otherwise';


--
-- Name: dependencies; Type: TABLE; Schema: cortex; Owner: cortex_owner
--

CREATE TABLE cortex.dependencies (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    object uuid NOT NULL,
    uses uuid,
    "as" text NOT NULL,
    "position" integer DEFAULT 1 NOT NULL,
    uses_namespace text,
    uses_name text,
    uses_kind text,
    CONSTRAINT dependencies_as_check CHECK (("as" ~ '^[a-z][a-z0-9_]*$'::text)),
    CONSTRAINT dependencies_check CHECK ((object <> uses)),
    CONSTRAINT dependencies_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT dependencies_position_check CHECK (("position" >= 1)),
    CONSTRAINT dependencies_target_check CHECK (((num_nonnulls(uses, uses_name) = 1) AND ((uses_namespace IS NULL) OR (uses_name IS NOT NULL)) AND ((uses_kind IS NULL) = (uses_name IS NULL)))),
    CONSTRAINT dependencies_uses_name_check CHECK ((length(uses_name) >= 1)),
    CONSTRAINT dependencies_uses_namespace_check CHECK ((length(uses_namespace) >= 1))
);


ALTER TABLE cortex.dependencies OWNER TO cortex_owner;

--
-- Name: TABLE dependencies; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON TABLE cortex.dependencies IS 'what an object uses, and as what (a view''s tables, a trigger''s function, a routine''s tables where the engine says): what the canvas draws as lineage and the agent follows as impact; a used object cannot go while what uses it stays.';


--
-- Name: COLUMN dependencies.id; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.dependencies.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN dependencies.design; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.dependencies.design IS 'the design';


--
-- Name: COLUMN dependencies.object; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.dependencies.object IS 'the object that uses';


--
-- Name: COLUMN dependencies.uses; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.dependencies.uses IS 'the object used, in the design; NULL when it is one the design does not hold, named by uses_name';


--
-- Name: COLUMN dependencies."as"; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.dependencies."as" IS 'the part it plays, as the engine names it (reads, calls, function, type, union)';


--
-- Name: COLUMN dependencies."position"; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.dependencies."position" IS 'its place among the object''s dependencies of the same part, where their order means something (a MERGE table''s tables); 1 where it does not';


--
-- Name: COLUMN dependencies.uses_namespace; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.dependencies.uses_namespace IS 'for an object used that is not in the design, the namespace that holds it; NULL for one of the server itself and otherwise';


--
-- Name: COLUMN dependencies.uses_name; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.dependencies.uses_name IS 'for an object used that is not in the design, its name, as the server holds it; NULL otherwise';


--
-- Name: COLUMN dependencies.uses_kind; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.dependencies.uses_kind IS 'for an object used that is not in the design, its kind (mysql/table); NULL otherwise';


--
-- Name: designs; Type: TABLE; Schema: cortex; Owner: cortex_owner
--

CREATE TABLE cortex.designs (
    id uuid DEFAULT uuidv7() NOT NULL,
    name text NOT NULL,
    engine text NOT NULL,
    engine_version text NOT NULL,
    flavor text NOT NULL,
    comment text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT designs_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT designs_name_check CHECK (((length(name) >= 1) AND (length(name) <= 100)))
);


ALTER TABLE cortex.designs OWNER TO cortex_owner;

--
-- Name: TABLE designs; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON TABLE cortex.designs IS 'every design people work on: one engine, version and flavor; everything of it is rows of these tables and its plugin''s that point at it, never a database, a schema or a table of its own.';


--
-- Name: COLUMN designs.id; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.designs.id IS 'a UUIDv7 made with its row, never changed: how everything names the design';


--
-- Name: COLUMN designs.name; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.designs.name IS 'as people call it (shop); a rename changes this and nothing else';


--
-- Name: COLUMN designs.engine; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.designs.engine IS 'the engine it is made for (mysql)';


--
-- Name: COLUMN designs.engine_version; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.designs.engine_version IS 'the engine''s version it is made for (8.4)';


--
-- Name: COLUMN designs.flavor; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.designs.flavor IS 'the engine''s flavor it is made for (mysql, percona, aurora)';


--
-- Name: COLUMN designs.comment; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.designs.comment IS 'what it is for, in a sentence or two';


--
-- Name: COLUMN designs.created_at; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.designs.created_at IS 'when it was made';


--
-- Name: engine_flavors; Type: TABLE; Schema: cortex; Owner: cortex_owner
--

CREATE TABLE cortex.engine_flavors (
    id text NOT NULL,
    engine text NOT NULL,
    flavor text NOT NULL,
    name text NOT NULL,
    refuses jsonb DEFAULT '{}'::jsonb NOT NULL,
    options jsonb DEFAULT '{}'::jsonb NOT NULL,
    sources jsonb DEFAULT '[]'::jsonb NOT NULL,
    CONSTRAINT engine_flavors_check CHECK ((id = ((engine || '/'::text) || flavor))),
    CONSTRAINT engine_flavors_flavor_check CHECK ((flavor ~ '^[a-z][a-z0-9_]*$'::text)),
    CONSTRAINT engine_flavors_name_check CHECK ((length(name) >= 1)),
    CONSTRAINT engine_flavors_options_check CHECK ((jsonb_typeof(options) = 'object'::text)),
    CONSTRAINT engine_flavors_refuses_check CHECK ((jsonb_typeof(refuses) = 'object'::text)),
    CONSTRAINT engine_flavors_sources_check CHECK ((jsonb_typeof(sources) = 'array'::text))
);


ALTER TABLE cortex.engine_flavors OWNER TO cortex_owner;

--
-- Name: TABLE engine_flavors; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON TABLE cortex.engine_flavors IS 'the flavors of each engine a design may be made for: the engine itself, and each fork or managed service that is a subset of it (Percona Server, Cloud SQL, RDS, Aurora, AlloyDB), with what each refuses and the options it adds, declared by its plugin and checked by it.';


--
-- Name: COLUMN engine_flavors.id; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.engine_flavors.id IS '<engine>/<flavor>: mysql/aurora';


--
-- Name: COLUMN engine_flavors.engine; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.engine_flavors.engine IS 'the engine it is a flavor of';


--
-- Name: COLUMN engine_flavors.flavor; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.engine_flavors.flavor IS 'as the plugin names it; the engine''s own is named as the engine (mysql)';


--
-- Name: COLUMN engine_flavors.name; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.engine_flavors.name IS 'as people say it (Amazon Aurora MySQL)';


--
-- Name: COLUMN engine_flavors.refuses; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.engine_flavors.refuses IS 'what a design of it may not hold, by what the plugin checks: {"engines": ["MyISAM"], "kinds": ["resource_group"], "privileges": ["SUPER"]}';


--
-- Name: COLUMN engine_flavors.options; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.engine_flavors.options IS 'the flavor_options keys it adds, by table, each with its JSON type: {"tables": {"compression_dictionary": "string"}}';


--
-- Name: COLUMN engine_flavors.sources; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.engine_flavors.sources IS 'the documentation pages its facts come from';


--
-- Name: engine_versions; Type: TABLE; Schema: cortex; Owner: cortex_owner
--

CREATE TABLE cortex.engine_versions (
    id text NOT NULL,
    engine text NOT NULL,
    version text NOT NULL,
    name text NOT NULL,
    "position" numeric NOT NULL,
    CONSTRAINT engine_versions_check CHECK ((id = ((engine || '/'::text) || version))),
    CONSTRAINT engine_versions_name_check CHECK ((length(name) >= 1)),
    CONSTRAINT engine_versions_position_check CHECK (("position" > (0)::numeric)),
    CONSTRAINT engine_versions_version_check CHECK ((version ~ '^[0-9A-Za-z][0-9A-Za-z.\-]*$'::text))
);


ALTER TABLE cortex.engine_versions OWNER TO cortex_owner;

--
-- Name: TABLE engine_versions; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON TABLE cortex.engine_versions IS 'the versions of each engine''s database a design may be made for, oldest first.';


--
-- Name: COLUMN engine_versions.id; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.engine_versions.id IS '<engine>/<version>: mysql/8.4';


--
-- Name: COLUMN engine_versions.engine; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.engine_versions.engine IS 'the engine';


--
-- Name: COLUMN engine_versions.version; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.engine_versions.version IS 'as the engine names it (5.7, 18)';


--
-- Name: COLUMN engine_versions.name; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.engine_versions.name IS 'as people say it (MySQL 8.4)';


--
-- Name: COLUMN engine_versions."position"; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.engine_versions."position" IS 'its place among the engine''s versions, oldest first: versions compare by it';


--
-- Name: engines; Type: TABLE; Schema: cortex; Owner: cortex_owner
--

CREATE TABLE cortex.engines (
    id text NOT NULL,
    plugin text NOT NULL,
    name text NOT NULL,
    CONSTRAINT engines_id_check CHECK ((id ~ '^[a-z][a-z0-9_]*$'::text)),
    CONSTRAINT engines_name_check CHECK ((length(name) >= 1))
);


ALTER TABLE cortex.engines OWNER TO cortex_owner;

--
-- Name: TABLE engines; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON TABLE cortex.engines IS 'the databases designs are made for, each brought by its plugin.';


--
-- Name: COLUMN engines.id; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.engines.id IS 'as the registry knows it (mysql)';


--
-- Name: COLUMN engines.plugin; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.engines.plugin IS 'the plugin that brings it';


--
-- Name: COLUMN engines.name; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.engines.name IS 'as people say it (MySQL)';


--
-- Name: index_parts; Type: TABLE; Schema: cortex; Owner: cortex_owner
--

CREATE TABLE cortex.index_parts (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    index uuid NOT NULL,
    "position" integer NOT NULL,
    "column" uuid,
    expression text,
    descending boolean DEFAULT false NOT NULL,
    included boolean DEFAULT false NOT NULL,
    CONSTRAINT index_parts_check CHECK ((("column" IS NULL) <> (expression IS NULL))),
    CONSTRAINT index_parts_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT index_parts_position_check CHECK (("position" >= 1))
);


ALTER TABLE cortex.index_parts OWNER TO cortex_owner;

--
-- Name: TABLE index_parts; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON TABLE cortex.index_parts IS 'the parts of an index, in order: each a column of its table or an expression, in the order or only carried along.';


--
-- Name: COLUMN index_parts.id; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.index_parts.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN index_parts.design; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.index_parts.design IS 'the design';


--
-- Name: COLUMN index_parts.index; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.index_parts.index IS 'the index';


--
-- Name: COLUMN index_parts."position"; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.index_parts."position" IS 'its place in the index: 1 first';


--
-- Name: COLUMN index_parts."column"; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.index_parts."column" IS 'the column indexed; NULL for an expression';


--
-- Name: COLUMN index_parts.expression; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.index_parts.expression IS 'the expression indexed, as the engine writes it; NULL for a column';


--
-- Name: COLUMN index_parts.descending; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.index_parts.descending IS 'true when held in descending order';


--
-- Name: COLUMN index_parts.included; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.index_parts.included IS 'true for a column carried without being part of the order (INCLUDE)';


--
-- Name: indexes; Type: TABLE; Schema: cortex; Owner: cortex_owner
--

CREATE TABLE cortex.indexes (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    object uuid NOT NULL,
    "position" integer NOT NULL,
    name text NOT NULL,
    "unique" boolean DEFAULT false NOT NULL,
    method text,
    condition text,
    comment text,
    CONSTRAINT indexes_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT indexes_name_check CHECK ((length(name) >= 1)),
    CONSTRAINT indexes_position_check CHECK (("position" >= 1))
);


ALTER TABLE cortex.indexes OWNER TO cortex_owner;

--
-- Name: TABLE indexes; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON TABLE cortex.indexes IS 'the indexes of a table, in the order the server lists them, with what every engine says of an index; what only one engine says is its plugin''s, with the same id.';


--
-- Name: COLUMN indexes.id; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.indexes.id IS 'a UUIDv7 made with its row, kept when the name changes';


--
-- Name: COLUMN indexes.design; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.indexes.design IS 'the design';


--
-- Name: COLUMN indexes.object; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.indexes.object IS 'the table it is on';


--
-- Name: COLUMN indexes."position"; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.indexes."position" IS 'its place among the table''s indexes, as the server lists them';


--
-- Name: COLUMN indexes.name; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.indexes.name IS 'as the engine names it';


--
-- Name: COLUMN indexes."unique"; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.indexes."unique" IS 'true when no two rows may share its values';


--
-- Name: COLUMN indexes.method; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.indexes.method IS 'how it is built, in the engine''s words (BTREE, FULLTEXT, gin); NULL for the engine''s default';


--
-- Name: COLUMN indexes.condition; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.indexes.condition IS 'the rows a partial index covers, as the engine writes it; NULL for all';


--
-- Name: COLUMN indexes.comment; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.indexes.comment IS 'what it is for: written into its SQL';


--
-- Name: instance_settings; Type: TABLE; Schema: cortex; Owner: cortex_owner
--

CREATE TABLE cortex.instance_settings (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    instance uuid NOT NULL,
    name text NOT NULL,
    value text,
    how text NOT NULL,
    config_path text,
    attributes jsonb DEFAULT '{}'::jsonb NOT NULL,
    CONSTRAINT instance_settings_attributes_check CHECK ((jsonb_typeof(attributes) = 'object'::text)),
    CONSTRAINT instance_settings_check CHECK (((how = 'config_file'::text) = (config_path IS NOT NULL))),
    CONSTRAINT instance_settings_config_path_check CHECK ((length(config_path) >= 1)),
    CONSTRAINT instance_settings_how_check CHECK ((how = ANY (ARRAY['runtime'::text, 'persist'::text, 'persist_only'::text, 'config_file'::text, 'command_line'::text]))),
    CONSTRAINT instance_settings_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT instance_settings_name_check CHECK ((length(name) >= 1))
);


ALTER TABLE cortex.instance_settings OWNER TO cortex_owner;

--
-- Name: TABLE instance_settings; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON TABLE cortex.instance_settings IS 'a setting an instance is configured with, not left at its build''s default, in every engine''s words alike: its value and how it is set';


--
-- Name: COLUMN instance_settings.id; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.instance_settings.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN instance_settings.design; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.instance_settings.design IS 'the design';


--
-- Name: COLUMN instance_settings.instance; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.instance_settings.instance IS 'the instance: the design''s top namespace, the server';


--
-- Name: COLUMN instance_settings.name; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.instance_settings.name IS 'the setting, as the engine names it (innodb_buffer_pool_size, validate_password.length; shared_buffers)';


--
-- Name: COLUMN instance_settings.value; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.instance_settings.value IS 'its value as the server gives it; NULL where the server gives NULL';


--
-- Name: COLUMN instance_settings.how; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.instance_settings.how IS 'how it is set: runtime (lost at the next start: MySQL SET GLOBAL), persist (kept and in effect: MySQL SET PERSIST, PostgreSQL ALTER SYSTEM and a reload), persist_only (kept for the next start: MySQL SET PERSIST_ONLY, PostgreSQL ALTER SYSTEM of a setting read at start), config_file (an option file: MySQL''s my.cnf, PostgreSQL''s postgresql.conf), command_line';


--
-- Name: COLUMN instance_settings.config_path; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.instance_settings.config_path IS 'the option file it is set in, exactly when it is set in one';


--
-- Name: COLUMN instance_settings.attributes; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.instance_settings.attributes IS 'what else the engine says of it, by name (MySQL 9.7''s variable attributes); empty where nothing';


--
-- Name: live_change_statements; Type: TABLE; Schema: cortex; Owner: cortex_owner
--

CREATE TABLE cortex.live_change_statements (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    change uuid NOT NULL,
    "position" integer NOT NULL,
    statement text NOT NULL,
    outcome text NOT NULL,
    errno integer,
    sqlstate text,
    message text,
    sent_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT live_change_statements_check CHECK (((outcome = 'refused'::text) = ((errno IS NOT NULL) AND (message IS NOT NULL)))),
    CONSTRAINT live_change_statements_errno_check CHECK (((errno IS NULL) = (sqlstate IS NULL))),
    CONSTRAINT live_change_statements_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT live_change_statements_message_check CHECK ((length(message) >= 1)),
    CONSTRAINT live_change_statements_outcome_check CHECK ((outcome = ANY (ARRAY['answered'::text, 'refused'::text, 'lost'::text]))),
    CONSTRAINT live_change_statements_position_check CHECK (("position" >= 1)),
    CONSTRAINT live_change_statements_sqlstate_check CHECK ((sqlstate ~ '^[0-9A-Z]{5}$'::text)),
    CONSTRAINT live_change_statements_statement_check CHECK ((length(statement) >= 1))
);


ALTER TABLE cortex.live_change_statements OWNER TO cortex_owner;

--
-- Name: TABLE live_change_statements; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON TABLE cortex.live_change_statements IS 'every statement a live change ran, in order, exactly as sent, with the server''s answer; the run log super mode shows';


--
-- Name: COLUMN live_change_statements.id; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.live_change_statements.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN live_change_statements.design; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.live_change_statements.design IS 'the design';


--
-- Name: COLUMN live_change_statements.change; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.live_change_statements.change IS 'the live change';


--
-- Name: COLUMN live_change_statements."position"; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.live_change_statements."position" IS 'its place in the script: 1 first';


--
-- Name: COLUMN live_change_statements.statement; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.live_change_statements.statement IS 'the statement, exactly as sent';


--
-- Name: COLUMN live_change_statements.outcome; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.live_change_statements.outcome IS 'answered; refused, with the server''s error; lost';


--
-- Name: COLUMN live_change_statements.errno; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.live_change_statements.errno IS 'the server''s error number when refused or lost';


--
-- Name: COLUMN live_change_statements.sqlstate; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.live_change_statements.sqlstate IS 'its SQLSTATE';


--
-- Name: COLUMN live_change_statements.message; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.live_change_statements.message IS 'the server''s message, exactly as it gave it';


--
-- Name: COLUMN live_change_statements.sent_at; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.live_change_statements.sent_at IS 'when it was sent';


--
-- Name: live_changes; Type: TABLE; Schema: cortex; Owner: cortex_owner
--

CREATE TABLE cortex.live_changes (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    connection uuid NOT NULL,
    object uuid,
    object_name text NOT NULL,
    what text NOT NULL,
    method text,
    typed text,
    script text NOT NULL,
    before text,
    outcome text DEFAULT 'running'::text NOT NULL,
    errno integer,
    sqlstate text,
    message text,
    turn uuid,
    started_at timestamp with time zone DEFAULT now() NOT NULL,
    ended_at timestamp with time zone,
    CONSTRAINT live_changes_check CHECK (((outcome = 'running'::text) = (ended_at IS NULL))),
    CONSTRAINT live_changes_errno_check CHECK (((errno IS NULL) = (sqlstate IS NULL))),
    CONSTRAINT live_changes_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT live_changes_message_check CHECK ((length(message) >= 1)),
    CONSTRAINT live_changes_method_check CHECK ((method = ANY (ARRAY['alter'::text, 'recreate'::text, 'runtime'::text, 'persist'::text, 'persist_only'::text, 'config_file'::text]))),
    CONSTRAINT live_changes_object_name_check CHECK ((length(object_name) >= 1)),
    CONSTRAINT live_changes_outcome_check CHECK ((outcome = ANY (ARRAY['running'::text, 'applied'::text, 'refused'::text, 'lost'::text]))),
    CONSTRAINT live_changes_outcome_check2 CHECK (((outcome = 'refused'::text) = ((errno IS NOT NULL) AND (message IS NOT NULL)))),
    CONSTRAINT live_changes_script_check CHECK ((length(script) >= 1)),
    CONSTRAINT live_changes_sqlstate_check CHECK ((sqlstate ~ '^[0-9A-Z]{5}$'::text)),
    CONSTRAINT live_changes_typed_check CHECK ((typed = ANY (ARRAY['change'::text, 'drop'::text]))),
    CONSTRAINT live_changes_what_check CHECK ((what = ANY (ARRAY['create'::text, 'change'::text, 'alter'::text, 'drop'::text, 'owner'::text, 'setting'::text]))),
    CONSTRAINT live_changes_what_check2 CHECK (((what <> ALL (ARRAY['change'::text, 'alter'::text])) OR (NOT (typed IS DISTINCT FROM 'change'::text)))),
    CONSTRAINT live_changes_what_check3 CHECK (((what <> 'drop'::text) OR (NOT (typed IS DISTINCT FROM 'drop'::text)))),
    CONSTRAINT live_changes_what_check4 CHECK (((what = ANY (ARRAY['change'::text, 'alter'::text, 'drop'::text])) OR (typed IS NULL))),
    CONSTRAINT live_changes_what_check5 CHECK (((what <> 'setting'::text) OR (NOT (method IS DISTINCT FROM 'runtime'::text)) OR (NOT (method IS DISTINCT FROM 'persist'::text)) OR (NOT (method IS DISTINCT FROM 'persist_only'::text)) OR (NOT (method IS DISTINCT FROM 'config_file'::text)))),
    CONSTRAINT live_changes_what_check6 CHECK (((what = 'setting'::text) OR (method IS NULL) OR (method = ANY (ARRAY['alter'::text, 'recreate'::text]))))
);


ALTER TABLE cortex.live_changes OWNER TO cortex_owner;

--
-- Name: TABLE live_changes; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON TABLE cortex.live_changes IS 'a change applied live on the server a design was opened from (super mode): what and how, the word typed to allow it, the script, the definition kept before anything ran so it can be put back, and how it ended in the server''s own words';


--
-- Name: COLUMN live_changes.id; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.live_changes.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN live_changes.design; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.live_changes.design IS 'the design it was made from';


--
-- Name: COLUMN live_changes.connection; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.live_changes.connection IS 'the server it ran on: the connection the design was opened from';


--
-- Name: COLUMN live_changes.object; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.live_changes.object IS 'the object changed; NULL for a setting, or once the object has gone from the design';


--
-- Name: COLUMN live_changes.object_name; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.live_changes.object_name IS 'what was changed, by its name on the server (shop.place_order; a variable''s name for a setting)';


--
-- Name: COLUMN live_changes.what; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.live_changes.what IS 'create, change (a routine, a view, an event), alter (a table), drop, owner (who it runs as or belongs to: MySQL''s DEFINER, PostgreSQL''s OWNER), or setting (a server setting)';


--
-- Name: COLUMN live_changes.method; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.live_changes.method IS 'how, in every engine''s words alike: alter in place, or drop and recreate; for a setting runtime (lost at the next start: MySQL SET GLOBAL), persist (now and kept: MySQL SET PERSIST, PostgreSQL ALTER SYSTEM and a reload), persist_only (kept for the next start: MySQL SET PERSIST_ONLY, PostgreSQL ALTER SYSTEM of a setting read at start), config_file (the option file, then a restart)';


--
-- Name: COLUMN live_changes.typed; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.live_changes.typed IS 'the word typed to allow it: change for a change or an alter, drop for a drop; NULL where none is asked';


--
-- Name: COLUMN live_changes.script; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.live_changes.script IS 'the whole script, exactly as run';


--
-- Name: COLUMN live_changes.before; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.live_changes.before IS 'the definition kept before anything ran (SHOW CREATE), so the change can be put back with its own script; NULL where there was none';


--
-- Name: COLUMN live_changes.outcome; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.live_changes.outcome IS 'running; applied; refused, with the server''s error; lost: the connection dropped part way';


--
-- Name: COLUMN live_changes.errno; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.live_changes.errno IS 'the server''s error number when refused or lost';


--
-- Name: COLUMN live_changes.sqlstate; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.live_changes.sqlstate IS 'its SQLSTATE';


--
-- Name: COLUMN live_changes.message; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.live_changes.message IS 'the server''s message, exactly as it gave it';


--
-- Name: COLUMN live_changes.turn; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.live_changes.turn IS 'the design''s turn that recorded the change in the design; NULL where the design was not changed';


--
-- Name: COLUMN live_changes.started_at; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.live_changes.started_at IS 'when it started';


--
-- Name: COLUMN live_changes.ended_at; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.live_changes.ended_at IS 'when it ended; NULL while it runs';


--
-- Name: locked_versions; Type: TABLE; Schema: cortex; Owner: cortex_owner
--

CREATE TABLE cortex.locked_versions (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    turn uuid NOT NULL,
    number integer NOT NULL,
    hash text NOT NULL,
    locked_by text NOT NULL,
    locked_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT locked_versions_hash_check CHECK ((hash ~ '^[0-9a-f]{64}$'::text)),
    CONSTRAINT locked_versions_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT locked_versions_locked_by_check CHECK ((length(locked_by) >= 1)),
    CONSTRAINT locked_versions_number_check CHECK ((number >= 1))
);


ALTER TABLE cortex.locked_versions OWNER TO cortex_owner;

--
-- Name: TABLE locked_versions; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON TABLE cortex.locked_versions IS 'a locked version of a design: the log up to one committed turn, its number and the hash of the model it gives; locked once, never changed.';


--
-- Name: COLUMN locked_versions.id; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.locked_versions.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN locked_versions.design; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.locked_versions.design IS 'the design';


--
-- Name: COLUMN locked_versions.turn; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.locked_versions.turn IS 'the last turn it holds';


--
-- Name: COLUMN locked_versions.number; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.locked_versions.number IS 'its number in the design: 1, 2, 3';


--
-- Name: COLUMN locked_versions.hash; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.locked_versions.hash IS 'the SHA-256 of the model at that turn';


--
-- Name: COLUMN locked_versions.locked_by; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.locked_versions.locked_by IS 'who locked it';


--
-- Name: COLUMN locked_versions.locked_at; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.locked_versions.locked_at IS 'when';


--
-- Name: namespaces; Type: TABLE; Schema: cortex; Owner: cortex_owner
--

CREATE TABLE cortex.namespaces (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    parent uuid,
    name text NOT NULL,
    "position" numeric NOT NULL,
    comment text,
    CONSTRAINT namespaces_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT namespaces_name_check CHECK ((length(name) >= 1)),
    CONSTRAINT namespaces_position_check CHECK (("position" > (0)::numeric))
);


ALTER TABLE cortex.namespaces OWNER TO cortex_owner;

--
-- Name: TABLE namespaces; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON TABLE cortex.namespaces IS 'the levels that hold objects, each under its parent or at the top: a MySQL database; a PostgreSQL database and its schemas.';


--
-- Name: COLUMN namespaces.id; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.namespaces.id IS 'a UUIDv7 made with its row, kept when the name changes';


--
-- Name: COLUMN namespaces.design; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.namespaces.design IS 'the design';


--
-- Name: COLUMN namespaces.parent; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.namespaces.parent IS 'the namespace it is in; NULL at the top';


--
-- Name: COLUMN namespaces.name; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.namespaces.name IS 'as the engine names it (sales)';


--
-- Name: COLUMN namespaces."position"; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.namespaces."position" IS 'its place among its parent''s namespaces, in the order made or read; one put between two takes their midpoint';


--
-- Name: COLUMN namespaces.comment; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.namespaces.comment IS 'what it holds: written into its SQL';


--
-- Name: object_kinds; Type: TABLE; Schema: cortex; Owner: cortex_owner
--

CREATE TABLE cortex.object_kinds (
    id text NOT NULL,
    engine text NOT NULL,
    kind text NOT NULL,
    name text NOT NULL,
    has_columns boolean NOT NULL,
    details text,
    "position" numeric NOT NULL,
    since text,
    until text,
    details_plugin text GENERATED ALWAYS AS (
CASE
    WHEN (details IS NULL) THEN NULL::text
    ELSE engine
END) STORED,
    CONSTRAINT object_kinds_check CHECK ((id = ((engine || '/'::text) || kind))),
    CONSTRAINT object_kinds_kind_check CHECK ((kind ~ '^[a-z][a-z0-9_]*$'::text)),
    CONSTRAINT object_kinds_name_check CHECK ((length(name) >= 1)),
    CONSTRAINT object_kinds_position_check CHECK (("position" > (0)::numeric))
);


ALTER TABLE cortex.object_kinds OWNER TO cortex_owner;

--
-- Name: TABLE object_kinds; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON TABLE cortex.object_kinds IS 'the kinds of object each engine has, the versions that have each, and the plugin table that holds each kind''s details; an object of a kind its design''s engine or version lacks cannot be stored.';


--
-- Name: COLUMN object_kinds.id; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.object_kinds.id IS '<engine>/<kind>: mysql/table';


--
-- Name: COLUMN object_kinds.engine; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.object_kinds.engine IS 'the engine';


--
-- Name: COLUMN object_kinds.kind; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.object_kinds.kind IS 'as an object names its kind (table, view, procedure)';


--
-- Name: COLUMN object_kinds.name; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.object_kinds.name IS 'as people say it (Table)';


--
-- Name: COLUMN object_kinds.has_columns; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.object_kinds.has_columns IS 'true when its objects have columns the canvas draws (a table, a view)';


--
-- Name: COLUMN object_kinds.details; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.object_kinds.details IS 'the plugin table that extends its objects (tables); NULL when the cortex says all of it';


--
-- Name: COLUMN object_kinds."position"; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.object_kinds."position" IS 'its place in the engine''s list of kinds';


--
-- Name: COLUMN object_kinds.since; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.object_kinds.since IS 'the first version of the engine that has it (9.7 for a JavaScript library); NULL for every version';


--
-- Name: COLUMN object_kinds.until; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.object_kinds.until IS 'the last version that has it; NULL for every later one';


--
-- Name: COLUMN object_kinds.details_plugin; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.object_kinds.details_plugin IS 'the plugin of its details table: its engine''s';


--
-- Name: objects; Type: TABLE; Schema: cortex; Owner: cortex_owner
--

CREATE TABLE cortex.objects (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    engine text NOT NULL,
    namespace uuid NOT NULL,
    kind text NOT NULL,
    name text NOT NULL,
    signature text DEFAULT ''::text NOT NULL,
    parent uuid,
    "position" numeric NOT NULL,
    comment text,
    notes text,
    CONSTRAINT objects_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT objects_name_check CHECK ((length(name) >= 1)),
    CONSTRAINT objects_position_check CHECK (("position" > (0)::numeric))
);


ALTER TABLE cortex.objects OWNER TO cortex_owner;

--
-- Name: TABLE objects; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON TABLE cortex.objects IS 'everything a namespace holds, of a kind its design''s engine has (a table, a view, a routine, a trigger, an event, a type); what only its engine says of it is a row of its kind''s plugin table, with the same id.';


--
-- Name: COLUMN objects.id; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.objects.id IS 'a UUIDv7 made with its row, kept when the name changes';


--
-- Name: COLUMN objects.design; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.objects.design IS 'the design';


--
-- Name: COLUMN objects.engine; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.objects.engine IS 'its design''s engine: it ties the object''s kind to that engine''s kinds';


--
-- Name: COLUMN objects.namespace; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.objects.namespace IS 'the namespace that holds it';


--
-- Name: COLUMN objects.kind; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.objects.kind IS 'one of its engine''s kinds (table)';


--
-- Name: COLUMN objects.name; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.objects.name IS 'as the engine names it (orders)';


--
-- Name: COLUMN objects.signature; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.objects.signature IS 'what tells overloaded routines apart ((integer, text)); empty where the name is enough';


--
-- Name: COLUMN objects.parent; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.objects.parent IS 'the object it belongs to (a trigger''s table); NULL for none';


--
-- Name: COLUMN objects."position"; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.objects."position" IS 'its place among its namespace''s objects, in the order made or read; one put between two takes their midpoint';


--
-- Name: COLUMN objects.comment; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.objects.comment IS 'what it holds, in a sentence or two: written into its SQL';


--
-- Name: COLUMN objects.notes; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.objects.notes IS 'longer notes for people and the agent: never written into SQL';


--
-- Name: operations; Type: TABLE; Schema: cortex; Owner: cortex_owner
--

CREATE TABLE cortex.operations (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    turn uuid NOT NULL,
    "position" integer NOT NULL,
    kind text NOT NULL,
    summary text NOT NULL,
    undoes uuid,
    CONSTRAINT operations_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT operations_kind_check CHECK ((kind ~ '^[a-z][a-z0-9_]*$'::text)),
    CONSTRAINT operations_position_check CHECK (("position" >= 1)),
    CONSTRAINT operations_summary_check CHECK ((length(summary) >= 1))
);


ALTER TABLE cortex.operations OWNER TO cortex_owner;

--
-- Name: TABLE operations; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON TABLE cortex.operations IS 'what a turn did, one operation at a time, each named as the agent and the canvas name it (add_table orders); its row changes are what it changed.';


--
-- Name: COLUMN operations.id; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.operations.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN operations.design; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.operations.design IS 'the design';


--
-- Name: COLUMN operations.turn; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.operations.turn IS 'the turn it belongs to';


--
-- Name: COLUMN operations."position"; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.operations."position" IS 'its place in the turn: 1, 2, 3';


--
-- Name: COLUMN operations.kind; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.operations.kind IS 'what it is, as the agent and the canvas name it (add_table)';


--
-- Name: COLUMN operations.summary; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.operations.summary IS 'what it did, for people (added table orders)';


--
-- Name: COLUMN operations.undoes; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.operations.undoes IS 'the turn it undid, for an undo; written by cortex.undo, NULL otherwise';


--
-- Name: plugin_tables; Type: TABLE; Schema: cortex; Owner: cortex_owner
--

CREATE TABLE cortex.plugin_tables (
    plugin text NOT NULL,
    name text NOT NULL,
    extends text,
    comment text NOT NULL,
    global boolean DEFAULT false NOT NULL,
    CONSTRAINT plugin_tables_comment_check CHECK ((length(comment) >= 1)),
    CONSTRAINT plugin_tables_extends_check CHECK ((extends = ANY (ARRAY['namespaces'::text, 'objects'::text, 'columns'::text, 'indexes'::text, 'index_parts'::text, 'constraints'::text, 'constraint_columns'::text, 'workspace_connections'::text]))),
    CONSTRAINT plugin_tables_global_extends_check CHECK (((NOT global) OR (extends IS NULL))),
    CONSTRAINT plugin_tables_name_check CHECK ((name ~ '^[a-z][a-z0-9_]*$'::text))
);


ALTER TABLE cortex.plugin_tables OWNER TO cortex_owner;

--
-- Name: TABLE plugin_tables; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON TABLE cortex.plugin_tables IS 'every table a plugin brings, and the cortex table each extends: how the canvas, the agent and the log find an object''s engine details.';


--
-- Name: COLUMN plugin_tables.plugin; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.plugin_tables.plugin IS 'the plugin that brings it';


--
-- Name: COLUMN plugin_tables.name; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.plugin_tables.name IS 'its name in the plugin''s namespace (tables)';


--
-- Name: COLUMN plugin_tables.extends; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.plugin_tables.extends IS 'the cortex table whose rows it extends, one row each with the same id; NULL for a part of its own (a routine''s parameters)';


--
-- Name: COLUMN plugin_tables.comment; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.plugin_tables.comment IS 'what it holds';


--
-- Name: COLUMN plugin_tables.global; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.plugin_tables.global IS 'true for a table of no design (the engine''s knowledge): keyed by id alone, never fenced or logged per design, read by every plugin''s service account and referenced by every plugin''s owner; false for a design''s or a connection''s';


--
-- Name: plugins; Type: TABLE; Schema: cortex; Owner: cortex_owner
--

CREATE TABLE cortex.plugins (
    id text NOT NULL,
    kind text NOT NULL,
    namespace text NOT NULL,
    name text NOT NULL,
    owner text GENERATED ALWAYS AS ((namespace || '_owner'::text)) STORED,
    account text GENERATED ALWAYS AS ((namespace || '_service'::text)) STORED,
    logged boolean DEFAULT true NOT NULL,
    CONSTRAINT plugins_check CHECK (((kind <> 'engine'::text) OR (namespace = ('engine_'::text || id)))),
    CONSTRAINT plugins_id_check CHECK ((id ~ '^[a-z][a-z0-9_]*$'::text)),
    CONSTRAINT plugins_kind_check CHECK ((kind = ANY (ARRAY['core'::text, 'engine'::text, 'feature'::text]))),
    CONSTRAINT plugins_kind_check2 CHECK (((kind <> 'core'::text) OR ((id = 'cortex'::text) AND (namespace = 'cortex'::text)))),
    CONSTRAINT plugins_name_check CHECK ((length(name) >= 1)),
    CONSTRAINT plugins_namespace_check CHECK ((namespace ~ '^[a-z][a-z0-9_]*$'::text))
);


ALTER TABLE cortex.plugins OWNER TO cortex_owner;

--
-- Name: TABLE plugins; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON TABLE cortex.plugins IS 'every plugin of schema_forge, the cortex among them: its kind, its namespace and its two roles, named after its namespace.';


--
-- Name: COLUMN plugins.id; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.plugins.id IS 'as the registry knows it (mysql)';


--
-- Name: COLUMN plugins.kind; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.plugins.kind IS 'core: the cortex; engine: a database''s plugin; feature: one that adds tables of its own';


--
-- Name: COLUMN plugins.namespace; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.plugins.namespace IS 'the PostgreSQL schema its tables are in (engine_mysql)';


--
-- Name: COLUMN plugins.name; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.plugins.name IS 'as people say it (MySQL)';


--
-- Name: COLUMN plugins.owner; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.plugins.owner IS 'the role that owns its namespace, never signing in (engine_mysql_owner)';


--
-- Name: COLUMN plugins.account; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.plugins.account IS 'its service account: the only writer of its namespace, fenced to its engine''s designs (engine_mysql_service)';


--
-- Name: COLUMN plugins.logged; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.plugins.logged IS 'true when every change of its rows is an operation of a turn, logged in cortex.row_changes; false for a derived plugin, whose rows are worked out again from the design (insight), never logged';


--
-- Name: row_changes; Type: TABLE; Schema: cortex; Owner: cortex_owner
--

CREATE TABLE cortex.row_changes (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    operation uuid NOT NULL,
    tab text NOT NULL,
    row_id uuid NOT NULL,
    action text NOT NULL,
    before jsonb,
    after jsonb,
    CONSTRAINT row_changes_action_check CHECK ((action = ANY (ARRAY['insert'::text, 'update'::text, 'delete'::text]))),
    CONSTRAINT row_changes_check CHECK ((((before IS NULL) = (action = 'insert'::text)) AND ((after IS NULL) = (action = 'delete'::text)))),
    CONSTRAINT row_changes_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT row_changes_tab_check CHECK ((tab ~ '^[a-z][a-z0-9_]*\.[a-z][a-z0-9_]*$'::text))
);


ALTER TABLE cortex.row_changes OWNER TO cortex_owner;

--
-- Name: TABLE row_changes; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON TABLE cortex.row_changes IS 'the log: every row an operation inserted, updated or deleted in any table of the model or a plugin, with its values before and after; written only by the trigger cortex.log_row, never by a person, the app or the agent.';


--
-- Name: COLUMN row_changes.id; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.row_changes.id IS 'a UUIDv7 made with its row: the log reads in this order';


--
-- Name: COLUMN row_changes.design; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.row_changes.design IS 'the design';


--
-- Name: COLUMN row_changes.operation; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.row_changes.operation IS 'the operation that changed the row';


--
-- Name: COLUMN row_changes.tab; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.row_changes.tab IS 'the table changed, with its namespace (engine_mysql.tables)';


--
-- Name: COLUMN row_changes.row_id; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.row_changes.row_id IS 'the row''s id';


--
-- Name: COLUMN row_changes.action; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.row_changes.action IS 'what was done to it';


--
-- Name: COLUMN row_changes.before; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.row_changes.before IS 'the row before, every column; NULL for an insert';


--
-- Name: COLUMN row_changes.after; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.row_changes.after IS 'the row after, every column; NULL for a delete';


--
-- Name: turns; Type: TABLE; Schema: cortex; Owner: cortex_owner
--

CREATE TABLE cortex.turns (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    branch uuid NOT NULL,
    parent uuid,
    kind text NOT NULL,
    state text DEFAULT 'open'::text NOT NULL,
    seq integer,
    author text NOT NULL,
    prompt text,
    summary text,
    name text,
    started_at timestamp with time zone DEFAULT now() NOT NULL,
    ended_at timestamp with time zone,
    lease_until timestamp with time zone DEFAULT (now() + '00:00:30'::interval),
    CONSTRAINT turns_author_check CHECK ((length(author) >= 1)),
    CONSTRAINT turns_check CHECK (((state = 'open'::text) = (ended_at IS NULL))),
    CONSTRAINT turns_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT turns_kind_check CHECK ((kind = ANY (ARRAY['import'::text, 'edit'::text, 'agent'::text, 'undo'::text, 'restore'::text, 'switch'::text]))),
    CONSTRAINT turns_name_check CHECK (((length(name) >= 1) AND (length(name) <= 100))),
    CONSTRAINT turns_open_has_lease_check CHECK (((state <> 'open'::text) OR (lease_until IS NOT NULL))),
    CONSTRAINT turns_seq_check CHECK ((seq >= 1)),
    CONSTRAINT turns_seq_check2 CHECK (((seq IS NULL) = (state = ANY (ARRAY['open'::text, 'rejected'::text])))),
    CONSTRAINT turns_state_check CHECK ((state = ANY (ARRAY['open'::text, 'committed'::text, 'rejected'::text, 'undone'::text])))
);


ALTER TABLE cortex.turns OWNER TO cortex_owner;

--
-- Name: TABLE turns; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON TABLE cortex.turns IS 'one round of work on a design (an import, a person''s edit, the agent''s answer to a prompt, an undo, a restore); every change belongs to one; a named turn is a savepoint.';


--
-- Name: COLUMN turns.id; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.turns.id IS 'a UUIDv7 made with its row: turns sort in the order they began';


--
-- Name: COLUMN turns.design; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.turns.design IS 'the design';


--
-- Name: COLUMN turns.branch; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.turns.branch IS 'the branch it was made on';


--
-- Name: COLUMN turns.parent; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.turns.parent IS 'the turn it follows: the branch''s head when it began; NULL for a design''s first';


--
-- Name: COLUMN turns.kind; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.turns.kind IS 'what made it';


--
-- Name: COLUMN turns.state; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.turns.state IS 'open while it runs; committed or rejected when it ends; undone when a later turn undid it';


--
-- Name: COLUMN turns.seq; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.turns.seq IS 'its place in its design''s commit order, given when it commits; NULL until then';


--
-- Name: COLUMN turns.author; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.turns.author IS 'who made it: a person''s name, or the agent''s';


--
-- Name: COLUMN turns.prompt; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.turns.prompt IS 'the prompt it answers, for an agent''s turn';


--
-- Name: COLUMN turns.summary; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.turns.summary IS 'what it did, in a sentence';


--
-- Name: COLUMN turns.name; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.turns.name IS 'its savepoint name, when someone named it; NULL otherwise';


--
-- Name: COLUMN turns.started_at; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.turns.started_at IS 'when it began';


--
-- Name: COLUMN turns.ended_at; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.turns.ended_at IS 'when it ended; NULL while open';


--
-- Name: COLUMN turns.lease_until; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.turns.lease_until IS 'while open, until when its holder holds it: set when it opens and pushed forward by its holder, by the database''s clock; past it the turn is stale and the next opener ends it (decision turn-lease)';


--
-- Name: accounts; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.accounts (
    id uuid NOT NULL,
    design uuid NOT NULL,
    user_name text NOT NULL,
    host text NOT NULL,
    auth_plugin text,
    auth_string text,
    ssl_type text,
    ssl_cipher text,
    x509_issuer text,
    x509_subject text,
    max_queries_per_hour integer DEFAULT 0 NOT NULL,
    max_updates_per_hour integer DEFAULT 0 NOT NULL,
    max_connections_per_hour integer DEFAULT 0 NOT NULL,
    max_user_connections integer DEFAULT 0 NOT NULL,
    password_expire text,
    password_history text,
    password_reuse_interval text,
    password_require_current text,
    failed_login_attempts integer,
    password_lock_time text,
    locked boolean DEFAULT false NOT NULL,
    attributes jsonb,
    CONSTRAINT accounts_max_connections_per_hour_check CHECK ((max_connections_per_hour >= 0)),
    CONSTRAINT accounts_max_queries_per_hour_check CHECK ((max_queries_per_hour >= 0)),
    CONSTRAINT accounts_max_updates_per_hour_check CHECK ((max_updates_per_hour >= 0)),
    CONSTRAINT accounts_max_user_connections_check CHECK ((max_user_connections >= 0)),
    CONSTRAINT accounts_ssl_type_check CHECK ((ssl_type = ANY (ARRAY['NONE'::text, 'SSL'::text, 'X509'::text, 'SPECIFIED'::text])))
);


ALTER TABLE engine_mysql.accounts OWNER TO engine_mysql_owner;

--
-- Name: TABLE accounts; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.accounts IS 'an account of the server, or a role (its kind is the cortex object''s: account or role): how it signs in, its password''s hash exactly as the server keeps it (never the password), and its limits and policies.';


--
-- Name: COLUMN accounts.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.accounts.id IS 'its cortex object; its name is user@host';


--
-- Name: COLUMN accounts.design; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.accounts.design IS 'the design';


--
-- Name: COLUMN accounts.user_name; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.accounts.user_name IS 'the user part, as written (may be empty: the anonymous account)';


--
-- Name: COLUMN accounts.host; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.accounts.host IS 'the host part, as written (%)';


--
-- Name: COLUMN accounts.auth_plugin; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.accounts.auth_plugin IS 'IDENTIFIED WITH, the plugin';


--
-- Name: COLUMN accounts.auth_string; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.accounts.auth_string IS 'IDENTIFIED WITH ... AS, the password''s hash exactly as the server keeps it (a 0x hex literal where it is binary), written back so the account signs in as before; NULL for an account without a password; never the password itself, which no server gives';


--
-- Name: COLUMN accounts.ssl_type; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.accounts.ssl_type IS 'REQUIRE';


--
-- Name: COLUMN accounts.ssl_cipher; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.accounts.ssl_cipher IS 'REQUIRE CIPHER, where written';


--
-- Name: COLUMN accounts.x509_issuer; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.accounts.x509_issuer IS 'REQUIRE ISSUER, where written';


--
-- Name: COLUMN accounts.x509_subject; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.accounts.x509_subject IS 'REQUIRE SUBJECT, where written';


--
-- Name: COLUMN accounts.max_queries_per_hour; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.accounts.max_queries_per_hour IS 'WITH MAX_QUERIES_PER_HOUR; 0 for no limit';


--
-- Name: COLUMN accounts.max_updates_per_hour; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.accounts.max_updates_per_hour IS 'WITH MAX_UPDATES_PER_HOUR';


--
-- Name: COLUMN accounts.max_connections_per_hour; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.accounts.max_connections_per_hour IS 'WITH MAX_CONNECTIONS_PER_HOUR';


--
-- Name: COLUMN accounts.max_user_connections; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.accounts.max_user_connections IS 'WITH MAX_USER_CONNECTIONS';


--
-- Name: COLUMN accounts.password_expire; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.accounts.password_expire IS 'PASSWORD EXPIRE, as written (DEFAULT, NEVER, INTERVAL 90 DAY); NULL where not written';


--
-- Name: COLUMN accounts.password_history; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.accounts.password_history IS 'PASSWORD HISTORY, where written (8.0 and later)';


--
-- Name: COLUMN accounts.password_reuse_interval; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.accounts.password_reuse_interval IS 'PASSWORD REUSE INTERVAL, where written';


--
-- Name: COLUMN accounts.password_require_current; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.accounts.password_require_current IS 'PASSWORD REQUIRE CURRENT, where written';


--
-- Name: COLUMN accounts.failed_login_attempts; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.accounts.failed_login_attempts IS 'FAILED_LOGIN_ATTEMPTS, where written (8.0.19 and later)';


--
-- Name: COLUMN accounts.password_lock_time; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.accounts.password_lock_time IS 'PASSWORD_LOCK_TIME, where written (a number of days or UNBOUNDED)';


--
-- Name: COLUMN accounts.locked; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.accounts.locked IS 'ACCOUNT LOCK';


--
-- Name: COLUMN accounts.attributes; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.accounts.attributes IS 'its ATTRIBUTE or COMMENT, a JSON value as the server keeps it (8.0.21 and later)';


--
-- Name: columns; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.columns (
    id uuid NOT NULL,
    design uuid NOT NULL,
    character_set text,
    default_is_expression boolean DEFAULT false NOT NULL,
    on_update text,
    auto_increment boolean DEFAULT false NOT NULL,
    invisible boolean DEFAULT false NOT NULL,
    srid integer,
    column_format text,
    storage text,
    compression_dictionary uuid,
    engine_attribute text,
    secondary_engine_attribute text,
    flavor_options jsonb DEFAULT '{}'::jsonb NOT NULL,
    compression_dictionary_name text,
    CONSTRAINT columns_column_format_check CHECK ((column_format = ANY (ARRAY['FIXED'::text, 'DYNAMIC'::text, 'DEFAULT'::text, 'COMPRESSED'::text]))),
    CONSTRAINT columns_compression_dictionary_name_check CHECK ((length(compression_dictionary_name) >= 1)),
    CONSTRAINT columns_compression_target_check CHECK (((num_nonnulls(compression_dictionary, compression_dictionary_name) = 0) OR ((num_nonnulls(compression_dictionary, compression_dictionary_name) = 1) AND (column_format = 'COMPRESSED'::text)))),
    CONSTRAINT columns_flavor_options_check CHECK ((jsonb_typeof(flavor_options) = 'object'::text)),
    CONSTRAINT columns_storage_check CHECK ((storage = ANY (ARRAY['DISK'::text, 'MEMORY'::text])))
);


ALTER TABLE engine_mysql.columns OWNER TO engine_mysql_owner;

--
-- Name: TABLE columns; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.columns IS 'what MySQL says of a column beyond the cortex (its type with UNSIGNED and ZEROFILL is the cortex''s type, as COLUMN_TYPE writes it).';


--
-- Name: COLUMN columns.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.columns.id IS 'its cortex column';


--
-- Name: COLUMN columns.design; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.columns.design IS 'the design';


--
-- Name: COLUMN columns.character_set; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.columns.character_set IS 'its character set where written; NULL for its table''s';


--
-- Name: COLUMN columns.default_is_expression; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.columns.default_is_expression IS 'true when its default is an expression written in parentheses or CURRENT_TIMESTAMP, not a literal';


--
-- Name: COLUMN columns.on_update; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.columns.on_update IS 'ON UPDATE, as written (CURRENT_TIMESTAMP(3)); NULL for none';


--
-- Name: COLUMN columns.auto_increment; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.columns.auto_increment IS 'true for the column the server numbers';


--
-- Name: COLUMN columns.invisible; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.columns.invisible IS 'true when INVISIBLE (8.0.23 and later)';


--
-- Name: COLUMN columns.srid; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.columns.srid IS 'SRID of a spatial column, where written (8.0 and later)';


--
-- Name: COLUMN columns.column_format; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.columns.column_format IS 'COLUMN_FORMAT, where written (COMPRESSED is Percona''s)';


--
-- Name: COLUMN columns.storage; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.columns.storage IS 'STORAGE, where written';


--
-- Name: COLUMN columns.compression_dictionary; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.columns.compression_dictionary IS 'Percona: the dictionary a COMPRESSED column is compressed with; NULL for none';


--
-- Name: COLUMN columns.engine_attribute; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.columns.engine_attribute IS 'ENGINE_ATTRIBUTE, a JSON text, where written';


--
-- Name: COLUMN columns.secondary_engine_attribute; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.columns.secondary_engine_attribute IS 'SECONDARY_ENGINE_ATTRIBUTE, where written';


--
-- Name: COLUMN columns.flavor_options; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.columns.flavor_options IS 'what only its flavor says of it, by the keys its flavor declares';


--
-- Name: COLUMN columns.compression_dictionary_name; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.columns.compression_dictionary_name IS 'Percona: for a dictionary not in the design, its name, as the server holds it; NULL otherwise';


--
-- Name: components; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.components (
    id uuid NOT NULL,
    design uuid NOT NULL,
    urn text NOT NULL,
    CONSTRAINT components_urn_check CHECK ((urn ~ '^file://'::text))
);


ALTER TABLE engine_mysql.components OWNER TO engine_mysql_owner;

--
-- Name: TABLE components; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.components IS 'a component installed on the server (INSTALL COMPONENT, 8.0 and later), by its URN.';


--
-- Name: COLUMN components.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.components.id IS 'its cortex object';


--
-- Name: COLUMN components.design; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.components.design IS 'the design';


--
-- Name: COLUMN components.urn; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.components.urn IS 'its URN, as installed (file://component_validate_password)';


--
-- Name: compression_dictionaries; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.compression_dictionaries (
    id uuid NOT NULL,
    design uuid NOT NULL,
    data text NOT NULL
);


ALTER TABLE engine_mysql.compression_dictionaries OWNER TO engine_mysql_owner;

--
-- Name: TABLE compression_dictionaries; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.compression_dictionaries IS 'Percona Server''s compression dictionary (CREATE COMPRESSION_DICTIONARY): the data compressed columns are compressed with; refused on every other flavor.';


--
-- Name: COLUMN compression_dictionaries.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.compression_dictionaries.id IS 'its cortex object';


--
-- Name: COLUMN compression_dictionaries.design; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.compression_dictionaries.design IS 'the design';


--
-- Name: COLUMN compression_dictionaries.data; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.compression_dictionaries.data IS 'its data, as written';


--
-- Name: connections; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.connections (
    id uuid NOT NULL,
    host text,
    port integer,
    socket text,
    user_name text NOT NULL,
    password_kept text NOT NULL,
    password_env text,
    tls text NOT NULL,
    ca_file text,
    CONSTRAINT connections_ca_file_check CHECK ((length(ca_file) >= 1)),
    CONSTRAINT connections_ca_file_check2 CHECK (((ca_file IS NULL) OR (tls = 'verified'::text))),
    CONSTRAINT connections_check CHECK ((((host IS NOT NULL) AND (port IS NOT NULL) AND (socket IS NULL)) OR ((host IS NULL) AND (port IS NULL) AND (socket IS NOT NULL)))),
    CONSTRAINT connections_host_check CHECK (((length(host) >= 1) AND (length(host) <= 255))),
    CONSTRAINT connections_password_env_check CHECK ((password_env ~ '^[A-Z_][A-Z0-9_]*$'::text)),
    CONSTRAINT connections_password_kept_check CHECK ((password_kept = ANY (ARRAY['keychain'::text, 'env'::text]))),
    CONSTRAINT connections_password_kept_check2 CHECK (((password_kept = 'env'::text) = (password_env IS NOT NULL))),
    CONSTRAINT connections_port_check CHECK (((port >= 1) AND (port <= 65535))),
    CONSTRAINT connections_socket_check CHECK ((length(socket) >= 1)),
    CONSTRAINT connections_tls_check CHECK ((tls = ANY (ARRAY['off'::text, 'required'::text, 'verified'::text]))),
    CONSTRAINT connections_user_name_check CHECK ((length(user_name) >= 1))
);


ALTER TABLE engine_mysql.connections OWNER TO engine_mysql_owner;

--
-- Name: TABLE connections; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.connections IS 'MySQL''s connection to a server (MySQL, Percona Server, RDS, Aurora, Cloud SQL): where it is and how this app signs in, never a secret; the rest of the connection is workspace.connections'' row with the same id';


--
-- Name: COLUMN connections.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.connections.id IS 'the connection: its workspace.connections row''s id, removed with it';


--
-- Name: COLUMN connections.host; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.connections.host IS 'the server''s host name or address; NULL with a socket';


--
-- Name: COLUMN connections.port; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.connections.port IS 'the server''s port; NULL with a socket';


--
-- Name: COLUMN connections.socket; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.connections.socket IS 'the server''s Unix socket, a path; NULL with a host and port';


--
-- Name: COLUMN connections.user_name; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.connections.user_name IS 'the account this app signs in as, the person''s choice, root included';


--
-- Name: COLUMN connections.password_kept; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.connections.password_kept IS 'where its password is kept: keychain (the operating system''s, entry schema-forge/<id>/password) or env (an environment variable serve starts with)';


--
-- Name: COLUMN connections.password_env; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.connections.password_env IS 'the environment variable that holds the password, exactly when it is kept in the environment';


--
-- Name: COLUMN connections.tls; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.connections.tls IS 'off; required: encrypted, the certificate not checked; verified: the certificate checked';


--
-- Name: COLUMN connections.ca_file; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.connections.ca_file IS 'the certificate authority bundle a verified connection is checked against, a path; NULL: the web''s roots';


--
-- Name: databases; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.databases (
    id uuid NOT NULL,
    design uuid NOT NULL,
    character_set text NOT NULL,
    "collation" text NOT NULL,
    encryption boolean,
    read_only boolean,
    flavor_options jsonb DEFAULT '{}'::jsonb NOT NULL,
    CONSTRAINT databases_flavor_options_check CHECK ((jsonb_typeof(flavor_options) = 'object'::text))
);


ALTER TABLE engine_mysql.databases OWNER TO engine_mysql_owner;

--
-- Name: TABLE databases; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.databases IS 'a database (a schema, in MySQL''s words) of the server: a namespace under its instance, with what MySQL says of it.';


--
-- Name: COLUMN databases.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.databases.id IS 'its cortex namespace';


--
-- Name: COLUMN databases.design; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.databases.design IS 'the design';


--
-- Name: COLUMN databases.character_set; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.databases.character_set IS 'its default character set (utf8mb4)';


--
-- Name: COLUMN databases."collation"; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.databases."collation" IS 'its default collation (utf8mb4_0900_ai_ci)';


--
-- Name: COLUMN databases.encryption; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.databases.encryption IS 'its default encryption (DEFAULT ENCRYPTION, 8.0.16 and later); NULL before';


--
-- Name: COLUMN databases.read_only; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.databases.read_only IS 'true when made read only (READ ONLY, 8.0.22 and later); NULL before';


--
-- Name: COLUMN databases.flavor_options; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.databases.flavor_options IS 'what only its flavor says of it, by the keys its flavor declares';


--
-- Name: events; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.events (
    id uuid NOT NULL,
    design uuid NOT NULL,
    execute_at text,
    interval_value text,
    interval_field text,
    starts text,
    ends text,
    on_completion text DEFAULT 'NOT PRESERVE'::text NOT NULL,
    status text DEFAULT 'ENABLE'::text NOT NULL,
    body text NOT NULL,
    definer text NOT NULL,
    time_zone text NOT NULL,
    sql_mode text NOT NULL,
    character_set_client text NOT NULL,
    collation_connection text NOT NULL,
    database_collation text NOT NULL,
    CONSTRAINT events_check CHECK (((execute_at IS NULL) <> (interval_value IS NULL))),
    CONSTRAINT events_on_completion_check CHECK ((on_completion = ANY (ARRAY['PRESERVE'::text, 'NOT PRESERVE'::text]))),
    CONSTRAINT events_status_check CHECK ((status = ANY (ARRAY['ENABLE'::text, 'DISABLE'::text, 'DISABLE ON SLAVE'::text, 'DISABLE ON REPLICA'::text])))
);


ALTER TABLE engine_mysql.events OWNER TO engine_mysql_owner;

--
-- Name: TABLE events; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.events IS 'a scheduled event: its schedule, what it does once it completes, its body as the server holds it, and the context it was made in.';


--
-- Name: COLUMN events.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.events.id IS 'its cortex object';


--
-- Name: COLUMN events.design; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.events.design IS 'the design';


--
-- Name: COLUMN events.execute_at; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.events.execute_at IS 'AT, for an event that runs once, as written; NULL for a recurring one';


--
-- Name: COLUMN events.interval_value; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.events.interval_value IS 'EVERY''s number, as written; NULL for one that runs once';


--
-- Name: COLUMN events.interval_field; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.events.interval_field IS 'EVERY''s unit (DAY, HOUR, MINUTE_SECOND)';


--
-- Name: COLUMN events.starts; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.events.starts IS 'STARTS, as written; NULL for none';


--
-- Name: COLUMN events.ends; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.events.ends IS 'ENDS, as written; NULL for none';


--
-- Name: COLUMN events.on_completion; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.events.on_completion IS 'ON COMPLETION';


--
-- Name: COLUMN events.status; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.events.status IS 'its status as written';


--
-- Name: COLUMN events.body; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.events.body IS 'its body, exactly as SHOW CREATE EVENT writes it';


--
-- Name: COLUMN events.definer; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.events.definer IS 'DEFINER, as written';


--
-- Name: COLUMN events.time_zone; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.events.time_zone IS 'the time zone it was made in';


--
-- Name: COLUMN events.sql_mode; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.events.sql_mode IS 'the SQL mode it was made under';


--
-- Name: COLUMN events.character_set_client; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.events.character_set_client IS 'the client character set it was made with';


--
-- Name: COLUMN events.collation_connection; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.events.collation_connection IS 'the connection collation it was made with';


--
-- Name: COLUMN events.database_collation; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.events.database_collation IS 'its database''s collation when it was made';


--
-- Name: group_replication_actions; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.group_replication_actions (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    instance uuid NOT NULL,
    name text NOT NULL,
    event text NOT NULL,
    enabled boolean NOT NULL,
    type text NOT NULL,
    priority smallint NOT NULL,
    error_handling text NOT NULL,
    CONSTRAINT group_replication_actions_error_handling_check CHECK ((error_handling = ANY (ARRAY['IGNORE'::text, 'CRITICAL'::text]))),
    CONSTRAINT group_replication_actions_event_check CHECK ((length(event) >= 1)),
    CONSTRAINT group_replication_actions_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT group_replication_actions_name_check CHECK ((length(name) >= 1)),
    CONSTRAINT group_replication_actions_priority_check CHECK (((priority >= 1) AND (priority <= 100))),
    CONSTRAINT group_replication_actions_type_check CHECK ((length(type) >= 1))
);


ALTER TABLE engine_mysql.group_replication_actions OWNER TO engine_mysql_owner;

--
-- Name: TABLE group_replication_actions; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.group_replication_actions IS 'an action the instance takes as a group replication member at an event, as mysql.replication_group_member_actions keeps it (8.0 and later)';


--
-- Name: COLUMN group_replication_actions.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.group_replication_actions.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN group_replication_actions.design; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.group_replication_actions.design IS 'the design';


--
-- Name: COLUMN group_replication_actions.instance; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.group_replication_actions.instance IS 'the member instance';


--
-- Name: COLUMN group_replication_actions.name; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.group_replication_actions.name IS 'the action, as the server names it (mysql_disable_super_read_only_if_primary)';


--
-- Name: COLUMN group_replication_actions.event; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.group_replication_actions.event IS 'the event it is taken at (AFTER_PRIMARY_ELECTION)';


--
-- Name: COLUMN group_replication_actions.enabled; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.group_replication_actions.enabled IS 'true when it is taken';


--
-- Name: COLUMN group_replication_actions.type; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.group_replication_actions.type IS 'its type as the server gives it (INTERNAL)';


--
-- Name: COLUMN group_replication_actions.priority; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.group_replication_actions.priority IS 'its order among the event''s actions, 1 to 100, the lower first';


--
-- Name: COLUMN group_replication_actions.error_handling; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.group_replication_actions.error_handling IS 'what a failure of it does: IGNORE, or CRITICAL (the member leaves the group)';


--
-- Name: histograms; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.histograms (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    "column" uuid NOT NULL,
    buckets integer NOT NULL,
    auto_update boolean,
    CONSTRAINT histograms_buckets_check CHECK (((buckets >= 1) AND (buckets <= 1024))),
    CONSTRAINT histograms_id_check CHECK ((uuid_extract_version(id) = 7))
);


ALTER TABLE engine_mysql.histograms OWNER TO engine_mysql_owner;

--
-- Name: TABLE histograms; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.histograms IS 'a column''s histogram as asked for (ANALYZE TABLE ... UPDATE HISTOGRAM ON column WITH n BUCKETS [AUTO UPDATE], 8.0 and later): the bucket count and how it is kept; its buckets are statistics of the data, never kept';


--
-- Name: COLUMN histograms.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.histograms.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN histograms.design; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.histograms.design IS 'the design';


--
-- Name: COLUMN histograms."column"; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.histograms."column" IS 'the column it is of';


--
-- Name: COLUMN histograms.buckets; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.histograms.buckets IS 'WITH n BUCKETS (the histogram''s number-of-buckets-specified)';


--
-- Name: COLUMN histograms.auto_update; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.histograms.auto_update IS 'AUTO UPDATE: true; MANUAL UPDATE: false (its auto-update, 8.4 and later); NULL before 8.4, which has neither';


--
-- Name: index_parts; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.index_parts (
    id uuid NOT NULL,
    design uuid NOT NULL,
    prefix_length integer NOT NULL,
    CONSTRAINT index_parts_prefix_length_check CHECK ((prefix_length >= 1))
);


ALTER TABLE engine_mysql.index_parts OWNER TO engine_mysql_owner;

--
-- Name: TABLE index_parts; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.index_parts IS 'what MySQL says of an index part beyond the cortex: the length of a prefix.';


--
-- Name: COLUMN index_parts.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.index_parts.id IS 'its cortex index part';


--
-- Name: COLUMN index_parts.design; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.index_parts.design IS 'the design';


--
-- Name: COLUMN index_parts.prefix_length; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.index_parts.prefix_length IS 'the length of the column''s prefix indexed (name(20)), in characters or bytes as MySQL counts it';


--
-- Name: indexes; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.indexes (
    id uuid NOT NULL,
    design uuid NOT NULL,
    kind text DEFAULT 'index'::text NOT NULL,
    parser text,
    key_block_size integer,
    invisible boolean DEFAULT false NOT NULL,
    engine_attribute text,
    secondary_engine_attribute text,
    flavor_options jsonb DEFAULT '{}'::jsonb NOT NULL,
    CONSTRAINT indexes_check CHECK (((parser IS NULL) OR (kind = 'fulltext'::text))),
    CONSTRAINT indexes_flavor_options_check CHECK ((jsonb_typeof(flavor_options) = 'object'::text)),
    CONSTRAINT indexes_key_block_size_check CHECK ((key_block_size > 0)),
    CONSTRAINT indexes_kind_check CHECK ((kind = ANY (ARRAY['index'::text, 'fulltext'::text, 'spatial'::text])))
);


ALTER TABLE engine_mysql.indexes OWNER TO engine_mysql_owner;

--
-- Name: TABLE indexes; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.indexes IS 'what MySQL says of an index beyond the cortex (its method, BTREE or HASH, and its uniqueness are the cortex''s).';


--
-- Name: COLUMN indexes.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.indexes.id IS 'its cortex index';


--
-- Name: COLUMN indexes.design; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.indexes.design IS 'the design';


--
-- Name: COLUMN indexes.kind; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.indexes.kind IS 'a plain index, a FULLTEXT or a SPATIAL one';


--
-- Name: COLUMN indexes.parser; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.indexes.parser IS 'a FULLTEXT index''s WITH PARSER (ngram); NULL for none';


--
-- Name: COLUMN indexes.key_block_size; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.indexes.key_block_size IS 'KEY_BLOCK_SIZE, where written';


--
-- Name: COLUMN indexes.invisible; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.indexes.invisible IS 'true when INVISIBLE (8.0 and later)';


--
-- Name: COLUMN indexes.engine_attribute; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.indexes.engine_attribute IS 'ENGINE_ATTRIBUTE, where written';


--
-- Name: COLUMN indexes.secondary_engine_attribute; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.indexes.secondary_engine_attribute IS 'SECONDARY_ENGINE_ATTRIBUTE, where written';


--
-- Name: COLUMN indexes.flavor_options; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.indexes.flavor_options IS 'what only its flavor says of it, by the keys its flavor declares';


--
-- Name: instances; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.instances (
    id uuid NOT NULL,
    design uuid NOT NULL,
    version text NOT NULL,
    character_set text NOT NULL,
    "collation" text NOT NULL,
    lower_case_table_names integer NOT NULL,
    sql_mode text NOT NULL,
    flavor_options jsonb DEFAULT '{}'::jsonb NOT NULL,
    CONSTRAINT instances_flavor_options_check CHECK ((jsonb_typeof(flavor_options) = 'object'::text)),
    CONSTRAINT instances_lower_case_table_names_check CHECK ((lower_case_table_names = ANY (ARRAY[0, 1, 2]))),
    CONSTRAINT instances_version_check CHECK ((length(version) >= 1))
);


ALTER TABLE engine_mysql.instances OWNER TO engine_mysql_owner;

--
-- Name: TABLE instances; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.instances IS 'the MySQL server a design is of: the top namespace, which holds the server''s own objects (accounts, roles, tablespaces, spatial reference systems, servers, resource groups, components, loadable functions, libraries'' server, dictionaries) and every database under it.';


--
-- Name: COLUMN instances.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.instances.id IS 'its cortex namespace';


--
-- Name: COLUMN instances.design; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.instances.design IS 'the design';


--
-- Name: COLUMN instances.version; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.instances.version IS 'the server''s full version as it gives it (8.0.46, 8.0.46-37 for Percona)';


--
-- Name: COLUMN instances.character_set; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.instances.character_set IS 'the server''s default character set (character_set_server)';


--
-- Name: COLUMN instances."collation"; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.instances."collation" IS 'the server''s default collation (collation_server)';


--
-- Name: COLUMN instances.lower_case_table_names; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.instances.lower_case_table_names IS 'how the server stores and compares names, fixed when it was made';


--
-- Name: COLUMN instances.sql_mode; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.instances.sql_mode IS 'the server''s default SQL mode';


--
-- Name: COLUMN instances.flavor_options; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.instances.flavor_options IS 'what only its flavor says of the server, by the keys its flavor declares';


--
-- Name: k_account_grants_at; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.k_account_grants_at (
    id uuid DEFAULT uuidv7() NOT NULL,
    subject uuid NOT NULL,
    build uuid NOT NULL,
    state text NOT NULL,
    written_by uuid NOT NULL,
    harvest uuid,
    passage uuid,
    superseded_by uuid,
    grantee text,
    on_object text,
    privilege text,
    grantable boolean,
    CONSTRAINT k_account_grants_at_check CHECK (((state <> 'documented'::text) OR (passage IS NOT NULL))),
    CONSTRAINT k_account_grants_at_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT k_account_grants_at_state_check CHECK ((state = ANY (ARRAY['proven'::text, 'documented'::text, 'contradicted'::text, 'absent'::text]))),
    CONSTRAINT k_account_grants_at_state_check2 CHECK (((state <> ALL (ARRAY['proven'::text, 'absent'::text])) OR (harvest IS NOT NULL))),
    CONSTRAINT k_account_grants_at_state_check3 CHECK (((state <> 'contradicted'::text) OR ((passage IS NOT NULL) AND (harvest IS NOT NULL)))),
    CONSTRAINT k_account_grants_at_state_check4 CHECK (((state = 'absent'::text) = (grantee IS NULL))),
    CONSTRAINT k_account_grants_at_state_check5 CHECK (((state <> 'absent'::text) OR (num_nonnulls(on_object, privilege, grantable) = 0))),
    CONSTRAINT k_account_grants_at_state_check6 CHECK (((state = 'absent'::text) OR (num_nonnulls(on_object, privilege, grantable) = 3))),
    CONSTRAINT k_account_grants_at_superseded_by_check CHECK ((superseded_by IS DISTINCT FROM id))
);


ALTER TABLE engine_mysql.k_account_grants_at OWNER TO engine_mysql_owner;

--
-- Name: TABLE k_account_grants_at; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.k_account_grants_at IS 'a grant a fresh server of one build holds for the accounts it ships, named grantee privilege ON object';


--
-- Name: COLUMN k_account_grants_at.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_account_grants_at.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN k_account_grants_at.subject; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_account_grants_at.subject IS 'the subject it is a fact of (knowledge.subjects)';


--
-- Name: COLUMN k_account_grants_at.build; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_account_grants_at.build IS 'the build it is a fact of';


--
-- Name: COLUMN k_account_grants_at.state; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_account_grants_at.state IS 'proven: the build''s own server said so; documented: only a document says so; contradicted: a document says otherwise, the server''s value kept here; absent: a complete harvest of the build does not list it';


--
-- Name: COLUMN k_account_grants_at.written_by; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_account_grants_at.written_by IS 'the refresher''s stage run that wrote it';


--
-- Name: COLUMN k_account_grants_at.harvest; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_account_grants_at.harvest IS 'the harvest that listed it, or, when absent, the complete harvest that did not';


--
-- Name: COLUMN k_account_grants_at.passage; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_account_grants_at.passage IS 'the passage that documents it, or contradicts the server';


--
-- Name: COLUMN k_account_grants_at.superseded_by; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_account_grants_at.superseded_by IS 'the newer row that replaces it; NULL for the fact in force';


--
-- Name: COLUMN k_account_grants_at.grantee; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_account_grants_at.grantee IS 'the account, as the build writes it (''mysql.sys''@''localhost'')';


--
-- Name: COLUMN k_account_grants_at.on_object; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_account_grants_at.on_object IS 'what it is granted on: *.*, a schema.*, or a schema.table';


--
-- Name: COLUMN k_account_grants_at.privilege; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_account_grants_at.privilege IS 'the privilege, as the build names it (SELECT, SYSTEM_USER)';


--
-- Name: COLUMN k_account_grants_at.grantable; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_account_grants_at.grantable IS 'true when held WITH GRANT OPTION';


--
-- Name: k_accounts_at; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.k_accounts_at (
    id uuid DEFAULT uuidv7() NOT NULL,
    subject uuid NOT NULL,
    build uuid NOT NULL,
    state text NOT NULL,
    written_by uuid NOT NULL,
    harvest uuid,
    passage uuid,
    superseded_by uuid,
    plugin text,
    locked boolean,
    CONSTRAINT k_accounts_at_check CHECK (((state <> 'documented'::text) OR (passage IS NOT NULL))),
    CONSTRAINT k_accounts_at_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT k_accounts_at_state_check CHECK ((state = ANY (ARRAY['proven'::text, 'documented'::text, 'contradicted'::text, 'absent'::text]))),
    CONSTRAINT k_accounts_at_state_check2 CHECK (((state <> ALL (ARRAY['proven'::text, 'absent'::text])) OR (harvest IS NOT NULL))),
    CONSTRAINT k_accounts_at_state_check3 CHECK (((state <> 'contradicted'::text) OR ((passage IS NOT NULL) AND (harvest IS NOT NULL)))),
    CONSTRAINT k_accounts_at_state_check4 CHECK (((state = 'absent'::text) = (plugin IS NULL))),
    CONSTRAINT k_accounts_at_superseded_by_check CHECK ((superseded_by IS DISTINCT FROM id))
);


ALTER TABLE engine_mysql.k_accounts_at OWNER TO engine_mysql_owner;

--
-- Name: TABLE k_accounts_at; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.k_accounts_at IS 'an account a fresh server of one build ships with, with its plugin and whether it is locked';


--
-- Name: COLUMN k_accounts_at.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_accounts_at.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN k_accounts_at.subject; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_accounts_at.subject IS 'the subject it is a fact of (knowledge.subjects)';


--
-- Name: COLUMN k_accounts_at.build; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_accounts_at.build IS 'the build it is a fact of';


--
-- Name: COLUMN k_accounts_at.state; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_accounts_at.state IS 'proven: the build''s own server said so; documented: only a document says so; contradicted: a document says otherwise, the server''s value kept here; absent: a complete harvest of the build does not list it';


--
-- Name: COLUMN k_accounts_at.written_by; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_accounts_at.written_by IS 'the refresher''s stage run that wrote it';


--
-- Name: COLUMN k_accounts_at.harvest; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_accounts_at.harvest IS 'the harvest that listed it, or, when absent, the complete harvest that did not';


--
-- Name: COLUMN k_accounts_at.passage; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_accounts_at.passage IS 'the passage that documents it, or contradicts the server';


--
-- Name: COLUMN k_accounts_at.superseded_by; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_accounts_at.superseded_by IS 'the newer row that replaces it; NULL for the fact in force';


--
-- Name: COLUMN k_accounts_at.plugin; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_accounts_at.plugin IS 'its authentication plugin on a fresh server of the build';


--
-- Name: COLUMN k_accounts_at.locked; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_accounts_at.locked IS 'true when it is locked on a fresh server';


--
-- Name: k_builtin_routines_at; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.k_builtin_routines_at (
    id uuid DEFAULT uuidv7() NOT NULL,
    subject uuid NOT NULL,
    build uuid NOT NULL,
    state text NOT NULL,
    written_by uuid NOT NULL,
    harvest uuid,
    passage uuid,
    superseded_by uuid,
    routine_type text,
    returns text,
    security text,
    definer text,
    data_access text,
    deterministic boolean,
    CONSTRAINT k_builtin_routines_at_check CHECK (((state <> 'documented'::text) OR (passage IS NOT NULL))),
    CONSTRAINT k_builtin_routines_at_data_access_check CHECK ((data_access = ANY (ARRAY['CONTAINS SQL'::text, 'NO SQL'::text, 'READS SQL DATA'::text, 'MODIFIES SQL DATA'::text]))),
    CONSTRAINT k_builtin_routines_at_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT k_builtin_routines_at_routine_type_check CHECK ((routine_type = ANY (ARRAY['PROCEDURE'::text, 'FUNCTION'::text]))),
    CONSTRAINT k_builtin_routines_at_security_check CHECK ((security = ANY (ARRAY['DEFINER'::text, 'INVOKER'::text]))),
    CONSTRAINT k_builtin_routines_at_state_check CHECK ((state = ANY (ARRAY['proven'::text, 'documented'::text, 'contradicted'::text, 'absent'::text]))),
    CONSTRAINT k_builtin_routines_at_state_check2 CHECK (((state <> ALL (ARRAY['proven'::text, 'absent'::text])) OR (harvest IS NOT NULL))),
    CONSTRAINT k_builtin_routines_at_state_check3 CHECK (((state <> 'contradicted'::text) OR ((passage IS NOT NULL) AND (harvest IS NOT NULL)))),
    CONSTRAINT k_builtin_routines_at_state_check4 CHECK (((state = 'absent'::text) = (routine_type IS NULL))),
    CONSTRAINT k_builtin_routines_at_state_check5 CHECK (((state <> 'absent'::text) OR (num_nonnulls(returns, security, definer, data_access, deterministic) = 0))),
    CONSTRAINT k_builtin_routines_at_superseded_by_check CHECK ((superseded_by IS DISTINCT FROM id))
);


ALTER TABLE engine_mysql.k_builtin_routines_at OWNER TO engine_mysql_owner;

--
-- Name: TABLE k_builtin_routines_at; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.k_builtin_routines_at IS 'a procedure or function a fresh server of one build ships in sys or mysql, named schema.routine';


--
-- Name: COLUMN k_builtin_routines_at.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_builtin_routines_at.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN k_builtin_routines_at.subject; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_builtin_routines_at.subject IS 'the subject it is a fact of (knowledge.subjects)';


--
-- Name: COLUMN k_builtin_routines_at.build; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_builtin_routines_at.build IS 'the build it is a fact of';


--
-- Name: COLUMN k_builtin_routines_at.state; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_builtin_routines_at.state IS 'proven: the build''s own server said so; documented: only a document says so; contradicted: a document says otherwise, the server''s value kept here; absent: a complete harvest of the build does not list it';


--
-- Name: COLUMN k_builtin_routines_at.written_by; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_builtin_routines_at.written_by IS 'the refresher''s stage run that wrote it';


--
-- Name: COLUMN k_builtin_routines_at.harvest; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_builtin_routines_at.harvest IS 'the harvest that listed it, or, when absent, the complete harvest that did not';


--
-- Name: COLUMN k_builtin_routines_at.passage; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_builtin_routines_at.passage IS 'the passage that documents it, or contradicts the server';


--
-- Name: COLUMN k_builtin_routines_at.superseded_by; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_builtin_routines_at.superseded_by IS 'the newer row that replaces it; NULL for the fact in force';


--
-- Name: COLUMN k_builtin_routines_at.routine_type; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_builtin_routines_at.routine_type IS 'PROCEDURE or FUNCTION';


--
-- Name: COLUMN k_builtin_routines_at.returns; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_builtin_routines_at.returns IS 'a function''s return type as the build gives it (DTD_IDENTIFIER); NULL for a procedure';


--
-- Name: COLUMN k_builtin_routines_at.security; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_builtin_routines_at.security IS 'SQL SECURITY: DEFINER or INVOKER';


--
-- Name: COLUMN k_builtin_routines_at.definer; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_builtin_routines_at.definer IS 'its DEFINER as the build ships it (mysql.sys@localhost)';


--
-- Name: COLUMN k_builtin_routines_at.data_access; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_builtin_routines_at.data_access IS 'its SQL data access as declared: CONTAINS SQL, NO SQL, READS SQL DATA or MODIFIES SQL DATA';


--
-- Name: COLUMN k_builtin_routines_at.deterministic; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_builtin_routines_at.deterministic IS 'true when declared DETERMINISTIC';


--
-- Name: k_catalog_columns_at; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.k_catalog_columns_at (
    id uuid DEFAULT uuidv7() NOT NULL,
    subject uuid NOT NULL,
    build uuid NOT NULL,
    state text NOT NULL,
    written_by uuid NOT NULL,
    harvest uuid,
    passage uuid,
    superseded_by uuid,
    column_type text,
    "position" integer,
    CONSTRAINT k_catalog_columns_at_check CHECK (((state <> 'documented'::text) OR (passage IS NOT NULL))),
    CONSTRAINT k_catalog_columns_at_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT k_catalog_columns_at_position_check CHECK (("position" >= 1)),
    CONSTRAINT k_catalog_columns_at_state_check CHECK ((state = ANY (ARRAY['proven'::text, 'documented'::text, 'contradicted'::text, 'absent'::text]))),
    CONSTRAINT k_catalog_columns_at_state_check2 CHECK (((state <> ALL (ARRAY['proven'::text, 'absent'::text])) OR (harvest IS NOT NULL))),
    CONSTRAINT k_catalog_columns_at_state_check3 CHECK (((state <> 'contradicted'::text) OR ((passage IS NOT NULL) AND (harvest IS NOT NULL)))),
    CONSTRAINT k_catalog_columns_at_state_check4 CHECK (((state = 'absent'::text) = (column_type IS NULL))),
    CONSTRAINT k_catalog_columns_at_superseded_by_check CHECK ((superseded_by IS DISTINCT FROM id))
);


ALTER TABLE engine_mysql.k_catalog_columns_at OWNER TO engine_mysql_owner;

--
-- Name: TABLE k_catalog_columns_at; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.k_catalog_columns_at IS 'a column of the server''s own catalog as of one build, so a reader asks each version only what it has';


--
-- Name: COLUMN k_catalog_columns_at.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_catalog_columns_at.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN k_catalog_columns_at.subject; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_catalog_columns_at.subject IS 'the subject it is a fact of (knowledge.subjects)';


--
-- Name: COLUMN k_catalog_columns_at.build; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_catalog_columns_at.build IS 'the build it is a fact of';


--
-- Name: COLUMN k_catalog_columns_at.state; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_catalog_columns_at.state IS 'proven: the build''s own server said so; documented: only a document says so; contradicted: a document says otherwise, the server''s value kept here; absent: a complete harvest of the build does not list it';


--
-- Name: COLUMN k_catalog_columns_at.written_by; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_catalog_columns_at.written_by IS 'the refresher''s stage run that wrote it';


--
-- Name: COLUMN k_catalog_columns_at.harvest; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_catalog_columns_at.harvest IS 'the harvest that listed it, or, when absent, the complete harvest that did not';


--
-- Name: COLUMN k_catalog_columns_at.passage; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_catalog_columns_at.passage IS 'the passage that documents it, or contradicts the server';


--
-- Name: COLUMN k_catalog_columns_at.superseded_by; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_catalog_columns_at.superseded_by IS 'the newer row that replaces it; NULL for the fact in force';


--
-- Name: COLUMN k_catalog_columns_at.column_type; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_catalog_columns_at.column_type IS 'its type as INFORMATION_SCHEMA.COLUMNS gives it on the build';


--
-- Name: COLUMN k_catalog_columns_at."position"; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_catalog_columns_at."position" IS 'its place in its table on the build';


--
-- Name: k_charsets_at; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.k_charsets_at (
    id uuid DEFAULT uuidv7() NOT NULL,
    subject uuid NOT NULL,
    build uuid NOT NULL,
    state text NOT NULL,
    written_by uuid NOT NULL,
    harvest uuid,
    passage uuid,
    superseded_by uuid,
    default_collation text,
    description text,
    max_bytes integer,
    CONSTRAINT k_charsets_at_check CHECK (((state <> 'documented'::text) OR (passage IS NOT NULL))),
    CONSTRAINT k_charsets_at_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT k_charsets_at_max_bytes_check CHECK ((max_bytes >= 1)),
    CONSTRAINT k_charsets_at_state_check CHECK ((state = ANY (ARRAY['proven'::text, 'documented'::text, 'contradicted'::text, 'absent'::text]))),
    CONSTRAINT k_charsets_at_state_check2 CHECK (((state <> ALL (ARRAY['proven'::text, 'absent'::text])) OR (harvest IS NOT NULL))),
    CONSTRAINT k_charsets_at_state_check3 CHECK (((state <> 'contradicted'::text) OR ((passage IS NOT NULL) AND (harvest IS NOT NULL)))),
    CONSTRAINT k_charsets_at_state_check4 CHECK (((state = 'absent'::text) = (default_collation IS NULL))),
    CONSTRAINT k_charsets_at_superseded_by_check CHECK ((superseded_by IS DISTINCT FROM id))
);


ALTER TABLE engine_mysql.k_charsets_at OWNER TO engine_mysql_owner;

--
-- Name: TABLE k_charsets_at; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.k_charsets_at IS 'a character set as of one build, as INFORMATION_SCHEMA.CHARACTER_SETS lists it';


--
-- Name: COLUMN k_charsets_at.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_charsets_at.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN k_charsets_at.subject; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_charsets_at.subject IS 'the subject it is a fact of (knowledge.subjects)';


--
-- Name: COLUMN k_charsets_at.build; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_charsets_at.build IS 'the build it is a fact of';


--
-- Name: COLUMN k_charsets_at.state; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_charsets_at.state IS 'proven: the build''s own server said so; documented: only a document says so; contradicted: a document says otherwise, the server''s value kept here; absent: a complete harvest of the build does not list it';


--
-- Name: COLUMN k_charsets_at.written_by; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_charsets_at.written_by IS 'the refresher''s stage run that wrote it';


--
-- Name: COLUMN k_charsets_at.harvest; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_charsets_at.harvest IS 'the harvest that listed it, or, when absent, the complete harvest that did not';


--
-- Name: COLUMN k_charsets_at.passage; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_charsets_at.passage IS 'the passage that documents it, or contradicts the server';


--
-- Name: COLUMN k_charsets_at.superseded_by; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_charsets_at.superseded_by IS 'the newer row that replaces it; NULL for the fact in force';


--
-- Name: COLUMN k_charsets_at.default_collation; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_charsets_at.default_collation IS 'its default collation on the build';


--
-- Name: COLUMN k_charsets_at.description; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_charsets_at.description IS 'its description, as the server gives it';


--
-- Name: COLUMN k_charsets_at.max_bytes; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_charsets_at.max_bytes IS 'the most bytes one character takes (MAXLEN)';


--
-- Name: k_collations_at; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.k_collations_at (
    id uuid DEFAULT uuidv7() NOT NULL,
    subject uuid NOT NULL,
    build uuid NOT NULL,
    state text NOT NULL,
    written_by uuid NOT NULL,
    harvest uuid,
    passage uuid,
    superseded_by uuid,
    charset text,
    collation_id integer,
    is_default boolean,
    is_compiled boolean,
    sort_length integer,
    pad_attribute text,
    CONSTRAINT k_collations_at_check CHECK (((state <> 'documented'::text) OR (passage IS NOT NULL))),
    CONSTRAINT k_collations_at_collation_id_check CHECK ((collation_id >= 0)),
    CONSTRAINT k_collations_at_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT k_collations_at_pad_attribute_check CHECK ((pad_attribute = ANY (ARRAY['PAD SPACE'::text, 'NO PAD'::text]))),
    CONSTRAINT k_collations_at_sort_length_check CHECK ((sort_length >= 0)),
    CONSTRAINT k_collations_at_state_check CHECK ((state = ANY (ARRAY['proven'::text, 'documented'::text, 'contradicted'::text, 'absent'::text]))),
    CONSTRAINT k_collations_at_state_check2 CHECK (((state <> ALL (ARRAY['proven'::text, 'absent'::text])) OR (harvest IS NOT NULL))),
    CONSTRAINT k_collations_at_state_check3 CHECK (((state <> 'contradicted'::text) OR ((passage IS NOT NULL) AND (harvest IS NOT NULL)))),
    CONSTRAINT k_collations_at_state_check4 CHECK (((state = 'absent'::text) = (charset IS NULL))),
    CONSTRAINT k_collations_at_superseded_by_check CHECK ((superseded_by IS DISTINCT FROM id))
);


ALTER TABLE engine_mysql.k_collations_at OWNER TO engine_mysql_owner;

--
-- Name: TABLE k_collations_at; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.k_collations_at IS 'a collation as of one build, as INFORMATION_SCHEMA.COLLATIONS lists it';


--
-- Name: COLUMN k_collations_at.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_collations_at.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN k_collations_at.subject; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_collations_at.subject IS 'the subject it is a fact of (knowledge.subjects)';


--
-- Name: COLUMN k_collations_at.build; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_collations_at.build IS 'the build it is a fact of';


--
-- Name: COLUMN k_collations_at.state; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_collations_at.state IS 'proven: the build''s own server said so; documented: only a document says so; contradicted: a document says otherwise, the server''s value kept here; absent: a complete harvest of the build does not list it';


--
-- Name: COLUMN k_collations_at.written_by; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_collations_at.written_by IS 'the refresher''s stage run that wrote it';


--
-- Name: COLUMN k_collations_at.harvest; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_collations_at.harvest IS 'the harvest that listed it, or, when absent, the complete harvest that did not';


--
-- Name: COLUMN k_collations_at.passage; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_collations_at.passage IS 'the passage that documents it, or contradicts the server';


--
-- Name: COLUMN k_collations_at.superseded_by; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_collations_at.superseded_by IS 'the newer row that replaces it; NULL for the fact in force';


--
-- Name: COLUMN k_collations_at.charset; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_collations_at.charset IS 'the character set it belongs to';


--
-- Name: COLUMN k_collations_at.collation_id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_collations_at.collation_id IS 'its number on the build (ID)';


--
-- Name: COLUMN k_collations_at.is_default; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_collations_at.is_default IS 'true when it is its character set''s default on the build';


--
-- Name: COLUMN k_collations_at.is_compiled; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_collations_at.is_compiled IS 'true when compiled into the server';


--
-- Name: COLUMN k_collations_at.sort_length; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_collations_at.sort_length IS 'its SORTLEN';


--
-- Name: COLUMN k_collations_at.pad_attribute; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_collations_at.pad_attribute IS 'PAD SPACE or NO PAD (8.0 and later); NULL on 5.7, which does not list it';


--
-- Name: k_components_at; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.k_components_at (
    id uuid DEFAULT uuidv7() NOT NULL,
    subject uuid NOT NULL,
    build uuid NOT NULL,
    state text NOT NULL,
    written_by uuid NOT NULL,
    harvest uuid,
    passage uuid,
    superseded_by uuid,
    installed boolean,
    CONSTRAINT k_components_at_check CHECK (((state <> 'documented'::text) OR (passage IS NOT NULL))),
    CONSTRAINT k_components_at_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT k_components_at_state_check CHECK ((state = ANY (ARRAY['proven'::text, 'documented'::text, 'contradicted'::text, 'absent'::text]))),
    CONSTRAINT k_components_at_state_check2 CHECK (((state <> ALL (ARRAY['proven'::text, 'absent'::text])) OR (harvest IS NOT NULL))),
    CONSTRAINT k_components_at_state_check3 CHECK (((state <> 'contradicted'::text) OR ((passage IS NOT NULL) AND (harvest IS NOT NULL)))),
    CONSTRAINT k_components_at_state_check4 CHECK (((state = 'absent'::text) = (installed IS NULL))),
    CONSTRAINT k_components_at_superseded_by_check CHECK ((superseded_by IS DISTINCT FROM id))
);


ALTER TABLE engine_mysql.k_components_at OWNER TO engine_mysql_owner;

--
-- Name: TABLE k_components_at; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.k_components_at IS 'a server component as of one build (8.0 and later), as mysql.component lists it on a fresh server';


--
-- Name: COLUMN k_components_at.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_components_at.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN k_components_at.subject; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_components_at.subject IS 'the subject it is a fact of (knowledge.subjects)';


--
-- Name: COLUMN k_components_at.build; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_components_at.build IS 'the build it is a fact of';


--
-- Name: COLUMN k_components_at.state; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_components_at.state IS 'proven: the build''s own server said so; documented: only a document says so; contradicted: a document says otherwise, the server''s value kept here; absent: a complete harvest of the build does not list it';


--
-- Name: COLUMN k_components_at.written_by; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_components_at.written_by IS 'the refresher''s stage run that wrote it';


--
-- Name: COLUMN k_components_at.harvest; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_components_at.harvest IS 'the harvest that listed it, or, when absent, the complete harvest that did not';


--
-- Name: COLUMN k_components_at.passage; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_components_at.passage IS 'the passage that documents it, or contradicts the server';


--
-- Name: COLUMN k_components_at.superseded_by; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_components_at.superseded_by IS 'the newer row that replaces it; NULL for the fact in force';


--
-- Name: COLUMN k_components_at.installed; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_components_at.installed IS 'true when a fresh server of the build has it installed (in mysql.component); false when it ships but is not installed';


--
-- Name: k_costs_at; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.k_costs_at (
    id uuid DEFAULT uuidv7() NOT NULL,
    subject uuid NOT NULL,
    build uuid NOT NULL,
    state text NOT NULL,
    written_by uuid NOT NULL,
    harvest uuid,
    passage uuid,
    superseded_by uuid,
    applies_to text,
    engine_name text,
    device_type integer,
    cost_value text,
    default_value text,
    comment text,
    CONSTRAINT k_costs_at_applies_to_check CHECK ((applies_to = ANY (ARRAY['server'::text, 'engine'::text]))),
    CONSTRAINT k_costs_at_applies_to_check2 CHECK (((applies_to = 'engine'::text) = ((engine_name IS NOT NULL) AND (device_type IS NOT NULL)))),
    CONSTRAINT k_costs_at_check CHECK (((state <> 'documented'::text) OR (passage IS NOT NULL))),
    CONSTRAINT k_costs_at_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT k_costs_at_state_check CHECK ((state = ANY (ARRAY['proven'::text, 'documented'::text, 'contradicted'::text, 'absent'::text]))),
    CONSTRAINT k_costs_at_state_check2 CHECK (((state <> ALL (ARRAY['proven'::text, 'absent'::text])) OR (harvest IS NOT NULL))),
    CONSTRAINT k_costs_at_state_check3 CHECK (((state <> 'contradicted'::text) OR ((passage IS NOT NULL) AND (harvest IS NOT NULL)))),
    CONSTRAINT k_costs_at_state_check4 CHECK (((state = 'absent'::text) = (applies_to IS NULL))),
    CONSTRAINT k_costs_at_state_check5 CHECK (((state <> 'absent'::text) OR (num_nonnulls(engine_name, device_type, cost_value, default_value, comment) = 0))),
    CONSTRAINT k_costs_at_superseded_by_check CHECK ((superseded_by IS DISTINCT FROM id))
);


ALTER TABLE engine_mysql.k_costs_at OWNER TO engine_mysql_owner;

--
-- Name: TABLE k_costs_at; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.k_costs_at IS 'an optimizer cost constant as of one build (mysql.server_cost, mysql.engine_cost), with its value on a fresh server and its default';


--
-- Name: COLUMN k_costs_at.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_costs_at.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN k_costs_at.subject; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_costs_at.subject IS 'the subject it is a fact of (knowledge.subjects)';


--
-- Name: COLUMN k_costs_at.build; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_costs_at.build IS 'the build it is a fact of';


--
-- Name: COLUMN k_costs_at.state; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_costs_at.state IS 'proven: the build''s own server said so; documented: only a document says so; contradicted: a document says otherwise, the server''s value kept here; absent: a complete harvest of the build does not list it';


--
-- Name: COLUMN k_costs_at.written_by; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_costs_at.written_by IS 'the refresher''s stage run that wrote it';


--
-- Name: COLUMN k_costs_at.harvest; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_costs_at.harvest IS 'the harvest that listed it, or, when absent, the complete harvest that did not';


--
-- Name: COLUMN k_costs_at.passage; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_costs_at.passage IS 'the passage that documents it, or contradicts the server';


--
-- Name: COLUMN k_costs_at.superseded_by; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_costs_at.superseded_by IS 'the newer row that replaces it; NULL for the fact in force';


--
-- Name: COLUMN k_costs_at.applies_to; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_costs_at.applies_to IS 'server (mysql.server_cost) or engine (mysql.engine_cost); the subject is its cost_name';


--
-- Name: COLUMN k_costs_at.engine_name; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_costs_at.engine_name IS 'an engine cost''s engine_name (default for every engine); NULL for a server cost';


--
-- Name: COLUMN k_costs_at.device_type; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_costs_at.device_type IS 'an engine cost''s device_type; NULL for a server cost';


--
-- Name: COLUMN k_costs_at.cost_value; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_costs_at.cost_value IS 'cost_value on a fresh server, as it prints; NULL where the build uses its default';


--
-- Name: COLUMN k_costs_at.default_value; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_costs_at.default_value IS 'default_value as it prints (8.0 and later); NULL where the build does not show it';


--
-- Name: COLUMN k_costs_at.comment; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_costs_at.comment IS 'its comment on a fresh server; NULL where none';


--
-- Name: k_errors_at; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.k_errors_at (
    id uuid DEFAULT uuidv7() NOT NULL,
    subject uuid NOT NULL,
    build uuid NOT NULL,
    state text NOT NULL,
    written_by uuid NOT NULL,
    harvest uuid,
    passage uuid,
    superseded_by uuid,
    errno integer,
    sqlstate text,
    message text,
    CONSTRAINT k_errors_at_check CHECK (((state <> 'documented'::text) OR (passage IS NOT NULL))),
    CONSTRAINT k_errors_at_errno_check CHECK ((errno >= 1)),
    CONSTRAINT k_errors_at_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT k_errors_at_message_check CHECK ((length(message) >= 1)),
    CONSTRAINT k_errors_at_sqlstate_check CHECK ((sqlstate ~ '^[0-9A-Z]{5}$'::text)),
    CONSTRAINT k_errors_at_state_check CHECK ((state = ANY (ARRAY['proven'::text, 'documented'::text, 'contradicted'::text, 'absent'::text]))),
    CONSTRAINT k_errors_at_state_check2 CHECK (((state <> ALL (ARRAY['proven'::text, 'absent'::text])) OR (harvest IS NOT NULL))),
    CONSTRAINT k_errors_at_state_check3 CHECK (((state <> 'contradicted'::text) OR ((passage IS NOT NULL) AND (harvest IS NOT NULL)))),
    CONSTRAINT k_errors_at_state_check4 CHECK (((state = 'absent'::text) = (errno IS NULL))),
    CONSTRAINT k_errors_at_superseded_by_check CHECK ((superseded_by IS DISTINCT FROM id))
);


ALTER TABLE engine_mysql.k_errors_at OWNER TO engine_mysql_owner;

--
-- Name: TABLE k_errors_at; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.k_errors_at IS 'a server error as of one build: its number, SQLSTATE and message as the server words it';


--
-- Name: COLUMN k_errors_at.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_errors_at.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN k_errors_at.subject; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_errors_at.subject IS 'the subject it is a fact of (knowledge.subjects)';


--
-- Name: COLUMN k_errors_at.build; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_errors_at.build IS 'the build it is a fact of';


--
-- Name: COLUMN k_errors_at.state; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_errors_at.state IS 'proven: the build''s own server said so; documented: only a document says so; contradicted: a document says otherwise, the server''s value kept here; absent: a complete harvest of the build does not list it';


--
-- Name: COLUMN k_errors_at.written_by; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_errors_at.written_by IS 'the refresher''s stage run that wrote it';


--
-- Name: COLUMN k_errors_at.harvest; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_errors_at.harvest IS 'the harvest that listed it, or, when absent, the complete harvest that did not';


--
-- Name: COLUMN k_errors_at.passage; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_errors_at.passage IS 'the passage that documents it, or contradicts the server';


--
-- Name: COLUMN k_errors_at.superseded_by; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_errors_at.superseded_by IS 'the newer row that replaces it; NULL for the fact in force';


--
-- Name: COLUMN k_errors_at.errno; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_errors_at.errno IS 'its number';


--
-- Name: COLUMN k_errors_at.sqlstate; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_errors_at.sqlstate IS 'its SQLSTATE';


--
-- Name: COLUMN k_errors_at.message; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_errors_at.message IS 'its message as the build words it, its placeholders as the source writes them';


--
-- Name: k_functions_at; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.k_functions_at (
    id uuid DEFAULT uuidv7() NOT NULL,
    subject uuid NOT NULL,
    build uuid NOT NULL,
    state text NOT NULL,
    written_by uuid NOT NULL,
    harvest uuid,
    passage uuid,
    superseded_by uuid,
    deprecated boolean,
    probe_run uuid,
    CONSTRAINT k_functions_at_check CHECK (((state <> 'documented'::text) OR (passage IS NOT NULL))),
    CONSTRAINT k_functions_at_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT k_functions_at_state_check CHECK ((state = ANY (ARRAY['proven'::text, 'documented'::text, 'contradicted'::text, 'absent'::text]))),
    CONSTRAINT k_functions_at_state_check2 CHECK (((state <> ALL (ARRAY['proven'::text, 'absent'::text])) OR (num_nonnulls(harvest, probe_run) >= 1))),
    CONSTRAINT k_functions_at_state_check3 CHECK (((state <> 'contradicted'::text) OR ((passage IS NOT NULL) AND (num_nonnulls(harvest, probe_run) >= 1)))),
    CONSTRAINT k_functions_at_state_check4 CHECK (((state <> 'absent'::text) OR (deprecated IS NULL))),
    CONSTRAINT k_functions_at_superseded_by_check CHECK ((superseded_by IS DISTINCT FROM id))
);


ALTER TABLE engine_mysql.k_functions_at OWNER TO engine_mysql_owner;

--
-- Name: TABLE k_functions_at; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.k_functions_at IS 'a function as of one build: there or not, deprecated or not';


--
-- Name: COLUMN k_functions_at.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_functions_at.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN k_functions_at.subject; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_functions_at.subject IS 'the subject it is a fact of (knowledge.subjects)';


--
-- Name: COLUMN k_functions_at.build; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_functions_at.build IS 'the build it is a fact of';


--
-- Name: COLUMN k_functions_at.state; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_functions_at.state IS 'proven: the build''s own server said so; documented: only a document says so; contradicted: a document says otherwise, the server''s value kept here; absent: a complete harvest of the build does not list it';


--
-- Name: COLUMN k_functions_at.written_by; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_functions_at.written_by IS 'the refresher''s stage run that wrote it';


--
-- Name: COLUMN k_functions_at.harvest; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_functions_at.harvest IS 'the harvest that listed it, or, when absent, the complete harvest that did not';


--
-- Name: COLUMN k_functions_at.passage; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_functions_at.passage IS 'the passage that documents it, or contradicts the server';


--
-- Name: COLUMN k_functions_at.superseded_by; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_functions_at.superseded_by IS 'the newer row that replaces it; NULL for the fact in force';


--
-- Name: COLUMN k_functions_at.deprecated; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_functions_at.deprecated IS 'true when the build warns it is deprecated; NULL where nothing says';


--
-- Name: COLUMN k_functions_at.probe_run; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_functions_at.probe_run IS 'the probe run that called it: refused means the build does not have it';


--
-- Name: k_help_topics_at; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.k_help_topics_at (
    id uuid DEFAULT uuidv7() NOT NULL,
    subject uuid NOT NULL,
    build uuid NOT NULL,
    state text NOT NULL,
    written_by uuid NOT NULL,
    harvest uuid,
    passage uuid,
    superseded_by uuid,
    category text,
    parent_category text,
    description text,
    example text,
    url text,
    keywords text[],
    CONSTRAINT k_help_topics_at_check CHECK (((state <> 'documented'::text) OR (passage IS NOT NULL))),
    CONSTRAINT k_help_topics_at_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT k_help_topics_at_state_check CHECK ((state = ANY (ARRAY['proven'::text, 'documented'::text, 'contradicted'::text, 'absent'::text]))),
    CONSTRAINT k_help_topics_at_state_check2 CHECK (((state <> ALL (ARRAY['proven'::text, 'absent'::text])) OR (harvest IS NOT NULL))),
    CONSTRAINT k_help_topics_at_state_check3 CHECK (((state <> 'contradicted'::text) OR ((passage IS NOT NULL) AND (harvest IS NOT NULL)))),
    CONSTRAINT k_help_topics_at_state_check4 CHECK (((state = 'absent'::text) = (category IS NULL))),
    CONSTRAINT k_help_topics_at_state_check5 CHECK (((state <> 'absent'::text) OR (num_nonnulls(parent_category, description, example, url, keywords) = 0))),
    CONSTRAINT k_help_topics_at_superseded_by_check CHECK ((superseded_by IS DISTINCT FROM id))
);


ALTER TABLE engine_mysql.k_help_topics_at OWNER TO engine_mysql_owner;

--
-- Name: TABLE k_help_topics_at; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.k_help_topics_at IS 'a topic of the server''s own help as of one build: its category, text, example, manual page and keywords, exactly as the build ships them';


--
-- Name: COLUMN k_help_topics_at.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_help_topics_at.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN k_help_topics_at.subject; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_help_topics_at.subject IS 'the subject it is a fact of (knowledge.subjects)';


--
-- Name: COLUMN k_help_topics_at.build; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_help_topics_at.build IS 'the build it is a fact of';


--
-- Name: COLUMN k_help_topics_at.state; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_help_topics_at.state IS 'proven: the build''s own server said so; documented: only a document says so; contradicted: a document says otherwise, the server''s value kept here; absent: a complete harvest of the build does not list it';


--
-- Name: COLUMN k_help_topics_at.written_by; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_help_topics_at.written_by IS 'the refresher''s stage run that wrote it';


--
-- Name: COLUMN k_help_topics_at.harvest; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_help_topics_at.harvest IS 'the harvest that listed it, or, when absent, the complete harvest that did not';


--
-- Name: COLUMN k_help_topics_at.passage; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_help_topics_at.passage IS 'the passage that documents it, or contradicts the server';


--
-- Name: COLUMN k_help_topics_at.superseded_by; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_help_topics_at.superseded_by IS 'the newer row that replaces it; NULL for the fact in force';


--
-- Name: COLUMN k_help_topics_at.category; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_help_topics_at.category IS 'its help category, as the build names it (mysql.help_category.name)';


--
-- Name: COLUMN k_help_topics_at.parent_category; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_help_topics_at.parent_category IS 'its category''s parent category; NULL at the top';


--
-- Name: COLUMN k_help_topics_at.description; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_help_topics_at.description IS 'its text, its syntax and what it does, exactly as the build ships it';


--
-- Name: COLUMN k_help_topics_at.example; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_help_topics_at.example IS 'its example, exactly as the build ships it; empty where it has none';


--
-- Name: COLUMN k_help_topics_at.url; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_help_topics_at.url IS 'the manual page it points to, as the build gives it';


--
-- Name: COLUMN k_help_topics_at.keywords; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_help_topics_at.keywords IS 'the help keywords that find it (mysql.help_relation), sorted';


--
-- Name: k_innodb_metrics_at; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.k_innodb_metrics_at (
    id uuid DEFAULT uuidv7() NOT NULL,
    subject uuid NOT NULL,
    build uuid NOT NULL,
    state text NOT NULL,
    written_by uuid NOT NULL,
    harvest uuid,
    passage uuid,
    superseded_by uuid,
    subsystem text,
    metric_type text,
    description text,
    enabled boolean,
    CONSTRAINT k_innodb_metrics_at_check CHECK (((state <> 'documented'::text) OR (passage IS NOT NULL))),
    CONSTRAINT k_innodb_metrics_at_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT k_innodb_metrics_at_state_check CHECK ((state = ANY (ARRAY['proven'::text, 'documented'::text, 'contradicted'::text, 'absent'::text]))),
    CONSTRAINT k_innodb_metrics_at_state_check2 CHECK (((state <> ALL (ARRAY['proven'::text, 'absent'::text])) OR (harvest IS NOT NULL))),
    CONSTRAINT k_innodb_metrics_at_state_check3 CHECK (((state <> 'contradicted'::text) OR ((passage IS NOT NULL) AND (harvest IS NOT NULL)))),
    CONSTRAINT k_innodb_metrics_at_state_check4 CHECK (((state = 'absent'::text) = (subsystem IS NULL))),
    CONSTRAINT k_innodb_metrics_at_state_check5 CHECK (((state <> 'absent'::text) OR (num_nonnulls(metric_type, description, enabled) = 0))),
    CONSTRAINT k_innodb_metrics_at_superseded_by_check CHECK ((superseded_by IS DISTINCT FROM id))
);


ALTER TABLE engine_mysql.k_innodb_metrics_at OWNER TO engine_mysql_owner;

--
-- Name: TABLE k_innodb_metrics_at; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.k_innodb_metrics_at IS 'an InnoDB metric as of one build (INFORMATION_SCHEMA.INNODB_METRICS), with whether a fresh server has it enabled; its counts are live, never kept';


--
-- Name: COLUMN k_innodb_metrics_at.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_innodb_metrics_at.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN k_innodb_metrics_at.subject; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_innodb_metrics_at.subject IS 'the subject it is a fact of (knowledge.subjects)';


--
-- Name: COLUMN k_innodb_metrics_at.build; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_innodb_metrics_at.build IS 'the build it is a fact of';


--
-- Name: COLUMN k_innodb_metrics_at.state; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_innodb_metrics_at.state IS 'proven: the build''s own server said so; documented: only a document says so; contradicted: a document says otherwise, the server''s value kept here; absent: a complete harvest of the build does not list it';


--
-- Name: COLUMN k_innodb_metrics_at.written_by; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_innodb_metrics_at.written_by IS 'the refresher''s stage run that wrote it';


--
-- Name: COLUMN k_innodb_metrics_at.harvest; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_innodb_metrics_at.harvest IS 'the harvest that listed it, or, when absent, the complete harvest that did not';


--
-- Name: COLUMN k_innodb_metrics_at.passage; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_innodb_metrics_at.passage IS 'the passage that documents it, or contradicts the server';


--
-- Name: COLUMN k_innodb_metrics_at.superseded_by; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_innodb_metrics_at.superseded_by IS 'the newer row that replaces it; NULL for the fact in force';


--
-- Name: COLUMN k_innodb_metrics_at.subsystem; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_innodb_metrics_at.subsystem IS 'the part of InnoDB it counts (SUBSYSTEM)';


--
-- Name: COLUMN k_innodb_metrics_at.metric_type; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_innodb_metrics_at.metric_type IS 'its TYPE: counter, value, status_counter, set_owner or set_member';


--
-- Name: COLUMN k_innodb_metrics_at.description; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_innodb_metrics_at.description IS 'what it counts, as the build words it (COMMENT)';


--
-- Name: COLUMN k_innodb_metrics_at.enabled; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_innodb_metrics_at.enabled IS 'true when a fresh server of the build has it enabled (STATUS)';


--
-- Name: k_keywords_at; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.k_keywords_at (
    id uuid DEFAULT uuidv7() NOT NULL,
    subject uuid NOT NULL,
    build uuid NOT NULL,
    state text NOT NULL,
    written_by uuid NOT NULL,
    harvest uuid,
    passage uuid,
    superseded_by uuid,
    reserved boolean,
    probe_run uuid,
    CONSTRAINT k_keywords_at_check CHECK (((state <> 'documented'::text) OR (passage IS NOT NULL))),
    CONSTRAINT k_keywords_at_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT k_keywords_at_state_check CHECK ((state = ANY (ARRAY['proven'::text, 'documented'::text, 'contradicted'::text, 'absent'::text]))),
    CONSTRAINT k_keywords_at_state_check2 CHECK (((state <> ALL (ARRAY['proven'::text, 'absent'::text])) OR (num_nonnulls(harvest, probe_run) >= 1))),
    CONSTRAINT k_keywords_at_state_check3 CHECK (((state <> 'contradicted'::text) OR ((passage IS NOT NULL) AND (num_nonnulls(harvest, probe_run) >= 1)))),
    CONSTRAINT k_keywords_at_state_check4 CHECK (((state = 'absent'::text) = (reserved IS NULL))),
    CONSTRAINT k_keywords_at_superseded_by_check CHECK ((superseded_by IS DISTINCT FROM id))
);


ALTER TABLE engine_mysql.k_keywords_at OWNER TO engine_mysql_owner;

--
-- Name: TABLE k_keywords_at; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.k_keywords_at IS 'a word as of one build, reserved or not: from INFORMATION_SCHEMA.KEYWORDS on 8.0 and later; 5.7 has no such table and its probe is not built';


--
-- Name: COLUMN k_keywords_at.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_keywords_at.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN k_keywords_at.subject; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_keywords_at.subject IS 'the subject it is a fact of (knowledge.subjects)';


--
-- Name: COLUMN k_keywords_at.build; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_keywords_at.build IS 'the build it is a fact of';


--
-- Name: COLUMN k_keywords_at.state; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_keywords_at.state IS 'proven: the build''s own server said so; documented: only a document says so; contradicted: a document says otherwise, the server''s value kept here; absent: a complete harvest of the build does not list it';


--
-- Name: COLUMN k_keywords_at.written_by; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_keywords_at.written_by IS 'the refresher''s stage run that wrote it';


--
-- Name: COLUMN k_keywords_at.harvest; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_keywords_at.harvest IS 'the harvest that listed it, or, when absent, the complete harvest that did not';


--
-- Name: COLUMN k_keywords_at.passage; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_keywords_at.passage IS 'the passage that documents it, or contradicts the server';


--
-- Name: COLUMN k_keywords_at.superseded_by; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_keywords_at.superseded_by IS 'the newer row that replaces it; NULL for the fact in force';


--
-- Name: COLUMN k_keywords_at.reserved; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_keywords_at.reserved IS 'true when the word is reserved on the build: a name that is the word must be quoted';


--
-- Name: COLUMN k_keywords_at.probe_run; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_keywords_at.probe_run IS 'on 5.7, the probe run that tried the word as a name';


--
-- Name: k_limits_at; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.k_limits_at (
    id uuid DEFAULT uuidv7() NOT NULL,
    subject uuid NOT NULL,
    build uuid NOT NULL,
    state text NOT NULL,
    written_by uuid NOT NULL,
    harvest uuid,
    passage uuid,
    superseded_by uuid,
    value bigint,
    unit text,
    at_limit_run uuid,
    past_limit_run uuid,
    CONSTRAINT k_limits_at_check CHECK (((state <> 'documented'::text) OR (passage IS NOT NULL))),
    CONSTRAINT k_limits_at_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT k_limits_at_state_check CHECK ((state = ANY (ARRAY['proven'::text, 'documented'::text, 'contradicted'::text, 'absent'::text]))),
    CONSTRAINT k_limits_at_state_check2 CHECK (((state <> 'proven'::text) OR ((at_limit_run IS NOT NULL) AND (past_limit_run IS NOT NULL)))),
    CONSTRAINT k_limits_at_state_check3 CHECK (((state <> 'absent'::text) OR (harvest IS NOT NULL))),
    CONSTRAINT k_limits_at_state_check4 CHECK (((state <> 'contradicted'::text) OR ((passage IS NOT NULL) AND (at_limit_run IS NOT NULL)))),
    CONSTRAINT k_limits_at_state_check5 CHECK (((state = 'absent'::text) = (value IS NULL))),
    CONSTRAINT k_limits_at_superseded_by_check CHECK ((superseded_by IS DISTINCT FROM id)),
    CONSTRAINT k_limits_at_unit_check CHECK ((unit = ANY (ARRAY['characters'::text, 'bytes'::text, 'columns'::text, 'indexes'::text, 'parts'::text, 'levels'::text, 'items'::text]))),
    CONSTRAINT k_limits_at_value_check CHECK ((value >= 0)),
    CONSTRAINT k_limits_at_value_check2 CHECK (((value IS NULL) = (unit IS NULL)))
);


ALTER TABLE engine_mysql.k_limits_at OWNER TO engine_mysql_owner;

--
-- Name: TABLE k_limits_at; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.k_limits_at IS 'a hard limit as of one build, with its value and unit, proven by a probe at it and one past it, or documented';


--
-- Name: COLUMN k_limits_at.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_limits_at.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN k_limits_at.subject; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_limits_at.subject IS 'the subject it is a fact of (knowledge.subjects)';


--
-- Name: COLUMN k_limits_at.build; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_limits_at.build IS 'the build it is a fact of';


--
-- Name: COLUMN k_limits_at.state; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_limits_at.state IS 'proven: the build''s own server said so; documented: only a document says so; contradicted: a document says otherwise, the server''s value kept here; absent: a complete harvest of the build does not list it';


--
-- Name: COLUMN k_limits_at.written_by; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_limits_at.written_by IS 'the refresher''s stage run that wrote it';


--
-- Name: COLUMN k_limits_at.harvest; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_limits_at.harvest IS 'the harvest that listed it, or, when absent, the complete harvest that did not';


--
-- Name: COLUMN k_limits_at.passage; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_limits_at.passage IS 'the passage that documents it, or contradicts the server';


--
-- Name: COLUMN k_limits_at.superseded_by; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_limits_at.superseded_by IS 'the newer row that replaces it; NULL for the fact in force';


--
-- Name: COLUMN k_limits_at.value; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_limits_at.value IS 'the limit''s value on the build';


--
-- Name: COLUMN k_limits_at.unit; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_limits_at.unit IS 'what it counts';


--
-- Name: COLUMN k_limits_at.at_limit_run; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_limits_at.at_limit_run IS 'the probe run at the limit, which the server accepts';


--
-- Name: COLUMN k_limits_at.past_limit_run; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_limits_at.past_limit_run IS 'the probe run one past it, which the server refuses: together the proof of the limit';


--
-- Name: k_optimizer_switches_at; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.k_optimizer_switches_at (
    id uuid DEFAULT uuidv7() NOT NULL,
    subject uuid NOT NULL,
    build uuid NOT NULL,
    state text NOT NULL,
    written_by uuid NOT NULL,
    harvest uuid,
    passage uuid,
    superseded_by uuid,
    default_on boolean,
    CONSTRAINT k_optimizer_switches_at_check CHECK (((state <> 'documented'::text) OR (passage IS NOT NULL))),
    CONSTRAINT k_optimizer_switches_at_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT k_optimizer_switches_at_state_check CHECK ((state = ANY (ARRAY['proven'::text, 'documented'::text, 'contradicted'::text, 'absent'::text]))),
    CONSTRAINT k_optimizer_switches_at_state_check2 CHECK (((state <> ALL (ARRAY['proven'::text, 'absent'::text])) OR (harvest IS NOT NULL))),
    CONSTRAINT k_optimizer_switches_at_state_check3 CHECK (((state <> 'contradicted'::text) OR ((passage IS NOT NULL) AND (harvest IS NOT NULL)))),
    CONSTRAINT k_optimizer_switches_at_state_check4 CHECK (((state = 'absent'::text) = (default_on IS NULL))),
    CONSTRAINT k_optimizer_switches_at_superseded_by_check CHECK ((superseded_by IS DISTINCT FROM id))
);


ALTER TABLE engine_mysql.k_optimizer_switches_at OWNER TO engine_mysql_owner;

--
-- Name: TABLE k_optimizer_switches_at; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.k_optimizer_switches_at IS 'a flag of optimizer_switch as of one build, on or off on a fresh server';


--
-- Name: COLUMN k_optimizer_switches_at.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_optimizer_switches_at.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN k_optimizer_switches_at.subject; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_optimizer_switches_at.subject IS 'the subject it is a fact of (knowledge.subjects)';


--
-- Name: COLUMN k_optimizer_switches_at.build; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_optimizer_switches_at.build IS 'the build it is a fact of';


--
-- Name: COLUMN k_optimizer_switches_at.state; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_optimizer_switches_at.state IS 'proven: the build''s own server said so; documented: only a document says so; contradicted: a document says otherwise, the server''s value kept here; absent: a complete harvest of the build does not list it';


--
-- Name: COLUMN k_optimizer_switches_at.written_by; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_optimizer_switches_at.written_by IS 'the refresher''s stage run that wrote it';


--
-- Name: COLUMN k_optimizer_switches_at.harvest; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_optimizer_switches_at.harvest IS 'the harvest that listed it, or, when absent, the complete harvest that did not';


--
-- Name: COLUMN k_optimizer_switches_at.passage; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_optimizer_switches_at.passage IS 'the passage that documents it, or contradicts the server';


--
-- Name: COLUMN k_optimizer_switches_at.superseded_by; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_optimizer_switches_at.superseded_by IS 'the newer row that replaces it; NULL for the fact in force';


--
-- Name: COLUMN k_optimizer_switches_at.default_on; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_optimizer_switches_at.default_on IS 'true when the flag is on in a fresh server''s @@GLOBAL.optimizer_switch';


--
-- Name: k_plugins_at; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.k_plugins_at (
    id uuid DEFAULT uuidv7() NOT NULL,
    subject uuid NOT NULL,
    build uuid NOT NULL,
    state text NOT NULL,
    written_by uuid NOT NULL,
    harvest uuid,
    passage uuid,
    superseded_by uuid,
    plugin_type text,
    plugin_version text,
    status text,
    library text,
    license text,
    load_option text,
    CONSTRAINT k_plugins_at_check CHECK (((state <> 'documented'::text) OR (passage IS NOT NULL))),
    CONSTRAINT k_plugins_at_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT k_plugins_at_state_check CHECK ((state = ANY (ARRAY['proven'::text, 'documented'::text, 'contradicted'::text, 'absent'::text]))),
    CONSTRAINT k_plugins_at_state_check2 CHECK (((state <> ALL (ARRAY['proven'::text, 'absent'::text])) OR (harvest IS NOT NULL))),
    CONSTRAINT k_plugins_at_state_check3 CHECK (((state <> 'contradicted'::text) OR ((passage IS NOT NULL) AND (harvest IS NOT NULL)))),
    CONSTRAINT k_plugins_at_state_check4 CHECK (((state = 'absent'::text) = (plugin_type IS NULL))),
    CONSTRAINT k_plugins_at_status_check CHECK ((status = ANY (ARRAY['ACTIVE'::text, 'INACTIVE'::text, 'DISABLED'::text, 'DELETING'::text, 'DELETED'::text]))),
    CONSTRAINT k_plugins_at_superseded_by_check CHECK ((superseded_by IS DISTINCT FROM id))
);


ALTER TABLE engine_mysql.k_plugins_at OWNER TO engine_mysql_owner;

--
-- Name: TABLE k_plugins_at; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.k_plugins_at IS 'a server plugin as of one build, as INFORMATION_SCHEMA.PLUGINS lists it on a fresh server';


--
-- Name: COLUMN k_plugins_at.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_plugins_at.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN k_plugins_at.subject; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_plugins_at.subject IS 'the subject it is a fact of (knowledge.subjects)';


--
-- Name: COLUMN k_plugins_at.build; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_plugins_at.build IS 'the build it is a fact of';


--
-- Name: COLUMN k_plugins_at.state; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_plugins_at.state IS 'proven: the build''s own server said so; documented: only a document says so; contradicted: a document says otherwise, the server''s value kept here; absent: a complete harvest of the build does not list it';


--
-- Name: COLUMN k_plugins_at.written_by; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_plugins_at.written_by IS 'the refresher''s stage run that wrote it';


--
-- Name: COLUMN k_plugins_at.harvest; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_plugins_at.harvest IS 'the harvest that listed it, or, when absent, the complete harvest that did not';


--
-- Name: COLUMN k_plugins_at.passage; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_plugins_at.passage IS 'the passage that documents it, or contradicts the server';


--
-- Name: COLUMN k_plugins_at.superseded_by; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_plugins_at.superseded_by IS 'the newer row that replaces it; NULL for the fact in force';


--
-- Name: COLUMN k_plugins_at.plugin_type; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_plugins_at.plugin_type IS 'its type (STORAGE ENGINE, AUTHENTICATION...)';


--
-- Name: COLUMN k_plugins_at.plugin_version; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_plugins_at.plugin_version IS 'its version, as the server gives it';


--
-- Name: COLUMN k_plugins_at.status; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_plugins_at.status IS 'its status on a fresh server of the build';


--
-- Name: COLUMN k_plugins_at.library; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_plugins_at.library IS 'its library file; NULL for one built in';


--
-- Name: COLUMN k_plugins_at.license; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_plugins_at.license IS 'its license, as the server gives it';


--
-- Name: COLUMN k_plugins_at.load_option; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_plugins_at.load_option IS 'how it is loaded (ON, FORCE...)';


--
-- Name: k_privileges_at; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.k_privileges_at (
    id uuid DEFAULT uuidv7() NOT NULL,
    subject uuid NOT NULL,
    build uuid NOT NULL,
    state text NOT NULL,
    written_by uuid NOT NULL,
    harvest uuid,
    passage uuid,
    superseded_by uuid,
    context text,
    description text,
    dynamic boolean,
    CONSTRAINT k_privileges_at_check CHECK (((state <> 'documented'::text) OR (passage IS NOT NULL))),
    CONSTRAINT k_privileges_at_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT k_privileges_at_state_check CHECK ((state = ANY (ARRAY['proven'::text, 'documented'::text, 'contradicted'::text, 'absent'::text]))),
    CONSTRAINT k_privileges_at_state_check2 CHECK (((state <> ALL (ARRAY['proven'::text, 'absent'::text])) OR (harvest IS NOT NULL))),
    CONSTRAINT k_privileges_at_state_check3 CHECK (((state <> 'contradicted'::text) OR ((passage IS NOT NULL) AND (harvest IS NOT NULL)))),
    CONSTRAINT k_privileges_at_state_check4 CHECK (((state <> 'absent'::text) OR (num_nonnulls(context, description, dynamic) = 0))),
    CONSTRAINT k_privileges_at_superseded_by_check CHECK ((superseded_by IS DISTINCT FROM id))
);


ALTER TABLE engine_mysql.k_privileges_at OWNER TO engine_mysql_owner;

--
-- Name: TABLE k_privileges_at; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.k_privileges_at IS 'a privilege as of one build, as SHOW PRIVILEGES lists it';


--
-- Name: COLUMN k_privileges_at.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_privileges_at.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN k_privileges_at.subject; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_privileges_at.subject IS 'the subject it is a fact of (knowledge.subjects)';


--
-- Name: COLUMN k_privileges_at.build; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_privileges_at.build IS 'the build it is a fact of';


--
-- Name: COLUMN k_privileges_at.state; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_privileges_at.state IS 'proven: the build''s own server said so; documented: only a document says so; contradicted: a document says otherwise, the server''s value kept here; absent: a complete harvest of the build does not list it';


--
-- Name: COLUMN k_privileges_at.written_by; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_privileges_at.written_by IS 'the refresher''s stage run that wrote it';


--
-- Name: COLUMN k_privileges_at.harvest; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_privileges_at.harvest IS 'the harvest that listed it, or, when absent, the complete harvest that did not';


--
-- Name: COLUMN k_privileges_at.passage; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_privileges_at.passage IS 'the passage that documents it, or contradicts the server';


--
-- Name: COLUMN k_privileges_at.superseded_by; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_privileges_at.superseded_by IS 'the newer row that replaces it; NULL for the fact in force';


--
-- Name: COLUMN k_privileges_at.context; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_privileges_at.context IS 'where it applies, as SHOW PRIVILEGES gives it (Server Admin, Tables, Databases,Tables...)';


--
-- Name: COLUMN k_privileges_at.description; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_privileges_at.description IS 'what it allows, as SHOW PRIVILEGES words it';


--
-- Name: COLUMN k_privileges_at.dynamic; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_privileges_at.dynamic IS 'true for a dynamic privilege (granted in mysql.global_grants, 8.0 and later), false for a static one (a column of mysql.user); NULL until read';


--
-- Name: k_ps_setup_at; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.k_ps_setup_at (
    id uuid DEFAULT uuidv7() NOT NULL,
    subject uuid NOT NULL,
    build uuid NOT NULL,
    state text NOT NULL,
    written_by uuid NOT NULL,
    harvest uuid,
    passage uuid,
    superseded_by uuid,
    setup text,
    enabled boolean,
    timed boolean,
    history boolean,
    properties text,
    flags text,
    volatility integer,
    documentation text,
    level text,
    frequency integer,
    meter text,
    metric_type text,
    num_type text,
    unit text,
    description text,
    timer_name text,
    CONSTRAINT k_ps_setup_at_check CHECK (((state <> 'documented'::text) OR (passage IS NOT NULL))),
    CONSTRAINT k_ps_setup_at_frequency_check CHECK ((frequency >= 0)),
    CONSTRAINT k_ps_setup_at_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT k_ps_setup_at_level_check CHECK ((level = ANY (ARRAY['none'::text, 'error'::text, 'warn'::text, 'info'::text, 'debug'::text]))),
    CONSTRAINT k_ps_setup_at_num_type_check CHECK ((num_type = ANY (ARRAY['INTEGER'::text, 'DOUBLE'::text]))),
    CONSTRAINT k_ps_setup_at_setup_check CHECK ((setup = ANY (ARRAY['instrument'::text, 'consumer'::text, 'thread'::text, 'logger'::text, 'meter'::text, 'metric'::text, 'actor'::text, 'object'::text, 'timer'::text]))),
    CONSTRAINT k_ps_setup_at_state_check CHECK ((state = ANY (ARRAY['proven'::text, 'documented'::text, 'contradicted'::text, 'absent'::text]))),
    CONSTRAINT k_ps_setup_at_state_check2 CHECK (((state <> ALL (ARRAY['proven'::text, 'absent'::text])) OR (harvest IS NOT NULL))),
    CONSTRAINT k_ps_setup_at_state_check3 CHECK (((state <> 'contradicted'::text) OR ((passage IS NOT NULL) AND (harvest IS NOT NULL)))),
    CONSTRAINT k_ps_setup_at_state_check4 CHECK (((state = 'absent'::text) = (setup IS NULL))),
    CONSTRAINT k_ps_setup_at_state_check5 CHECK (((state <> 'absent'::text) OR (num_nonnulls(enabled, timed, history, properties, flags, volatility, documentation, level, frequency, meter, metric_type, num_type, unit, description, timer_name) = 0))),
    CONSTRAINT k_ps_setup_at_superseded_by_check CHECK ((superseded_by IS DISTINCT FROM id))
);


ALTER TABLE engine_mysql.k_ps_setup_at OWNER TO engine_mysql_owner;

--
-- Name: TABLE k_ps_setup_at; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.k_ps_setup_at IS 'a performance_schema setup entry as of one build (instrument, consumer, thread, logger, meter, metric, actor, object, timer), as a fresh server has it';


--
-- Name: COLUMN k_ps_setup_at.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_ps_setup_at.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN k_ps_setup_at.subject; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_ps_setup_at.subject IS 'the subject it is a fact of (knowledge.subjects)';


--
-- Name: COLUMN k_ps_setup_at.build; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_ps_setup_at.build IS 'the build it is a fact of';


--
-- Name: COLUMN k_ps_setup_at.state; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_ps_setup_at.state IS 'proven: the build''s own server said so; documented: only a document says so; contradicted: a document says otherwise, the server''s value kept here; absent: a complete harvest of the build does not list it';


--
-- Name: COLUMN k_ps_setup_at.written_by; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_ps_setup_at.written_by IS 'the refresher''s stage run that wrote it';


--
-- Name: COLUMN k_ps_setup_at.harvest; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_ps_setup_at.harvest IS 'the harvest that listed it, or, when absent, the complete harvest that did not';


--
-- Name: COLUMN k_ps_setup_at.passage; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_ps_setup_at.passage IS 'the passage that documents it, or contradicts the server';


--
-- Name: COLUMN k_ps_setup_at.superseded_by; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_ps_setup_at.superseded_by IS 'the newer row that replaces it; NULL for the fact in force';


--
-- Name: COLUMN k_ps_setup_at.setup; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_ps_setup_at.setup IS 'which setup table it is of: instrument (setup_instruments), consumer, thread, logger, meter, metric (8.4 and later), actor, object, timer (5.7); the subject is named "<setup> <its name>" (instrument wait/io/file/sql/binlog)';


--
-- Name: COLUMN k_ps_setup_at.enabled; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_ps_setup_at.enabled IS 'ENABLED on a fresh server; NULL where the setup has none (a logger, a metric, a timer)';


--
-- Name: COLUMN k_ps_setup_at.timed; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_ps_setup_at.timed IS 'TIMED on a fresh server (an instrument, an object); NULL where the build gives none';


--
-- Name: COLUMN k_ps_setup_at.history; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_ps_setup_at.history IS 'HISTORY on a fresh server (a thread, an actor)';


--
-- Name: COLUMN k_ps_setup_at.properties; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_ps_setup_at.properties IS 'PROPERTIES as the build lists them (an instrument, a thread; 8.0 and later)';


--
-- Name: COLUMN k_ps_setup_at.flags; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_ps_setup_at.flags IS 'FLAGS as the build lists them (an instrument; 8.0 and later)';


--
-- Name: COLUMN k_ps_setup_at.volatility; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_ps_setup_at.volatility IS 'VOLATILITY (an instrument, a thread; 8.0 and later)';


--
-- Name: COLUMN k_ps_setup_at.documentation; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_ps_setup_at.documentation IS 'what it measures, as the build documents it (an instrument, a thread; 8.0 and later); NULL where none';


--
-- Name: COLUMN k_ps_setup_at.level; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_ps_setup_at.level IS 'a logger''s LEVEL on a fresh server (8.4 and later)';


--
-- Name: COLUMN k_ps_setup_at.frequency; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_ps_setup_at.frequency IS 'a meter''s FREQUENCY in seconds (8.4 and later)';


--
-- Name: COLUMN k_ps_setup_at.meter; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_ps_setup_at.meter IS 'a metric''s meter (8.4 and later)';


--
-- Name: COLUMN k_ps_setup_at.metric_type; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_ps_setup_at.metric_type IS 'a metric''s METRIC_TYPE as the build gives it (8.4 and later)';


--
-- Name: COLUMN k_ps_setup_at.num_type; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_ps_setup_at.num_type IS 'a metric''s NUM_TYPE: INTEGER or DOUBLE (8.4 and later)';


--
-- Name: COLUMN k_ps_setup_at.unit; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_ps_setup_at.unit IS 'a metric''s UNIT, as the build gives it (8.4 and later)';


--
-- Name: COLUMN k_ps_setup_at.description; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_ps_setup_at.description IS 'a logger''s, meter''s or metric''s DESCRIPTION (8.4 and later)';


--
-- Name: COLUMN k_ps_setup_at.timer_name; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_ps_setup_at.timer_name IS 'a timer''s TIMER_NAME on a fresh server (5.7''s setup_timers)';


--
-- Name: k_spatial_systems_at; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.k_spatial_systems_at (
    id uuid DEFAULT uuidv7() NOT NULL,
    subject uuid NOT NULL,
    build uuid NOT NULL,
    state text NOT NULL,
    written_by uuid NOT NULL,
    harvest uuid,
    passage uuid,
    superseded_by uuid,
    srs_name text,
    organization text,
    organization_id bigint,
    definition text,
    description text,
    CONSTRAINT k_spatial_systems_at_check CHECK (((state <> 'documented'::text) OR (passage IS NOT NULL))),
    CONSTRAINT k_spatial_systems_at_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT k_spatial_systems_at_organization_id_check CHECK ((organization_id >= 0)),
    CONSTRAINT k_spatial_systems_at_state_check CHECK ((state = ANY (ARRAY['proven'::text, 'documented'::text, 'contradicted'::text, 'absent'::text]))),
    CONSTRAINT k_spatial_systems_at_state_check2 CHECK (((state <> ALL (ARRAY['proven'::text, 'absent'::text])) OR (harvest IS NOT NULL))),
    CONSTRAINT k_spatial_systems_at_state_check3 CHECK (((state <> 'contradicted'::text) OR ((passage IS NOT NULL) AND (harvest IS NOT NULL)))),
    CONSTRAINT k_spatial_systems_at_state_check4 CHECK (((state = 'absent'::text) = (srs_name IS NULL))),
    CONSTRAINT k_spatial_systems_at_state_check5 CHECK (((state <> 'absent'::text) OR (num_nonnulls(organization, organization_id, definition, description) = 0))),
    CONSTRAINT k_spatial_systems_at_superseded_by_check CHECK ((superseded_by IS DISTINCT FROM id))
);


ALTER TABLE engine_mysql.k_spatial_systems_at OWNER TO engine_mysql_owner;

--
-- Name: TABLE k_spatial_systems_at; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.k_spatial_systems_at IS 'a spatial reference system the build ships (8.0 and later), named by its SRID';


--
-- Name: COLUMN k_spatial_systems_at.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_spatial_systems_at.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN k_spatial_systems_at.subject; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_spatial_systems_at.subject IS 'the subject it is a fact of (knowledge.subjects)';


--
-- Name: COLUMN k_spatial_systems_at.build; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_spatial_systems_at.build IS 'the build it is a fact of';


--
-- Name: COLUMN k_spatial_systems_at.state; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_spatial_systems_at.state IS 'proven: the build''s own server said so; documented: only a document says so; contradicted: a document says otherwise, the server''s value kept here; absent: a complete harvest of the build does not list it';


--
-- Name: COLUMN k_spatial_systems_at.written_by; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_spatial_systems_at.written_by IS 'the refresher''s stage run that wrote it';


--
-- Name: COLUMN k_spatial_systems_at.harvest; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_spatial_systems_at.harvest IS 'the harvest that listed it, or, when absent, the complete harvest that did not';


--
-- Name: COLUMN k_spatial_systems_at.passage; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_spatial_systems_at.passage IS 'the passage that documents it, or contradicts the server';


--
-- Name: COLUMN k_spatial_systems_at.superseded_by; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_spatial_systems_at.superseded_by IS 'the newer row that replaces it; NULL for the fact in force';


--
-- Name: COLUMN k_spatial_systems_at.srs_name; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_spatial_systems_at.srs_name IS 'SRS_NAME as the build gives it; the subject is its SRS_ID';


--
-- Name: COLUMN k_spatial_systems_at.organization; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_spatial_systems_at.organization IS 'ORGANIZATION that defines it (EPSG); NULL where none';


--
-- Name: COLUMN k_spatial_systems_at.organization_id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_spatial_systems_at.organization_id IS 'ORGANIZATION_COORDSYS_ID; NULL where none';


--
-- Name: COLUMN k_spatial_systems_at.definition; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_spatial_systems_at.definition IS 'DEFINITION, exactly as the build gives it';


--
-- Name: COLUMN k_spatial_systems_at.description; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_spatial_systems_at.description IS 'DESCRIPTION; NULL where none';


--
-- Name: k_sql_mode_flags_at; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.k_sql_mode_flags_at (
    id uuid DEFAULT uuidv7() NOT NULL,
    subject uuid NOT NULL,
    build uuid NOT NULL,
    state text NOT NULL,
    written_by uuid NOT NULL,
    harvest uuid,
    passage uuid,
    superseded_by uuid,
    in_default boolean,
    probe_run uuid,
    CONSTRAINT k_sql_mode_flags_at_check CHECK (((state <> 'documented'::text) OR (passage IS NOT NULL))),
    CONSTRAINT k_sql_mode_flags_at_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT k_sql_mode_flags_at_state_check CHECK ((state = ANY (ARRAY['proven'::text, 'documented'::text, 'contradicted'::text, 'absent'::text]))),
    CONSTRAINT k_sql_mode_flags_at_state_check2 CHECK (((state <> ALL (ARRAY['proven'::text, 'absent'::text])) OR (num_nonnulls(harvest, probe_run) >= 1))),
    CONSTRAINT k_sql_mode_flags_at_state_check3 CHECK (((state <> 'contradicted'::text) OR ((passage IS NOT NULL) AND (num_nonnulls(harvest, probe_run) >= 1)))),
    CONSTRAINT k_sql_mode_flags_at_state_check4 CHECK (((state = 'absent'::text) = (in_default IS NULL))),
    CONSTRAINT k_sql_mode_flags_at_superseded_by_check CHECK ((superseded_by IS DISTINCT FROM id))
);


ALTER TABLE engine_mysql.k_sql_mode_flags_at OWNER TO engine_mysql_owner;

--
-- Name: TABLE k_sql_mode_flags_at; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.k_sql_mode_flags_at IS 'a sql_mode flag as of one build: accepted or not, and part of the default mode or not';


--
-- Name: COLUMN k_sql_mode_flags_at.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_sql_mode_flags_at.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN k_sql_mode_flags_at.subject; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_sql_mode_flags_at.subject IS 'the subject it is a fact of (knowledge.subjects)';


--
-- Name: COLUMN k_sql_mode_flags_at.build; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_sql_mode_flags_at.build IS 'the build it is a fact of';


--
-- Name: COLUMN k_sql_mode_flags_at.state; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_sql_mode_flags_at.state IS 'proven: the build''s own server said so; documented: only a document says so; contradicted: a document says otherwise, the server''s value kept here; absent: a complete harvest of the build does not list it';


--
-- Name: COLUMN k_sql_mode_flags_at.written_by; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_sql_mode_flags_at.written_by IS 'the refresher''s stage run that wrote it';


--
-- Name: COLUMN k_sql_mode_flags_at.harvest; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_sql_mode_flags_at.harvest IS 'the harvest that listed it, or, when absent, the complete harvest that did not';


--
-- Name: COLUMN k_sql_mode_flags_at.passage; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_sql_mode_flags_at.passage IS 'the passage that documents it, or contradicts the server';


--
-- Name: COLUMN k_sql_mode_flags_at.superseded_by; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_sql_mode_flags_at.superseded_by IS 'the newer row that replaces it; NULL for the fact in force';


--
-- Name: COLUMN k_sql_mode_flags_at.in_default; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_sql_mode_flags_at.in_default IS 'true when the build''s default sql_mode holds it';


--
-- Name: COLUMN k_sql_mode_flags_at.probe_run; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_sql_mode_flags_at.probe_run IS 'the probe run that set the flag alone: refused means the build does not have it';


--
-- Name: k_startup_options_at; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.k_startup_options_at (
    id uuid DEFAULT uuidv7() NOT NULL,
    subject uuid NOT NULL,
    build uuid NOT NULL,
    state text NOT NULL,
    written_by uuid NOT NULL,
    harvest uuid,
    passage uuid,
    superseded_by uuid,
    argument text,
    default_value text,
    description text,
    is_variable boolean,
    CONSTRAINT k_startup_options_at_argument_check CHECK ((argument = ANY (ARRAY['none'::text, 'number'::text, 'name'::text]))),
    CONSTRAINT k_startup_options_at_check CHECK (((state <> 'documented'::text) OR (passage IS NOT NULL))),
    CONSTRAINT k_startup_options_at_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT k_startup_options_at_state_check CHECK ((state = ANY (ARRAY['proven'::text, 'documented'::text, 'contradicted'::text, 'absent'::text]))),
    CONSTRAINT k_startup_options_at_state_check2 CHECK (((state <> ALL (ARRAY['proven'::text, 'absent'::text])) OR (harvest IS NOT NULL))),
    CONSTRAINT k_startup_options_at_state_check3 CHECK (((state <> 'contradicted'::text) OR ((passage IS NOT NULL) AND (harvest IS NOT NULL)))),
    CONSTRAINT k_startup_options_at_state_check4 CHECK (((state = 'absent'::text) = (argument IS NULL))),
    CONSTRAINT k_startup_options_at_state_check5 CHECK (((state <> 'absent'::text) OR (num_nonnulls(default_value, description, is_variable) = 0))),
    CONSTRAINT k_startup_options_at_superseded_by_check CHECK ((superseded_by IS DISTINCT FROM id))
);


ALTER TABLE engine_mysql.k_startup_options_at OWNER TO engine_mysql_owner;

--
-- Name: TABLE k_startup_options_at; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.k_startup_options_at IS 'a command-line option of one build''s server (mysqld --verbose --help), what it takes and its default';


--
-- Name: COLUMN k_startup_options_at.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_startup_options_at.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN k_startup_options_at.subject; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_startup_options_at.subject IS 'the subject it is a fact of (knowledge.subjects)';


--
-- Name: COLUMN k_startup_options_at.build; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_startup_options_at.build IS 'the build it is a fact of';


--
-- Name: COLUMN k_startup_options_at.state; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_startup_options_at.state IS 'proven: the build''s own server said so; documented: only a document says so; contradicted: a document says otherwise, the server''s value kept here; absent: a complete harvest of the build does not list it';


--
-- Name: COLUMN k_startup_options_at.written_by; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_startup_options_at.written_by IS 'the refresher''s stage run that wrote it';


--
-- Name: COLUMN k_startup_options_at.harvest; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_startup_options_at.harvest IS 'the harvest that listed it, or, when absent, the complete harvest that did not';


--
-- Name: COLUMN k_startup_options_at.passage; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_startup_options_at.passage IS 'the passage that documents it, or contradicts the server';


--
-- Name: COLUMN k_startup_options_at.superseded_by; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_startup_options_at.superseded_by IS 'the newer row that replaces it; NULL for the fact in force';


--
-- Name: COLUMN k_startup_options_at.argument; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_startup_options_at.argument IS 'what it takes: none (a switch), number (--name=#) or name (--name=name); the subject is its name as mysqld writes it (admin-port)';


--
-- Name: COLUMN k_startup_options_at.default_value; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_startup_options_at.default_value IS 'its value after reading options on a fresh server, as mysqld prints it; NULL where it prints (No default value)';


--
-- Name: COLUMN k_startup_options_at.description; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_startup_options_at.description IS 'what it does, as mysqld words it';


--
-- Name: COLUMN k_startup_options_at.is_variable; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_startup_options_at.is_variable IS 'true when the build also has it as a system variable (its dashes read as underscores)';


--
-- Name: k_status_variables_at; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.k_status_variables_at (
    id uuid DEFAULT uuidv7() NOT NULL,
    subject uuid NOT NULL,
    build uuid NOT NULL,
    state text NOT NULL,
    written_by uuid NOT NULL,
    harvest uuid,
    passage uuid,
    superseded_by uuid,
    scope text,
    CONSTRAINT k_status_variables_at_check CHECK (((state <> 'documented'::text) OR (passage IS NOT NULL))),
    CONSTRAINT k_status_variables_at_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT k_status_variables_at_scope_check CHECK ((scope = ANY (ARRAY['global'::text, 'session'::text, 'both'::text]))),
    CONSTRAINT k_status_variables_at_state_check CHECK ((state = ANY (ARRAY['proven'::text, 'documented'::text, 'contradicted'::text, 'absent'::text]))),
    CONSTRAINT k_status_variables_at_state_check2 CHECK (((state <> ALL (ARRAY['proven'::text, 'absent'::text])) OR (harvest IS NOT NULL))),
    CONSTRAINT k_status_variables_at_state_check3 CHECK (((state <> 'contradicted'::text) OR ((passage IS NOT NULL) AND (harvest IS NOT NULL)))),
    CONSTRAINT k_status_variables_at_state_check4 CHECK (((state = 'absent'::text) = (scope IS NULL))),
    CONSTRAINT k_status_variables_at_superseded_by_check CHECK ((superseded_by IS DISTINCT FROM id))
);


ALTER TABLE engine_mysql.k_status_variables_at OWNER TO engine_mysql_owner;

--
-- Name: TABLE k_status_variables_at; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.k_status_variables_at IS 'a status variable as of one build: there or not, global or session, as SHOW STATUS lists it';


--
-- Name: COLUMN k_status_variables_at.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_status_variables_at.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN k_status_variables_at.subject; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_status_variables_at.subject IS 'the subject it is a fact of (knowledge.subjects)';


--
-- Name: COLUMN k_status_variables_at.build; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_status_variables_at.build IS 'the build it is a fact of';


--
-- Name: COLUMN k_status_variables_at.state; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_status_variables_at.state IS 'proven: the build''s own server said so; documented: only a document says so; contradicted: a document says otherwise, the server''s value kept here; absent: a complete harvest of the build does not list it';


--
-- Name: COLUMN k_status_variables_at.written_by; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_status_variables_at.written_by IS 'the refresher''s stage run that wrote it';


--
-- Name: COLUMN k_status_variables_at.harvest; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_status_variables_at.harvest IS 'the harvest that listed it, or, when absent, the complete harvest that did not';


--
-- Name: COLUMN k_status_variables_at.passage; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_status_variables_at.passage IS 'the passage that documents it, or contradicts the server';


--
-- Name: COLUMN k_status_variables_at.superseded_by; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_status_variables_at.superseded_by IS 'the newer row that replaces it; NULL for the fact in force';


--
-- Name: COLUMN k_status_variables_at.scope; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_status_variables_at.scope IS 'global, session or both, as SHOW GLOBAL STATUS and SHOW SESSION STATUS list it';


--
-- Name: k_stopwords_at; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.k_stopwords_at (
    id uuid DEFAULT uuidv7() NOT NULL,
    subject uuid NOT NULL,
    build uuid NOT NULL,
    state text NOT NULL,
    written_by uuid NOT NULL,
    harvest uuid,
    passage uuid,
    superseded_by uuid,
    in_default boolean,
    CONSTRAINT k_stopwords_at_check CHECK (((state <> 'documented'::text) OR (passage IS NOT NULL))),
    CONSTRAINT k_stopwords_at_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT k_stopwords_at_state_check CHECK ((state = ANY (ARRAY['proven'::text, 'documented'::text, 'contradicted'::text, 'absent'::text]))),
    CONSTRAINT k_stopwords_at_state_check2 CHECK (((state <> ALL (ARRAY['proven'::text, 'absent'::text])) OR (harvest IS NOT NULL))),
    CONSTRAINT k_stopwords_at_state_check3 CHECK (((state <> 'contradicted'::text) OR ((passage IS NOT NULL) AND (harvest IS NOT NULL)))),
    CONSTRAINT k_stopwords_at_state_check4 CHECK (((state = 'absent'::text) = (in_default IS NULL))),
    CONSTRAINT k_stopwords_at_superseded_by_check CHECK ((superseded_by IS DISTINCT FROM id))
);


ALTER TABLE engine_mysql.k_stopwords_at OWNER TO engine_mysql_owner;

--
-- Name: TABLE k_stopwords_at; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.k_stopwords_at IS 'a word of InnoDB''s default full-text stopword list as of one build';


--
-- Name: COLUMN k_stopwords_at.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_stopwords_at.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN k_stopwords_at.subject; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_stopwords_at.subject IS 'the subject it is a fact of (knowledge.subjects)';


--
-- Name: COLUMN k_stopwords_at.build; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_stopwords_at.build IS 'the build it is a fact of';


--
-- Name: COLUMN k_stopwords_at.state; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_stopwords_at.state IS 'proven: the build''s own server said so; documented: only a document says so; contradicted: a document says otherwise, the server''s value kept here; absent: a complete harvest of the build does not list it';


--
-- Name: COLUMN k_stopwords_at.written_by; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_stopwords_at.written_by IS 'the refresher''s stage run that wrote it';


--
-- Name: COLUMN k_stopwords_at.harvest; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_stopwords_at.harvest IS 'the harvest that listed it, or, when absent, the complete harvest that did not';


--
-- Name: COLUMN k_stopwords_at.passage; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_stopwords_at.passage IS 'the passage that documents it, or contradicts the server';


--
-- Name: COLUMN k_stopwords_at.superseded_by; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_stopwords_at.superseded_by IS 'the newer row that replaces it; NULL for the fact in force';


--
-- Name: COLUMN k_stopwords_at.in_default; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_stopwords_at.in_default IS 'true: the build''s default InnoDB full-text stopword list has the word';


--
-- Name: k_storage_engines_at; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.k_storage_engines_at (
    id uuid DEFAULT uuidv7() NOT NULL,
    subject uuid NOT NULL,
    build uuid NOT NULL,
    state text NOT NULL,
    written_by uuid NOT NULL,
    harvest uuid,
    passage uuid,
    superseded_by uuid,
    support text,
    description text,
    transactions boolean,
    xa boolean,
    savepoints boolean,
    CONSTRAINT k_storage_engines_at_check CHECK (((state <> 'documented'::text) OR (passage IS NOT NULL))),
    CONSTRAINT k_storage_engines_at_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT k_storage_engines_at_state_check CHECK ((state = ANY (ARRAY['proven'::text, 'documented'::text, 'contradicted'::text, 'absent'::text]))),
    CONSTRAINT k_storage_engines_at_state_check2 CHECK (((state <> ALL (ARRAY['proven'::text, 'absent'::text])) OR (harvest IS NOT NULL))),
    CONSTRAINT k_storage_engines_at_state_check3 CHECK (((state <> 'contradicted'::text) OR ((passage IS NOT NULL) AND (harvest IS NOT NULL)))),
    CONSTRAINT k_storage_engines_at_state_check4 CHECK (((state = 'absent'::text) = (support IS NULL))),
    CONSTRAINT k_storage_engines_at_superseded_by_check CHECK ((superseded_by IS DISTINCT FROM id)),
    CONSTRAINT k_storage_engines_at_support_check CHECK ((support = ANY (ARRAY['DEFAULT'::text, 'YES'::text, 'NO'::text, 'DISABLED'::text])))
);


ALTER TABLE engine_mysql.k_storage_engines_at OWNER TO engine_mysql_owner;

--
-- Name: TABLE k_storage_engines_at; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.k_storage_engines_at IS 'a storage engine as of one build, as INFORMATION_SCHEMA.ENGINES lists it';


--
-- Name: COLUMN k_storage_engines_at.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_storage_engines_at.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN k_storage_engines_at.subject; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_storage_engines_at.subject IS 'the subject it is a fact of (knowledge.subjects)';


--
-- Name: COLUMN k_storage_engines_at.build; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_storage_engines_at.build IS 'the build it is a fact of';


--
-- Name: COLUMN k_storage_engines_at.state; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_storage_engines_at.state IS 'proven: the build''s own server said so; documented: only a document says so; contradicted: a document says otherwise, the server''s value kept here; absent: a complete harvest of the build does not list it';


--
-- Name: COLUMN k_storage_engines_at.written_by; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_storage_engines_at.written_by IS 'the refresher''s stage run that wrote it';


--
-- Name: COLUMN k_storage_engines_at.harvest; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_storage_engines_at.harvest IS 'the harvest that listed it, or, when absent, the complete harvest that did not';


--
-- Name: COLUMN k_storage_engines_at.passage; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_storage_engines_at.passage IS 'the passage that documents it, or contradicts the server';


--
-- Name: COLUMN k_storage_engines_at.superseded_by; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_storage_engines_at.superseded_by IS 'the newer row that replaces it; NULL for the fact in force';


--
-- Name: COLUMN k_storage_engines_at.support; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_storage_engines_at.support IS 'DEFAULT, YES, NO or DISABLED on a fresh server of the build';


--
-- Name: COLUMN k_storage_engines_at.description; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_storage_engines_at.description IS 'its comment, as the server gives it';


--
-- Name: COLUMN k_storage_engines_at.transactions; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_storage_engines_at.transactions IS 'whether it supports transactions; NULL where the server says neither';


--
-- Name: COLUMN k_storage_engines_at.xa; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_storage_engines_at.xa IS 'whether it supports XA transactions; NULL where the server says neither';


--
-- Name: COLUMN k_storage_engines_at.savepoints; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_storage_engines_at.savepoints IS 'whether it supports savepoints; NULL where the server says neither';


--
-- Name: k_syntax_at; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.k_syntax_at (
    id uuid DEFAULT uuidv7() NOT NULL,
    subject uuid NOT NULL,
    build uuid NOT NULL,
    state text NOT NULL,
    written_by uuid NOT NULL,
    harvest uuid,
    passage uuid,
    superseded_by uuid,
    accepted boolean,
    effect text,
    probe_run uuid,
    CONSTRAINT k_syntax_at_accepted_check CHECK ((accepted IS NOT NULL)),
    CONSTRAINT k_syntax_at_check CHECK (((state <> 'documented'::text) OR (passage IS NOT NULL))),
    CONSTRAINT k_syntax_at_effect_check CHECK ((effect = ANY (ARRAY['enforced'::text, 'parsed_ignored'::text, 'read_back_changed'::text, 'as_written'::text]))),
    CONSTRAINT k_syntax_at_effect_check2 CHECK (((effect IS NULL) OR accepted)),
    CONSTRAINT k_syntax_at_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT k_syntax_at_state_check CHECK ((state = ANY (ARRAY['proven'::text, 'documented'::text, 'contradicted'::text, 'absent'::text]))),
    CONSTRAINT k_syntax_at_state_check1_check CHECK ((state <> 'absent'::text)),
    CONSTRAINT k_syntax_at_state_check2 CHECK (((state <> 'proven'::text) OR (probe_run IS NOT NULL))),
    CONSTRAINT k_syntax_at_state_check3 CHECK (((state <> 'contradicted'::text) OR ((passage IS NOT NULL) AND (probe_run IS NOT NULL)))),
    CONSTRAINT k_syntax_at_superseded_by_check CHECK ((superseded_by IS DISTINCT FROM id))
);


ALTER TABLE engine_mysql.k_syntax_at OWNER TO engine_mysql_owner;

--
-- Name: TABLE k_syntax_at; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.k_syntax_at IS 'a statement or clause as of one build, accepted or refused by the build''s own server, and its effect';


--
-- Name: COLUMN k_syntax_at.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_syntax_at.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN k_syntax_at.subject; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_syntax_at.subject IS 'the subject it is a fact of (knowledge.subjects)';


--
-- Name: COLUMN k_syntax_at.build; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_syntax_at.build IS 'the build it is a fact of';


--
-- Name: COLUMN k_syntax_at.state; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_syntax_at.state IS 'proven: the build''s own server said so; documented: only a document says so; contradicted: a document says otherwise, the server''s value kept here; absent: a complete harvest of the build does not list it';


--
-- Name: COLUMN k_syntax_at.written_by; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_syntax_at.written_by IS 'the refresher''s stage run that wrote it';


--
-- Name: COLUMN k_syntax_at.harvest; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_syntax_at.harvest IS 'the harvest that listed it, or, when absent, the complete harvest that did not';


--
-- Name: COLUMN k_syntax_at.passage; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_syntax_at.passage IS 'the passage that documents it, or contradicts the server';


--
-- Name: COLUMN k_syntax_at.superseded_by; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_syntax_at.superseded_by IS 'the newer row that replaces it; NULL for the fact in force';


--
-- Name: COLUMN k_syntax_at.accepted; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_syntax_at.accepted IS 'true when the build''s server accepts it; false when it refuses it (a refusal is a fact too, so syntax is never absent)';


--
-- Name: COLUMN k_syntax_at.effect; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_syntax_at.effect IS 'for one accepted: enforced; parsed and ignored (a CHECK constraint before 8.0.16); read back changed; read back as written';


--
-- Name: COLUMN k_syntax_at.probe_run; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_syntax_at.probe_run IS 'the probe run that sent it and read the result back';


--
-- Name: k_sys_config_at; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.k_sys_config_at (
    id uuid DEFAULT uuidv7() NOT NULL,
    subject uuid NOT NULL,
    build uuid NOT NULL,
    state text NOT NULL,
    written_by uuid NOT NULL,
    harvest uuid,
    passage uuid,
    superseded_by uuid,
    default_value text,
    CONSTRAINT k_sys_config_at_check CHECK (((state <> 'documented'::text) OR (passage IS NOT NULL))),
    CONSTRAINT k_sys_config_at_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT k_sys_config_at_state_check CHECK ((state = ANY (ARRAY['proven'::text, 'documented'::text, 'contradicted'::text, 'absent'::text]))),
    CONSTRAINT k_sys_config_at_state_check2 CHECK (((state <> ALL (ARRAY['proven'::text, 'absent'::text])) OR (harvest IS NOT NULL))),
    CONSTRAINT k_sys_config_at_state_check3 CHECK (((state <> 'contradicted'::text) OR ((passage IS NOT NULL) AND (harvest IS NOT NULL)))),
    CONSTRAINT k_sys_config_at_state_check4 CHECK (((state = 'absent'::text) = (default_value IS NULL))),
    CONSTRAINT k_sys_config_at_superseded_by_check CHECK ((superseded_by IS DISTINCT FROM id))
);


ALTER TABLE engine_mysql.k_sys_config_at OWNER TO engine_mysql_owner;

--
-- Name: TABLE k_sys_config_at; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.k_sys_config_at IS 'a setting of the sys schema as a fresh server of one build ships it';


--
-- Name: COLUMN k_sys_config_at.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_sys_config_at.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN k_sys_config_at.subject; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_sys_config_at.subject IS 'the subject it is a fact of (knowledge.subjects)';


--
-- Name: COLUMN k_sys_config_at.build; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_sys_config_at.build IS 'the build it is a fact of';


--
-- Name: COLUMN k_sys_config_at.state; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_sys_config_at.state IS 'proven: the build''s own server said so; documented: only a document says so; contradicted: a document says otherwise, the server''s value kept here; absent: a complete harvest of the build does not list it';


--
-- Name: COLUMN k_sys_config_at.written_by; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_sys_config_at.written_by IS 'the refresher''s stage run that wrote it';


--
-- Name: COLUMN k_sys_config_at.harvest; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_sys_config_at.harvest IS 'the harvest that listed it, or, when absent, the complete harvest that did not';


--
-- Name: COLUMN k_sys_config_at.passage; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_sys_config_at.passage IS 'the passage that documents it, or contradicts the server';


--
-- Name: COLUMN k_sys_config_at.superseded_by; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_sys_config_at.superseded_by IS 'the newer row that replaces it; NULL for the fact in force';


--
-- Name: COLUMN k_sys_config_at.default_value; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_sys_config_at.default_value IS 'its value on a fresh server (sys.sys_config.value); the subject is its variable';


--
-- Name: k_time_zones_at; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.k_time_zones_at (
    id uuid DEFAULT uuidv7() NOT NULL,
    subject uuid NOT NULL,
    build uuid NOT NULL,
    state text NOT NULL,
    written_by uuid NOT NULL,
    harvest uuid,
    passage uuid,
    superseded_by uuid,
    uses_leap_seconds boolean,
    CONSTRAINT k_time_zones_at_check CHECK (((state <> 'documented'::text) OR (passage IS NOT NULL))),
    CONSTRAINT k_time_zones_at_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT k_time_zones_at_state_check CHECK ((state = ANY (ARRAY['proven'::text, 'documented'::text, 'contradicted'::text, 'absent'::text]))),
    CONSTRAINT k_time_zones_at_state_check2 CHECK (((state <> ALL (ARRAY['proven'::text, 'absent'::text])) OR (harvest IS NOT NULL))),
    CONSTRAINT k_time_zones_at_state_check3 CHECK (((state <> 'contradicted'::text) OR ((passage IS NOT NULL) AND (harvest IS NOT NULL)))),
    CONSTRAINT k_time_zones_at_state_check4 CHECK (((state <> 'absent'::text) OR (uses_leap_seconds IS NULL))),
    CONSTRAINT k_time_zones_at_superseded_by_check CHECK ((superseded_by IS DISTINCT FROM id))
);


ALTER TABLE engine_mysql.k_time_zones_at OWNER TO engine_mysql_owner;

--
-- Name: TABLE k_time_zones_at; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.k_time_zones_at IS 'a named time zone as of one build: loaded on a fresh server or not';


--
-- Name: COLUMN k_time_zones_at.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_time_zones_at.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN k_time_zones_at.subject; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_time_zones_at.subject IS 'the subject it is a fact of (knowledge.subjects)';


--
-- Name: COLUMN k_time_zones_at.build; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_time_zones_at.build IS 'the build it is a fact of';


--
-- Name: COLUMN k_time_zones_at.state; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_time_zones_at.state IS 'proven: the build''s own server said so; documented: only a document says so; contradicted: a document says otherwise, the server''s value kept here; absent: a complete harvest of the build does not list it';


--
-- Name: COLUMN k_time_zones_at.written_by; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_time_zones_at.written_by IS 'the refresher''s stage run that wrote it';


--
-- Name: COLUMN k_time_zones_at.harvest; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_time_zones_at.harvest IS 'the harvest that listed it, or, when absent, the complete harvest that did not';


--
-- Name: COLUMN k_time_zones_at.passage; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_time_zones_at.passage IS 'the passage that documents it, or contradicts the server';


--
-- Name: COLUMN k_time_zones_at.superseded_by; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_time_zones_at.superseded_by IS 'the newer row that replaces it; NULL for the fact in force';


--
-- Name: COLUMN k_time_zones_at.uses_leap_seconds; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_time_zones_at.uses_leap_seconds IS 'its Use_leap_seconds in mysql.time_zone on a fresh server; NULL where not read';


--
-- Name: k_types_at; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.k_types_at (
    id uuid DEFAULT uuidv7() NOT NULL,
    subject uuid NOT NULL,
    build uuid NOT NULL,
    state text NOT NULL,
    written_by uuid NOT NULL,
    harvest uuid,
    passage uuid,
    superseded_by uuid,
    deprecated boolean,
    stored_as text,
    probe_run uuid,
    CONSTRAINT k_types_at_check CHECK (((state <> 'documented'::text) OR (passage IS NOT NULL))),
    CONSTRAINT k_types_at_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT k_types_at_state_check CHECK ((state = ANY (ARRAY['proven'::text, 'documented'::text, 'contradicted'::text, 'absent'::text]))),
    CONSTRAINT k_types_at_state_check2 CHECK (((state <> ALL (ARRAY['proven'::text, 'absent'::text])) OR (num_nonnulls(harvest, probe_run) >= 1))),
    CONSTRAINT k_types_at_state_check3 CHECK (((state <> 'contradicted'::text) OR ((passage IS NOT NULL) AND (num_nonnulls(harvest, probe_run) >= 1)))),
    CONSTRAINT k_types_at_state_check4 CHECK (((state <> 'absent'::text) OR (num_nonnulls(deprecated, stored_as) = 0))),
    CONSTRAINT k_types_at_superseded_by_check CHECK ((superseded_by IS DISTINCT FROM id))
);


ALTER TABLE engine_mysql.k_types_at OWNER TO engine_mysql_owner;

--
-- Name: TABLE k_types_at; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.k_types_at IS 'a data type as of one build: there or not, deprecated or not, and what it is read back as';


--
-- Name: COLUMN k_types_at.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_types_at.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN k_types_at.subject; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_types_at.subject IS 'the subject it is a fact of (knowledge.subjects)';


--
-- Name: COLUMN k_types_at.build; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_types_at.build IS 'the build it is a fact of';


--
-- Name: COLUMN k_types_at.state; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_types_at.state IS 'proven: the build''s own server said so; documented: only a document says so; contradicted: a document says otherwise, the server''s value kept here; absent: a complete harvest of the build does not list it';


--
-- Name: COLUMN k_types_at.written_by; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_types_at.written_by IS 'the refresher''s stage run that wrote it';


--
-- Name: COLUMN k_types_at.harvest; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_types_at.harvest IS 'the harvest that listed it, or, when absent, the complete harvest that did not';


--
-- Name: COLUMN k_types_at.passage; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_types_at.passage IS 'the passage that documents it, or contradicts the server';


--
-- Name: COLUMN k_types_at.superseded_by; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_types_at.superseded_by IS 'the newer row that replaces it; NULL for the fact in force';


--
-- Name: COLUMN k_types_at.deprecated; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_types_at.deprecated IS 'true when the build warns it is deprecated; NULL where nothing says';


--
-- Name: COLUMN k_types_at.stored_as; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_types_at.stored_as IS 'what SHOW CREATE TABLE gives back for a column of it (a synonym read back as another type); NULL when the same';


--
-- Name: COLUMN k_types_at.probe_run; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_types_at.probe_run IS 'the probe run that made a column of it and read it back';


--
-- Name: k_units_at; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.k_units_at (
    id uuid DEFAULT uuidv7() NOT NULL,
    subject uuid NOT NULL,
    build uuid NOT NULL,
    state text NOT NULL,
    written_by uuid NOT NULL,
    harvest uuid,
    passage uuid,
    superseded_by uuid,
    unit_type text,
    conversion_factor text,
    description text,
    CONSTRAINT k_units_at_check CHECK (((state <> 'documented'::text) OR (passage IS NOT NULL))),
    CONSTRAINT k_units_at_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT k_units_at_state_check CHECK ((state = ANY (ARRAY['proven'::text, 'documented'::text, 'contradicted'::text, 'absent'::text]))),
    CONSTRAINT k_units_at_state_check2 CHECK (((state <> ALL (ARRAY['proven'::text, 'absent'::text])) OR (harvest IS NOT NULL))),
    CONSTRAINT k_units_at_state_check3 CHECK (((state <> 'contradicted'::text) OR ((passage IS NOT NULL) AND (harvest IS NOT NULL)))),
    CONSTRAINT k_units_at_state_check4 CHECK (((state = 'absent'::text) = (unit_type IS NULL))),
    CONSTRAINT k_units_at_state_check5 CHECK (((state <> 'absent'::text) OR (num_nonnulls(conversion_factor, description) = 0))),
    CONSTRAINT k_units_at_superseded_by_check CHECK ((superseded_by IS DISTINCT FROM id))
);


ALTER TABLE engine_mysql.k_units_at OWNER TO engine_mysql_owner;

--
-- Name: TABLE k_units_at; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.k_units_at IS 'a unit of measure as of one build (8.0 and later), with its conversion factor';


--
-- Name: COLUMN k_units_at.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_units_at.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN k_units_at.subject; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_units_at.subject IS 'the subject it is a fact of (knowledge.subjects)';


--
-- Name: COLUMN k_units_at.build; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_units_at.build IS 'the build it is a fact of';


--
-- Name: COLUMN k_units_at.state; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_units_at.state IS 'proven: the build''s own server said so; documented: only a document says so; contradicted: a document says otherwise, the server''s value kept here; absent: a complete harvest of the build does not list it';


--
-- Name: COLUMN k_units_at.written_by; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_units_at.written_by IS 'the refresher''s stage run that wrote it';


--
-- Name: COLUMN k_units_at.harvest; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_units_at.harvest IS 'the harvest that listed it, or, when absent, the complete harvest that did not';


--
-- Name: COLUMN k_units_at.passage; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_units_at.passage IS 'the passage that documents it, or contradicts the server';


--
-- Name: COLUMN k_units_at.superseded_by; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_units_at.superseded_by IS 'the newer row that replaces it; NULL for the fact in force';


--
-- Name: COLUMN k_units_at.unit_type; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_units_at.unit_type IS 'UNIT_TYPE as the build gives it (LINEAR); the subject is its UNIT_NAME';


--
-- Name: COLUMN k_units_at.conversion_factor; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_units_at.conversion_factor IS 'CONVERSION_FACTOR to the metre, exactly as the build prints it';


--
-- Name: COLUMN k_units_at.description; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_units_at.description IS 'DESCRIPTION as the build gives it';


--
-- Name: k_variables_at; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.k_variables_at (
    id uuid DEFAULT uuidv7() NOT NULL,
    subject uuid NOT NULL,
    build uuid NOT NULL,
    state text NOT NULL,
    written_by uuid NOT NULL,
    harvest uuid,
    passage uuid,
    superseded_by uuid,
    default_global text,
    default_session text,
    per_server boolean,
    scope text,
    min_value text,
    max_value text,
    value_source text,
    set_global_run uuid,
    set_session_run uuid,
    persist_only_run uuid,
    deprecated boolean,
    deprecation_run uuid,
    data_type text,
    documentation text,
    CONSTRAINT k_variables_at_check CHECK (((state <> 'documented'::text) OR (passage IS NOT NULL))),
    CONSTRAINT k_variables_at_data_type_check CHECK ((data_type = ANY (ARRAY['Integer'::text, 'Numeric'::text, 'String'::text, 'Enumeration'::text, 'Boolean'::text, 'Set'::text]))),
    CONSTRAINT k_variables_at_deprecation_run_check CHECK (((deprecation_run IS NULL) OR (deprecated IS NOT NULL))),
    CONSTRAINT k_variables_at_documentation_check CHECK ((length(documentation) >= 1)),
    CONSTRAINT k_variables_at_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT k_variables_at_scope_check CHECK ((scope = ANY (ARRAY['global'::text, 'session'::text, 'both'::text, 'unknown'::text]))),
    CONSTRAINT k_variables_at_state_check CHECK ((state = ANY (ARRAY['proven'::text, 'documented'::text, 'contradicted'::text, 'absent'::text]))),
    CONSTRAINT k_variables_at_state_check2 CHECK (((state <> ALL (ARRAY['proven'::text, 'absent'::text])) OR (harvest IS NOT NULL))),
    CONSTRAINT k_variables_at_state_check3 CHECK (((state <> 'contradicted'::text) OR ((passage IS NOT NULL) AND (harvest IS NOT NULL)))),
    CONSTRAINT k_variables_at_state_check4 CHECK (((state <> 'absent'::text) OR (num_nonnulls(default_global, default_session, scope, set_global_run, set_session_run, persist_only_run, deprecated, deprecation_run, data_type, documentation) = 0))),
    CONSTRAINT k_variables_at_state_check5 CHECK (((state = 'absent'::text) OR (scope IS NOT NULL))),
    CONSTRAINT k_variables_at_superseded_by_check CHECK ((superseded_by IS DISTINCT FROM id)),
    CONSTRAINT k_variables_at_value_source_check CHECK ((length(value_source) >= 1))
);


ALTER TABLE engine_mysql.k_variables_at OWNER TO engine_mysql_owner;

--
-- Name: TABLE k_variables_at; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.k_variables_at IS 'a system variable as of one build: its defaults, scope, range, where its value comes from, and the probe runs that proved whether it changes while the server runs';


--
-- Name: COLUMN k_variables_at.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_variables_at.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN k_variables_at.subject; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_variables_at.subject IS 'the system variable (knowledge.subjects)';


--
-- Name: COLUMN k_variables_at.build; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_variables_at.build IS 'the build it is a fact of';


--
-- Name: COLUMN k_variables_at.state; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_variables_at.state IS 'proven: the build''s own server said so; documented: only a document says so; contradicted: a document says otherwise, the server''s value kept here; absent: a complete harvest of the build does not list it';


--
-- Name: COLUMN k_variables_at.written_by; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_variables_at.written_by IS 'the refresher''s stage run that wrote it';


--
-- Name: COLUMN k_variables_at.harvest; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_variables_at.harvest IS 'the harvest that listed it, or, when absent, the complete harvest that did not';


--
-- Name: COLUMN k_variables_at.passage; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_variables_at.passage IS 'the passage that documents it, or contradicts the server';


--
-- Name: COLUMN k_variables_at.superseded_by; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_variables_at.superseded_by IS 'the newer row that replaces it; NULL for the fact in force';


--
-- Name: COLUMN k_variables_at.default_global; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_variables_at.default_global IS 'its global value on a fresh server of the build, exactly as SHOW GLOBAL VARIABLES gives it; NULL for a session-only variable';


--
-- Name: COLUMN k_variables_at.default_session; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_variables_at.default_session IS 'its session value on a fresh server, exactly as SHOW SESSION VARIABLES gives it';


--
-- Name: COLUMN k_variables_at.per_server; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_variables_at.per_server IS 'true when two fresh servers of the build gave different values (the host''s name, the server''s uuid, a file named after it, the time): each server''s own, not a default';


--
-- Name: COLUMN k_variables_at.scope; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_variables_at.scope IS 'global, session or both, by the server''s answers to SET GLOBAL and SET SESSION; unknown where both answer read only and the server cannot tell (5.7)';


--
-- Name: COLUMN k_variables_at.min_value; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_variables_at.min_value IS 'its minimum, from performance_schema.variables_info (8.0 and later); NULL where the server states none';


--
-- Name: COLUMN k_variables_at.max_value; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_variables_at.max_value IS 'its maximum, likewise';


--
-- Name: COLUMN k_variables_at.value_source; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_variables_at.value_source IS 'where its value came from on the fresh server (COMPILED, GLOBAL, COMMAND_LINE...), from performance_schema.variables_info; NULL on 5.7';


--
-- Name: COLUMN k_variables_at.set_global_run; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_variables_at.set_global_run IS 'the probe run of SET GLOBAL to its own value: accepted means it changes while the server runs';


--
-- Name: COLUMN k_variables_at.set_session_run; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_variables_at.set_session_run IS 'the probe run of SET SESSION to its own value';


--
-- Name: COLUMN k_variables_at.persist_only_run; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_variables_at.persist_only_run IS 'for a read-only variable on 8.0 and later, the probe run of SET PERSIST_ONLY to its own value: accepted means it may be set for the next start';


--
-- Name: COLUMN k_variables_at.deprecated; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_variables_at.deprecated IS 'true when setting it makes the build warn it is deprecated (warning 1287); NULL until probed';


--
-- Name: COLUMN k_variables_at.deprecation_run; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_variables_at.deprecation_run IS 'the probe run that set it and read the warnings back';


--
-- Name: COLUMN k_variables_at.data_type; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_variables_at.data_type IS 'its type as the build declares it (performance_schema.variables_metadata.DATA_TYPE, 9.7 and later): Integer, Numeric, String, Enumeration, Boolean or Set; NULL where the build does not say';


--
-- Name: COLUMN k_variables_at.documentation; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_variables_at.documentation IS 'what it does, as the build documents it (variables_metadata.DOCUMENTATION, 9.7 and later); NULL where the build does not say';


--
-- Name: libraries; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.libraries (
    id uuid NOT NULL,
    design uuid NOT NULL,
    language text DEFAULT 'JAVASCRIPT'::text NOT NULL,
    source text NOT NULL,
    sql_mode text NOT NULL,
    CONSTRAINT libraries_language_check CHECK ((language = 'JAVASCRIPT'::text))
);


ALTER TABLE engine_mysql.libraries OWNER TO engine_mysql_owner;

--
-- Name: TABLE libraries; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.libraries IS 'a JavaScript library of a database (CREATE LIBRARY, 9.7): its language, source as the server holds it, and the SQL mode it was made under; the routines that use it name it as a cortex dependency (library).';


--
-- Name: COLUMN libraries.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.libraries.id IS 'its cortex object';


--
-- Name: COLUMN libraries.design; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.libraries.design IS 'the design';


--
-- Name: COLUMN libraries.language; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.libraries.language IS 'LANGUAGE';


--
-- Name: COLUMN libraries.source; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.libraries.source IS 'its source between AS $$ and $$, exactly as the server holds it';


--
-- Name: COLUMN libraries.sql_mode; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.libraries.sql_mode IS 'the SQL mode it was made under';


--
-- Name: loadable_functions; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.loadable_functions (
    id uuid NOT NULL,
    design uuid NOT NULL,
    returns text NOT NULL,
    aggregate boolean DEFAULT false NOT NULL,
    library text NOT NULL,
    CONSTRAINT loadable_functions_library_check CHECK ((length(library) >= 1)),
    CONSTRAINT loadable_functions_returns_check CHECK ((returns = ANY (ARRAY['STRING'::text, 'INTEGER'::text, 'REAL'::text, 'DECIMAL'::text])))
);


ALTER TABLE engine_mysql.loadable_functions OWNER TO engine_mysql_owner;

--
-- Name: TABLE loadable_functions; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.loadable_functions IS 'a loadable function installed on the server (CREATE FUNCTION ... SONAME): what it returns and the library it is in.';


--
-- Name: COLUMN loadable_functions.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.loadable_functions.id IS 'its cortex object';


--
-- Name: COLUMN loadable_functions.design; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.loadable_functions.design IS 'the design';


--
-- Name: COLUMN loadable_functions.returns; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.loadable_functions.returns IS 'RETURNS';


--
-- Name: COLUMN loadable_functions.aggregate; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.loadable_functions.aggregate IS 'AGGREGATE';


--
-- Name: COLUMN loadable_functions.library; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.loadable_functions.library IS 'SONAME, the library file';


--
-- Name: partitionings; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.partitionings (
    id uuid NOT NULL,
    design uuid NOT NULL,
    method text NOT NULL,
    expression text,
    key_algorithm integer,
    partition_count integer,
    sub_method text,
    sub_expression text,
    sub_key_algorithm integer,
    subpartition_count integer,
    CONSTRAINT partitionings_check CHECK ((((sub_method IS NULL) = (sub_expression IS NULL)) OR (sub_method ~~ '%KEY'::text))),
    CONSTRAINT partitionings_key_algorithm_check CHECK ((key_algorithm = ANY (ARRAY[1, 2]))),
    CONSTRAINT partitionings_method_check CHECK ((method = ANY (ARRAY['RANGE'::text, 'RANGE COLUMNS'::text, 'LIST'::text, 'LIST COLUMNS'::text, 'HASH'::text, 'LINEAR HASH'::text, 'KEY'::text, 'LINEAR KEY'::text]))),
    CONSTRAINT partitionings_partition_count_check CHECK ((partition_count >= 1)),
    CONSTRAINT partitionings_sub_key_algorithm_check CHECK ((sub_key_algorithm = ANY (ARRAY[1, 2]))),
    CONSTRAINT partitionings_sub_method_check CHECK ((sub_method = ANY (ARRAY['HASH'::text, 'LINEAR HASH'::text, 'KEY'::text, 'LINEAR KEY'::text]))),
    CONSTRAINT partitionings_subpartition_count_check CHECK ((subpartition_count >= 1))
);


ALTER TABLE engine_mysql.partitionings OWNER TO engine_mysql_owner;

--
-- Name: TABLE partitionings; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.partitionings IS 'how a table is partitioned, and its subpartitions: one row per partitioned table, with the same id as the table.';


--
-- Name: COLUMN partitionings.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.partitionings.id IS 'its table''s cortex object';


--
-- Name: COLUMN partitionings.design; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.partitionings.design IS 'the design';


--
-- Name: COLUMN partitionings.method; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.partitionings.method IS 'PARTITION BY';


--
-- Name: COLUMN partitionings.expression; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.partitionings.expression IS 'the expression or column list it partitions by, as the server writes it';


--
-- Name: COLUMN partitionings.key_algorithm; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.partitionings.key_algorithm IS 'ALGORITHM of a KEY partitioning, where written';


--
-- Name: COLUMN partitionings.partition_count; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.partitionings.partition_count IS 'PARTITIONS n, where the server writes the count and not each partition';


--
-- Name: COLUMN partitionings.sub_method; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.partitionings.sub_method IS 'SUBPARTITION BY, where written';


--
-- Name: COLUMN partitionings.sub_expression; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.partitionings.sub_expression IS 'what it subpartitions by';


--
-- Name: COLUMN partitionings.sub_key_algorithm; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.partitionings.sub_key_algorithm IS 'ALGORITHM of a KEY subpartitioning, where written';


--
-- Name: COLUMN partitionings.subpartition_count; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.partitionings.subpartition_count IS 'SUBPARTITIONS n, where written';


--
-- Name: partitions; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.partitions (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    partitioning uuid NOT NULL,
    parent uuid,
    "position" integer NOT NULL,
    name text NOT NULL,
    "values" text,
    engine text,
    comment text,
    data_directory text,
    index_directory text,
    max_rows bigint,
    min_rows bigint,
    tablespace text,
    flavor_options jsonb DEFAULT '{}'::jsonb NOT NULL,
    CONSTRAINT partitions_flavor_options_check CHECK ((jsonb_typeof(flavor_options) = 'object'::text)),
    CONSTRAINT partitions_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT partitions_name_check CHECK ((length(name) >= 1)),
    CONSTRAINT partitions_position_check CHECK (("position" >= 1))
);


ALTER TABLE engine_mysql.partitions OWNER TO engine_mysql_owner;

--
-- Name: TABLE partitions; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.partitions IS 'the partitions of a partitioned table in order, and each one''s subpartitions under it, with the options each writes.';


--
-- Name: COLUMN partitions.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.partitions.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN partitions.design; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.partitions.design IS 'the design';


--
-- Name: COLUMN partitions.partitioning; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.partitions.partitioning IS 'the table''s partitioning';


--
-- Name: COLUMN partitions.parent; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.partitions.parent IS 'for a subpartition, its partition; NULL for a partition';


--
-- Name: COLUMN partitions."position"; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.partitions."position" IS 'its place among its siblings, as the server orders them';


--
-- Name: COLUMN partitions.name; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.partitions.name IS 'as the server names it (p0)';


--
-- Name: COLUMN partitions."values"; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.partitions."values" IS 'VALUES LESS THAN (...) or VALUES IN (...), as written; NULL for HASH and KEY';


--
-- Name: COLUMN partitions.engine; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.partitions.engine IS 'ENGINE, where written';


--
-- Name: COLUMN partitions.comment; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.partitions.comment IS 'COMMENT, where written';


--
-- Name: COLUMN partitions.data_directory; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.partitions.data_directory IS 'DATA DIRECTORY, where written';


--
-- Name: COLUMN partitions.index_directory; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.partitions.index_directory IS 'INDEX DIRECTORY, where written';


--
-- Name: COLUMN partitions.max_rows; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.partitions.max_rows IS 'MAX_ROWS, where written';


--
-- Name: COLUMN partitions.min_rows; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.partitions.min_rows IS 'MIN_ROWS, where written';


--
-- Name: COLUMN partitions.tablespace; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.partitions.tablespace IS 'TABLESPACE, where written';


--
-- Name: COLUMN partitions.flavor_options; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.partitions.flavor_options IS 'what only its flavor says of it, by the keys its flavor declares';


--
-- Name: plugins; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.plugins (
    id uuid NOT NULL,
    design uuid NOT NULL,
    library text NOT NULL,
    load_option text DEFAULT 'ON'::text NOT NULL,
    installed_by text NOT NULL,
    CONSTRAINT plugins_installed_by_check CHECK ((installed_by = ANY (ARRAY['install_plugin'::text, 'plugin_load'::text]))),
    CONSTRAINT plugins_library_check CHECK ((length(library) >= 1)),
    CONSTRAINT plugins_load_option_check CHECK ((load_option = ANY (ARRAY['ON'::text, 'OFF'::text, 'FORCE'::text, 'FORCE_PLUS_PERMANENT'::text])))
);


ALTER TABLE engine_mysql.plugins OWNER TO engine_mysql_owner;

--
-- Name: TABLE plugins; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.plugins IS 'a plugin installed on the instance (INSTALL PLUGIN, in mysql.plugin; or loaded at start with --plugin-load), named as installed; a plugin the build ships compiled in is knowledge (engine_mysql.k_plugins_at)';


--
-- Name: COLUMN plugins.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.plugins.id IS 'its cortex object';


--
-- Name: COLUMN plugins.design; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.plugins.design IS 'the design';


--
-- Name: COLUMN plugins.library; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.plugins.library IS 'SONAME, the library file it is loaded from (mysql.plugin.dl)';


--
-- Name: COLUMN plugins.load_option; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.plugins.load_option IS 'how the server loads it at start (INFORMATION_SCHEMA.PLUGINS.LOAD_OPTION): ON, OFF, FORCE or FORCE_PLUS_PERMANENT';


--
-- Name: COLUMN plugins.installed_by; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.plugins.installed_by IS 'install_plugin: INSTALL PLUGIN, kept in mysql.plugin; plugin_load: the --plugin-load or --plugin-load-add option';


--
-- Name: privileges; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.privileges (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    grantee uuid NOT NULL,
    privilege text NOT NULL,
    level text NOT NULL,
    database_name text,
    object uuid,
    object_name text,
    routine_kind text,
    column_name text,
    proxied uuid,
    grant_option boolean DEFAULT false NOT NULL,
    proxied_user text,
    proxied_host text,
    CONSTRAINT privileges_check CHECK (((level = ANY (ARRAY['global'::text, 'proxy'::text])) = (database_name IS NULL))),
    CONSTRAINT privileges_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT privileges_level_check CHECK ((level = ANY (ARRAY['global'::text, 'database'::text, 'table'::text, 'column'::text, 'routine'::text, 'proxy'::text]))),
    CONSTRAINT privileges_level_check2 CHECK (((level = ANY (ARRAY['table'::text, 'column'::text, 'routine'::text])) = (object_name IS NOT NULL))),
    CONSTRAINT privileges_level_check3 CHECK (((level = 'column'::text) = (column_name IS NOT NULL))),
    CONSTRAINT privileges_level_check4 CHECK (((level = 'routine'::text) = (routine_kind IS NOT NULL))),
    CONSTRAINT privileges_privilege_check CHECK ((privilege ~ '^[A-Z][A-Z0-9_ ]*$'::text)),
    CONSTRAINT privileges_proxy_target_check CHECK (
CASE
    WHEN (level = 'proxy'::text) THEN ((num_nonnulls(proxied, proxied_user) = 1) AND ((proxied_host IS NULL) = (proxied_user IS NULL)))
    ELSE (num_nonnulls(proxied, proxied_user, proxied_host) = 0)
END),
    CONSTRAINT privileges_routine_kind_check CHECK ((routine_kind = ANY (ARRAY['PROCEDURE'::text, 'FUNCTION'::text])))
);


ALTER TABLE engine_mysql.privileges OWNER TO engine_mysql_owner;

--
-- Name: TABLE privileges; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.privileges IS 'one privilege granted to an account or role, at its level: the server (*.*), a database, a table, a column of it, a routine, or a proxied account; with GRANT OPTION. Static and dynamic privileges by name.';


--
-- Name: COLUMN privileges.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.privileges.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN privileges.design; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.privileges.design IS 'the design';


--
-- Name: COLUMN privileges.grantee; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.privileges.grantee IS 'the account or role';


--
-- Name: COLUMN privileges.privilege; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.privileges.privilege IS 'as the server names it (SELECT, ALTER ROUTINE, BACKUP_ADMIN)';


--
-- Name: COLUMN privileges.level; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.privileges.level IS 'where it is granted';


--
-- Name: COLUMN privileges.database_name; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.privileges.database_name IS 'the database, at the database, table, column and routine levels, as written (wildcards allowed at the database level)';


--
-- Name: COLUMN privileges.object; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.privileges.object IS 'the table or routine of the design it is granted on; NULL where it names one outside the design';


--
-- Name: COLUMN privileges.object_name; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.privileges.object_name IS 'the table or routine''s name, as written, at those levels';


--
-- Name: COLUMN privileges.routine_kind; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.privileges.routine_kind IS 'at the routine level, which kind of routine it names';


--
-- Name: COLUMN privileges.column_name; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.privileges.column_name IS 'the column, at the column level';


--
-- Name: COLUMN privileges.proxied; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.privileges.proxied IS 'the account a PROXY privilege lets it act as';


--
-- Name: COLUMN privileges.grant_option; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.privileges.grant_option IS 'WITH GRANT OPTION';


--
-- Name: COLUMN privileges.proxied_user; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.privileges.proxied_user IS 'for a PROXY privilege naming an account not in the design, its user name; NULL otherwise';


--
-- Name: COLUMN privileges.proxied_host; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.privileges.proxied_host IS 'for a PROXY privilege naming an account not in the design, its host; NULL otherwise';


--
-- Name: replication_channels; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.replication_channels (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    instance uuid NOT NULL,
    channel_name text DEFAULT ''::text NOT NULL,
    host text,
    port integer,
    user_name text,
    network_interface text,
    network_namespace text,
    auto_position boolean DEFAULT false NOT NULL,
    ssl_allowed text,
    ssl_ca_file text,
    ssl_ca_path text,
    ssl_certificate text,
    ssl_cipher text,
    ssl_key text,
    ssl_verify_server_certificate boolean,
    ssl_crl_file text,
    ssl_crl_path text,
    tls_version text,
    tls_ciphersuites text,
    public_key_path text,
    get_public_key boolean,
    connection_retry_interval integer,
    connection_retry_count bigint,
    heartbeat_interval numeric(10,3),
    compression_algorithms text,
    zstd_compression_level integer,
    source_connection_auto_failover boolean,
    gtid_only boolean,
    desired_delay integer,
    privilege_checks_user text,
    require_row_format boolean,
    require_table_primary_key_check text,
    assign_gtids_to_anonymous_transactions text,
    CONSTRAINT replication_channels_assign_gtids_to_anonymous_transactio_check CHECK ((assign_gtids_to_anonymous_transactions ~ '^(OFF|LOCAL|[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})$'::text)),
    CONSTRAINT replication_channels_connection_retry_count_check CHECK ((connection_retry_count >= 0)),
    CONSTRAINT replication_channels_connection_retry_interval_check CHECK ((connection_retry_interval >= 0)),
    CONSTRAINT replication_channels_desired_delay_check CHECK ((desired_delay >= 0)),
    CONSTRAINT replication_channels_heartbeat_interval_check CHECK ((heartbeat_interval >= (0)::numeric)),
    CONSTRAINT replication_channels_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT replication_channels_port_check CHECK (((port >= 0) AND (port <= 65535))),
    CONSTRAINT replication_channels_require_table_primary_key_check_check CHECK ((require_table_primary_key_check = ANY (ARRAY['STREAM'::text, 'ON'::text, 'OFF'::text, 'GENERATE'::text]))),
    CONSTRAINT replication_channels_ssl_allowed_check CHECK ((ssl_allowed = ANY (ARRAY['YES'::text, 'NO'::text, 'IGNORED'::text])))
);


ALTER TABLE engine_mysql.replication_channels OWNER TO engine_mysql_owner;

--
-- Name: TABLE replication_channels; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.replication_channels IS 'a replication channel of the instance (CHANGE REPLICATION SOURCE TO, CHANGE MASTER TO on 5.7, FOR CHANNEL): its source and how it connects and applies, as performance_schema.replication_connection_configuration and replication_applier_configuration give it; never its password';


--
-- Name: COLUMN replication_channels.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_channels.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN replication_channels.design; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_channels.design IS 'the design';


--
-- Name: COLUMN replication_channels.instance; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_channels.instance IS 'the instance that replicates';


--
-- Name: COLUMN replication_channels.channel_name; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_channels.channel_name IS 'FOR CHANNEL; empty for the default channel';


--
-- Name: COLUMN replication_channels.host; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_channels.host IS 'SOURCE_HOST';


--
-- Name: COLUMN replication_channels.port; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_channels.port IS 'SOURCE_PORT';


--
-- Name: COLUMN replication_channels.user_name; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_channels.user_name IS 'SOURCE_USER; its SOURCE_PASSWORD is never kept';


--
-- Name: COLUMN replication_channels.network_interface; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_channels.network_interface IS 'SOURCE_BIND';


--
-- Name: COLUMN replication_channels.network_namespace; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_channels.network_namespace IS 'NETWORK_NAMESPACE (8.0 and later)';


--
-- Name: COLUMN replication_channels.auto_position; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_channels.auto_position IS 'SOURCE_AUTO_POSITION: GTID auto-positioning';


--
-- Name: COLUMN replication_channels.ssl_allowed; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_channels.ssl_allowed IS 'SOURCE_SSL: YES, NO, or IGNORED where the server has no SSL';


--
-- Name: COLUMN replication_channels.ssl_ca_file; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_channels.ssl_ca_file IS 'SOURCE_SSL_CA';


--
-- Name: COLUMN replication_channels.ssl_ca_path; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_channels.ssl_ca_path IS 'SOURCE_SSL_CAPATH';


--
-- Name: COLUMN replication_channels.ssl_certificate; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_channels.ssl_certificate IS 'SOURCE_SSL_CERT';


--
-- Name: COLUMN replication_channels.ssl_cipher; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_channels.ssl_cipher IS 'SOURCE_SSL_CIPHER';


--
-- Name: COLUMN replication_channels.ssl_key; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_channels.ssl_key IS 'SOURCE_SSL_KEY';


--
-- Name: COLUMN replication_channels.ssl_verify_server_certificate; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_channels.ssl_verify_server_certificate IS 'SOURCE_SSL_VERIFY_SERVER_CERT';


--
-- Name: COLUMN replication_channels.ssl_crl_file; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_channels.ssl_crl_file IS 'SOURCE_SSL_CRL';


--
-- Name: COLUMN replication_channels.ssl_crl_path; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_channels.ssl_crl_path IS 'SOURCE_SSL_CRLPATH';


--
-- Name: COLUMN replication_channels.tls_version; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_channels.tls_version IS 'SOURCE_TLS_VERSION';


--
-- Name: COLUMN replication_channels.tls_ciphersuites; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_channels.tls_ciphersuites IS 'SOURCE_TLS_CIPHERSUITES (8.0 and later)';


--
-- Name: COLUMN replication_channels.public_key_path; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_channels.public_key_path IS 'SOURCE_PUBLIC_KEY_PATH (8.0 and later)';


--
-- Name: COLUMN replication_channels.get_public_key; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_channels.get_public_key IS 'GET_SOURCE_PUBLIC_KEY (8.0 and later)';


--
-- Name: COLUMN replication_channels.connection_retry_interval; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_channels.connection_retry_interval IS 'SOURCE_CONNECT_RETRY, in seconds';


--
-- Name: COLUMN replication_channels.connection_retry_count; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_channels.connection_retry_count IS 'SOURCE_RETRY_COUNT';


--
-- Name: COLUMN replication_channels.heartbeat_interval; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_channels.heartbeat_interval IS 'SOURCE_HEARTBEAT_PERIOD, in seconds';


--
-- Name: COLUMN replication_channels.compression_algorithms; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_channels.compression_algorithms IS 'SOURCE_COMPRESSION_ALGORITHMS (8.0 and later)';


--
-- Name: COLUMN replication_channels.zstd_compression_level; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_channels.zstd_compression_level IS 'SOURCE_ZSTD_COMPRESSION_LEVEL (8.0 and later)';


--
-- Name: COLUMN replication_channels.source_connection_auto_failover; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_channels.source_connection_auto_failover IS 'SOURCE_CONNECTION_AUTO_FAILOVER (8.0 and later)';


--
-- Name: COLUMN replication_channels.gtid_only; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_channels.gtid_only IS 'GTID_ONLY (8.0 and later)';


--
-- Name: COLUMN replication_channels.desired_delay; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_channels.desired_delay IS 'SOURCE_DELAY, in seconds';


--
-- Name: COLUMN replication_channels.privilege_checks_user; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_channels.privilege_checks_user IS 'PRIVILEGE_CHECKS_USER, the account the applier checks privileges as (8.0 and later)';


--
-- Name: COLUMN replication_channels.require_row_format; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_channels.require_row_format IS 'REQUIRE_ROW_FORMAT (8.0 and later)';


--
-- Name: COLUMN replication_channels.require_table_primary_key_check; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_channels.require_table_primary_key_check IS 'REQUIRE_TABLE_PRIMARY_KEY_CHECK: STREAM, ON, OFF or GENERATE (8.0 and later)';


--
-- Name: COLUMN replication_channels.assign_gtids_to_anonymous_transactions; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_channels.assign_gtids_to_anonymous_transactions IS 'ASSIGN_GTIDS_TO_ANONYMOUS_TRANSACTIONS: OFF, LOCAL, or the UUID it assigns them (8.0 and later)';


--
-- Name: replication_failover_sources; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.replication_failover_sources (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    channel uuid NOT NULL,
    kind text NOT NULL,
    host text,
    port integer,
    network_namespace text DEFAULT ''::text NOT NULL,
    weight smallint,
    managed_name text DEFAULT ''::text NOT NULL,
    managed_type text,
    primary_weight smallint,
    secondary_weight smallint,
    CONSTRAINT replication_failover_sources_check CHECK (((kind <> 'source'::text) OR ((host IS NOT NULL) AND (port IS NOT NULL) AND (weight IS NOT NULL) AND (managed_type IS NULL) AND (primary_weight IS NULL) AND (secondary_weight IS NULL)))),
    CONSTRAINT replication_failover_sources_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT replication_failover_sources_kind_check CHECK ((kind = ANY (ARRAY['source'::text, 'managed_group'::text]))),
    CONSTRAINT replication_failover_sources_kind_check2 CHECK (((kind <> 'managed_group'::text) OR ((managed_name <> ''::text) AND (managed_type IS NOT NULL) AND (primary_weight IS NOT NULL) AND (secondary_weight IS NOT NULL) AND (host IS NULL) AND (port IS NULL) AND (weight IS NULL)))),
    CONSTRAINT replication_failover_sources_managed_type_check CHECK ((managed_type = 'GroupReplication'::text)),
    CONSTRAINT replication_failover_sources_port_check CHECK (((port >= 0) AND (port <= 65535))),
    CONSTRAINT replication_failover_sources_primary_weight_check CHECK (((primary_weight >= 1) AND (primary_weight <= 100))),
    CONSTRAINT replication_failover_sources_secondary_weight_check CHECK (((secondary_weight >= 1) AND (secondary_weight <= 100))),
    CONSTRAINT replication_failover_sources_weight_check CHECK (((weight >= 1) AND (weight <= 100)))
);


ALTER TABLE engine_mysql.replication_failover_sources OWNER TO engine_mysql_owner;

--
-- Name: TABLE replication_failover_sources; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.replication_failover_sources IS 'a source a channel may fail over to, or a managed group whose members it follows (mysql.replication_asynchronous_connection_failover and its _managed table, 8.0 and later)';


--
-- Name: COLUMN replication_failover_sources.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_failover_sources.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN replication_failover_sources.design; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_failover_sources.design IS 'the design';


--
-- Name: COLUMN replication_failover_sources.channel; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_failover_sources.channel IS 'the channel that fails over';


--
-- Name: COLUMN replication_failover_sources.kind; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_failover_sources.kind IS 'source: one server (asynchronous_connection_failover_add_source); managed_group: a group (asynchronous_connection_failover_add_managed)';


--
-- Name: COLUMN replication_failover_sources.host; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_failover_sources.host IS 'a source''s host; NULL for a managed group';


--
-- Name: COLUMN replication_failover_sources.port; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_failover_sources.port IS 'a source''s port; NULL for a managed group';


--
-- Name: COLUMN replication_failover_sources.network_namespace; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_failover_sources.network_namespace IS 'a source''s network namespace; empty for none';


--
-- Name: COLUMN replication_failover_sources.weight; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_failover_sources.weight IS 'a source''s weight, 1 to 100, the higher preferred; NULL for a managed group';


--
-- Name: COLUMN replication_failover_sources.managed_name; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_failover_sources.managed_name IS 'the managed group''s name (its group replication UUID); a source the server keeps for a managed group carries its name; empty for none';


--
-- Name: COLUMN replication_failover_sources.managed_type; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_failover_sources.managed_type IS 'a managed group''s type: GroupReplication; NULL for a source';


--
-- Name: COLUMN replication_failover_sources.primary_weight; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_failover_sources.primary_weight IS 'a managed group''s weight for its primary (Primary_weight)';


--
-- Name: COLUMN replication_failover_sources.secondary_weight; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_failover_sources.secondary_weight IS 'a managed group''s weight for its secondaries (Secondary_weight)';


--
-- Name: replication_filters; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.replication_filters (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    instance uuid NOT NULL,
    channel uuid,
    filter_name text NOT NULL,
    rule text NOT NULL,
    configured_by text NOT NULL,
    CONSTRAINT replication_filters_configured_by_check CHECK ((configured_by = ANY (ARRAY['startup_options'::text, 'change_replication_filter'::text]))),
    CONSTRAINT replication_filters_filter_name_check CHECK ((filter_name = ANY (ARRAY['REPLICATE_DO_DB'::text, 'REPLICATE_IGNORE_DB'::text, 'REPLICATE_DO_TABLE'::text, 'REPLICATE_IGNORE_TABLE'::text, 'REPLICATE_WILD_DO_TABLE'::text, 'REPLICATE_WILD_IGNORE_TABLE'::text, 'REPLICATE_REWRITE_DB'::text]))),
    CONSTRAINT replication_filters_id_check CHECK ((uuid_extract_version(id) = 7))
);


ALTER TABLE engine_mysql.replication_filters OWNER TO engine_mysql_owner;

--
-- Name: TABLE replication_filters; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.replication_filters IS 'a replication filter of the instance, for every channel or one (performance_schema.replication_applier_global_filters and replication_applier_filters, 8.0 and later)';


--
-- Name: COLUMN replication_filters.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_filters.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN replication_filters.design; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_filters.design IS 'the design';


--
-- Name: COLUMN replication_filters.instance; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_filters.instance IS 'the instance it filters for';


--
-- Name: COLUMN replication_filters.channel; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_filters.channel IS 'the channel it filters; NULL for a global filter, every channel''s';


--
-- Name: COLUMN replication_filters.filter_name; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_filters.filter_name IS 'the filter (REPLICATE_DO_DB, REPLICATE_IGNORE_TABLE, REPLICATE_REWRITE_DB, ...)';


--
-- Name: COLUMN replication_filters.rule; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_filters.rule IS 'its rule, exactly as the server gives it (FILTER_RULE)';


--
-- Name: COLUMN replication_filters.configured_by; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.replication_filters.configured_by IS 'startup_options: a --replicate-* option; change_replication_filter: the statement';


--
-- Name: resource_groups; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.resource_groups (
    id uuid NOT NULL,
    design uuid NOT NULL,
    type text NOT NULL,
    enabled boolean DEFAULT true NOT NULL,
    vcpus text,
    thread_priority integer DEFAULT 0 NOT NULL,
    CONSTRAINT resource_groups_type_check CHECK ((type = ANY (ARRAY['SYSTEM'::text, 'USER'::text])))
);


ALTER TABLE engine_mysql.resource_groups OWNER TO engine_mysql_owner;

--
-- Name: TABLE resource_groups; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.resource_groups IS 'a resource group made on the server (CREATE RESOURCE GROUP, 8.0 and later), not one MySQL ships.';


--
-- Name: COLUMN resource_groups.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.resource_groups.id IS 'its cortex object';


--
-- Name: COLUMN resource_groups.design; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.resource_groups.design IS 'the design';


--
-- Name: COLUMN resource_groups.type; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.resource_groups.type IS 'TYPE';


--
-- Name: COLUMN resource_groups.enabled; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.resource_groups.enabled IS 'ENABLE or DISABLE';


--
-- Name: COLUMN resource_groups.vcpus; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.resource_groups.vcpus IS 'VCPU, as written (0-3,5); NULL for every CPU';


--
-- Name: COLUMN resource_groups.thread_priority; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.resource_groups.thread_priority IS 'THREAD_PRIORITY';


--
-- Name: role_grants; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.role_grants (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    grantee uuid NOT NULL,
    role uuid,
    admin_option boolean DEFAULT false NOT NULL,
    is_default boolean DEFAULT false NOT NULL,
    role_user text,
    role_host text,
    CONSTRAINT role_grants_check CHECK ((grantee <> role)),
    CONSTRAINT role_grants_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT role_grants_role_target_check CHECK (((num_nonnulls(role, role_user) = 1) AND ((role_host IS NULL) = (role_user IS NULL))))
);


ALTER TABLE engine_mysql.role_grants OWNER TO engine_mysql_owner;

--
-- Name: TABLE role_grants; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.role_grants IS 'a role granted to an account or another role (8.0 and later), with ADMIN OPTION, and whether it is one of the account''s default roles.';


--
-- Name: COLUMN role_grants.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.role_grants.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN role_grants.design; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.role_grants.design IS 'the design';


--
-- Name: COLUMN role_grants.grantee; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.role_grants.grantee IS 'the account or role it is granted to';


--
-- Name: COLUMN role_grants.role; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.role_grants.role IS 'the role granted, in the design; NULL when it is one the design does not hold, named by role_user and role_host';


--
-- Name: COLUMN role_grants.admin_option; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.role_grants.admin_option IS 'WITH ADMIN OPTION';


--
-- Name: COLUMN role_grants.is_default; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.role_grants.is_default IS 'true when it is one of the grantee''s DEFAULT ROLE';


--
-- Name: COLUMN role_grants.role_user; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.role_grants.role_user IS 'for a role not in the design, its user name, as the server holds it; NULL otherwise';


--
-- Name: COLUMN role_grants.role_host; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.role_grants.role_host IS 'for a role not in the design, its host, as the server holds it; NULL otherwise';


--
-- Name: routine_parameters; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.routine_parameters (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    routine uuid NOT NULL,
    "position" integer NOT NULL,
    mode text,
    name text NOT NULL,
    type text NOT NULL,
    CONSTRAINT routine_parameters_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT routine_parameters_mode_check CHECK ((mode = ANY (ARRAY['IN'::text, 'OUT'::text, 'INOUT'::text]))),
    CONSTRAINT routine_parameters_name_check CHECK ((length(name) >= 1)),
    CONSTRAINT routine_parameters_position_check CHECK (("position" >= 1)),
    CONSTRAINT routine_parameters_type_check CHECK ((length(type) >= 1))
);


ALTER TABLE engine_mysql.routine_parameters OWNER TO engine_mysql_owner;

--
-- Name: TABLE routine_parameters; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.routine_parameters IS 'the parameters of a procedure or function, in order, each as written.';


--
-- Name: COLUMN routine_parameters.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.routine_parameters.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN routine_parameters.design; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.routine_parameters.design IS 'the design';


--
-- Name: COLUMN routine_parameters.routine; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.routine_parameters.routine IS 'the routine';


--
-- Name: COLUMN routine_parameters."position"; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.routine_parameters."position" IS 'its place: 1 first';


--
-- Name: COLUMN routine_parameters.mode; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.routine_parameters.mode IS 'IN, OUT or INOUT, for a procedure''s; NULL for a function''s';


--
-- Name: COLUMN routine_parameters.name; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.routine_parameters.name IS 'as written';


--
-- Name: COLUMN routine_parameters.type; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.routine_parameters.type IS 'its type as PARAMETERS.DTD_IDENTIFIER gives it (varchar(64)); the routine''s parameter list as written is engine_mysql.routines.parameter_list';


--
-- Name: routines; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.routines (
    id uuid NOT NULL,
    design uuid NOT NULL,
    parameter_list text DEFAULT ''::text NOT NULL,
    returns text,
    deterministic boolean DEFAULT false NOT NULL,
    data_access text DEFAULT 'CONTAINS SQL'::text NOT NULL,
    security text DEFAULT 'DEFINER'::text NOT NULL,
    definer text NOT NULL,
    language text DEFAULT 'SQL'::text NOT NULL,
    body text NOT NULL,
    sql_mode text NOT NULL,
    character_set_client text NOT NULL,
    collation_connection text NOT NULL,
    database_collation text NOT NULL,
    flavor_options jsonb DEFAULT '{}'::jsonb NOT NULL,
    CONSTRAINT routines_data_access_check CHECK ((data_access = ANY (ARRAY['CONTAINS SQL'::text, 'NO SQL'::text, 'READS SQL DATA'::text, 'MODIFIES SQL DATA'::text]))),
    CONSTRAINT routines_flavor_options_check CHECK ((jsonb_typeof(flavor_options) = 'object'::text)),
    CONSTRAINT routines_language_check CHECK ((language = ANY (ARRAY['SQL'::text, 'JAVASCRIPT'::text]))),
    CONSTRAINT routines_security_check CHECK ((security = ANY (ARRAY['DEFINER'::text, 'INVOKER'::text])))
);


ALTER TABLE engine_mysql.routines OWNER TO engine_mysql_owner;

--
-- Name: TABLE routines; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.routines IS 'a stored procedure or function (its kind is the cortex object''s): what it returns, how it runs, its body exactly as the server holds it, and the context it was made in; its parameters are engine_mysql.routine_parameters, the libraries it uses its cortex dependencies.';


--
-- Name: COLUMN routines.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.routines.id IS 'its cortex object';


--
-- Name: COLUMN routines.design; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.routines.design IS 'the design';


--
-- Name: COLUMN routines.parameter_list; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.routines.parameter_list IS 'its parameter list exactly as written, between the parentheses: MySQL keeps it as typed (its parameters, parsed, are engine_mysql.routine_parameters)';


--
-- Name: COLUMN routines.returns; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.routines.returns IS 'a function''s RETURNS type, as written; NULL for a procedure';


--
-- Name: COLUMN routines.deterministic; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.routines.deterministic IS 'DETERMINISTIC';


--
-- Name: COLUMN routines.data_access; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.routines.data_access IS 'what it does with data';


--
-- Name: COLUMN routines.security; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.routines.security IS 'SQL SECURITY';


--
-- Name: COLUMN routines.definer; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.routines.definer IS 'DEFINER, as written (`app`@`%`)';


--
-- Name: COLUMN routines.language; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.routines.language IS 'LANGUAGE (JAVASCRIPT, 9.7)';


--
-- Name: COLUMN routines.body; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.routines.body IS 'its body, exactly as SHOW CREATE writes it';


--
-- Name: COLUMN routines.sql_mode; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.routines.sql_mode IS 'the SQL mode it was made under';


--
-- Name: COLUMN routines.character_set_client; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.routines.character_set_client IS 'the client character set it was made with';


--
-- Name: COLUMN routines.collation_connection; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.routines.collation_connection IS 'the connection collation it was made with';


--
-- Name: COLUMN routines.database_collation; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.routines.database_collation IS 'its database''s collation when it was made';


--
-- Name: COLUMN routines.flavor_options; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.routines.flavor_options IS 'what only its flavor says of it, by the keys its flavor declares';


--
-- Name: servers; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.servers (
    id uuid NOT NULL,
    design uuid NOT NULL,
    wrapper text DEFAULT 'mysql'::text NOT NULL,
    host text,
    port integer,
    socket text,
    database_name text,
    user_name text,
    owner text,
    CONSTRAINT servers_port_check CHECK (((port >= 0) AND (port <= 65535)))
);


ALTER TABLE engine_mysql.servers OWNER TO engine_mysql_owner;

--
-- Name: TABLE servers; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.servers IS 'a server a FEDERATED table connects through (CREATE SERVER): where it is and as whom, never its password.';


--
-- Name: COLUMN servers.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.servers.id IS 'its cortex object';


--
-- Name: COLUMN servers.design; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.servers.design IS 'the design';


--
-- Name: COLUMN servers.wrapper; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.servers.wrapper IS 'FOREIGN DATA WRAPPER';


--
-- Name: COLUMN servers.host; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.servers.host IS 'HOST';


--
-- Name: COLUMN servers.port; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.servers.port IS 'PORT';


--
-- Name: COLUMN servers.socket; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.servers.socket IS 'SOCKET';


--
-- Name: COLUMN servers.database_name; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.servers.database_name IS 'DATABASE';


--
-- Name: COLUMN servers.user_name; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.servers.user_name IS 'USER; its PASSWORD is never kept';


--
-- Name: COLUMN servers.owner; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.servers.owner IS 'OWNER';


--
-- Name: spatial_reference_systems; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.spatial_reference_systems (
    id uuid NOT NULL,
    design uuid NOT NULL,
    srs_id bigint NOT NULL,
    definition text NOT NULL,
    organization text,
    organization_coordsys_id bigint,
    description text,
    CONSTRAINT spatial_reference_systems_definition_check CHECK ((length(definition) >= 1)),
    CONSTRAINT spatial_reference_systems_srs_id_check CHECK ((srs_id >= 0))
);


ALTER TABLE engine_mysql.spatial_reference_systems OWNER TO engine_mysql_owner;

--
-- Name: TABLE spatial_reference_systems; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.spatial_reference_systems IS 'a spatial reference system made on the server (CREATE SPATIAL REFERENCE SYSTEM, 8.0 and later), not one MySQL ships.';


--
-- Name: COLUMN spatial_reference_systems.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.spatial_reference_systems.id IS 'its cortex object; its name is the cortex object''s';


--
-- Name: COLUMN spatial_reference_systems.design; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.spatial_reference_systems.design IS 'the design';


--
-- Name: COLUMN spatial_reference_systems.srs_id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.spatial_reference_systems.srs_id IS 'its SRID';


--
-- Name: COLUMN spatial_reference_systems.definition; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.spatial_reference_systems.definition IS 'DEFINITION, its WKT';


--
-- Name: COLUMN spatial_reference_systems.organization; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.spatial_reference_systems.organization IS 'ORGANIZATION, where written';


--
-- Name: COLUMN spatial_reference_systems.organization_coordsys_id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.spatial_reference_systems.organization_coordsys_id IS 'the organization''s IDENTIFIED BY, where written';


--
-- Name: COLUMN spatial_reference_systems.description; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.spatial_reference_systems.description IS 'DESCRIPTION, where written';


--
-- Name: tables; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.tables (
    id uuid NOT NULL,
    design uuid NOT NULL,
    engine text NOT NULL,
    "collation" text NOT NULL,
    row_format text,
    auto_increment bigint,
    avg_row_length bigint,
    min_rows bigint,
    max_rows bigint,
    pack_keys text,
    checksum boolean,
    delay_key_write boolean,
    key_block_size integer,
    stats_persistent text,
    stats_auto_recalc text,
    stats_sample_pages text,
    compression text,
    encryption boolean,
    tablespace text,
    storage text,
    data_directory text,
    index_directory text,
    autoextend_size text,
    engine_attribute text,
    secondary_engine text,
    secondary_engine_attribute text,
    insert_method text,
    connection text,
    flavor_options jsonb DEFAULT '{}'::jsonb NOT NULL,
    CONSTRAINT tables_auto_increment_check CHECK ((auto_increment >= 1)),
    CONSTRAINT tables_check CHECK (((insert_method IS NULL) OR (engine = 'MRG_MYISAM'::text))),
    CONSTRAINT tables_engine_check CHECK ((length(engine) >= 1)),
    CONSTRAINT tables_flavor_options_check CHECK ((jsonb_typeof(flavor_options) = 'object'::text)),
    CONSTRAINT tables_insert_method_check CHECK ((insert_method = ANY (ARRAY['NO'::text, 'FIRST'::text, 'LAST'::text]))),
    CONSTRAINT tables_key_block_size_check CHECK ((key_block_size > 0)),
    CONSTRAINT tables_pack_keys_check CHECK ((pack_keys = ANY (ARRAY['0'::text, '1'::text, 'DEFAULT'::text]))),
    CONSTRAINT tables_stats_auto_recalc_check CHECK ((stats_auto_recalc = ANY (ARRAY['0'::text, '1'::text, 'DEFAULT'::text]))),
    CONSTRAINT tables_stats_persistent_check CHECK ((stats_persistent = ANY (ARRAY['0'::text, '1'::text, 'DEFAULT'::text]))),
    CONSTRAINT tables_storage_check CHECK ((storage = ANY (ARRAY['DISK'::text, 'MEMORY'::text])))
);


ALTER TABLE engine_mysql.tables OWNER TO engine_mysql_owner;

--
-- Name: TABLE tables; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.tables IS 'a table, with every table option MySQL 5.7 to 9.7 writes, each only where its statement writes it (SHOW CREATE TABLE); its columns, keys and indexes are the cortex''s, with their MySQL details beside them.';


--
-- Name: COLUMN tables.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.tables.id IS 'its cortex object';


--
-- Name: COLUMN tables.design; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.tables.design IS 'the design';


--
-- Name: COLUMN tables.engine; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.tables.engine IS 'its storage engine as the server names it (InnoDB, MyISAM, MRG_MYISAM, MEMORY, ARCHIVE, CSV, BLACKHOLE, FEDERATED)';


--
-- Name: COLUMN tables."collation"; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.tables."collation" IS 'its default collation; its character set is the collation''s';


--
-- Name: COLUMN tables.row_format; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.tables.row_format IS 'ROW_FORMAT, where written (DYNAMIC, COMPACT, COMPRESSED, REDUNDANT, FIXED)';


--
-- Name: COLUMN tables.auto_increment; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.tables.auto_increment IS 'the next AUTO_INCREMENT value the statement writes; NULL where not written';


--
-- Name: COLUMN tables.avg_row_length; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.tables.avg_row_length IS 'AVG_ROW_LENGTH, where written';


--
-- Name: COLUMN tables.min_rows; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.tables.min_rows IS 'MIN_ROWS, where written';


--
-- Name: COLUMN tables.max_rows; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.tables.max_rows IS 'MAX_ROWS, where written';


--
-- Name: COLUMN tables.pack_keys; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.tables.pack_keys IS 'PACK_KEYS, where written';


--
-- Name: COLUMN tables.checksum; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.tables.checksum IS 'CHECKSUM, where written';


--
-- Name: COLUMN tables.delay_key_write; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.tables.delay_key_write IS 'DELAY_KEY_WRITE, where written';


--
-- Name: COLUMN tables.key_block_size; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.tables.key_block_size IS 'KEY_BLOCK_SIZE, where written';


--
-- Name: COLUMN tables.stats_persistent; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.tables.stats_persistent IS 'STATS_PERSISTENT, where written';


--
-- Name: COLUMN tables.stats_auto_recalc; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.tables.stats_auto_recalc IS 'STATS_AUTO_RECALC, where written';


--
-- Name: COLUMN tables.stats_sample_pages; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.tables.stats_sample_pages IS 'STATS_SAMPLE_PAGES, where written (a number or DEFAULT)';


--
-- Name: COLUMN tables.compression; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.tables.compression IS 'COMPRESSION, where written (zlib, lz4, none)';


--
-- Name: COLUMN tables.encryption; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.tables.encryption IS 'ENCRYPTION, where written';


--
-- Name: COLUMN tables.tablespace; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.tables.tablespace IS 'TABLESPACE, where written: a tablespace of the server, or innodb_system, innodb_file_per_table';


--
-- Name: COLUMN tables.storage; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.tables.storage IS 'STORAGE with its tablespace, where written';


--
-- Name: COLUMN tables.data_directory; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.tables.data_directory IS 'DATA DIRECTORY, where written';


--
-- Name: COLUMN tables.index_directory; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.tables.index_directory IS 'INDEX DIRECTORY, where written';


--
-- Name: COLUMN tables.autoextend_size; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.tables.autoextend_size IS 'AUTOEXTEND_SIZE, where written (8.0.23 and later)';


--
-- Name: COLUMN tables.engine_attribute; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.tables.engine_attribute IS 'ENGINE_ATTRIBUTE, a JSON text, where written (8.0.21 and later)';


--
-- Name: COLUMN tables.secondary_engine; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.tables.secondary_engine IS 'SECONDARY_ENGINE, where written';


--
-- Name: COLUMN tables.secondary_engine_attribute; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.tables.secondary_engine_attribute IS 'SECONDARY_ENGINE_ATTRIBUTE, where written';


--
-- Name: COLUMN tables.insert_method; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.tables.insert_method IS 'a MERGE table''s INSERT_METHOD; its tables are its dependencies, in order';


--
-- Name: COLUMN tables.connection; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.tables.connection IS 'a FEDERATED table''s CONNECTION through a server: its name, and the remote table where named (server/table); a connection string is never kept, it may carry a password';


--
-- Name: COLUMN tables.flavor_options; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.tables.flavor_options IS 'what only its flavor says of it, by the keys its flavor declares';


--
-- Name: tablespaces; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.tablespaces (
    id uuid NOT NULL,
    design uuid NOT NULL,
    engine text DEFAULT 'InnoDB'::text NOT NULL,
    file_name text NOT NULL,
    file_block_size integer,
    encryption boolean,
    autoextend_size text,
    engine_attribute text,
    CONSTRAINT tablespaces_file_block_size_check CHECK ((file_block_size > 0)),
    CONSTRAINT tablespaces_file_name_check CHECK ((length(file_name) >= 1))
);


ALTER TABLE engine_mysql.tablespaces OWNER TO engine_mysql_owner;

--
-- Name: TABLE tablespaces; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.tablespaces IS 'a general tablespace of the server (CREATE TABLESPACE): its engine, file and options; the tables in it name it.';


--
-- Name: COLUMN tablespaces.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.tablespaces.id IS 'its cortex object';


--
-- Name: COLUMN tablespaces.design; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.tablespaces.design IS 'the design';


--
-- Name: COLUMN tablespaces.engine; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.tablespaces.engine IS 'its storage engine';


--
-- Name: COLUMN tablespaces.file_name; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.tablespaces.file_name IS 'ADD DATAFILE, as written (ts1.ibd)';


--
-- Name: COLUMN tablespaces.file_block_size; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.tablespaces.file_block_size IS 'FILE_BLOCK_SIZE, where written';


--
-- Name: COLUMN tablespaces.encryption; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.tablespaces.encryption IS 'ENCRYPTION, where written';


--
-- Name: COLUMN tablespaces.autoextend_size; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.tablespaces.autoextend_size IS 'AUTOEXTEND_SIZE, where written (8.0.23 and later)';


--
-- Name: COLUMN tablespaces.engine_attribute; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.tablespaces.engine_attribute IS 'ENGINE_ATTRIBUTE, where written';


--
-- Name: triggers; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.triggers (
    id uuid NOT NULL,
    design uuid NOT NULL,
    timing text NOT NULL,
    event text NOT NULL,
    action_order integer NOT NULL,
    body text NOT NULL,
    definer text NOT NULL,
    sql_mode text NOT NULL,
    character_set_client text NOT NULL,
    collation_connection text NOT NULL,
    database_collation text NOT NULL,
    CONSTRAINT triggers_action_order_check CHECK ((action_order >= 1)),
    CONSTRAINT triggers_event_check CHECK ((event = ANY (ARRAY['INSERT'::text, 'UPDATE'::text, 'DELETE'::text]))),
    CONSTRAINT triggers_timing_check CHECK ((timing = ANY (ARRAY['BEFORE'::text, 'AFTER'::text])))
);


ALTER TABLE engine_mysql.triggers OWNER TO engine_mysql_owner;

--
-- Name: TABLE triggers; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.triggers IS 'a trigger: when it fires and its body as the server holds it, with the context it was made in; its table is its cortex object''s parent.';


--
-- Name: COLUMN triggers.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.triggers.id IS 'its cortex object';


--
-- Name: COLUMN triggers.design; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.triggers.design IS 'the design';


--
-- Name: COLUMN triggers.timing; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.triggers.timing IS 'BEFORE or AFTER';


--
-- Name: COLUMN triggers.event; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.triggers.event IS 'the change it fires on';


--
-- Name: COLUMN triggers.action_order; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.triggers.action_order IS 'its order among its table''s triggers of the same timing and event (FOLLOWS, PRECEDES)';


--
-- Name: COLUMN triggers.body; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.triggers.body IS 'its body, exactly as SHOW CREATE TRIGGER writes it';


--
-- Name: COLUMN triggers.definer; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.triggers.definer IS 'DEFINER, as written';


--
-- Name: COLUMN triggers.sql_mode; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.triggers.sql_mode IS 'the SQL mode it was made under';


--
-- Name: COLUMN triggers.character_set_client; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.triggers.character_set_client IS 'the client character set it was made with';


--
-- Name: COLUMN triggers.collation_connection; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.triggers.collation_connection IS 'the connection collation it was made with';


--
-- Name: COLUMN triggers.database_collation; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.triggers.database_collation IS 'its database''s collation when it was made';


--
-- Name: views; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.views (
    id uuid NOT NULL,
    design uuid NOT NULL,
    definition text NOT NULL,
    algorithm text NOT NULL,
    definer text NOT NULL,
    security text NOT NULL,
    check_option text,
    character_set_client text NOT NULL,
    collation_connection text NOT NULL,
    duality boolean DEFAULT false NOT NULL,
    flavor_options jsonb DEFAULT '{}'::jsonb NOT NULL,
    CONSTRAINT views_algorithm_check CHECK ((algorithm = ANY (ARRAY['UNDEFINED'::text, 'MERGE'::text, 'TEMPTABLE'::text]))),
    CONSTRAINT views_check_option_check CHECK ((check_option = ANY (ARRAY['CASCADED'::text, 'LOCAL'::text]))),
    CONSTRAINT views_definition_check CHECK ((length(definition) >= 1)),
    CONSTRAINT views_flavor_options_check CHECK ((jsonb_typeof(flavor_options) = 'object'::text)),
    CONSTRAINT views_security_check CHECK ((security = ANY (ARRAY['DEFINER'::text, 'INVOKER'::text])))
);


ALTER TABLE engine_mysql.views OWNER TO engine_mysql_owner;

--
-- Name: TABLE views; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.views IS 'a view: its query as the server holds it, and how it runs; the tables and views it reads are its cortex dependencies, its columns the cortex''s.';


--
-- Name: COLUMN views.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.views.id IS 'its cortex object';


--
-- Name: COLUMN views.design; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.views.design IS 'the design';


--
-- Name: COLUMN views.definition; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.views.definition IS 'its query, exactly as SHOW CREATE VIEW writes it';


--
-- Name: COLUMN views.algorithm; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.views.algorithm IS 'ALGORITHM';


--
-- Name: COLUMN views.definer; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.views.definer IS 'DEFINER, as written (`app`@`%`)';


--
-- Name: COLUMN views.security; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.views.security IS 'SQL SECURITY';


--
-- Name: COLUMN views.check_option; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.views.check_option IS 'WITH ... CHECK OPTION; NULL for none';


--
-- Name: COLUMN views.character_set_client; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.views.character_set_client IS 'the client character set it was made with';


--
-- Name: COLUMN views.collation_connection; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.views.collation_connection IS 'the connection collation it was made with';


--
-- Name: COLUMN views.duality; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.views.duality IS 'true for a JSON duality view (9.7)';


--
-- Name: COLUMN views.flavor_options; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.views.flavor_options IS 'what only its flavor says of it, by the keys its flavor declares';


--
-- Name: column_uses; Type: TABLE; Schema: insight; Owner: insight_owner
--

CREATE TABLE insight.column_uses (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    "column" uuid NOT NULL,
    object uuid NOT NULL,
    verb text NOT NULL,
    value text,
    line integer NOT NULL,
    statement text NOT NULL,
    "position" integer NOT NULL,
    CONSTRAINT column_uses_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT column_uses_line_check CHECK ((line >= 1)),
    CONSTRAINT column_uses_position_check CHECK (("position" >= 1)),
    CONSTRAINT column_uses_statement_check CHECK ((length(statement) >= 1)),
    CONSTRAINT column_uses_verb_check CHECK ((verb ~ '^[a-z][a-z0-9_]*$'::text))
);


ALTER TABLE insight.column_uses OWNER TO insight_owner;

--
-- Name: TABLE column_uses; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON TABLE insight.column_uses IS 'a column as a body uses it, read from the body: what it sets the column to, what it compares it with, what it filters, orders or groups on; a column''s life is its sets in order';


--
-- Name: COLUMN column_uses.id; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON COLUMN insight.column_uses.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN column_uses.design; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON COLUMN insight.column_uses.design IS 'the design';


--
-- Name: COLUMN column_uses."column"; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON COLUMN insight.column_uses."column" IS 'the column used';


--
-- Name: COLUMN column_uses.object; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON COLUMN insight.column_uses.object IS 'the object whose body uses it (a procedure, a trigger, a view, an event)';


--
-- Name: COLUMN column_uses.verb; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON COLUMN insight.column_uses.verb IS 'how, a word of an open vocabulary: sets, reads, compares, filters, orders, groups';


--
-- Name: COLUMN column_uses.value; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON COLUMN insight.column_uses.value IS 'the value it sets or compares with, exactly as written (''X'', 6); NULL where none is written';


--
-- Name: COLUMN column_uses.line; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON COLUMN insight.column_uses.line IS 'the line of the body it is on';


--
-- Name: COLUMN column_uses.statement; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON COLUMN insight.column_uses.statement IS 'the statement it is in, as written';


--
-- Name: COLUMN column_uses."position"; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON COLUMN insight.column_uses."position" IS 'its place among the object''s column uses, in the order read';


--
-- Name: finding_objects; Type: TABLE; Schema: insight; Owner: insight_owner
--

CREATE TABLE insight.finding_objects (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    finding uuid NOT NULL,
    object uuid NOT NULL,
    role text NOT NULL,
    "position" integer NOT NULL,
    CONSTRAINT finding_objects_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT finding_objects_position_check CHECK (("position" >= 1)),
    CONSTRAINT finding_objects_role_check CHECK ((role = ANY (ARRAY['about'::text, 'evidence'::text])))
);


ALTER TABLE insight.finding_objects OWNER TO insight_owner;

--
-- Name: TABLE finding_objects; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON TABLE insight.finding_objects IS 'an object a finding names: what it is about (the table with no index) or its evidence (the procedure that searches it)';


--
-- Name: COLUMN finding_objects.id; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON COLUMN insight.finding_objects.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN finding_objects.design; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON COLUMN insight.finding_objects.design IS 'the design';


--
-- Name: COLUMN finding_objects.finding; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON COLUMN insight.finding_objects.finding IS 'the finding';


--
-- Name: COLUMN finding_objects.object; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON COLUMN insight.finding_objects.object IS 'the object';


--
-- Name: COLUMN finding_objects.role; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON COLUMN insight.finding_objects.role IS 'about: what the finding is about; evidence: what shows it';


--
-- Name: COLUMN finding_objects."position"; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON COLUMN insight.finding_objects."position" IS 'its place among the finding''s objects';


--
-- Name: findings; Type: TABLE; Schema: insight; Owner: insight_owner
--

CREATE TABLE insight.findings (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    kind text NOT NULL,
    severity text NOT NULL,
    sentence text NOT NULL,
    "position" integer NOT NULL,
    CONSTRAINT findings_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT findings_kind_check CHECK ((kind ~ '^[a-z][a-z0-9_]*$'::text)),
    CONSTRAINT findings_position_check CHECK (("position" >= 1)),
    CONSTRAINT findings_sentence_check CHECK ((length(sentence) >= 1)),
    CONSTRAINT findings_severity_check CHECK ((severity = ANY (ARRAY['warn'::text, 'info'::text])))
);


ALTER TABLE insight.findings OWNER TO insight_owner;

--
-- Name: TABLE findings; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON TABLE insight.findings IS 'a fact a design''s definitions show, worked out from them (a search every minute on a column with no index, an index repeating the primary key, a job switched off, no declared foreign keys), in the order the overview shows them';


--
-- Name: COLUMN findings.id; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON COLUMN insight.findings.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN findings.design; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON COLUMN insight.findings.design IS 'the design';


--
-- Name: COLUMN findings.kind; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON COLUMN insight.findings.kind IS 'what kind of finding, a word of an open vocabulary (unindexed_search, duplicate_index, disabled_event, no_foreign_keys)';


--
-- Name: COLUMN findings.severity; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON COLUMN insight.findings.severity IS 'warn: worth acting on; info: worth knowing';


--
-- Name: COLUMN findings.sentence; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON COLUMN insight.findings.sentence IS 'what it says, as the screens show it';


--
-- Name: COLUMN findings."position"; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON COLUMN insight.findings."position" IS 'its place among the design''s findings: 1 first';


--
-- Name: link_builds; Type: TABLE; Schema: insight; Owner: insight_owner
--

CREATE TABLE insight.link_builds (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    seq integer NOT NULL,
    links integer NOT NULL,
    built_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT link_builds_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT link_builds_links_check CHECK ((links >= 0)),
    CONSTRAINT link_builds_seq_check CHECK ((seq >= 0))
);


ALTER TABLE insight.link_builds OWNER TO insight_owner;

--
-- Name: TABLE link_builds; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON TABLE insight.link_builds IS 'when a design''s links were last worked out: the turn they are current for, and how many there are; one row per design, rewritten with its links.';


--
-- Name: COLUMN link_builds.id; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON COLUMN insight.link_builds.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN link_builds.design; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON COLUMN insight.link_builds.design IS 'the design';


--
-- Name: COLUMN link_builds.seq; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON COLUMN insight.link_builds.seq IS 'the number of the design''s newest committed turn when its links were worked out (cortex.turns.seq); 0 before its first';


--
-- Name: COLUMN link_builds.links; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON COLUMN insight.link_builds.links IS 'how many links were written';


--
-- Name: COLUMN link_builds.built_at; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON COLUMN insight.link_builds.built_at IS 'when they were written';


--
-- Name: links; Type: TABLE; Schema: insight; Owner: insight_owner
--

CREATE TABLE insight.links (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    object uuid NOT NULL,
    verb text NOT NULL,
    target uuid,
    target_namespace text,
    target_name text,
    pattern text,
    source text NOT NULL,
    line integer,
    statement text,
    "position" integer NOT NULL,
    CONSTRAINT links_check CHECK (((target IS NOT NULL) OR (target_name IS NOT NULL) OR (pattern IS NOT NULL))),
    CONSTRAINT links_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT links_line_check CHECK ((line >= 1)),
    CONSTRAINT links_pattern_check CHECK ((length(pattern) >= 1)),
    CONSTRAINT links_position_check CHECK (("position" >= 1)),
    CONSTRAINT links_source_check CHECK ((source = ANY (ARRAY['body'::text, 'model'::text]))),
    CONSTRAINT links_source_check2 CHECK (((source = 'body'::text) = ((line IS NOT NULL) AND (statement IS NOT NULL)))),
    CONSTRAINT links_statement_check CHECK ((length(statement) >= 1)),
    CONSTRAINT links_target_name_check CHECK ((length(target_name) >= 1)),
    CONSTRAINT links_target_name_check2 CHECK (((target_name IS NULL) OR (pattern IS NULL))),
    CONSTRAINT links_target_namespace_check CHECK ((length(target_namespace) >= 1)),
    CONSTRAINT links_verb_check CHECK ((verb = ANY (ARRAY['calls'::text, 'reads'::text, 'writes'::text, 'creates'::text, 'alters'::text, 'drops'::text, 'on'::text, 'references'::text, 'uses'::text])))
);


ALTER TABLE insight.links OWNER TO insight_owner;

--
-- Name: TABLE links; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON TABLE insight.links IS 'one fact an object states about another (what calls, reads, writes, makes, changes or drops what), read from its body with the line and the statement as evidence, or taken from the model; worked out again whenever a turn changes the design, never typed and never logged.';


--
-- Name: COLUMN links.id; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON COLUMN insight.links.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN links.design; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON COLUMN insight.links.design IS 'the design';


--
-- Name: COLUMN links.object; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON COLUMN insight.links.object IS 'the object that states it (a procedure, a trigger, a view, a table with a foreign key)';


--
-- Name: COLUMN links.verb; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON COLUMN insight.links.verb IS 'what it does to the other: calls a routine; reads, writes, creates, alters or drops a table; is on its table (a trigger); references it by a foreign key; uses it as the engine declares (a library, a MERGE table''s tables)';


--
-- Name: COLUMN links.target; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON COLUMN insight.links.target IS 'the object it names, when the name resolves in the design; NULL when it does not, or when that object has gone since the links were worked out';


--
-- Name: COLUMN links.target_namespace; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON COLUMN insight.links.target_namespace IS 'the namespace of the name as the body gives it or implies it; NULL when the name says none and none is implied';


--
-- Name: COLUMN links.target_name; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON COLUMN insight.links.target_name IS 'the name as written, unquoted; NULL for a name built while it runs';


--
-- Name: COLUMN links.pattern; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON COLUMN insight.links.pattern IS 'for a name built while it runs, a LIKE pattern of its fixed parts (log\_%): every table it can reach; NULL otherwise';


--
-- Name: COLUMN links.source; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON COLUMN insight.links.source IS 'body: read from the object''s definition; model: a dependency the engine declares, a foreign key or a trigger''s table';


--
-- Name: COLUMN links.line; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON COLUMN insight.links.line IS 'for a fact read from a body, the line of the body it is on; NULL for the model''s';


--
-- Name: COLUMN links.statement; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON COLUMN insight.links.statement IS 'for a fact read from a body, the statement it is in, as written; NULL for the model''s';


--
-- Name: COLUMN links."position"; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON COLUMN insight.links."position" IS 'its place among its object''s links, in the order they were read';


--
-- Name: routine_steps; Type: TABLE; Schema: insight; Owner: insight_owner
--

CREATE TABLE insight.routine_steps (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    object uuid NOT NULL,
    "position" integer NOT NULL,
    parent uuid,
    branch text,
    statement text NOT NULL,
    line integer NOT NULL,
    on_table uuid,
    uses_index uuid,
    scans boolean,
    calls uuid,
    on_error boolean DEFAULT false NOT NULL,
    CONSTRAINT routine_steps_branch_check CHECK ((length(branch) >= 1)),
    CONSTRAINT routine_steps_check CHECK (((parent IS NULL) = (branch IS NULL))),
    CONSTRAINT routine_steps_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT routine_steps_line_check CHECK ((line >= 1)),
    CONSTRAINT routine_steps_position_check CHECK (("position" >= 1)),
    CONSTRAINT routine_steps_scans_check CHECK ((NOT (scans AND (uses_index IS NOT NULL)))),
    CONSTRAINT routine_steps_statement_check CHECK ((length(statement) >= 1))
);


ALTER TABLE insight.routine_steps OWNER TO insight_owner;

--
-- Name: TABLE routine_steps; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON TABLE insight.routine_steps IS 'a step of a routine''s body, read from the body, in order: its statement, the branch it is in, the table it reads or writes, the index it can use or the scan it makes, the routine it calls, and whether it runs on an error';


--
-- Name: COLUMN routine_steps.id; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON COLUMN insight.routine_steps.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN routine_steps.design; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON COLUMN insight.routine_steps.design IS 'the design';


--
-- Name: COLUMN routine_steps.object; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON COLUMN insight.routine_steps.object IS 'the routine (a procedure, a function, a trigger''s or an event''s body)';


--
-- Name: COLUMN routine_steps."position"; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON COLUMN insight.routine_steps."position" IS 'its place in the body: 1 first';


--
-- Name: COLUMN routine_steps.parent; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON COLUMN insight.routine_steps.parent IS 'the step whose branch it is in; NULL at the top';


--
-- Name: COLUMN routine_steps.branch; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON COLUMN insight.routine_steps.branch IS 'the branch''s condition, as written (RequestID = 6; else); NULL at the top';


--
-- Name: COLUMN routine_steps.statement; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON COLUMN insight.routine_steps.statement IS 'its statement, as written';


--
-- Name: COLUMN routine_steps.line; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON COLUMN insight.routine_steps.line IS 'the line of the body it starts on';


--
-- Name: COLUMN routine_steps.on_table; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON COLUMN insight.routine_steps.on_table IS 'the table it reads or writes; NULL for none, or a name not in the design';


--
-- Name: COLUMN routine_steps.uses_index; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON COLUMN insight.routine_steps.uses_index IS 'the index its condition can use; NULL where none can';


--
-- Name: COLUMN routine_steps.scans; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON COLUMN insight.routine_steps.scans IS 'true when it reads a table with no index its condition can use; NULL where it reads no table';


--
-- Name: COLUMN routine_steps.calls; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON COLUMN insight.routine_steps.calls IS 'the routine it calls; NULL for none';


--
-- Name: COLUMN routine_steps.on_error; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON COLUMN insight.routine_steps.on_error IS 'true for a step that runs on an error (a handler''s)';


--
-- Name: builds; Type: TABLE; Schema: knowledge; Owner: knowledge_owner
--

CREATE TABLE knowledge.builds (
    id uuid DEFAULT uuidv7() NOT NULL,
    engine_version text NOT NULL,
    flavor text NOT NULL,
    build text NOT NULL,
    image text NOT NULL,
    digest text NOT NULL,
    "position" numeric NOT NULL,
    found_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT builds_build_check CHECK ((build ~ '^[0-9]+(\.[0-9]+)+([.-][0-9A-Za-z]+)*$'::text)),
    CONSTRAINT builds_build_check2 CHECK (((build = split_part(engine_version, '/'::text, 2)) OR (build ~~ (split_part(engine_version, '/'::text, 2) || '.%'::text)))),
    CONSTRAINT builds_check CHECK ((split_part(engine_version, '/'::text, 1) = split_part(flavor, '/'::text, 1))),
    CONSTRAINT builds_digest_check CHECK ((digest ~ '^sha256:[0-9a-f]{64}$'::text)),
    CONSTRAINT builds_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT builds_image_check CHECK ((length(image) >= 1)),
    CONSTRAINT builds_position_check CHECK (("position" > (0)::numeric))
);


ALTER TABLE knowledge.builds OWNER TO knowledge_owner;

--
-- Name: TABLE builds; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON TABLE knowledge.builds IS 'every server build the knowledge has met, each the official image of one version of one flavor of an engine, with its image''s digest: what every fact, probe run and harvest is of.';


--
-- Name: COLUMN builds.id; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.builds.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN builds.engine_version; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.builds.engine_version IS 'the version line it belongs to (mysql/8.0)';


--
-- Name: COLUMN builds.flavor; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.builds.flavor IS 'the flavor (mysql/mysql, mysql/percona)';


--
-- Name: COLUMN builds.build; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.builds.build IS 'as the server names itself in VERSION() (8.0.46)';


--
-- Name: COLUMN builds.image; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.builds.image IS 'the image it was run from (mysql:8.0)';


--
-- Name: COLUMN builds.digest; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.builds.digest IS 'the image''s content digest: a tag that moves to other content is another build';


--
-- Name: COLUMN builds."position"; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.builds."position" IS 'its place among its flavor''s builds, oldest first: builds compare by it';


--
-- Name: COLUMN builds.found_at; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.builds.found_at IS 'when the knowledge first met it';


--
-- Name: dimensions; Type: TABLE; Schema: knowledge; Owner: knowledge_owner
--

CREATE TABLE knowledge.dimensions (
    id uuid DEFAULT uuidv7() NOT NULL,
    key text NOT NULL,
    family text NOT NULL,
    name text NOT NULL,
    reach text NOT NULL,
    "position" integer NOT NULL,
    CONSTRAINT dimensions_family_check CHECK ((family = ANY (ARRAY['server'::text, 'schema'::text, 'combined'::text]))),
    CONSTRAINT dimensions_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT dimensions_key_check CHECK ((key ~ '^[a-z][a-z_]*(\.[a-z][a-z_]*)?$'::text)),
    CONSTRAINT dimensions_name_check CHECK ((length(name) >= 1)),
    CONSTRAINT dimensions_position_check CHECK (("position" >= 1)),
    CONSTRAINT dimensions_reach_check CHECK ((reach = ANY (ARRAY['hard'::text, 'soft'::text])))
);


ALTER TABLE knowledge.dimensions OWNER TO knowledge_owner;

--
-- Name: TABLE dimensions; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON TABLE knowledge.dimensions IS 'what a change can come from (the whale''s teeth): a server''s version, its settings, its accounts, a change to an object, another server; each hard (across versions of one engine) or soft (across flavors or engines), engine-neutral, seeded by the knowledge owner.';


--
-- Name: COLUMN dimensions.id; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.dimensions.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN dimensions.key; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.dimensions.key IS 'as rules and the screens name it (server.version, schema.change)';


--
-- Name: COLUMN dimensions.family; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.dimensions.family IS 'server: what the server is and how it is set; schema: what a design holds; combined: several at once';


--
-- Name: COLUMN dimensions.name; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.dimensions.name IS 'as people say it (Upgrade or downgrade)';


--
-- Name: COLUMN dimensions.reach; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.dimensions.reach IS 'hard: across versions of one engine, in scope now; soft: across flavors or engines, later';


--
-- Name: COLUMN dimensions."position"; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.dimensions."position" IS 'its place in the list the screens show';


--
-- Name: harvests; Type: TABLE; Schema: knowledge; Owner: knowledge_owner
--

CREATE TABLE knowledge.harvests (
    id uuid DEFAULT uuidv7() NOT NULL,
    stage_run uuid NOT NULL,
    build uuid NOT NULL,
    kind uuid NOT NULL,
    rows integer NOT NULL,
    server_count integer,
    complete boolean NOT NULL,
    CONSTRAINT harvests_check CHECK (((NOT complete) OR (server_count IS NULL) OR (rows = server_count))),
    CONSTRAINT harvests_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT harvests_rows_check CHECK ((rows >= 0)),
    CONSTRAINT harvests_server_count_check CHECK ((server_count >= 0))
);


ALTER TABLE knowledge.harvests OWNER TO knowledge_owner;

--
-- Name: TABLE harvests; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON TABLE knowledge.harvests IS 'one sweep of one kind of subject on one build, from the server''s own catalog, with its count and whether it was complete: a complete harvest that does not list a subject is what makes "not on this build" a fact.';


--
-- Name: COLUMN harvests.id; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.harvests.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN harvests.stage_run; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.harvests.stage_run IS 'the stage run that swept it';


--
-- Name: COLUMN harvests.build; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.harvests.build IS 'the build swept';


--
-- Name: COLUMN harvests.kind; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.harvests.kind IS 'the kind swept';


--
-- Name: COLUMN harvests.rows; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.harvests.rows IS 'how many subjects it listed';


--
-- Name: COLUMN harvests.server_count; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.harvests.server_count IS 'how many the server says it has, counted on the server; NULL where the server cannot count them';


--
-- Name: COLUMN harvests.complete; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.harvests.complete IS 'true when the sweep finished and its count matches the server''s own';


--
-- Name: hops; Type: TABLE; Schema: knowledge; Owner: knowledge_owner
--

CREATE TABLE knowledge.hops (
    id uuid DEFAULT uuidv7() NOT NULL,
    from_version text NOT NULL,
    to_version text NOT NULL,
    method text NOT NULL,
    support text NOT NULL,
    minimum_build text,
    sentence text NOT NULL,
    passage uuid,
    CONSTRAINT hops_check CHECK ((from_version <> to_version)),
    CONSTRAINT hops_from_version_check CHECK ((split_part(from_version, '/'::text, 1) = split_part(to_version, '/'::text, 1))),
    CONSTRAINT hops_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT hops_method_check CHECK ((method = ANY (ARRAY['in_place'::text, 'dump_load'::text, 'replication'::text]))),
    CONSTRAINT hops_minimum_build_check CHECK ((minimum_build ~ '^[0-9]+(\.[0-9]+)+$'::text)),
    CONSTRAINT hops_sentence_check CHECK ((length(sentence) >= 1)),
    CONSTRAINT hops_support_check CHECK ((support = ANY (ARRAY['supported'::text, 'rollback_only'::text, 'not_supported'::text, 'silent'::text]))),
    CONSTRAINT hops_support_check2 CHECK (((support = 'silent'::text) = (passage IS NULL)))
);


ALTER TABLE knowledge.hops OWNER TO knowledge_owner;

--
-- Name: TABLE hops; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON TABLE knowledge.hops IS 'one move between two version lines of an engine, up or down, by one method (in place, dump and load, replication), and whether it is supported, a rollback only, not supported, or not said; a route between any two lines is these hops in order, since no line may be skipped.';


--
-- Name: COLUMN hops.id; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.hops.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN hops.from_version; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.hops.from_version IS 'the line it leaves (mysql/8.0)';


--
-- Name: COLUMN hops.to_version; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.hops.to_version IS 'the line it reaches (mysql/8.4)';


--
-- Name: COLUMN hops.method; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.hops.method IS 'how it is made';


--
-- Name: COLUMN hops.support; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.hops.support IS 'supported; a rollback only, when nothing new was used; not supported; silent: no source says';


--
-- Name: COLUMN hops.minimum_build; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.hops.minimum_build IS 'the oldest build of the line it leaves that may take it, where a source states one; NULL where none does';


--
-- Name: COLUMN hops.sentence; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.hops.sentence IS 'what is known, as the screens show it';


--
-- Name: COLUMN hops.passage; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.hops.passage IS 'the passage that says so; NULL when silent';


--
-- Name: passages; Type: TABLE; Schema: knowledge; Owner: knowledge_owner
--

CREATE TABLE knowledge.passages (
    id uuid DEFAULT uuidv7() NOT NULL,
    source uuid NOT NULL,
    "position" integer NOT NULL,
    text text NOT NULL,
    sha256 text NOT NULL,
    embedding extensions.vector,
    embedded_by text,
    CONSTRAINT passages_check CHECK (((embedding IS NULL) = (embedded_by IS NULL))),
    CONSTRAINT passages_embedded_by_check CHECK ((length(embedded_by) >= 1)),
    CONSTRAINT passages_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT passages_position_check CHECK (("position" >= 1)),
    CONSTRAINT passages_sha256_check CHECK ((sha256 ~ '^[0-9a-f]{64}$'::text)),
    CONSTRAINT passages_text_check CHECK ((length(text) >= 1))
);


ALTER TABLE knowledge.passages OWNER TO knowledge_owner;

--
-- Name: TABLE passages; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON TABLE knowledge.passages IS 'one passage of a source, its text exactly as read, with its hash and, where vectors are on, its embedding (decision knowledge-vectors); a passage documents a fact, it never proves one.';


--
-- Name: COLUMN passages.id; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.passages.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN passages.source; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.passages.source IS 'the source it is part of';


--
-- Name: COLUMN passages."position"; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.passages."position" IS 'its place in the source';


--
-- Name: COLUMN passages.text; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.passages.text IS 'its text, exactly as read';


--
-- Name: COLUMN passages.sha256; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.passages.sha256 IS 'its text''s hash';


--
-- Name: COLUMN passages.embedding; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.passages.embedding IS 'its embedding, a pgvector vector of the model''s dimensions; NULL until made';


--
-- Name: COLUMN passages.embedded_by; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.passages.embedded_by IS 'the embedding model that made it; NULL with no embedding';


--
-- Name: probe_runs; Type: TABLE; Schema: knowledge; Owner: knowledge_owner
--

CREATE TABLE knowledge.probe_runs (
    id uuid DEFAULT uuidv7() NOT NULL,
    stage_run uuid NOT NULL,
    probe uuid NOT NULL,
    subject uuid NOT NULL,
    build uuid NOT NULL,
    outcome text NOT NULL,
    errno integer,
    sqlstate text,
    message text,
    read_back text,
    ran_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT probe_runs_check CHECK (((outcome = 'refused'::text) = ((errno IS NOT NULL) AND (message IS NOT NULL)))),
    CONSTRAINT probe_runs_errno_check CHECK (((errno IS NULL) = (sqlstate IS NULL))),
    CONSTRAINT probe_runs_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT probe_runs_message_check CHECK ((length(message) >= 1)),
    CONSTRAINT probe_runs_outcome_check CHECK ((outcome = ANY (ARRAY['accepted'::text, 'refused'::text, 'changed'::text, 'lost'::text]))),
    CONSTRAINT probe_runs_outcome_check2 CHECK (((outcome = 'changed'::text) = (read_back IS NOT NULL))),
    CONSTRAINT probe_runs_sqlstate_check CHECK ((sqlstate ~ '^[0-9A-Z]{5}$'::text))
);


ALTER TABLE knowledge.probe_runs OWNER TO knowledge_owner;

--
-- Name: TABLE probe_runs; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON TABLE knowledge.probe_runs IS 'one run of one probe on one subject on one build, with the server''s own answer: accepted, refused (its errno, SQLSTATE and message, exactly), changed on read-back, or the connection lost; appended, never changed.';


--
-- Name: COLUMN probe_runs.id; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.probe_runs.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN probe_runs.stage_run; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.probe_runs.stage_run IS 'the stage run that ran it';


--
-- Name: COLUMN probe_runs.probe; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.probe_runs.probe IS 'the probe';


--
-- Name: COLUMN probe_runs.subject; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.probe_runs.subject IS 'the subject it ran on';


--
-- Name: COLUMN probe_runs.build; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.probe_runs.build IS 'the build it ran on';


--
-- Name: COLUMN probe_runs.outcome; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.probe_runs.outcome IS 'accepted; refused with an error; changed: accepted, but read back otherwise than sent; lost: the connection dropped';


--
-- Name: COLUMN probe_runs.errno; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.probe_runs.errno IS 'the server''s error number when refused';


--
-- Name: COLUMN probe_runs.sqlstate; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.probe_runs.sqlstate IS 'its SQLSTATE';


--
-- Name: COLUMN probe_runs.message; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.probe_runs.message IS 'the server''s message, exactly as it gave it';


--
-- Name: COLUMN probe_runs.read_back; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.probe_runs.read_back IS 'what was read back when it changed';


--
-- Name: COLUMN probe_runs.ran_at; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.probe_runs.ran_at IS 'when';


--
-- Name: probes; Type: TABLE; Schema: knowledge; Owner: knowledge_owner
--

CREATE TABLE knowledge.probes (
    id uuid DEFAULT uuidv7() NOT NULL,
    key text NOT NULL,
    kind uuid NOT NULL,
    aspect text NOT NULL,
    statements text NOT NULL,
    accepted_means text NOT NULL,
    refused_means text NOT NULL,
    CONSTRAINT probes_accepted_means_check CHECK ((length(accepted_means) >= 1)),
    CONSTRAINT probes_aspect_check CHECK ((aspect ~ '^[a-z][a-z0-9_]*$'::text)),
    CONSTRAINT probes_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT probes_key_check CHECK ((key ~ '^[a-z][a-z0-9_.]*$'::text)),
    CONSTRAINT probes_refused_means_check CHECK ((length(refused_means) >= 1)),
    CONSTRAINT probes_statements_check CHECK ((length(statements) >= 1))
);


ALTER TABLE knowledge.probes OWNER TO knowledge_owner;

--
-- Name: TABLE probes; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON TABLE knowledge.probes IS 'one test the refresher runs on every build, kept as data: its statements, the subject it tests, and what each outcome means, so a fact a catalog cannot state is proven on the server itself.';


--
-- Name: COLUMN probes.id; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.probes.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN probes.key; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.probes.key IS 'as tools name it (variable.set_global, keyword.reserved)';


--
-- Name: COLUMN probes.kind; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.probes.kind IS 'the kind of subject it tests';


--
-- Name: COLUMN probes.aspect; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.probes.aspect IS 'what of the subject it tests (settable_global, reserved)';


--
-- Name: COLUMN probes.statements; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.probes.statements IS 'the statements it sends, {subject} standing for the subject''s name (SET GLOBAL {subject} = @@GLOBAL.{subject};)';


--
-- Name: COLUMN probes.accepted_means; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.probes.accepted_means IS 'what it proves when the server accepts it';


--
-- Name: COLUMN probes.refused_means; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.probes.refused_means IS 'what it proves when the server refuses it';


--
-- Name: refreshes; Type: TABLE; Schema: knowledge; Owner: knowledge_owner
--

CREATE TABLE knowledge.refreshes (
    id uuid DEFAULT uuidv7() NOT NULL,
    asked_by text NOT NULL,
    reason text NOT NULL,
    tools text NOT NULL,
    started_at timestamp with time zone DEFAULT now() NOT NULL,
    ended_at timestamp with time zone,
    outcome text DEFAULT 'running'::text NOT NULL,
    CONSTRAINT refreshes_asked_by_check CHECK ((length(asked_by) >= 1)),
    CONSTRAINT refreshes_check CHECK (((outcome = 'running'::text) = (ended_at IS NULL))),
    CONSTRAINT refreshes_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT refreshes_outcome_check CHECK ((outcome = ANY (ARRAY['running'::text, 'stored'::text, 'failed'::text]))),
    CONSTRAINT refreshes_reason_check CHECK ((length(reason) >= 1)),
    CONSTRAINT refreshes_tools_check CHECK ((length(tools) >= 1))
);


ALTER TABLE knowledge.refreshes OWNER TO knowledge_owner;

--
-- Name: TABLE refreshes; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON TABLE knowledge.refreshes IS 'one run of the refresher, the one process that writes the knowledge, asked for by a person (harvesting is costly, so it runs on demand only): who asked, why, the tools'' versions, and how it ended.';


--
-- Name: COLUMN refreshes.id; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.refreshes.id IS 'a UUIDv7 made with its row: refreshes order by it';


--
-- Name: COLUMN refreshes.asked_by; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.refreshes.asked_by IS 'who asked for it, as they sign in (an account, a person''s name)';


--
-- Name: COLUMN refreshes.reason; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.refreshes.reason IS 'what it was asked for (new release 8.4.14; again for 8.0.46)';


--
-- Name: COLUMN refreshes.tools; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.refreshes.tools IS 'the repository commit its tools ran from, so any fact can be made again the same way';


--
-- Name: COLUMN refreshes.started_at; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.refreshes.started_at IS 'when it began';


--
-- Name: COLUMN refreshes.ended_at; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.refreshes.ended_at IS 'when it ended; NULL while it runs';


--
-- Name: COLUMN refreshes.outcome; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.refreshes.outcome IS 'running; stored: every stage passed its checks and wrote its rows; failed: a stage did not, and wrote nothing';


--
-- Name: rule_crossings; Type: TABLE; Schema: knowledge; Owner: knowledge_owner
--

CREATE TABLE knowledge.rule_crossings (
    id uuid DEFAULT uuidv7() NOT NULL,
    rule uuid NOT NULL,
    leads_to uuid NOT NULL,
    why text NOT NULL,
    CONSTRAINT rule_crossings_check CHECK ((rule <> leads_to)),
    CONSTRAINT rule_crossings_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT rule_crossings_why_check CHECK ((length(why) >= 1))
);


ALTER TABLE knowledge.rule_crossings OWNER TO knowledge_owner;

--
-- Name: TABLE rule_crossings; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON TABLE knowledge.rule_crossings IS 'one rule leading into another dimension (a version moved by dump and load starts a fresh server, so the scheduling rule over its defaults applies too), so an answer follows a consequence across the teeth.';


--
-- Name: COLUMN rule_crossings.id; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.rule_crossings.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN rule_crossings.rule; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.rule_crossings.rule IS 'the rule that leads';


--
-- Name: COLUMN rule_crossings.leads_to; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.rule_crossings.leads_to IS 'the rule it leads into';


--
-- Name: COLUMN rule_crossings.why; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.rule_crossings.why IS 'why, in one sentence (a dump and load starts a fresh server, whose defaults then apply)';


--
-- Name: rule_evidence; Type: TABLE; Schema: knowledge; Owner: knowledge_owner
--

CREATE TABLE knowledge.rule_evidence (
    id uuid DEFAULT uuidv7() NOT NULL,
    rule uuid NOT NULL,
    probe_run uuid,
    passage uuid,
    harvest uuid,
    CONSTRAINT rule_evidence_check CHECK ((num_nonnulls(probe_run, passage, harvest) = 1)),
    CONSTRAINT rule_evidence_id_check CHECK ((uuid_extract_version(id) = 7))
);


ALTER TABLE knowledge.rule_evidence OWNER TO knowledge_owner;

--
-- Name: TABLE rule_evidence; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON TABLE knowledge.rule_evidence IS 'what a rule rests on, each one row of evidence: a probe run that proves it, a passage that documents it, or a harvest that lists what it depends on.';


--
-- Name: COLUMN rule_evidence.id; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.rule_evidence.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN rule_evidence.rule; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.rule_evidence.rule IS 'the rule';


--
-- Name: COLUMN rule_evidence.probe_run; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.rule_evidence.probe_run IS 'a probe run that proves it';


--
-- Name: COLUMN rule_evidence.passage; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.rule_evidence.passage IS 'a passage that documents it';


--
-- Name: COLUMN rule_evidence.harvest; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.rule_evidence.harvest IS 'a harvest it depends on';


--
-- Name: rule_fact_conditions; Type: TABLE; Schema: knowledge; Owner: knowledge_owner
--

CREATE TABLE knowledge.rule_fact_conditions (
    id uuid DEFAULT uuidv7() NOT NULL,
    rule uuid NOT NULL,
    grp integer NOT NULL,
    subject uuid,
    subject_kind uuid,
    by_trait uuid,
    aspect text NOT NULL,
    test text NOT NULL,
    value text,
    CONSTRAINT rule_fact_conditions_aspect_check CHECK ((aspect ~ '^[a-z][a-z0-9_]*$'::text)),
    CONSTRAINT rule_fact_conditions_check CHECK (((test = ANY (ARRAY['becomes'::text, 'was'::text, 'is'::text, 'is_not'::text])) = (value IS NOT NULL))),
    CONSTRAINT rule_fact_conditions_grp_check CHECK ((grp >= 1)),
    CONSTRAINT rule_fact_conditions_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT rule_fact_conditions_subject_check CHECK ((((subject IS NOT NULL) AND (subject_kind IS NULL) AND (by_trait IS NULL)) OR ((subject IS NULL) AND (subject_kind IS NOT NULL) AND (by_trait IS NOT NULL)))),
    CONSTRAINT rule_fact_conditions_test_check CHECK ((test = ANY (ARRAY['differs'::text, 'becomes'::text, 'was'::text, 'absent_after'::text, 'absent_before'::text, 'is'::text, 'is_not'::text])))
);


ALTER TABLE knowledge.rule_fact_conditions OWNER TO knowledge_owner;

--
-- Name: TABLE rule_fact_conditions; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON TABLE knowledge.rule_fact_conditions IS 'a rule''s condition on a fact: of one subject, or of every subject of a kind a design trait''s value names (the setting, privilege or collation the design uses); its aspect differs between the builds, becomes or was a value, is absent after or before, or, on the design''s own build, is or is not a value; conditions of one group all hold, and any group holding fires the rule.';


--
-- Name: COLUMN rule_fact_conditions.id; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.rule_fact_conditions.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN rule_fact_conditions.rule; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.rule_fact_conditions.rule IS 'the rule';


--
-- Name: COLUMN rule_fact_conditions.grp; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.rule_fact_conditions.grp IS 'its group within the rule';


--
-- Name: COLUMN rule_fact_conditions.subject; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.rule_fact_conditions.subject IS 'the one subject (the system variable event_scheduler); NULL when the subject is named by a trait''s value';


--
-- Name: COLUMN rule_fact_conditions.subject_kind; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.rule_fact_conditions.subject_kind IS 'the kind of subject a trait''s value names (system_variable); NULL with one subject';


--
-- Name: COLUMN rule_fact_conditions.by_trait; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.rule_fact_conditions.by_trait IS 'the design trait whose value is the subject''s name (an instance setting''s name, a privilege, a table''s collation): one rule for every subject the design uses; NULL with one subject';


--
-- Name: COLUMN rule_fact_conditions.aspect; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.rule_fact_conditions.aspect IS 'its aspect (default_global, present)';


--
-- Name: COLUMN rule_fact_conditions.test; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.rule_fact_conditions.test IS 'across a move between builds: differs, becomes the value after, was the value before, is not on the build after, was not on the build before; on the design''s own build (a move on one server: set, grant, drop_account): is, or is not, the value';


--
-- Name: COLUMN rule_fact_conditions.value; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.rule_fact_conditions.value IS 'the value for becomes, was, is and is_not; NULL otherwise';


--
-- Name: rule_move_conditions; Type: TABLE; Schema: knowledge; Owner: knowledge_owner
--

CREATE TABLE knowledge.rule_move_conditions (
    id uuid DEFAULT uuidv7() NOT NULL,
    rule uuid NOT NULL,
    grp integer NOT NULL,
    parameter text NOT NULL,
    test text NOT NULL,
    value text NOT NULL,
    CONSTRAINT rule_move_conditions_grp_check CHECK ((grp >= 1)),
    CONSTRAINT rule_move_conditions_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT rule_move_conditions_parameter_check CHECK ((parameter ~ '^[a-z][a-z0-9_]*$'::text)),
    CONSTRAINT rule_move_conditions_test_check CHECK ((test = ANY (ARRAY['equals'::text, 'not_equals'::text, 'in'::text, 'not_in'::text]))),
    CONSTRAINT rule_move_conditions_value_check CHECK ((length(value) >= 1))
);


ALTER TABLE knowledge.rule_move_conditions OWNER TO knowledge_owner;

--
-- Name: TABLE rule_move_conditions; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON TABLE knowledge.rule_move_conditions IS 'a rule''s condition on the move itself (the value a setting goes to, the method of an upgrade, the account dropped); conditions of one group all hold, and any group holding fires the rule.';


--
-- Name: COLUMN rule_move_conditions.id; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.rule_move_conditions.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN rule_move_conditions.rule; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.rule_move_conditions.rule IS 'the rule';


--
-- Name: COLUMN rule_move_conditions.grp; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.rule_move_conditions.grp IS 'its group within the rule';


--
-- Name: COLUMN rule_move_conditions.parameter; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.rule_move_conditions.parameter IS 'the move''s parameter (to_value, method, account)';


--
-- Name: COLUMN rule_move_conditions.test; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.rule_move_conditions.test IS 'how it is compared';


--
-- Name: COLUMN rule_move_conditions.value; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.rule_move_conditions.value IS 'the value; for in and not_in, values separated by commas (OFF,DISABLED)';


--
-- Name: rule_trait_conditions; Type: TABLE; Schema: knowledge; Owner: knowledge_owner
--

CREATE TABLE knowledge.rule_trait_conditions (
    id uuid DEFAULT uuidv7() NOT NULL,
    rule uuid NOT NULL,
    grp integer NOT NULL,
    trait uuid NOT NULL,
    test text NOT NULL,
    value text,
    CONSTRAINT rule_trait_conditions_check CHECK (((test = ANY (ARRAY['equals'::text, 'not_equals'::text, 'starts_with'::text, 'contains_item'::text, 'matches'::text])) = (value IS NOT NULL))),
    CONSTRAINT rule_trait_conditions_grp_check CHECK ((grp >= 1)),
    CONSTRAINT rule_trait_conditions_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT rule_trait_conditions_test_check CHECK ((test = ANY (ARRAY['equals'::text, 'not_equals'::text, 'starts_with'::text, 'contains_item'::text, 'matches'::text, 'is_null'::text, 'not_null'::text, 'any'::text])))
);


ALTER TABLE knowledge.rule_trait_conditions OWNER TO knowledge_owner;

--
-- Name: TABLE rule_trait_conditions; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON TABLE knowledge.rule_trait_conditions IS 'a rule''s condition on a design''s object: a registered trait (a column of its design tables) compared with a value; conditions of one group all hold, and any group holding fires the rule.';


--
-- Name: COLUMN rule_trait_conditions.id; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.rule_trait_conditions.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN rule_trait_conditions.rule; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.rule_trait_conditions.rule IS 'the rule';


--
-- Name: COLUMN rule_trait_conditions.grp; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.rule_trait_conditions.grp IS 'its group within the rule';


--
-- Name: COLUMN rule_trait_conditions.trait; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.rule_trait_conditions.trait IS 'the trait tested';


--
-- Name: COLUMN rule_trait_conditions.test; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.rule_trait_conditions.test IS 'how it is compared; contains_item: the value is one item of a comma-separated list (a flag of sql_mode); matches: the value, a POSIX regular expression, matches it (a body naming PASSWORD()); any: every object of the trait''s kind';


--
-- Name: COLUMN rule_trait_conditions.value; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.rule_trait_conditions.value IS 'the value compared with; NULL for is_null, not_null and any';


--
-- Name: rules; Type: TABLE; Schema: knowledge; Owner: knowledge_owner
--

CREATE TABLE knowledge.rules (
    id uuid DEFAULT uuidv7() NOT NULL,
    engine text NOT NULL,
    key text NOT NULL,
    dimension uuid NOT NULL,
    move text NOT NULL,
    verdict text NOT NULL,
    reach text NOT NULL,
    sentence text NOT NULL,
    state text NOT NULL,
    proposed_by uuid NOT NULL,
    accepted_by text,
    CONSTRAINT rules_accepted_by_check CHECK ((length(accepted_by) >= 1)),
    CONSTRAINT rules_check CHECK (((state = 'proposed'::text) = (accepted_by IS NULL))),
    CONSTRAINT rules_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT rules_key_check CHECK ((key ~ '^[a-z][a-z0-9_.]*$'::text)),
    CONSTRAINT rules_move_check CHECK ((move = ANY (ARRAY['upgrade'::text, 'downgrade'::text, 'set'::text, 'lock'::text, 'drop_account'::text, 'grant'::text, 'revoke'::text, 'add'::text, 'remove'::text, 'modify'::text, 'rename'::text, 'move_server'::text]))),
    CONSTRAINT rules_reach_check CHECK ((reach = ANY (ARRAY['hard'::text, 'soft'::text]))),
    CONSTRAINT rules_sentence_check CHECK ((length(sentence) >= 1)),
    CONSTRAINT rules_state_check CHECK ((state = ANY (ARRAY['proposed'::text, 'documented'::text, 'proven'::text, 'retired'::text]))),
    CONSTRAINT rules_verdict_check CHECK ((verdict = ANY (ARRAY['breaks'::text, 'changes'::text, 'clear'::text, 'working'::text])))
);


ALTER TABLE knowledge.rules OWNER TO knowledge_owner;

--
-- Name: TABLE rules; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON TABLE knowledge.rules IS 'one rule of an engine, as a row, never code: the dimension it belongs to, the move it judges (an upgrade, a setting changed, an account dropped, an object renamed), its verdict on what it catches, hard or soft, its sentence and how it is known; its conditions, evidence and crossings are rows of their own.';


--
-- Name: COLUMN rules.id; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.rules.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN rules.engine; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.rules.engine IS 'the engine whose designs it judges';


--
-- Name: COLUMN rules.key; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.rules.key IS 'as tools and screens name it (scheduling.events_stop)';


--
-- Name: COLUMN rules.dimension; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.rules.dimension IS 'the dimension (a tooth) it belongs to';


--
-- Name: COLUMN rules.move; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.rules.move IS 'the move it judges';


--
-- Name: COLUMN rules.verdict; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.rules.verdict IS 'what it says of each object it catches: breaks, changes, clear, or still being worked out';


--
-- Name: COLUMN rules.reach; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.rules.reach IS 'hard: across versions of one engine; soft: across flavors or engines';


--
-- Name: COLUMN rules.sentence; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.rules.sentence IS 'what it says, as the screens show it (with the Event Scheduler off, no scheduled event runs)';


--
-- Name: COLUMN rules.state; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.rules.state IS 'proposed by the refresher''s inference and not yet accepted; documented: accepted, resting on passages; proven: resting on probe runs; retired: no longer applied';


--
-- Name: COLUMN rules.proposed_by; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.rules.proposed_by IS 'the stage run that proposed or recorded it';


--
-- Name: COLUMN rules.accepted_by; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.rules.accepted_by IS 'who accepted it; NULL while proposed';


--
-- Name: sources; Type: TABLE; Schema: knowledge; Owner: knowledge_owner
--

CREATE TABLE knowledge.sources (
    id uuid DEFAULT uuidv7() NOT NULL,
    kind text NOT NULL,
    locator text NOT NULL,
    engine_version text,
    sha256 text NOT NULL,
    read_by uuid NOT NULL,
    read_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT sources_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT sources_kind_check CHECK ((kind = ANY (ARRAY['manual'::text, 'release_notes'::text, 'source_code'::text, 'upgrade_checker'::text]))),
    CONSTRAINT sources_locator_check CHECK ((length(locator) >= 1)),
    CONSTRAINT sources_sha256_check CHECK ((sha256 ~ '^[0-9a-f]{64}$'::text))
);


ALTER TABLE knowledge.sources OWNER TO knowledge_owner;

--
-- Name: TABLE sources; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON TABLE knowledge.sources IS 'one document or file read as evidence (a manual page, a release note, a source file at a release''s tag, the upgrade checker''s report), with where it is and its content''s hash, so a changed page is read again and the old one kept.';


--
-- Name: COLUMN sources.id; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.sources.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN sources.kind; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.sources.kind IS 'what it is';


--
-- Name: COLUMN sources.locator; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.sources.locator IS 'where: a page''s address, or a file''s path at a tag (mysql-server@mysql-8.0.46:sql/sys_vars.cc)';


--
-- Name: COLUMN sources.engine_version; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.sources.engine_version IS 'the version it speaks of; NULL for one that speaks of several';


--
-- Name: COLUMN sources.sha256; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.sources.sha256 IS 'its content''s hash as read';


--
-- Name: COLUMN sources.read_by; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.sources.read_by IS 'the stage run that read it';


--
-- Name: COLUMN sources.read_at; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.sources.read_at IS 'when';


--
-- Name: stage_runs; Type: TABLE; Schema: knowledge; Owner: knowledge_owner
--

CREATE TABLE knowledge.stage_runs (
    id uuid DEFAULT uuidv7() NOT NULL,
    refresh uuid NOT NULL,
    stage text NOT NULL,
    build uuid,
    tool text NOT NULL,
    started_at timestamp with time zone DEFAULT now() NOT NULL,
    ended_at timestamp with time zone,
    outcome text DEFAULT 'running'::text NOT NULL,
    rows integer,
    errno integer,
    sqlstate text,
    message text,
    CONSTRAINT stage_runs_check CHECK (((outcome = 'running'::text) = (ended_at IS NULL))),
    CONSTRAINT stage_runs_errno_check CHECK (((errno IS NULL) = (sqlstate IS NULL))),
    CONSTRAINT stage_runs_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT stage_runs_message_check CHECK ((length(message) >= 1)),
    CONSTRAINT stage_runs_outcome_check CHECK ((outcome = ANY (ARRAY['running'::text, 'passed'::text, 'failed'::text]))),
    CONSTRAINT stage_runs_outcome_check2 CHECK (((outcome <> 'passed'::text) OR (rows IS NOT NULL))),
    CONSTRAINT stage_runs_outcome_check3 CHECK (((outcome <> 'failed'::text) OR (message IS NOT NULL))),
    CONSTRAINT stage_runs_rows_check CHECK ((rows >= 0)),
    CONSTRAINT stage_runs_sqlstate_check CHECK ((sqlstate ~ '^[0-9A-Z]{5}$'::text)),
    CONSTRAINT stage_runs_stage_check CHECK ((stage = ANY (ARRAY['find_builds'::text, 'harvest'::text, 'probe'::text, 'read_source'::text, 'read_manual'::text, 'infer'::text, 'prove_whole'::text, 'pack'::text]))),
    CONSTRAINT stage_runs_tool_check CHECK ((tool ~ '^tools/[a-z0-9_/]+\.py( [a-z0-9_:.,-]+)?$'::text))
);


ALTER TABLE knowledge.stage_runs OWNER TO knowledge_owner;

--
-- Name: TABLE stage_runs; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON TABLE knowledge.stage_runs IS 'one stage of one refresh (finding builds, a harvest, the probes, reading the source or the manual, inferring, proving the whole, packing), on one build or none, with its tool, its count and how it ended; every row of evidence and every fact names the stage run that wrote it.';


--
-- Name: COLUMN stage_runs.id; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.stage_runs.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN stage_runs.refresh; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.stage_runs.refresh IS 'the refresh it is part of';


--
-- Name: COLUMN stage_runs.stage; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.stage_runs.stage IS 'which stage';


--
-- Name: COLUMN stage_runs.build; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.stage_runs.build IS 'the build it ran on; NULL for a stage of no one build (finding builds, packing)';


--
-- Name: COLUMN stage_runs.tool; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.stage_runs.tool IS 'the tool and what it was asked for (tools/mysql/variables_harvest.py system_variable)';


--
-- Name: COLUMN stage_runs.started_at; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.stage_runs.started_at IS 'when it began';


--
-- Name: COLUMN stage_runs.ended_at; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.stage_runs.ended_at IS 'when it ended; NULL while it runs';


--
-- Name: COLUMN stage_runs.outcome; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.stage_runs.outcome IS 'running; passed: its checks passed and its rows are written; failed: a check failed or it stopped, and nothing of it is a fact';


--
-- Name: COLUMN stage_runs.rows; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.stage_runs.rows IS 'how many rows it wrote; NULL while it runs';


--
-- Name: COLUMN stage_runs.errno; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.stage_runs.errno IS 'a server''s error that stopped it, as the server gave it; NULL otherwise';


--
-- Name: COLUMN stage_runs.sqlstate; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.stage_runs.sqlstate IS 'that error''s SQLSTATE';


--
-- Name: COLUMN stage_runs.message; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.stage_runs.message IS 'what stopped it, in the server''s or the tool''s own words; NULL when it passed';


--
-- Name: subject_categories; Type: TABLE; Schema: knowledge; Owner: knowledge_owner
--

CREATE TABLE knowledge.subject_categories (
    id uuid DEFAULT uuidv7() NOT NULL,
    subject uuid NOT NULL,
    category text NOT NULL,
    written_by uuid NOT NULL,
    CONSTRAINT subject_categories_category_check CHECK ((length(category) >= 1)),
    CONSTRAINT subject_categories_id_check CHECK ((uuid_extract_version(id) = 7))
);


ALTER TABLE knowledge.subject_categories OWNER TO knowledge_owner;

--
-- Name: TABLE subject_categories; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON TABLE knowledge.subject_categories IS 'what a subject governs, our grouping and not the engine''s (a system variable under replication, InnoDB, security), declared by each engine and written by the refresher, so a screen groups any engine''s subjects without naming them.';


--
-- Name: COLUMN subject_categories.id; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.subject_categories.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN subject_categories.subject; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.subject_categories.subject IS 'the subject (the system variable innodb_buffer_pool_size)';


--
-- Name: COLUMN subject_categories.category; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.subject_categories.category IS 'what it governs, as the screens name it (InnoDB)';


--
-- Name: COLUMN subject_categories.written_by; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.subject_categories.written_by IS 'the refresher''s stage run that wrote it, from the engine''s declaration';


--
-- Name: subject_kinds; Type: TABLE; Schema: knowledge; Owner: knowledge_owner
--

CREATE TABLE knowledge.subject_kinds (
    id uuid DEFAULT uuidv7() NOT NULL,
    engine text NOT NULL,
    key text NOT NULL,
    name text NOT NULL,
    dimension uuid NOT NULL,
    facts text NOT NULL,
    CONSTRAINT subject_kinds_facts_check CHECK ((facts ~ '^[a-z][a-z0-9_]*\.[a-z][a-z0-9_]*$'::text)),
    CONSTRAINT subject_kinds_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT subject_kinds_key_check CHECK ((key ~ '^[a-z][a-z0-9_]*$'::text)),
    CONSTRAINT subject_kinds_name_check CHECK ((length(name) >= 1))
);


ALTER TABLE knowledge.subject_kinds OWNER TO knowledge_owner;

--
-- Name: TABLE subject_kinds; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON TABLE knowledge.subject_kinds IS 'the kinds of thing an engine''s facts are about (a system variable, a privilege, a reserved word, a character set), each in a dimension and held by one typed table of its engine; declared by the engine''s seeds.';


--
-- Name: COLUMN subject_kinds.id; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.subject_kinds.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN subject_kinds.engine; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.subject_kinds.engine IS 'the engine';


--
-- Name: COLUMN subject_kinds.key; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.subject_kinds.key IS 'as the engine names it (system_variable)';


--
-- Name: COLUMN subject_kinds.name; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.subject_kinds.name IS 'as people say it (System variable)';


--
-- Name: COLUMN subject_kinds.dimension; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.subject_kinds.dimension IS 'the dimension a change of it belongs to (server.settings)';


--
-- Name: COLUMN subject_kinds.facts; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.subject_kinds.facts IS 'the engine''s typed table holding its facts (engine_mysql.k_variables_at)';


--
-- Name: subjects; Type: TABLE; Schema: knowledge; Owner: knowledge_owner
--

CREATE TABLE knowledge.subjects (
    id uuid DEFAULT uuidv7() NOT NULL,
    kind uuid NOT NULL,
    name text NOT NULL,
    first_seen uuid NOT NULL,
    CONSTRAINT subjects_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT subjects_name_check CHECK ((length(name) >= 1))
);


ALTER TABLE knowledge.subjects OWNER TO knowledge_owner;

--
-- Name: TABLE subjects; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON TABLE knowledge.subjects IS 'one thing facts are about (the system variable event_scheduler, the privilege SET_ANY_DEFINER), named as the engine names it, unique within its kind; made by the refresher the first time a harvest, a probe or a source meets it.';


--
-- Name: COLUMN subjects.id; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.subjects.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN subjects.kind; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.subjects.kind IS 'its kind';


--
-- Name: COLUMN subjects.name; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.subjects.name IS 'as the engine names it, exactly (event_scheduler)';


--
-- Name: COLUMN subjects.first_seen; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.subjects.first_seen IS 'the stage run that first met it';


--
-- Name: traits; Type: TABLE; Schema: knowledge; Owner: knowledge_owner
--

CREATE TABLE knowledge.traits (
    id uuid DEFAULT uuidv7() NOT NULL,
    engine text NOT NULL,
    object_kind text,
    key text NOT NULL,
    table_name text NOT NULL,
    column_name text NOT NULL,
    joins_by text DEFAULT 'id'::text NOT NULL,
    CONSTRAINT traits_check CHECK ((split_part(object_kind, '/'::text, 1) = engine)),
    CONSTRAINT traits_column_name_check CHECK ((column_name ~ '^[a-z][a-z0-9_]*$'::text)),
    CONSTRAINT traits_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT traits_joins_by_check CHECK ((joins_by = ANY (ARRAY['id'::text, 'object'::text, 'grantee'::text, 'design'::text]))),
    CONSTRAINT traits_joins_by_check2 CHECK (((joins_by = 'design'::text) = (object_kind IS NULL))),
    CONSTRAINT traits_key_check CHECK ((key ~ '^[a-z][a-z0-9_]*$'::text)),
    CONSTRAINT traits_table_name_check CHECK ((table_name ~ '^[a-z][a-z0-9_]*\.[a-z][a-z0-9_]*$'::text))
);


ALTER TABLE knowledge.traits OWNER TO knowledge_owner;

--
-- Name: TABLE traits; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON TABLE knowledge.traits IS 'a column of an engine''s design tables a rule may test (a table''s collation, the sql_mode a routine was made under, an event''s time zone, a privilege an account holds, a setting of the instance), registered by the engine with how its table reaches what is judged, so every trait condition names a real column and the evaluator joins it without a special case.';


--
-- Name: COLUMN traits.id; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.traits.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN traits.engine; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.traits.engine IS 'the engine whose design tables hold it';


--
-- Name: COLUMN traits.object_kind; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.traits.object_kind IS 'the kind of object it belongs to (mysql/event); NULL for a trait of the whole instance (joins_by design)';


--
-- Name: COLUMN traits.key; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.traits.key IS 'as rules name it (time_zone)';


--
-- Name: COLUMN traits.table_name; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.traits.table_name IS 'the table holding it (engine_mysql.events; cortex.objects for what every object has)';


--
-- Name: COLUMN traits.column_name; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.traits.column_name IS 'its column (time_zone)';


--
-- Name: COLUMN traits.joins_by; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.traits.joins_by IS 'how a row of its table reaches what is judged: id (the row is the object, its id the object''s), object (its object column), grantee (its grantee column, the account), design (its design: one instance per design)';


--
-- Name: verifications; Type: TABLE; Schema: knowledge; Owner: knowledge_owner
--

CREATE TABLE knowledge.verifications (
    id uuid DEFAULT uuidv7() NOT NULL,
    stage_run uuid NOT NULL,
    check_key text NOT NULL,
    passed boolean NOT NULL,
    found text NOT NULL,
    checked_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT verifications_check_key_check CHECK ((check_key ~ '^[a-z][a-z0-9_]*$'::text)),
    CONSTRAINT verifications_found_check CHECK ((length(found) >= 1)),
    CONSTRAINT verifications_id_check CHECK ((uuid_extract_version(id) = 7))
);


ALTER TABLE knowledge.verifications OWNER TO knowledge_owner;

--
-- Name: TABLE verifications; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON TABLE knowledge.verifications IS 'one self-check of one stage run (two fresh servers agree, the count matches the server''s own, the probe script reached its end, the source matches the harvest), passed or failed, with what it found; a stage writes its rows only when all of its checks passed.';


--
-- Name: COLUMN verifications.id; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.verifications.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN verifications.stage_run; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.verifications.stage_run IS 'the stage run it checked';


--
-- Name: COLUMN verifications.check_key; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.verifications.check_key IS 'which check (two_runs_agree, count_matches_server, script_reached_end, source_matches_harvest)';


--
-- Name: COLUMN verifications.passed; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.verifications.passed IS 'whether it passed';


--
-- Name: COLUMN verifications.found; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.verifications.found IS 'what it found, in words and numbers (655 = 655; 0 probe results differ; 3 lines not reached)';


--
-- Name: COLUMN verifications.checked_at; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.verifications.checked_at IS 'when';


--
-- Name: capture_items; Type: TABLE; Schema: sonar; Owner: sonar_owner
--

CREATE TABLE sonar.capture_items (
    id uuid DEFAULT uuidv7() NOT NULL,
    capture uuid NOT NULL,
    "position" integer NOT NULL,
    step text NOT NULL,
    source text NOT NULL,
    statement text NOT NULL,
    namespace text,
    object_name text,
    state text DEFAULT 'planned'::text NOT NULL,
    tries integer DEFAULT 0 NOT NULL,
    rows_returned bigint,
    errno integer,
    sqlstate text,
    message text,
    read_at timestamp with time zone,
    CONSTRAINT capture_items_check CHECK (((state = 'done'::text) = (rows_returned IS NOT NULL))),
    CONSTRAINT capture_items_check1 CHECK (((state = 'refused'::text) = ((errno IS NOT NULL) AND (message IS NOT NULL)))),
    CONSTRAINT capture_items_check2 CHECK (((state = ANY (ARRAY['planned'::text, 'skipped'::text])) = (read_at IS NULL))),
    CONSTRAINT capture_items_check3 CHECK (((errno IS NULL) = (sqlstate IS NULL))),
    CONSTRAINT capture_items_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT capture_items_message_check CHECK ((length(message) >= 1)),
    CONSTRAINT capture_items_namespace_check CHECK ((length(namespace) >= 1)),
    CONSTRAINT capture_items_object_name_check CHECK ((length(object_name) >= 1)),
    CONSTRAINT capture_items_position_check CHECK (("position" >= 1)),
    CONSTRAINT capture_items_rows_returned_check CHECK ((rows_returned >= 0)),
    CONSTRAINT capture_items_source_check CHECK ((length(source) >= 1)),
    CONSTRAINT capture_items_sqlstate_check CHECK ((sqlstate ~ '^[0-9A-Z]{5}$'::text)),
    CONSTRAINT capture_items_state_check CHECK ((state = ANY (ARRAY['planned'::text, 'done'::text, 'gone'::text, 'refused'::text, 'skipped'::text]))),
    CONSTRAINT capture_items_statement_check CHECK ((length(statement) >= 1)),
    CONSTRAINT capture_items_step_check CHECK ((step ~ '^[a-z][a-z0-9_]*$'::text)),
    CONSTRAINT capture_items_tries_check CHECK ((tries >= 0))
);


ALTER TABLE sonar.capture_items OWNER TO sonar_owner;

--
-- Name: TABLE capture_items; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON TABLE sonar.capture_items IS 'the plan of a capture, an item a row: a catalog batch or one SHOW CREATE, in the order it is read, and how it ended; an item done is not read again when a stopped capture goes on (docs/reading_a_source.xml)';


--
-- Name: COLUMN capture_items.id; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.capture_items.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN capture_items.capture; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.capture_items.capture IS 'the capture';


--
-- Name: COLUMN capture_items."position"; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.capture_items."position" IS 'its place in the plan: 1 first';


--
-- Name: COLUMN capture_items.step; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.capture_items.step IS 'the step it belongs to, as its engine declares it in sonar.steps (tables, views_routines)';


--
-- Name: COLUMN capture_items.source; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.capture_items.source IS 'what it asks, in the engine''s names (information_schema.COLUMNS, SHOW CREATE VIEW)';


--
-- Name: COLUMN capture_items.statement; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.capture_items.statement IS 'the statement, exactly as it is sent';


--
-- Name: COLUMN capture_items.namespace; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.capture_items.namespace IS 'the database it reads, as the source names it; NULL for the server''s own';


--
-- Name: COLUMN capture_items.object_name; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.capture_items.object_name IS 'the one object it reads, by its name as the source gives it (a SHOW CREATE''s); NULL for a batch';


--
-- Name: COLUMN capture_items.state; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.capture_items.state IS 'planned; done; gone (its object was dropped before it was read); refused (the source''s error below); skipped (left out by the person, or after the capture stopped)';


--
-- Name: COLUMN capture_items.tries; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.capture_items.tries IS 'how many times it was sent';


--
-- Name: COLUMN capture_items.rows_returned; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.capture_items.rows_returned IS 'how many rows it returned, when done';


--
-- Name: COLUMN capture_items.errno; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.capture_items.errno IS 'the source''s error number, when refused';


--
-- Name: COLUMN capture_items.sqlstate; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.capture_items.sqlstate IS 'its SQLSTATE';


--
-- Name: COLUMN capture_items.message; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.capture_items.message IS 'the source''s message, exactly as it gave it';


--
-- Name: COLUMN capture_items.read_at; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.capture_items.read_at IS 'when its answer came: the moment this part of the source was read';


--
-- Name: capture_kinds; Type: TABLE; Schema: sonar; Owner: sonar_owner
--

CREATE TABLE sonar.capture_kinds (
    id text NOT NULL,
    name text NOT NULL,
    meaning text NOT NULL,
    "position" numeric NOT NULL,
    CONSTRAINT capture_kinds_id_check CHECK ((id ~ '^[a-z][a-z0-9_]*$'::text)),
    CONSTRAINT capture_kinds_meaning_check CHECK ((length(meaning) >= 1)),
    CONSTRAINT capture_kinds_name_check CHECK ((length(name) >= 1)),
    CONSTRAINT capture_kinds_position_check CHECK (("position" > (0)::numeric))
);


ALTER TABLE sonar.capture_kinds OWNER TO sonar_owner;

--
-- Name: TABLE capture_kinds; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON TABLE sonar.capture_kinds IS 'the kinds of capture Sonar makes, each a read of its own; a new kind is a row (docs/reading_a_source.xml)';


--
-- Name: COLUMN capture_kinds.id; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.capture_kinds.id IS 'its id (schema, statistics)';


--
-- Name: COLUMN capture_kinds.name; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.capture_kinds.name IS 'as people say it';


--
-- Name: COLUMN capture_kinds.meaning; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.capture_kinds.meaning IS 'what it reads, in words';


--
-- Name: COLUMN capture_kinds."position"; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.capture_kinds."position" IS 'its place in the list: lowest first';


--
-- Name: capture_rows; Type: TABLE; Schema: sonar; Owner: sonar_owner
--

CREATE TABLE sonar.capture_rows (
    id uuid DEFAULT uuidv7() NOT NULL,
    capture uuid NOT NULL,
    item uuid NOT NULL,
    "position" integer NOT NULL,
    namespace text,
    object_name text,
    part text,
    "row" jsonb NOT NULL,
    CONSTRAINT capture_rows_check CHECK (((part IS NULL) OR (object_name IS NOT NULL))),
    CONSTRAINT capture_rows_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT capture_rows_namespace_check CHECK ((length(namespace) >= 1)),
    CONSTRAINT capture_rows_object_name_check CHECK ((length(object_name) >= 1)),
    CONSTRAINT capture_rows_part_check CHECK ((length(part) >= 1)),
    CONSTRAINT capture_rows_position_check CHECK (("position" >= 1)),
    CONSTRAINT capture_rows_row_check CHECK ((jsonb_typeof("row") = 'object'::text))
)
PARTITION BY LIST (capture);


ALTER TABLE sonar.capture_rows OWNER TO sonar_owner;

--
-- Name: TABLE capture_rows; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON TABLE sonar.capture_rows IS 'what the source answered, a row of its answer a row here: the server''s row exactly as it came (jsonb: its columns differ between versions and engines), with what it is of, typed, to find it; the evidence a schema is populated from, never the model the app reads. Partitioned by capture: each capture''s rows are a table of their own, this table the one over them all; its keys hold the capture, as a partitioned table''s must (docs/reading_a_source.xml)';


--
-- Name: COLUMN capture_rows.id; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.capture_rows.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN capture_rows.capture; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.capture_rows.capture IS 'the capture: its partition';


--
-- Name: COLUMN capture_rows.item; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.capture_rows.item IS 'the item whose answer it is';


--
-- Name: COLUMN capture_rows."position"; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.capture_rows."position" IS 'its place in the item''s answer: 1 first';


--
-- Name: COLUMN capture_rows.namespace; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.capture_rows.namespace IS 'the database it is of, as the source names it; NULL for the server''s own';


--
-- Name: COLUMN capture_rows.object_name; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.capture_rows.object_name IS 'the object it is of (a table, a view, a routine), by its name as the source gives it; NULL for a database''s own row';


--
-- Name: COLUMN capture_rows.part; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.capture_rows.part IS 'the part of the object it is of (a column, an index, a key, a partition); NULL for the object''s own row';


--
-- Name: COLUMN capture_rows."row"; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.capture_rows."row" IS 'the row, exactly as the source returned it: each column by the name the source gave it, its value as the source wrote it (text, number or null)';


--
-- Name: captures; Type: TABLE; Schema: sonar; Owner: sonar_owner
--

CREATE TABLE sonar.captures (
    id uuid DEFAULT uuidv7() NOT NULL,
    workspace uuid NOT NULL,
    kind text NOT NULL,
    engine text NOT NULL,
    source text NOT NULL,
    connection uuid,
    dump_name text,
    dump_sha256 text,
    source_version text,
    flavor text,
    source_identity text,
    account text,
    state text DEFAULT 'probing'::text NOT NULL,
    why text,
    started_at timestamp with time zone DEFAULT now() NOT NULL,
    ended_at timestamp with time zone,
    sharing text DEFAULT 'private'::text NOT NULL,
    design uuid,
    CONSTRAINT captures_check CHECK ((((source = 'dump'::text) = (dump_name IS NOT NULL)) AND ((dump_name IS NULL) = (dump_sha256 IS NULL)))),
    CONSTRAINT captures_check1 CHECK (((source = 'connection'::text) OR (connection IS NULL))),
    CONSTRAINT captures_check2 CHECK (((state = ANY (ARRAY['probing'::text, 'listed'::text, 'reading'::text, 'paused'::text])) = (ended_at IS NULL))),
    CONSTRAINT captures_check3 CHECK (((state = ANY (ARRAY['paused'::text, 'failed'::text, 'cancelled'::text])) = (why IS NOT NULL))),
    CONSTRAINT captures_check4 CHECK (((design IS NULL) OR (state = 'captured'::text))),
    CONSTRAINT captures_dump_name_check CHECK ((length(dump_name) >= 1)),
    CONSTRAINT captures_dump_sha256_check CHECK ((dump_sha256 ~ '^[0-9a-f]{64}$'::text)),
    CONSTRAINT captures_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT captures_sharing_check CHECK ((sharing = ANY (ARRAY['private'::text, 'shared'::text, 'global'::text]))),
    CONSTRAINT captures_source_check CHECK ((source = ANY (ARRAY['connection'::text, 'dump'::text]))),
    CONSTRAINT captures_state_check CHECK ((state = ANY (ARRAY['probing'::text, 'listed'::text, 'reading'::text, 'paused'::text, 'captured'::text, 'failed'::text, 'cancelled'::text]))),
    CONSTRAINT captures_why_check CHECK ((length(why) >= 1))
);


ALTER TABLE sonar.captures OWNER TO sonar_owner;

--
-- Name: TABLE captures; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON TABLE sonar.captures IS 'one capture Sonar made: a read of a source, from a saved connection or a dump, of one kind; what the source answered is its rows (sonar.capture_rows, a table of its own), the plan it followed its items, the settings it ran with rows of sonar.workspace_settings; a workspace''s, shared as it says (docs/reading_a_source.xml)';


--
-- Name: COLUMN captures.id; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.captures.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN captures.workspace; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.captures.workspace IS 'the workspace it belongs to';


--
-- Name: COLUMN captures.kind; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.captures.kind IS 'what it reads, as sonar.capture_kinds declares it';


--
-- Name: COLUMN captures.engine; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.captures.engine IS 'the engine that read it';


--
-- Name: COLUMN captures.source; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.captures.source IS 'connection: read from a server through a saved connection; dump: a dump file replayed into a throwaway server of its version, then read';


--
-- Name: COLUMN captures.connection; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.captures.connection IS 'the connection it was read through; NULL for a dump, or once the connection is removed (the capture is kept)';


--
-- Name: COLUMN captures.dump_name; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.captures.dump_name IS 'the dump file''s name, a dump''s';


--
-- Name: COLUMN captures.dump_sha256; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.captures.dump_sha256 IS 'the dump file''s SHA-256, so the same file is known again';


--
-- Name: COLUMN captures.source_version; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.captures.source_version IS 'the version the source gave, as it gave it';


--
-- Name: COLUMN captures.flavor; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.captures.flavor IS 'the flavour the engine found it to be';


--
-- Name: COLUMN captures.source_identity; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.captures.source_identity IS 'the source''s own identity as it gives it (MySQL: @@server_uuid); NULL for a source that gives none';


--
-- Name: COLUMN captures.account; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.captures.account IS 'the account it read as, as the source named it; never a secret';


--
-- Name: COLUMN captures.state; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.captures.state IS 'probing, listed (its plan made, nothing read), reading, paused, captured, failed, cancelled';


--
-- Name: COLUMN captures.why; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.captures.why IS 'why it paused, failed or was cancelled, in words; never a secret';


--
-- Name: COLUMN captures.started_at; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.captures.started_at IS 'when it began';


--
-- Name: COLUMN captures.ended_at; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.captures.ended_at IS 'when it ended; NULL while it runs or is paused';


--
-- Name: COLUMN captures.sharing; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.captures.sharing IS 'private: its workspace''s; shared: workspaces it is shared with; global: every workspace (shared and global come with workspaces of their own)';


--
-- Name: COLUMN captures.design; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.captures.design IS 'the schema populated from it; NULL until one is, or once that schema is deleted';


--
-- Name: index_activity; Type: TABLE; Schema: sonar; Owner: sonar_owner
--

CREATE TABLE sonar.index_activity (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    capture uuid NOT NULL,
    index uuid NOT NULL,
    reads bigint NOT NULL,
    since timestamp with time zone,
    CONSTRAINT index_activity_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT index_activity_reads_check CHECK ((reads >= 0))
)
PARTITION BY LIST (capture);


ALTER TABLE sonar.index_activity OWNER TO sonar_owner;

--
-- Name: TABLE index_activity; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON TABLE sonar.index_activity IS 'how often an index was read since the server''s counters started, read by a statistics capture (its table its own, compared over time): an index not read is a candidate to look at, never to drop on that alone';


--
-- Name: COLUMN index_activity.id; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.index_activity.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN index_activity.design; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.index_activity.design IS 'the design the index is of';


--
-- Name: COLUMN index_activity.capture; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.index_activity.capture IS 'the statistics capture that read it: its partition';


--
-- Name: COLUMN index_activity.index; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.index_activity.index IS 'the index';


--
-- Name: COLUMN index_activity.reads; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.index_activity.reads IS 'how many times it was read';


--
-- Name: COLUMN index_activity.since; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.index_activity.since IS 'since when the server counted';


--
-- Name: object_activity; Type: TABLE; Schema: sonar; Owner: sonar_owner
--

CREATE TABLE sonar.object_activity (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    capture uuid NOT NULL,
    object uuid NOT NULL,
    reads bigint,
    inserts bigint,
    updates bigint,
    deletes bigint,
    executions bigint,
    since timestamp with time zone,
    CONSTRAINT object_activity_deletes_check CHECK ((deletes >= 0)),
    CONSTRAINT object_activity_executions_check CHECK ((executions >= 0)),
    CONSTRAINT object_activity_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT object_activity_inserts_check CHECK ((inserts >= 0)),
    CONSTRAINT object_activity_reads_check CHECK ((reads >= 0)),
    CONSTRAINT object_activity_updates_check CHECK ((updates >= 0))
)
PARTITION BY LIST (capture);


ALTER TABLE sonar.object_activity OWNER TO sonar_owner;

--
-- Name: TABLE object_activity; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON TABLE sonar.object_activity IS 'what an object did since the server''s counters started, read by a statistics capture (its table its own, compared over time): a table''s reads and writes, a routine''s executions';


--
-- Name: COLUMN object_activity.id; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.object_activity.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN object_activity.design; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.object_activity.design IS 'the design the object is of';


--
-- Name: COLUMN object_activity.capture; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.object_activity.capture IS 'the statistics capture that read it: its partition';


--
-- Name: COLUMN object_activity.object; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.object_activity.object IS 'the object';


--
-- Name: COLUMN object_activity.reads; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.object_activity.reads IS 'rows or reads, as the server counts them, for a table; NULL otherwise';


--
-- Name: COLUMN object_activity.inserts; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.object_activity.inserts IS 'rows inserted, for a table';


--
-- Name: COLUMN object_activity.updates; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.object_activity.updates IS 'rows updated, for a table';


--
-- Name: COLUMN object_activity.deletes; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.object_activity.deletes IS 'rows deleted, for a table';


--
-- Name: COLUMN object_activity.executions; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.object_activity.executions IS 'times run, for a routine, a trigger or an event';


--
-- Name: COLUMN object_activity.since; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.object_activity.since IS 'since when the server counted: its start, or its last reset';


--
-- Name: object_sizes; Type: TABLE; Schema: sonar; Owner: sonar_owner
--

CREATE TABLE sonar.object_sizes (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    capture uuid NOT NULL,
    object uuid NOT NULL,
    rows_estimate bigint,
    data_bytes bigint,
    index_bytes bigint,
    as_of timestamp with time zone,
    CONSTRAINT object_sizes_data_bytes_check CHECK ((data_bytes >= 0)),
    CONSTRAINT object_sizes_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT object_sizes_index_bytes_check CHECK ((index_bytes >= 0)),
    CONSTRAINT object_sizes_rows_estimate_check CHECK ((rows_estimate >= 0))
)
PARTITION BY LIST (capture);


ALTER TABLE sonar.object_sizes OWNER TO sonar_owner;

--
-- Name: TABLE object_sizes; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON TABLE sonar.object_sizes IS 'an object''s size as the server estimated it, read by a statistics capture (its table its own, compared over time): rows and bytes, with the age of the estimate; never counted, never analysed';


--
-- Name: COLUMN object_sizes.id; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.object_sizes.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN object_sizes.design; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.object_sizes.design IS 'the design the object is of';


--
-- Name: COLUMN object_sizes.capture; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.object_sizes.capture IS 'the statistics capture that read it: its partition';


--
-- Name: COLUMN object_sizes.object; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.object_sizes.object IS 'the object (a table, a partitioned table)';


--
-- Name: COLUMN object_sizes.rows_estimate; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.object_sizes.rows_estimate IS 'its rows as the server estimates them; NULL where the server gives none';


--
-- Name: COLUMN object_sizes.data_bytes; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.object_sizes.data_bytes IS 'its data''s bytes as the server gives them';


--
-- Name: COLUMN object_sizes.index_bytes; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.object_sizes.index_bytes IS 'its indexes'' bytes as the server gives them';


--
-- Name: COLUMN object_sizes.as_of; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.object_sizes.as_of IS 'when the server last updated the estimate; NULL where it does not say';


--
-- Name: population_checks; Type: TABLE; Schema: sonar; Owner: sonar_owner
--

CREATE TABLE sonar.population_checks (
    id uuid DEFAULT uuidv7() NOT NULL,
    capture uuid NOT NULL,
    population uuid NOT NULL,
    "position" integer NOT NULL,
    namespace text,
    kind text NOT NULL,
    object_name text NOT NULL,
    statement text,
    source jsonb,
    store jsonb,
    result text,
    difference jsonb,
    checked_at timestamp with time zone,
    CONSTRAINT population_checks_check CHECK (((result IS NULL) = (checked_at IS NULL))),
    CONSTRAINT population_checks_check1 CHECK (((result <> 'match'::text) OR ((source IS NOT NULL) AND (store IS NOT NULL) AND (source = store) AND (difference IS NULL)))),
    CONSTRAINT population_checks_check2 CHECK (((result <> 'missing'::text) OR ((source IS NOT NULL) AND (store IS NULL)))),
    CONSTRAINT population_checks_check3 CHECK (((result <> 'extra'::text) OR ((source IS NULL) AND (store IS NOT NULL)))),
    CONSTRAINT population_checks_check4 CHECK (((result <> 'differs'::text) OR ((source IS NOT NULL) AND (store IS NOT NULL) AND (difference IS NOT NULL)))),
    CONSTRAINT population_checks_difference_check CHECK ((jsonb_typeof(difference) = 'object'::text)),
    CONSTRAINT population_checks_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT population_checks_kind_check CHECK ((kind ~ '^[a-z][a-z0-9_]*$'::text)),
    CONSTRAINT population_checks_namespace_check CHECK ((length(namespace) >= 1)),
    CONSTRAINT population_checks_object_name_check CHECK ((length(object_name) >= 1)),
    CONSTRAINT population_checks_position_check CHECK (("position" >= 1)),
    CONSTRAINT population_checks_result_check CHECK ((result = ANY (ARRAY['match'::text, 'missing'::text, 'extra'::text, 'differs'::text]))),
    CONSTRAINT population_checks_source_check CHECK ((jsonb_typeof(source) = 'object'::text)),
    CONSTRAINT population_checks_statement_check CHECK ((length(statement) >= 1)),
    CONSTRAINT population_checks_store_check CHECK ((jsonb_typeof(store) = 'object'::text))
)
PARTITION BY LIST (capture);


ALTER TABLE sonar.population_checks OWNER TO sonar_owner;

--
-- Name: TABLE population_checks; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON TABLE sonar.population_checks IS 'the check after a populate: the original source asked again, object by object, and each object of the source and of the schema checked against the other, a row each, in the order checked; what the terminal types for the last stage. Partitioned by capture, as the capture''s rows are (docs/reading_a_source.xml)';


--
-- Name: COLUMN population_checks.id; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.population_checks.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN population_checks.capture; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.population_checks.capture IS 'the capture the populate came from: its partition';


--
-- Name: COLUMN population_checks.population; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.population_checks.population IS 'the populate it checks';


--
-- Name: COLUMN population_checks."position"; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.population_checks."position" IS 'its place in the check: 1 first';


--
-- Name: COLUMN population_checks.namespace; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.population_checks.namespace IS 'the database of the object';


--
-- Name: COLUMN population_checks.kind; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.population_checks.kind IS 'the object''s kind, as its engine names it (table, view, procedure)';


--
-- Name: COLUMN population_checks.object_name; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.population_checks.object_name IS 'the object, by its name as the source gives it';


--
-- Name: COLUMN population_checks.statement; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.population_checks.statement IS 'the statement sent to the source to check it, exactly as sent; NULL for an object only the store has';


--
-- Name: COLUMN population_checks.source; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.population_checks.source IS 'what the source has of it now, counted ({"columns": 12, "keys": 3}); NULL when the source has it not';


--
-- Name: COLUMN population_checks.store; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.population_checks.store IS 'what the store holds of it, counted the same way; NULL when the store has it not';


--
-- Name: COLUMN population_checks.result; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.population_checks.result IS 'match; missing (in the source, not the store); extra (in the store, not the source); differs (both, their counts not the same); NULL until checked';


--
-- Name: COLUMN population_checks.difference; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.population_checks.difference IS 'what differs, by what is counted; a differs''s alone';


--
-- Name: COLUMN population_checks.checked_at; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.population_checks.checked_at IS 'when it was checked: the moment the source was asked';


--
-- Name: population_items; Type: TABLE; Schema: sonar; Owner: sonar_owner
--

CREATE TABLE sonar.population_items (
    id uuid DEFAULT uuidv7() NOT NULL,
    capture uuid NOT NULL,
    population uuid NOT NULL,
    "position" integer NOT NULL,
    step text NOT NULL,
    namespace text,
    object_name text,
    statement text NOT NULL,
    expected jsonb NOT NULL,
    written jsonb,
    difference jsonb,
    state text DEFAULT 'planned'::text NOT NULL,
    tries integer DEFAULT 0 NOT NULL,
    error text,
    done_at timestamp with time zone,
    CONSTRAINT population_items_check CHECK (((state = 'done'::text) = ((written IS NOT NULL) AND (difference IS NULL) AND (written = expected)))),
    CONSTRAINT population_items_check1 CHECK (((state = 'failed'::text) = ((difference IS NOT NULL) OR (error IS NOT NULL)))),
    CONSTRAINT population_items_check2 CHECK (((state = ANY (ARRAY['planned'::text, 'skipped'::text])) = (done_at IS NULL))),
    CONSTRAINT population_items_difference_check CHECK ((jsonb_typeof(difference) = 'object'::text)),
    CONSTRAINT population_items_error_check CHECK ((length(error) >= 1)),
    CONSTRAINT population_items_expected_check CHECK ((jsonb_typeof(expected) = 'object'::text)),
    CONSTRAINT population_items_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT population_items_namespace_check CHECK ((length(namespace) >= 1)),
    CONSTRAINT population_items_object_name_check CHECK ((length(object_name) >= 1)),
    CONSTRAINT population_items_position_check CHECK (("position" >= 1)),
    CONSTRAINT population_items_state_check CHECK ((state = ANY (ARRAY['planned'::text, 'done'::text, 'failed'::text, 'skipped'::text]))),
    CONSTRAINT population_items_statement_check CHECK ((length(statement) >= 1)),
    CONSTRAINT population_items_step_check CHECK ((step ~ '^[a-z][a-z0-9_]*$'::text)),
    CONSTRAINT population_items_tries_check CHECK ((tries >= 0)),
    CONSTRAINT population_items_written_check CHECK ((jsonb_typeof(written) = 'object'::text))
)
PARTITION BY LIST (capture);


ALTER TABLE sonar.population_items OWNER TO sonar_owner;

--
-- Name: TABLE population_items; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON TABLE sonar.population_items IS 'the list of a populate, an item a row: one object (or one step''s rows), the statement that writes it, the counts it is to have and what was written, verified, done only when they are the same; what the terminal types and the gears turn by. Partitioned by capture, as the capture''s rows are (docs/reading_a_source.xml)';


--
-- Name: COLUMN population_items.id; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.population_items.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN population_items.capture; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.population_items.capture IS 'the capture it populates from: its partition';


--
-- Name: COLUMN population_items.population; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.population_items.population IS 'the populate';


--
-- Name: COLUMN population_items."position"; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.population_items."position" IS 'its place in the list: 1 first';


--
-- Name: COLUMN population_items.step; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.population_items.step IS 'the step it belongs to, as its engine declares it in sonar.steps (a gear)';


--
-- Name: COLUMN population_items.namespace; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.population_items.namespace IS 'the database of the object it writes';


--
-- Name: COLUMN population_items.object_name; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.population_items.object_name IS 'the object it writes, by its name as the source gives it; NULL for a step''s rows not of one object';


--
-- Name: COLUMN population_items.statement; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.population_items.statement IS 'the statement that writes it, exactly as run in the store: what the terminal types';


--
-- Name: COLUMN population_items.expected; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.population_items.expected IS 'the counts it is to write ({"columns": 12, "keys": 3, "indexes": 4}), read from the capture when the list was made';


--
-- Name: COLUMN population_items.written; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.population_items.written IS 'the counts written, counted in the store after it was written';


--
-- Name: COLUMN population_items.difference; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.population_items.difference IS 'what differs between expected and written, by what is counted; NULL when they are equal';


--
-- Name: COLUMN population_items.state; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.population_items.state IS 'planned; done (written and verified the same as expected); failed (a difference, or an error); skipped';


--
-- Name: COLUMN population_items.tries; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.population_items.tries IS 'how many times it was run';


--
-- Name: COLUMN population_items.error; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.population_items.error IS 'the store''s error when it failed to write, in its words';


--
-- Name: COLUMN population_items.done_at; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.population_items.done_at IS 'when it ended';


--
-- Name: populations; Type: TABLE; Schema: sonar; Owner: sonar_owner
--

CREATE TABLE sonar.populations (
    id uuid DEFAULT uuidv7() NOT NULL,
    workspace uuid NOT NULL,
    capture uuid,
    capture_dropped_at timestamp with time zone,
    kind text NOT NULL,
    design uuid NOT NULL,
    turn uuid,
    state text DEFAULT 'listing'::text NOT NULL,
    why text,
    expected jsonb NOT NULL,
    verified jsonb,
    started_at timestamp with time zone DEFAULT now() NOT NULL,
    ended_at timestamp with time zone,
    CONSTRAINT populations_check CHECK (((capture IS NULL) = (capture_dropped_at IS NOT NULL))),
    CONSTRAINT populations_check1 CHECK (((state = ANY (ARRAY['listing'::text, 'populating'::text, 'verifying'::text])) = (ended_at IS NULL))),
    CONSTRAINT populations_check2 CHECK (((state = ANY (ARRAY['failed'::text, 'cancelled'::text])) = (why IS NOT NULL))),
    CONSTRAINT populations_check3 CHECK (((state = 'populated'::text) = (verified IS NOT NULL))),
    CONSTRAINT populations_check4 CHECK (((state <> 'populated'::text) OR (verified = expected))),
    CONSTRAINT populations_expected_check CHECK ((jsonb_typeof(expected) = 'object'::text)),
    CONSTRAINT populations_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT populations_state_check CHECK ((state = ANY (ARRAY['listing'::text, 'populating'::text, 'verifying'::text, 'populated'::text, 'failed'::text, 'cancelled'::text]))),
    CONSTRAINT populations_verified_check CHECK ((jsonb_typeof(verified) = 'object'::text)),
    CONSTRAINT populations_why_check CHECK ((length(why) >= 1))
);


ALTER TABLE sonar.populations OWNER TO sonar_owner;

--
-- Name: TABLE populations; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON TABLE sonar.populations IS 'one populate: a capture turned into a schema''s rows (a schema capture''s into its definitions, a statistics capture''s into its measures), as a process: a list of items with their expected counts, gone through and each verified, then every object checked against the source; kept when its capture is dropped, marked so (docs/reading_a_source.xml)';


--
-- Name: COLUMN populations.id; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.populations.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN populations.workspace; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.populations.workspace IS 'the workspace';


--
-- Name: COLUMN populations.capture; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.populations.capture IS 'the capture it populates from; NULL once that capture is dropped';


--
-- Name: COLUMN populations.capture_dropped_at; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.populations.capture_dropped_at IS 'when its capture was dropped (sonar.drop_capture marks it); NULL while the capture is kept';


--
-- Name: COLUMN populations.kind; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.populations.kind IS 'its capture''s kind: what it populates';


--
-- Name: COLUMN populations.design; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.populations.design IS 'the schema it populates';


--
-- Name: COLUMN populations.turn; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.populations.turn IS 'the import turn its items are written under; NULL until it opens';


--
-- Name: COLUMN populations.state; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.populations.state IS 'listing, populating, verifying (every object against the source), populated, failed, cancelled';


--
-- Name: COLUMN populations.why; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.populations.why IS 'why it failed or was cancelled, in words';


--
-- Name: COLUMN populations.expected; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.populations.expected IS 'the counts the whole list is to write, by what is counted ({"objects": 25, "columns": 120, ...}), kept before any item is written';


--
-- Name: COLUMN populations.verified; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.populations.verified IS 'the counts written, counted when every item was verified; equal to expected when it is populated';


--
-- Name: COLUMN populations.started_at; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.populations.started_at IS 'when it began';


--
-- Name: COLUMN populations.ended_at; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.populations.ended_at IS 'when it ended; NULL while it runs';


--
-- Name: settings; Type: TABLE; Schema: sonar; Owner: sonar_owner
--

CREATE TABLE sonar.settings (
    id text NOT NULL,
    engine text,
    name text NOT NULL,
    value_type text NOT NULL,
    default_integer bigint,
    default_number numeric,
    default_text text,
    default_boolean boolean,
    minimum numeric,
    maximum numeric,
    unit text,
    meaning text NOT NULL,
    "position" numeric NOT NULL,
    CONSTRAINT settings_check CHECK (((engine IS NULL) = (POSITION(('/'::text) IN (id)) = 0))),
    CONSTRAINT settings_check1 CHECK (((engine IS NULL) OR (id ~~ ((engine || '/'::text) || '%'::text)))),
    CONSTRAINT settings_check2 CHECK ((((value_type = 'integer'::text) OR (default_integer IS NULL)) AND ((value_type = 'number'::text) OR (default_number IS NULL)) AND ((value_type = 'text'::text) OR (default_text IS NULL)) AND ((value_type = 'boolean'::text) OR (default_boolean IS NULL)))),
    CONSTRAINT settings_check3 CHECK ((((minimum IS NULL) AND (maximum IS NULL)) OR (value_type = ANY (ARRAY['integer'::text, 'number'::text])))),
    CONSTRAINT settings_check4 CHECK (((minimum IS NULL) OR (maximum IS NULL) OR (minimum <= maximum))),
    CONSTRAINT settings_id_check CHECK ((id ~ '^([a-z][a-z0-9_]*/)?[a-z][a-z0-9_]*$'::text)),
    CONSTRAINT settings_meaning_check CHECK ((length(meaning) >= 1)),
    CONSTRAINT settings_name_check CHECK ((length(name) >= 1)),
    CONSTRAINT settings_position_check CHECK (("position" > (0)::numeric)),
    CONSTRAINT settings_unit_check CHECK ((length(unit) >= 1)),
    CONSTRAINT settings_value_type_check CHECK ((value_type = ANY (ARRAY['integer'::text, 'number'::text, 'text'::text, 'boolean'::text])))
);


ALTER TABLE sonar.settings OWNER TO sonar_owner;

--
-- Name: TABLE settings; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON TABLE sonar.settings IS 'every setting Sonar reads, declared once: every engine''s (no engine), or one engine''s own (its id prefixed with the engine''s); a new setting is a row, never a column; no maximum is set here: the person sets what their hardware and their source take, in the app (docs/reading_a_source.xml)';


--
-- Name: COLUMN settings.id; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.settings.id IS 'its id: sessions, or mysql/pause_above';


--
-- Name: COLUMN settings.engine; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.settings.engine IS 'the engine whose setting it is; NULL for every engine''s';


--
-- Name: COLUMN settings.name; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.settings.name IS 'as people say it';


--
-- Name: COLUMN settings.value_type; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.settings.value_type IS 'integer, number, text or boolean: which value column a value of it fills';


--
-- Name: COLUMN settings.default_integer; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.settings.default_integer IS 'its default, an integer one''s; NULL when its engine works the default out (from its probe)';


--
-- Name: COLUMN settings.default_number; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.settings.default_number IS 'its default, a number one''s';


--
-- Name: COLUMN settings.default_text; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.settings.default_text IS 'its default, a text one''s';


--
-- Name: COLUMN settings.default_boolean; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.settings.default_boolean IS 'its default, a boolean one''s';


--
-- Name: COLUMN settings.minimum; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.settings.minimum IS 'the least value it takes, where less means nothing runs; NULL: no floor';


--
-- Name: COLUMN settings.maximum; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.settings.maximum IS 'the most it takes; NULL: no ceiling (none is set by the install)';


--
-- Name: COLUMN settings.unit; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.settings.unit IS 'its unit (sessions, names, ms, s, threads); NULL for a count of nothing';


--
-- Name: COLUMN settings.meaning; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.settings.meaning IS 'what it does, in words';


--
-- Name: COLUMN settings."position"; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.settings."position" IS 'its place on the settings screen: lowest first';


--
-- Name: statement_digests; Type: TABLE; Schema: sonar; Owner: sonar_owner
--

CREATE TABLE sonar.statement_digests (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    capture uuid NOT NULL,
    namespace uuid NOT NULL,
    object uuid,
    digest text NOT NULL,
    statement text NOT NULL,
    executions bigint NOT NULL,
    rows_examined bigint,
    rows_returned bigint,
    total_time_us bigint,
    since timestamp with time zone,
    CONSTRAINT statement_digests_digest_check CHECK ((length(digest) >= 1)),
    CONSTRAINT statement_digests_executions_check CHECK ((executions >= 0)),
    CONSTRAINT statement_digests_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT statement_digests_rows_examined_check CHECK ((rows_examined >= 0)),
    CONSTRAINT statement_digests_rows_returned_check CHECK ((rows_returned >= 0)),
    CONSTRAINT statement_digests_statement_check CHECK ((length(statement) >= 1)),
    CONSTRAINT statement_digests_total_time_us_check CHECK ((total_time_us >= 0))
)
PARTITION BY LIST (capture);


ALTER TABLE sonar.statement_digests OWNER TO sonar_owner;

--
-- Name: TABLE statement_digests; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON TABLE sonar.statement_digests IS 'a statement shape the server counted since its counters started, read by a statistics capture (its table its own, compared over time), with the routine that ran it where the server says: how often, rows examined against rows returned, the time it took';


--
-- Name: COLUMN statement_digests.id; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.statement_digests.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN statement_digests.design; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.statement_digests.design IS 'the design the statement ran against';


--
-- Name: COLUMN statement_digests.capture; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.statement_digests.capture IS 'the statistics capture that read it: its partition';


--
-- Name: COLUMN statement_digests.namespace; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.statement_digests.namespace IS 'the database the statement ran in, as the server keys a digest by it (MySQL''s SCHEMA_NAME): the same statement in two databases is two rows; one the server names no database for, or one outside the design, is not the design''s and is not kept';


--
-- Name: COLUMN statement_digests.object; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.statement_digests.object IS 'the routine, trigger or event that ran it; NULL when the server does not say';


--
-- Name: COLUMN statement_digests.digest; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.statement_digests.digest IS 'the server''s digest of the statement (MySQL''s DIGEST, PostgreSQL''s queryid)';


--
-- Name: COLUMN statement_digests.statement; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.statement_digests.statement IS 'the statement''s shape, as the server gives it';


--
-- Name: COLUMN statement_digests.executions; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.statement_digests.executions IS 'times run';


--
-- Name: COLUMN statement_digests.rows_examined; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.statement_digests.rows_examined IS 'rows examined in all, where the server counts them';


--
-- Name: COLUMN statement_digests.rows_returned; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.statement_digests.rows_returned IS 'rows returned in all';


--
-- Name: COLUMN statement_digests.total_time_us; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.statement_digests.total_time_us IS 'time taken in all, in microseconds';


--
-- Name: COLUMN statement_digests.since; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.statement_digests.since IS 'since when the server counted';


--
-- Name: steps; Type: TABLE; Schema: sonar; Owner: sonar_owner
--

CREATE TABLE sonar.steps (
    id text NOT NULL,
    engine text NOT NULL,
    stage text NOT NULL,
    step text NOT NULL,
    name text NOT NULL,
    short text NOT NULL,
    "position" numeric NOT NULL,
    function text,
    CONSTRAINT steps_check CHECK ((id = ((((engine || '/'::text) || stage) || '/'::text) || step))),
    CONSTRAINT steps_check1 CHECK (((stage = 'capture'::text) = (function IS NULL))),
    CONSTRAINT steps_function_check CHECK ((function ~ '^[a-z][a-z0-9_]*\.[a-z][a-z0-9_]*$'::text)),
    CONSTRAINT steps_name_check CHECK ((length(name) >= 1)),
    CONSTRAINT steps_position_check CHECK (("position" > (0)::numeric)),
    CONSTRAINT steps_short_check CHECK ((length(short) >= 1)),
    CONSTRAINT steps_stage_check CHECK ((stage = ANY (ARRAY['capture'::text, 'populate'::text, 'check'::text]))),
    CONSTRAINT steps_step_check CHECK ((step ~ '^[a-z][a-z0-9_]*$'::text))
);


ALTER TABLE sonar.steps OWNER TO sonar_owner;

--
-- Name: TABLE steps; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON TABLE sonar.steps IS 'the steps of each of Sonar''s stages (capture, populate, check), as each engine declares them, in order: the gears the screen turns and the steps its terminal names; an engine''s new step is a row (docs/reading_a_source.xml)';


--
-- Name: COLUMN steps.id; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.steps.id IS 'its id: <engine>/<stage>/<step>';


--
-- Name: COLUMN steps.engine; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.steps.engine IS 'the engine that declares it';


--
-- Name: COLUMN steps.stage; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.steps.stage IS 'capture, populate or check: Sonar''s stages, each its own process';


--
-- Name: COLUMN steps.step; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.steps.step IS 'the engine''s id for it, as an item names its step';


--
-- Name: COLUMN steps.name; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.steps.name IS 'its name in words (Views & Routines)';


--
-- Name: COLUMN steps.short; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.steps.short IS 'its short name, a gear''s label (Views/Proc)';


--
-- Name: COLUMN steps."position"; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.steps."position" IS 'its place in its stage: lowest first';


--
-- Name: COLUMN steps.function; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.steps.function IS 'a populate''s or a check''s step: the store''s function that does one item of it, schema-qualified (engine_mysql.populate_columns), which Sonar calls item by item and names nothing else; NULL for a capture''s step, which the engine''s driver runs against the source';


--
-- Name: workspace_settings; Type: TABLE; Schema: sonar; Owner: sonar_owner
--

CREATE TABLE sonar.workspace_settings (
    id uuid DEFAULT uuidv7() NOT NULL,
    workspace uuid NOT NULL,
    connection uuid,
    capture uuid,
    setting text NOT NULL,
    value_type text NOT NULL,
    value_integer bigint,
    value_number numeric,
    value_text text,
    value_boolean boolean,
    set_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT workspace_settings_check CHECK (((connection IS NULL) OR (capture IS NULL))),
    CONSTRAINT workspace_settings_check1 CHECK ((num_nonnulls(value_integer, value_number, value_text, value_boolean) = 1)),
    CONSTRAINT workspace_settings_check2 CHECK ((((value_type = 'integer'::text) = (value_integer IS NOT NULL)) AND ((value_type = 'number'::text) = (value_number IS NOT NULL)) AND ((value_type = 'text'::text) = (value_text IS NOT NULL)) AND ((value_type = 'boolean'::text) = (value_boolean IS NOT NULL)))),
    CONSTRAINT workspace_settings_id_check CHECK ((uuid_extract_version(id) = 7))
);


ALTER TABLE sonar.workspace_settings OWNER TO sonar_owner;

--
-- Name: TABLE workspace_settings; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON TABLE sonar.workspace_settings IS 'one value of a Sonar setting, typed as its setting declares, set in the app: a workspace''s default (no connection, no capture), a connection''s own (it wins over the workspace''s), or the value a capture ran with (copied when it starts, never changed); a setting with no row reads its declared default (docs/reading_a_source.xml)';


--
-- Name: COLUMN workspace_settings.id; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.workspace_settings.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN workspace_settings.workspace; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.workspace_settings.workspace IS 'the workspace';


--
-- Name: COLUMN workspace_settings.connection; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.workspace_settings.connection IS 'the connection it is the value for; NULL: not one connection''s';


--
-- Name: COLUMN workspace_settings.capture; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.workspace_settings.capture IS 'the capture that ran with it; NULL: a default, not a capture''s';


--
-- Name: COLUMN workspace_settings.setting; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.workspace_settings.setting IS 'the setting, as sonar.settings declares it';


--
-- Name: COLUMN workspace_settings.value_type; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.workspace_settings.value_type IS 'its setting''s type, carried so the key checks the value''s column';


--
-- Name: COLUMN workspace_settings.value_integer; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.workspace_settings.value_integer IS 'the value, an integer setting''s';


--
-- Name: COLUMN workspace_settings.value_number; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.workspace_settings.value_number IS 'the value, a number setting''s';


--
-- Name: COLUMN workspace_settings.value_text; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.workspace_settings.value_text IS 'the value, a text setting''s';


--
-- Name: COLUMN workspace_settings.value_boolean; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.workspace_settings.value_boolean IS 'the value, a boolean setting''s';


--
-- Name: COLUMN workspace_settings.set_at; Type: COMMENT; Schema: sonar; Owner: sonar_owner
--

COMMENT ON COLUMN sonar.workspace_settings.set_at IS 'when it was set';


--
-- Name: categories; Type: TABLE; Schema: ui; Owner: ui_owner
--

CREATE TABLE ui.categories (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    name text NOT NULL,
    colour text NOT NULL,
    made_by text NOT NULL,
    rule text,
    case_sensitive boolean,
    "position" integer NOT NULL,
    CONSTRAINT categories_check CHECK (((made_by = 'rule'::text) = (rule IS NOT NULL))),
    CONSTRAINT categories_colour_check CHECK ((colour ~ '^#[0-9A-Fa-f]{6}$'::text)),
    CONSTRAINT categories_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT categories_made_by_check CHECK ((made_by = ANY (ARRAY['lasso'::text, 'rule'::text]))),
    CONSTRAINT categories_name_check CHECK ((length(name) >= 1)),
    CONSTRAINT categories_position_check CHECK (("position" >= 1)),
    CONSTRAINT categories_rule_check CHECK ((length(rule) >= 1)),
    CONSTRAINT categories_rule_check2 CHECK (((rule IS NULL) = (case_sensitive IS NULL)))
);


ALTER TABLE ui.categories OWNER TO ui_owner;

--
-- Name: TABLE categories; Type: COMMENT; Schema: ui; Owner: ui_owner
--

COMMENT ON TABLE ui.categories IS 'a category a person makes on the map (screen 11), by a lasso or by a rule on names, with its colour; the map is then drawn by categories, each a column of its own; kept with the design and undone with it';


--
-- Name: COLUMN categories.id; Type: COMMENT; Schema: ui; Owner: ui_owner
--

COMMENT ON COLUMN ui.categories.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN categories.design; Type: COMMENT; Schema: ui; Owner: ui_owner
--

COMMENT ON COLUMN ui.categories.design IS 'the design';


--
-- Name: COLUMN categories.name; Type: COMMENT; Schema: ui; Owner: ui_owner
--

COMMENT ON COLUMN ui.categories.name IS 'its name, as the person gave it (Phone contact pipeline)';


--
-- Name: COLUMN categories.colour; Type: COMMENT; Schema: ui; Owner: ui_owner
--

COMMENT ON COLUMN ui.categories.colour IS 'its colour, #rrggbb';


--
-- Name: COLUMN categories.made_by; Type: COMMENT; Schema: ui; Owner: ui_owner
--

COMMENT ON COLUMN ui.categories.made_by IS 'lasso: objects picked on the map; rule: every object whose name the rule matches';


--
-- Name: COLUMN categories.rule; Type: COMMENT; Schema: ui; Owner: ui_owner
--

COMMENT ON COLUMN ui.categories.rule IS 'for a rule, the rule as the person wrote it (name contains InActive); NULL for a lasso';


--
-- Name: COLUMN categories.case_sensitive; Type: COMMENT; Schema: ui; Owner: ui_owner
--

COMMENT ON COLUMN ui.categories.case_sensitive IS 'for a rule, whether letter case matters; NULL for a lasso';


--
-- Name: COLUMN categories."position"; Type: COMMENT; Schema: ui; Owner: ui_owner
--

COMMENT ON COLUMN ui.categories."position" IS 'its place among the design''s categories, left to right on the map';


--
-- Name: category_members; Type: TABLE; Schema: ui; Owner: ui_owner
--

CREATE TABLE ui.category_members (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    category uuid NOT NULL,
    object uuid NOT NULL,
    CONSTRAINT category_members_id_check CHECK ((uuid_extract_version(id) = 7))
);


ALTER TABLE ui.category_members OWNER TO ui_owner;

--
-- Name: TABLE category_members; Type: COMMENT; Schema: ui; Owner: ui_owner
--

COMMENT ON TABLE ui.category_members IS 'an object in a category; an object is in one category at most, and goes from it when it goes from the design';


--
-- Name: COLUMN category_members.id; Type: COMMENT; Schema: ui; Owner: ui_owner
--

COMMENT ON COLUMN ui.category_members.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN category_members.design; Type: COMMENT; Schema: ui; Owner: ui_owner
--

COMMENT ON COLUMN ui.category_members.design IS 'the design';


--
-- Name: COLUMN category_members.category; Type: COMMENT; Schema: ui; Owner: ui_owner
--

COMMENT ON COLUMN ui.category_members.category IS 'the category';


--
-- Name: COLUMN category_members.object; Type: COMMENT; Schema: ui; Owner: ui_owner
--

COMMENT ON COLUMN ui.category_members.object IS 'the object';


--
-- Name: connection_test_rights; Type: TABLE; Schema: workspace; Owner: workspace_owner
--

CREATE TABLE workspace.connection_test_rights (
    id uuid DEFAULT uuidv7() NOT NULL,
    test uuid NOT NULL,
    "position" integer NOT NULL,
    "grant" text NOT NULL,
    CONSTRAINT connection_test_rights_grant_check CHECK ((length("grant") >= 1)),
    CONSTRAINT connection_test_rights_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT connection_test_rights_position_check CHECK (("position" >= 1))
);


ALTER TABLE workspace.connection_test_rights OWNER TO workspace_owner;

--
-- Name: TABLE connection_test_rights; Type: COMMENT; Schema: workspace; Owner: workspace_owner
--

COMMENT ON TABLE workspace.connection_test_rights IS 'the grants the connection''s account holds, as the rights step of a test read them (SHOW GRANTS for MySQL), one statement each, never a secret';


--
-- Name: COLUMN connection_test_rights.id; Type: COMMENT; Schema: workspace; Owner: workspace_owner
--

COMMENT ON COLUMN workspace.connection_test_rights.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN connection_test_rights.test; Type: COMMENT; Schema: workspace; Owner: workspace_owner
--

COMMENT ON COLUMN workspace.connection_test_rights.test IS 'the test that read it';


--
-- Name: COLUMN connection_test_rights."position"; Type: COMMENT; Schema: workspace; Owner: workspace_owner
--

COMMENT ON COLUMN workspace.connection_test_rights."position" IS 'its place, as the server listed it';


--
-- Name: COLUMN connection_test_rights."grant"; Type: COMMENT; Schema: workspace; Owner: workspace_owner
--

COMMENT ON COLUMN workspace.connection_test_rights."grant" IS 'the grant, exactly as the server wrote it (GRANT SELECT, SHOW VIEW ON `shop`.* TO `reporter`@`%`)';


--
-- Name: connection_test_steps; Type: TABLE; Schema: workspace; Owner: workspace_owner
--

CREATE TABLE workspace.connection_test_steps (
    id uuid DEFAULT uuidv7() NOT NULL,
    test uuid NOT NULL,
    "position" integer NOT NULL,
    step text NOT NULL,
    outcome text NOT NULL,
    said text NOT NULL,
    CONSTRAINT connection_test_steps_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT connection_test_steps_outcome_check CHECK ((outcome = ANY (ARRAY['passed'::text, 'warned'::text, 'failed'::text, 'skipped'::text]))),
    CONSTRAINT connection_test_steps_position_check CHECK ((("position" >= 1) AND ("position" <= 5))),
    CONSTRAINT connection_test_steps_said_check CHECK ((length(said) >= 1)),
    CONSTRAINT connection_test_steps_step_check CHECK ((step = ANY (ARRAY['reach'::text, 'secure'::text, 'sign_in'::text, 'version'::text, 'rights'::text])))
);


ALTER TABLE workspace.connection_test_steps OWNER TO workspace_owner;

--
-- Name: TABLE connection_test_steps; Type: COMMENT; Schema: workspace; Owner: workspace_owner
--

COMMENT ON TABLE workspace.connection_test_steps IS 'the five steps of a connection''s test, every engine''s, each with its outcome and what it said';


--
-- Name: COLUMN connection_test_steps.id; Type: COMMENT; Schema: workspace; Owner: workspace_owner
--

COMMENT ON COLUMN workspace.connection_test_steps.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN connection_test_steps.test; Type: COMMENT; Schema: workspace; Owner: workspace_owner
--

COMMENT ON COLUMN workspace.connection_test_steps.test IS 'the test';


--
-- Name: COLUMN connection_test_steps."position"; Type: COMMENT; Schema: workspace; Owner: workspace_owner
--

COMMENT ON COLUMN workspace.connection_test_steps."position" IS 'its place in the test: 1 first';


--
-- Name: COLUMN connection_test_steps.step; Type: COMMENT; Schema: workspace; Owner: workspace_owner
--

COMMENT ON COLUMN workspace.connection_test_steps.step IS 'which of the five: reach, secure, sign_in, version, rights';


--
-- Name: COLUMN connection_test_steps.outcome; Type: COMMENT; Schema: workspace; Owner: workspace_owner
--

COMMENT ON COLUMN workspace.connection_test_steps.outcome IS 'passed, warned, failed, or skipped after a step that failed';


--
-- Name: COLUMN connection_test_steps.said; Type: COMMENT; Schema: workspace; Owner: workspace_owner
--

COMMENT ON COLUMN workspace.connection_test_steps.said IS 'what it found, in words, never a secret';


--
-- Name: connection_tests; Type: TABLE; Schema: workspace; Owner: workspace_owner
--

CREATE TABLE workspace.connection_tests (
    id uuid DEFAULT uuidv7() NOT NULL,
    connection uuid NOT NULL,
    tested_at timestamp with time zone DEFAULT now() NOT NULL,
    passed boolean NOT NULL,
    source_version text,
    CONSTRAINT connection_tests_id_check CHECK ((uuid_extract_version(id) = 7))
);


ALTER TABLE workspace.connection_tests OWNER TO workspace_owner;

--
-- Name: TABLE connection_tests; Type: COMMENT; Schema: workspace; Owner: workspace_owner
--

COMMENT ON TABLE workspace.connection_tests IS 'every test of a connection, written whole when it ends: whether it passed and the version the source gave';


--
-- Name: COLUMN connection_tests.id; Type: COMMENT; Schema: workspace; Owner: workspace_owner
--

COMMENT ON COLUMN workspace.connection_tests.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN connection_tests.connection; Type: COMMENT; Schema: workspace; Owner: workspace_owner
--

COMMENT ON COLUMN workspace.connection_tests.connection IS 'the connection tested';


--
-- Name: COLUMN connection_tests.tested_at; Type: COMMENT; Schema: workspace; Owner: workspace_owner
--

COMMENT ON COLUMN workspace.connection_tests.tested_at IS 'when it ran';


--
-- Name: COLUMN connection_tests.passed; Type: COMMENT; Schema: workspace; Owner: workspace_owner
--

COMMENT ON COLUMN workspace.connection_tests.passed IS 'true when every step passed or warned';


--
-- Name: COLUMN connection_tests.source_version; Type: COMMENT; Schema: workspace; Owner: workspace_owner
--

COMMENT ON COLUMN workspace.connection_tests.source_version IS 'the version the source gave, as it gave it; NULL when it was not reached';


--
-- Name: connections; Type: TABLE; Schema: workspace; Owner: workspace_owner
--

CREATE TABLE workspace.connections (
    id uuid DEFAULT uuidv7() NOT NULL,
    name text NOT NULL,
    engine text NOT NULL,
    comment text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT connections_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT connections_name_check CHECK (((length(name) >= 1) AND (length(name) <= 100)))
);


ALTER TABLE workspace.connections OWNER TO workspace_owner;

--
-- Name: TABLE connections; Type: COMMENT; Schema: workspace; Owner: workspace_owner
--

COMMENT ON TABLE workspace.connections IS 'every connection of the workspace to a source, never a design''s: that it exists and its engine; where the source is and how it signs in are the engine''s, a row of its own table with the same id';


--
-- Name: COLUMN connections.id; Type: COMMENT; Schema: workspace; Owner: workspace_owner
--

COMMENT ON COLUMN workspace.connections.id IS 'a UUIDv7 made with its row: how everything names the connection, the engine''s row among them';


--
-- Name: COLUMN connections.name; Type: COMMENT; Schema: workspace; Owner: workspace_owner
--

COMMENT ON COLUMN workspace.connections.name IS 'as people call it (shop on the laptop); unique in the workspace';


--
-- Name: COLUMN connections.engine; Type: COMMENT; Schema: workspace; Owner: workspace_owner
--

COMMENT ON COLUMN workspace.connections.engine IS 'the engine the person picked, whose plugin owns everything else of the connection (mysql)';


--
-- Name: COLUMN connections.comment; Type: COMMENT; Schema: workspace; Owner: workspace_owner
--

COMMENT ON COLUMN workspace.connections.comment IS 'what it is for, in a sentence or two';


--
-- Name: COLUMN connections.created_at; Type: COMMENT; Schema: workspace; Owner: workspace_owner
--

COMMENT ON COLUMN workspace.connections.created_at IS 'when it was made';


--
-- Name: design_connections; Type: TABLE; Schema: workspace; Owner: workspace_owner
--

CREATE TABLE workspace.design_connections (
    design uuid NOT NULL,
    connection uuid NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL
);


ALTER TABLE workspace.design_connections OWNER TO workspace_owner;

--
-- Name: TABLE design_connections; Type: COMMENT; Schema: workspace; Owner: workspace_owner
--

COMMENT ON TABLE workspace.design_connections IS 'the connection a design is read from, so a later capture reads it again from the same; what was read is the last capture''s own plan (sonar.capture_items)';


--
-- Name: COLUMN design_connections.design; Type: COMMENT; Schema: workspace; Owner: workspace_owner
--

COMMENT ON COLUMN workspace.design_connections.design IS 'the design';


--
-- Name: COLUMN design_connections.connection; Type: COMMENT; Schema: workspace; Owner: workspace_owner
--

COMMENT ON COLUMN workspace.design_connections.connection IS 'the connection it is read from';


--
-- Name: COLUMN design_connections.updated_at; Type: COMMENT; Schema: workspace; Owner: workspace_owner
--

COMMENT ON COLUMN workspace.design_connections.updated_at IS 'when it was last set';


--
-- Name: workspaces; Type: TABLE; Schema: workspace; Owner: workspace_owner
--

CREATE TABLE workspace.workspaces (
    id uuid DEFAULT uuidv7() NOT NULL,
    name text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT workspaces_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT workspaces_name_check CHECK (((length(name) >= 1) AND (length(name) <= 100)))
);


ALTER TABLE workspace.workspaces OWNER TO workspace_owner;

--
-- Name: TABLE workspaces; Type: COMMENT; Schema: workspace; Owner: workspace_owner
--

COMMENT ON TABLE workspace.workspaces IS 'a workspace: what its captures, connections and schemas belong to; one, written by the install, until there are users (docs/reading_a_source.xml)';


--
-- Name: COLUMN workspaces.id; Type: COMMENT; Schema: workspace; Owner: workspace_owner
--

COMMENT ON COLUMN workspace.workspaces.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN workspaces.name; Type: COMMENT; Schema: workspace; Owner: workspace_owner
--

COMMENT ON COLUMN workspace.workspaces.name IS 'its name, as people call it';


--
-- Name: COLUMN workspaces.created_at; Type: COMMENT; Schema: workspace; Owner: workspace_owner
--

COMMENT ON COLUMN workspace.workspaces.created_at IS 'when it was made';


--
-- Name: branches branches_design_id_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.branches
    ADD CONSTRAINT branches_design_id_key UNIQUE (design, id);


--
-- Name: branches branches_design_name_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.branches
    ADD CONSTRAINT branches_design_name_key UNIQUE (design, name);


--
-- Name: branches branches_pkey; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.branches
    ADD CONSTRAINT branches_pkey PRIMARY KEY (id);


--
-- Name: columns columns_design_id_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.columns
    ADD CONSTRAINT columns_design_id_key UNIQUE (design, id);


--
-- Name: columns columns_object_name_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.columns
    ADD CONSTRAINT columns_object_name_key UNIQUE (object, name) DEFERRABLE INITIALLY DEFERRED;


--
-- Name: columns columns_object_position_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.columns
    ADD CONSTRAINT columns_object_position_key UNIQUE (object, "position") DEFERRABLE INITIALLY DEFERRED;


--
-- Name: columns columns_pkey; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.columns
    ADD CONSTRAINT columns_pkey PRIMARY KEY (id);


--
-- Name: constraint_columns constraint_columns_constraint_position_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.constraint_columns
    ADD CONSTRAINT constraint_columns_constraint_position_key UNIQUE ("constraint", "position") DEFERRABLE INITIALLY DEFERRED;


--
-- Name: constraint_columns constraint_columns_design_id_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.constraint_columns
    ADD CONSTRAINT constraint_columns_design_id_key UNIQUE (design, id);


--
-- Name: constraint_columns constraint_columns_pkey; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.constraint_columns
    ADD CONSTRAINT constraint_columns_pkey PRIMARY KEY (id);


--
-- Name: constraints constraints_design_id_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.constraints
    ADD CONSTRAINT constraints_design_id_key UNIQUE (design, id);


--
-- Name: constraints constraints_object_position_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.constraints
    ADD CONSTRAINT constraints_object_position_key UNIQUE (object, "position") DEFERRABLE INITIALLY DEFERRED;


--
-- Name: constraints constraints_pkey; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.constraints
    ADD CONSTRAINT constraints_pkey PRIMARY KEY (id);


--
-- Name: dependencies dependencies_design_id_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.dependencies
    ADD CONSTRAINT dependencies_design_id_key UNIQUE (design, id);


--
-- Name: dependencies dependencies_object_uses_as_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.dependencies
    ADD CONSTRAINT dependencies_object_uses_as_key UNIQUE (object, uses, "as") DEFERRABLE INITIALLY DEFERRED;


--
-- Name: dependencies dependencies_pkey; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.dependencies
    ADD CONSTRAINT dependencies_pkey PRIMARY KEY (id);


--
-- Name: designs designs_id_engine_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.designs
    ADD CONSTRAINT designs_id_engine_key UNIQUE (id, engine);


--
-- Name: designs designs_name_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.designs
    ADD CONSTRAINT designs_name_key UNIQUE (name);


--
-- Name: designs designs_pkey; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.designs
    ADD CONSTRAINT designs_pkey PRIMARY KEY (id);


--
-- Name: engine_flavors engine_flavors_engine_flavor_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.engine_flavors
    ADD CONSTRAINT engine_flavors_engine_flavor_key UNIQUE (engine, flavor);


--
-- Name: engine_flavors engine_flavors_pkey; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.engine_flavors
    ADD CONSTRAINT engine_flavors_pkey PRIMARY KEY (id);


--
-- Name: engine_versions engine_versions_engine_position_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.engine_versions
    ADD CONSTRAINT engine_versions_engine_position_key UNIQUE (engine, "position");


--
-- Name: engine_versions engine_versions_engine_version_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.engine_versions
    ADD CONSTRAINT engine_versions_engine_version_key UNIQUE (engine, version);


--
-- Name: engine_versions engine_versions_pkey; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.engine_versions
    ADD CONSTRAINT engine_versions_pkey PRIMARY KEY (id);


--
-- Name: engines engines_pkey; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.engines
    ADD CONSTRAINT engines_pkey PRIMARY KEY (id);


--
-- Name: index_parts index_parts_design_id_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.index_parts
    ADD CONSTRAINT index_parts_design_id_key UNIQUE (design, id);


--
-- Name: index_parts index_parts_index_position_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.index_parts
    ADD CONSTRAINT index_parts_index_position_key UNIQUE (index, "position") DEFERRABLE INITIALLY DEFERRED;


--
-- Name: index_parts index_parts_pkey; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.index_parts
    ADD CONSTRAINT index_parts_pkey PRIMARY KEY (id);


--
-- Name: indexes indexes_design_id_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.indexes
    ADD CONSTRAINT indexes_design_id_key UNIQUE (design, id);


--
-- Name: indexes indexes_object_name_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.indexes
    ADD CONSTRAINT indexes_object_name_key UNIQUE (object, name) DEFERRABLE INITIALLY DEFERRED;


--
-- Name: indexes indexes_object_position_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.indexes
    ADD CONSTRAINT indexes_object_position_key UNIQUE (object, "position") DEFERRABLE INITIALLY DEFERRED;


--
-- Name: indexes indexes_pkey; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.indexes
    ADD CONSTRAINT indexes_pkey PRIMARY KEY (id);


--
-- Name: instance_settings instance_settings_design_id_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.instance_settings
    ADD CONSTRAINT instance_settings_design_id_key UNIQUE (design, id);


--
-- Name: instance_settings instance_settings_design_instance_name_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.instance_settings
    ADD CONSTRAINT instance_settings_design_instance_name_key UNIQUE (design, instance, name) DEFERRABLE INITIALLY DEFERRED;


--
-- Name: instance_settings instance_settings_pkey; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.instance_settings
    ADD CONSTRAINT instance_settings_pkey PRIMARY KEY (id);


--
-- Name: live_change_statements live_change_statements_change_position_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.live_change_statements
    ADD CONSTRAINT live_change_statements_change_position_key UNIQUE (change, "position");


--
-- Name: live_change_statements live_change_statements_design_id_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.live_change_statements
    ADD CONSTRAINT live_change_statements_design_id_key UNIQUE (design, id);


--
-- Name: live_change_statements live_change_statements_pkey; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.live_change_statements
    ADD CONSTRAINT live_change_statements_pkey PRIMARY KEY (id);


--
-- Name: live_changes live_changes_design_id_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.live_changes
    ADD CONSTRAINT live_changes_design_id_key UNIQUE (design, id);


--
-- Name: live_changes live_changes_pkey; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.live_changes
    ADD CONSTRAINT live_changes_pkey PRIMARY KEY (id);


--
-- Name: locked_versions locked_versions_design_id_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.locked_versions
    ADD CONSTRAINT locked_versions_design_id_key UNIQUE (design, id);


--
-- Name: locked_versions locked_versions_design_number_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.locked_versions
    ADD CONSTRAINT locked_versions_design_number_key UNIQUE (design, number);


--
-- Name: locked_versions locked_versions_pkey; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.locked_versions
    ADD CONSTRAINT locked_versions_pkey PRIMARY KEY (id);


--
-- Name: namespaces namespaces_design_id_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.namespaces
    ADD CONSTRAINT namespaces_design_id_key UNIQUE (design, id);


--
-- Name: namespaces namespaces_design_parent_name_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.namespaces
    ADD CONSTRAINT namespaces_design_parent_name_key UNIQUE NULLS NOT DISTINCT (design, parent, name) DEFERRABLE INITIALLY DEFERRED;


--
-- Name: namespaces namespaces_design_parent_position_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.namespaces
    ADD CONSTRAINT namespaces_design_parent_position_key UNIQUE NULLS NOT DISTINCT (design, parent, "position") DEFERRABLE INITIALLY DEFERRED;


--
-- Name: namespaces namespaces_pkey; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.namespaces
    ADD CONSTRAINT namespaces_pkey PRIMARY KEY (id);


--
-- Name: object_kinds object_kinds_engine_kind_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.object_kinds
    ADD CONSTRAINT object_kinds_engine_kind_key UNIQUE (engine, kind);


--
-- Name: object_kinds object_kinds_engine_position_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.object_kinds
    ADD CONSTRAINT object_kinds_engine_position_key UNIQUE (engine, "position");


--
-- Name: object_kinds object_kinds_pkey; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.object_kinds
    ADD CONSTRAINT object_kinds_pkey PRIMARY KEY (id);


--
-- Name: objects objects_design_id_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.objects
    ADD CONSTRAINT objects_design_id_key UNIQUE (design, id);


--
-- Name: objects objects_namespace_kind_name_signature_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.objects
    ADD CONSTRAINT objects_namespace_kind_name_signature_key UNIQUE (namespace, kind, name, signature) DEFERRABLE INITIALLY DEFERRED;


--
-- Name: objects objects_namespace_position_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.objects
    ADD CONSTRAINT objects_namespace_position_key UNIQUE (namespace, "position") DEFERRABLE INITIALLY DEFERRED;


--
-- Name: objects objects_pkey; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.objects
    ADD CONSTRAINT objects_pkey PRIMARY KEY (id);


--
-- Name: operations operations_design_id_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.operations
    ADD CONSTRAINT operations_design_id_key UNIQUE (design, id);


--
-- Name: operations operations_pkey; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.operations
    ADD CONSTRAINT operations_pkey PRIMARY KEY (id);


--
-- Name: operations operations_turn_position_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.operations
    ADD CONSTRAINT operations_turn_position_key UNIQUE (turn, "position");


--
-- Name: plugin_tables plugin_tables_pkey; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.plugin_tables
    ADD CONSTRAINT plugin_tables_pkey PRIMARY KEY (plugin, name);


--
-- Name: plugins plugins_namespace_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.plugins
    ADD CONSTRAINT plugins_namespace_key UNIQUE (namespace);


--
-- Name: plugins plugins_pkey; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.plugins
    ADD CONSTRAINT plugins_pkey PRIMARY KEY (id);


--
-- Name: row_changes row_changes_design_id_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.row_changes
    ADD CONSTRAINT row_changes_design_id_key UNIQUE (design, id);


--
-- Name: row_changes row_changes_pkey; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.row_changes
    ADD CONSTRAINT row_changes_pkey PRIMARY KEY (id);


--
-- Name: turns turns_design_id_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.turns
    ADD CONSTRAINT turns_design_id_key UNIQUE (design, id);


--
-- Name: turns turns_design_name_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.turns
    ADD CONSTRAINT turns_design_name_key UNIQUE (design, name);


--
-- Name: turns turns_design_seq_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.turns
    ADD CONSTRAINT turns_design_seq_key UNIQUE (design, seq);


--
-- Name: turns turns_pkey; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.turns
    ADD CONSTRAINT turns_pkey PRIMARY KEY (id);


--
-- Name: accounts accounts_design_id_key; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.accounts
    ADD CONSTRAINT accounts_design_id_key UNIQUE (design, id);


--
-- Name: accounts accounts_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.accounts
    ADD CONSTRAINT accounts_pkey PRIMARY KEY (id);


--
-- Name: columns columns_design_id_key; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.columns
    ADD CONSTRAINT columns_design_id_key UNIQUE (design, id);


--
-- Name: columns columns_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.columns
    ADD CONSTRAINT columns_pkey PRIMARY KEY (id);


--
-- Name: components components_design_id_key; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.components
    ADD CONSTRAINT components_design_id_key UNIQUE (design, id);


--
-- Name: components components_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.components
    ADD CONSTRAINT components_pkey PRIMARY KEY (id);


--
-- Name: compression_dictionaries compression_dictionaries_design_id_key; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.compression_dictionaries
    ADD CONSTRAINT compression_dictionaries_design_id_key UNIQUE (design, id);


--
-- Name: compression_dictionaries compression_dictionaries_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.compression_dictionaries
    ADD CONSTRAINT compression_dictionaries_pkey PRIMARY KEY (id);


--
-- Name: connections connections_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.connections
    ADD CONSTRAINT connections_pkey PRIMARY KEY (id);


--
-- Name: databases databases_design_id_key; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.databases
    ADD CONSTRAINT databases_design_id_key UNIQUE (design, id);


--
-- Name: databases databases_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.databases
    ADD CONSTRAINT databases_pkey PRIMARY KEY (id);


--
-- Name: events events_design_id_key; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.events
    ADD CONSTRAINT events_design_id_key UNIQUE (design, id);


--
-- Name: events events_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.events
    ADD CONSTRAINT events_pkey PRIMARY KEY (id);


--
-- Name: group_replication_actions group_replication_actions_design_id_key; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.group_replication_actions
    ADD CONSTRAINT group_replication_actions_design_id_key UNIQUE (design, id);


--
-- Name: group_replication_actions group_replication_actions_design_instance_name_event_key; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.group_replication_actions
    ADD CONSTRAINT group_replication_actions_design_instance_name_event_key UNIQUE (design, instance, name, event) DEFERRABLE INITIALLY DEFERRED;


--
-- Name: group_replication_actions group_replication_actions_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.group_replication_actions
    ADD CONSTRAINT group_replication_actions_pkey PRIMARY KEY (id);


--
-- Name: histograms histograms_design_column_key; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.histograms
    ADD CONSTRAINT histograms_design_column_key UNIQUE (design, "column") DEFERRABLE INITIALLY DEFERRED;


--
-- Name: histograms histograms_design_id_key; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.histograms
    ADD CONSTRAINT histograms_design_id_key UNIQUE (design, id);


--
-- Name: histograms histograms_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.histograms
    ADD CONSTRAINT histograms_pkey PRIMARY KEY (id);


--
-- Name: index_parts index_parts_design_id_key; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.index_parts
    ADD CONSTRAINT index_parts_design_id_key UNIQUE (design, id);


--
-- Name: index_parts index_parts_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.index_parts
    ADD CONSTRAINT index_parts_pkey PRIMARY KEY (id);


--
-- Name: indexes indexes_design_id_key; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.indexes
    ADD CONSTRAINT indexes_design_id_key UNIQUE (design, id);


--
-- Name: indexes indexes_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.indexes
    ADD CONSTRAINT indexes_pkey PRIMARY KEY (id);


--
-- Name: instances instances_design_id_key; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.instances
    ADD CONSTRAINT instances_design_id_key UNIQUE (design, id);


--
-- Name: instances instances_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.instances
    ADD CONSTRAINT instances_pkey PRIMARY KEY (id);


--
-- Name: k_account_grants_at k_account_grants_at_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_account_grants_at
    ADD CONSTRAINT k_account_grants_at_pkey PRIMARY KEY (id);


--
-- Name: k_accounts_at k_accounts_at_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_accounts_at
    ADD CONSTRAINT k_accounts_at_pkey PRIMARY KEY (id);


--
-- Name: k_builtin_routines_at k_builtin_routines_at_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_builtin_routines_at
    ADD CONSTRAINT k_builtin_routines_at_pkey PRIMARY KEY (id);


--
-- Name: k_catalog_columns_at k_catalog_columns_at_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_catalog_columns_at
    ADD CONSTRAINT k_catalog_columns_at_pkey PRIMARY KEY (id);


--
-- Name: k_charsets_at k_charsets_at_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_charsets_at
    ADD CONSTRAINT k_charsets_at_pkey PRIMARY KEY (id);


--
-- Name: k_collations_at k_collations_at_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_collations_at
    ADD CONSTRAINT k_collations_at_pkey PRIMARY KEY (id);


--
-- Name: k_components_at k_components_at_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_components_at
    ADD CONSTRAINT k_components_at_pkey PRIMARY KEY (id);


--
-- Name: k_costs_at k_costs_at_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_costs_at
    ADD CONSTRAINT k_costs_at_pkey PRIMARY KEY (id);


--
-- Name: k_errors_at k_errors_at_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_errors_at
    ADD CONSTRAINT k_errors_at_pkey PRIMARY KEY (id);


--
-- Name: k_functions_at k_functions_at_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_functions_at
    ADD CONSTRAINT k_functions_at_pkey PRIMARY KEY (id);


--
-- Name: k_help_topics_at k_help_topics_at_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_help_topics_at
    ADD CONSTRAINT k_help_topics_at_pkey PRIMARY KEY (id);


--
-- Name: k_innodb_metrics_at k_innodb_metrics_at_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_innodb_metrics_at
    ADD CONSTRAINT k_innodb_metrics_at_pkey PRIMARY KEY (id);


--
-- Name: k_keywords_at k_keywords_at_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_keywords_at
    ADD CONSTRAINT k_keywords_at_pkey PRIMARY KEY (id);


--
-- Name: k_limits_at k_limits_at_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_limits_at
    ADD CONSTRAINT k_limits_at_pkey PRIMARY KEY (id);


--
-- Name: k_optimizer_switches_at k_optimizer_switches_at_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_optimizer_switches_at
    ADD CONSTRAINT k_optimizer_switches_at_pkey PRIMARY KEY (id);


--
-- Name: k_plugins_at k_plugins_at_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_plugins_at
    ADD CONSTRAINT k_plugins_at_pkey PRIMARY KEY (id);


--
-- Name: k_privileges_at k_privileges_at_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_privileges_at
    ADD CONSTRAINT k_privileges_at_pkey PRIMARY KEY (id);


--
-- Name: k_ps_setup_at k_ps_setup_at_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_ps_setup_at
    ADD CONSTRAINT k_ps_setup_at_pkey PRIMARY KEY (id);


--
-- Name: k_spatial_systems_at k_spatial_systems_at_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_spatial_systems_at
    ADD CONSTRAINT k_spatial_systems_at_pkey PRIMARY KEY (id);


--
-- Name: k_sql_mode_flags_at k_sql_mode_flags_at_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_sql_mode_flags_at
    ADD CONSTRAINT k_sql_mode_flags_at_pkey PRIMARY KEY (id);


--
-- Name: k_startup_options_at k_startup_options_at_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_startup_options_at
    ADD CONSTRAINT k_startup_options_at_pkey PRIMARY KEY (id);


--
-- Name: k_status_variables_at k_status_variables_at_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_status_variables_at
    ADD CONSTRAINT k_status_variables_at_pkey PRIMARY KEY (id);


--
-- Name: k_stopwords_at k_stopwords_at_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_stopwords_at
    ADD CONSTRAINT k_stopwords_at_pkey PRIMARY KEY (id);


--
-- Name: k_storage_engines_at k_storage_engines_at_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_storage_engines_at
    ADD CONSTRAINT k_storage_engines_at_pkey PRIMARY KEY (id);


--
-- Name: k_syntax_at k_syntax_at_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_syntax_at
    ADD CONSTRAINT k_syntax_at_pkey PRIMARY KEY (id);


--
-- Name: k_sys_config_at k_sys_config_at_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_sys_config_at
    ADD CONSTRAINT k_sys_config_at_pkey PRIMARY KEY (id);


--
-- Name: k_time_zones_at k_time_zones_at_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_time_zones_at
    ADD CONSTRAINT k_time_zones_at_pkey PRIMARY KEY (id);


--
-- Name: k_types_at k_types_at_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_types_at
    ADD CONSTRAINT k_types_at_pkey PRIMARY KEY (id);


--
-- Name: k_units_at k_units_at_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_units_at
    ADD CONSTRAINT k_units_at_pkey PRIMARY KEY (id);


--
-- Name: k_variables_at k_variables_at_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_variables_at
    ADD CONSTRAINT k_variables_at_pkey PRIMARY KEY (id);


--
-- Name: libraries libraries_design_id_key; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.libraries
    ADD CONSTRAINT libraries_design_id_key UNIQUE (design, id);


--
-- Name: libraries libraries_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.libraries
    ADD CONSTRAINT libraries_pkey PRIMARY KEY (id);


--
-- Name: loadable_functions loadable_functions_design_id_key; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.loadable_functions
    ADD CONSTRAINT loadable_functions_design_id_key UNIQUE (design, id);


--
-- Name: loadable_functions loadable_functions_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.loadable_functions
    ADD CONSTRAINT loadable_functions_pkey PRIMARY KEY (id);


--
-- Name: partitionings partitionings_design_id_key; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.partitionings
    ADD CONSTRAINT partitionings_design_id_key UNIQUE (design, id);


--
-- Name: partitionings partitionings_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.partitionings
    ADD CONSTRAINT partitionings_pkey PRIMARY KEY (id);


--
-- Name: partitions partitions_design_id_key; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.partitions
    ADD CONSTRAINT partitions_design_id_key UNIQUE (design, id);


--
-- Name: partitions partitions_partitioning_name_key; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.partitions
    ADD CONSTRAINT partitions_partitioning_name_key UNIQUE (partitioning, name) DEFERRABLE INITIALLY DEFERRED;


--
-- Name: partitions partitions_partitioning_parent_position_key; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.partitions
    ADD CONSTRAINT partitions_partitioning_parent_position_key UNIQUE NULLS NOT DISTINCT (partitioning, parent, "position") DEFERRABLE INITIALLY DEFERRED;


--
-- Name: partitions partitions_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.partitions
    ADD CONSTRAINT partitions_pkey PRIMARY KEY (id);


--
-- Name: plugins plugins_design_id_key; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.plugins
    ADD CONSTRAINT plugins_design_id_key UNIQUE (design, id);


--
-- Name: plugins plugins_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.plugins
    ADD CONSTRAINT plugins_pkey PRIMARY KEY (id);


--
-- Name: privileges privileges_design_id_key; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.privileges
    ADD CONSTRAINT privileges_design_id_key UNIQUE (design, id);


--
-- Name: privileges privileges_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.privileges
    ADD CONSTRAINT privileges_pkey PRIMARY KEY (id);


--
-- Name: replication_channels replication_channels_design_id_key; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.replication_channels
    ADD CONSTRAINT replication_channels_design_id_key UNIQUE (design, id);


--
-- Name: replication_channels replication_channels_design_instance_channel_name_key; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.replication_channels
    ADD CONSTRAINT replication_channels_design_instance_channel_name_key UNIQUE (design, instance, channel_name) DEFERRABLE INITIALLY DEFERRED;


--
-- Name: replication_channels replication_channels_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.replication_channels
    ADD CONSTRAINT replication_channels_pkey PRIMARY KEY (id);


--
-- Name: replication_failover_sources replication_failover_sources_design_channel_kind_host_port__key; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.replication_failover_sources
    ADD CONSTRAINT replication_failover_sources_design_channel_kind_host_port__key UNIQUE NULLS NOT DISTINCT (design, channel, kind, host, port, network_namespace, managed_name);


--
-- Name: replication_failover_sources replication_failover_sources_design_id_key; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.replication_failover_sources
    ADD CONSTRAINT replication_failover_sources_design_id_key UNIQUE (design, id);


--
-- Name: replication_failover_sources replication_failover_sources_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.replication_failover_sources
    ADD CONSTRAINT replication_failover_sources_pkey PRIMARY KEY (id);


--
-- Name: replication_filters replication_filters_design_id_key; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.replication_filters
    ADD CONSTRAINT replication_filters_design_id_key UNIQUE (design, id);


--
-- Name: replication_filters replication_filters_design_instance_channel_filter_name_key; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.replication_filters
    ADD CONSTRAINT replication_filters_design_instance_channel_filter_name_key UNIQUE NULLS NOT DISTINCT (design, instance, channel, filter_name);


--
-- Name: replication_filters replication_filters_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.replication_filters
    ADD CONSTRAINT replication_filters_pkey PRIMARY KEY (id);


--
-- Name: resource_groups resource_groups_design_id_key; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.resource_groups
    ADD CONSTRAINT resource_groups_design_id_key UNIQUE (design, id);


--
-- Name: resource_groups resource_groups_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.resource_groups
    ADD CONSTRAINT resource_groups_pkey PRIMARY KEY (id);


--
-- Name: role_grants role_grants_design_id_key; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.role_grants
    ADD CONSTRAINT role_grants_design_id_key UNIQUE (design, id);


--
-- Name: role_grants role_grants_grantee_role_key; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.role_grants
    ADD CONSTRAINT role_grants_grantee_role_key UNIQUE (grantee, role) DEFERRABLE INITIALLY DEFERRED;


--
-- Name: role_grants role_grants_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.role_grants
    ADD CONSTRAINT role_grants_pkey PRIMARY KEY (id);


--
-- Name: routine_parameters routine_parameters_design_id_key; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.routine_parameters
    ADD CONSTRAINT routine_parameters_design_id_key UNIQUE (design, id);


--
-- Name: routine_parameters routine_parameters_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.routine_parameters
    ADD CONSTRAINT routine_parameters_pkey PRIMARY KEY (id);


--
-- Name: routine_parameters routine_parameters_routine_position_key; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.routine_parameters
    ADD CONSTRAINT routine_parameters_routine_position_key UNIQUE (routine, "position") DEFERRABLE INITIALLY DEFERRED;


--
-- Name: routines routines_design_id_key; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.routines
    ADD CONSTRAINT routines_design_id_key UNIQUE (design, id);


--
-- Name: routines routines_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.routines
    ADD CONSTRAINT routines_pkey PRIMARY KEY (id);


--
-- Name: servers servers_design_id_key; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.servers
    ADD CONSTRAINT servers_design_id_key UNIQUE (design, id);


--
-- Name: servers servers_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.servers
    ADD CONSTRAINT servers_pkey PRIMARY KEY (id);


--
-- Name: spatial_reference_systems spatial_reference_systems_design_id_key; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.spatial_reference_systems
    ADD CONSTRAINT spatial_reference_systems_design_id_key UNIQUE (design, id);


--
-- Name: spatial_reference_systems spatial_reference_systems_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.spatial_reference_systems
    ADD CONSTRAINT spatial_reference_systems_pkey PRIMARY KEY (id);


--
-- Name: tables tables_design_id_key; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.tables
    ADD CONSTRAINT tables_design_id_key UNIQUE (design, id);


--
-- Name: tables tables_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.tables
    ADD CONSTRAINT tables_pkey PRIMARY KEY (id);


--
-- Name: tablespaces tablespaces_design_id_key; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.tablespaces
    ADD CONSTRAINT tablespaces_design_id_key UNIQUE (design, id);


--
-- Name: tablespaces tablespaces_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.tablespaces
    ADD CONSTRAINT tablespaces_pkey PRIMARY KEY (id);


--
-- Name: triggers triggers_design_id_key; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.triggers
    ADD CONSTRAINT triggers_design_id_key UNIQUE (design, id);


--
-- Name: triggers triggers_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.triggers
    ADD CONSTRAINT triggers_pkey PRIMARY KEY (id);


--
-- Name: views views_design_id_key; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.views
    ADD CONSTRAINT views_design_id_key UNIQUE (design, id);


--
-- Name: views views_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.views
    ADD CONSTRAINT views_pkey PRIMARY KEY (id);


--
-- Name: column_uses column_uses_design_id_key; Type: CONSTRAINT; Schema: insight; Owner: insight_owner
--

ALTER TABLE ONLY insight.column_uses
    ADD CONSTRAINT column_uses_design_id_key UNIQUE (design, id);


--
-- Name: column_uses column_uses_design_object_position_key; Type: CONSTRAINT; Schema: insight; Owner: insight_owner
--

ALTER TABLE ONLY insight.column_uses
    ADD CONSTRAINT column_uses_design_object_position_key UNIQUE (design, object, "position");


--
-- Name: column_uses column_uses_pkey; Type: CONSTRAINT; Schema: insight; Owner: insight_owner
--

ALTER TABLE ONLY insight.column_uses
    ADD CONSTRAINT column_uses_pkey PRIMARY KEY (id);


--
-- Name: finding_objects finding_objects_design_id_key; Type: CONSTRAINT; Schema: insight; Owner: insight_owner
--

ALTER TABLE ONLY insight.finding_objects
    ADD CONSTRAINT finding_objects_design_id_key UNIQUE (design, id);


--
-- Name: finding_objects finding_objects_finding_object_role_key; Type: CONSTRAINT; Schema: insight; Owner: insight_owner
--

ALTER TABLE ONLY insight.finding_objects
    ADD CONSTRAINT finding_objects_finding_object_role_key UNIQUE (finding, object, role);


--
-- Name: finding_objects finding_objects_finding_position_key; Type: CONSTRAINT; Schema: insight; Owner: insight_owner
--

ALTER TABLE ONLY insight.finding_objects
    ADD CONSTRAINT finding_objects_finding_position_key UNIQUE (finding, "position");


--
-- Name: finding_objects finding_objects_pkey; Type: CONSTRAINT; Schema: insight; Owner: insight_owner
--

ALTER TABLE ONLY insight.finding_objects
    ADD CONSTRAINT finding_objects_pkey PRIMARY KEY (id);


--
-- Name: findings findings_design_id_key; Type: CONSTRAINT; Schema: insight; Owner: insight_owner
--

ALTER TABLE ONLY insight.findings
    ADD CONSTRAINT findings_design_id_key UNIQUE (design, id);


--
-- Name: findings findings_design_position_key; Type: CONSTRAINT; Schema: insight; Owner: insight_owner
--

ALTER TABLE ONLY insight.findings
    ADD CONSTRAINT findings_design_position_key UNIQUE (design, "position");


--
-- Name: findings findings_pkey; Type: CONSTRAINT; Schema: insight; Owner: insight_owner
--

ALTER TABLE ONLY insight.findings
    ADD CONSTRAINT findings_pkey PRIMARY KEY (id);


--
-- Name: link_builds link_builds_design_id_key; Type: CONSTRAINT; Schema: insight; Owner: insight_owner
--

ALTER TABLE ONLY insight.link_builds
    ADD CONSTRAINT link_builds_design_id_key UNIQUE (design, id);


--
-- Name: link_builds link_builds_design_key; Type: CONSTRAINT; Schema: insight; Owner: insight_owner
--

ALTER TABLE ONLY insight.link_builds
    ADD CONSTRAINT link_builds_design_key UNIQUE (design);


--
-- Name: link_builds link_builds_pkey; Type: CONSTRAINT; Schema: insight; Owner: insight_owner
--

ALTER TABLE ONLY insight.link_builds
    ADD CONSTRAINT link_builds_pkey PRIMARY KEY (id);


--
-- Name: links links_design_id_key; Type: CONSTRAINT; Schema: insight; Owner: insight_owner
--

ALTER TABLE ONLY insight.links
    ADD CONSTRAINT links_design_id_key UNIQUE (design, id);


--
-- Name: links links_design_object_position_key; Type: CONSTRAINT; Schema: insight; Owner: insight_owner
--

ALTER TABLE ONLY insight.links
    ADD CONSTRAINT links_design_object_position_key UNIQUE (design, object, "position");


--
-- Name: links links_pkey; Type: CONSTRAINT; Schema: insight; Owner: insight_owner
--

ALTER TABLE ONLY insight.links
    ADD CONSTRAINT links_pkey PRIMARY KEY (id);


--
-- Name: routine_steps routine_steps_design_id_key; Type: CONSTRAINT; Schema: insight; Owner: insight_owner
--

ALTER TABLE ONLY insight.routine_steps
    ADD CONSTRAINT routine_steps_design_id_key UNIQUE (design, id);


--
-- Name: routine_steps routine_steps_design_object_position_key; Type: CONSTRAINT; Schema: insight; Owner: insight_owner
--

ALTER TABLE ONLY insight.routine_steps
    ADD CONSTRAINT routine_steps_design_object_position_key UNIQUE (design, object, "position");


--
-- Name: routine_steps routine_steps_pkey; Type: CONSTRAINT; Schema: insight; Owner: insight_owner
--

ALTER TABLE ONLY insight.routine_steps
    ADD CONSTRAINT routine_steps_pkey PRIMARY KEY (id);


--
-- Name: builds builds_digest_key; Type: CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.builds
    ADD CONSTRAINT builds_digest_key UNIQUE (digest);


--
-- Name: builds builds_flavor_build_key; Type: CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.builds
    ADD CONSTRAINT builds_flavor_build_key UNIQUE (flavor, build);


--
-- Name: builds builds_flavor_position_key; Type: CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.builds
    ADD CONSTRAINT builds_flavor_position_key UNIQUE (flavor, "position");


--
-- Name: builds builds_pkey; Type: CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.builds
    ADD CONSTRAINT builds_pkey PRIMARY KEY (id);


--
-- Name: dimensions dimensions_key_key; Type: CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.dimensions
    ADD CONSTRAINT dimensions_key_key UNIQUE (key);


--
-- Name: dimensions dimensions_pkey; Type: CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.dimensions
    ADD CONSTRAINT dimensions_pkey PRIMARY KEY (id);


--
-- Name: dimensions dimensions_position_key; Type: CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.dimensions
    ADD CONSTRAINT dimensions_position_key UNIQUE ("position");


--
-- Name: harvests harvests_pkey; Type: CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.harvests
    ADD CONSTRAINT harvests_pkey PRIMARY KEY (id);


--
-- Name: harvests harvests_stage_run_build_kind_key; Type: CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.harvests
    ADD CONSTRAINT harvests_stage_run_build_kind_key UNIQUE (stage_run, build, kind);


--
-- Name: hops hops_from_version_to_version_method_key; Type: CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.hops
    ADD CONSTRAINT hops_from_version_to_version_method_key UNIQUE (from_version, to_version, method);


--
-- Name: hops hops_pkey; Type: CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.hops
    ADD CONSTRAINT hops_pkey PRIMARY KEY (id);


--
-- Name: passages passages_pkey; Type: CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.passages
    ADD CONSTRAINT passages_pkey PRIMARY KEY (id);


--
-- Name: passages passages_source_position_key; Type: CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.passages
    ADD CONSTRAINT passages_source_position_key UNIQUE (source, "position");


--
-- Name: probe_runs probe_runs_pkey; Type: CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.probe_runs
    ADD CONSTRAINT probe_runs_pkey PRIMARY KEY (id);


--
-- Name: probe_runs probe_runs_stage_run_probe_subject_build_key; Type: CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.probe_runs
    ADD CONSTRAINT probe_runs_stage_run_probe_subject_build_key UNIQUE (stage_run, probe, subject, build);


--
-- Name: probes probes_key_key; Type: CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.probes
    ADD CONSTRAINT probes_key_key UNIQUE (key);


--
-- Name: probes probes_kind_aspect_key; Type: CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.probes
    ADD CONSTRAINT probes_kind_aspect_key UNIQUE (kind, aspect);


--
-- Name: probes probes_pkey; Type: CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.probes
    ADD CONSTRAINT probes_pkey PRIMARY KEY (id);


--
-- Name: refreshes refreshes_pkey; Type: CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.refreshes
    ADD CONSTRAINT refreshes_pkey PRIMARY KEY (id);


--
-- Name: rule_crossings rule_crossings_pkey; Type: CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.rule_crossings
    ADD CONSTRAINT rule_crossings_pkey PRIMARY KEY (id);


--
-- Name: rule_crossings rule_crossings_rule_leads_to_key; Type: CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.rule_crossings
    ADD CONSTRAINT rule_crossings_rule_leads_to_key UNIQUE (rule, leads_to);


--
-- Name: rule_evidence rule_evidence_pkey; Type: CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.rule_evidence
    ADD CONSTRAINT rule_evidence_pkey PRIMARY KEY (id);


--
-- Name: rule_fact_conditions rule_fact_conditions_pkey; Type: CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.rule_fact_conditions
    ADD CONSTRAINT rule_fact_conditions_pkey PRIMARY KEY (id);


--
-- Name: rule_fact_conditions rule_fact_conditions_rule_grp_subject_subject_kind_by_trait_key; Type: CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.rule_fact_conditions
    ADD CONSTRAINT rule_fact_conditions_rule_grp_subject_subject_kind_by_trait_key UNIQUE NULLS NOT DISTINCT (rule, grp, subject, subject_kind, by_trait, aspect, test);


--
-- Name: rule_move_conditions rule_move_conditions_pkey; Type: CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.rule_move_conditions
    ADD CONSTRAINT rule_move_conditions_pkey PRIMARY KEY (id);


--
-- Name: rule_move_conditions rule_move_conditions_rule_grp_parameter_test_value_key; Type: CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.rule_move_conditions
    ADD CONSTRAINT rule_move_conditions_rule_grp_parameter_test_value_key UNIQUE (rule, grp, parameter, test, value);


--
-- Name: rule_trait_conditions rule_trait_conditions_pkey; Type: CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.rule_trait_conditions
    ADD CONSTRAINT rule_trait_conditions_pkey PRIMARY KEY (id);


--
-- Name: rule_trait_conditions rule_trait_conditions_rule_grp_trait_test_value_key; Type: CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.rule_trait_conditions
    ADD CONSTRAINT rule_trait_conditions_rule_grp_trait_test_value_key UNIQUE (rule, grp, trait, test, value);


--
-- Name: rules rules_engine_key_key; Type: CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.rules
    ADD CONSTRAINT rules_engine_key_key UNIQUE (engine, key);


--
-- Name: rules rules_pkey; Type: CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.rules
    ADD CONSTRAINT rules_pkey PRIMARY KEY (id);


--
-- Name: sources sources_locator_sha256_key; Type: CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.sources
    ADD CONSTRAINT sources_locator_sha256_key UNIQUE (locator, sha256);


--
-- Name: sources sources_pkey; Type: CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.sources
    ADD CONSTRAINT sources_pkey PRIMARY KEY (id);


--
-- Name: stage_runs stage_runs_pkey; Type: CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.stage_runs
    ADD CONSTRAINT stage_runs_pkey PRIMARY KEY (id);


--
-- Name: subject_categories subject_categories_pkey; Type: CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.subject_categories
    ADD CONSTRAINT subject_categories_pkey PRIMARY KEY (id);


--
-- Name: subject_categories subject_categories_subject_key; Type: CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.subject_categories
    ADD CONSTRAINT subject_categories_subject_key UNIQUE (subject);


--
-- Name: subject_kinds subject_kinds_engine_key_key; Type: CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.subject_kinds
    ADD CONSTRAINT subject_kinds_engine_key_key UNIQUE (engine, key);


--
-- Name: subject_kinds subject_kinds_pkey; Type: CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.subject_kinds
    ADD CONSTRAINT subject_kinds_pkey PRIMARY KEY (id);


--
-- Name: subjects subjects_kind_name_key; Type: CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.subjects
    ADD CONSTRAINT subjects_kind_name_key UNIQUE (kind, name);


--
-- Name: subjects subjects_pkey; Type: CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.subjects
    ADD CONSTRAINT subjects_pkey PRIMARY KEY (id);


--
-- Name: traits traits_engine_object_kind_key_key; Type: CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.traits
    ADD CONSTRAINT traits_engine_object_kind_key_key UNIQUE NULLS NOT DISTINCT (engine, object_kind, key);


--
-- Name: traits traits_pkey; Type: CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.traits
    ADD CONSTRAINT traits_pkey PRIMARY KEY (id);


--
-- Name: verifications verifications_pkey; Type: CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.verifications
    ADD CONSTRAINT verifications_pkey PRIMARY KEY (id);


--
-- Name: verifications verifications_stage_run_check_key_key; Type: CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.verifications
    ADD CONSTRAINT verifications_stage_run_check_key_key UNIQUE (stage_run, check_key);


--
-- Name: capture_items capture_items_capture_id_key; Type: CONSTRAINT; Schema: sonar; Owner: sonar_owner
--

ALTER TABLE ONLY sonar.capture_items
    ADD CONSTRAINT capture_items_capture_id_key UNIQUE (capture, id);


--
-- Name: capture_items capture_items_capture_position_key; Type: CONSTRAINT; Schema: sonar; Owner: sonar_owner
--

ALTER TABLE ONLY sonar.capture_items
    ADD CONSTRAINT capture_items_capture_position_key UNIQUE (capture, "position");


--
-- Name: capture_items capture_items_pkey; Type: CONSTRAINT; Schema: sonar; Owner: sonar_owner
--

ALTER TABLE ONLY sonar.capture_items
    ADD CONSTRAINT capture_items_pkey PRIMARY KEY (id);


--
-- Name: capture_kinds capture_kinds_pkey; Type: CONSTRAINT; Schema: sonar; Owner: sonar_owner
--

ALTER TABLE ONLY sonar.capture_kinds
    ADD CONSTRAINT capture_kinds_pkey PRIMARY KEY (id);


--
-- Name: capture_kinds capture_kinds_position_key; Type: CONSTRAINT; Schema: sonar; Owner: sonar_owner
--

ALTER TABLE ONLY sonar.capture_kinds
    ADD CONSTRAINT capture_kinds_position_key UNIQUE ("position");


--
-- Name: capture_rows capture_rows_capture_item_position_key; Type: CONSTRAINT; Schema: sonar; Owner: sonar_owner
--

ALTER TABLE ONLY sonar.capture_rows
    ADD CONSTRAINT capture_rows_capture_item_position_key UNIQUE (capture, item, "position");


--
-- Name: capture_rows capture_rows_pkey; Type: CONSTRAINT; Schema: sonar; Owner: sonar_owner
--

ALTER TABLE ONLY sonar.capture_rows
    ADD CONSTRAINT capture_rows_pkey PRIMARY KEY (capture, id);


--
-- Name: captures captures_pkey; Type: CONSTRAINT; Schema: sonar; Owner: sonar_owner
--

ALTER TABLE ONLY sonar.captures
    ADD CONSTRAINT captures_pkey PRIMARY KEY (id);


--
-- Name: index_activity index_activity_capture_index_key; Type: CONSTRAINT; Schema: sonar; Owner: sonar_owner
--

ALTER TABLE ONLY sonar.index_activity
    ADD CONSTRAINT index_activity_capture_index_key UNIQUE (capture, index);


--
-- Name: index_activity index_activity_pkey; Type: CONSTRAINT; Schema: sonar; Owner: sonar_owner
--

ALTER TABLE ONLY sonar.index_activity
    ADD CONSTRAINT index_activity_pkey PRIMARY KEY (capture, id);


--
-- Name: object_activity object_activity_capture_object_key; Type: CONSTRAINT; Schema: sonar; Owner: sonar_owner
--

ALTER TABLE ONLY sonar.object_activity
    ADD CONSTRAINT object_activity_capture_object_key UNIQUE (capture, object);


--
-- Name: object_activity object_activity_pkey; Type: CONSTRAINT; Schema: sonar; Owner: sonar_owner
--

ALTER TABLE ONLY sonar.object_activity
    ADD CONSTRAINT object_activity_pkey PRIMARY KEY (capture, id);


--
-- Name: object_sizes object_sizes_capture_object_key; Type: CONSTRAINT; Schema: sonar; Owner: sonar_owner
--

ALTER TABLE ONLY sonar.object_sizes
    ADD CONSTRAINT object_sizes_capture_object_key UNIQUE (capture, object);


--
-- Name: object_sizes object_sizes_pkey; Type: CONSTRAINT; Schema: sonar; Owner: sonar_owner
--

ALTER TABLE ONLY sonar.object_sizes
    ADD CONSTRAINT object_sizes_pkey PRIMARY KEY (capture, id);


--
-- Name: population_checks population_checks_capture_population_position_key; Type: CONSTRAINT; Schema: sonar; Owner: sonar_owner
--

ALTER TABLE ONLY sonar.population_checks
    ADD CONSTRAINT population_checks_capture_population_position_key UNIQUE (capture, population, "position");


--
-- Name: population_checks population_checks_pkey; Type: CONSTRAINT; Schema: sonar; Owner: sonar_owner
--

ALTER TABLE ONLY sonar.population_checks
    ADD CONSTRAINT population_checks_pkey PRIMARY KEY (capture, id);


--
-- Name: population_items population_items_capture_population_position_key; Type: CONSTRAINT; Schema: sonar; Owner: sonar_owner
--

ALTER TABLE ONLY sonar.population_items
    ADD CONSTRAINT population_items_capture_population_position_key UNIQUE (capture, population, "position");


--
-- Name: population_items population_items_pkey; Type: CONSTRAINT; Schema: sonar; Owner: sonar_owner
--

ALTER TABLE ONLY sonar.population_items
    ADD CONSTRAINT population_items_pkey PRIMARY KEY (capture, id);


--
-- Name: populations populations_capture_id_key; Type: CONSTRAINT; Schema: sonar; Owner: sonar_owner
--

ALTER TABLE ONLY sonar.populations
    ADD CONSTRAINT populations_capture_id_key UNIQUE (capture, id);


--
-- Name: populations populations_design_id_key; Type: CONSTRAINT; Schema: sonar; Owner: sonar_owner
--

ALTER TABLE ONLY sonar.populations
    ADD CONSTRAINT populations_design_id_key UNIQUE (design, id);


--
-- Name: populations populations_pkey; Type: CONSTRAINT; Schema: sonar; Owner: sonar_owner
--

ALTER TABLE ONLY sonar.populations
    ADD CONSTRAINT populations_pkey PRIMARY KEY (id);


--
-- Name: settings settings_id_value_type_key; Type: CONSTRAINT; Schema: sonar; Owner: sonar_owner
--

ALTER TABLE ONLY sonar.settings
    ADD CONSTRAINT settings_id_value_type_key UNIQUE (id, value_type);


--
-- Name: settings settings_pkey; Type: CONSTRAINT; Schema: sonar; Owner: sonar_owner
--

ALTER TABLE ONLY sonar.settings
    ADD CONSTRAINT settings_pkey PRIMARY KEY (id);


--
-- Name: statement_digests statement_digests_capture_namespace_digest_key; Type: CONSTRAINT; Schema: sonar; Owner: sonar_owner
--

ALTER TABLE ONLY sonar.statement_digests
    ADD CONSTRAINT statement_digests_capture_namespace_digest_key UNIQUE (capture, namespace, digest);


--
-- Name: statement_digests statement_digests_pkey; Type: CONSTRAINT; Schema: sonar; Owner: sonar_owner
--

ALTER TABLE ONLY sonar.statement_digests
    ADD CONSTRAINT statement_digests_pkey PRIMARY KEY (capture, id);


--
-- Name: steps steps_engine_stage_position_key; Type: CONSTRAINT; Schema: sonar; Owner: sonar_owner
--

ALTER TABLE ONLY sonar.steps
    ADD CONSTRAINT steps_engine_stage_position_key UNIQUE (engine, stage, "position");


--
-- Name: steps steps_engine_stage_step_key; Type: CONSTRAINT; Schema: sonar; Owner: sonar_owner
--

ALTER TABLE ONLY sonar.steps
    ADD CONSTRAINT steps_engine_stage_step_key UNIQUE (engine, stage, step);


--
-- Name: steps steps_pkey; Type: CONSTRAINT; Schema: sonar; Owner: sonar_owner
--

ALTER TABLE ONLY sonar.steps
    ADD CONSTRAINT steps_pkey PRIMARY KEY (id);


--
-- Name: workspace_settings workspace_settings_pkey; Type: CONSTRAINT; Schema: sonar; Owner: sonar_owner
--

ALTER TABLE ONLY sonar.workspace_settings
    ADD CONSTRAINT workspace_settings_pkey PRIMARY KEY (id);


--
-- Name: workspace_settings workspace_settings_workspace_connection_capture_setting_key; Type: CONSTRAINT; Schema: sonar; Owner: sonar_owner
--

ALTER TABLE ONLY sonar.workspace_settings
    ADD CONSTRAINT workspace_settings_workspace_connection_capture_setting_key UNIQUE NULLS NOT DISTINCT (workspace, connection, capture, setting);


--
-- Name: categories categories_design_id_key; Type: CONSTRAINT; Schema: ui; Owner: ui_owner
--

ALTER TABLE ONLY ui.categories
    ADD CONSTRAINT categories_design_id_key UNIQUE (design, id);


--
-- Name: categories categories_design_name_key; Type: CONSTRAINT; Schema: ui; Owner: ui_owner
--

ALTER TABLE ONLY ui.categories
    ADD CONSTRAINT categories_design_name_key UNIQUE (design, name) DEFERRABLE INITIALLY DEFERRED;


--
-- Name: categories categories_design_position_key; Type: CONSTRAINT; Schema: ui; Owner: ui_owner
--

ALTER TABLE ONLY ui.categories
    ADD CONSTRAINT categories_design_position_key UNIQUE (design, "position") DEFERRABLE INITIALLY DEFERRED;


--
-- Name: categories categories_pkey; Type: CONSTRAINT; Schema: ui; Owner: ui_owner
--

ALTER TABLE ONLY ui.categories
    ADD CONSTRAINT categories_pkey PRIMARY KEY (id);


--
-- Name: category_members category_members_design_id_key; Type: CONSTRAINT; Schema: ui; Owner: ui_owner
--

ALTER TABLE ONLY ui.category_members
    ADD CONSTRAINT category_members_design_id_key UNIQUE (design, id);


--
-- Name: category_members category_members_design_object_key; Type: CONSTRAINT; Schema: ui; Owner: ui_owner
--

ALTER TABLE ONLY ui.category_members
    ADD CONSTRAINT category_members_design_object_key UNIQUE (design, object) DEFERRABLE INITIALLY DEFERRED;


--
-- Name: category_members category_members_pkey; Type: CONSTRAINT; Schema: ui; Owner: ui_owner
--

ALTER TABLE ONLY ui.category_members
    ADD CONSTRAINT category_members_pkey PRIMARY KEY (id);


--
-- Name: connection_test_rights connection_test_rights_pkey; Type: CONSTRAINT; Schema: workspace; Owner: workspace_owner
--

ALTER TABLE ONLY workspace.connection_test_rights
    ADD CONSTRAINT connection_test_rights_pkey PRIMARY KEY (id);


--
-- Name: connection_test_rights connection_test_rights_test_position_key; Type: CONSTRAINT; Schema: workspace; Owner: workspace_owner
--

ALTER TABLE ONLY workspace.connection_test_rights
    ADD CONSTRAINT connection_test_rights_test_position_key UNIQUE (test, "position");


--
-- Name: connection_test_steps connection_test_steps_pkey; Type: CONSTRAINT; Schema: workspace; Owner: workspace_owner
--

ALTER TABLE ONLY workspace.connection_test_steps
    ADD CONSTRAINT connection_test_steps_pkey PRIMARY KEY (id);


--
-- Name: connection_test_steps connection_test_steps_test_position_key; Type: CONSTRAINT; Schema: workspace; Owner: workspace_owner
--

ALTER TABLE ONLY workspace.connection_test_steps
    ADD CONSTRAINT connection_test_steps_test_position_key UNIQUE (test, "position");


--
-- Name: connection_tests connection_tests_pkey; Type: CONSTRAINT; Schema: workspace; Owner: workspace_owner
--

ALTER TABLE ONLY workspace.connection_tests
    ADD CONSTRAINT connection_tests_pkey PRIMARY KEY (id);


--
-- Name: connections connections_name_key; Type: CONSTRAINT; Schema: workspace; Owner: workspace_owner
--

ALTER TABLE ONLY workspace.connections
    ADD CONSTRAINT connections_name_key UNIQUE (name);


--
-- Name: connections connections_pkey; Type: CONSTRAINT; Schema: workspace; Owner: workspace_owner
--

ALTER TABLE ONLY workspace.connections
    ADD CONSTRAINT connections_pkey PRIMARY KEY (id);


--
-- Name: design_connections design_connections_pkey; Type: CONSTRAINT; Schema: workspace; Owner: workspace_owner
--

ALTER TABLE ONLY workspace.design_connections
    ADD CONSTRAINT design_connections_pkey PRIMARY KEY (design);


--
-- Name: workspaces workspaces_name_key; Type: CONSTRAINT; Schema: workspace; Owner: workspace_owner
--

ALTER TABLE ONLY workspace.workspaces
    ADD CONSTRAINT workspaces_name_key UNIQUE (name);


--
-- Name: workspaces workspaces_pkey; Type: CONSTRAINT; Schema: workspace; Owner: workspace_owner
--

ALTER TABLE ONLY workspace.workspaces
    ADD CONSTRAINT workspaces_pkey PRIMARY KEY (id);


--
-- Name: columns_object; Type: INDEX; Schema: cortex; Owner: cortex_owner
--

CREATE INDEX columns_object ON cortex.columns USING btree (design, object);


--
-- Name: constraint_columns_column; Type: INDEX; Schema: cortex; Owner: cortex_owner
--

CREATE INDEX constraint_columns_column ON cortex.constraint_columns USING btree (design, "column");


--
-- Name: constraint_columns_constraint; Type: INDEX; Schema: cortex; Owner: cortex_owner
--

CREATE INDEX constraint_columns_constraint ON cortex.constraint_columns USING btree (design, "constraint");


--
-- Name: constraint_columns_to_column; Type: INDEX; Schema: cortex; Owner: cortex_owner
--

CREATE INDEX constraint_columns_to_column ON cortex.constraint_columns USING btree (design, to_column);


--
-- Name: constraints_object; Type: INDEX; Schema: cortex; Owner: cortex_owner
--

CREATE INDEX constraints_object ON cortex.constraints USING btree (design, object);


--
-- Name: constraints_to_object; Type: INDEX; Schema: cortex; Owner: cortex_owner
--

CREATE INDEX constraints_to_object ON cortex.constraints USING btree (design, to_object);


--
-- Name: dependencies_object; Type: INDEX; Schema: cortex; Owner: cortex_owner
--

CREATE INDEX dependencies_object ON cortex.dependencies USING btree (design, object);


--
-- Name: dependencies_object_uses_name_as; Type: INDEX; Schema: cortex; Owner: cortex_owner
--

CREATE UNIQUE INDEX dependencies_object_uses_name_as ON cortex.dependencies USING btree (object, uses_namespace, uses_name, uses_kind, "as") NULLS NOT DISTINCT WHERE (uses IS NULL);


--
-- Name: dependencies_uses; Type: INDEX; Schema: cortex; Owner: cortex_owner
--

CREATE INDEX dependencies_uses ON cortex.dependencies USING btree (design, uses);


--
-- Name: dependencies_uses_kind; Type: INDEX; Schema: cortex; Owner: cortex_owner
--

CREATE INDEX dependencies_uses_kind ON cortex.dependencies USING btree (uses_kind);


--
-- Name: designs_engine_engine_version; Type: INDEX; Schema: cortex; Owner: cortex_owner
--

CREATE INDEX designs_engine_engine_version ON cortex.designs USING btree (engine, engine_version);


--
-- Name: designs_engine_flavor; Type: INDEX; Schema: cortex; Owner: cortex_owner
--

CREATE INDEX designs_engine_flavor ON cortex.designs USING btree (engine, flavor);


--
-- Name: engines_plugin; Type: INDEX; Schema: cortex; Owner: cortex_owner
--

CREATE INDEX engines_plugin ON cortex.engines USING btree (plugin);


--
-- Name: index_parts_column; Type: INDEX; Schema: cortex; Owner: cortex_owner
--

CREATE INDEX index_parts_column ON cortex.index_parts USING btree (design, "column");


--
-- Name: index_parts_index; Type: INDEX; Schema: cortex; Owner: cortex_owner
--

CREATE INDEX index_parts_index ON cortex.index_parts USING btree (design, index);


--
-- Name: indexes_object; Type: INDEX; Schema: cortex; Owner: cortex_owner
--

CREATE INDEX indexes_object ON cortex.indexes USING btree (design, object);


--
-- Name: live_change_statements_change; Type: INDEX; Schema: cortex; Owner: cortex_owner
--

CREATE INDEX live_change_statements_change ON cortex.live_change_statements USING btree (design, change);


--
-- Name: live_changes_connection; Type: INDEX; Schema: cortex; Owner: cortex_owner
--

CREATE INDEX live_changes_connection ON cortex.live_changes USING btree (connection);


--
-- Name: live_changes_object; Type: INDEX; Schema: cortex; Owner: cortex_owner
--

CREATE INDEX live_changes_object ON cortex.live_changes USING btree (design, object);


--
-- Name: live_changes_turn; Type: INDEX; Schema: cortex; Owner: cortex_owner
--

CREATE INDEX live_changes_turn ON cortex.live_changes USING btree (turn);


--
-- Name: locked_versions_turn; Type: INDEX; Schema: cortex; Owner: cortex_owner
--

CREATE INDEX locked_versions_turn ON cortex.locked_versions USING btree (design, turn);


--
-- Name: object_kinds_details_plugin_details; Type: INDEX; Schema: cortex; Owner: cortex_owner
--

CREATE INDEX object_kinds_details_plugin_details ON cortex.object_kinds USING btree (details_plugin, details);


--
-- Name: object_kinds_engine_since; Type: INDEX; Schema: cortex; Owner: cortex_owner
--

CREATE INDEX object_kinds_engine_since ON cortex.object_kinds USING btree (engine, since);


--
-- Name: object_kinds_engine_until; Type: INDEX; Schema: cortex; Owner: cortex_owner
--

CREATE INDEX object_kinds_engine_until ON cortex.object_kinds USING btree (engine, until);


--
-- Name: objects_engine; Type: INDEX; Schema: cortex; Owner: cortex_owner
--

CREATE INDEX objects_engine ON cortex.objects USING btree (design, engine);


--
-- Name: objects_kind; Type: INDEX; Schema: cortex; Owner: cortex_owner
--

CREATE INDEX objects_kind ON cortex.objects USING btree (engine, kind);


--
-- Name: objects_namespace; Type: INDEX; Schema: cortex; Owner: cortex_owner
--

CREATE INDEX objects_namespace ON cortex.objects USING btree (design, namespace);


--
-- Name: objects_parent; Type: INDEX; Schema: cortex; Owner: cortex_owner
--

CREATE INDEX objects_parent ON cortex.objects USING btree (design, parent);


--
-- Name: operations_turn; Type: INDEX; Schema: cortex; Owner: cortex_owner
--

CREATE INDEX operations_turn ON cortex.operations USING btree (design, turn);


--
-- Name: operations_undoes; Type: INDEX; Schema: cortex; Owner: cortex_owner
--

CREATE INDEX operations_undoes ON cortex.operations USING btree (design, undoes);


--
-- Name: row_changes_operation; Type: INDEX; Schema: cortex; Owner: cortex_owner
--

CREATE INDEX row_changes_operation ON cortex.row_changes USING btree (design, operation);


--
-- Name: row_changes_row; Type: INDEX; Schema: cortex; Owner: cortex_owner
--

CREATE INDEX row_changes_row ON cortex.row_changes USING btree (design, row_id);


--
-- Name: turns_branch; Type: INDEX; Schema: cortex; Owner: cortex_owner
--

CREATE INDEX turns_branch ON cortex.turns USING btree (design, branch);


--
-- Name: turns_one_open; Type: INDEX; Schema: cortex; Owner: cortex_owner
--

CREATE UNIQUE INDEX turns_one_open ON cortex.turns USING btree (design) WHERE (state = 'open'::text);


--
-- Name: turns_parent; Type: INDEX; Schema: cortex; Owner: cortex_owner
--

CREATE INDEX turns_parent ON cortex.turns USING btree (design, parent);


--
-- Name: columns_compression_dictionary; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX columns_compression_dictionary ON engine_mysql.columns USING btree (design, compression_dictionary);


--
-- Name: k_account_grants_at_build; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_account_grants_at_build ON engine_mysql.k_account_grants_at USING btree (build);


--
-- Name: k_account_grants_at_harvest; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_account_grants_at_harvest ON engine_mysql.k_account_grants_at USING btree (harvest);


--
-- Name: k_account_grants_at_in_force; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE UNIQUE INDEX k_account_grants_at_in_force ON engine_mysql.k_account_grants_at USING btree (subject, build) WHERE (superseded_by IS NULL);


--
-- Name: k_account_grants_at_passage; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_account_grants_at_passage ON engine_mysql.k_account_grants_at USING btree (passage);


--
-- Name: k_account_grants_at_superseded_by; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_account_grants_at_superseded_by ON engine_mysql.k_account_grants_at USING btree (superseded_by);


--
-- Name: k_account_grants_at_written_by; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_account_grants_at_written_by ON engine_mysql.k_account_grants_at USING btree (written_by);


--
-- Name: k_accounts_at_build; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_accounts_at_build ON engine_mysql.k_accounts_at USING btree (build);


--
-- Name: k_accounts_at_harvest; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_accounts_at_harvest ON engine_mysql.k_accounts_at USING btree (harvest);


--
-- Name: k_accounts_at_in_force; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE UNIQUE INDEX k_accounts_at_in_force ON engine_mysql.k_accounts_at USING btree (subject, build) WHERE (superseded_by IS NULL);


--
-- Name: k_accounts_at_passage; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_accounts_at_passage ON engine_mysql.k_accounts_at USING btree (passage);


--
-- Name: k_accounts_at_superseded_by; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_accounts_at_superseded_by ON engine_mysql.k_accounts_at USING btree (superseded_by);


--
-- Name: k_accounts_at_written_by; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_accounts_at_written_by ON engine_mysql.k_accounts_at USING btree (written_by);


--
-- Name: k_builtin_routines_at_build; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_builtin_routines_at_build ON engine_mysql.k_builtin_routines_at USING btree (build);


--
-- Name: k_builtin_routines_at_harvest; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_builtin_routines_at_harvest ON engine_mysql.k_builtin_routines_at USING btree (harvest);


--
-- Name: k_builtin_routines_at_in_force; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE UNIQUE INDEX k_builtin_routines_at_in_force ON engine_mysql.k_builtin_routines_at USING btree (subject, build) WHERE (superseded_by IS NULL);


--
-- Name: k_builtin_routines_at_passage; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_builtin_routines_at_passage ON engine_mysql.k_builtin_routines_at USING btree (passage);


--
-- Name: k_builtin_routines_at_superseded_by; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_builtin_routines_at_superseded_by ON engine_mysql.k_builtin_routines_at USING btree (superseded_by);


--
-- Name: k_builtin_routines_at_written_by; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_builtin_routines_at_written_by ON engine_mysql.k_builtin_routines_at USING btree (written_by);


--
-- Name: k_catalog_columns_at_build; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_catalog_columns_at_build ON engine_mysql.k_catalog_columns_at USING btree (build);


--
-- Name: k_catalog_columns_at_harvest; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_catalog_columns_at_harvest ON engine_mysql.k_catalog_columns_at USING btree (harvest);


--
-- Name: k_catalog_columns_at_in_force; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE UNIQUE INDEX k_catalog_columns_at_in_force ON engine_mysql.k_catalog_columns_at USING btree (subject, build) WHERE (superseded_by IS NULL);


--
-- Name: k_catalog_columns_at_passage; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_catalog_columns_at_passage ON engine_mysql.k_catalog_columns_at USING btree (passage);


--
-- Name: k_catalog_columns_at_superseded_by; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_catalog_columns_at_superseded_by ON engine_mysql.k_catalog_columns_at USING btree (superseded_by);


--
-- Name: k_catalog_columns_at_written_by; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_catalog_columns_at_written_by ON engine_mysql.k_catalog_columns_at USING btree (written_by);


--
-- Name: k_charsets_at_build; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_charsets_at_build ON engine_mysql.k_charsets_at USING btree (build);


--
-- Name: k_charsets_at_harvest; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_charsets_at_harvest ON engine_mysql.k_charsets_at USING btree (harvest);


--
-- Name: k_charsets_at_in_force; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE UNIQUE INDEX k_charsets_at_in_force ON engine_mysql.k_charsets_at USING btree (subject, build) WHERE (superseded_by IS NULL);


--
-- Name: k_charsets_at_passage; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_charsets_at_passage ON engine_mysql.k_charsets_at USING btree (passage);


--
-- Name: k_charsets_at_superseded_by; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_charsets_at_superseded_by ON engine_mysql.k_charsets_at USING btree (superseded_by);


--
-- Name: k_charsets_at_written_by; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_charsets_at_written_by ON engine_mysql.k_charsets_at USING btree (written_by);


--
-- Name: k_collations_at_build; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_collations_at_build ON engine_mysql.k_collations_at USING btree (build);


--
-- Name: k_collations_at_harvest; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_collations_at_harvest ON engine_mysql.k_collations_at USING btree (harvest);


--
-- Name: k_collations_at_in_force; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE UNIQUE INDEX k_collations_at_in_force ON engine_mysql.k_collations_at USING btree (subject, build) WHERE (superseded_by IS NULL);


--
-- Name: k_collations_at_passage; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_collations_at_passage ON engine_mysql.k_collations_at USING btree (passage);


--
-- Name: k_collations_at_superseded_by; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_collations_at_superseded_by ON engine_mysql.k_collations_at USING btree (superseded_by);


--
-- Name: k_collations_at_written_by; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_collations_at_written_by ON engine_mysql.k_collations_at USING btree (written_by);


--
-- Name: k_components_at_build; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_components_at_build ON engine_mysql.k_components_at USING btree (build);


--
-- Name: k_components_at_harvest; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_components_at_harvest ON engine_mysql.k_components_at USING btree (harvest);


--
-- Name: k_components_at_in_force; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE UNIQUE INDEX k_components_at_in_force ON engine_mysql.k_components_at USING btree (subject, build) WHERE (superseded_by IS NULL);


--
-- Name: k_components_at_passage; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_components_at_passage ON engine_mysql.k_components_at USING btree (passage);


--
-- Name: k_components_at_superseded_by; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_components_at_superseded_by ON engine_mysql.k_components_at USING btree (superseded_by);


--
-- Name: k_components_at_written_by; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_components_at_written_by ON engine_mysql.k_components_at USING btree (written_by);


--
-- Name: k_costs_at_build; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_costs_at_build ON engine_mysql.k_costs_at USING btree (build);


--
-- Name: k_costs_at_harvest; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_costs_at_harvest ON engine_mysql.k_costs_at USING btree (harvest);


--
-- Name: k_costs_at_in_force; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE UNIQUE INDEX k_costs_at_in_force ON engine_mysql.k_costs_at USING btree (subject, build) WHERE (superseded_by IS NULL);


--
-- Name: k_costs_at_passage; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_costs_at_passage ON engine_mysql.k_costs_at USING btree (passage);


--
-- Name: k_costs_at_superseded_by; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_costs_at_superseded_by ON engine_mysql.k_costs_at USING btree (superseded_by);


--
-- Name: k_costs_at_written_by; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_costs_at_written_by ON engine_mysql.k_costs_at USING btree (written_by);


--
-- Name: k_errors_at_build; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_errors_at_build ON engine_mysql.k_errors_at USING btree (build);


--
-- Name: k_errors_at_harvest; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_errors_at_harvest ON engine_mysql.k_errors_at USING btree (harvest);


--
-- Name: k_errors_at_in_force; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE UNIQUE INDEX k_errors_at_in_force ON engine_mysql.k_errors_at USING btree (subject, build) WHERE (superseded_by IS NULL);


--
-- Name: k_errors_at_passage; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_errors_at_passage ON engine_mysql.k_errors_at USING btree (passage);


--
-- Name: k_errors_at_superseded_by; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_errors_at_superseded_by ON engine_mysql.k_errors_at USING btree (superseded_by);


--
-- Name: k_errors_at_written_by; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_errors_at_written_by ON engine_mysql.k_errors_at USING btree (written_by);


--
-- Name: k_functions_at_build; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_functions_at_build ON engine_mysql.k_functions_at USING btree (build);


--
-- Name: k_functions_at_harvest; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_functions_at_harvest ON engine_mysql.k_functions_at USING btree (harvest);


--
-- Name: k_functions_at_in_force; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE UNIQUE INDEX k_functions_at_in_force ON engine_mysql.k_functions_at USING btree (subject, build) WHERE (superseded_by IS NULL);


--
-- Name: k_functions_at_passage; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_functions_at_passage ON engine_mysql.k_functions_at USING btree (passage);


--
-- Name: k_functions_at_probe_run; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_functions_at_probe_run ON engine_mysql.k_functions_at USING btree (probe_run);


--
-- Name: k_functions_at_superseded_by; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_functions_at_superseded_by ON engine_mysql.k_functions_at USING btree (superseded_by);


--
-- Name: k_functions_at_written_by; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_functions_at_written_by ON engine_mysql.k_functions_at USING btree (written_by);


--
-- Name: k_help_topics_at_build; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_help_topics_at_build ON engine_mysql.k_help_topics_at USING btree (build);


--
-- Name: k_help_topics_at_harvest; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_help_topics_at_harvest ON engine_mysql.k_help_topics_at USING btree (harvest);


--
-- Name: k_help_topics_at_in_force; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE UNIQUE INDEX k_help_topics_at_in_force ON engine_mysql.k_help_topics_at USING btree (subject, build) WHERE (superseded_by IS NULL);


--
-- Name: k_help_topics_at_passage; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_help_topics_at_passage ON engine_mysql.k_help_topics_at USING btree (passage);


--
-- Name: k_help_topics_at_superseded_by; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_help_topics_at_superseded_by ON engine_mysql.k_help_topics_at USING btree (superseded_by);


--
-- Name: k_help_topics_at_written_by; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_help_topics_at_written_by ON engine_mysql.k_help_topics_at USING btree (written_by);


--
-- Name: k_innodb_metrics_at_build; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_innodb_metrics_at_build ON engine_mysql.k_innodb_metrics_at USING btree (build);


--
-- Name: k_innodb_metrics_at_harvest; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_innodb_metrics_at_harvest ON engine_mysql.k_innodb_metrics_at USING btree (harvest);


--
-- Name: k_innodb_metrics_at_in_force; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE UNIQUE INDEX k_innodb_metrics_at_in_force ON engine_mysql.k_innodb_metrics_at USING btree (subject, build) WHERE (superseded_by IS NULL);


--
-- Name: k_innodb_metrics_at_passage; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_innodb_metrics_at_passage ON engine_mysql.k_innodb_metrics_at USING btree (passage);


--
-- Name: k_innodb_metrics_at_superseded_by; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_innodb_metrics_at_superseded_by ON engine_mysql.k_innodb_metrics_at USING btree (superseded_by);


--
-- Name: k_innodb_metrics_at_written_by; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_innodb_metrics_at_written_by ON engine_mysql.k_innodb_metrics_at USING btree (written_by);


--
-- Name: k_keywords_at_build; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_keywords_at_build ON engine_mysql.k_keywords_at USING btree (build);


--
-- Name: k_keywords_at_harvest; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_keywords_at_harvest ON engine_mysql.k_keywords_at USING btree (harvest);


--
-- Name: k_keywords_at_in_force; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE UNIQUE INDEX k_keywords_at_in_force ON engine_mysql.k_keywords_at USING btree (subject, build) WHERE (superseded_by IS NULL);


--
-- Name: k_keywords_at_passage; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_keywords_at_passage ON engine_mysql.k_keywords_at USING btree (passage);


--
-- Name: k_keywords_at_probe_run; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_keywords_at_probe_run ON engine_mysql.k_keywords_at USING btree (probe_run);


--
-- Name: k_keywords_at_superseded_by; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_keywords_at_superseded_by ON engine_mysql.k_keywords_at USING btree (superseded_by);


--
-- Name: k_keywords_at_written_by; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_keywords_at_written_by ON engine_mysql.k_keywords_at USING btree (written_by);


--
-- Name: k_limits_at_at_limit_run; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_limits_at_at_limit_run ON engine_mysql.k_limits_at USING btree (at_limit_run);


--
-- Name: k_limits_at_build; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_limits_at_build ON engine_mysql.k_limits_at USING btree (build);


--
-- Name: k_limits_at_harvest; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_limits_at_harvest ON engine_mysql.k_limits_at USING btree (harvest);


--
-- Name: k_limits_at_in_force; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE UNIQUE INDEX k_limits_at_in_force ON engine_mysql.k_limits_at USING btree (subject, build) WHERE (superseded_by IS NULL);


--
-- Name: k_limits_at_passage; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_limits_at_passage ON engine_mysql.k_limits_at USING btree (passage);


--
-- Name: k_limits_at_past_limit_run; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_limits_at_past_limit_run ON engine_mysql.k_limits_at USING btree (past_limit_run);


--
-- Name: k_limits_at_superseded_by; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_limits_at_superseded_by ON engine_mysql.k_limits_at USING btree (superseded_by);


--
-- Name: k_limits_at_written_by; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_limits_at_written_by ON engine_mysql.k_limits_at USING btree (written_by);


--
-- Name: k_optimizer_switches_at_build; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_optimizer_switches_at_build ON engine_mysql.k_optimizer_switches_at USING btree (build);


--
-- Name: k_optimizer_switches_at_harvest; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_optimizer_switches_at_harvest ON engine_mysql.k_optimizer_switches_at USING btree (harvest);


--
-- Name: k_optimizer_switches_at_in_force; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE UNIQUE INDEX k_optimizer_switches_at_in_force ON engine_mysql.k_optimizer_switches_at USING btree (subject, build) WHERE (superseded_by IS NULL);


--
-- Name: k_optimizer_switches_at_passage; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_optimizer_switches_at_passage ON engine_mysql.k_optimizer_switches_at USING btree (passage);


--
-- Name: k_optimizer_switches_at_superseded_by; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_optimizer_switches_at_superseded_by ON engine_mysql.k_optimizer_switches_at USING btree (superseded_by);


--
-- Name: k_optimizer_switches_at_written_by; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_optimizer_switches_at_written_by ON engine_mysql.k_optimizer_switches_at USING btree (written_by);


--
-- Name: k_plugins_at_build; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_plugins_at_build ON engine_mysql.k_plugins_at USING btree (build);


--
-- Name: k_plugins_at_harvest; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_plugins_at_harvest ON engine_mysql.k_plugins_at USING btree (harvest);


--
-- Name: k_plugins_at_in_force; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE UNIQUE INDEX k_plugins_at_in_force ON engine_mysql.k_plugins_at USING btree (subject, build) WHERE (superseded_by IS NULL);


--
-- Name: k_plugins_at_passage; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_plugins_at_passage ON engine_mysql.k_plugins_at USING btree (passage);


--
-- Name: k_plugins_at_superseded_by; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_plugins_at_superseded_by ON engine_mysql.k_plugins_at USING btree (superseded_by);


--
-- Name: k_plugins_at_written_by; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_plugins_at_written_by ON engine_mysql.k_plugins_at USING btree (written_by);


--
-- Name: k_privileges_at_build; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_privileges_at_build ON engine_mysql.k_privileges_at USING btree (build);


--
-- Name: k_privileges_at_harvest; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_privileges_at_harvest ON engine_mysql.k_privileges_at USING btree (harvest);


--
-- Name: k_privileges_at_in_force; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE UNIQUE INDEX k_privileges_at_in_force ON engine_mysql.k_privileges_at USING btree (subject, build) WHERE (superseded_by IS NULL);


--
-- Name: k_privileges_at_passage; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_privileges_at_passage ON engine_mysql.k_privileges_at USING btree (passage);


--
-- Name: k_privileges_at_superseded_by; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_privileges_at_superseded_by ON engine_mysql.k_privileges_at USING btree (superseded_by);


--
-- Name: k_privileges_at_written_by; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_privileges_at_written_by ON engine_mysql.k_privileges_at USING btree (written_by);


--
-- Name: k_ps_setup_at_build; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_ps_setup_at_build ON engine_mysql.k_ps_setup_at USING btree (build);


--
-- Name: k_ps_setup_at_harvest; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_ps_setup_at_harvest ON engine_mysql.k_ps_setup_at USING btree (harvest);


--
-- Name: k_ps_setup_at_in_force; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE UNIQUE INDEX k_ps_setup_at_in_force ON engine_mysql.k_ps_setup_at USING btree (subject, build) WHERE (superseded_by IS NULL);


--
-- Name: k_ps_setup_at_passage; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_ps_setup_at_passage ON engine_mysql.k_ps_setup_at USING btree (passage);


--
-- Name: k_ps_setup_at_superseded_by; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_ps_setup_at_superseded_by ON engine_mysql.k_ps_setup_at USING btree (superseded_by);


--
-- Name: k_ps_setup_at_written_by; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_ps_setup_at_written_by ON engine_mysql.k_ps_setup_at USING btree (written_by);


--
-- Name: k_spatial_systems_at_build; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_spatial_systems_at_build ON engine_mysql.k_spatial_systems_at USING btree (build);


--
-- Name: k_spatial_systems_at_harvest; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_spatial_systems_at_harvest ON engine_mysql.k_spatial_systems_at USING btree (harvest);


--
-- Name: k_spatial_systems_at_in_force; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE UNIQUE INDEX k_spatial_systems_at_in_force ON engine_mysql.k_spatial_systems_at USING btree (subject, build) WHERE (superseded_by IS NULL);


--
-- Name: k_spatial_systems_at_passage; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_spatial_systems_at_passage ON engine_mysql.k_spatial_systems_at USING btree (passage);


--
-- Name: k_spatial_systems_at_superseded_by; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_spatial_systems_at_superseded_by ON engine_mysql.k_spatial_systems_at USING btree (superseded_by);


--
-- Name: k_spatial_systems_at_written_by; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_spatial_systems_at_written_by ON engine_mysql.k_spatial_systems_at USING btree (written_by);


--
-- Name: k_sql_mode_flags_at_build; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_sql_mode_flags_at_build ON engine_mysql.k_sql_mode_flags_at USING btree (build);


--
-- Name: k_sql_mode_flags_at_harvest; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_sql_mode_flags_at_harvest ON engine_mysql.k_sql_mode_flags_at USING btree (harvest);


--
-- Name: k_sql_mode_flags_at_in_force; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE UNIQUE INDEX k_sql_mode_flags_at_in_force ON engine_mysql.k_sql_mode_flags_at USING btree (subject, build) WHERE (superseded_by IS NULL);


--
-- Name: k_sql_mode_flags_at_passage; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_sql_mode_flags_at_passage ON engine_mysql.k_sql_mode_flags_at USING btree (passage);


--
-- Name: k_sql_mode_flags_at_probe_run; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_sql_mode_flags_at_probe_run ON engine_mysql.k_sql_mode_flags_at USING btree (probe_run);


--
-- Name: k_sql_mode_flags_at_superseded_by; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_sql_mode_flags_at_superseded_by ON engine_mysql.k_sql_mode_flags_at USING btree (superseded_by);


--
-- Name: k_sql_mode_flags_at_written_by; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_sql_mode_flags_at_written_by ON engine_mysql.k_sql_mode_flags_at USING btree (written_by);


--
-- Name: k_startup_options_at_build; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_startup_options_at_build ON engine_mysql.k_startup_options_at USING btree (build);


--
-- Name: k_startup_options_at_harvest; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_startup_options_at_harvest ON engine_mysql.k_startup_options_at USING btree (harvest);


--
-- Name: k_startup_options_at_in_force; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE UNIQUE INDEX k_startup_options_at_in_force ON engine_mysql.k_startup_options_at USING btree (subject, build) WHERE (superseded_by IS NULL);


--
-- Name: k_startup_options_at_passage; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_startup_options_at_passage ON engine_mysql.k_startup_options_at USING btree (passage);


--
-- Name: k_startup_options_at_superseded_by; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_startup_options_at_superseded_by ON engine_mysql.k_startup_options_at USING btree (superseded_by);


--
-- Name: k_startup_options_at_written_by; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_startup_options_at_written_by ON engine_mysql.k_startup_options_at USING btree (written_by);


--
-- Name: k_status_variables_at_build; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_status_variables_at_build ON engine_mysql.k_status_variables_at USING btree (build);


--
-- Name: k_status_variables_at_harvest; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_status_variables_at_harvest ON engine_mysql.k_status_variables_at USING btree (harvest);


--
-- Name: k_status_variables_at_in_force; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE UNIQUE INDEX k_status_variables_at_in_force ON engine_mysql.k_status_variables_at USING btree (subject, build) WHERE (superseded_by IS NULL);


--
-- Name: k_status_variables_at_passage; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_status_variables_at_passage ON engine_mysql.k_status_variables_at USING btree (passage);


--
-- Name: k_status_variables_at_superseded_by; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_status_variables_at_superseded_by ON engine_mysql.k_status_variables_at USING btree (superseded_by);


--
-- Name: k_status_variables_at_written_by; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_status_variables_at_written_by ON engine_mysql.k_status_variables_at USING btree (written_by);


--
-- Name: k_stopwords_at_build; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_stopwords_at_build ON engine_mysql.k_stopwords_at USING btree (build);


--
-- Name: k_stopwords_at_harvest; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_stopwords_at_harvest ON engine_mysql.k_stopwords_at USING btree (harvest);


--
-- Name: k_stopwords_at_in_force; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE UNIQUE INDEX k_stopwords_at_in_force ON engine_mysql.k_stopwords_at USING btree (subject, build) WHERE (superseded_by IS NULL);


--
-- Name: k_stopwords_at_passage; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_stopwords_at_passage ON engine_mysql.k_stopwords_at USING btree (passage);


--
-- Name: k_stopwords_at_superseded_by; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_stopwords_at_superseded_by ON engine_mysql.k_stopwords_at USING btree (superseded_by);


--
-- Name: k_stopwords_at_written_by; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_stopwords_at_written_by ON engine_mysql.k_stopwords_at USING btree (written_by);


--
-- Name: k_storage_engines_at_build; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_storage_engines_at_build ON engine_mysql.k_storage_engines_at USING btree (build);


--
-- Name: k_storage_engines_at_harvest; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_storage_engines_at_harvest ON engine_mysql.k_storage_engines_at USING btree (harvest);


--
-- Name: k_storage_engines_at_in_force; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE UNIQUE INDEX k_storage_engines_at_in_force ON engine_mysql.k_storage_engines_at USING btree (subject, build) WHERE (superseded_by IS NULL);


--
-- Name: k_storage_engines_at_passage; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_storage_engines_at_passage ON engine_mysql.k_storage_engines_at USING btree (passage);


--
-- Name: k_storage_engines_at_superseded_by; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_storage_engines_at_superseded_by ON engine_mysql.k_storage_engines_at USING btree (superseded_by);


--
-- Name: k_storage_engines_at_written_by; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_storage_engines_at_written_by ON engine_mysql.k_storage_engines_at USING btree (written_by);


--
-- Name: k_syntax_at_build; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_syntax_at_build ON engine_mysql.k_syntax_at USING btree (build);


--
-- Name: k_syntax_at_harvest; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_syntax_at_harvest ON engine_mysql.k_syntax_at USING btree (harvest);


--
-- Name: k_syntax_at_in_force; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE UNIQUE INDEX k_syntax_at_in_force ON engine_mysql.k_syntax_at USING btree (subject, build) WHERE (superseded_by IS NULL);


--
-- Name: k_syntax_at_passage; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_syntax_at_passage ON engine_mysql.k_syntax_at USING btree (passage);


--
-- Name: k_syntax_at_probe_run; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_syntax_at_probe_run ON engine_mysql.k_syntax_at USING btree (probe_run);


--
-- Name: k_syntax_at_superseded_by; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_syntax_at_superseded_by ON engine_mysql.k_syntax_at USING btree (superseded_by);


--
-- Name: k_syntax_at_written_by; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_syntax_at_written_by ON engine_mysql.k_syntax_at USING btree (written_by);


--
-- Name: k_sys_config_at_build; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_sys_config_at_build ON engine_mysql.k_sys_config_at USING btree (build);


--
-- Name: k_sys_config_at_harvest; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_sys_config_at_harvest ON engine_mysql.k_sys_config_at USING btree (harvest);


--
-- Name: k_sys_config_at_in_force; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE UNIQUE INDEX k_sys_config_at_in_force ON engine_mysql.k_sys_config_at USING btree (subject, build) WHERE (superseded_by IS NULL);


--
-- Name: k_sys_config_at_passage; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_sys_config_at_passage ON engine_mysql.k_sys_config_at USING btree (passage);


--
-- Name: k_sys_config_at_superseded_by; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_sys_config_at_superseded_by ON engine_mysql.k_sys_config_at USING btree (superseded_by);


--
-- Name: k_sys_config_at_written_by; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_sys_config_at_written_by ON engine_mysql.k_sys_config_at USING btree (written_by);


--
-- Name: k_time_zones_at_build; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_time_zones_at_build ON engine_mysql.k_time_zones_at USING btree (build);


--
-- Name: k_time_zones_at_harvest; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_time_zones_at_harvest ON engine_mysql.k_time_zones_at USING btree (harvest);


--
-- Name: k_time_zones_at_in_force; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE UNIQUE INDEX k_time_zones_at_in_force ON engine_mysql.k_time_zones_at USING btree (subject, build) WHERE (superseded_by IS NULL);


--
-- Name: k_time_zones_at_passage; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_time_zones_at_passage ON engine_mysql.k_time_zones_at USING btree (passage);


--
-- Name: k_time_zones_at_superseded_by; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_time_zones_at_superseded_by ON engine_mysql.k_time_zones_at USING btree (superseded_by);


--
-- Name: k_time_zones_at_written_by; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_time_zones_at_written_by ON engine_mysql.k_time_zones_at USING btree (written_by);


--
-- Name: k_types_at_build; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_types_at_build ON engine_mysql.k_types_at USING btree (build);


--
-- Name: k_types_at_harvest; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_types_at_harvest ON engine_mysql.k_types_at USING btree (harvest);


--
-- Name: k_types_at_in_force; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE UNIQUE INDEX k_types_at_in_force ON engine_mysql.k_types_at USING btree (subject, build) WHERE (superseded_by IS NULL);


--
-- Name: k_types_at_passage; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_types_at_passage ON engine_mysql.k_types_at USING btree (passage);


--
-- Name: k_types_at_probe_run; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_types_at_probe_run ON engine_mysql.k_types_at USING btree (probe_run);


--
-- Name: k_types_at_superseded_by; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_types_at_superseded_by ON engine_mysql.k_types_at USING btree (superseded_by);


--
-- Name: k_types_at_written_by; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_types_at_written_by ON engine_mysql.k_types_at USING btree (written_by);


--
-- Name: k_units_at_build; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_units_at_build ON engine_mysql.k_units_at USING btree (build);


--
-- Name: k_units_at_harvest; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_units_at_harvest ON engine_mysql.k_units_at USING btree (harvest);


--
-- Name: k_units_at_in_force; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE UNIQUE INDEX k_units_at_in_force ON engine_mysql.k_units_at USING btree (subject, build) WHERE (superseded_by IS NULL);


--
-- Name: k_units_at_passage; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_units_at_passage ON engine_mysql.k_units_at USING btree (passage);


--
-- Name: k_units_at_superseded_by; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_units_at_superseded_by ON engine_mysql.k_units_at USING btree (superseded_by);


--
-- Name: k_units_at_written_by; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_units_at_written_by ON engine_mysql.k_units_at USING btree (written_by);


--
-- Name: k_variables_at_build; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_variables_at_build ON engine_mysql.k_variables_at USING btree (build);


--
-- Name: k_variables_at_deprecation_run; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_variables_at_deprecation_run ON engine_mysql.k_variables_at USING btree (deprecation_run);


--
-- Name: k_variables_at_harvest; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_variables_at_harvest ON engine_mysql.k_variables_at USING btree (harvest);


--
-- Name: k_variables_at_in_force; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE UNIQUE INDEX k_variables_at_in_force ON engine_mysql.k_variables_at USING btree (subject, build) WHERE (superseded_by IS NULL);


--
-- Name: k_variables_at_passage; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_variables_at_passage ON engine_mysql.k_variables_at USING btree (passage);


--
-- Name: k_variables_at_persist_only_run; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_variables_at_persist_only_run ON engine_mysql.k_variables_at USING btree (persist_only_run);


--
-- Name: k_variables_at_set_global_run; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_variables_at_set_global_run ON engine_mysql.k_variables_at USING btree (set_global_run);


--
-- Name: k_variables_at_set_session_run; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_variables_at_set_session_run ON engine_mysql.k_variables_at USING btree (set_session_run);


--
-- Name: k_variables_at_superseded_by; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_variables_at_superseded_by ON engine_mysql.k_variables_at USING btree (superseded_by);


--
-- Name: k_variables_at_written_by; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX k_variables_at_written_by ON engine_mysql.k_variables_at USING btree (written_by);


--
-- Name: partitions_parent; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX partitions_parent ON engine_mysql.partitions USING btree (design, parent);


--
-- Name: partitions_partitioning; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX partitions_partitioning ON engine_mysql.partitions USING btree (design, partitioning);


--
-- Name: privileges_grantee; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX privileges_grantee ON engine_mysql.privileges USING btree (design, grantee);


--
-- Name: privileges_object; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX privileges_object ON engine_mysql.privileges USING btree (design, object);


--
-- Name: privileges_proxied; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX privileges_proxied ON engine_mysql.privileges USING btree (design, proxied);


--
-- Name: replication_filters_channel; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX replication_filters_channel ON engine_mysql.replication_filters USING btree (design, channel);


--
-- Name: role_grants_grantee; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX role_grants_grantee ON engine_mysql.role_grants USING btree (design, grantee);


--
-- Name: role_grants_grantee_role_name; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE UNIQUE INDEX role_grants_grantee_role_name ON engine_mysql.role_grants USING btree (grantee, role_user, role_host) WHERE (role IS NULL);


--
-- Name: role_grants_role; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX role_grants_role ON engine_mysql.role_grants USING btree (design, role);


--
-- Name: routine_parameters_routine; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE INDEX routine_parameters_routine ON engine_mysql.routine_parameters USING btree (design, routine);


--
-- Name: column_uses_column; Type: INDEX; Schema: insight; Owner: insight_owner
--

CREATE INDEX column_uses_column ON insight.column_uses USING btree (design, "column");


--
-- Name: finding_objects_finding; Type: INDEX; Schema: insight; Owner: insight_owner
--

CREATE INDEX finding_objects_finding ON insight.finding_objects USING btree (design, finding);


--
-- Name: finding_objects_object; Type: INDEX; Schema: insight; Owner: insight_owner
--

CREATE INDEX finding_objects_object ON insight.finding_objects USING btree (design, object);


--
-- Name: links_target; Type: INDEX; Schema: insight; Owner: insight_owner
--

CREATE INDEX links_target ON insight.links USING btree (design, target);


--
-- Name: routine_steps_calls; Type: INDEX; Schema: insight; Owner: insight_owner
--

CREATE INDEX routine_steps_calls ON insight.routine_steps USING btree (design, calls);


--
-- Name: routine_steps_on_table; Type: INDEX; Schema: insight; Owner: insight_owner
--

CREATE INDEX routine_steps_on_table ON insight.routine_steps USING btree (design, on_table);


--
-- Name: routine_steps_parent; Type: INDEX; Schema: insight; Owner: insight_owner
--

CREATE INDEX routine_steps_parent ON insight.routine_steps USING btree (design, parent);


--
-- Name: routine_steps_uses_index; Type: INDEX; Schema: insight; Owner: insight_owner
--

CREATE INDEX routine_steps_uses_index ON insight.routine_steps USING btree (design, uses_index);


--
-- Name: builds_engine_version; Type: INDEX; Schema: knowledge; Owner: knowledge_owner
--

CREATE INDEX builds_engine_version ON knowledge.builds USING btree (engine_version);


--
-- Name: harvests_build; Type: INDEX; Schema: knowledge; Owner: knowledge_owner
--

CREATE INDEX harvests_build ON knowledge.harvests USING btree (build);


--
-- Name: harvests_kind; Type: INDEX; Schema: knowledge; Owner: knowledge_owner
--

CREATE INDEX harvests_kind ON knowledge.harvests USING btree (kind);


--
-- Name: hops_passage; Type: INDEX; Schema: knowledge; Owner: knowledge_owner
--

CREATE INDEX hops_passage ON knowledge.hops USING btree (passage);


--
-- Name: hops_to_version; Type: INDEX; Schema: knowledge; Owner: knowledge_owner
--

CREATE INDEX hops_to_version ON knowledge.hops USING btree (to_version);


--
-- Name: probe_runs_build; Type: INDEX; Schema: knowledge; Owner: knowledge_owner
--

CREATE INDEX probe_runs_build ON knowledge.probe_runs USING btree (build);


--
-- Name: probe_runs_probe; Type: INDEX; Schema: knowledge; Owner: knowledge_owner
--

CREATE INDEX probe_runs_probe ON knowledge.probe_runs USING btree (probe);


--
-- Name: probe_runs_subject; Type: INDEX; Schema: knowledge; Owner: knowledge_owner
--

CREATE INDEX probe_runs_subject ON knowledge.probe_runs USING btree (subject, build);


--
-- Name: refreshes_one_running; Type: INDEX; Schema: knowledge; Owner: knowledge_owner
--

CREATE UNIQUE INDEX refreshes_one_running ON knowledge.refreshes USING btree ((true)) WHERE (outcome = 'running'::text);


--
-- Name: rule_crossings_leads_to; Type: INDEX; Schema: knowledge; Owner: knowledge_owner
--

CREATE INDEX rule_crossings_leads_to ON knowledge.rule_crossings USING btree (leads_to);


--
-- Name: rule_evidence_harvest; Type: INDEX; Schema: knowledge; Owner: knowledge_owner
--

CREATE INDEX rule_evidence_harvest ON knowledge.rule_evidence USING btree (harvest);


--
-- Name: rule_evidence_one; Type: INDEX; Schema: knowledge; Owner: knowledge_owner
--

CREATE UNIQUE INDEX rule_evidence_one ON knowledge.rule_evidence USING btree (rule, COALESCE(probe_run, passage, harvest));


--
-- Name: rule_evidence_passage; Type: INDEX; Schema: knowledge; Owner: knowledge_owner
--

CREATE INDEX rule_evidence_passage ON knowledge.rule_evidence USING btree (passage);


--
-- Name: rule_evidence_probe_run; Type: INDEX; Schema: knowledge; Owner: knowledge_owner
--

CREATE INDEX rule_evidence_probe_run ON knowledge.rule_evidence USING btree (probe_run);


--
-- Name: rule_fact_conditions_by_trait; Type: INDEX; Schema: knowledge; Owner: knowledge_owner
--

CREATE INDEX rule_fact_conditions_by_trait ON knowledge.rule_fact_conditions USING btree (by_trait);


--
-- Name: rule_fact_conditions_subject; Type: INDEX; Schema: knowledge; Owner: knowledge_owner
--

CREATE INDEX rule_fact_conditions_subject ON knowledge.rule_fact_conditions USING btree (subject);


--
-- Name: rule_fact_conditions_subject_kind; Type: INDEX; Schema: knowledge; Owner: knowledge_owner
--

CREATE INDEX rule_fact_conditions_subject_kind ON knowledge.rule_fact_conditions USING btree (subject_kind);


--
-- Name: rule_trait_conditions_trait; Type: INDEX; Schema: knowledge; Owner: knowledge_owner
--

CREATE INDEX rule_trait_conditions_trait ON knowledge.rule_trait_conditions USING btree (trait);


--
-- Name: rules_dimension; Type: INDEX; Schema: knowledge; Owner: knowledge_owner
--

CREATE INDEX rules_dimension ON knowledge.rules USING btree (dimension);


--
-- Name: rules_proposed_by; Type: INDEX; Schema: knowledge; Owner: knowledge_owner
--

CREATE INDEX rules_proposed_by ON knowledge.rules USING btree (proposed_by);


--
-- Name: sources_engine_version; Type: INDEX; Schema: knowledge; Owner: knowledge_owner
--

CREATE INDEX sources_engine_version ON knowledge.sources USING btree (engine_version);


--
-- Name: sources_read_by; Type: INDEX; Schema: knowledge; Owner: knowledge_owner
--

CREATE INDEX sources_read_by ON knowledge.sources USING btree (read_by);


--
-- Name: stage_runs_build; Type: INDEX; Schema: knowledge; Owner: knowledge_owner
--

CREATE INDEX stage_runs_build ON knowledge.stage_runs USING btree (build);


--
-- Name: stage_runs_refresh; Type: INDEX; Schema: knowledge; Owner: knowledge_owner
--

CREATE INDEX stage_runs_refresh ON knowledge.stage_runs USING btree (refresh);


--
-- Name: subject_categories_written_by; Type: INDEX; Schema: knowledge; Owner: knowledge_owner
--

CREATE INDEX subject_categories_written_by ON knowledge.subject_categories USING btree (written_by);


--
-- Name: subject_kinds_dimension; Type: INDEX; Schema: knowledge; Owner: knowledge_owner
--

CREATE INDEX subject_kinds_dimension ON knowledge.subject_kinds USING btree (dimension);


--
-- Name: subjects_first_seen; Type: INDEX; Schema: knowledge; Owner: knowledge_owner
--

CREATE INDEX subjects_first_seen ON knowledge.subjects USING btree (first_seen);


--
-- Name: traits_object_kind; Type: INDEX; Schema: knowledge; Owner: knowledge_owner
--

CREATE INDEX traits_object_kind ON knowledge.traits USING btree (object_kind);


--
-- Name: capture_items_state; Type: INDEX; Schema: sonar; Owner: sonar_owner
--

CREATE INDEX capture_items_state ON sonar.capture_items USING btree (capture, state);


--
-- Name: capture_rows_object; Type: INDEX; Schema: sonar; Owner: sonar_owner
--

CREATE INDEX capture_rows_object ON ONLY sonar.capture_rows USING btree (capture, namespace, object_name, part);


--
-- Name: captures_connection; Type: INDEX; Schema: sonar; Owner: sonar_owner
--

CREATE INDEX captures_connection ON sonar.captures USING btree (connection);


--
-- Name: captures_design; Type: INDEX; Schema: sonar; Owner: sonar_owner
--

CREATE INDEX captures_design ON sonar.captures USING btree (design);


--
-- Name: captures_engine_flavor; Type: INDEX; Schema: sonar; Owner: sonar_owner
--

CREATE INDEX captures_engine_flavor ON sonar.captures USING btree (engine, flavor);


--
-- Name: captures_kind; Type: INDEX; Schema: sonar; Owner: sonar_owner
--

CREATE INDEX captures_kind ON sonar.captures USING btree (kind);


--
-- Name: captures_workspace; Type: INDEX; Schema: sonar; Owner: sonar_owner
--

CREATE INDEX captures_workspace ON sonar.captures USING btree (workspace);


--
-- Name: index_activity_index; Type: INDEX; Schema: sonar; Owner: sonar_owner
--

CREATE INDEX index_activity_index ON ONLY sonar.index_activity USING btree (design, index);


--
-- Name: object_activity_object; Type: INDEX; Schema: sonar; Owner: sonar_owner
--

CREATE INDEX object_activity_object ON ONLY sonar.object_activity USING btree (design, object);


--
-- Name: object_sizes_object; Type: INDEX; Schema: sonar; Owner: sonar_owner
--

CREATE INDEX object_sizes_object ON ONLY sonar.object_sizes USING btree (design, object);


--
-- Name: population_checks_population; Type: INDEX; Schema: sonar; Owner: sonar_owner
--

CREATE INDEX population_checks_population ON ONLY sonar.population_checks USING btree (population);


--
-- Name: population_checks_result; Type: INDEX; Schema: sonar; Owner: sonar_owner
--

CREATE INDEX population_checks_result ON ONLY sonar.population_checks USING btree (capture, population, result);


--
-- Name: population_items_population; Type: INDEX; Schema: sonar; Owner: sonar_owner
--

CREATE INDEX population_items_population ON ONLY sonar.population_items USING btree (population);


--
-- Name: population_items_state; Type: INDEX; Schema: sonar; Owner: sonar_owner
--

CREATE INDEX population_items_state ON ONLY sonar.population_items USING btree (capture, population, state);


--
-- Name: populations_kind; Type: INDEX; Schema: sonar; Owner: sonar_owner
--

CREATE INDEX populations_kind ON sonar.populations USING btree (kind);


--
-- Name: populations_turn; Type: INDEX; Schema: sonar; Owner: sonar_owner
--

CREATE INDEX populations_turn ON sonar.populations USING btree (turn);


--
-- Name: populations_workspace; Type: INDEX; Schema: sonar; Owner: sonar_owner
--

CREATE INDEX populations_workspace ON sonar.populations USING btree (workspace);


--
-- Name: settings_engine; Type: INDEX; Schema: sonar; Owner: sonar_owner
--

CREATE INDEX settings_engine ON sonar.settings USING btree (engine);


--
-- Name: statement_digests_namespace; Type: INDEX; Schema: sonar; Owner: sonar_owner
--

CREATE INDEX statement_digests_namespace ON ONLY sonar.statement_digests USING btree (design, namespace);


--
-- Name: statement_digests_object; Type: INDEX; Schema: sonar; Owner: sonar_owner
--

CREATE INDEX statement_digests_object ON ONLY sonar.statement_digests USING btree (design, object);


--
-- Name: workspace_settings_capture; Type: INDEX; Schema: sonar; Owner: sonar_owner
--

CREATE INDEX workspace_settings_capture ON sonar.workspace_settings USING btree (capture);


--
-- Name: workspace_settings_connection; Type: INDEX; Schema: sonar; Owner: sonar_owner
--

CREATE INDEX workspace_settings_connection ON sonar.workspace_settings USING btree (connection);


--
-- Name: workspace_settings_setting; Type: INDEX; Schema: sonar; Owner: sonar_owner
--

CREATE INDEX workspace_settings_setting ON sonar.workspace_settings USING btree (setting, value_type);


--
-- Name: category_members_category; Type: INDEX; Schema: ui; Owner: ui_owner
--

CREATE INDEX category_members_category ON ui.category_members USING btree (design, category);


--
-- Name: connection_tests_connection; Type: INDEX; Schema: workspace; Owner: workspace_owner
--

CREATE INDEX connection_tests_connection ON workspace.connection_tests USING btree (connection, tested_at);


--
-- Name: connections_engine; Type: INDEX; Schema: workspace; Owner: workspace_owner
--

CREATE INDEX connections_engine ON workspace.connections USING btree (engine);


--
-- Name: design_connections_connection; Type: INDEX; Schema: workspace; Owner: workspace_owner
--

CREATE INDEX design_connections_connection ON workspace.design_connections USING btree (connection);


--
-- Name: designs check_design; Type: TRIGGER; Schema: cortex; Owner: cortex_owner
--

CREATE CONSTRAINT TRIGGER check_design AFTER INSERT OR UPDATE OF engine_version, flavor ON cortex.designs DEFERRABLE INITIALLY IMMEDIATE FOR EACH ROW EXECUTE FUNCTION cortex.check_design();


--
-- Name: objects check_object; Type: TRIGGER; Schema: cortex; Owner: cortex_owner
--

CREATE CONSTRAINT TRIGGER check_object AFTER INSERT OR UPDATE OF kind ON cortex.objects DEFERRABLE INITIALLY IMMEDIATE FOR EACH ROW EXECUTE FUNCTION cortex.check_object();


--
-- Name: operations check_operation; Type: TRIGGER; Schema: cortex; Owner: cortex_owner
--

CREATE TRIGGER check_operation BEFORE INSERT ON cortex.operations FOR EACH ROW EXECUTE FUNCTION cortex.check_operation();


--
-- Name: constraint_columns constraint_columns_target_matches; Type: TRIGGER; Schema: cortex; Owner: cortex_owner
--

CREATE CONSTRAINT TRIGGER constraint_columns_target_matches AFTER INSERT OR UPDATE ON cortex.constraint_columns DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION cortex.constraint_columns_target_matches();


--
-- Name: constraints constraint_columns_target_matches; Type: TRIGGER; Schema: cortex; Owner: cortex_owner
--

CREATE CONSTRAINT TRIGGER constraint_columns_target_matches AFTER INSERT OR UPDATE OF kind, to_object, to_name ON cortex.constraints DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN ((new.kind = 'foreign'::text)) EXECUTE FUNCTION cortex.constraint_columns_target_matches();


--
-- Name: columns log_row; Type: TRIGGER; Schema: cortex; Owner: cortex_owner
--

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON cortex.columns FOR EACH ROW EXECUTE FUNCTION cortex.log_row();


--
-- Name: constraint_columns log_row; Type: TRIGGER; Schema: cortex; Owner: cortex_owner
--

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON cortex.constraint_columns FOR EACH ROW EXECUTE FUNCTION cortex.log_row();


--
-- Name: constraints log_row; Type: TRIGGER; Schema: cortex; Owner: cortex_owner
--

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON cortex.constraints FOR EACH ROW EXECUTE FUNCTION cortex.log_row();


--
-- Name: dependencies log_row; Type: TRIGGER; Schema: cortex; Owner: cortex_owner
--

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON cortex.dependencies FOR EACH ROW EXECUTE FUNCTION cortex.log_row();


--
-- Name: index_parts log_row; Type: TRIGGER; Schema: cortex; Owner: cortex_owner
--

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON cortex.index_parts FOR EACH ROW EXECUTE FUNCTION cortex.log_row();


--
-- Name: indexes log_row; Type: TRIGGER; Schema: cortex; Owner: cortex_owner
--

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON cortex.indexes FOR EACH ROW EXECUTE FUNCTION cortex.log_row();


--
-- Name: instance_settings log_row; Type: TRIGGER; Schema: cortex; Owner: cortex_owner
--

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON cortex.instance_settings FOR EACH ROW EXECUTE FUNCTION cortex.log_row();


--
-- Name: namespaces log_row; Type: TRIGGER; Schema: cortex; Owner: cortex_owner
--

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON cortex.namespaces FOR EACH ROW EXECUTE FUNCTION cortex.log_row();


--
-- Name: objects log_row; Type: TRIGGER; Schema: cortex; Owner: cortex_owner
--

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON cortex.objects FOR EACH ROW EXECUTE FUNCTION cortex.log_row();


--
-- Name: designs notify_design_deleted; Type: TRIGGER; Schema: cortex; Owner: cortex_owner
--

CREATE TRIGGER notify_design_deleted AFTER DELETE ON cortex.designs FOR EACH ROW EXECUTE FUNCTION cortex.notify_design_deleted();


--
-- Name: turns notify_turn; Type: TRIGGER; Schema: cortex; Owner: cortex_owner
--

CREATE TRIGGER notify_turn BEFORE UPDATE OF state ON cortex.turns FOR EACH ROW EXECUTE FUNCTION cortex.notify_turn();


--
-- Name: columns check_flavor; Type: TRIGGER; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE CONSTRAINT TRIGGER check_flavor AFTER INSERT OR UPDATE ON engine_mysql.columns DEFERRABLE INITIALLY IMMEDIATE FOR EACH ROW EXECUTE FUNCTION engine_mysql.check_flavor();


--
-- Name: databases check_flavor; Type: TRIGGER; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE CONSTRAINT TRIGGER check_flavor AFTER INSERT OR UPDATE ON engine_mysql.databases DEFERRABLE INITIALLY IMMEDIATE FOR EACH ROW EXECUTE FUNCTION engine_mysql.check_flavor();


--
-- Name: indexes check_flavor; Type: TRIGGER; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE CONSTRAINT TRIGGER check_flavor AFTER INSERT OR UPDATE ON engine_mysql.indexes DEFERRABLE INITIALLY IMMEDIATE FOR EACH ROW EXECUTE FUNCTION engine_mysql.check_flavor();


--
-- Name: instances check_flavor; Type: TRIGGER; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE CONSTRAINT TRIGGER check_flavor AFTER INSERT OR UPDATE ON engine_mysql.instances DEFERRABLE INITIALLY IMMEDIATE FOR EACH ROW EXECUTE FUNCTION engine_mysql.check_flavor();


--
-- Name: partitionings check_flavor; Type: TRIGGER; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE CONSTRAINT TRIGGER check_flavor AFTER INSERT OR UPDATE ON engine_mysql.partitionings DEFERRABLE INITIALLY IMMEDIATE FOR EACH ROW EXECUTE FUNCTION engine_mysql.check_flavor();


--
-- Name: partitions check_flavor; Type: TRIGGER; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE CONSTRAINT TRIGGER check_flavor AFTER INSERT OR UPDATE ON engine_mysql.partitions DEFERRABLE INITIALLY IMMEDIATE FOR EACH ROW EXECUTE FUNCTION engine_mysql.check_flavor();


--
-- Name: privileges check_flavor; Type: TRIGGER; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE CONSTRAINT TRIGGER check_flavor AFTER INSERT OR UPDATE ON engine_mysql.privileges DEFERRABLE INITIALLY IMMEDIATE FOR EACH ROW EXECUTE FUNCTION engine_mysql.check_flavor();


--
-- Name: routines check_flavor; Type: TRIGGER; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE CONSTRAINT TRIGGER check_flavor AFTER INSERT OR UPDATE ON engine_mysql.routines DEFERRABLE INITIALLY IMMEDIATE FOR EACH ROW EXECUTE FUNCTION engine_mysql.check_flavor();


--
-- Name: tables check_flavor; Type: TRIGGER; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE CONSTRAINT TRIGGER check_flavor AFTER INSERT OR UPDATE ON engine_mysql.tables DEFERRABLE INITIALLY IMMEDIATE FOR EACH ROW EXECUTE FUNCTION engine_mysql.check_flavor();


--
-- Name: views check_flavor; Type: TRIGGER; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE CONSTRAINT TRIGGER check_flavor AFTER INSERT OR UPDATE ON engine_mysql.views DEFERRABLE INITIALLY IMMEDIATE FOR EACH ROW EXECUTE FUNCTION engine_mysql.check_flavor();


--
-- Name: accounts log_row; Type: TRIGGER; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON engine_mysql.accounts FOR EACH ROW EXECUTE FUNCTION cortex.log_row();


--
-- Name: columns log_row; Type: TRIGGER; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON engine_mysql.columns FOR EACH ROW EXECUTE FUNCTION cortex.log_row();


--
-- Name: components log_row; Type: TRIGGER; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON engine_mysql.components FOR EACH ROW EXECUTE FUNCTION cortex.log_row();


--
-- Name: compression_dictionaries log_row; Type: TRIGGER; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON engine_mysql.compression_dictionaries FOR EACH ROW EXECUTE FUNCTION cortex.log_row();


--
-- Name: databases log_row; Type: TRIGGER; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON engine_mysql.databases FOR EACH ROW EXECUTE FUNCTION cortex.log_row();


--
-- Name: events log_row; Type: TRIGGER; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON engine_mysql.events FOR EACH ROW EXECUTE FUNCTION cortex.log_row();


--
-- Name: group_replication_actions log_row; Type: TRIGGER; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON engine_mysql.group_replication_actions FOR EACH ROW EXECUTE FUNCTION cortex.log_row();


--
-- Name: histograms log_row; Type: TRIGGER; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON engine_mysql.histograms FOR EACH ROW EXECUTE FUNCTION cortex.log_row();


--
-- Name: index_parts log_row; Type: TRIGGER; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON engine_mysql.index_parts FOR EACH ROW EXECUTE FUNCTION cortex.log_row();


--
-- Name: indexes log_row; Type: TRIGGER; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON engine_mysql.indexes FOR EACH ROW EXECUTE FUNCTION cortex.log_row();


--
-- Name: instances log_row; Type: TRIGGER; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON engine_mysql.instances FOR EACH ROW EXECUTE FUNCTION cortex.log_row();


--
-- Name: libraries log_row; Type: TRIGGER; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON engine_mysql.libraries FOR EACH ROW EXECUTE FUNCTION cortex.log_row();


--
-- Name: loadable_functions log_row; Type: TRIGGER; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON engine_mysql.loadable_functions FOR EACH ROW EXECUTE FUNCTION cortex.log_row();


--
-- Name: partitionings log_row; Type: TRIGGER; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON engine_mysql.partitionings FOR EACH ROW EXECUTE FUNCTION cortex.log_row();


--
-- Name: partitions log_row; Type: TRIGGER; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON engine_mysql.partitions FOR EACH ROW EXECUTE FUNCTION cortex.log_row();


--
-- Name: plugins log_row; Type: TRIGGER; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON engine_mysql.plugins FOR EACH ROW EXECUTE FUNCTION cortex.log_row();


--
-- Name: privileges log_row; Type: TRIGGER; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON engine_mysql.privileges FOR EACH ROW EXECUTE FUNCTION cortex.log_row();


--
-- Name: replication_channels log_row; Type: TRIGGER; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON engine_mysql.replication_channels FOR EACH ROW EXECUTE FUNCTION cortex.log_row();


--
-- Name: replication_failover_sources log_row; Type: TRIGGER; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON engine_mysql.replication_failover_sources FOR EACH ROW EXECUTE FUNCTION cortex.log_row();


--
-- Name: replication_filters log_row; Type: TRIGGER; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON engine_mysql.replication_filters FOR EACH ROW EXECUTE FUNCTION cortex.log_row();


--
-- Name: resource_groups log_row; Type: TRIGGER; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON engine_mysql.resource_groups FOR EACH ROW EXECUTE FUNCTION cortex.log_row();


--
-- Name: role_grants log_row; Type: TRIGGER; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON engine_mysql.role_grants FOR EACH ROW EXECUTE FUNCTION cortex.log_row();


--
-- Name: routine_parameters log_row; Type: TRIGGER; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON engine_mysql.routine_parameters FOR EACH ROW EXECUTE FUNCTION cortex.log_row();


--
-- Name: routines log_row; Type: TRIGGER; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON engine_mysql.routines FOR EACH ROW EXECUTE FUNCTION cortex.log_row();


--
-- Name: servers log_row; Type: TRIGGER; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON engine_mysql.servers FOR EACH ROW EXECUTE FUNCTION cortex.log_row();


--
-- Name: spatial_reference_systems log_row; Type: TRIGGER; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON engine_mysql.spatial_reference_systems FOR EACH ROW EXECUTE FUNCTION cortex.log_row();


--
-- Name: tables log_row; Type: TRIGGER; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON engine_mysql.tables FOR EACH ROW EXECUTE FUNCTION cortex.log_row();


--
-- Name: tablespaces log_row; Type: TRIGGER; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON engine_mysql.tablespaces FOR EACH ROW EXECUTE FUNCTION cortex.log_row();


--
-- Name: triggers log_row; Type: TRIGGER; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON engine_mysql.triggers FOR EACH ROW EXECUTE FUNCTION cortex.log_row();


--
-- Name: views log_row; Type: TRIGGER; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON engine_mysql.views FOR EACH ROW EXECUTE FUNCTION cortex.log_row();


--
-- Name: categories log_row; Type: TRIGGER; Schema: ui; Owner: ui_owner
--

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON ui.categories FOR EACH ROW EXECUTE FUNCTION cortex.log_row();


--
-- Name: category_members log_row; Type: TRIGGER; Schema: ui; Owner: ui_owner
--

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON ui.category_members FOR EACH ROW EXECUTE FUNCTION cortex.log_row();


--
-- Name: branches branches_design_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.branches
    ADD CONSTRAINT branches_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: columns columns_design_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.columns
    ADD CONSTRAINT columns_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: columns columns_design_object_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.columns
    ADD CONSTRAINT columns_design_object_fkey FOREIGN KEY (design, object) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: constraint_columns constraint_columns_design_column_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.constraint_columns
    ADD CONSTRAINT constraint_columns_design_column_fkey FOREIGN KEY (design, "column") REFERENCES cortex.columns(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: constraint_columns constraint_columns_design_constraint_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.constraint_columns
    ADD CONSTRAINT constraint_columns_design_constraint_fkey FOREIGN KEY (design, "constraint") REFERENCES cortex.constraints(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: constraint_columns constraint_columns_design_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.constraint_columns
    ADD CONSTRAINT constraint_columns_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: constraint_columns constraint_columns_design_to_column_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.constraint_columns
    ADD CONSTRAINT constraint_columns_design_to_column_fkey FOREIGN KEY (design, to_column) REFERENCES cortex.columns(design, id) ON DELETE RESTRICT DEFERRABLE INITIALLY DEFERRED;


--
-- Name: constraints constraints_design_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.constraints
    ADD CONSTRAINT constraints_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: constraints constraints_design_object_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.constraints
    ADD CONSTRAINT constraints_design_object_fkey FOREIGN KEY (design, object) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: constraints constraints_design_to_object_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.constraints
    ADD CONSTRAINT constraints_design_to_object_fkey FOREIGN KEY (design, to_object) REFERENCES cortex.objects(design, id) ON DELETE RESTRICT DEFERRABLE INITIALLY DEFERRED;


--
-- Name: dependencies dependencies_design_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.dependencies
    ADD CONSTRAINT dependencies_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: dependencies dependencies_design_object_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.dependencies
    ADD CONSTRAINT dependencies_design_object_fkey FOREIGN KEY (design, object) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: dependencies dependencies_design_uses_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.dependencies
    ADD CONSTRAINT dependencies_design_uses_fkey FOREIGN KEY (design, uses) REFERENCES cortex.objects(design, id) ON DELETE RESTRICT DEFERRABLE INITIALLY DEFERRED;


--
-- Name: dependencies dependencies_uses_kind_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.dependencies
    ADD CONSTRAINT dependencies_uses_kind_fkey FOREIGN KEY (uses_kind) REFERENCES cortex.object_kinds(id);


--
-- Name: designs designs_engine_engine_version_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.designs
    ADD CONSTRAINT designs_engine_engine_version_fkey FOREIGN KEY (engine, engine_version) REFERENCES cortex.engine_versions(engine, version);


--
-- Name: designs designs_engine_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.designs
    ADD CONSTRAINT designs_engine_fkey FOREIGN KEY (engine) REFERENCES cortex.engines(id);


--
-- Name: designs designs_engine_flavor_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.designs
    ADD CONSTRAINT designs_engine_flavor_fkey FOREIGN KEY (engine, flavor) REFERENCES cortex.engine_flavors(engine, flavor);


--
-- Name: engine_flavors engine_flavors_engine_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.engine_flavors
    ADD CONSTRAINT engine_flavors_engine_fkey FOREIGN KEY (engine) REFERENCES cortex.engines(id) ON DELETE CASCADE;


--
-- Name: engine_versions engine_versions_engine_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.engine_versions
    ADD CONSTRAINT engine_versions_engine_fkey FOREIGN KEY (engine) REFERENCES cortex.engines(id) ON DELETE CASCADE;


--
-- Name: engines engines_plugin_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.engines
    ADD CONSTRAINT engines_plugin_fkey FOREIGN KEY (plugin) REFERENCES cortex.plugins(id) ON DELETE CASCADE;


--
-- Name: index_parts index_parts_design_column_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.index_parts
    ADD CONSTRAINT index_parts_design_column_fkey FOREIGN KEY (design, "column") REFERENCES cortex.columns(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: index_parts index_parts_design_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.index_parts
    ADD CONSTRAINT index_parts_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: index_parts index_parts_design_index_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.index_parts
    ADD CONSTRAINT index_parts_design_index_fkey FOREIGN KEY (design, index) REFERENCES cortex.indexes(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: indexes indexes_design_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.indexes
    ADD CONSTRAINT indexes_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: indexes indexes_design_object_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.indexes
    ADD CONSTRAINT indexes_design_object_fkey FOREIGN KEY (design, object) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: instance_settings instance_settings_design_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.instance_settings
    ADD CONSTRAINT instance_settings_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: instance_settings instance_settings_design_instance_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.instance_settings
    ADD CONSTRAINT instance_settings_design_instance_fkey FOREIGN KEY (design, instance) REFERENCES cortex.namespaces(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: live_change_statements live_change_statements_design_change_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.live_change_statements
    ADD CONSTRAINT live_change_statements_design_change_fkey FOREIGN KEY (design, change) REFERENCES cortex.live_changes(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: live_change_statements live_change_statements_design_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.live_change_statements
    ADD CONSTRAINT live_change_statements_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: live_changes live_changes_connection_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.live_changes
    ADD CONSTRAINT live_changes_connection_fkey FOREIGN KEY (connection) REFERENCES workspace.connections(id) ON DELETE RESTRICT;


--
-- Name: live_changes live_changes_design_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.live_changes
    ADD CONSTRAINT live_changes_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: live_changes live_changes_design_object_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.live_changes
    ADD CONSTRAINT live_changes_design_object_fkey FOREIGN KEY (design, object) REFERENCES cortex.objects(design, id) ON DELETE SET NULL (object) DEFERRABLE INITIALLY DEFERRED;


--
-- Name: live_changes live_changes_turn_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.live_changes
    ADD CONSTRAINT live_changes_turn_fkey FOREIGN KEY (turn) REFERENCES cortex.turns(id) DEFERRABLE INITIALLY DEFERRED;


--
-- Name: locked_versions locked_versions_design_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.locked_versions
    ADD CONSTRAINT locked_versions_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: locked_versions locked_versions_design_turn_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.locked_versions
    ADD CONSTRAINT locked_versions_design_turn_fkey FOREIGN KEY (design, turn) REFERENCES cortex.turns(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: namespaces namespaces_design_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.namespaces
    ADD CONSTRAINT namespaces_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: namespaces namespaces_design_parent_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.namespaces
    ADD CONSTRAINT namespaces_design_parent_fkey FOREIGN KEY (design, parent) REFERENCES cortex.namespaces(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: object_kinds object_kinds_details_plugin_details_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.object_kinds
    ADD CONSTRAINT object_kinds_details_plugin_details_fkey FOREIGN KEY (details_plugin, details) REFERENCES cortex.plugin_tables(plugin, name) ON DELETE RESTRICT;


--
-- Name: object_kinds object_kinds_engine_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.object_kinds
    ADD CONSTRAINT object_kinds_engine_fkey FOREIGN KEY (engine) REFERENCES cortex.engines(id) ON DELETE CASCADE;


--
-- Name: object_kinds object_kinds_engine_since_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.object_kinds
    ADD CONSTRAINT object_kinds_engine_since_fkey FOREIGN KEY (engine, since) REFERENCES cortex.engine_versions(engine, version);


--
-- Name: object_kinds object_kinds_engine_until_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.object_kinds
    ADD CONSTRAINT object_kinds_engine_until_fkey FOREIGN KEY (engine, until) REFERENCES cortex.engine_versions(engine, version);


--
-- Name: objects objects_design_engine_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.objects
    ADD CONSTRAINT objects_design_engine_fkey FOREIGN KEY (design, engine) REFERENCES cortex.designs(id, engine) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: objects objects_design_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.objects
    ADD CONSTRAINT objects_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: objects objects_design_namespace_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.objects
    ADD CONSTRAINT objects_design_namespace_fkey FOREIGN KEY (design, namespace) REFERENCES cortex.namespaces(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: objects objects_design_parent_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.objects
    ADD CONSTRAINT objects_design_parent_fkey FOREIGN KEY (design, parent) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: objects objects_engine_kind_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.objects
    ADD CONSTRAINT objects_engine_kind_fkey FOREIGN KEY (engine, kind) REFERENCES cortex.object_kinds(engine, kind);


--
-- Name: operations operations_design_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.operations
    ADD CONSTRAINT operations_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: operations operations_design_turn_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.operations
    ADD CONSTRAINT operations_design_turn_fkey FOREIGN KEY (design, turn) REFERENCES cortex.turns(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: operations operations_design_undoes_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.operations
    ADD CONSTRAINT operations_design_undoes_fkey FOREIGN KEY (design, undoes) REFERENCES cortex.turns(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: plugin_tables plugin_tables_plugin_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.plugin_tables
    ADD CONSTRAINT plugin_tables_plugin_fkey FOREIGN KEY (plugin) REFERENCES cortex.plugins(id) ON DELETE CASCADE;


--
-- Name: row_changes row_changes_design_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.row_changes
    ADD CONSTRAINT row_changes_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: row_changes row_changes_design_operation_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.row_changes
    ADD CONSTRAINT row_changes_design_operation_fkey FOREIGN KEY (design, operation) REFERENCES cortex.operations(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: turns turns_design_branch_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.turns
    ADD CONSTRAINT turns_design_branch_fkey FOREIGN KEY (design, branch) REFERENCES cortex.branches(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: turns turns_design_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.turns
    ADD CONSTRAINT turns_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: turns turns_design_parent_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.turns
    ADD CONSTRAINT turns_design_parent_fkey FOREIGN KEY (design, parent) REFERENCES cortex.turns(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: accounts accounts_design_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.accounts
    ADD CONSTRAINT accounts_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: accounts accounts_design_id_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.accounts
    ADD CONSTRAINT accounts_design_id_fkey FOREIGN KEY (design, id) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: columns columns_design_compression_dictionary_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.columns
    ADD CONSTRAINT columns_design_compression_dictionary_fkey FOREIGN KEY (design, compression_dictionary) REFERENCES cortex.objects(design, id) ON DELETE RESTRICT DEFERRABLE INITIALLY DEFERRED;


--
-- Name: columns columns_design_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.columns
    ADD CONSTRAINT columns_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: columns columns_design_id_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.columns
    ADD CONSTRAINT columns_design_id_fkey FOREIGN KEY (design, id) REFERENCES cortex.columns(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: components components_design_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.components
    ADD CONSTRAINT components_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: components components_design_id_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.components
    ADD CONSTRAINT components_design_id_fkey FOREIGN KEY (design, id) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: compression_dictionaries compression_dictionaries_design_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.compression_dictionaries
    ADD CONSTRAINT compression_dictionaries_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: compression_dictionaries compression_dictionaries_design_id_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.compression_dictionaries
    ADD CONSTRAINT compression_dictionaries_design_id_fkey FOREIGN KEY (design, id) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: connections connections_id_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.connections
    ADD CONSTRAINT connections_id_fkey FOREIGN KEY (id) REFERENCES workspace.connections(id) ON DELETE CASCADE;


--
-- Name: databases databases_design_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.databases
    ADD CONSTRAINT databases_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: databases databases_design_id_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.databases
    ADD CONSTRAINT databases_design_id_fkey FOREIGN KEY (design, id) REFERENCES cortex.namespaces(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: events events_design_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.events
    ADD CONSTRAINT events_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: events events_design_id_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.events
    ADD CONSTRAINT events_design_id_fkey FOREIGN KEY (design, id) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: group_replication_actions group_replication_actions_design_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.group_replication_actions
    ADD CONSTRAINT group_replication_actions_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: group_replication_actions group_replication_actions_design_instance_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.group_replication_actions
    ADD CONSTRAINT group_replication_actions_design_instance_fkey FOREIGN KEY (design, instance) REFERENCES engine_mysql.instances(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: histograms histograms_design_column_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.histograms
    ADD CONSTRAINT histograms_design_column_fkey FOREIGN KEY (design, "column") REFERENCES cortex.columns(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: histograms histograms_design_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.histograms
    ADD CONSTRAINT histograms_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: index_parts index_parts_design_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.index_parts
    ADD CONSTRAINT index_parts_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: index_parts index_parts_design_id_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.index_parts
    ADD CONSTRAINT index_parts_design_id_fkey FOREIGN KEY (design, id) REFERENCES cortex.index_parts(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: indexes indexes_design_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.indexes
    ADD CONSTRAINT indexes_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: indexes indexes_design_id_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.indexes
    ADD CONSTRAINT indexes_design_id_fkey FOREIGN KEY (design, id) REFERENCES cortex.indexes(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: instances instances_design_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.instances
    ADD CONSTRAINT instances_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: instances instances_design_id_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.instances
    ADD CONSTRAINT instances_design_id_fkey FOREIGN KEY (design, id) REFERENCES cortex.namespaces(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: k_account_grants_at k_account_grants_at_build_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_account_grants_at
    ADD CONSTRAINT k_account_grants_at_build_fkey FOREIGN KEY (build) REFERENCES knowledge.builds(id);


--
-- Name: k_account_grants_at k_account_grants_at_harvest_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_account_grants_at
    ADD CONSTRAINT k_account_grants_at_harvest_fkey FOREIGN KEY (harvest) REFERENCES knowledge.harvests(id);


--
-- Name: k_account_grants_at k_account_grants_at_passage_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_account_grants_at
    ADD CONSTRAINT k_account_grants_at_passage_fkey FOREIGN KEY (passage) REFERENCES knowledge.passages(id);


--
-- Name: k_account_grants_at k_account_grants_at_subject_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_account_grants_at
    ADD CONSTRAINT k_account_grants_at_subject_fkey FOREIGN KEY (subject) REFERENCES knowledge.subjects(id);


--
-- Name: k_account_grants_at k_account_grants_at_superseded_by_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_account_grants_at
    ADD CONSTRAINT k_account_grants_at_superseded_by_fkey FOREIGN KEY (superseded_by) REFERENCES engine_mysql.k_account_grants_at(id) DEFERRABLE INITIALLY DEFERRED;


--
-- Name: k_account_grants_at k_account_grants_at_written_by_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_account_grants_at
    ADD CONSTRAINT k_account_grants_at_written_by_fkey FOREIGN KEY (written_by) REFERENCES knowledge.stage_runs(id);


--
-- Name: k_accounts_at k_accounts_at_build_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_accounts_at
    ADD CONSTRAINT k_accounts_at_build_fkey FOREIGN KEY (build) REFERENCES knowledge.builds(id);


--
-- Name: k_accounts_at k_accounts_at_harvest_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_accounts_at
    ADD CONSTRAINT k_accounts_at_harvest_fkey FOREIGN KEY (harvest) REFERENCES knowledge.harvests(id);


--
-- Name: k_accounts_at k_accounts_at_passage_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_accounts_at
    ADD CONSTRAINT k_accounts_at_passage_fkey FOREIGN KEY (passage) REFERENCES knowledge.passages(id);


--
-- Name: k_accounts_at k_accounts_at_subject_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_accounts_at
    ADD CONSTRAINT k_accounts_at_subject_fkey FOREIGN KEY (subject) REFERENCES knowledge.subjects(id);


--
-- Name: k_accounts_at k_accounts_at_superseded_by_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_accounts_at
    ADD CONSTRAINT k_accounts_at_superseded_by_fkey FOREIGN KEY (superseded_by) REFERENCES engine_mysql.k_accounts_at(id) DEFERRABLE INITIALLY DEFERRED;


--
-- Name: k_accounts_at k_accounts_at_written_by_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_accounts_at
    ADD CONSTRAINT k_accounts_at_written_by_fkey FOREIGN KEY (written_by) REFERENCES knowledge.stage_runs(id);


--
-- Name: k_builtin_routines_at k_builtin_routines_at_build_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_builtin_routines_at
    ADD CONSTRAINT k_builtin_routines_at_build_fkey FOREIGN KEY (build) REFERENCES knowledge.builds(id);


--
-- Name: k_builtin_routines_at k_builtin_routines_at_harvest_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_builtin_routines_at
    ADD CONSTRAINT k_builtin_routines_at_harvest_fkey FOREIGN KEY (harvest) REFERENCES knowledge.harvests(id);


--
-- Name: k_builtin_routines_at k_builtin_routines_at_passage_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_builtin_routines_at
    ADD CONSTRAINT k_builtin_routines_at_passage_fkey FOREIGN KEY (passage) REFERENCES knowledge.passages(id);


--
-- Name: k_builtin_routines_at k_builtin_routines_at_subject_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_builtin_routines_at
    ADD CONSTRAINT k_builtin_routines_at_subject_fkey FOREIGN KEY (subject) REFERENCES knowledge.subjects(id);


--
-- Name: k_builtin_routines_at k_builtin_routines_at_superseded_by_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_builtin_routines_at
    ADD CONSTRAINT k_builtin_routines_at_superseded_by_fkey FOREIGN KEY (superseded_by) REFERENCES engine_mysql.k_builtin_routines_at(id) DEFERRABLE INITIALLY DEFERRED;


--
-- Name: k_builtin_routines_at k_builtin_routines_at_written_by_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_builtin_routines_at
    ADD CONSTRAINT k_builtin_routines_at_written_by_fkey FOREIGN KEY (written_by) REFERENCES knowledge.stage_runs(id);


--
-- Name: k_catalog_columns_at k_catalog_columns_at_build_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_catalog_columns_at
    ADD CONSTRAINT k_catalog_columns_at_build_fkey FOREIGN KEY (build) REFERENCES knowledge.builds(id);


--
-- Name: k_catalog_columns_at k_catalog_columns_at_harvest_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_catalog_columns_at
    ADD CONSTRAINT k_catalog_columns_at_harvest_fkey FOREIGN KEY (harvest) REFERENCES knowledge.harvests(id);


--
-- Name: k_catalog_columns_at k_catalog_columns_at_passage_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_catalog_columns_at
    ADD CONSTRAINT k_catalog_columns_at_passage_fkey FOREIGN KEY (passage) REFERENCES knowledge.passages(id);


--
-- Name: k_catalog_columns_at k_catalog_columns_at_subject_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_catalog_columns_at
    ADD CONSTRAINT k_catalog_columns_at_subject_fkey FOREIGN KEY (subject) REFERENCES knowledge.subjects(id);


--
-- Name: k_catalog_columns_at k_catalog_columns_at_superseded_by_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_catalog_columns_at
    ADD CONSTRAINT k_catalog_columns_at_superseded_by_fkey FOREIGN KEY (superseded_by) REFERENCES engine_mysql.k_catalog_columns_at(id) DEFERRABLE INITIALLY DEFERRED;


--
-- Name: k_catalog_columns_at k_catalog_columns_at_written_by_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_catalog_columns_at
    ADD CONSTRAINT k_catalog_columns_at_written_by_fkey FOREIGN KEY (written_by) REFERENCES knowledge.stage_runs(id);


--
-- Name: k_charsets_at k_charsets_at_build_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_charsets_at
    ADD CONSTRAINT k_charsets_at_build_fkey FOREIGN KEY (build) REFERENCES knowledge.builds(id);


--
-- Name: k_charsets_at k_charsets_at_harvest_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_charsets_at
    ADD CONSTRAINT k_charsets_at_harvest_fkey FOREIGN KEY (harvest) REFERENCES knowledge.harvests(id);


--
-- Name: k_charsets_at k_charsets_at_passage_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_charsets_at
    ADD CONSTRAINT k_charsets_at_passage_fkey FOREIGN KEY (passage) REFERENCES knowledge.passages(id);


--
-- Name: k_charsets_at k_charsets_at_subject_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_charsets_at
    ADD CONSTRAINT k_charsets_at_subject_fkey FOREIGN KEY (subject) REFERENCES knowledge.subjects(id);


--
-- Name: k_charsets_at k_charsets_at_superseded_by_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_charsets_at
    ADD CONSTRAINT k_charsets_at_superseded_by_fkey FOREIGN KEY (superseded_by) REFERENCES engine_mysql.k_charsets_at(id) DEFERRABLE INITIALLY DEFERRED;


--
-- Name: k_charsets_at k_charsets_at_written_by_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_charsets_at
    ADD CONSTRAINT k_charsets_at_written_by_fkey FOREIGN KEY (written_by) REFERENCES knowledge.stage_runs(id);


--
-- Name: k_collations_at k_collations_at_build_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_collations_at
    ADD CONSTRAINT k_collations_at_build_fkey FOREIGN KEY (build) REFERENCES knowledge.builds(id);


--
-- Name: k_collations_at k_collations_at_harvest_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_collations_at
    ADD CONSTRAINT k_collations_at_harvest_fkey FOREIGN KEY (harvest) REFERENCES knowledge.harvests(id);


--
-- Name: k_collations_at k_collations_at_passage_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_collations_at
    ADD CONSTRAINT k_collations_at_passage_fkey FOREIGN KEY (passage) REFERENCES knowledge.passages(id);


--
-- Name: k_collations_at k_collations_at_subject_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_collations_at
    ADD CONSTRAINT k_collations_at_subject_fkey FOREIGN KEY (subject) REFERENCES knowledge.subjects(id);


--
-- Name: k_collations_at k_collations_at_superseded_by_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_collations_at
    ADD CONSTRAINT k_collations_at_superseded_by_fkey FOREIGN KEY (superseded_by) REFERENCES engine_mysql.k_collations_at(id) DEFERRABLE INITIALLY DEFERRED;


--
-- Name: k_collations_at k_collations_at_written_by_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_collations_at
    ADD CONSTRAINT k_collations_at_written_by_fkey FOREIGN KEY (written_by) REFERENCES knowledge.stage_runs(id);


--
-- Name: k_components_at k_components_at_build_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_components_at
    ADD CONSTRAINT k_components_at_build_fkey FOREIGN KEY (build) REFERENCES knowledge.builds(id);


--
-- Name: k_components_at k_components_at_harvest_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_components_at
    ADD CONSTRAINT k_components_at_harvest_fkey FOREIGN KEY (harvest) REFERENCES knowledge.harvests(id);


--
-- Name: k_components_at k_components_at_passage_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_components_at
    ADD CONSTRAINT k_components_at_passage_fkey FOREIGN KEY (passage) REFERENCES knowledge.passages(id);


--
-- Name: k_components_at k_components_at_subject_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_components_at
    ADD CONSTRAINT k_components_at_subject_fkey FOREIGN KEY (subject) REFERENCES knowledge.subjects(id);


--
-- Name: k_components_at k_components_at_superseded_by_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_components_at
    ADD CONSTRAINT k_components_at_superseded_by_fkey FOREIGN KEY (superseded_by) REFERENCES engine_mysql.k_components_at(id) DEFERRABLE INITIALLY DEFERRED;


--
-- Name: k_components_at k_components_at_written_by_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_components_at
    ADD CONSTRAINT k_components_at_written_by_fkey FOREIGN KEY (written_by) REFERENCES knowledge.stage_runs(id);


--
-- Name: k_costs_at k_costs_at_build_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_costs_at
    ADD CONSTRAINT k_costs_at_build_fkey FOREIGN KEY (build) REFERENCES knowledge.builds(id);


--
-- Name: k_costs_at k_costs_at_harvest_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_costs_at
    ADD CONSTRAINT k_costs_at_harvest_fkey FOREIGN KEY (harvest) REFERENCES knowledge.harvests(id);


--
-- Name: k_costs_at k_costs_at_passage_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_costs_at
    ADD CONSTRAINT k_costs_at_passage_fkey FOREIGN KEY (passage) REFERENCES knowledge.passages(id);


--
-- Name: k_costs_at k_costs_at_subject_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_costs_at
    ADD CONSTRAINT k_costs_at_subject_fkey FOREIGN KEY (subject) REFERENCES knowledge.subjects(id);


--
-- Name: k_costs_at k_costs_at_superseded_by_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_costs_at
    ADD CONSTRAINT k_costs_at_superseded_by_fkey FOREIGN KEY (superseded_by) REFERENCES engine_mysql.k_costs_at(id) DEFERRABLE INITIALLY DEFERRED;


--
-- Name: k_costs_at k_costs_at_written_by_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_costs_at
    ADD CONSTRAINT k_costs_at_written_by_fkey FOREIGN KEY (written_by) REFERENCES knowledge.stage_runs(id);


--
-- Name: k_errors_at k_errors_at_build_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_errors_at
    ADD CONSTRAINT k_errors_at_build_fkey FOREIGN KEY (build) REFERENCES knowledge.builds(id);


--
-- Name: k_errors_at k_errors_at_harvest_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_errors_at
    ADD CONSTRAINT k_errors_at_harvest_fkey FOREIGN KEY (harvest) REFERENCES knowledge.harvests(id);


--
-- Name: k_errors_at k_errors_at_passage_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_errors_at
    ADD CONSTRAINT k_errors_at_passage_fkey FOREIGN KEY (passage) REFERENCES knowledge.passages(id);


--
-- Name: k_errors_at k_errors_at_subject_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_errors_at
    ADD CONSTRAINT k_errors_at_subject_fkey FOREIGN KEY (subject) REFERENCES knowledge.subjects(id);


--
-- Name: k_errors_at k_errors_at_superseded_by_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_errors_at
    ADD CONSTRAINT k_errors_at_superseded_by_fkey FOREIGN KEY (superseded_by) REFERENCES engine_mysql.k_errors_at(id) DEFERRABLE INITIALLY DEFERRED;


--
-- Name: k_errors_at k_errors_at_written_by_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_errors_at
    ADD CONSTRAINT k_errors_at_written_by_fkey FOREIGN KEY (written_by) REFERENCES knowledge.stage_runs(id);


--
-- Name: k_functions_at k_functions_at_build_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_functions_at
    ADD CONSTRAINT k_functions_at_build_fkey FOREIGN KEY (build) REFERENCES knowledge.builds(id);


--
-- Name: k_functions_at k_functions_at_harvest_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_functions_at
    ADD CONSTRAINT k_functions_at_harvest_fkey FOREIGN KEY (harvest) REFERENCES knowledge.harvests(id);


--
-- Name: k_functions_at k_functions_at_passage_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_functions_at
    ADD CONSTRAINT k_functions_at_passage_fkey FOREIGN KEY (passage) REFERENCES knowledge.passages(id);


--
-- Name: k_functions_at k_functions_at_probe_run_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_functions_at
    ADD CONSTRAINT k_functions_at_probe_run_fkey FOREIGN KEY (probe_run) REFERENCES knowledge.probe_runs(id);


--
-- Name: k_functions_at k_functions_at_subject_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_functions_at
    ADD CONSTRAINT k_functions_at_subject_fkey FOREIGN KEY (subject) REFERENCES knowledge.subjects(id);


--
-- Name: k_functions_at k_functions_at_superseded_by_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_functions_at
    ADD CONSTRAINT k_functions_at_superseded_by_fkey FOREIGN KEY (superseded_by) REFERENCES engine_mysql.k_functions_at(id) DEFERRABLE INITIALLY DEFERRED;


--
-- Name: k_functions_at k_functions_at_written_by_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_functions_at
    ADD CONSTRAINT k_functions_at_written_by_fkey FOREIGN KEY (written_by) REFERENCES knowledge.stage_runs(id);


--
-- Name: k_help_topics_at k_help_topics_at_build_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_help_topics_at
    ADD CONSTRAINT k_help_topics_at_build_fkey FOREIGN KEY (build) REFERENCES knowledge.builds(id);


--
-- Name: k_help_topics_at k_help_topics_at_harvest_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_help_topics_at
    ADD CONSTRAINT k_help_topics_at_harvest_fkey FOREIGN KEY (harvest) REFERENCES knowledge.harvests(id);


--
-- Name: k_help_topics_at k_help_topics_at_passage_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_help_topics_at
    ADD CONSTRAINT k_help_topics_at_passage_fkey FOREIGN KEY (passage) REFERENCES knowledge.passages(id);


--
-- Name: k_help_topics_at k_help_topics_at_subject_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_help_topics_at
    ADD CONSTRAINT k_help_topics_at_subject_fkey FOREIGN KEY (subject) REFERENCES knowledge.subjects(id);


--
-- Name: k_help_topics_at k_help_topics_at_superseded_by_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_help_topics_at
    ADD CONSTRAINT k_help_topics_at_superseded_by_fkey FOREIGN KEY (superseded_by) REFERENCES engine_mysql.k_help_topics_at(id) DEFERRABLE INITIALLY DEFERRED;


--
-- Name: k_help_topics_at k_help_topics_at_written_by_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_help_topics_at
    ADD CONSTRAINT k_help_topics_at_written_by_fkey FOREIGN KEY (written_by) REFERENCES knowledge.stage_runs(id);


--
-- Name: k_innodb_metrics_at k_innodb_metrics_at_build_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_innodb_metrics_at
    ADD CONSTRAINT k_innodb_metrics_at_build_fkey FOREIGN KEY (build) REFERENCES knowledge.builds(id);


--
-- Name: k_innodb_metrics_at k_innodb_metrics_at_harvest_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_innodb_metrics_at
    ADD CONSTRAINT k_innodb_metrics_at_harvest_fkey FOREIGN KEY (harvest) REFERENCES knowledge.harvests(id);


--
-- Name: k_innodb_metrics_at k_innodb_metrics_at_passage_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_innodb_metrics_at
    ADD CONSTRAINT k_innodb_metrics_at_passage_fkey FOREIGN KEY (passage) REFERENCES knowledge.passages(id);


--
-- Name: k_innodb_metrics_at k_innodb_metrics_at_subject_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_innodb_metrics_at
    ADD CONSTRAINT k_innodb_metrics_at_subject_fkey FOREIGN KEY (subject) REFERENCES knowledge.subjects(id);


--
-- Name: k_innodb_metrics_at k_innodb_metrics_at_superseded_by_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_innodb_metrics_at
    ADD CONSTRAINT k_innodb_metrics_at_superseded_by_fkey FOREIGN KEY (superseded_by) REFERENCES engine_mysql.k_innodb_metrics_at(id) DEFERRABLE INITIALLY DEFERRED;


--
-- Name: k_innodb_metrics_at k_innodb_metrics_at_written_by_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_innodb_metrics_at
    ADD CONSTRAINT k_innodb_metrics_at_written_by_fkey FOREIGN KEY (written_by) REFERENCES knowledge.stage_runs(id);


--
-- Name: k_keywords_at k_keywords_at_build_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_keywords_at
    ADD CONSTRAINT k_keywords_at_build_fkey FOREIGN KEY (build) REFERENCES knowledge.builds(id);


--
-- Name: k_keywords_at k_keywords_at_harvest_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_keywords_at
    ADD CONSTRAINT k_keywords_at_harvest_fkey FOREIGN KEY (harvest) REFERENCES knowledge.harvests(id);


--
-- Name: k_keywords_at k_keywords_at_passage_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_keywords_at
    ADD CONSTRAINT k_keywords_at_passage_fkey FOREIGN KEY (passage) REFERENCES knowledge.passages(id);


--
-- Name: k_keywords_at k_keywords_at_probe_run_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_keywords_at
    ADD CONSTRAINT k_keywords_at_probe_run_fkey FOREIGN KEY (probe_run) REFERENCES knowledge.probe_runs(id);


--
-- Name: k_keywords_at k_keywords_at_subject_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_keywords_at
    ADD CONSTRAINT k_keywords_at_subject_fkey FOREIGN KEY (subject) REFERENCES knowledge.subjects(id);


--
-- Name: k_keywords_at k_keywords_at_superseded_by_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_keywords_at
    ADD CONSTRAINT k_keywords_at_superseded_by_fkey FOREIGN KEY (superseded_by) REFERENCES engine_mysql.k_keywords_at(id) DEFERRABLE INITIALLY DEFERRED;


--
-- Name: k_keywords_at k_keywords_at_written_by_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_keywords_at
    ADD CONSTRAINT k_keywords_at_written_by_fkey FOREIGN KEY (written_by) REFERENCES knowledge.stage_runs(id);


--
-- Name: k_limits_at k_limits_at_at_limit_run_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_limits_at
    ADD CONSTRAINT k_limits_at_at_limit_run_fkey FOREIGN KEY (at_limit_run) REFERENCES knowledge.probe_runs(id);


--
-- Name: k_limits_at k_limits_at_build_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_limits_at
    ADD CONSTRAINT k_limits_at_build_fkey FOREIGN KEY (build) REFERENCES knowledge.builds(id);


--
-- Name: k_limits_at k_limits_at_harvest_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_limits_at
    ADD CONSTRAINT k_limits_at_harvest_fkey FOREIGN KEY (harvest) REFERENCES knowledge.harvests(id);


--
-- Name: k_limits_at k_limits_at_passage_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_limits_at
    ADD CONSTRAINT k_limits_at_passage_fkey FOREIGN KEY (passage) REFERENCES knowledge.passages(id);


--
-- Name: k_limits_at k_limits_at_past_limit_run_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_limits_at
    ADD CONSTRAINT k_limits_at_past_limit_run_fkey FOREIGN KEY (past_limit_run) REFERENCES knowledge.probe_runs(id);


--
-- Name: k_limits_at k_limits_at_subject_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_limits_at
    ADD CONSTRAINT k_limits_at_subject_fkey FOREIGN KEY (subject) REFERENCES knowledge.subjects(id);


--
-- Name: k_limits_at k_limits_at_superseded_by_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_limits_at
    ADD CONSTRAINT k_limits_at_superseded_by_fkey FOREIGN KEY (superseded_by) REFERENCES engine_mysql.k_limits_at(id) DEFERRABLE INITIALLY DEFERRED;


--
-- Name: k_limits_at k_limits_at_written_by_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_limits_at
    ADD CONSTRAINT k_limits_at_written_by_fkey FOREIGN KEY (written_by) REFERENCES knowledge.stage_runs(id);


--
-- Name: k_optimizer_switches_at k_optimizer_switches_at_build_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_optimizer_switches_at
    ADD CONSTRAINT k_optimizer_switches_at_build_fkey FOREIGN KEY (build) REFERENCES knowledge.builds(id);


--
-- Name: k_optimizer_switches_at k_optimizer_switches_at_harvest_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_optimizer_switches_at
    ADD CONSTRAINT k_optimizer_switches_at_harvest_fkey FOREIGN KEY (harvest) REFERENCES knowledge.harvests(id);


--
-- Name: k_optimizer_switches_at k_optimizer_switches_at_passage_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_optimizer_switches_at
    ADD CONSTRAINT k_optimizer_switches_at_passage_fkey FOREIGN KEY (passage) REFERENCES knowledge.passages(id);


--
-- Name: k_optimizer_switches_at k_optimizer_switches_at_subject_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_optimizer_switches_at
    ADD CONSTRAINT k_optimizer_switches_at_subject_fkey FOREIGN KEY (subject) REFERENCES knowledge.subjects(id);


--
-- Name: k_optimizer_switches_at k_optimizer_switches_at_superseded_by_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_optimizer_switches_at
    ADD CONSTRAINT k_optimizer_switches_at_superseded_by_fkey FOREIGN KEY (superseded_by) REFERENCES engine_mysql.k_optimizer_switches_at(id) DEFERRABLE INITIALLY DEFERRED;


--
-- Name: k_optimizer_switches_at k_optimizer_switches_at_written_by_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_optimizer_switches_at
    ADD CONSTRAINT k_optimizer_switches_at_written_by_fkey FOREIGN KEY (written_by) REFERENCES knowledge.stage_runs(id);


--
-- Name: k_plugins_at k_plugins_at_build_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_plugins_at
    ADD CONSTRAINT k_plugins_at_build_fkey FOREIGN KEY (build) REFERENCES knowledge.builds(id);


--
-- Name: k_plugins_at k_plugins_at_harvest_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_plugins_at
    ADD CONSTRAINT k_plugins_at_harvest_fkey FOREIGN KEY (harvest) REFERENCES knowledge.harvests(id);


--
-- Name: k_plugins_at k_plugins_at_passage_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_plugins_at
    ADD CONSTRAINT k_plugins_at_passage_fkey FOREIGN KEY (passage) REFERENCES knowledge.passages(id);


--
-- Name: k_plugins_at k_plugins_at_subject_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_plugins_at
    ADD CONSTRAINT k_plugins_at_subject_fkey FOREIGN KEY (subject) REFERENCES knowledge.subjects(id);


--
-- Name: k_plugins_at k_plugins_at_superseded_by_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_plugins_at
    ADD CONSTRAINT k_plugins_at_superseded_by_fkey FOREIGN KEY (superseded_by) REFERENCES engine_mysql.k_plugins_at(id) DEFERRABLE INITIALLY DEFERRED;


--
-- Name: k_plugins_at k_plugins_at_written_by_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_plugins_at
    ADD CONSTRAINT k_plugins_at_written_by_fkey FOREIGN KEY (written_by) REFERENCES knowledge.stage_runs(id);


--
-- Name: k_privileges_at k_privileges_at_build_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_privileges_at
    ADD CONSTRAINT k_privileges_at_build_fkey FOREIGN KEY (build) REFERENCES knowledge.builds(id);


--
-- Name: k_privileges_at k_privileges_at_harvest_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_privileges_at
    ADD CONSTRAINT k_privileges_at_harvest_fkey FOREIGN KEY (harvest) REFERENCES knowledge.harvests(id);


--
-- Name: k_privileges_at k_privileges_at_passage_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_privileges_at
    ADD CONSTRAINT k_privileges_at_passage_fkey FOREIGN KEY (passage) REFERENCES knowledge.passages(id);


--
-- Name: k_privileges_at k_privileges_at_subject_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_privileges_at
    ADD CONSTRAINT k_privileges_at_subject_fkey FOREIGN KEY (subject) REFERENCES knowledge.subjects(id);


--
-- Name: k_privileges_at k_privileges_at_superseded_by_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_privileges_at
    ADD CONSTRAINT k_privileges_at_superseded_by_fkey FOREIGN KEY (superseded_by) REFERENCES engine_mysql.k_privileges_at(id) DEFERRABLE INITIALLY DEFERRED;


--
-- Name: k_privileges_at k_privileges_at_written_by_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_privileges_at
    ADD CONSTRAINT k_privileges_at_written_by_fkey FOREIGN KEY (written_by) REFERENCES knowledge.stage_runs(id);


--
-- Name: k_ps_setup_at k_ps_setup_at_build_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_ps_setup_at
    ADD CONSTRAINT k_ps_setup_at_build_fkey FOREIGN KEY (build) REFERENCES knowledge.builds(id);


--
-- Name: k_ps_setup_at k_ps_setup_at_harvest_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_ps_setup_at
    ADD CONSTRAINT k_ps_setup_at_harvest_fkey FOREIGN KEY (harvest) REFERENCES knowledge.harvests(id);


--
-- Name: k_ps_setup_at k_ps_setup_at_passage_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_ps_setup_at
    ADD CONSTRAINT k_ps_setup_at_passage_fkey FOREIGN KEY (passage) REFERENCES knowledge.passages(id);


--
-- Name: k_ps_setup_at k_ps_setup_at_subject_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_ps_setup_at
    ADD CONSTRAINT k_ps_setup_at_subject_fkey FOREIGN KEY (subject) REFERENCES knowledge.subjects(id);


--
-- Name: k_ps_setup_at k_ps_setup_at_superseded_by_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_ps_setup_at
    ADD CONSTRAINT k_ps_setup_at_superseded_by_fkey FOREIGN KEY (superseded_by) REFERENCES engine_mysql.k_ps_setup_at(id) DEFERRABLE INITIALLY DEFERRED;


--
-- Name: k_ps_setup_at k_ps_setup_at_written_by_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_ps_setup_at
    ADD CONSTRAINT k_ps_setup_at_written_by_fkey FOREIGN KEY (written_by) REFERENCES knowledge.stage_runs(id);


--
-- Name: k_spatial_systems_at k_spatial_systems_at_build_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_spatial_systems_at
    ADD CONSTRAINT k_spatial_systems_at_build_fkey FOREIGN KEY (build) REFERENCES knowledge.builds(id);


--
-- Name: k_spatial_systems_at k_spatial_systems_at_harvest_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_spatial_systems_at
    ADD CONSTRAINT k_spatial_systems_at_harvest_fkey FOREIGN KEY (harvest) REFERENCES knowledge.harvests(id);


--
-- Name: k_spatial_systems_at k_spatial_systems_at_passage_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_spatial_systems_at
    ADD CONSTRAINT k_spatial_systems_at_passage_fkey FOREIGN KEY (passage) REFERENCES knowledge.passages(id);


--
-- Name: k_spatial_systems_at k_spatial_systems_at_subject_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_spatial_systems_at
    ADD CONSTRAINT k_spatial_systems_at_subject_fkey FOREIGN KEY (subject) REFERENCES knowledge.subjects(id);


--
-- Name: k_spatial_systems_at k_spatial_systems_at_superseded_by_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_spatial_systems_at
    ADD CONSTRAINT k_spatial_systems_at_superseded_by_fkey FOREIGN KEY (superseded_by) REFERENCES engine_mysql.k_spatial_systems_at(id) DEFERRABLE INITIALLY DEFERRED;


--
-- Name: k_spatial_systems_at k_spatial_systems_at_written_by_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_spatial_systems_at
    ADD CONSTRAINT k_spatial_systems_at_written_by_fkey FOREIGN KEY (written_by) REFERENCES knowledge.stage_runs(id);


--
-- Name: k_sql_mode_flags_at k_sql_mode_flags_at_build_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_sql_mode_flags_at
    ADD CONSTRAINT k_sql_mode_flags_at_build_fkey FOREIGN KEY (build) REFERENCES knowledge.builds(id);


--
-- Name: k_sql_mode_flags_at k_sql_mode_flags_at_harvest_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_sql_mode_flags_at
    ADD CONSTRAINT k_sql_mode_flags_at_harvest_fkey FOREIGN KEY (harvest) REFERENCES knowledge.harvests(id);


--
-- Name: k_sql_mode_flags_at k_sql_mode_flags_at_passage_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_sql_mode_flags_at
    ADD CONSTRAINT k_sql_mode_flags_at_passage_fkey FOREIGN KEY (passage) REFERENCES knowledge.passages(id);


--
-- Name: k_sql_mode_flags_at k_sql_mode_flags_at_probe_run_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_sql_mode_flags_at
    ADD CONSTRAINT k_sql_mode_flags_at_probe_run_fkey FOREIGN KEY (probe_run) REFERENCES knowledge.probe_runs(id);


--
-- Name: k_sql_mode_flags_at k_sql_mode_flags_at_subject_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_sql_mode_flags_at
    ADD CONSTRAINT k_sql_mode_flags_at_subject_fkey FOREIGN KEY (subject) REFERENCES knowledge.subjects(id);


--
-- Name: k_sql_mode_flags_at k_sql_mode_flags_at_superseded_by_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_sql_mode_flags_at
    ADD CONSTRAINT k_sql_mode_flags_at_superseded_by_fkey FOREIGN KEY (superseded_by) REFERENCES engine_mysql.k_sql_mode_flags_at(id) DEFERRABLE INITIALLY DEFERRED;


--
-- Name: k_sql_mode_flags_at k_sql_mode_flags_at_written_by_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_sql_mode_flags_at
    ADD CONSTRAINT k_sql_mode_flags_at_written_by_fkey FOREIGN KEY (written_by) REFERENCES knowledge.stage_runs(id);


--
-- Name: k_startup_options_at k_startup_options_at_build_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_startup_options_at
    ADD CONSTRAINT k_startup_options_at_build_fkey FOREIGN KEY (build) REFERENCES knowledge.builds(id);


--
-- Name: k_startup_options_at k_startup_options_at_harvest_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_startup_options_at
    ADD CONSTRAINT k_startup_options_at_harvest_fkey FOREIGN KEY (harvest) REFERENCES knowledge.harvests(id);


--
-- Name: k_startup_options_at k_startup_options_at_passage_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_startup_options_at
    ADD CONSTRAINT k_startup_options_at_passage_fkey FOREIGN KEY (passage) REFERENCES knowledge.passages(id);


--
-- Name: k_startup_options_at k_startup_options_at_subject_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_startup_options_at
    ADD CONSTRAINT k_startup_options_at_subject_fkey FOREIGN KEY (subject) REFERENCES knowledge.subjects(id);


--
-- Name: k_startup_options_at k_startup_options_at_superseded_by_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_startup_options_at
    ADD CONSTRAINT k_startup_options_at_superseded_by_fkey FOREIGN KEY (superseded_by) REFERENCES engine_mysql.k_startup_options_at(id) DEFERRABLE INITIALLY DEFERRED;


--
-- Name: k_startup_options_at k_startup_options_at_written_by_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_startup_options_at
    ADD CONSTRAINT k_startup_options_at_written_by_fkey FOREIGN KEY (written_by) REFERENCES knowledge.stage_runs(id);


--
-- Name: k_status_variables_at k_status_variables_at_build_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_status_variables_at
    ADD CONSTRAINT k_status_variables_at_build_fkey FOREIGN KEY (build) REFERENCES knowledge.builds(id);


--
-- Name: k_status_variables_at k_status_variables_at_harvest_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_status_variables_at
    ADD CONSTRAINT k_status_variables_at_harvest_fkey FOREIGN KEY (harvest) REFERENCES knowledge.harvests(id);


--
-- Name: k_status_variables_at k_status_variables_at_passage_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_status_variables_at
    ADD CONSTRAINT k_status_variables_at_passage_fkey FOREIGN KEY (passage) REFERENCES knowledge.passages(id);


--
-- Name: k_status_variables_at k_status_variables_at_subject_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_status_variables_at
    ADD CONSTRAINT k_status_variables_at_subject_fkey FOREIGN KEY (subject) REFERENCES knowledge.subjects(id);


--
-- Name: k_status_variables_at k_status_variables_at_superseded_by_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_status_variables_at
    ADD CONSTRAINT k_status_variables_at_superseded_by_fkey FOREIGN KEY (superseded_by) REFERENCES engine_mysql.k_status_variables_at(id) DEFERRABLE INITIALLY DEFERRED;


--
-- Name: k_status_variables_at k_status_variables_at_written_by_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_status_variables_at
    ADD CONSTRAINT k_status_variables_at_written_by_fkey FOREIGN KEY (written_by) REFERENCES knowledge.stage_runs(id);


--
-- Name: k_stopwords_at k_stopwords_at_build_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_stopwords_at
    ADD CONSTRAINT k_stopwords_at_build_fkey FOREIGN KEY (build) REFERENCES knowledge.builds(id);


--
-- Name: k_stopwords_at k_stopwords_at_harvest_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_stopwords_at
    ADD CONSTRAINT k_stopwords_at_harvest_fkey FOREIGN KEY (harvest) REFERENCES knowledge.harvests(id);


--
-- Name: k_stopwords_at k_stopwords_at_passage_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_stopwords_at
    ADD CONSTRAINT k_stopwords_at_passage_fkey FOREIGN KEY (passage) REFERENCES knowledge.passages(id);


--
-- Name: k_stopwords_at k_stopwords_at_subject_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_stopwords_at
    ADD CONSTRAINT k_stopwords_at_subject_fkey FOREIGN KEY (subject) REFERENCES knowledge.subjects(id);


--
-- Name: k_stopwords_at k_stopwords_at_superseded_by_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_stopwords_at
    ADD CONSTRAINT k_stopwords_at_superseded_by_fkey FOREIGN KEY (superseded_by) REFERENCES engine_mysql.k_stopwords_at(id) DEFERRABLE INITIALLY DEFERRED;


--
-- Name: k_stopwords_at k_stopwords_at_written_by_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_stopwords_at
    ADD CONSTRAINT k_stopwords_at_written_by_fkey FOREIGN KEY (written_by) REFERENCES knowledge.stage_runs(id);


--
-- Name: k_storage_engines_at k_storage_engines_at_build_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_storage_engines_at
    ADD CONSTRAINT k_storage_engines_at_build_fkey FOREIGN KEY (build) REFERENCES knowledge.builds(id);


--
-- Name: k_storage_engines_at k_storage_engines_at_harvest_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_storage_engines_at
    ADD CONSTRAINT k_storage_engines_at_harvest_fkey FOREIGN KEY (harvest) REFERENCES knowledge.harvests(id);


--
-- Name: k_storage_engines_at k_storage_engines_at_passage_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_storage_engines_at
    ADD CONSTRAINT k_storage_engines_at_passage_fkey FOREIGN KEY (passage) REFERENCES knowledge.passages(id);


--
-- Name: k_storage_engines_at k_storage_engines_at_subject_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_storage_engines_at
    ADD CONSTRAINT k_storage_engines_at_subject_fkey FOREIGN KEY (subject) REFERENCES knowledge.subjects(id);


--
-- Name: k_storage_engines_at k_storage_engines_at_superseded_by_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_storage_engines_at
    ADD CONSTRAINT k_storage_engines_at_superseded_by_fkey FOREIGN KEY (superseded_by) REFERENCES engine_mysql.k_storage_engines_at(id) DEFERRABLE INITIALLY DEFERRED;


--
-- Name: k_storage_engines_at k_storage_engines_at_written_by_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_storage_engines_at
    ADD CONSTRAINT k_storage_engines_at_written_by_fkey FOREIGN KEY (written_by) REFERENCES knowledge.stage_runs(id);


--
-- Name: k_syntax_at k_syntax_at_build_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_syntax_at
    ADD CONSTRAINT k_syntax_at_build_fkey FOREIGN KEY (build) REFERENCES knowledge.builds(id);


--
-- Name: k_syntax_at k_syntax_at_harvest_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_syntax_at
    ADD CONSTRAINT k_syntax_at_harvest_fkey FOREIGN KEY (harvest) REFERENCES knowledge.harvests(id);


--
-- Name: k_syntax_at k_syntax_at_passage_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_syntax_at
    ADD CONSTRAINT k_syntax_at_passage_fkey FOREIGN KEY (passage) REFERENCES knowledge.passages(id);


--
-- Name: k_syntax_at k_syntax_at_probe_run_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_syntax_at
    ADD CONSTRAINT k_syntax_at_probe_run_fkey FOREIGN KEY (probe_run) REFERENCES knowledge.probe_runs(id);


--
-- Name: k_syntax_at k_syntax_at_subject_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_syntax_at
    ADD CONSTRAINT k_syntax_at_subject_fkey FOREIGN KEY (subject) REFERENCES knowledge.subjects(id);


--
-- Name: k_syntax_at k_syntax_at_superseded_by_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_syntax_at
    ADD CONSTRAINT k_syntax_at_superseded_by_fkey FOREIGN KEY (superseded_by) REFERENCES engine_mysql.k_syntax_at(id) DEFERRABLE INITIALLY DEFERRED;


--
-- Name: k_syntax_at k_syntax_at_written_by_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_syntax_at
    ADD CONSTRAINT k_syntax_at_written_by_fkey FOREIGN KEY (written_by) REFERENCES knowledge.stage_runs(id);


--
-- Name: k_sys_config_at k_sys_config_at_build_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_sys_config_at
    ADD CONSTRAINT k_sys_config_at_build_fkey FOREIGN KEY (build) REFERENCES knowledge.builds(id);


--
-- Name: k_sys_config_at k_sys_config_at_harvest_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_sys_config_at
    ADD CONSTRAINT k_sys_config_at_harvest_fkey FOREIGN KEY (harvest) REFERENCES knowledge.harvests(id);


--
-- Name: k_sys_config_at k_sys_config_at_passage_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_sys_config_at
    ADD CONSTRAINT k_sys_config_at_passage_fkey FOREIGN KEY (passage) REFERENCES knowledge.passages(id);


--
-- Name: k_sys_config_at k_sys_config_at_subject_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_sys_config_at
    ADD CONSTRAINT k_sys_config_at_subject_fkey FOREIGN KEY (subject) REFERENCES knowledge.subjects(id);


--
-- Name: k_sys_config_at k_sys_config_at_superseded_by_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_sys_config_at
    ADD CONSTRAINT k_sys_config_at_superseded_by_fkey FOREIGN KEY (superseded_by) REFERENCES engine_mysql.k_sys_config_at(id) DEFERRABLE INITIALLY DEFERRED;


--
-- Name: k_sys_config_at k_sys_config_at_written_by_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_sys_config_at
    ADD CONSTRAINT k_sys_config_at_written_by_fkey FOREIGN KEY (written_by) REFERENCES knowledge.stage_runs(id);


--
-- Name: k_time_zones_at k_time_zones_at_build_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_time_zones_at
    ADD CONSTRAINT k_time_zones_at_build_fkey FOREIGN KEY (build) REFERENCES knowledge.builds(id);


--
-- Name: k_time_zones_at k_time_zones_at_harvest_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_time_zones_at
    ADD CONSTRAINT k_time_zones_at_harvest_fkey FOREIGN KEY (harvest) REFERENCES knowledge.harvests(id);


--
-- Name: k_time_zones_at k_time_zones_at_passage_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_time_zones_at
    ADD CONSTRAINT k_time_zones_at_passage_fkey FOREIGN KEY (passage) REFERENCES knowledge.passages(id);


--
-- Name: k_time_zones_at k_time_zones_at_subject_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_time_zones_at
    ADD CONSTRAINT k_time_zones_at_subject_fkey FOREIGN KEY (subject) REFERENCES knowledge.subjects(id);


--
-- Name: k_time_zones_at k_time_zones_at_superseded_by_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_time_zones_at
    ADD CONSTRAINT k_time_zones_at_superseded_by_fkey FOREIGN KEY (superseded_by) REFERENCES engine_mysql.k_time_zones_at(id) DEFERRABLE INITIALLY DEFERRED;


--
-- Name: k_time_zones_at k_time_zones_at_written_by_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_time_zones_at
    ADD CONSTRAINT k_time_zones_at_written_by_fkey FOREIGN KEY (written_by) REFERENCES knowledge.stage_runs(id);


--
-- Name: k_types_at k_types_at_build_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_types_at
    ADD CONSTRAINT k_types_at_build_fkey FOREIGN KEY (build) REFERENCES knowledge.builds(id);


--
-- Name: k_types_at k_types_at_harvest_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_types_at
    ADD CONSTRAINT k_types_at_harvest_fkey FOREIGN KEY (harvest) REFERENCES knowledge.harvests(id);


--
-- Name: k_types_at k_types_at_passage_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_types_at
    ADD CONSTRAINT k_types_at_passage_fkey FOREIGN KEY (passage) REFERENCES knowledge.passages(id);


--
-- Name: k_types_at k_types_at_probe_run_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_types_at
    ADD CONSTRAINT k_types_at_probe_run_fkey FOREIGN KEY (probe_run) REFERENCES knowledge.probe_runs(id);


--
-- Name: k_types_at k_types_at_subject_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_types_at
    ADD CONSTRAINT k_types_at_subject_fkey FOREIGN KEY (subject) REFERENCES knowledge.subjects(id);


--
-- Name: k_types_at k_types_at_superseded_by_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_types_at
    ADD CONSTRAINT k_types_at_superseded_by_fkey FOREIGN KEY (superseded_by) REFERENCES engine_mysql.k_types_at(id) DEFERRABLE INITIALLY DEFERRED;


--
-- Name: k_types_at k_types_at_written_by_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_types_at
    ADD CONSTRAINT k_types_at_written_by_fkey FOREIGN KEY (written_by) REFERENCES knowledge.stage_runs(id);


--
-- Name: k_units_at k_units_at_build_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_units_at
    ADD CONSTRAINT k_units_at_build_fkey FOREIGN KEY (build) REFERENCES knowledge.builds(id);


--
-- Name: k_units_at k_units_at_harvest_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_units_at
    ADD CONSTRAINT k_units_at_harvest_fkey FOREIGN KEY (harvest) REFERENCES knowledge.harvests(id);


--
-- Name: k_units_at k_units_at_passage_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_units_at
    ADD CONSTRAINT k_units_at_passage_fkey FOREIGN KEY (passage) REFERENCES knowledge.passages(id);


--
-- Name: k_units_at k_units_at_subject_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_units_at
    ADD CONSTRAINT k_units_at_subject_fkey FOREIGN KEY (subject) REFERENCES knowledge.subjects(id);


--
-- Name: k_units_at k_units_at_superseded_by_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_units_at
    ADD CONSTRAINT k_units_at_superseded_by_fkey FOREIGN KEY (superseded_by) REFERENCES engine_mysql.k_units_at(id) DEFERRABLE INITIALLY DEFERRED;


--
-- Name: k_units_at k_units_at_written_by_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_units_at
    ADD CONSTRAINT k_units_at_written_by_fkey FOREIGN KEY (written_by) REFERENCES knowledge.stage_runs(id);


--
-- Name: k_variables_at k_variables_at_build_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_variables_at
    ADD CONSTRAINT k_variables_at_build_fkey FOREIGN KEY (build) REFERENCES knowledge.builds(id);


--
-- Name: k_variables_at k_variables_at_deprecation_run_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_variables_at
    ADD CONSTRAINT k_variables_at_deprecation_run_fkey FOREIGN KEY (deprecation_run) REFERENCES knowledge.probe_runs(id);


--
-- Name: k_variables_at k_variables_at_harvest_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_variables_at
    ADD CONSTRAINT k_variables_at_harvest_fkey FOREIGN KEY (harvest) REFERENCES knowledge.harvests(id);


--
-- Name: k_variables_at k_variables_at_passage_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_variables_at
    ADD CONSTRAINT k_variables_at_passage_fkey FOREIGN KEY (passage) REFERENCES knowledge.passages(id);


--
-- Name: k_variables_at k_variables_at_persist_only_run_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_variables_at
    ADD CONSTRAINT k_variables_at_persist_only_run_fkey FOREIGN KEY (persist_only_run) REFERENCES knowledge.probe_runs(id);


--
-- Name: k_variables_at k_variables_at_set_global_run_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_variables_at
    ADD CONSTRAINT k_variables_at_set_global_run_fkey FOREIGN KEY (set_global_run) REFERENCES knowledge.probe_runs(id);


--
-- Name: k_variables_at k_variables_at_set_session_run_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_variables_at
    ADD CONSTRAINT k_variables_at_set_session_run_fkey FOREIGN KEY (set_session_run) REFERENCES knowledge.probe_runs(id);


--
-- Name: k_variables_at k_variables_at_subject_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_variables_at
    ADD CONSTRAINT k_variables_at_subject_fkey FOREIGN KEY (subject) REFERENCES knowledge.subjects(id);


--
-- Name: k_variables_at k_variables_at_superseded_by_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_variables_at
    ADD CONSTRAINT k_variables_at_superseded_by_fkey FOREIGN KEY (superseded_by) REFERENCES engine_mysql.k_variables_at(id) DEFERRABLE INITIALLY DEFERRED;


--
-- Name: k_variables_at k_variables_at_written_by_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_variables_at
    ADD CONSTRAINT k_variables_at_written_by_fkey FOREIGN KEY (written_by) REFERENCES knowledge.stage_runs(id);


--
-- Name: libraries libraries_design_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.libraries
    ADD CONSTRAINT libraries_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: libraries libraries_design_id_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.libraries
    ADD CONSTRAINT libraries_design_id_fkey FOREIGN KEY (design, id) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: loadable_functions loadable_functions_design_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.loadable_functions
    ADD CONSTRAINT loadable_functions_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: loadable_functions loadable_functions_design_id_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.loadable_functions
    ADD CONSTRAINT loadable_functions_design_id_fkey FOREIGN KEY (design, id) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: partitionings partitionings_design_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.partitionings
    ADD CONSTRAINT partitionings_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: partitionings partitionings_design_id_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.partitionings
    ADD CONSTRAINT partitionings_design_id_fkey FOREIGN KEY (design, id) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: partitions partitions_design_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.partitions
    ADD CONSTRAINT partitions_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: partitions partitions_design_parent_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.partitions
    ADD CONSTRAINT partitions_design_parent_fkey FOREIGN KEY (design, parent) REFERENCES engine_mysql.partitions(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: partitions partitions_design_partitioning_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.partitions
    ADD CONSTRAINT partitions_design_partitioning_fkey FOREIGN KEY (design, partitioning) REFERENCES engine_mysql.partitionings(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: plugins plugins_design_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.plugins
    ADD CONSTRAINT plugins_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: plugins plugins_design_id_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.plugins
    ADD CONSTRAINT plugins_design_id_fkey FOREIGN KEY (design, id) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: privileges privileges_design_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.privileges
    ADD CONSTRAINT privileges_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: privileges privileges_design_grantee_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.privileges
    ADD CONSTRAINT privileges_design_grantee_fkey FOREIGN KEY (design, grantee) REFERENCES engine_mysql.accounts(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: privileges privileges_design_object_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.privileges
    ADD CONSTRAINT privileges_design_object_fkey FOREIGN KEY (design, object) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: privileges privileges_design_proxied_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.privileges
    ADD CONSTRAINT privileges_design_proxied_fkey FOREIGN KEY (design, proxied) REFERENCES engine_mysql.accounts(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: replication_channels replication_channels_design_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.replication_channels
    ADD CONSTRAINT replication_channels_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: replication_channels replication_channels_design_instance_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.replication_channels
    ADD CONSTRAINT replication_channels_design_instance_fkey FOREIGN KEY (design, instance) REFERENCES engine_mysql.instances(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: replication_failover_sources replication_failover_sources_design_channel_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.replication_failover_sources
    ADD CONSTRAINT replication_failover_sources_design_channel_fkey FOREIGN KEY (design, channel) REFERENCES engine_mysql.replication_channels(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: replication_failover_sources replication_failover_sources_design_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.replication_failover_sources
    ADD CONSTRAINT replication_failover_sources_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: replication_filters replication_filters_design_channel_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.replication_filters
    ADD CONSTRAINT replication_filters_design_channel_fkey FOREIGN KEY (design, channel) REFERENCES engine_mysql.replication_channels(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: replication_filters replication_filters_design_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.replication_filters
    ADD CONSTRAINT replication_filters_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: replication_filters replication_filters_design_instance_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.replication_filters
    ADD CONSTRAINT replication_filters_design_instance_fkey FOREIGN KEY (design, instance) REFERENCES engine_mysql.instances(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: resource_groups resource_groups_design_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.resource_groups
    ADD CONSTRAINT resource_groups_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: resource_groups resource_groups_design_id_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.resource_groups
    ADD CONSTRAINT resource_groups_design_id_fkey FOREIGN KEY (design, id) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: role_grants role_grants_design_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.role_grants
    ADD CONSTRAINT role_grants_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: role_grants role_grants_design_grantee_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.role_grants
    ADD CONSTRAINT role_grants_design_grantee_fkey FOREIGN KEY (design, grantee) REFERENCES engine_mysql.accounts(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: role_grants role_grants_design_role_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.role_grants
    ADD CONSTRAINT role_grants_design_role_fkey FOREIGN KEY (design, role) REFERENCES engine_mysql.accounts(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: routine_parameters routine_parameters_design_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.routine_parameters
    ADD CONSTRAINT routine_parameters_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: routine_parameters routine_parameters_design_routine_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.routine_parameters
    ADD CONSTRAINT routine_parameters_design_routine_fkey FOREIGN KEY (design, routine) REFERENCES engine_mysql.routines(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: routines routines_design_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.routines
    ADD CONSTRAINT routines_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: routines routines_design_id_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.routines
    ADD CONSTRAINT routines_design_id_fkey FOREIGN KEY (design, id) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: servers servers_design_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.servers
    ADD CONSTRAINT servers_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: servers servers_design_id_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.servers
    ADD CONSTRAINT servers_design_id_fkey FOREIGN KEY (design, id) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: spatial_reference_systems spatial_reference_systems_design_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.spatial_reference_systems
    ADD CONSTRAINT spatial_reference_systems_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: spatial_reference_systems spatial_reference_systems_design_id_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.spatial_reference_systems
    ADD CONSTRAINT spatial_reference_systems_design_id_fkey FOREIGN KEY (design, id) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: tables tables_design_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.tables
    ADD CONSTRAINT tables_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: tables tables_design_id_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.tables
    ADD CONSTRAINT tables_design_id_fkey FOREIGN KEY (design, id) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: tablespaces tablespaces_design_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.tablespaces
    ADD CONSTRAINT tablespaces_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: tablespaces tablespaces_design_id_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.tablespaces
    ADD CONSTRAINT tablespaces_design_id_fkey FOREIGN KEY (design, id) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: triggers triggers_design_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.triggers
    ADD CONSTRAINT triggers_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: triggers triggers_design_id_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.triggers
    ADD CONSTRAINT triggers_design_id_fkey FOREIGN KEY (design, id) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: views views_design_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.views
    ADD CONSTRAINT views_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: views views_design_id_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.views
    ADD CONSTRAINT views_design_id_fkey FOREIGN KEY (design, id) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: column_uses column_uses_design_column_fkey; Type: FK CONSTRAINT; Schema: insight; Owner: insight_owner
--

ALTER TABLE ONLY insight.column_uses
    ADD CONSTRAINT column_uses_design_column_fkey FOREIGN KEY (design, "column") REFERENCES cortex.columns(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: column_uses column_uses_design_fkey; Type: FK CONSTRAINT; Schema: insight; Owner: insight_owner
--

ALTER TABLE ONLY insight.column_uses
    ADD CONSTRAINT column_uses_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: column_uses column_uses_design_object_fkey; Type: FK CONSTRAINT; Schema: insight; Owner: insight_owner
--

ALTER TABLE ONLY insight.column_uses
    ADD CONSTRAINT column_uses_design_object_fkey FOREIGN KEY (design, object) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: finding_objects finding_objects_design_finding_fkey; Type: FK CONSTRAINT; Schema: insight; Owner: insight_owner
--

ALTER TABLE ONLY insight.finding_objects
    ADD CONSTRAINT finding_objects_design_finding_fkey FOREIGN KEY (design, finding) REFERENCES insight.findings(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: finding_objects finding_objects_design_fkey; Type: FK CONSTRAINT; Schema: insight; Owner: insight_owner
--

ALTER TABLE ONLY insight.finding_objects
    ADD CONSTRAINT finding_objects_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: finding_objects finding_objects_design_object_fkey; Type: FK CONSTRAINT; Schema: insight; Owner: insight_owner
--

ALTER TABLE ONLY insight.finding_objects
    ADD CONSTRAINT finding_objects_design_object_fkey FOREIGN KEY (design, object) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: findings findings_design_fkey; Type: FK CONSTRAINT; Schema: insight; Owner: insight_owner
--

ALTER TABLE ONLY insight.findings
    ADD CONSTRAINT findings_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: link_builds link_builds_design_fkey; Type: FK CONSTRAINT; Schema: insight; Owner: insight_owner
--

ALTER TABLE ONLY insight.link_builds
    ADD CONSTRAINT link_builds_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: links links_design_fkey; Type: FK CONSTRAINT; Schema: insight; Owner: insight_owner
--

ALTER TABLE ONLY insight.links
    ADD CONSTRAINT links_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: links links_design_object_fkey; Type: FK CONSTRAINT; Schema: insight; Owner: insight_owner
--

ALTER TABLE ONLY insight.links
    ADD CONSTRAINT links_design_object_fkey FOREIGN KEY (design, object) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: links links_design_target_fkey; Type: FK CONSTRAINT; Schema: insight; Owner: insight_owner
--

ALTER TABLE ONLY insight.links
    ADD CONSTRAINT links_design_target_fkey FOREIGN KEY (design, target) REFERENCES cortex.objects(design, id) ON DELETE SET NULL (target) DEFERRABLE INITIALLY DEFERRED;


--
-- Name: routine_steps routine_steps_design_calls_fkey; Type: FK CONSTRAINT; Schema: insight; Owner: insight_owner
--

ALTER TABLE ONLY insight.routine_steps
    ADD CONSTRAINT routine_steps_design_calls_fkey FOREIGN KEY (design, calls) REFERENCES cortex.objects(design, id) ON DELETE SET NULL (calls) DEFERRABLE INITIALLY DEFERRED;


--
-- Name: routine_steps routine_steps_design_fkey; Type: FK CONSTRAINT; Schema: insight; Owner: insight_owner
--

ALTER TABLE ONLY insight.routine_steps
    ADD CONSTRAINT routine_steps_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: routine_steps routine_steps_design_object_fkey; Type: FK CONSTRAINT; Schema: insight; Owner: insight_owner
--

ALTER TABLE ONLY insight.routine_steps
    ADD CONSTRAINT routine_steps_design_object_fkey FOREIGN KEY (design, object) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: routine_steps routine_steps_design_on_table_fkey; Type: FK CONSTRAINT; Schema: insight; Owner: insight_owner
--

ALTER TABLE ONLY insight.routine_steps
    ADD CONSTRAINT routine_steps_design_on_table_fkey FOREIGN KEY (design, on_table) REFERENCES cortex.objects(design, id) ON DELETE SET NULL (on_table) DEFERRABLE INITIALLY DEFERRED;


--
-- Name: routine_steps routine_steps_design_parent_fkey; Type: FK CONSTRAINT; Schema: insight; Owner: insight_owner
--

ALTER TABLE ONLY insight.routine_steps
    ADD CONSTRAINT routine_steps_design_parent_fkey FOREIGN KEY (design, parent) REFERENCES insight.routine_steps(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: routine_steps routine_steps_design_uses_index_fkey; Type: FK CONSTRAINT; Schema: insight; Owner: insight_owner
--

ALTER TABLE ONLY insight.routine_steps
    ADD CONSTRAINT routine_steps_design_uses_index_fkey FOREIGN KEY (design, uses_index) REFERENCES cortex.indexes(design, id) ON DELETE SET NULL (uses_index) DEFERRABLE INITIALLY DEFERRED;


--
-- Name: builds builds_engine_version_fkey; Type: FK CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.builds
    ADD CONSTRAINT builds_engine_version_fkey FOREIGN KEY (engine_version) REFERENCES cortex.engine_versions(id);


--
-- Name: builds builds_flavor_fkey; Type: FK CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.builds
    ADD CONSTRAINT builds_flavor_fkey FOREIGN KEY (flavor) REFERENCES cortex.engine_flavors(id);


--
-- Name: harvests harvests_build_fkey; Type: FK CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.harvests
    ADD CONSTRAINT harvests_build_fkey FOREIGN KEY (build) REFERENCES knowledge.builds(id);


--
-- Name: harvests harvests_kind_fkey; Type: FK CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.harvests
    ADD CONSTRAINT harvests_kind_fkey FOREIGN KEY (kind) REFERENCES knowledge.subject_kinds(id);


--
-- Name: harvests harvests_stage_run_fkey; Type: FK CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.harvests
    ADD CONSTRAINT harvests_stage_run_fkey FOREIGN KEY (stage_run) REFERENCES knowledge.stage_runs(id);


--
-- Name: hops hops_from_version_fkey; Type: FK CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.hops
    ADD CONSTRAINT hops_from_version_fkey FOREIGN KEY (from_version) REFERENCES cortex.engine_versions(id);


--
-- Name: hops hops_passage_fkey; Type: FK CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.hops
    ADD CONSTRAINT hops_passage_fkey FOREIGN KEY (passage) REFERENCES knowledge.passages(id);


--
-- Name: hops hops_to_version_fkey; Type: FK CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.hops
    ADD CONSTRAINT hops_to_version_fkey FOREIGN KEY (to_version) REFERENCES cortex.engine_versions(id);


--
-- Name: passages passages_source_fkey; Type: FK CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.passages
    ADD CONSTRAINT passages_source_fkey FOREIGN KEY (source) REFERENCES knowledge.sources(id);


--
-- Name: probe_runs probe_runs_build_fkey; Type: FK CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.probe_runs
    ADD CONSTRAINT probe_runs_build_fkey FOREIGN KEY (build) REFERENCES knowledge.builds(id);


--
-- Name: probe_runs probe_runs_probe_fkey; Type: FK CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.probe_runs
    ADD CONSTRAINT probe_runs_probe_fkey FOREIGN KEY (probe) REFERENCES knowledge.probes(id);


--
-- Name: probe_runs probe_runs_stage_run_fkey; Type: FK CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.probe_runs
    ADD CONSTRAINT probe_runs_stage_run_fkey FOREIGN KEY (stage_run) REFERENCES knowledge.stage_runs(id);


--
-- Name: probe_runs probe_runs_subject_fkey; Type: FK CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.probe_runs
    ADD CONSTRAINT probe_runs_subject_fkey FOREIGN KEY (subject) REFERENCES knowledge.subjects(id);


--
-- Name: probes probes_kind_fkey; Type: FK CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.probes
    ADD CONSTRAINT probes_kind_fkey FOREIGN KEY (kind) REFERENCES knowledge.subject_kinds(id);


--
-- Name: rule_crossings rule_crossings_leads_to_fkey; Type: FK CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.rule_crossings
    ADD CONSTRAINT rule_crossings_leads_to_fkey FOREIGN KEY (leads_to) REFERENCES knowledge.rules(id) ON DELETE CASCADE;


--
-- Name: rule_crossings rule_crossings_rule_fkey; Type: FK CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.rule_crossings
    ADD CONSTRAINT rule_crossings_rule_fkey FOREIGN KEY (rule) REFERENCES knowledge.rules(id) ON DELETE CASCADE;


--
-- Name: rule_evidence rule_evidence_harvest_fkey; Type: FK CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.rule_evidence
    ADD CONSTRAINT rule_evidence_harvest_fkey FOREIGN KEY (harvest) REFERENCES knowledge.harvests(id);


--
-- Name: rule_evidence rule_evidence_passage_fkey; Type: FK CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.rule_evidence
    ADD CONSTRAINT rule_evidence_passage_fkey FOREIGN KEY (passage) REFERENCES knowledge.passages(id);


--
-- Name: rule_evidence rule_evidence_probe_run_fkey; Type: FK CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.rule_evidence
    ADD CONSTRAINT rule_evidence_probe_run_fkey FOREIGN KEY (probe_run) REFERENCES knowledge.probe_runs(id);


--
-- Name: rule_evidence rule_evidence_rule_fkey; Type: FK CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.rule_evidence
    ADD CONSTRAINT rule_evidence_rule_fkey FOREIGN KEY (rule) REFERENCES knowledge.rules(id) ON DELETE CASCADE;


--
-- Name: rule_fact_conditions rule_fact_conditions_by_trait_fkey; Type: FK CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.rule_fact_conditions
    ADD CONSTRAINT rule_fact_conditions_by_trait_fkey FOREIGN KEY (by_trait) REFERENCES knowledge.traits(id);


--
-- Name: rule_fact_conditions rule_fact_conditions_rule_fkey; Type: FK CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.rule_fact_conditions
    ADD CONSTRAINT rule_fact_conditions_rule_fkey FOREIGN KEY (rule) REFERENCES knowledge.rules(id) ON DELETE CASCADE;


--
-- Name: rule_fact_conditions rule_fact_conditions_subject_fkey; Type: FK CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.rule_fact_conditions
    ADD CONSTRAINT rule_fact_conditions_subject_fkey FOREIGN KEY (subject) REFERENCES knowledge.subjects(id);


--
-- Name: rule_fact_conditions rule_fact_conditions_subject_kind_fkey; Type: FK CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.rule_fact_conditions
    ADD CONSTRAINT rule_fact_conditions_subject_kind_fkey FOREIGN KEY (subject_kind) REFERENCES knowledge.subject_kinds(id);


--
-- Name: rule_move_conditions rule_move_conditions_rule_fkey; Type: FK CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.rule_move_conditions
    ADD CONSTRAINT rule_move_conditions_rule_fkey FOREIGN KEY (rule) REFERENCES knowledge.rules(id) ON DELETE CASCADE;


--
-- Name: rule_trait_conditions rule_trait_conditions_rule_fkey; Type: FK CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.rule_trait_conditions
    ADD CONSTRAINT rule_trait_conditions_rule_fkey FOREIGN KEY (rule) REFERENCES knowledge.rules(id) ON DELETE CASCADE;


--
-- Name: rule_trait_conditions rule_trait_conditions_trait_fkey; Type: FK CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.rule_trait_conditions
    ADD CONSTRAINT rule_trait_conditions_trait_fkey FOREIGN KEY (trait) REFERENCES knowledge.traits(id);


--
-- Name: rules rules_dimension_fkey; Type: FK CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.rules
    ADD CONSTRAINT rules_dimension_fkey FOREIGN KEY (dimension) REFERENCES knowledge.dimensions(id);


--
-- Name: rules rules_engine_fkey; Type: FK CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.rules
    ADD CONSTRAINT rules_engine_fkey FOREIGN KEY (engine) REFERENCES cortex.engines(id) ON DELETE CASCADE;


--
-- Name: rules rules_proposed_by_fkey; Type: FK CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.rules
    ADD CONSTRAINT rules_proposed_by_fkey FOREIGN KEY (proposed_by) REFERENCES knowledge.stage_runs(id);


--
-- Name: sources sources_engine_version_fkey; Type: FK CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.sources
    ADD CONSTRAINT sources_engine_version_fkey FOREIGN KEY (engine_version) REFERENCES cortex.engine_versions(id);


--
-- Name: sources sources_read_by_fkey; Type: FK CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.sources
    ADD CONSTRAINT sources_read_by_fkey FOREIGN KEY (read_by) REFERENCES knowledge.stage_runs(id);


--
-- Name: stage_runs stage_runs_build_fkey; Type: FK CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.stage_runs
    ADD CONSTRAINT stage_runs_build_fkey FOREIGN KEY (build) REFERENCES knowledge.builds(id);


--
-- Name: stage_runs stage_runs_refresh_fkey; Type: FK CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.stage_runs
    ADD CONSTRAINT stage_runs_refresh_fkey FOREIGN KEY (refresh) REFERENCES knowledge.refreshes(id);


--
-- Name: subject_categories subject_categories_subject_fkey; Type: FK CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.subject_categories
    ADD CONSTRAINT subject_categories_subject_fkey FOREIGN KEY (subject) REFERENCES knowledge.subjects(id);


--
-- Name: subject_categories subject_categories_written_by_fkey; Type: FK CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.subject_categories
    ADD CONSTRAINT subject_categories_written_by_fkey FOREIGN KEY (written_by) REFERENCES knowledge.stage_runs(id);


--
-- Name: subject_kinds subject_kinds_dimension_fkey; Type: FK CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.subject_kinds
    ADD CONSTRAINT subject_kinds_dimension_fkey FOREIGN KEY (dimension) REFERENCES knowledge.dimensions(id);


--
-- Name: subject_kinds subject_kinds_engine_fkey; Type: FK CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.subject_kinds
    ADD CONSTRAINT subject_kinds_engine_fkey FOREIGN KEY (engine) REFERENCES cortex.engines(id) ON DELETE CASCADE;


--
-- Name: subjects subjects_first_seen_fkey; Type: FK CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.subjects
    ADD CONSTRAINT subjects_first_seen_fkey FOREIGN KEY (first_seen) REFERENCES knowledge.stage_runs(id);


--
-- Name: subjects subjects_kind_fkey; Type: FK CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.subjects
    ADD CONSTRAINT subjects_kind_fkey FOREIGN KEY (kind) REFERENCES knowledge.subject_kinds(id);


--
-- Name: traits traits_engine_fkey; Type: FK CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.traits
    ADD CONSTRAINT traits_engine_fkey FOREIGN KEY (engine) REFERENCES cortex.engines(id) ON DELETE CASCADE;


--
-- Name: traits traits_object_kind_fkey; Type: FK CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.traits
    ADD CONSTRAINT traits_object_kind_fkey FOREIGN KEY (object_kind) REFERENCES cortex.object_kinds(id) ON DELETE CASCADE;


--
-- Name: verifications verifications_stage_run_fkey; Type: FK CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.verifications
    ADD CONSTRAINT verifications_stage_run_fkey FOREIGN KEY (stage_run) REFERENCES knowledge.stage_runs(id);


--
-- Name: capture_items capture_items_capture_fkey; Type: FK CONSTRAINT; Schema: sonar; Owner: sonar_owner
--

ALTER TABLE ONLY sonar.capture_items
    ADD CONSTRAINT capture_items_capture_fkey FOREIGN KEY (capture) REFERENCES sonar.captures(id) ON DELETE CASCADE;


--
-- Name: capture_rows capture_rows_capture_item_fkey; Type: FK CONSTRAINT; Schema: sonar; Owner: sonar_owner
--

ALTER TABLE sonar.capture_rows
    ADD CONSTRAINT capture_rows_capture_item_fkey FOREIGN KEY (capture, item) REFERENCES sonar.capture_items(capture, id) ON DELETE CASCADE;


--
-- Name: captures captures_connection_fkey; Type: FK CONSTRAINT; Schema: sonar; Owner: sonar_owner
--

ALTER TABLE ONLY sonar.captures
    ADD CONSTRAINT captures_connection_fkey FOREIGN KEY (connection) REFERENCES workspace.connections(id) ON DELETE SET NULL;


--
-- Name: captures captures_design_fkey; Type: FK CONSTRAINT; Schema: sonar; Owner: sonar_owner
--

ALTER TABLE ONLY sonar.captures
    ADD CONSTRAINT captures_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE SET NULL;


--
-- Name: captures captures_engine_fkey; Type: FK CONSTRAINT; Schema: sonar; Owner: sonar_owner
--

ALTER TABLE ONLY sonar.captures
    ADD CONSTRAINT captures_engine_fkey FOREIGN KEY (engine) REFERENCES cortex.engines(id);


--
-- Name: captures captures_engine_flavor_fkey; Type: FK CONSTRAINT; Schema: sonar; Owner: sonar_owner
--

ALTER TABLE ONLY sonar.captures
    ADD CONSTRAINT captures_engine_flavor_fkey FOREIGN KEY (engine, flavor) REFERENCES cortex.engine_flavors(engine, flavor);


--
-- Name: captures captures_kind_fkey; Type: FK CONSTRAINT; Schema: sonar; Owner: sonar_owner
--

ALTER TABLE ONLY sonar.captures
    ADD CONSTRAINT captures_kind_fkey FOREIGN KEY (kind) REFERENCES sonar.capture_kinds(id);


--
-- Name: captures captures_workspace_fkey; Type: FK CONSTRAINT; Schema: sonar; Owner: sonar_owner
--

ALTER TABLE ONLY sonar.captures
    ADD CONSTRAINT captures_workspace_fkey FOREIGN KEY (workspace) REFERENCES workspace.workspaces(id) ON DELETE CASCADE;


--
-- Name: index_activity index_activity_capture_fkey; Type: FK CONSTRAINT; Schema: sonar; Owner: sonar_owner
--

ALTER TABLE sonar.index_activity
    ADD CONSTRAINT index_activity_capture_fkey FOREIGN KEY (capture) REFERENCES sonar.captures(id) ON DELETE CASCADE;


--
-- Name: index_activity index_activity_design_fkey; Type: FK CONSTRAINT; Schema: sonar; Owner: sonar_owner
--

ALTER TABLE sonar.index_activity
    ADD CONSTRAINT index_activity_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: index_activity index_activity_design_index_fkey; Type: FK CONSTRAINT; Schema: sonar; Owner: sonar_owner
--

ALTER TABLE sonar.index_activity
    ADD CONSTRAINT index_activity_design_index_fkey FOREIGN KEY (design, index) REFERENCES cortex.indexes(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: object_activity object_activity_capture_fkey; Type: FK CONSTRAINT; Schema: sonar; Owner: sonar_owner
--

ALTER TABLE sonar.object_activity
    ADD CONSTRAINT object_activity_capture_fkey FOREIGN KEY (capture) REFERENCES sonar.captures(id) ON DELETE CASCADE;


--
-- Name: object_activity object_activity_design_fkey; Type: FK CONSTRAINT; Schema: sonar; Owner: sonar_owner
--

ALTER TABLE sonar.object_activity
    ADD CONSTRAINT object_activity_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: object_activity object_activity_design_object_fkey; Type: FK CONSTRAINT; Schema: sonar; Owner: sonar_owner
--

ALTER TABLE sonar.object_activity
    ADD CONSTRAINT object_activity_design_object_fkey FOREIGN KEY (design, object) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: object_sizes object_sizes_capture_fkey; Type: FK CONSTRAINT; Schema: sonar; Owner: sonar_owner
--

ALTER TABLE sonar.object_sizes
    ADD CONSTRAINT object_sizes_capture_fkey FOREIGN KEY (capture) REFERENCES sonar.captures(id) ON DELETE CASCADE;


--
-- Name: object_sizes object_sizes_design_fkey; Type: FK CONSTRAINT; Schema: sonar; Owner: sonar_owner
--

ALTER TABLE sonar.object_sizes
    ADD CONSTRAINT object_sizes_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: object_sizes object_sizes_design_object_fkey; Type: FK CONSTRAINT; Schema: sonar; Owner: sonar_owner
--

ALTER TABLE sonar.object_sizes
    ADD CONSTRAINT object_sizes_design_object_fkey FOREIGN KEY (design, object) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: population_checks population_checks_capture_population_fkey; Type: FK CONSTRAINT; Schema: sonar; Owner: sonar_owner
--

ALTER TABLE sonar.population_checks
    ADD CONSTRAINT population_checks_capture_population_fkey FOREIGN KEY (capture, population) REFERENCES sonar.populations(capture, id) ON DELETE CASCADE;


--
-- Name: population_items population_items_capture_population_fkey; Type: FK CONSTRAINT; Schema: sonar; Owner: sonar_owner
--

ALTER TABLE sonar.population_items
    ADD CONSTRAINT population_items_capture_population_fkey FOREIGN KEY (capture, population) REFERENCES sonar.populations(capture, id) ON DELETE CASCADE;


--
-- Name: populations populations_capture_fkey; Type: FK CONSTRAINT; Schema: sonar; Owner: sonar_owner
--

ALTER TABLE ONLY sonar.populations
    ADD CONSTRAINT populations_capture_fkey FOREIGN KEY (capture) REFERENCES sonar.captures(id) ON DELETE SET NULL;


--
-- Name: populations populations_design_fkey; Type: FK CONSTRAINT; Schema: sonar; Owner: sonar_owner
--

ALTER TABLE ONLY sonar.populations
    ADD CONSTRAINT populations_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE;


--
-- Name: populations populations_kind_fkey; Type: FK CONSTRAINT; Schema: sonar; Owner: sonar_owner
--

ALTER TABLE ONLY sonar.populations
    ADD CONSTRAINT populations_kind_fkey FOREIGN KEY (kind) REFERENCES sonar.capture_kinds(id);


--
-- Name: populations populations_turn_fkey; Type: FK CONSTRAINT; Schema: sonar; Owner: sonar_owner
--

ALTER TABLE ONLY sonar.populations
    ADD CONSTRAINT populations_turn_fkey FOREIGN KEY (turn) REFERENCES cortex.turns(id) ON DELETE SET NULL;


--
-- Name: populations populations_workspace_fkey; Type: FK CONSTRAINT; Schema: sonar; Owner: sonar_owner
--

ALTER TABLE ONLY sonar.populations
    ADD CONSTRAINT populations_workspace_fkey FOREIGN KEY (workspace) REFERENCES workspace.workspaces(id) ON DELETE CASCADE;


--
-- Name: settings settings_engine_fkey; Type: FK CONSTRAINT; Schema: sonar; Owner: sonar_owner
--

ALTER TABLE ONLY sonar.settings
    ADD CONSTRAINT settings_engine_fkey FOREIGN KEY (engine) REFERENCES cortex.engines(id) ON DELETE CASCADE;


--
-- Name: statement_digests statement_digests_capture_fkey; Type: FK CONSTRAINT; Schema: sonar; Owner: sonar_owner
--

ALTER TABLE sonar.statement_digests
    ADD CONSTRAINT statement_digests_capture_fkey FOREIGN KEY (capture) REFERENCES sonar.captures(id) ON DELETE CASCADE;


--
-- Name: statement_digests statement_digests_design_fkey; Type: FK CONSTRAINT; Schema: sonar; Owner: sonar_owner
--

ALTER TABLE sonar.statement_digests
    ADD CONSTRAINT statement_digests_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: statement_digests statement_digests_design_namespace_fkey; Type: FK CONSTRAINT; Schema: sonar; Owner: sonar_owner
--

ALTER TABLE sonar.statement_digests
    ADD CONSTRAINT statement_digests_design_namespace_fkey FOREIGN KEY (design, namespace) REFERENCES cortex.namespaces(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: statement_digests statement_digests_design_object_fkey; Type: FK CONSTRAINT; Schema: sonar; Owner: sonar_owner
--

ALTER TABLE sonar.statement_digests
    ADD CONSTRAINT statement_digests_design_object_fkey FOREIGN KEY (design, object) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: steps steps_engine_fkey; Type: FK CONSTRAINT; Schema: sonar; Owner: sonar_owner
--

ALTER TABLE ONLY sonar.steps
    ADD CONSTRAINT steps_engine_fkey FOREIGN KEY (engine) REFERENCES cortex.engines(id) ON DELETE CASCADE;


--
-- Name: workspace_settings workspace_settings_capture_fkey; Type: FK CONSTRAINT; Schema: sonar; Owner: sonar_owner
--

ALTER TABLE ONLY sonar.workspace_settings
    ADD CONSTRAINT workspace_settings_capture_fkey FOREIGN KEY (capture) REFERENCES sonar.captures(id) ON DELETE CASCADE;


--
-- Name: workspace_settings workspace_settings_connection_fkey; Type: FK CONSTRAINT; Schema: sonar; Owner: sonar_owner
--

ALTER TABLE ONLY sonar.workspace_settings
    ADD CONSTRAINT workspace_settings_connection_fkey FOREIGN KEY (connection) REFERENCES workspace.connections(id) ON DELETE CASCADE;


--
-- Name: workspace_settings workspace_settings_setting_value_type_fkey; Type: FK CONSTRAINT; Schema: sonar; Owner: sonar_owner
--

ALTER TABLE ONLY sonar.workspace_settings
    ADD CONSTRAINT workspace_settings_setting_value_type_fkey FOREIGN KEY (setting, value_type) REFERENCES sonar.settings(id, value_type) ON DELETE CASCADE;


--
-- Name: workspace_settings workspace_settings_workspace_fkey; Type: FK CONSTRAINT; Schema: sonar; Owner: sonar_owner
--

ALTER TABLE ONLY sonar.workspace_settings
    ADD CONSTRAINT workspace_settings_workspace_fkey FOREIGN KEY (workspace) REFERENCES workspace.workspaces(id) ON DELETE CASCADE;


--
-- Name: categories categories_design_fkey; Type: FK CONSTRAINT; Schema: ui; Owner: ui_owner
--

ALTER TABLE ONLY ui.categories
    ADD CONSTRAINT categories_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: category_members category_members_design_category_fkey; Type: FK CONSTRAINT; Schema: ui; Owner: ui_owner
--

ALTER TABLE ONLY ui.category_members
    ADD CONSTRAINT category_members_design_category_fkey FOREIGN KEY (design, category) REFERENCES ui.categories(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: category_members category_members_design_fkey; Type: FK CONSTRAINT; Schema: ui; Owner: ui_owner
--

ALTER TABLE ONLY ui.category_members
    ADD CONSTRAINT category_members_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: category_members category_members_design_object_fkey; Type: FK CONSTRAINT; Schema: ui; Owner: ui_owner
--

ALTER TABLE ONLY ui.category_members
    ADD CONSTRAINT category_members_design_object_fkey FOREIGN KEY (design, object) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: connection_test_rights connection_test_rights_test_fkey; Type: FK CONSTRAINT; Schema: workspace; Owner: workspace_owner
--

ALTER TABLE ONLY workspace.connection_test_rights
    ADD CONSTRAINT connection_test_rights_test_fkey FOREIGN KEY (test) REFERENCES workspace.connection_tests(id) ON DELETE CASCADE;


--
-- Name: connection_test_steps connection_test_steps_test_fkey; Type: FK CONSTRAINT; Schema: workspace; Owner: workspace_owner
--

ALTER TABLE ONLY workspace.connection_test_steps
    ADD CONSTRAINT connection_test_steps_test_fkey FOREIGN KEY (test) REFERENCES workspace.connection_tests(id) ON DELETE CASCADE;


--
-- Name: connection_tests connection_tests_connection_fkey; Type: FK CONSTRAINT; Schema: workspace; Owner: workspace_owner
--

ALTER TABLE ONLY workspace.connection_tests
    ADD CONSTRAINT connection_tests_connection_fkey FOREIGN KEY (connection) REFERENCES workspace.connections(id) ON DELETE CASCADE;


--
-- Name: connections connections_engine_fkey; Type: FK CONSTRAINT; Schema: workspace; Owner: workspace_owner
--

ALTER TABLE ONLY workspace.connections
    ADD CONSTRAINT connections_engine_fkey FOREIGN KEY (engine) REFERENCES cortex.engines(id);


--
-- Name: design_connections design_connections_connection_fkey; Type: FK CONSTRAINT; Schema: workspace; Owner: workspace_owner
--

ALTER TABLE ONLY workspace.design_connections
    ADD CONSTRAINT design_connections_connection_fkey FOREIGN KEY (connection) REFERENCES workspace.connections(id) ON DELETE CASCADE;


--
-- Name: design_connections design_connections_design_fkey; Type: FK CONSTRAINT; Schema: workspace; Owner: workspace_owner
--

ALTER TABLE ONLY workspace.design_connections
    ADD CONSTRAINT design_connections_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: branches; Type: ROW SECURITY; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE cortex.branches ENABLE ROW LEVEL SECURITY;

--
-- Name: columns; Type: ROW SECURITY; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE cortex.columns ENABLE ROW LEVEL SECURITY;

--
-- Name: constraint_columns; Type: ROW SECURITY; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE cortex.constraint_columns ENABLE ROW LEVEL SECURITY;

--
-- Name: constraints; Type: ROW SECURITY; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE cortex.constraints ENABLE ROW LEVEL SECURITY;

--
-- Name: dependencies; Type: ROW SECURITY; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE cortex.dependencies ENABLE ROW LEVEL SECURITY;

--
-- Name: designs; Type: ROW SECURITY; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE cortex.designs ENABLE ROW LEVEL SECURITY;

--
-- Name: branches everyone; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY everyone ON cortex.branches TO cortex_agent, cortex_owner, cortex_reader, cortex_service USING (true) WITH CHECK (true);


--
-- Name: columns everyone; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY everyone ON cortex.columns TO cortex_agent, cortex_owner, cortex_reader, cortex_service USING (true) WITH CHECK (true);


--
-- Name: constraint_columns everyone; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY everyone ON cortex.constraint_columns TO cortex_agent, cortex_owner, cortex_reader, cortex_service USING (true) WITH CHECK (true);


--
-- Name: constraints everyone; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY everyone ON cortex.constraints TO cortex_agent, cortex_owner, cortex_reader, cortex_service USING (true) WITH CHECK (true);


--
-- Name: dependencies everyone; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY everyone ON cortex.dependencies TO cortex_agent, cortex_owner, cortex_reader, cortex_service USING (true) WITH CHECK (true);


--
-- Name: designs everyone; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY everyone ON cortex.designs TO cortex_agent, cortex_owner, cortex_reader, cortex_service USING (true) WITH CHECK (true);


--
-- Name: index_parts everyone; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY everyone ON cortex.index_parts TO cortex_agent, cortex_owner, cortex_reader, cortex_service USING (true) WITH CHECK (true);


--
-- Name: indexes everyone; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY everyone ON cortex.indexes TO cortex_agent, cortex_owner, cortex_reader, cortex_service, sonar_service USING (true) WITH CHECK (true);


--
-- Name: instance_settings everyone; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY everyone ON cortex.instance_settings TO cortex_agent, cortex_owner, cortex_reader, cortex_service USING (true) WITH CHECK (true);


--
-- Name: live_change_statements everyone; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY everyone ON cortex.live_change_statements TO cortex_agent, cortex_owner, cortex_reader, cortex_service USING (true) WITH CHECK (true);


--
-- Name: live_changes everyone; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY everyone ON cortex.live_changes TO cortex_agent, cortex_owner, cortex_reader, cortex_service USING (true) WITH CHECK (true);


--
-- Name: locked_versions everyone; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY everyone ON cortex.locked_versions TO cortex_agent, cortex_owner, cortex_reader, cortex_service USING (true) WITH CHECK (true);


--
-- Name: namespaces everyone; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY everyone ON cortex.namespaces TO cortex_agent, cortex_owner, cortex_reader, cortex_service, sonar_service USING (true) WITH CHECK (true);


--
-- Name: objects everyone; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY everyone ON cortex.objects TO cortex_agent, cortex_owner, cortex_reader, cortex_service, sonar_service USING (true) WITH CHECK (true);


--
-- Name: operations everyone; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY everyone ON cortex.operations TO cortex_agent, cortex_owner, cortex_reader, cortex_service USING (true) WITH CHECK (true);


--
-- Name: row_changes everyone; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY everyone ON cortex.row_changes TO cortex_agent, cortex_owner, cortex_reader, cortex_service USING (true) WITH CHECK (true);


--
-- Name: turns everyone; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY everyone ON cortex.turns TO cortex_agent, cortex_owner, cortex_reader, cortex_service USING (true) WITH CHECK (true);


--
-- Name: index_parts; Type: ROW SECURITY; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE cortex.index_parts ENABLE ROW LEVEL SECURITY;

--
-- Name: indexes; Type: ROW SECURITY; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE cortex.indexes ENABLE ROW LEVEL SECURITY;

--
-- Name: instance_settings; Type: ROW SECURITY; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE cortex.instance_settings ENABLE ROW LEVEL SECURITY;

--
-- Name: live_change_statements; Type: ROW SECURITY; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE cortex.live_change_statements ENABLE ROW LEVEL SECURITY;

--
-- Name: live_changes; Type: ROW SECURITY; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE cortex.live_changes ENABLE ROW LEVEL SECURITY;

--
-- Name: locked_versions; Type: ROW SECURITY; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE cortex.locked_versions ENABLE ROW LEVEL SECURITY;

--
-- Name: namespaces; Type: ROW SECURITY; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE cortex.namespaces ENABLE ROW LEVEL SECURITY;

--
-- Name: objects; Type: ROW SECURITY; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE cortex.objects ENABLE ROW LEVEL SECURITY;

--
-- Name: operations; Type: ROW SECURITY; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE cortex.operations ENABLE ROW LEVEL SECURITY;

--
-- Name: branches own_engine; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY own_engine ON cortex.branches USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));


--
-- Name: columns own_engine; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY own_engine ON cortex.columns USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));


--
-- Name: constraint_columns own_engine; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY own_engine ON cortex.constraint_columns USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));


--
-- Name: constraints own_engine; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY own_engine ON cortex.constraints USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));


--
-- Name: dependencies own_engine; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY own_engine ON cortex.dependencies USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));


--
-- Name: designs own_engine; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY own_engine ON cortex.designs USING ((id IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((id IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));


--
-- Name: index_parts own_engine; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY own_engine ON cortex.index_parts USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));


--
-- Name: indexes own_engine; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY own_engine ON cortex.indexes USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));


--
-- Name: instance_settings own_engine; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY own_engine ON cortex.instance_settings USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));


--
-- Name: live_change_statements own_engine; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY own_engine ON cortex.live_change_statements USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));


--
-- Name: live_changes own_engine; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY own_engine ON cortex.live_changes USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));


--
-- Name: locked_versions own_engine; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY own_engine ON cortex.locked_versions USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));


--
-- Name: namespaces own_engine; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY own_engine ON cortex.namespaces USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));


--
-- Name: objects own_engine; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY own_engine ON cortex.objects USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));


--
-- Name: operations own_engine; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY own_engine ON cortex.operations USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));


--
-- Name: row_changes own_engine; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY own_engine ON cortex.row_changes USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));


--
-- Name: turns own_engine; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY own_engine ON cortex.turns USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));


--
-- Name: row_changes; Type: ROW SECURITY; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE cortex.row_changes ENABLE ROW LEVEL SECURITY;

--
-- Name: turns; Type: ROW SECURITY; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE cortex.turns ENABLE ROW LEVEL SECURITY;

--
-- Name: accounts; Type: ROW SECURITY; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE engine_mysql.accounts ENABLE ROW LEVEL SECURITY;

--
-- Name: columns; Type: ROW SECURITY; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE engine_mysql.columns ENABLE ROW LEVEL SECURITY;

--
-- Name: components; Type: ROW SECURITY; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE engine_mysql.components ENABLE ROW LEVEL SECURITY;

--
-- Name: compression_dictionaries; Type: ROW SECURITY; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE engine_mysql.compression_dictionaries ENABLE ROW LEVEL SECURITY;

--
-- Name: connections; Type: ROW SECURITY; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE engine_mysql.connections ENABLE ROW LEVEL SECURITY;

--
-- Name: databases; Type: ROW SECURITY; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE engine_mysql.databases ENABLE ROW LEVEL SECURITY;

--
-- Name: events; Type: ROW SECURITY; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE engine_mysql.events ENABLE ROW LEVEL SECURITY;

--
-- Name: accounts everyone; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY everyone ON engine_mysql.accounts TO cortex_agent, cortex_owner, cortex_reader, cortex_service USING (true) WITH CHECK (true);


--
-- Name: columns everyone; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY everyone ON engine_mysql.columns TO cortex_agent, cortex_owner, cortex_reader, cortex_service USING (true) WITH CHECK (true);


--
-- Name: components everyone; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY everyone ON engine_mysql.components TO cortex_agent, cortex_owner, cortex_reader, cortex_service USING (true) WITH CHECK (true);


--
-- Name: compression_dictionaries everyone; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY everyone ON engine_mysql.compression_dictionaries TO cortex_agent, cortex_owner, cortex_reader, cortex_service USING (true) WITH CHECK (true);


--
-- Name: connections everyone; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY everyone ON engine_mysql.connections TO cortex_agent, cortex_reader, cortex_service USING (true) WITH CHECK (true);


--
-- Name: databases everyone; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY everyone ON engine_mysql.databases TO cortex_agent, cortex_owner, cortex_reader, cortex_service USING (true) WITH CHECK (true);


--
-- Name: events everyone; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY everyone ON engine_mysql.events TO cortex_agent, cortex_owner, cortex_reader, cortex_service USING (true) WITH CHECK (true);


--
-- Name: group_replication_actions everyone; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY everyone ON engine_mysql.group_replication_actions TO cortex_agent, cortex_owner, cortex_reader, cortex_service USING (true) WITH CHECK (true);


--
-- Name: histograms everyone; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY everyone ON engine_mysql.histograms TO cortex_agent, cortex_owner, cortex_reader, cortex_service USING (true) WITH CHECK (true);


--
-- Name: index_parts everyone; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY everyone ON engine_mysql.index_parts TO cortex_agent, cortex_owner, cortex_reader, cortex_service USING (true) WITH CHECK (true);


--
-- Name: indexes everyone; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY everyone ON engine_mysql.indexes TO cortex_agent, cortex_owner, cortex_reader, cortex_service USING (true) WITH CHECK (true);


--
-- Name: instances everyone; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY everyone ON engine_mysql.instances TO cortex_agent, cortex_owner, cortex_reader, cortex_service USING (true) WITH CHECK (true);


--
-- Name: libraries everyone; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY everyone ON engine_mysql.libraries TO cortex_agent, cortex_owner, cortex_reader, cortex_service USING (true) WITH CHECK (true);


--
-- Name: loadable_functions everyone; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY everyone ON engine_mysql.loadable_functions TO cortex_agent, cortex_owner, cortex_reader, cortex_service USING (true) WITH CHECK (true);


--
-- Name: partitionings everyone; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY everyone ON engine_mysql.partitionings TO cortex_agent, cortex_owner, cortex_reader, cortex_service USING (true) WITH CHECK (true);


--
-- Name: partitions everyone; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY everyone ON engine_mysql.partitions TO cortex_agent, cortex_owner, cortex_reader, cortex_service USING (true) WITH CHECK (true);


--
-- Name: plugins everyone; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY everyone ON engine_mysql.plugins TO cortex_agent, cortex_owner, cortex_reader, cortex_service USING (true) WITH CHECK (true);


--
-- Name: privileges everyone; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY everyone ON engine_mysql.privileges TO cortex_agent, cortex_owner, cortex_reader, cortex_service USING (true) WITH CHECK (true);


--
-- Name: replication_channels everyone; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY everyone ON engine_mysql.replication_channels TO cortex_agent, cortex_owner, cortex_reader, cortex_service USING (true) WITH CHECK (true);


--
-- Name: replication_failover_sources everyone; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY everyone ON engine_mysql.replication_failover_sources TO cortex_agent, cortex_owner, cortex_reader, cortex_service USING (true) WITH CHECK (true);


--
-- Name: replication_filters everyone; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY everyone ON engine_mysql.replication_filters TO cortex_agent, cortex_owner, cortex_reader, cortex_service USING (true) WITH CHECK (true);


--
-- Name: resource_groups everyone; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY everyone ON engine_mysql.resource_groups TO cortex_agent, cortex_owner, cortex_reader, cortex_service USING (true) WITH CHECK (true);


--
-- Name: role_grants everyone; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY everyone ON engine_mysql.role_grants TO cortex_agent, cortex_owner, cortex_reader, cortex_service USING (true) WITH CHECK (true);


--
-- Name: routine_parameters everyone; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY everyone ON engine_mysql.routine_parameters TO cortex_agent, cortex_owner, cortex_reader, cortex_service USING (true) WITH CHECK (true);


--
-- Name: routines everyone; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY everyone ON engine_mysql.routines TO cortex_agent, cortex_owner, cortex_reader, cortex_service USING (true) WITH CHECK (true);


--
-- Name: servers everyone; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY everyone ON engine_mysql.servers TO cortex_agent, cortex_owner, cortex_reader, cortex_service USING (true) WITH CHECK (true);


--
-- Name: spatial_reference_systems everyone; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY everyone ON engine_mysql.spatial_reference_systems TO cortex_agent, cortex_owner, cortex_reader, cortex_service USING (true) WITH CHECK (true);


--
-- Name: tables everyone; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY everyone ON engine_mysql.tables TO cortex_agent, cortex_owner, cortex_reader, cortex_service USING (true) WITH CHECK (true);


--
-- Name: tablespaces everyone; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY everyone ON engine_mysql.tablespaces TO cortex_agent, cortex_owner, cortex_reader, cortex_service USING (true) WITH CHECK (true);


--
-- Name: triggers everyone; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY everyone ON engine_mysql.triggers TO cortex_agent, cortex_owner, cortex_reader, cortex_service USING (true) WITH CHECK (true);


--
-- Name: views everyone; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY everyone ON engine_mysql.views TO cortex_agent, cortex_owner, cortex_reader, cortex_service USING (true) WITH CHECK (true);


--
-- Name: group_replication_actions; Type: ROW SECURITY; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE engine_mysql.group_replication_actions ENABLE ROW LEVEL SECURITY;

--
-- Name: histograms; Type: ROW SECURITY; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE engine_mysql.histograms ENABLE ROW LEVEL SECURITY;

--
-- Name: index_parts; Type: ROW SECURITY; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE engine_mysql.index_parts ENABLE ROW LEVEL SECURITY;

--
-- Name: indexes; Type: ROW SECURITY; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE engine_mysql.indexes ENABLE ROW LEVEL SECURITY;

--
-- Name: instances; Type: ROW SECURITY; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE engine_mysql.instances ENABLE ROW LEVEL SECURITY;

--
-- Name: libraries; Type: ROW SECURITY; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE engine_mysql.libraries ENABLE ROW LEVEL SECURITY;

--
-- Name: loadable_functions; Type: ROW SECURITY; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE engine_mysql.loadable_functions ENABLE ROW LEVEL SECURITY;

--
-- Name: accounts own_engine; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY own_engine ON engine_mysql.accounts USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));


--
-- Name: columns own_engine; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY own_engine ON engine_mysql.columns USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));


--
-- Name: components own_engine; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY own_engine ON engine_mysql.components USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));


--
-- Name: compression_dictionaries own_engine; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY own_engine ON engine_mysql.compression_dictionaries USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));


--
-- Name: connections own_engine; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY own_engine ON engine_mysql.connections USING ((id IN ( SELECT connections_1.id
   FROM workspace.connections connections_1
  WHERE (connections_1.engine IN ( SELECT cortex.engines_of(CURRENT_USER) AS engines_of))))) WITH CHECK ((id IN ( SELECT connections_1.id
   FROM workspace.connections connections_1
  WHERE (connections_1.engine IN ( SELECT cortex.engines_of(CURRENT_USER) AS engines_of)))));


--
-- Name: databases own_engine; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY own_engine ON engine_mysql.databases USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));


--
-- Name: events own_engine; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY own_engine ON engine_mysql.events USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));


--
-- Name: group_replication_actions own_engine; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY own_engine ON engine_mysql.group_replication_actions USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));


--
-- Name: histograms own_engine; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY own_engine ON engine_mysql.histograms USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));


--
-- Name: index_parts own_engine; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY own_engine ON engine_mysql.index_parts USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));


--
-- Name: indexes own_engine; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY own_engine ON engine_mysql.indexes USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));


--
-- Name: instances own_engine; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY own_engine ON engine_mysql.instances USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));


--
-- Name: libraries own_engine; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY own_engine ON engine_mysql.libraries USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));


--
-- Name: loadable_functions own_engine; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY own_engine ON engine_mysql.loadable_functions USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));


--
-- Name: partitionings own_engine; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY own_engine ON engine_mysql.partitionings USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));


--
-- Name: partitions own_engine; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY own_engine ON engine_mysql.partitions USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));


--
-- Name: plugins own_engine; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY own_engine ON engine_mysql.plugins USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));


--
-- Name: privileges own_engine; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY own_engine ON engine_mysql.privileges USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));


--
-- Name: replication_channels own_engine; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY own_engine ON engine_mysql.replication_channels USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));


--
-- Name: replication_failover_sources own_engine; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY own_engine ON engine_mysql.replication_failover_sources USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));


--
-- Name: replication_filters own_engine; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY own_engine ON engine_mysql.replication_filters USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));


--
-- Name: resource_groups own_engine; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY own_engine ON engine_mysql.resource_groups USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));


--
-- Name: role_grants own_engine; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY own_engine ON engine_mysql.role_grants USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));


--
-- Name: routine_parameters own_engine; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY own_engine ON engine_mysql.routine_parameters USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));


--
-- Name: routines own_engine; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY own_engine ON engine_mysql.routines USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));


--
-- Name: servers own_engine; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY own_engine ON engine_mysql.servers USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));


--
-- Name: spatial_reference_systems own_engine; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY own_engine ON engine_mysql.spatial_reference_systems USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));


--
-- Name: tables own_engine; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY own_engine ON engine_mysql.tables USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));


--
-- Name: tablespaces own_engine; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY own_engine ON engine_mysql.tablespaces USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));


--
-- Name: triggers own_engine; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY own_engine ON engine_mysql.triggers USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));


--
-- Name: views own_engine; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY own_engine ON engine_mysql.views USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));


--
-- Name: partitionings; Type: ROW SECURITY; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE engine_mysql.partitionings ENABLE ROW LEVEL SECURITY;

--
-- Name: partitions; Type: ROW SECURITY; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE engine_mysql.partitions ENABLE ROW LEVEL SECURITY;

--
-- Name: plugins; Type: ROW SECURITY; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE engine_mysql.plugins ENABLE ROW LEVEL SECURITY;

--
-- Name: privileges; Type: ROW SECURITY; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE engine_mysql.privileges ENABLE ROW LEVEL SECURITY;

--
-- Name: replication_channels; Type: ROW SECURITY; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE engine_mysql.replication_channels ENABLE ROW LEVEL SECURITY;

--
-- Name: replication_failover_sources; Type: ROW SECURITY; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE engine_mysql.replication_failover_sources ENABLE ROW LEVEL SECURITY;

--
-- Name: replication_filters; Type: ROW SECURITY; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE engine_mysql.replication_filters ENABLE ROW LEVEL SECURITY;

--
-- Name: resource_groups; Type: ROW SECURITY; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE engine_mysql.resource_groups ENABLE ROW LEVEL SECURITY;

--
-- Name: role_grants; Type: ROW SECURITY; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE engine_mysql.role_grants ENABLE ROW LEVEL SECURITY;

--
-- Name: routine_parameters; Type: ROW SECURITY; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE engine_mysql.routine_parameters ENABLE ROW LEVEL SECURITY;

--
-- Name: routines; Type: ROW SECURITY; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE engine_mysql.routines ENABLE ROW LEVEL SECURITY;

--
-- Name: servers; Type: ROW SECURITY; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE engine_mysql.servers ENABLE ROW LEVEL SECURITY;

--
-- Name: spatial_reference_systems; Type: ROW SECURITY; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE engine_mysql.spatial_reference_systems ENABLE ROW LEVEL SECURITY;

--
-- Name: tables; Type: ROW SECURITY; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE engine_mysql.tables ENABLE ROW LEVEL SECURITY;

--
-- Name: tablespaces; Type: ROW SECURITY; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE engine_mysql.tablespaces ENABLE ROW LEVEL SECURITY;

--
-- Name: triggers; Type: ROW SECURITY; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE engine_mysql.triggers ENABLE ROW LEVEL SECURITY;

--
-- Name: views; Type: ROW SECURITY; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE engine_mysql.views ENABLE ROW LEVEL SECURITY;

--
-- Name: column_uses; Type: ROW SECURITY; Schema: insight; Owner: insight_owner
--

ALTER TABLE insight.column_uses ENABLE ROW LEVEL SECURITY;

--
-- Name: column_uses everyone; Type: POLICY; Schema: insight; Owner: insight_owner
--

CREATE POLICY everyone ON insight.column_uses TO cortex_agent, cortex_owner, cortex_reader, cortex_service USING (true) WITH CHECK (true);


--
-- Name: finding_objects everyone; Type: POLICY; Schema: insight; Owner: insight_owner
--

CREATE POLICY everyone ON insight.finding_objects TO cortex_agent, cortex_owner, cortex_reader, cortex_service USING (true) WITH CHECK (true);


--
-- Name: findings everyone; Type: POLICY; Schema: insight; Owner: insight_owner
--

CREATE POLICY everyone ON insight.findings TO cortex_agent, cortex_owner, cortex_reader, cortex_service USING (true) WITH CHECK (true);


--
-- Name: link_builds everyone; Type: POLICY; Schema: insight; Owner: insight_owner
--

CREATE POLICY everyone ON insight.link_builds TO cortex_agent, cortex_owner, cortex_reader, cortex_service USING (true) WITH CHECK (true);


--
-- Name: links everyone; Type: POLICY; Schema: insight; Owner: insight_owner
--

CREATE POLICY everyone ON insight.links TO cortex_agent, cortex_owner, cortex_reader, cortex_service USING (true) WITH CHECK (true);


--
-- Name: routine_steps everyone; Type: POLICY; Schema: insight; Owner: insight_owner
--

CREATE POLICY everyone ON insight.routine_steps TO cortex_agent, cortex_owner, cortex_reader, cortex_service USING (true) WITH CHECK (true);


--
-- Name: finding_objects; Type: ROW SECURITY; Schema: insight; Owner: insight_owner
--

ALTER TABLE insight.finding_objects ENABLE ROW LEVEL SECURITY;

--
-- Name: findings; Type: ROW SECURITY; Schema: insight; Owner: insight_owner
--

ALTER TABLE insight.findings ENABLE ROW LEVEL SECURITY;

--
-- Name: link_builds; Type: ROW SECURITY; Schema: insight; Owner: insight_owner
--

ALTER TABLE insight.link_builds ENABLE ROW LEVEL SECURITY;

--
-- Name: links; Type: ROW SECURITY; Schema: insight; Owner: insight_owner
--

ALTER TABLE insight.links ENABLE ROW LEVEL SECURITY;

--
-- Name: column_uses own_engine; Type: POLICY; Schema: insight; Owner: insight_owner
--

CREATE POLICY own_engine ON insight.column_uses USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));


--
-- Name: finding_objects own_engine; Type: POLICY; Schema: insight; Owner: insight_owner
--

CREATE POLICY own_engine ON insight.finding_objects USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));


--
-- Name: findings own_engine; Type: POLICY; Schema: insight; Owner: insight_owner
--

CREATE POLICY own_engine ON insight.findings USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));


--
-- Name: link_builds own_engine; Type: POLICY; Schema: insight; Owner: insight_owner
--

CREATE POLICY own_engine ON insight.link_builds USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));


--
-- Name: links own_engine; Type: POLICY; Schema: insight; Owner: insight_owner
--

CREATE POLICY own_engine ON insight.links USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));


--
-- Name: routine_steps own_engine; Type: POLICY; Schema: insight; Owner: insight_owner
--

CREATE POLICY own_engine ON insight.routine_steps USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));


--
-- Name: routine_steps; Type: ROW SECURITY; Schema: insight; Owner: insight_owner
--

ALTER TABLE insight.routine_steps ENABLE ROW LEVEL SECURITY;

--
-- Name: capture_items; Type: ROW SECURITY; Schema: sonar; Owner: sonar_owner
--

ALTER TABLE sonar.capture_items ENABLE ROW LEVEL SECURITY;

--
-- Name: capture_kinds; Type: ROW SECURITY; Schema: sonar; Owner: sonar_owner
--

ALTER TABLE sonar.capture_kinds ENABLE ROW LEVEL SECURITY;

--
-- Name: capture_rows; Type: ROW SECURITY; Schema: sonar; Owner: sonar_owner
--

ALTER TABLE sonar.capture_rows ENABLE ROW LEVEL SECURITY;

--
-- Name: captures; Type: ROW SECURITY; Schema: sonar; Owner: sonar_owner
--

ALTER TABLE sonar.captures ENABLE ROW LEVEL SECURITY;

--
-- Name: capture_items everyone; Type: POLICY; Schema: sonar; Owner: sonar_owner
--

CREATE POLICY everyone ON sonar.capture_items TO cortex_agent, cortex_owner, cortex_reader, cortex_service, sonar_service USING (true) WITH CHECK (true);


--
-- Name: capture_kinds everyone; Type: POLICY; Schema: sonar; Owner: sonar_owner
--

CREATE POLICY everyone ON sonar.capture_kinds TO cortex_agent, cortex_owner, cortex_reader, cortex_service, sonar_service USING (true) WITH CHECK (true);


--
-- Name: capture_rows everyone; Type: POLICY; Schema: sonar; Owner: sonar_owner
--

CREATE POLICY everyone ON sonar.capture_rows TO cortex_agent, cortex_owner, cortex_reader, cortex_service, sonar_service USING (true) WITH CHECK (true);


--
-- Name: captures everyone; Type: POLICY; Schema: sonar; Owner: sonar_owner
--

CREATE POLICY everyone ON sonar.captures TO cortex_agent, cortex_owner, cortex_reader, cortex_service, sonar_service USING (true) WITH CHECK (true);


--
-- Name: index_activity everyone; Type: POLICY; Schema: sonar; Owner: sonar_owner
--

CREATE POLICY everyone ON sonar.index_activity TO cortex_agent, cortex_owner, cortex_reader, cortex_service, sonar_service USING (true) WITH CHECK (true);


--
-- Name: object_activity everyone; Type: POLICY; Schema: sonar; Owner: sonar_owner
--

CREATE POLICY everyone ON sonar.object_activity TO cortex_agent, cortex_owner, cortex_reader, cortex_service, sonar_service USING (true) WITH CHECK (true);


--
-- Name: object_sizes everyone; Type: POLICY; Schema: sonar; Owner: sonar_owner
--

CREATE POLICY everyone ON sonar.object_sizes TO cortex_agent, cortex_owner, cortex_reader, cortex_service, sonar_service USING (true) WITH CHECK (true);


--
-- Name: population_checks everyone; Type: POLICY; Schema: sonar; Owner: sonar_owner
--

CREATE POLICY everyone ON sonar.population_checks TO cortex_agent, cortex_owner, cortex_reader, cortex_service, sonar_service USING (true) WITH CHECK (true);


--
-- Name: population_items everyone; Type: POLICY; Schema: sonar; Owner: sonar_owner
--

CREATE POLICY everyone ON sonar.population_items TO cortex_agent, cortex_owner, cortex_reader, cortex_service, sonar_service USING (true) WITH CHECK (true);


--
-- Name: populations everyone; Type: POLICY; Schema: sonar; Owner: sonar_owner
--

CREATE POLICY everyone ON sonar.populations TO cortex_agent, cortex_owner, cortex_reader, cortex_service, sonar_service USING (true) WITH CHECK (true);


--
-- Name: settings everyone; Type: POLICY; Schema: sonar; Owner: sonar_owner
--

CREATE POLICY everyone ON sonar.settings TO cortex_agent, cortex_owner, cortex_reader, cortex_service, sonar_service USING (true) WITH CHECK (true);


--
-- Name: statement_digests everyone; Type: POLICY; Schema: sonar; Owner: sonar_owner
--

CREATE POLICY everyone ON sonar.statement_digests TO cortex_agent, cortex_owner, cortex_reader, cortex_service, sonar_service USING (true) WITH CHECK (true);


--
-- Name: steps everyone; Type: POLICY; Schema: sonar; Owner: sonar_owner
--

CREATE POLICY everyone ON sonar.steps TO cortex_agent, cortex_owner, cortex_reader, cortex_service, sonar_service USING (true) WITH CHECK (true);


--
-- Name: workspace_settings everyone; Type: POLICY; Schema: sonar; Owner: sonar_owner
--

CREATE POLICY everyone ON sonar.workspace_settings TO cortex_agent, cortex_owner, cortex_reader, cortex_service, sonar_service USING (true) WITH CHECK (true);


--
-- Name: index_activity; Type: ROW SECURITY; Schema: sonar; Owner: sonar_owner
--

ALTER TABLE sonar.index_activity ENABLE ROW LEVEL SECURITY;

--
-- Name: object_activity; Type: ROW SECURITY; Schema: sonar; Owner: sonar_owner
--

ALTER TABLE sonar.object_activity ENABLE ROW LEVEL SECURITY;

--
-- Name: object_sizes; Type: ROW SECURITY; Schema: sonar; Owner: sonar_owner
--

ALTER TABLE sonar.object_sizes ENABLE ROW LEVEL SECURITY;

--
-- Name: capture_items own_engine; Type: POLICY; Schema: sonar; Owner: sonar_owner
--

CREATE POLICY own_engine ON sonar.capture_items USING ((capture IN ( SELECT c.id
   FROM sonar.captures c
  WHERE (c.engine IN ( SELECT cortex.engines_of(CURRENT_USER) AS engines_of))))) WITH CHECK ((capture IN ( SELECT c.id
   FROM sonar.captures c
  WHERE (c.engine IN ( SELECT cortex.engines_of(CURRENT_USER) AS engines_of)))));


--
-- Name: capture_rows own_engine; Type: POLICY; Schema: sonar; Owner: sonar_owner
--

CREATE POLICY own_engine ON sonar.capture_rows USING ((capture IN ( SELECT c.id
   FROM sonar.captures c
  WHERE (c.engine IN ( SELECT cortex.engines_of(CURRENT_USER) AS engines_of))))) WITH CHECK ((capture IN ( SELECT c.id
   FROM sonar.captures c
  WHERE (c.engine IN ( SELECT cortex.engines_of(CURRENT_USER) AS engines_of)))));


--
-- Name: captures own_engine; Type: POLICY; Schema: sonar; Owner: sonar_owner
--

CREATE POLICY own_engine ON sonar.captures USING ((engine IN ( SELECT cortex.engines_of(CURRENT_USER) AS engines_of))) WITH CHECK ((engine IN ( SELECT cortex.engines_of(CURRENT_USER) AS engines_of)));


--
-- Name: index_activity own_engine; Type: POLICY; Schema: sonar; Owner: sonar_owner
--

CREATE POLICY own_engine ON sonar.index_activity USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));


--
-- Name: object_activity own_engine; Type: POLICY; Schema: sonar; Owner: sonar_owner
--

CREATE POLICY own_engine ON sonar.object_activity USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));


--
-- Name: object_sizes own_engine; Type: POLICY; Schema: sonar; Owner: sonar_owner
--

CREATE POLICY own_engine ON sonar.object_sizes USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));


--
-- Name: statement_digests own_engine; Type: POLICY; Schema: sonar; Owner: sonar_owner
--

CREATE POLICY own_engine ON sonar.statement_digests USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));


--
-- Name: population_checks; Type: ROW SECURITY; Schema: sonar; Owner: sonar_owner
--

ALTER TABLE sonar.population_checks ENABLE ROW LEVEL SECURITY;

--
-- Name: population_items; Type: ROW SECURITY; Schema: sonar; Owner: sonar_owner
--

ALTER TABLE sonar.population_items ENABLE ROW LEVEL SECURITY;

--
-- Name: populations; Type: ROW SECURITY; Schema: sonar; Owner: sonar_owner
--

ALTER TABLE sonar.populations ENABLE ROW LEVEL SECURITY;

--
-- Name: settings; Type: ROW SECURITY; Schema: sonar; Owner: sonar_owner
--

ALTER TABLE sonar.settings ENABLE ROW LEVEL SECURITY;

--
-- Name: statement_digests; Type: ROW SECURITY; Schema: sonar; Owner: sonar_owner
--

ALTER TABLE sonar.statement_digests ENABLE ROW LEVEL SECURITY;

--
-- Name: steps; Type: ROW SECURITY; Schema: sonar; Owner: sonar_owner
--

ALTER TABLE sonar.steps ENABLE ROW LEVEL SECURITY;

--
-- Name: workspace_settings; Type: ROW SECURITY; Schema: sonar; Owner: sonar_owner
--

ALTER TABLE sonar.workspace_settings ENABLE ROW LEVEL SECURITY;

--
-- Name: categories; Type: ROW SECURITY; Schema: ui; Owner: ui_owner
--

ALTER TABLE ui.categories ENABLE ROW LEVEL SECURITY;

--
-- Name: category_members; Type: ROW SECURITY; Schema: ui; Owner: ui_owner
--

ALTER TABLE ui.category_members ENABLE ROW LEVEL SECURITY;

--
-- Name: categories everyone; Type: POLICY; Schema: ui; Owner: ui_owner
--

CREATE POLICY everyone ON ui.categories TO cortex_agent, cortex_owner, cortex_reader, cortex_service USING (true) WITH CHECK (true);


--
-- Name: category_members everyone; Type: POLICY; Schema: ui; Owner: ui_owner
--

CREATE POLICY everyone ON ui.category_members TO cortex_agent, cortex_owner, cortex_reader, cortex_service USING (true) WITH CHECK (true);


--
-- Name: categories own_engine; Type: POLICY; Schema: ui; Owner: ui_owner
--

CREATE POLICY own_engine ON ui.categories USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));


--
-- Name: category_members own_engine; Type: POLICY; Schema: ui; Owner: ui_owner
--

CREATE POLICY own_engine ON ui.category_members USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));


--
-- Name: connections; Type: ROW SECURITY; Schema: workspace; Owner: workspace_owner
--

ALTER TABLE workspace.connections ENABLE ROW LEVEL SECURITY;

--
-- Name: design_connections; Type: ROW SECURITY; Schema: workspace; Owner: workspace_owner
--

ALTER TABLE workspace.design_connections ENABLE ROW LEVEL SECURITY;

--
-- Name: connections everyone; Type: POLICY; Schema: workspace; Owner: workspace_owner
--

CREATE POLICY everyone ON workspace.connections TO cortex_agent, cortex_reader, cortex_service USING (true) WITH CHECK (true);


--
-- Name: design_connections everyone; Type: POLICY; Schema: workspace; Owner: workspace_owner
--

CREATE POLICY everyone ON workspace.design_connections TO cortex_agent, cortex_owner, cortex_reader, cortex_service, sonar_service USING (true) WITH CHECK (true);


--
-- Name: workspaces everyone; Type: POLICY; Schema: workspace; Owner: workspace_owner
--

CREATE POLICY everyone ON workspace.workspaces TO cortex_agent, cortex_owner, cortex_reader, cortex_service USING (true) WITH CHECK (true);


--
-- Name: connections own_engine; Type: POLICY; Schema: workspace; Owner: workspace_owner
--

CREATE POLICY own_engine ON workspace.connections USING ((engine IN ( SELECT cortex.engines_of(CURRENT_USER) AS engines_of))) WITH CHECK ((engine IN ( SELECT cortex.engines_of(CURRENT_USER) AS engines_of)));


--
-- Name: design_connections own_engine; Type: POLICY; Schema: workspace; Owner: workspace_owner
--

CREATE POLICY own_engine ON workspace.design_connections USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));


--
-- Name: workspaces; Type: ROW SECURITY; Schema: workspace; Owner: workspace_owner
--

ALTER TABLE workspace.workspaces ENABLE ROW LEVEL SECURITY;

--
-- Name: SCHEMA cortex; Type: ACL; Schema: -; Owner: cortex_owner
--

GRANT USAGE ON SCHEMA cortex TO cortex_agent;
GRANT USAGE ON SCHEMA cortex TO cortex_reader;
GRANT USAGE ON SCHEMA cortex TO cortex_service;
GRANT USAGE ON SCHEMA cortex TO engine_mysql_owner;
GRANT USAGE ON SCHEMA cortex TO engine_mysql_service;
GRANT USAGE ON SCHEMA cortex TO insight_owner;
GRANT USAGE ON SCHEMA cortex TO insight_service;
GRANT USAGE ON SCHEMA cortex TO knowledge_owner;
GRANT USAGE ON SCHEMA cortex TO knowledge_service;
GRANT USAGE ON SCHEMA cortex TO sonar_owner;
GRANT USAGE ON SCHEMA cortex TO sonar_service;
GRANT USAGE ON SCHEMA cortex TO ui_owner;
GRANT USAGE ON SCHEMA cortex TO ui_service;
GRANT USAGE ON SCHEMA cortex TO workspace_owner;
GRANT USAGE ON SCHEMA cortex TO workspace_service;


--
-- Name: SCHEMA engine_mysql; Type: ACL; Schema: -; Owner: engine_mysql_owner
--

GRANT USAGE ON SCHEMA engine_mysql TO cortex_agent;
GRANT USAGE ON SCHEMA engine_mysql TO cortex_owner WITH GRANT OPTION;
GRANT USAGE ON SCHEMA engine_mysql TO cortex_reader;
GRANT USAGE ON SCHEMA engine_mysql TO cortex_service;
GRANT USAGE ON SCHEMA engine_mysql TO engine_mysql_service;
SET SESSION AUTHORIZATION cortex_owner;
GRANT USAGE ON SCHEMA engine_mysql TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT USAGE ON SCHEMA engine_mysql TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT USAGE ON SCHEMA engine_mysql TO knowledge_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT USAGE ON SCHEMA engine_mysql TO knowledge_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT USAGE ON SCHEMA engine_mysql TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT USAGE ON SCHEMA engine_mysql TO ui_service;
RESET SESSION AUTHORIZATION;


--
-- Name: SCHEMA extensions; Type: ACL; Schema: -; Owner: cortex_owner
--

GRANT USAGE ON SCHEMA extensions TO PUBLIC;


--
-- Name: SCHEMA insight; Type: ACL; Schema: -; Owner: insight_owner
--

GRANT USAGE ON SCHEMA insight TO cortex_agent;
GRANT USAGE ON SCHEMA insight TO cortex_owner;
GRANT USAGE ON SCHEMA insight TO cortex_reader;
GRANT USAGE ON SCHEMA insight TO cortex_service;
GRANT USAGE ON SCHEMA insight TO insight_service;


--
-- Name: SCHEMA knowledge; Type: ACL; Schema: -; Owner: knowledge_owner
--

GRANT USAGE ON SCHEMA knowledge TO cortex_agent;
GRANT USAGE ON SCHEMA knowledge TO cortex_owner WITH GRANT OPTION;
GRANT USAGE ON SCHEMA knowledge TO cortex_reader;
GRANT USAGE ON SCHEMA knowledge TO cortex_service;
GRANT USAGE ON SCHEMA knowledge TO knowledge_service;
SET SESSION AUTHORIZATION cortex_owner;
GRANT USAGE ON SCHEMA knowledge TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT USAGE ON SCHEMA knowledge TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT USAGE ON SCHEMA knowledge TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT USAGE ON SCHEMA knowledge TO ui_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT USAGE ON SCHEMA knowledge TO engine_mysql_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT USAGE ON SCHEMA knowledge TO engine_mysql_service;
RESET SESSION AUTHORIZATION;


--
-- Name: SCHEMA public; Type: ACL; Schema: -; Owner: pg_database_owner
--

REVOKE USAGE ON SCHEMA public FROM PUBLIC;


--
-- Name: SCHEMA sonar; Type: ACL; Schema: -; Owner: sonar_owner
--

GRANT USAGE ON SCHEMA sonar TO cortex_agent;
GRANT USAGE ON SCHEMA sonar TO cortex_owner;
GRANT USAGE ON SCHEMA sonar TO cortex_reader;
GRANT USAGE ON SCHEMA sonar TO cortex_service;
GRANT USAGE ON SCHEMA sonar TO engine_mysql_owner;
GRANT USAGE ON SCHEMA sonar TO engine_mysql_service;
GRANT USAGE ON SCHEMA sonar TO sonar_service;


--
-- Name: SCHEMA ui; Type: ACL; Schema: -; Owner: ui_owner
--

GRANT USAGE ON SCHEMA ui TO cortex_agent;
GRANT USAGE ON SCHEMA ui TO cortex_owner;
GRANT USAGE ON SCHEMA ui TO cortex_reader;
GRANT USAGE ON SCHEMA ui TO cortex_service;
GRANT USAGE ON SCHEMA ui TO ui_service;


--
-- Name: SCHEMA workspace; Type: ACL; Schema: -; Owner: workspace_owner
--

GRANT USAGE ON SCHEMA workspace TO cortex_agent;
GRANT USAGE ON SCHEMA workspace TO cortex_owner WITH GRANT OPTION;
GRANT USAGE ON SCHEMA workspace TO cortex_reader;
GRANT USAGE ON SCHEMA workspace TO cortex_service;
GRANT USAGE ON SCHEMA workspace TO engine_mysql_owner;
GRANT USAGE ON SCHEMA workspace TO engine_mysql_service;
GRANT USAGE ON SCHEMA workspace TO sonar_owner;
GRANT USAGE ON SCHEMA workspace TO sonar_service;
GRANT USAGE ON SCHEMA workspace TO workspace_service;


--
-- Name: FUNCTION attach_history(ns text, tabs text[]); Type: ACL; Schema: cortex; Owner: cortex_owner
--

REVOKE ALL ON FUNCTION cortex.attach_history(ns text, tabs text[]) FROM PUBLIC;
GRANT ALL ON FUNCTION cortex.attach_history(ns text, tabs text[]) TO engine_mysql_owner;
GRANT ALL ON FUNCTION cortex.attach_history(ns text, tabs text[]) TO insight_owner;
GRANT ALL ON FUNCTION cortex.attach_history(ns text, tabs text[]) TO knowledge_owner;
GRANT ALL ON FUNCTION cortex.attach_history(ns text, tabs text[]) TO ui_owner;


--
-- Name: FUNCTION check_design(); Type: ACL; Schema: cortex; Owner: cortex_owner
--

REVOKE ALL ON FUNCTION cortex.check_design() FROM PUBLIC;


--
-- Name: FUNCTION check_object(); Type: ACL; Schema: cortex; Owner: cortex_owner
--

REVOKE ALL ON FUNCTION cortex.check_object() FROM PUBLIC;


--
-- Name: FUNCTION check_operation(); Type: ACL; Schema: cortex; Owner: cortex_owner
--

REVOKE ALL ON FUNCTION cortex.check_operation() FROM PUBLIC;


--
-- Name: FUNCTION check_plugin(plugin text); Type: ACL; Schema: cortex; Owner: cortex_owner
--

REVOKE ALL ON FUNCTION cortex.check_plugin(plugin text) FROM PUBLIC;


--
-- Name: FUNCTION constraint_columns_target_matches(); Type: ACL; Schema: cortex; Owner: cortex_owner
--

REVOKE ALL ON FUNCTION cortex.constraint_columns_target_matches() FROM PUBLIC;


--
-- Name: FUNCTION designs_of(asking name); Type: ACL; Schema: cortex; Owner: cortex_owner
--

REVOKE ALL ON FUNCTION cortex.designs_of(asking name) FROM PUBLIC;
GRANT ALL ON FUNCTION cortex.designs_of(asking name) TO cortex_agent;
GRANT ALL ON FUNCTION cortex.designs_of(asking name) TO cortex_reader;
GRANT ALL ON FUNCTION cortex.designs_of(asking name) TO cortex_service;
GRANT ALL ON FUNCTION cortex.designs_of(asking name) TO engine_mysql_owner;
GRANT ALL ON FUNCTION cortex.designs_of(asking name) TO engine_mysql_service;
GRANT ALL ON FUNCTION cortex.designs_of(asking name) TO insight_owner;
GRANT ALL ON FUNCTION cortex.designs_of(asking name) TO insight_service;
GRANT ALL ON FUNCTION cortex.designs_of(asking name) TO knowledge_owner;
GRANT ALL ON FUNCTION cortex.designs_of(asking name) TO knowledge_service;
GRANT ALL ON FUNCTION cortex.designs_of(asking name) TO sonar_owner;
GRANT ALL ON FUNCTION cortex.designs_of(asking name) TO sonar_service;
GRANT ALL ON FUNCTION cortex.designs_of(asking name) TO ui_owner;
GRANT ALL ON FUNCTION cortex.designs_of(asking name) TO ui_service;
GRANT ALL ON FUNCTION cortex.designs_of(asking name) TO workspace_owner;
GRANT ALL ON FUNCTION cortex.designs_of(asking name) TO workspace_service;


--
-- Name: FUNCTION engines_of(asking name); Type: ACL; Schema: cortex; Owner: cortex_owner
--

REVOKE ALL ON FUNCTION cortex.engines_of(asking name) FROM PUBLIC;
GRANT ALL ON FUNCTION cortex.engines_of(asking name) TO cortex_agent;
GRANT ALL ON FUNCTION cortex.engines_of(asking name) TO cortex_reader;
GRANT ALL ON FUNCTION cortex.engines_of(asking name) TO cortex_service;
GRANT ALL ON FUNCTION cortex.engines_of(asking name) TO engine_mysql_owner;
GRANT ALL ON FUNCTION cortex.engines_of(asking name) TO engine_mysql_service;
GRANT ALL ON FUNCTION cortex.engines_of(asking name) TO insight_service;
GRANT ALL ON FUNCTION cortex.engines_of(asking name) TO knowledge_service;
GRANT ALL ON FUNCTION cortex.engines_of(asking name) TO sonar_service;
GRANT ALL ON FUNCTION cortex.engines_of(asking name) TO ui_service;
GRANT ALL ON FUNCTION cortex.engines_of(asking name) TO workspace_service;


--
-- Name: FUNCTION fence(ns text, tabs text[]); Type: ACL; Schema: cortex; Owner: cortex_owner
--

REVOKE ALL ON FUNCTION cortex.fence(ns text, tabs text[]) FROM PUBLIC;
GRANT ALL ON FUNCTION cortex.fence(ns text, tabs text[]) TO engine_mysql_owner;
GRANT ALL ON FUNCTION cortex.fence(ns text, tabs text[]) TO insight_owner;
GRANT ALL ON FUNCTION cortex.fence(ns text, tabs text[]) TO knowledge_owner;
GRANT ALL ON FUNCTION cortex.fence(ns text, tabs text[]) TO ui_owner;


--
-- Name: FUNCTION fit_plugin(plugin text); Type: ACL; Schema: cortex; Owner: cortex_owner
--

REVOKE ALL ON FUNCTION cortex.fit_plugin(plugin text) FROM PUBLIC;
GRANT ALL ON FUNCTION cortex.fit_plugin(plugin text) TO engine_mysql_owner;
GRANT ALL ON FUNCTION cortex.fit_plugin(plugin text) TO insight_owner;
GRANT ALL ON FUNCTION cortex.fit_plugin(plugin text) TO knowledge_owner;
GRANT ALL ON FUNCTION cortex.fit_plugin(plugin text) TO ui_owner;


--
-- Name: FUNCTION grant_global(ns text, t text); Type: ACL; Schema: cortex; Owner: cortex_owner
--

REVOKE ALL ON FUNCTION cortex.grant_global(ns text, t text) FROM PUBLIC;


--
-- Name: FUNCTION log_row(); Type: ACL; Schema: cortex; Owner: cortex_owner
--

REVOKE ALL ON FUNCTION cortex.log_row() FROM PUBLIC;
GRANT ALL ON FUNCTION cortex.log_row() TO engine_mysql_owner;
GRANT ALL ON FUNCTION cortex.log_row() TO insight_owner;
GRANT ALL ON FUNCTION cortex.log_row() TO knowledge_owner;
GRANT ALL ON FUNCTION cortex.log_row() TO ui_owner;


--
-- Name: FUNCTION notify_design_deleted(); Type: ACL; Schema: cortex; Owner: cortex_owner
--

REVOKE ALL ON FUNCTION cortex.notify_design_deleted() FROM PUBLIC;


--
-- Name: FUNCTION notify_turn(); Type: ACL; Schema: cortex; Owner: cortex_owner
--

REVOKE ALL ON FUNCTION cortex.notify_turn() FROM PUBLIC;


--
-- Name: FUNCTION open_globals(plugin text); Type: ACL; Schema: cortex; Owner: cortex_owner
--

REVOKE ALL ON FUNCTION cortex.open_globals(plugin text) FROM PUBLIC;


--
-- Name: FUNCTION open_to(plugin text); Type: ACL; Schema: cortex; Owner: cortex_owner
--

REVOKE ALL ON FUNCTION cortex.open_to(plugin text) FROM PUBLIC;


--
-- Name: FUNCTION plug_in(plugin text); Type: ACL; Schema: cortex; Owner: cortex_owner
--

REVOKE ALL ON FUNCTION cortex.plug_in(plugin text) FROM PUBLIC;


--
-- Name: FUNCTION share_globals(plugin text); Type: ACL; Schema: cortex; Owner: cortex_owner
--

REVOKE ALL ON FUNCTION cortex.share_globals(plugin text) FROM PUBLIC;
GRANT ALL ON FUNCTION cortex.share_globals(plugin text) TO engine_mysql_owner;
GRANT ALL ON FUNCTION cortex.share_globals(plugin text) TO insight_owner;
GRANT ALL ON FUNCTION cortex.share_globals(plugin text) TO knowledge_owner;
GRANT ALL ON FUNCTION cortex.share_globals(plugin text) TO ui_owner;


--
-- Name: FUNCTION undo(turn uuid); Type: ACL; Schema: cortex; Owner: cortex_owner
--

REVOKE ALL ON FUNCTION cortex.undo(turn uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION cortex.undo(turn uuid) TO cortex_agent;
GRANT ALL ON FUNCTION cortex.undo(turn uuid) TO cortex_service;


--
-- Name: FUNCTION check_flavor(); Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

REVOKE ALL ON FUNCTION engine_mysql.check_flavor() FROM PUBLIC;


--
-- Name: FUNCTION analyze_capture(capture uuid); Type: ACL; Schema: sonar; Owner: sonar_owner
--

REVOKE ALL ON FUNCTION sonar.analyze_capture(capture uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION sonar.analyze_capture(capture uuid) TO sonar_service;


--
-- Name: FUNCTION capture_partitioned(); Type: ACL; Schema: sonar; Owner: sonar_owner
--

REVOKE ALL ON FUNCTION sonar.capture_partitioned() FROM PUBLIC;
GRANT ALL ON FUNCTION sonar.capture_partitioned() TO sonar_service;


--
-- Name: FUNCTION drop_capture(capture uuid); Type: ACL; Schema: sonar; Owner: sonar_owner
--

REVOKE ALL ON FUNCTION sonar.drop_capture(capture uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION sonar.drop_capture(capture uuid) TO sonar_service;


--
-- Name: FUNCTION open_capture(capture uuid); Type: ACL; Schema: sonar; Owner: sonar_owner
--

REVOKE ALL ON FUNCTION sonar.open_capture(capture uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION sonar.open_capture(capture uuid) TO sonar_service;


--
-- Name: TABLE branches; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT SELECT ON TABLE cortex.branches TO cortex_agent;
GRANT SELECT ON TABLE cortex.branches TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.branches TO cortex_service;


--
-- Name: TABLE columns; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT REFERENCES ON TABLE cortex.columns TO engine_mysql_owner;
GRANT REFERENCES ON TABLE cortex.columns TO insight_owner;
GRANT REFERENCES ON TABLE cortex.columns TO knowledge_owner;
GRANT REFERENCES ON TABLE cortex.columns TO ui_owner;
GRANT SELECT ON TABLE cortex.columns TO cortex_reader;
GRANT SELECT ON TABLE cortex.columns TO insight_service;
GRANT SELECT ON TABLE cortex.columns TO knowledge_service;
GRANT SELECT ON TABLE cortex.columns TO ui_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.columns TO cortex_agent;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.columns TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.columns TO engine_mysql_service;


--
-- Name: TABLE constraint_columns; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT REFERENCES ON TABLE cortex.constraint_columns TO engine_mysql_owner;
GRANT REFERENCES ON TABLE cortex.constraint_columns TO insight_owner;
GRANT REFERENCES ON TABLE cortex.constraint_columns TO knowledge_owner;
GRANT REFERENCES ON TABLE cortex.constraint_columns TO ui_owner;
GRANT SELECT ON TABLE cortex.constraint_columns TO cortex_reader;
GRANT SELECT ON TABLE cortex.constraint_columns TO insight_service;
GRANT SELECT ON TABLE cortex.constraint_columns TO knowledge_service;
GRANT SELECT ON TABLE cortex.constraint_columns TO ui_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.constraint_columns TO cortex_agent;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.constraint_columns TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.constraint_columns TO engine_mysql_service;


--
-- Name: TABLE constraints; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT REFERENCES ON TABLE cortex.constraints TO engine_mysql_owner;
GRANT REFERENCES ON TABLE cortex.constraints TO insight_owner;
GRANT REFERENCES ON TABLE cortex.constraints TO knowledge_owner;
GRANT REFERENCES ON TABLE cortex.constraints TO ui_owner;
GRANT SELECT ON TABLE cortex.constraints TO cortex_reader;
GRANT SELECT ON TABLE cortex.constraints TO insight_service;
GRANT SELECT ON TABLE cortex.constraints TO knowledge_service;
GRANT SELECT ON TABLE cortex.constraints TO ui_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.constraints TO cortex_agent;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.constraints TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.constraints TO engine_mysql_service;


--
-- Name: TABLE dependencies; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT SELECT ON TABLE cortex.dependencies TO cortex_reader;
GRANT SELECT ON TABLE cortex.dependencies TO insight_service;
GRANT SELECT ON TABLE cortex.dependencies TO knowledge_service;
GRANT SELECT ON TABLE cortex.dependencies TO ui_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.dependencies TO cortex_agent;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.dependencies TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.dependencies TO engine_mysql_service;


--
-- Name: TABLE designs; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT REFERENCES ON TABLE cortex.designs TO engine_mysql_owner;
GRANT REFERENCES ON TABLE cortex.designs TO insight_owner;
GRANT REFERENCES ON TABLE cortex.designs TO knowledge_owner;
GRANT REFERENCES ON TABLE cortex.designs TO sonar_owner;
GRANT REFERENCES ON TABLE cortex.designs TO ui_owner;
GRANT REFERENCES ON TABLE cortex.designs TO workspace_owner;
GRANT SELECT ON TABLE cortex.designs TO cortex_agent;
GRANT SELECT ON TABLE cortex.designs TO cortex_reader;
GRANT SELECT ON TABLE cortex.designs TO engine_mysql_service;
GRANT SELECT ON TABLE cortex.designs TO insight_service;
GRANT SELECT ON TABLE cortex.designs TO knowledge_service;
GRANT SELECT ON TABLE cortex.designs TO ui_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.designs TO cortex_service;


--
-- Name: TABLE engine_flavors; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT REFERENCES ON TABLE cortex.engine_flavors TO engine_mysql_owner;
GRANT REFERENCES ON TABLE cortex.engine_flavors TO insight_owner;
GRANT REFERENCES ON TABLE cortex.engine_flavors TO knowledge_owner;
GRANT REFERENCES ON TABLE cortex.engine_flavors TO sonar_owner;
GRANT REFERENCES ON TABLE cortex.engine_flavors TO ui_owner;
GRANT SELECT ON TABLE cortex.engine_flavors TO cortex_agent;
GRANT SELECT ON TABLE cortex.engine_flavors TO cortex_reader;
GRANT SELECT ON TABLE cortex.engine_flavors TO cortex_service;
GRANT SELECT ON TABLE cortex.engine_flavors TO engine_mysql_service;
GRANT SELECT ON TABLE cortex.engine_flavors TO insight_service;
GRANT SELECT ON TABLE cortex.engine_flavors TO knowledge_service;
GRANT SELECT ON TABLE cortex.engine_flavors TO ui_service;


--
-- Name: TABLE engine_versions; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT REFERENCES ON TABLE cortex.engine_versions TO engine_mysql_owner;
GRANT REFERENCES ON TABLE cortex.engine_versions TO insight_owner;
GRANT REFERENCES ON TABLE cortex.engine_versions TO knowledge_owner;
GRANT REFERENCES ON TABLE cortex.engine_versions TO ui_owner;
GRANT SELECT ON TABLE cortex.engine_versions TO cortex_agent;
GRANT SELECT ON TABLE cortex.engine_versions TO cortex_reader;
GRANT SELECT ON TABLE cortex.engine_versions TO cortex_service;
GRANT SELECT ON TABLE cortex.engine_versions TO engine_mysql_service;
GRANT SELECT ON TABLE cortex.engine_versions TO insight_service;
GRANT SELECT ON TABLE cortex.engine_versions TO knowledge_service;
GRANT SELECT ON TABLE cortex.engine_versions TO ui_service;


--
-- Name: TABLE engines; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT REFERENCES ON TABLE cortex.engines TO engine_mysql_owner;
GRANT REFERENCES ON TABLE cortex.engines TO insight_owner;
GRANT REFERENCES ON TABLE cortex.engines TO knowledge_owner;
GRANT REFERENCES ON TABLE cortex.engines TO sonar_owner;
GRANT REFERENCES ON TABLE cortex.engines TO ui_owner;
GRANT REFERENCES ON TABLE cortex.engines TO workspace_owner;
GRANT SELECT ON TABLE cortex.engines TO cortex_agent;
GRANT SELECT ON TABLE cortex.engines TO cortex_reader;
GRANT SELECT ON TABLE cortex.engines TO cortex_service;
GRANT SELECT ON TABLE cortex.engines TO engine_mysql_service;
GRANT SELECT ON TABLE cortex.engines TO insight_service;
GRANT SELECT ON TABLE cortex.engines TO knowledge_service;
GRANT SELECT ON TABLE cortex.engines TO ui_service;


--
-- Name: TABLE index_parts; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT REFERENCES ON TABLE cortex.index_parts TO engine_mysql_owner;
GRANT REFERENCES ON TABLE cortex.index_parts TO insight_owner;
GRANT REFERENCES ON TABLE cortex.index_parts TO knowledge_owner;
GRANT REFERENCES ON TABLE cortex.index_parts TO ui_owner;
GRANT SELECT ON TABLE cortex.index_parts TO cortex_reader;
GRANT SELECT ON TABLE cortex.index_parts TO insight_service;
GRANT SELECT ON TABLE cortex.index_parts TO knowledge_service;
GRANT SELECT ON TABLE cortex.index_parts TO ui_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.index_parts TO cortex_agent;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.index_parts TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.index_parts TO engine_mysql_service;


--
-- Name: TABLE indexes; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT REFERENCES ON TABLE cortex.indexes TO engine_mysql_owner;
GRANT REFERENCES ON TABLE cortex.indexes TO insight_owner;
GRANT REFERENCES ON TABLE cortex.indexes TO knowledge_owner;
GRANT REFERENCES ON TABLE cortex.indexes TO sonar_owner;
GRANT REFERENCES ON TABLE cortex.indexes TO ui_owner;
GRANT SELECT ON TABLE cortex.indexes TO cortex_reader;
GRANT SELECT ON TABLE cortex.indexes TO insight_service;
GRANT SELECT ON TABLE cortex.indexes TO knowledge_service;
GRANT SELECT ON TABLE cortex.indexes TO sonar_service;
GRANT SELECT ON TABLE cortex.indexes TO ui_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.indexes TO cortex_agent;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.indexes TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.indexes TO engine_mysql_service;


--
-- Name: TABLE instance_settings; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT SELECT ON TABLE cortex.instance_settings TO cortex_reader;
GRANT SELECT ON TABLE cortex.instance_settings TO insight_service;
GRANT SELECT ON TABLE cortex.instance_settings TO knowledge_service;
GRANT SELECT ON TABLE cortex.instance_settings TO ui_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.instance_settings TO cortex_agent;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.instance_settings TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.instance_settings TO engine_mysql_service;


--
-- Name: TABLE live_change_statements; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT SELECT ON TABLE cortex.live_change_statements TO cortex_agent;
GRANT SELECT ON TABLE cortex.live_change_statements TO cortex_reader;
GRANT SELECT,INSERT ON TABLE cortex.live_change_statements TO cortex_service;


--
-- Name: TABLE live_changes; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT SELECT ON TABLE cortex.live_changes TO cortex_agent;
GRANT SELECT ON TABLE cortex.live_changes TO cortex_reader;
GRANT SELECT,INSERT ON TABLE cortex.live_changes TO cortex_service;


--
-- Name: COLUMN live_changes.outcome; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT UPDATE(outcome) ON TABLE cortex.live_changes TO cortex_service;


--
-- Name: COLUMN live_changes.errno; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT UPDATE(errno) ON TABLE cortex.live_changes TO cortex_service;


--
-- Name: COLUMN live_changes.sqlstate; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT UPDATE(sqlstate) ON TABLE cortex.live_changes TO cortex_service;


--
-- Name: COLUMN live_changes.message; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT UPDATE(message) ON TABLE cortex.live_changes TO cortex_service;


--
-- Name: COLUMN live_changes.turn; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT UPDATE(turn) ON TABLE cortex.live_changes TO cortex_service;


--
-- Name: COLUMN live_changes.ended_at; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT UPDATE(ended_at) ON TABLE cortex.live_changes TO cortex_service;


--
-- Name: TABLE locked_versions; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT SELECT ON TABLE cortex.locked_versions TO cortex_agent;
GRANT SELECT ON TABLE cortex.locked_versions TO cortex_reader;
GRANT SELECT,INSERT ON TABLE cortex.locked_versions TO cortex_service;


--
-- Name: TABLE namespaces; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT REFERENCES ON TABLE cortex.namespaces TO engine_mysql_owner;
GRANT REFERENCES ON TABLE cortex.namespaces TO insight_owner;
GRANT REFERENCES ON TABLE cortex.namespaces TO knowledge_owner;
GRANT REFERENCES ON TABLE cortex.namespaces TO sonar_owner;
GRANT REFERENCES ON TABLE cortex.namespaces TO ui_owner;
GRANT SELECT ON TABLE cortex.namespaces TO cortex_reader;
GRANT SELECT ON TABLE cortex.namespaces TO insight_service;
GRANT SELECT ON TABLE cortex.namespaces TO knowledge_service;
GRANT SELECT ON TABLE cortex.namespaces TO sonar_service;
GRANT SELECT ON TABLE cortex.namespaces TO ui_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.namespaces TO cortex_agent;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.namespaces TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.namespaces TO engine_mysql_service;


--
-- Name: TABLE object_kinds; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT REFERENCES ON TABLE cortex.object_kinds TO engine_mysql_owner;
GRANT REFERENCES ON TABLE cortex.object_kinds TO insight_owner;
GRANT REFERENCES ON TABLE cortex.object_kinds TO knowledge_owner;
GRANT REFERENCES ON TABLE cortex.object_kinds TO ui_owner;
GRANT SELECT ON TABLE cortex.object_kinds TO cortex_agent;
GRANT SELECT ON TABLE cortex.object_kinds TO cortex_reader;
GRANT SELECT ON TABLE cortex.object_kinds TO cortex_service;
GRANT SELECT ON TABLE cortex.object_kinds TO engine_mysql_service;
GRANT SELECT ON TABLE cortex.object_kinds TO insight_service;
GRANT SELECT ON TABLE cortex.object_kinds TO knowledge_service;
GRANT SELECT ON TABLE cortex.object_kinds TO ui_service;


--
-- Name: TABLE objects; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT REFERENCES ON TABLE cortex.objects TO engine_mysql_owner;
GRANT REFERENCES ON TABLE cortex.objects TO insight_owner;
GRANT REFERENCES ON TABLE cortex.objects TO knowledge_owner;
GRANT REFERENCES ON TABLE cortex.objects TO sonar_owner;
GRANT REFERENCES ON TABLE cortex.objects TO ui_owner;
GRANT SELECT ON TABLE cortex.objects TO cortex_reader;
GRANT SELECT ON TABLE cortex.objects TO insight_service;
GRANT SELECT ON TABLE cortex.objects TO knowledge_service;
GRANT SELECT ON TABLE cortex.objects TO sonar_service;
GRANT SELECT ON TABLE cortex.objects TO ui_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.objects TO cortex_agent;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.objects TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.objects TO engine_mysql_service;


--
-- Name: TABLE operations; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT SELECT ON TABLE cortex.operations TO cortex_reader;
GRANT SELECT,INSERT ON TABLE cortex.operations TO cortex_agent;
GRANT SELECT,INSERT ON TABLE cortex.operations TO cortex_service;
GRANT SELECT,INSERT ON TABLE cortex.operations TO engine_mysql_service;
GRANT SELECT,INSERT ON TABLE cortex.operations TO insight_service;
GRANT SELECT,INSERT ON TABLE cortex.operations TO knowledge_service;
GRANT SELECT,INSERT ON TABLE cortex.operations TO ui_service;


--
-- Name: TABLE plugin_tables; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT SELECT ON TABLE cortex.plugin_tables TO cortex_agent;
GRANT SELECT ON TABLE cortex.plugin_tables TO cortex_reader;
GRANT SELECT ON TABLE cortex.plugin_tables TO cortex_service;
GRANT SELECT ON TABLE cortex.plugin_tables TO engine_mysql_owner;
GRANT SELECT ON TABLE cortex.plugin_tables TO insight_owner;
GRANT SELECT ON TABLE cortex.plugin_tables TO knowledge_owner;
GRANT SELECT ON TABLE cortex.plugin_tables TO ui_owner;


--
-- Name: TABLE plugins; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT SELECT ON TABLE cortex.plugins TO cortex_agent;
GRANT SELECT ON TABLE cortex.plugins TO cortex_reader;
GRANT SELECT ON TABLE cortex.plugins TO cortex_service;
GRANT SELECT ON TABLE cortex.plugins TO engine_mysql_owner;
GRANT SELECT ON TABLE cortex.plugins TO insight_owner;
GRANT SELECT ON TABLE cortex.plugins TO knowledge_owner;
GRANT SELECT ON TABLE cortex.plugins TO ui_owner;


--
-- Name: TABLE row_changes; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT SELECT ON TABLE cortex.row_changes TO cortex_agent;
GRANT SELECT ON TABLE cortex.row_changes TO cortex_reader;
GRANT SELECT ON TABLE cortex.row_changes TO cortex_service;


--
-- Name: TABLE turns; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT REFERENCES ON TABLE cortex.turns TO sonar_owner;
GRANT SELECT ON TABLE cortex.turns TO cortex_reader;
GRANT SELECT,INSERT,UPDATE ON TABLE cortex.turns TO cortex_agent;
GRANT SELECT,INSERT,UPDATE ON TABLE cortex.turns TO cortex_service;


--
-- Name: TABLE accounts; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT SELECT ON TABLE engine_mysql.accounts TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.accounts TO cortex_reader;
GRANT SELECT ON TABLE engine_mysql.accounts TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.accounts TO cortex_owner;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.accounts TO engine_mysql_service;


--
-- Name: TABLE columns; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT SELECT ON TABLE engine_mysql.columns TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.columns TO cortex_reader;
GRANT SELECT ON TABLE engine_mysql.columns TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.columns TO cortex_owner;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.columns TO engine_mysql_service;


--
-- Name: TABLE components; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT SELECT ON TABLE engine_mysql.components TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.components TO cortex_reader;
GRANT SELECT ON TABLE engine_mysql.components TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.components TO cortex_owner;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.components TO engine_mysql_service;


--
-- Name: TABLE compression_dictionaries; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT SELECT ON TABLE engine_mysql.compression_dictionaries TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.compression_dictionaries TO cortex_reader;
GRANT SELECT ON TABLE engine_mysql.compression_dictionaries TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.compression_dictionaries TO cortex_owner;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.compression_dictionaries TO engine_mysql_service;


--
-- Name: TABLE connections; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT SELECT ON TABLE engine_mysql.connections TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.connections TO cortex_reader;
GRANT SELECT ON TABLE engine_mysql.connections TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.connections TO cortex_owner;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.connections TO engine_mysql_service;


--
-- Name: TABLE databases; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT SELECT ON TABLE engine_mysql.databases TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.databases TO cortex_reader;
GRANT SELECT ON TABLE engine_mysql.databases TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.databases TO cortex_owner;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.databases TO engine_mysql_service;


--
-- Name: TABLE events; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT SELECT ON TABLE engine_mysql.events TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.events TO cortex_reader;
GRANT SELECT ON TABLE engine_mysql.events TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.events TO cortex_owner;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.events TO engine_mysql_service;


--
-- Name: TABLE group_replication_actions; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT SELECT ON TABLE engine_mysql.group_replication_actions TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.group_replication_actions TO cortex_reader;
GRANT SELECT ON TABLE engine_mysql.group_replication_actions TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.group_replication_actions TO cortex_owner;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.group_replication_actions TO engine_mysql_service;


--
-- Name: TABLE histograms; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT SELECT ON TABLE engine_mysql.histograms TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.histograms TO cortex_reader;
GRANT SELECT ON TABLE engine_mysql.histograms TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.histograms TO cortex_owner;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.histograms TO engine_mysql_service;


--
-- Name: TABLE index_parts; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT SELECT ON TABLE engine_mysql.index_parts TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.index_parts TO cortex_reader;
GRANT SELECT ON TABLE engine_mysql.index_parts TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.index_parts TO cortex_owner;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.index_parts TO engine_mysql_service;


--
-- Name: TABLE indexes; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT SELECT ON TABLE engine_mysql.indexes TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.indexes TO cortex_reader;
GRANT SELECT ON TABLE engine_mysql.indexes TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.indexes TO cortex_owner;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.indexes TO engine_mysql_service;


--
-- Name: TABLE instances; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT SELECT ON TABLE engine_mysql.instances TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.instances TO cortex_reader;
GRANT SELECT ON TABLE engine_mysql.instances TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.instances TO cortex_owner;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.instances TO engine_mysql_service;


--
-- Name: TABLE k_account_grants_at; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT INSERT,DELETE,UPDATE ON TABLE engine_mysql.k_account_grants_at TO cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_account_grants_at TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.k_account_grants_at TO cortex_reader;
GRANT SELECT ON TABLE engine_mysql.k_account_grants_at TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.k_account_grants_at TO engine_mysql_service;
GRANT SELECT,REFERENCES ON TABLE engine_mysql.k_account_grants_at TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_account_grants_at TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_account_grants_at TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_account_grants_at TO knowledge_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_account_grants_at TO knowledge_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_account_grants_at TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_account_grants_at TO ui_service;
RESET SESSION AUTHORIZATION;


--
-- Name: TABLE k_accounts_at; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT INSERT,DELETE,UPDATE ON TABLE engine_mysql.k_accounts_at TO cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_accounts_at TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.k_accounts_at TO cortex_reader;
GRANT SELECT ON TABLE engine_mysql.k_accounts_at TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.k_accounts_at TO engine_mysql_service;
GRANT SELECT,REFERENCES ON TABLE engine_mysql.k_accounts_at TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_accounts_at TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_accounts_at TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_accounts_at TO knowledge_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_accounts_at TO knowledge_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_accounts_at TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_accounts_at TO ui_service;
RESET SESSION AUTHORIZATION;


--
-- Name: TABLE k_builtin_routines_at; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT INSERT,DELETE,UPDATE ON TABLE engine_mysql.k_builtin_routines_at TO cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_builtin_routines_at TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.k_builtin_routines_at TO cortex_reader;
GRANT SELECT ON TABLE engine_mysql.k_builtin_routines_at TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.k_builtin_routines_at TO engine_mysql_service;
GRANT SELECT,REFERENCES ON TABLE engine_mysql.k_builtin_routines_at TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_builtin_routines_at TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_builtin_routines_at TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_builtin_routines_at TO knowledge_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_builtin_routines_at TO knowledge_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_builtin_routines_at TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_builtin_routines_at TO ui_service;
RESET SESSION AUTHORIZATION;


--
-- Name: TABLE k_catalog_columns_at; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT INSERT,DELETE,UPDATE ON TABLE engine_mysql.k_catalog_columns_at TO cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_catalog_columns_at TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.k_catalog_columns_at TO cortex_reader;
GRANT SELECT ON TABLE engine_mysql.k_catalog_columns_at TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.k_catalog_columns_at TO engine_mysql_service;
GRANT SELECT,REFERENCES ON TABLE engine_mysql.k_catalog_columns_at TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_catalog_columns_at TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_catalog_columns_at TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_catalog_columns_at TO knowledge_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_catalog_columns_at TO knowledge_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_catalog_columns_at TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_catalog_columns_at TO ui_service;
RESET SESSION AUTHORIZATION;


--
-- Name: TABLE k_charsets_at; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT INSERT,DELETE,UPDATE ON TABLE engine_mysql.k_charsets_at TO cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_charsets_at TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.k_charsets_at TO cortex_reader;
GRANT SELECT ON TABLE engine_mysql.k_charsets_at TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.k_charsets_at TO engine_mysql_service;
GRANT SELECT,REFERENCES ON TABLE engine_mysql.k_charsets_at TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_charsets_at TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_charsets_at TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_charsets_at TO knowledge_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_charsets_at TO knowledge_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_charsets_at TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_charsets_at TO ui_service;
RESET SESSION AUTHORIZATION;


--
-- Name: TABLE k_collations_at; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT INSERT,DELETE,UPDATE ON TABLE engine_mysql.k_collations_at TO cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_collations_at TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.k_collations_at TO cortex_reader;
GRANT SELECT ON TABLE engine_mysql.k_collations_at TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.k_collations_at TO engine_mysql_service;
GRANT SELECT,REFERENCES ON TABLE engine_mysql.k_collations_at TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_collations_at TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_collations_at TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_collations_at TO knowledge_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_collations_at TO knowledge_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_collations_at TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_collations_at TO ui_service;
RESET SESSION AUTHORIZATION;


--
-- Name: TABLE k_components_at; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT INSERT,DELETE,UPDATE ON TABLE engine_mysql.k_components_at TO cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_components_at TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.k_components_at TO cortex_reader;
GRANT SELECT ON TABLE engine_mysql.k_components_at TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.k_components_at TO engine_mysql_service;
GRANT SELECT,REFERENCES ON TABLE engine_mysql.k_components_at TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_components_at TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_components_at TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_components_at TO knowledge_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_components_at TO knowledge_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_components_at TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_components_at TO ui_service;
RESET SESSION AUTHORIZATION;


--
-- Name: TABLE k_costs_at; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT INSERT,DELETE,UPDATE ON TABLE engine_mysql.k_costs_at TO cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_costs_at TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.k_costs_at TO cortex_reader;
GRANT SELECT ON TABLE engine_mysql.k_costs_at TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.k_costs_at TO engine_mysql_service;
GRANT SELECT,REFERENCES ON TABLE engine_mysql.k_costs_at TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_costs_at TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_costs_at TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_costs_at TO knowledge_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_costs_at TO knowledge_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_costs_at TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_costs_at TO ui_service;
RESET SESSION AUTHORIZATION;


--
-- Name: TABLE k_errors_at; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT INSERT,DELETE,UPDATE ON TABLE engine_mysql.k_errors_at TO cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_errors_at TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.k_errors_at TO cortex_reader;
GRANT SELECT ON TABLE engine_mysql.k_errors_at TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.k_errors_at TO engine_mysql_service;
GRANT SELECT,REFERENCES ON TABLE engine_mysql.k_errors_at TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_errors_at TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_errors_at TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_errors_at TO knowledge_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_errors_at TO knowledge_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_errors_at TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_errors_at TO ui_service;
RESET SESSION AUTHORIZATION;


--
-- Name: TABLE k_functions_at; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT INSERT,DELETE,UPDATE ON TABLE engine_mysql.k_functions_at TO cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_functions_at TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.k_functions_at TO cortex_reader;
GRANT SELECT ON TABLE engine_mysql.k_functions_at TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.k_functions_at TO engine_mysql_service;
GRANT SELECT,REFERENCES ON TABLE engine_mysql.k_functions_at TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_functions_at TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_functions_at TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_functions_at TO knowledge_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_functions_at TO knowledge_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_functions_at TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_functions_at TO ui_service;
RESET SESSION AUTHORIZATION;


--
-- Name: TABLE k_help_topics_at; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT INSERT,DELETE,UPDATE ON TABLE engine_mysql.k_help_topics_at TO cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_help_topics_at TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.k_help_topics_at TO cortex_reader;
GRANT SELECT ON TABLE engine_mysql.k_help_topics_at TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.k_help_topics_at TO engine_mysql_service;
GRANT SELECT,REFERENCES ON TABLE engine_mysql.k_help_topics_at TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_help_topics_at TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_help_topics_at TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_help_topics_at TO knowledge_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_help_topics_at TO knowledge_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_help_topics_at TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_help_topics_at TO ui_service;
RESET SESSION AUTHORIZATION;


--
-- Name: TABLE k_innodb_metrics_at; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT INSERT,DELETE,UPDATE ON TABLE engine_mysql.k_innodb_metrics_at TO cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_innodb_metrics_at TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.k_innodb_metrics_at TO cortex_reader;
GRANT SELECT ON TABLE engine_mysql.k_innodb_metrics_at TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.k_innodb_metrics_at TO engine_mysql_service;
GRANT SELECT,REFERENCES ON TABLE engine_mysql.k_innodb_metrics_at TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_innodb_metrics_at TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_innodb_metrics_at TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_innodb_metrics_at TO knowledge_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_innodb_metrics_at TO knowledge_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_innodb_metrics_at TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_innodb_metrics_at TO ui_service;
RESET SESSION AUTHORIZATION;


--
-- Name: TABLE k_keywords_at; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT INSERT,DELETE,UPDATE ON TABLE engine_mysql.k_keywords_at TO cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_keywords_at TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.k_keywords_at TO cortex_reader;
GRANT SELECT ON TABLE engine_mysql.k_keywords_at TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.k_keywords_at TO engine_mysql_service;
GRANT SELECT,REFERENCES ON TABLE engine_mysql.k_keywords_at TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_keywords_at TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_keywords_at TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_keywords_at TO knowledge_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_keywords_at TO knowledge_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_keywords_at TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_keywords_at TO ui_service;
RESET SESSION AUTHORIZATION;


--
-- Name: TABLE k_limits_at; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT INSERT,DELETE,UPDATE ON TABLE engine_mysql.k_limits_at TO cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_limits_at TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.k_limits_at TO cortex_reader;
GRANT SELECT ON TABLE engine_mysql.k_limits_at TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.k_limits_at TO engine_mysql_service;
GRANT SELECT,REFERENCES ON TABLE engine_mysql.k_limits_at TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_limits_at TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_limits_at TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_limits_at TO knowledge_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_limits_at TO knowledge_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_limits_at TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_limits_at TO ui_service;
RESET SESSION AUTHORIZATION;


--
-- Name: TABLE k_optimizer_switches_at; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT INSERT,DELETE,UPDATE ON TABLE engine_mysql.k_optimizer_switches_at TO cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_optimizer_switches_at TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.k_optimizer_switches_at TO cortex_reader;
GRANT SELECT ON TABLE engine_mysql.k_optimizer_switches_at TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.k_optimizer_switches_at TO engine_mysql_service;
GRANT SELECT,REFERENCES ON TABLE engine_mysql.k_optimizer_switches_at TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_optimizer_switches_at TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_optimizer_switches_at TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_optimizer_switches_at TO knowledge_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_optimizer_switches_at TO knowledge_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_optimizer_switches_at TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_optimizer_switches_at TO ui_service;
RESET SESSION AUTHORIZATION;


--
-- Name: TABLE k_plugins_at; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT INSERT,DELETE,UPDATE ON TABLE engine_mysql.k_plugins_at TO cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_plugins_at TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.k_plugins_at TO cortex_reader;
GRANT SELECT ON TABLE engine_mysql.k_plugins_at TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.k_plugins_at TO engine_mysql_service;
GRANT SELECT,REFERENCES ON TABLE engine_mysql.k_plugins_at TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_plugins_at TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_plugins_at TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_plugins_at TO knowledge_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_plugins_at TO knowledge_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_plugins_at TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_plugins_at TO ui_service;
RESET SESSION AUTHORIZATION;


--
-- Name: TABLE k_privileges_at; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT INSERT,DELETE,UPDATE ON TABLE engine_mysql.k_privileges_at TO cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_privileges_at TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.k_privileges_at TO cortex_reader;
GRANT SELECT ON TABLE engine_mysql.k_privileges_at TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.k_privileges_at TO engine_mysql_service;
GRANT SELECT,REFERENCES ON TABLE engine_mysql.k_privileges_at TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_privileges_at TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_privileges_at TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_privileges_at TO knowledge_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_privileges_at TO knowledge_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_privileges_at TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_privileges_at TO ui_service;
RESET SESSION AUTHORIZATION;


--
-- Name: TABLE k_ps_setup_at; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT INSERT,DELETE,UPDATE ON TABLE engine_mysql.k_ps_setup_at TO cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_ps_setup_at TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.k_ps_setup_at TO cortex_reader;
GRANT SELECT ON TABLE engine_mysql.k_ps_setup_at TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.k_ps_setup_at TO engine_mysql_service;
GRANT SELECT,REFERENCES ON TABLE engine_mysql.k_ps_setup_at TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_ps_setup_at TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_ps_setup_at TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_ps_setup_at TO knowledge_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_ps_setup_at TO knowledge_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_ps_setup_at TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_ps_setup_at TO ui_service;
RESET SESSION AUTHORIZATION;


--
-- Name: TABLE k_spatial_systems_at; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT INSERT,DELETE,UPDATE ON TABLE engine_mysql.k_spatial_systems_at TO cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_spatial_systems_at TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.k_spatial_systems_at TO cortex_reader;
GRANT SELECT ON TABLE engine_mysql.k_spatial_systems_at TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.k_spatial_systems_at TO engine_mysql_service;
GRANT SELECT,REFERENCES ON TABLE engine_mysql.k_spatial_systems_at TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_spatial_systems_at TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_spatial_systems_at TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_spatial_systems_at TO knowledge_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_spatial_systems_at TO knowledge_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_spatial_systems_at TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_spatial_systems_at TO ui_service;
RESET SESSION AUTHORIZATION;


--
-- Name: TABLE k_sql_mode_flags_at; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT INSERT,DELETE,UPDATE ON TABLE engine_mysql.k_sql_mode_flags_at TO cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_sql_mode_flags_at TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.k_sql_mode_flags_at TO cortex_reader;
GRANT SELECT ON TABLE engine_mysql.k_sql_mode_flags_at TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.k_sql_mode_flags_at TO engine_mysql_service;
GRANT SELECT,REFERENCES ON TABLE engine_mysql.k_sql_mode_flags_at TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_sql_mode_flags_at TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_sql_mode_flags_at TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_sql_mode_flags_at TO knowledge_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_sql_mode_flags_at TO knowledge_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_sql_mode_flags_at TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_sql_mode_flags_at TO ui_service;
RESET SESSION AUTHORIZATION;


--
-- Name: TABLE k_startup_options_at; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT INSERT,DELETE,UPDATE ON TABLE engine_mysql.k_startup_options_at TO cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_startup_options_at TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.k_startup_options_at TO cortex_reader;
GRANT SELECT ON TABLE engine_mysql.k_startup_options_at TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.k_startup_options_at TO engine_mysql_service;
GRANT SELECT,REFERENCES ON TABLE engine_mysql.k_startup_options_at TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_startup_options_at TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_startup_options_at TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_startup_options_at TO knowledge_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_startup_options_at TO knowledge_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_startup_options_at TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_startup_options_at TO ui_service;
RESET SESSION AUTHORIZATION;


--
-- Name: TABLE k_status_variables_at; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT INSERT,DELETE,UPDATE ON TABLE engine_mysql.k_status_variables_at TO cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_status_variables_at TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.k_status_variables_at TO cortex_reader;
GRANT SELECT ON TABLE engine_mysql.k_status_variables_at TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.k_status_variables_at TO engine_mysql_service;
GRANT SELECT,REFERENCES ON TABLE engine_mysql.k_status_variables_at TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_status_variables_at TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_status_variables_at TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_status_variables_at TO knowledge_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_status_variables_at TO knowledge_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_status_variables_at TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_status_variables_at TO ui_service;
RESET SESSION AUTHORIZATION;


--
-- Name: TABLE k_stopwords_at; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT INSERT,DELETE,UPDATE ON TABLE engine_mysql.k_stopwords_at TO cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_stopwords_at TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.k_stopwords_at TO cortex_reader;
GRANT SELECT ON TABLE engine_mysql.k_stopwords_at TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.k_stopwords_at TO engine_mysql_service;
GRANT SELECT,REFERENCES ON TABLE engine_mysql.k_stopwords_at TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_stopwords_at TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_stopwords_at TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_stopwords_at TO knowledge_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_stopwords_at TO knowledge_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_stopwords_at TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_stopwords_at TO ui_service;
RESET SESSION AUTHORIZATION;


--
-- Name: TABLE k_storage_engines_at; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT INSERT,DELETE,UPDATE ON TABLE engine_mysql.k_storage_engines_at TO cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_storage_engines_at TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.k_storage_engines_at TO cortex_reader;
GRANT SELECT ON TABLE engine_mysql.k_storage_engines_at TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.k_storage_engines_at TO engine_mysql_service;
GRANT SELECT,REFERENCES ON TABLE engine_mysql.k_storage_engines_at TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_storage_engines_at TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_storage_engines_at TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_storage_engines_at TO knowledge_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_storage_engines_at TO knowledge_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_storage_engines_at TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_storage_engines_at TO ui_service;
RESET SESSION AUTHORIZATION;


--
-- Name: TABLE k_syntax_at; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT INSERT,DELETE,UPDATE ON TABLE engine_mysql.k_syntax_at TO cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_syntax_at TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.k_syntax_at TO cortex_reader;
GRANT SELECT ON TABLE engine_mysql.k_syntax_at TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.k_syntax_at TO engine_mysql_service;
GRANT SELECT,REFERENCES ON TABLE engine_mysql.k_syntax_at TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_syntax_at TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_syntax_at TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_syntax_at TO knowledge_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_syntax_at TO knowledge_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_syntax_at TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_syntax_at TO ui_service;
RESET SESSION AUTHORIZATION;


--
-- Name: TABLE k_sys_config_at; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT INSERT,DELETE,UPDATE ON TABLE engine_mysql.k_sys_config_at TO cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_sys_config_at TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.k_sys_config_at TO cortex_reader;
GRANT SELECT ON TABLE engine_mysql.k_sys_config_at TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.k_sys_config_at TO engine_mysql_service;
GRANT SELECT,REFERENCES ON TABLE engine_mysql.k_sys_config_at TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_sys_config_at TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_sys_config_at TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_sys_config_at TO knowledge_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_sys_config_at TO knowledge_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_sys_config_at TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_sys_config_at TO ui_service;
RESET SESSION AUTHORIZATION;


--
-- Name: TABLE k_time_zones_at; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT INSERT,DELETE,UPDATE ON TABLE engine_mysql.k_time_zones_at TO cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_time_zones_at TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.k_time_zones_at TO cortex_reader;
GRANT SELECT ON TABLE engine_mysql.k_time_zones_at TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.k_time_zones_at TO engine_mysql_service;
GRANT SELECT,REFERENCES ON TABLE engine_mysql.k_time_zones_at TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_time_zones_at TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_time_zones_at TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_time_zones_at TO knowledge_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_time_zones_at TO knowledge_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_time_zones_at TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_time_zones_at TO ui_service;
RESET SESSION AUTHORIZATION;


--
-- Name: TABLE k_types_at; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT INSERT,DELETE,UPDATE ON TABLE engine_mysql.k_types_at TO cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_types_at TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.k_types_at TO cortex_reader;
GRANT SELECT ON TABLE engine_mysql.k_types_at TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.k_types_at TO engine_mysql_service;
GRANT SELECT,REFERENCES ON TABLE engine_mysql.k_types_at TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_types_at TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_types_at TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_types_at TO knowledge_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_types_at TO knowledge_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_types_at TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_types_at TO ui_service;
RESET SESSION AUTHORIZATION;


--
-- Name: TABLE k_units_at; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT INSERT,DELETE,UPDATE ON TABLE engine_mysql.k_units_at TO cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_units_at TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.k_units_at TO cortex_reader;
GRANT SELECT ON TABLE engine_mysql.k_units_at TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.k_units_at TO engine_mysql_service;
GRANT SELECT,REFERENCES ON TABLE engine_mysql.k_units_at TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_units_at TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_units_at TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_units_at TO knowledge_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_units_at TO knowledge_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_units_at TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_units_at TO ui_service;
RESET SESSION AUTHORIZATION;


--
-- Name: TABLE k_variables_at; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT INSERT,DELETE,UPDATE ON TABLE engine_mysql.k_variables_at TO cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_variables_at TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.k_variables_at TO cortex_reader;
GRANT SELECT ON TABLE engine_mysql.k_variables_at TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.k_variables_at TO engine_mysql_service;
GRANT SELECT,REFERENCES ON TABLE engine_mysql.k_variables_at TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_variables_at TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_variables_at TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_variables_at TO knowledge_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_variables_at TO knowledge_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_variables_at TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_variables_at TO ui_service;
RESET SESSION AUTHORIZATION;


--
-- Name: TABLE libraries; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT SELECT ON TABLE engine_mysql.libraries TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.libraries TO cortex_reader;
GRANT SELECT ON TABLE engine_mysql.libraries TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.libraries TO cortex_owner;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.libraries TO engine_mysql_service;


--
-- Name: TABLE loadable_functions; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT SELECT ON TABLE engine_mysql.loadable_functions TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.loadable_functions TO cortex_reader;
GRANT SELECT ON TABLE engine_mysql.loadable_functions TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.loadable_functions TO cortex_owner;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.loadable_functions TO engine_mysql_service;


--
-- Name: TABLE partitionings; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT SELECT ON TABLE engine_mysql.partitionings TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.partitionings TO cortex_reader;
GRANT SELECT ON TABLE engine_mysql.partitionings TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.partitionings TO cortex_owner;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.partitionings TO engine_mysql_service;


--
-- Name: TABLE partitions; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT SELECT ON TABLE engine_mysql.partitions TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.partitions TO cortex_reader;
GRANT SELECT ON TABLE engine_mysql.partitions TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.partitions TO cortex_owner;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.partitions TO engine_mysql_service;


--
-- Name: TABLE plugins; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT SELECT ON TABLE engine_mysql.plugins TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.plugins TO cortex_reader;
GRANT SELECT ON TABLE engine_mysql.plugins TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.plugins TO cortex_owner;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.plugins TO engine_mysql_service;


--
-- Name: TABLE privileges; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT SELECT ON TABLE engine_mysql.privileges TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.privileges TO cortex_reader;
GRANT SELECT ON TABLE engine_mysql.privileges TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.privileges TO cortex_owner;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.privileges TO engine_mysql_service;


--
-- Name: TABLE replication_channels; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT SELECT ON TABLE engine_mysql.replication_channels TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.replication_channels TO cortex_reader;
GRANT SELECT ON TABLE engine_mysql.replication_channels TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.replication_channels TO cortex_owner;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.replication_channels TO engine_mysql_service;


--
-- Name: TABLE replication_failover_sources; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT SELECT ON TABLE engine_mysql.replication_failover_sources TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.replication_failover_sources TO cortex_reader;
GRANT SELECT ON TABLE engine_mysql.replication_failover_sources TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.replication_failover_sources TO cortex_owner;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.replication_failover_sources TO engine_mysql_service;


--
-- Name: TABLE replication_filters; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT SELECT ON TABLE engine_mysql.replication_filters TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.replication_filters TO cortex_reader;
GRANT SELECT ON TABLE engine_mysql.replication_filters TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.replication_filters TO cortex_owner;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.replication_filters TO engine_mysql_service;


--
-- Name: TABLE resource_groups; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT SELECT ON TABLE engine_mysql.resource_groups TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.resource_groups TO cortex_reader;
GRANT SELECT ON TABLE engine_mysql.resource_groups TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.resource_groups TO cortex_owner;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.resource_groups TO engine_mysql_service;


--
-- Name: TABLE role_grants; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT SELECT ON TABLE engine_mysql.role_grants TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.role_grants TO cortex_reader;
GRANT SELECT ON TABLE engine_mysql.role_grants TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.role_grants TO cortex_owner;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.role_grants TO engine_mysql_service;


--
-- Name: TABLE routine_parameters; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT SELECT ON TABLE engine_mysql.routine_parameters TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.routine_parameters TO cortex_reader;
GRANT SELECT ON TABLE engine_mysql.routine_parameters TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.routine_parameters TO cortex_owner;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.routine_parameters TO engine_mysql_service;


--
-- Name: TABLE routines; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT SELECT ON TABLE engine_mysql.routines TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.routines TO cortex_reader;
GRANT SELECT ON TABLE engine_mysql.routines TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.routines TO cortex_owner;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.routines TO engine_mysql_service;


--
-- Name: TABLE servers; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT SELECT ON TABLE engine_mysql.servers TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.servers TO cortex_reader;
GRANT SELECT ON TABLE engine_mysql.servers TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.servers TO cortex_owner;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.servers TO engine_mysql_service;


--
-- Name: TABLE spatial_reference_systems; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT SELECT ON TABLE engine_mysql.spatial_reference_systems TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.spatial_reference_systems TO cortex_reader;
GRANT SELECT ON TABLE engine_mysql.spatial_reference_systems TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.spatial_reference_systems TO cortex_owner;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.spatial_reference_systems TO engine_mysql_service;


--
-- Name: TABLE tables; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT SELECT ON TABLE engine_mysql.tables TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.tables TO cortex_reader;
GRANT SELECT ON TABLE engine_mysql.tables TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.tables TO cortex_owner;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.tables TO engine_mysql_service;


--
-- Name: TABLE tablespaces; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT SELECT ON TABLE engine_mysql.tablespaces TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.tablespaces TO cortex_reader;
GRANT SELECT ON TABLE engine_mysql.tablespaces TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.tablespaces TO cortex_owner;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.tablespaces TO engine_mysql_service;


--
-- Name: TABLE triggers; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT SELECT ON TABLE engine_mysql.triggers TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.triggers TO cortex_reader;
GRANT SELECT ON TABLE engine_mysql.triggers TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.triggers TO cortex_owner;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.triggers TO engine_mysql_service;


--
-- Name: TABLE views; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT SELECT ON TABLE engine_mysql.views TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.views TO cortex_reader;
GRANT SELECT ON TABLE engine_mysql.views TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.views TO cortex_owner;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.views TO engine_mysql_service;


--
-- Name: TABLE column_uses; Type: ACL; Schema: insight; Owner: insight_owner
--

GRANT SELECT ON TABLE insight.column_uses TO cortex_agent;
GRANT SELECT ON TABLE insight.column_uses TO cortex_reader;
GRANT SELECT ON TABLE insight.column_uses TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE insight.column_uses TO cortex_owner;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE insight.column_uses TO insight_service;


--
-- Name: TABLE finding_objects; Type: ACL; Schema: insight; Owner: insight_owner
--

GRANT SELECT ON TABLE insight.finding_objects TO cortex_agent;
GRANT SELECT ON TABLE insight.finding_objects TO cortex_reader;
GRANT SELECT ON TABLE insight.finding_objects TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE insight.finding_objects TO cortex_owner;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE insight.finding_objects TO insight_service;


--
-- Name: TABLE findings; Type: ACL; Schema: insight; Owner: insight_owner
--

GRANT SELECT ON TABLE insight.findings TO cortex_agent;
GRANT SELECT ON TABLE insight.findings TO cortex_reader;
GRANT SELECT ON TABLE insight.findings TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE insight.findings TO cortex_owner;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE insight.findings TO insight_service;


--
-- Name: TABLE link_builds; Type: ACL; Schema: insight; Owner: insight_owner
--

GRANT SELECT ON TABLE insight.link_builds TO cortex_agent;
GRANT SELECT ON TABLE insight.link_builds TO cortex_reader;
GRANT SELECT ON TABLE insight.link_builds TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE insight.link_builds TO cortex_owner;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE insight.link_builds TO insight_service;


--
-- Name: TABLE links; Type: ACL; Schema: insight; Owner: insight_owner
--

GRANT SELECT ON TABLE insight.links TO cortex_agent;
GRANT SELECT ON TABLE insight.links TO cortex_reader;
GRANT SELECT ON TABLE insight.links TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE insight.links TO cortex_owner;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE insight.links TO insight_service;


--
-- Name: TABLE routine_steps; Type: ACL; Schema: insight; Owner: insight_owner
--

GRANT SELECT ON TABLE insight.routine_steps TO cortex_agent;
GRANT SELECT ON TABLE insight.routine_steps TO cortex_reader;
GRANT SELECT ON TABLE insight.routine_steps TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE insight.routine_steps TO cortex_owner;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE insight.routine_steps TO insight_service;


--
-- Name: TABLE builds; Type: ACL; Schema: knowledge; Owner: knowledge_owner
--

GRANT INSERT,DELETE,UPDATE ON TABLE knowledge.builds TO cortex_owner;
GRANT SELECT ON TABLE knowledge.builds TO cortex_agent;
GRANT SELECT ON TABLE knowledge.builds TO cortex_reader;
GRANT SELECT ON TABLE knowledge.builds TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE knowledge.builds TO knowledge_service;
GRANT SELECT,REFERENCES ON TABLE knowledge.builds TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.builds TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.builds TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.builds TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.builds TO ui_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.builds TO engine_mysql_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.builds TO engine_mysql_service;
RESET SESSION AUTHORIZATION;


--
-- Name: TABLE dimensions; Type: ACL; Schema: knowledge; Owner: knowledge_owner
--

GRANT INSERT,DELETE,UPDATE ON TABLE knowledge.dimensions TO cortex_owner;
GRANT SELECT ON TABLE knowledge.dimensions TO cortex_agent;
GRANT SELECT ON TABLE knowledge.dimensions TO cortex_reader;
GRANT SELECT ON TABLE knowledge.dimensions TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE knowledge.dimensions TO knowledge_service;
GRANT SELECT,REFERENCES ON TABLE knowledge.dimensions TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.dimensions TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.dimensions TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.dimensions TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.dimensions TO ui_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.dimensions TO engine_mysql_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.dimensions TO engine_mysql_service;
RESET SESSION AUTHORIZATION;


--
-- Name: TABLE harvests; Type: ACL; Schema: knowledge; Owner: knowledge_owner
--

GRANT INSERT,DELETE,UPDATE ON TABLE knowledge.harvests TO cortex_owner;
GRANT SELECT ON TABLE knowledge.harvests TO cortex_agent;
GRANT SELECT ON TABLE knowledge.harvests TO cortex_reader;
GRANT SELECT ON TABLE knowledge.harvests TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE knowledge.harvests TO knowledge_service;
GRANT SELECT,REFERENCES ON TABLE knowledge.harvests TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.harvests TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.harvests TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.harvests TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.harvests TO ui_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.harvests TO engine_mysql_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.harvests TO engine_mysql_service;
RESET SESSION AUTHORIZATION;


--
-- Name: TABLE hops; Type: ACL; Schema: knowledge; Owner: knowledge_owner
--

GRANT INSERT,DELETE,UPDATE ON TABLE knowledge.hops TO cortex_owner;
GRANT SELECT ON TABLE knowledge.hops TO cortex_agent;
GRANT SELECT ON TABLE knowledge.hops TO cortex_reader;
GRANT SELECT ON TABLE knowledge.hops TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE knowledge.hops TO knowledge_service;
GRANT SELECT,REFERENCES ON TABLE knowledge.hops TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.hops TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.hops TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.hops TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.hops TO ui_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.hops TO engine_mysql_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.hops TO engine_mysql_service;
RESET SESSION AUTHORIZATION;


--
-- Name: TABLE passages; Type: ACL; Schema: knowledge; Owner: knowledge_owner
--

GRANT INSERT,DELETE,UPDATE ON TABLE knowledge.passages TO cortex_owner;
GRANT SELECT ON TABLE knowledge.passages TO cortex_agent;
GRANT SELECT ON TABLE knowledge.passages TO cortex_reader;
GRANT SELECT ON TABLE knowledge.passages TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE knowledge.passages TO knowledge_service;
GRANT SELECT,REFERENCES ON TABLE knowledge.passages TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.passages TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.passages TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.passages TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.passages TO ui_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.passages TO engine_mysql_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.passages TO engine_mysql_service;
RESET SESSION AUTHORIZATION;


--
-- Name: TABLE probe_runs; Type: ACL; Schema: knowledge; Owner: knowledge_owner
--

GRANT INSERT,DELETE,UPDATE ON TABLE knowledge.probe_runs TO cortex_owner;
GRANT SELECT ON TABLE knowledge.probe_runs TO cortex_agent;
GRANT SELECT ON TABLE knowledge.probe_runs TO cortex_reader;
GRANT SELECT ON TABLE knowledge.probe_runs TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE knowledge.probe_runs TO knowledge_service;
GRANT SELECT,REFERENCES ON TABLE knowledge.probe_runs TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.probe_runs TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.probe_runs TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.probe_runs TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.probe_runs TO ui_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.probe_runs TO engine_mysql_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.probe_runs TO engine_mysql_service;
RESET SESSION AUTHORIZATION;


--
-- Name: TABLE probes; Type: ACL; Schema: knowledge; Owner: knowledge_owner
--

GRANT INSERT,DELETE,UPDATE ON TABLE knowledge.probes TO cortex_owner;
GRANT SELECT ON TABLE knowledge.probes TO cortex_agent;
GRANT SELECT ON TABLE knowledge.probes TO cortex_reader;
GRANT SELECT ON TABLE knowledge.probes TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE knowledge.probes TO knowledge_service;
GRANT SELECT,REFERENCES ON TABLE knowledge.probes TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.probes TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.probes TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.probes TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.probes TO ui_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.probes TO engine_mysql_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.probes TO engine_mysql_service;
RESET SESSION AUTHORIZATION;


--
-- Name: TABLE refreshes; Type: ACL; Schema: knowledge; Owner: knowledge_owner
--

GRANT INSERT,DELETE,UPDATE ON TABLE knowledge.refreshes TO cortex_owner;
GRANT SELECT ON TABLE knowledge.refreshes TO cortex_agent;
GRANT SELECT ON TABLE knowledge.refreshes TO cortex_reader;
GRANT SELECT ON TABLE knowledge.refreshes TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE knowledge.refreshes TO knowledge_service;
GRANT SELECT,REFERENCES ON TABLE knowledge.refreshes TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.refreshes TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.refreshes TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.refreshes TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.refreshes TO ui_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.refreshes TO engine_mysql_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.refreshes TO engine_mysql_service;
RESET SESSION AUTHORIZATION;


--
-- Name: TABLE rule_crossings; Type: ACL; Schema: knowledge; Owner: knowledge_owner
--

GRANT INSERT,DELETE,UPDATE ON TABLE knowledge.rule_crossings TO cortex_owner;
GRANT SELECT ON TABLE knowledge.rule_crossings TO cortex_agent;
GRANT SELECT ON TABLE knowledge.rule_crossings TO cortex_reader;
GRANT SELECT ON TABLE knowledge.rule_crossings TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE knowledge.rule_crossings TO knowledge_service;
GRANT SELECT,REFERENCES ON TABLE knowledge.rule_crossings TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.rule_crossings TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.rule_crossings TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.rule_crossings TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.rule_crossings TO ui_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.rule_crossings TO engine_mysql_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.rule_crossings TO engine_mysql_service;
RESET SESSION AUTHORIZATION;


--
-- Name: TABLE rule_evidence; Type: ACL; Schema: knowledge; Owner: knowledge_owner
--

GRANT INSERT,DELETE,UPDATE ON TABLE knowledge.rule_evidence TO cortex_owner;
GRANT SELECT ON TABLE knowledge.rule_evidence TO cortex_agent;
GRANT SELECT ON TABLE knowledge.rule_evidence TO cortex_reader;
GRANT SELECT ON TABLE knowledge.rule_evidence TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE knowledge.rule_evidence TO knowledge_service;
GRANT SELECT,REFERENCES ON TABLE knowledge.rule_evidence TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.rule_evidence TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.rule_evidence TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.rule_evidence TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.rule_evidence TO ui_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.rule_evidence TO engine_mysql_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.rule_evidence TO engine_mysql_service;
RESET SESSION AUTHORIZATION;


--
-- Name: TABLE rule_fact_conditions; Type: ACL; Schema: knowledge; Owner: knowledge_owner
--

GRANT INSERT,DELETE,UPDATE ON TABLE knowledge.rule_fact_conditions TO cortex_owner;
GRANT SELECT ON TABLE knowledge.rule_fact_conditions TO cortex_agent;
GRANT SELECT ON TABLE knowledge.rule_fact_conditions TO cortex_reader;
GRANT SELECT ON TABLE knowledge.rule_fact_conditions TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE knowledge.rule_fact_conditions TO knowledge_service;
GRANT SELECT,REFERENCES ON TABLE knowledge.rule_fact_conditions TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.rule_fact_conditions TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.rule_fact_conditions TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.rule_fact_conditions TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.rule_fact_conditions TO ui_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.rule_fact_conditions TO engine_mysql_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.rule_fact_conditions TO engine_mysql_service;
RESET SESSION AUTHORIZATION;


--
-- Name: TABLE rule_move_conditions; Type: ACL; Schema: knowledge; Owner: knowledge_owner
--

GRANT INSERT,DELETE,UPDATE ON TABLE knowledge.rule_move_conditions TO cortex_owner;
GRANT SELECT ON TABLE knowledge.rule_move_conditions TO cortex_agent;
GRANT SELECT ON TABLE knowledge.rule_move_conditions TO cortex_reader;
GRANT SELECT ON TABLE knowledge.rule_move_conditions TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE knowledge.rule_move_conditions TO knowledge_service;
GRANT SELECT,REFERENCES ON TABLE knowledge.rule_move_conditions TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.rule_move_conditions TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.rule_move_conditions TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.rule_move_conditions TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.rule_move_conditions TO ui_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.rule_move_conditions TO engine_mysql_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.rule_move_conditions TO engine_mysql_service;
RESET SESSION AUTHORIZATION;


--
-- Name: TABLE rule_trait_conditions; Type: ACL; Schema: knowledge; Owner: knowledge_owner
--

GRANT INSERT,DELETE,UPDATE ON TABLE knowledge.rule_trait_conditions TO cortex_owner;
GRANT SELECT ON TABLE knowledge.rule_trait_conditions TO cortex_agent;
GRANT SELECT ON TABLE knowledge.rule_trait_conditions TO cortex_reader;
GRANT SELECT ON TABLE knowledge.rule_trait_conditions TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE knowledge.rule_trait_conditions TO knowledge_service;
GRANT SELECT,REFERENCES ON TABLE knowledge.rule_trait_conditions TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.rule_trait_conditions TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.rule_trait_conditions TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.rule_trait_conditions TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.rule_trait_conditions TO ui_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.rule_trait_conditions TO engine_mysql_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.rule_trait_conditions TO engine_mysql_service;
RESET SESSION AUTHORIZATION;


--
-- Name: TABLE rules; Type: ACL; Schema: knowledge; Owner: knowledge_owner
--

GRANT INSERT,DELETE,UPDATE ON TABLE knowledge.rules TO cortex_owner;
GRANT SELECT ON TABLE knowledge.rules TO cortex_agent;
GRANT SELECT ON TABLE knowledge.rules TO cortex_reader;
GRANT SELECT ON TABLE knowledge.rules TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE knowledge.rules TO knowledge_service;
GRANT SELECT,REFERENCES ON TABLE knowledge.rules TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.rules TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.rules TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.rules TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.rules TO ui_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.rules TO engine_mysql_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.rules TO engine_mysql_service;
RESET SESSION AUTHORIZATION;


--
-- Name: TABLE sources; Type: ACL; Schema: knowledge; Owner: knowledge_owner
--

GRANT INSERT,DELETE,UPDATE ON TABLE knowledge.sources TO cortex_owner;
GRANT SELECT ON TABLE knowledge.sources TO cortex_agent;
GRANT SELECT ON TABLE knowledge.sources TO cortex_reader;
GRANT SELECT ON TABLE knowledge.sources TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE knowledge.sources TO knowledge_service;
GRANT SELECT,REFERENCES ON TABLE knowledge.sources TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.sources TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.sources TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.sources TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.sources TO ui_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.sources TO engine_mysql_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.sources TO engine_mysql_service;
RESET SESSION AUTHORIZATION;


--
-- Name: TABLE stage_runs; Type: ACL; Schema: knowledge; Owner: knowledge_owner
--

GRANT INSERT,DELETE,UPDATE ON TABLE knowledge.stage_runs TO cortex_owner;
GRANT SELECT ON TABLE knowledge.stage_runs TO cortex_agent;
GRANT SELECT ON TABLE knowledge.stage_runs TO cortex_reader;
GRANT SELECT ON TABLE knowledge.stage_runs TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE knowledge.stage_runs TO knowledge_service;
GRANT SELECT,REFERENCES ON TABLE knowledge.stage_runs TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.stage_runs TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.stage_runs TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.stage_runs TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.stage_runs TO ui_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.stage_runs TO engine_mysql_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.stage_runs TO engine_mysql_service;
RESET SESSION AUTHORIZATION;


--
-- Name: TABLE subject_categories; Type: ACL; Schema: knowledge; Owner: knowledge_owner
--

GRANT INSERT,DELETE,UPDATE ON TABLE knowledge.subject_categories TO cortex_owner;
GRANT SELECT ON TABLE knowledge.subject_categories TO cortex_agent;
GRANT SELECT ON TABLE knowledge.subject_categories TO cortex_reader;
GRANT SELECT ON TABLE knowledge.subject_categories TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE knowledge.subject_categories TO knowledge_service;
GRANT SELECT,REFERENCES ON TABLE knowledge.subject_categories TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.subject_categories TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.subject_categories TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.subject_categories TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.subject_categories TO ui_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.subject_categories TO engine_mysql_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.subject_categories TO engine_mysql_service;
RESET SESSION AUTHORIZATION;


--
-- Name: TABLE subject_kinds; Type: ACL; Schema: knowledge; Owner: knowledge_owner
--

GRANT INSERT,DELETE,UPDATE ON TABLE knowledge.subject_kinds TO cortex_owner;
GRANT SELECT ON TABLE knowledge.subject_kinds TO cortex_agent;
GRANT SELECT ON TABLE knowledge.subject_kinds TO cortex_reader;
GRANT SELECT ON TABLE knowledge.subject_kinds TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE knowledge.subject_kinds TO knowledge_service;
GRANT SELECT,REFERENCES ON TABLE knowledge.subject_kinds TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.subject_kinds TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.subject_kinds TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.subject_kinds TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.subject_kinds TO ui_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.subject_kinds TO engine_mysql_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.subject_kinds TO engine_mysql_service;
RESET SESSION AUTHORIZATION;


--
-- Name: TABLE subjects; Type: ACL; Schema: knowledge; Owner: knowledge_owner
--

GRANT INSERT,DELETE,UPDATE ON TABLE knowledge.subjects TO cortex_owner;
GRANT SELECT ON TABLE knowledge.subjects TO cortex_agent;
GRANT SELECT ON TABLE knowledge.subjects TO cortex_reader;
GRANT SELECT ON TABLE knowledge.subjects TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE knowledge.subjects TO knowledge_service;
GRANT SELECT,REFERENCES ON TABLE knowledge.subjects TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.subjects TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.subjects TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.subjects TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.subjects TO ui_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.subjects TO engine_mysql_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.subjects TO engine_mysql_service;
RESET SESSION AUTHORIZATION;


--
-- Name: TABLE traits; Type: ACL; Schema: knowledge; Owner: knowledge_owner
--

GRANT INSERT,DELETE,UPDATE ON TABLE knowledge.traits TO cortex_owner;
GRANT SELECT ON TABLE knowledge.traits TO cortex_agent;
GRANT SELECT ON TABLE knowledge.traits TO cortex_reader;
GRANT SELECT ON TABLE knowledge.traits TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE knowledge.traits TO knowledge_service;
GRANT SELECT,REFERENCES ON TABLE knowledge.traits TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.traits TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.traits TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.traits TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.traits TO ui_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.traits TO engine_mysql_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.traits TO engine_mysql_service;
RESET SESSION AUTHORIZATION;


--
-- Name: TABLE verifications; Type: ACL; Schema: knowledge; Owner: knowledge_owner
--

GRANT INSERT,DELETE,UPDATE ON TABLE knowledge.verifications TO cortex_owner;
GRANT SELECT ON TABLE knowledge.verifications TO cortex_agent;
GRANT SELECT ON TABLE knowledge.verifications TO cortex_reader;
GRANT SELECT ON TABLE knowledge.verifications TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE knowledge.verifications TO knowledge_service;
GRANT SELECT,REFERENCES ON TABLE knowledge.verifications TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.verifications TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.verifications TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.verifications TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.verifications TO ui_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.verifications TO engine_mysql_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.verifications TO engine_mysql_service;
RESET SESSION AUTHORIZATION;


--
-- Name: TABLE capture_items; Type: ACL; Schema: sonar; Owner: sonar_owner
--

GRANT SELECT ON TABLE sonar.capture_items TO cortex_agent;
GRANT SELECT ON TABLE sonar.capture_items TO cortex_reader;
GRANT SELECT ON TABLE sonar.capture_items TO cortex_service;
GRANT SELECT ON TABLE sonar.capture_items TO engine_mysql_owner;
GRANT SELECT ON TABLE sonar.capture_items TO engine_mysql_service;
GRANT SELECT,INSERT ON TABLE sonar.capture_items TO sonar_service;


--
-- Name: COLUMN capture_items.state; Type: ACL; Schema: sonar; Owner: sonar_owner
--

GRANT UPDATE(state) ON TABLE sonar.capture_items TO sonar_service;


--
-- Name: COLUMN capture_items.tries; Type: ACL; Schema: sonar; Owner: sonar_owner
--

GRANT UPDATE(tries) ON TABLE sonar.capture_items TO sonar_service;


--
-- Name: COLUMN capture_items.rows_returned; Type: ACL; Schema: sonar; Owner: sonar_owner
--

GRANT UPDATE(rows_returned) ON TABLE sonar.capture_items TO sonar_service;


--
-- Name: COLUMN capture_items.errno; Type: ACL; Schema: sonar; Owner: sonar_owner
--

GRANT UPDATE(errno) ON TABLE sonar.capture_items TO sonar_service;


--
-- Name: COLUMN capture_items.sqlstate; Type: ACL; Schema: sonar; Owner: sonar_owner
--

GRANT UPDATE(sqlstate) ON TABLE sonar.capture_items TO sonar_service;


--
-- Name: COLUMN capture_items.message; Type: ACL; Schema: sonar; Owner: sonar_owner
--

GRANT UPDATE(message) ON TABLE sonar.capture_items TO sonar_service;


--
-- Name: COLUMN capture_items.read_at; Type: ACL; Schema: sonar; Owner: sonar_owner
--

GRANT UPDATE(read_at) ON TABLE sonar.capture_items TO sonar_service;


--
-- Name: TABLE capture_kinds; Type: ACL; Schema: sonar; Owner: sonar_owner
--

GRANT SELECT ON TABLE sonar.capture_kinds TO cortex_agent;
GRANT SELECT ON TABLE sonar.capture_kinds TO cortex_reader;
GRANT SELECT ON TABLE sonar.capture_kinds TO cortex_service;
GRANT SELECT ON TABLE sonar.capture_kinds TO sonar_service;


--
-- Name: TABLE capture_rows; Type: ACL; Schema: sonar; Owner: sonar_owner
--

GRANT SELECT ON TABLE sonar.capture_rows TO cortex_agent;
GRANT SELECT ON TABLE sonar.capture_rows TO cortex_reader;
GRANT SELECT ON TABLE sonar.capture_rows TO cortex_service;
GRANT SELECT ON TABLE sonar.capture_rows TO engine_mysql_owner;
GRANT SELECT ON TABLE sonar.capture_rows TO engine_mysql_service;
GRANT SELECT,INSERT ON TABLE sonar.capture_rows TO sonar_service;


--
-- Name: TABLE captures; Type: ACL; Schema: sonar; Owner: sonar_owner
--

GRANT REFERENCES ON TABLE sonar.captures TO insight_owner;
GRANT REFERENCES ON TABLE sonar.captures TO knowledge_owner;
GRANT REFERENCES ON TABLE sonar.captures TO ui_owner;
GRANT SELECT ON TABLE sonar.captures TO cortex_agent;
GRANT SELECT ON TABLE sonar.captures TO cortex_reader;
GRANT SELECT ON TABLE sonar.captures TO cortex_service;
GRANT SELECT ON TABLE sonar.captures TO engine_mysql_service;
GRANT SELECT,INSERT ON TABLE sonar.captures TO sonar_service;
GRANT SELECT,REFERENCES ON TABLE sonar.captures TO engine_mysql_owner;


--
-- Name: COLUMN captures.source_version; Type: ACL; Schema: sonar; Owner: sonar_owner
--

GRANT UPDATE(source_version) ON TABLE sonar.captures TO sonar_service;


--
-- Name: COLUMN captures.flavor; Type: ACL; Schema: sonar; Owner: sonar_owner
--

GRANT UPDATE(flavor) ON TABLE sonar.captures TO sonar_service;


--
-- Name: COLUMN captures.source_identity; Type: ACL; Schema: sonar; Owner: sonar_owner
--

GRANT UPDATE(source_identity) ON TABLE sonar.captures TO sonar_service;


--
-- Name: COLUMN captures.account; Type: ACL; Schema: sonar; Owner: sonar_owner
--

GRANT UPDATE(account) ON TABLE sonar.captures TO sonar_service;


--
-- Name: COLUMN captures.state; Type: ACL; Schema: sonar; Owner: sonar_owner
--

GRANT UPDATE(state) ON TABLE sonar.captures TO sonar_service;


--
-- Name: COLUMN captures.why; Type: ACL; Schema: sonar; Owner: sonar_owner
--

GRANT UPDATE(why) ON TABLE sonar.captures TO sonar_service;


--
-- Name: COLUMN captures.ended_at; Type: ACL; Schema: sonar; Owner: sonar_owner
--

GRANT UPDATE(ended_at) ON TABLE sonar.captures TO sonar_service;


--
-- Name: COLUMN captures.sharing; Type: ACL; Schema: sonar; Owner: sonar_owner
--

GRANT UPDATE(sharing) ON TABLE sonar.captures TO sonar_service;


--
-- Name: COLUMN captures.design; Type: ACL; Schema: sonar; Owner: sonar_owner
--

GRANT UPDATE(design) ON TABLE sonar.captures TO sonar_service;


--
-- Name: TABLE index_activity; Type: ACL; Schema: sonar; Owner: sonar_owner
--

GRANT SELECT ON TABLE sonar.index_activity TO cortex_agent;
GRANT SELECT ON TABLE sonar.index_activity TO cortex_reader;
GRANT SELECT ON TABLE sonar.index_activity TO cortex_service;
GRANT SELECT,INSERT ON TABLE sonar.index_activity TO sonar_service;


--
-- Name: TABLE object_activity; Type: ACL; Schema: sonar; Owner: sonar_owner
--

GRANT SELECT ON TABLE sonar.object_activity TO cortex_agent;
GRANT SELECT ON TABLE sonar.object_activity TO cortex_reader;
GRANT SELECT ON TABLE sonar.object_activity TO cortex_service;
GRANT SELECT,INSERT ON TABLE sonar.object_activity TO sonar_service;


--
-- Name: TABLE object_sizes; Type: ACL; Schema: sonar; Owner: sonar_owner
--

GRANT SELECT ON TABLE sonar.object_sizes TO cortex_agent;
GRANT SELECT ON TABLE sonar.object_sizes TO cortex_reader;
GRANT SELECT ON TABLE sonar.object_sizes TO cortex_service;
GRANT SELECT,INSERT ON TABLE sonar.object_sizes TO sonar_service;


--
-- Name: TABLE population_checks; Type: ACL; Schema: sonar; Owner: sonar_owner
--

GRANT SELECT ON TABLE sonar.population_checks TO cortex_agent;
GRANT SELECT ON TABLE sonar.population_checks TO cortex_reader;
GRANT SELECT ON TABLE sonar.population_checks TO cortex_service;
GRANT SELECT ON TABLE sonar.population_checks TO engine_mysql_owner;
GRANT SELECT,INSERT ON TABLE sonar.population_checks TO sonar_service;


--
-- Name: COLUMN population_checks.statement; Type: ACL; Schema: sonar; Owner: sonar_owner
--

GRANT UPDATE(statement) ON TABLE sonar.population_checks TO sonar_service;


--
-- Name: COLUMN population_checks.source; Type: ACL; Schema: sonar; Owner: sonar_owner
--

GRANT UPDATE(source) ON TABLE sonar.population_checks TO sonar_service;


--
-- Name: COLUMN population_checks.store; Type: ACL; Schema: sonar; Owner: sonar_owner
--

GRANT UPDATE(store) ON TABLE sonar.population_checks TO sonar_service;


--
-- Name: COLUMN population_checks.result; Type: ACL; Schema: sonar; Owner: sonar_owner
--

GRANT UPDATE(result) ON TABLE sonar.population_checks TO sonar_service;


--
-- Name: COLUMN population_checks.difference; Type: ACL; Schema: sonar; Owner: sonar_owner
--

GRANT UPDATE(difference) ON TABLE sonar.population_checks TO sonar_service;


--
-- Name: COLUMN population_checks.checked_at; Type: ACL; Schema: sonar; Owner: sonar_owner
--

GRANT UPDATE(checked_at) ON TABLE sonar.population_checks TO sonar_service;


--
-- Name: TABLE population_items; Type: ACL; Schema: sonar; Owner: sonar_owner
--

GRANT SELECT ON TABLE sonar.population_items TO cortex_agent;
GRANT SELECT ON TABLE sonar.population_items TO cortex_reader;
GRANT SELECT ON TABLE sonar.population_items TO cortex_service;
GRANT SELECT ON TABLE sonar.population_items TO engine_mysql_owner;
GRANT SELECT,INSERT ON TABLE sonar.population_items TO sonar_service;


--
-- Name: COLUMN population_items.written; Type: ACL; Schema: sonar; Owner: sonar_owner
--

GRANT UPDATE(written) ON TABLE sonar.population_items TO sonar_service;


--
-- Name: COLUMN population_items.difference; Type: ACL; Schema: sonar; Owner: sonar_owner
--

GRANT UPDATE(difference) ON TABLE sonar.population_items TO sonar_service;


--
-- Name: COLUMN population_items.state; Type: ACL; Schema: sonar; Owner: sonar_owner
--

GRANT UPDATE(state) ON TABLE sonar.population_items TO sonar_service;


--
-- Name: COLUMN population_items.tries; Type: ACL; Schema: sonar; Owner: sonar_owner
--

GRANT UPDATE(tries) ON TABLE sonar.population_items TO sonar_service;


--
-- Name: COLUMN population_items.error; Type: ACL; Schema: sonar; Owner: sonar_owner
--

GRANT UPDATE(error) ON TABLE sonar.population_items TO sonar_service;


--
-- Name: COLUMN population_items.done_at; Type: ACL; Schema: sonar; Owner: sonar_owner
--

GRANT UPDATE(done_at) ON TABLE sonar.population_items TO sonar_service;


--
-- Name: TABLE populations; Type: ACL; Schema: sonar; Owner: sonar_owner
--

GRANT SELECT ON TABLE sonar.populations TO cortex_agent;
GRANT SELECT ON TABLE sonar.populations TO cortex_reader;
GRANT SELECT ON TABLE sonar.populations TO cortex_service;
GRANT SELECT ON TABLE sonar.populations TO engine_mysql_owner;
GRANT SELECT,INSERT ON TABLE sonar.populations TO sonar_service;


--
-- Name: COLUMN populations.turn; Type: ACL; Schema: sonar; Owner: sonar_owner
--

GRANT UPDATE(turn) ON TABLE sonar.populations TO sonar_service;


--
-- Name: COLUMN populations.state; Type: ACL; Schema: sonar; Owner: sonar_owner
--

GRANT UPDATE(state) ON TABLE sonar.populations TO sonar_service;


--
-- Name: COLUMN populations.why; Type: ACL; Schema: sonar; Owner: sonar_owner
--

GRANT UPDATE(why) ON TABLE sonar.populations TO sonar_service;


--
-- Name: COLUMN populations.verified; Type: ACL; Schema: sonar; Owner: sonar_owner
--

GRANT UPDATE(verified) ON TABLE sonar.populations TO sonar_service;


--
-- Name: COLUMN populations.ended_at; Type: ACL; Schema: sonar; Owner: sonar_owner
--

GRANT UPDATE(ended_at) ON TABLE sonar.populations TO sonar_service;


--
-- Name: TABLE settings; Type: ACL; Schema: sonar; Owner: sonar_owner
--

GRANT REFERENCES ON TABLE sonar.settings TO engine_mysql_owner;
GRANT SELECT ON TABLE sonar.settings TO cortex_agent;
GRANT SELECT ON TABLE sonar.settings TO cortex_reader;
GRANT SELECT ON TABLE sonar.settings TO cortex_service;
GRANT SELECT ON TABLE sonar.settings TO sonar_service;


--
-- Name: TABLE statement_digests; Type: ACL; Schema: sonar; Owner: sonar_owner
--

GRANT SELECT ON TABLE sonar.statement_digests TO cortex_agent;
GRANT SELECT ON TABLE sonar.statement_digests TO cortex_reader;
GRANT SELECT ON TABLE sonar.statement_digests TO cortex_service;
GRANT SELECT,INSERT ON TABLE sonar.statement_digests TO sonar_service;


--
-- Name: TABLE steps; Type: ACL; Schema: sonar; Owner: sonar_owner
--

GRANT SELECT ON TABLE sonar.steps TO cortex_agent;
GRANT SELECT ON TABLE sonar.steps TO cortex_reader;
GRANT SELECT ON TABLE sonar.steps TO cortex_service;
GRANT SELECT ON TABLE sonar.steps TO sonar_service;


--
-- Name: TABLE workspace_settings; Type: ACL; Schema: sonar; Owner: sonar_owner
--

GRANT SELECT ON TABLE sonar.workspace_settings TO cortex_agent;
GRANT SELECT ON TABLE sonar.workspace_settings TO cortex_reader;
GRANT SELECT ON TABLE sonar.workspace_settings TO cortex_service;
GRANT SELECT,INSERT,DELETE ON TABLE sonar.workspace_settings TO sonar_service;


--
-- Name: COLUMN workspace_settings.value_integer; Type: ACL; Schema: sonar; Owner: sonar_owner
--

GRANT UPDATE(value_integer) ON TABLE sonar.workspace_settings TO sonar_service;


--
-- Name: COLUMN workspace_settings.value_number; Type: ACL; Schema: sonar; Owner: sonar_owner
--

GRANT UPDATE(value_number) ON TABLE sonar.workspace_settings TO sonar_service;


--
-- Name: COLUMN workspace_settings.value_text; Type: ACL; Schema: sonar; Owner: sonar_owner
--

GRANT UPDATE(value_text) ON TABLE sonar.workspace_settings TO sonar_service;


--
-- Name: COLUMN workspace_settings.value_boolean; Type: ACL; Schema: sonar; Owner: sonar_owner
--

GRANT UPDATE(value_boolean) ON TABLE sonar.workspace_settings TO sonar_service;


--
-- Name: COLUMN workspace_settings.set_at; Type: ACL; Schema: sonar; Owner: sonar_owner
--

GRANT UPDATE(set_at) ON TABLE sonar.workspace_settings TO sonar_service;


--
-- Name: TABLE categories; Type: ACL; Schema: ui; Owner: ui_owner
--

GRANT SELECT ON TABLE ui.categories TO cortex_agent;
GRANT SELECT ON TABLE ui.categories TO cortex_reader;
GRANT SELECT ON TABLE ui.categories TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE ui.categories TO cortex_owner;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE ui.categories TO ui_service;


--
-- Name: TABLE category_members; Type: ACL; Schema: ui; Owner: ui_owner
--

GRANT SELECT ON TABLE ui.category_members TO cortex_agent;
GRANT SELECT ON TABLE ui.category_members TO cortex_reader;
GRANT SELECT ON TABLE ui.category_members TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE ui.category_members TO cortex_owner;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE ui.category_members TO ui_service;


--
-- Name: TABLE connection_test_rights; Type: ACL; Schema: workspace; Owner: workspace_owner
--

GRANT SELECT ON TABLE workspace.connection_test_rights TO cortex_agent;
GRANT SELECT ON TABLE workspace.connection_test_rights TO cortex_reader;
GRANT SELECT,INSERT ON TABLE workspace.connection_test_rights TO cortex_service;


--
-- Name: TABLE connection_test_steps; Type: ACL; Schema: workspace; Owner: workspace_owner
--

GRANT SELECT ON TABLE workspace.connection_test_steps TO cortex_agent;
GRANT SELECT ON TABLE workspace.connection_test_steps TO cortex_reader;
GRANT SELECT,INSERT ON TABLE workspace.connection_test_steps TO cortex_service;


--
-- Name: TABLE connection_tests; Type: ACL; Schema: workspace; Owner: workspace_owner
--

GRANT REFERENCES ON TABLE workspace.connection_tests TO cortex_owner WITH GRANT OPTION;
GRANT REFERENCES ON TABLE workspace.connection_tests TO engine_mysql_owner;
GRANT REFERENCES ON TABLE workspace.connection_tests TO insight_owner;
GRANT REFERENCES ON TABLE workspace.connection_tests TO knowledge_owner;
GRANT REFERENCES ON TABLE workspace.connection_tests TO ui_owner;
GRANT SELECT ON TABLE workspace.connection_tests TO cortex_agent;
GRANT SELECT ON TABLE workspace.connection_tests TO cortex_reader;
GRANT SELECT,INSERT ON TABLE workspace.connection_tests TO cortex_service;


--
-- Name: TABLE connections; Type: ACL; Schema: workspace; Owner: workspace_owner
--

GRANT REFERENCES ON TABLE workspace.connections TO engine_mysql_owner;
GRANT REFERENCES ON TABLE workspace.connections TO insight_owner;
GRANT REFERENCES ON TABLE workspace.connections TO knowledge_owner;
GRANT REFERENCES ON TABLE workspace.connections TO sonar_owner;
GRANT REFERENCES ON TABLE workspace.connections TO ui_owner;
GRANT SELECT ON TABLE workspace.connections TO cortex_agent;
GRANT SELECT ON TABLE workspace.connections TO cortex_reader;
GRANT SELECT ON TABLE workspace.connections TO cortex_service;
GRANT SELECT ON TABLE workspace.connections TO sonar_service;
GRANT SELECT,INSERT,DELETE ON TABLE workspace.connections TO engine_mysql_service;
GRANT SELECT,INSERT,REFERENCES,DELETE,UPDATE ON TABLE workspace.connections TO cortex_owner WITH GRANT OPTION;


--
-- Name: COLUMN connections.name; Type: ACL; Schema: workspace; Owner: workspace_owner
--

GRANT UPDATE(name) ON TABLE workspace.connections TO engine_mysql_service;


--
-- Name: COLUMN connections.comment; Type: ACL; Schema: workspace; Owner: workspace_owner
--

GRANT UPDATE(comment) ON TABLE workspace.connections TO engine_mysql_service;


--
-- Name: TABLE design_connections; Type: ACL; Schema: workspace; Owner: workspace_owner
--

GRANT SELECT ON TABLE workspace.design_connections TO cortex_agent;
GRANT SELECT ON TABLE workspace.design_connections TO cortex_reader;
GRANT SELECT ON TABLE workspace.design_connections TO cortex_service;
GRANT SELECT,INSERT ON TABLE workspace.design_connections TO sonar_service;


--
-- Name: COLUMN design_connections.connection; Type: ACL; Schema: workspace; Owner: workspace_owner
--

GRANT UPDATE(connection) ON TABLE workspace.design_connections TO sonar_service;


--
-- Name: COLUMN design_connections.updated_at; Type: ACL; Schema: workspace; Owner: workspace_owner
--

GRANT UPDATE(updated_at) ON TABLE workspace.design_connections TO sonar_service;


--
-- Name: TABLE workspaces; Type: ACL; Schema: workspace; Owner: workspace_owner
--

GRANT REFERENCES ON TABLE workspace.workspaces TO engine_mysql_owner;
GRANT REFERENCES ON TABLE workspace.workspaces TO insight_owner;
GRANT REFERENCES ON TABLE workspace.workspaces TO knowledge_owner;
GRANT REFERENCES ON TABLE workspace.workspaces TO sonar_owner;
GRANT REFERENCES ON TABLE workspace.workspaces TO ui_owner;
GRANT SELECT ON TABLE workspace.workspaces TO cortex_agent;
GRANT SELECT ON TABLE workspace.workspaces TO cortex_reader;
GRANT SELECT ON TABLE workspace.workspaces TO cortex_service;


--
-- PostgreSQL database dump complete
--
