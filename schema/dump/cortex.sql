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
-- Name: check_connection_not_read(); Type: FUNCTION; Schema: cortex; Owner: cortex_owner
--

CREATE FUNCTION cortex.check_connection_not_read() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'cortex'
    AS $$
DECLARE
  r uuid := (SELECT id FROM cortex.source_reads WHERE connection = OLD.id AND outcome = 'running' LIMIT 1);
BEGIN
  IF r IS NOT NULL THEN
    RAISE EXCEPTION 'connection % is being read (source read %): remove it once the read ends', OLD.name, r USING ERRCODE = 'object_in_use';
  END IF;
  RETURN OLD;
END $$;


ALTER FUNCTION cortex.check_connection_not_read() OWNER TO cortex_owner;

--
-- Name: FUNCTION check_connection_not_read(); Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON FUNCTION cortex.check_connection_not_read() IS 'refuses to remove a connection while a read of it runs, naming the read: runs as the cortex''s owner, since the engine''s account that removes a connection may not read the reads';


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


ALTER FUNCTION cortex.check_plugin(plugin text) OWNER TO cortex_owner;

--
-- Name: FUNCTION check_plugin(plugin text); Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON FUNCTION cortex.check_plugin(plugin text) IS 'refuses a plugin whose namespace holds a table that is not a plug: unregistered; not of a design keyed (design, id) and extending what it says; extending a workspace''s connection but not keyed by id with a foreign key to it ON DELETE CASCADE; or global but not keyed by id alone, or with a design';


--
-- Name: check_read_scope_part(); Type: FUNCTION; Schema: cortex; Owner: cortex_owner
--

CREATE FUNCTION cortex.check_read_scope_part() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'cortex'
    AS $$
BEGIN
  IF EXISTS (SELECT 1 FROM cortex.read_scopes WHERE id = NEW.scope AND everything) THEN
    RAISE EXCEPTION 'read scope % reads everything: it holds no kinds and no objects', NEW.scope USING ERRCODE = 'check_violation';
  END IF;
  RETURN NULL;
END $$;


ALTER FUNCTION cortex.check_read_scope_part() OWNER TO cortex_owner;

--
-- Name: FUNCTION check_read_scope_part(); Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON FUNCTION cortex.check_read_scope_part() IS 'refuses, at commit, a kind or an object of a choice that reads everything';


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
  SELECT e.id FROM cortex.engines e JOIN cortex.plugins p ON p.id = e.plugin WHERE p.account = engines_of.asking
$$;


ALTER FUNCTION cortex.engines_of(asking name) OWNER TO cortex_owner;

--
-- Name: FUNCTION engines_of(asking name); Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON FUNCTION cortex.engines_of(asking name) IS 'the engines whose plugin''s service account is asking: the fence of a workspace''s connections, worked out once per statement';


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

COMMENT ON FUNCTION cortex.fit_plugin(plugin text) IS 'the plugin''s side of plugging in, run as its owner, again by a migration that adds a table: its tables written by its service account alone, read by the cortex''s accounts; a design''s fenced by design and logged unless the plugin is derived; a connection''s fenced by engine, never logged; a global one neither, its reading and referencing held by cortex_owner with grant option, to be passed to every plugin';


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
  EXECUTE format('GRANT REFERENCES ON cortex.workspace_connections, cortex.source_reads, cortex.connection_tests TO %I', p.namespace || '_owner');
  EXECUTE format('GRANT REFERENCES ON cortex.engines, cortex.engine_versions, cortex.engine_flavors, cortex.object_kinds TO %I', p.namespace || '_owner');
  EXECUTE format('GRANT EXECUTE ON FUNCTION cortex.log_row(), cortex.designs_of(name), cortex.attach_history(text, text[]), cortex.fence(text, text[]), cortex.fit_plugin(text) TO %I',
                 p.namespace || '_owner');
  EXECUTE format('GRANT EXECUTE ON FUNCTION cortex.register_table(text, text, text, text), cortex.register_object_kind(text, text, text, boolean, text, text), cortex.unregister_table(text, text) TO %I',
                 p.namespace || '_owner');
  EXECUTE format('GRANT EXECUTE ON FUNCTION cortex.register_global_table(text, text, text), cortex.share_globals(text) TO %I', p.namespace || '_owner');
  PERFORM cortex.open_globals(plugin);
END $$;


ALTER FUNCTION cortex.open_to(plugin text) OWNER TO cortex_owner;

--
-- Name: FUNCTION open_to(plugin text); Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON FUNCTION cortex.open_to(plugin text) IS 'what a plugin''s owner needs of the cortex to build on it: to see it, to reference the tables its own extend (a workspace''s connection, an extract, a connection''s test, the engines'' declarations and every other plugin''s global table among them), and to register or remove a table or register a kind of object its migration adds';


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
                                'workspace_design_connections', 'source_reads', 'source_read_steps', 'source_read_counts', 'source_read_statements',
                                'live_changes', 'live_change_statements', 'object_sizes', 'object_activity', 'index_activity', 'statement_digests'];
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


ALTER FUNCTION cortex.plug_in(plugin text) OWNER TO cortex_owner;

--
-- Name: FUNCTION plug_in(plugin text); Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON FUNCTION cortex.plug_in(plugin text) IS 'the cortex''s side of plugging in: the cortex''s own grants, history and fence; or a plugin''s tables checked and its service account given its rights on the cortex (a feature''s: the model, an instance''s settings among it, read, never written; an engine''s: the model written, fenced to its engine''s designs, and its own engine''s connections) and every other plugin''s global tables to read';


--
-- Name: register_global_table(text, text, text); Type: FUNCTION; Schema: cortex; Owner: cortex_owner
--

CREATE FUNCTION cortex.register_global_table(plugin text, name text, comment text) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'cortex'
    AS $$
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


ALTER FUNCTION cortex.register_global_table(plugin text, name text, comment text) OWNER TO cortex_owner;

--
-- Name: FUNCTION register_global_table(plugin text, name text, comment text); Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON FUNCTION cortex.register_global_table(plugin text, name text, comment text) IS 'registers a global table a plugin''s migration adds, as a row of cortex.plugin_tables: refused unless run as the plugin''s owner for a table of its namespace it owns, and checked as plug_in checks a plugin''s tables';


--
-- Name: register_object_kind(text, text, text, boolean, text, text); Type: FUNCTION; Schema: cortex; Owner: cortex_owner
--

CREATE FUNCTION cortex.register_object_kind(plugin text, kind text, name text, has_columns boolean, details text, since text) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'cortex'
    AS $$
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


ALTER FUNCTION cortex.register_object_kind(plugin text, kind text, name text, has_columns boolean, details text, since text) OWNER TO cortex_owner;

--
-- Name: FUNCTION register_object_kind(plugin text, kind text, name text, has_columns boolean, details text, since text); Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON FUNCTION cortex.register_object_kind(plugin text, kind text, name text, has_columns boolean, details text, since text) IS 'registers a kind of object an engine plugin''s migration adds, as a row of cortex.object_kinds after the engine''s last: refused unless run as the plugin''s owner, for an engine, with a details table the plugin registered';


--
-- Name: register_table(text, text, text, text); Type: FUNCTION; Schema: cortex; Owner: cortex_owner
--

CREATE FUNCTION cortex.register_table(plugin text, name text, extends text, comment text) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'cortex'
    AS $$
DECLARE
  p cortex.plugins;
BEGIN
  SELECT * INTO STRICT p FROM cortex.plugins WHERE id = register_table.plugin;
  IF current_setting('role') IS DISTINCT FROM p.owner THEN
    RAISE EXCEPTION 'register_table %: run it as %, the owner of %', plugin, p.owner, p.namespace USING ERRCODE = 'insufficient_privilege';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_class c WHERE c.relnamespace = p.namespace::regnamespace AND c.relname = register_table.name
                    AND c.relkind = 'r' AND c.relowner = p.owner::regrole) THEN
    RAISE EXCEPTION 'register_table %: %.% is not a table of %', plugin, p.namespace, name, p.owner USING ERRCODE = 'insufficient_privilege';
  END IF;
  INSERT INTO cortex.plugin_tables (plugin, name, extends, comment) VALUES (register_table.plugin, register_table.name, register_table.extends, register_table.comment);
  PERFORM cortex.check_plugin(register_table.plugin);
END $$;


ALTER FUNCTION cortex.register_table(plugin text, name text, extends text, comment text) OWNER TO cortex_owner;

--
-- Name: FUNCTION register_table(plugin text, name text, extends text, comment text); Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON FUNCTION cortex.register_table(plugin text, name text, extends text, comment text) IS 'registers a table a plugin''s migration adds, as a row of cortex.plugin_tables: refused unless run as the plugin''s owner for a table of its namespace it owns, and checked as plug_in checks a plugin''s tables';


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
-- Name: unregister_table(text, text); Type: FUNCTION; Schema: cortex; Owner: cortex_owner
--

CREATE FUNCTION cortex.unregister_table(plugin text, name text) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'cortex'
    AS $$
DECLARE
  p cortex.plugins;
BEGIN
  SELECT * INTO STRICT p FROM cortex.plugins WHERE id = unregister_table.plugin;
  IF current_setting('role') IS DISTINCT FROM p.owner THEN
    RAISE EXCEPTION 'unregister_table %: run it as %, the owner of %', plugin, p.owner, p.namespace USING ERRCODE = 'insufficient_privilege';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_class c WHERE c.relnamespace = p.namespace::regnamespace AND c.relname = unregister_table.name AND c.relkind = 'r') THEN
    RAISE EXCEPTION 'unregister_table %: drop %.% first', plugin, p.namespace, name USING ERRCODE = 'object_in_use';
  END IF;
  DELETE FROM cortex.plugin_tables pt WHERE pt.plugin = p.id AND pt.name = unregister_table.name;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'unregister_table %: % is not a registered table of %', plugin, name, plugin USING ERRCODE = 'undefined_table';
  END IF;
END $$;


ALTER FUNCTION cortex.unregister_table(plugin text, name text) OWNER TO cortex_owner;

--
-- Name: FUNCTION unregister_table(plugin text, name text); Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON FUNCTION cortex.unregister_table(plugin text, name text) IS 'removes a table a plugin''s migration dropped from cortex.plugin_tables: refused unless run as the plugin''s owner, after the table is gone';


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
-- Name: connection_test_rights; Type: TABLE; Schema: cortex; Owner: cortex_owner
--

CREATE TABLE cortex.connection_test_rights (
    id uuid DEFAULT uuidv7() NOT NULL,
    test uuid NOT NULL,
    "position" integer NOT NULL,
    "grant" text NOT NULL,
    CONSTRAINT connection_test_rights_grant_check CHECK ((length("grant") >= 1)),
    CONSTRAINT connection_test_rights_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT connection_test_rights_position_check CHECK (("position" >= 1))
);


ALTER TABLE cortex.connection_test_rights OWNER TO cortex_owner;

--
-- Name: TABLE connection_test_rights; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON TABLE cortex.connection_test_rights IS 'the grants the connection''s account holds, as the rights step of a test read them (SHOW GRANTS for MySQL), one statement each, never a secret';


--
-- Name: COLUMN connection_test_rights.id; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.connection_test_rights.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN connection_test_rights.test; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.connection_test_rights.test IS 'the test that read it';


--
-- Name: COLUMN connection_test_rights."position"; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.connection_test_rights."position" IS 'its place, as the server listed it';


--
-- Name: COLUMN connection_test_rights."grant"; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.connection_test_rights."grant" IS 'the grant, exactly as the server wrote it (GRANT SELECT, SHOW VIEW ON `shop`.* TO `reporter`@`%`)';


--
-- Name: connection_test_steps; Type: TABLE; Schema: cortex; Owner: cortex_owner
--

CREATE TABLE cortex.connection_test_steps (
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


ALTER TABLE cortex.connection_test_steps OWNER TO cortex_owner;

--
-- Name: TABLE connection_test_steps; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON TABLE cortex.connection_test_steps IS 'the five steps of a connection''s test, every engine''s, each with its outcome and what it said';


--
-- Name: COLUMN connection_test_steps.id; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.connection_test_steps.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN connection_test_steps.test; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.connection_test_steps.test IS 'the test';


--
-- Name: COLUMN connection_test_steps."position"; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.connection_test_steps."position" IS 'its place in the test: 1 first';


--
-- Name: COLUMN connection_test_steps.step; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.connection_test_steps.step IS 'which of the five: reach, secure, sign_in, version, rights';


--
-- Name: COLUMN connection_test_steps.outcome; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.connection_test_steps.outcome IS 'passed, warned, failed, or skipped after a step that failed';


--
-- Name: COLUMN connection_test_steps.said; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.connection_test_steps.said IS 'what it found, in words, never a secret';


--
-- Name: connection_tests; Type: TABLE; Schema: cortex; Owner: cortex_owner
--

CREATE TABLE cortex.connection_tests (
    id uuid DEFAULT uuidv7() NOT NULL,
    connection uuid NOT NULL,
    tested_at timestamp with time zone DEFAULT now() NOT NULL,
    passed boolean NOT NULL,
    source_version text,
    CONSTRAINT connection_tests_id_check CHECK ((uuid_extract_version(id) = 7))
);


ALTER TABLE cortex.connection_tests OWNER TO cortex_owner;

--
-- Name: TABLE connection_tests; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON TABLE cortex.connection_tests IS 'every test of a connection, written whole when it ends: whether it passed and the version the source gave';


--
-- Name: COLUMN connection_tests.id; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.connection_tests.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN connection_tests.connection; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.connection_tests.connection IS 'the connection tested';


--
-- Name: COLUMN connection_tests.tested_at; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.connection_tests.tested_at IS 'when it ran';


--
-- Name: COLUMN connection_tests.passed; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.connection_tests.passed IS 'true when every step passed or warned';


--
-- Name: COLUMN connection_tests.source_version; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.connection_tests.source_version IS 'the version the source gave, as it gave it; NULL when it was not reached';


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
    CONSTRAINT constraint_columns_target CHECK (((to_column IS NULL) OR (to_column_name IS NULL))),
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
    CONSTRAINT constraints_check2 CHECK (((kind = 'foreign'::text) OR ((on_delete IS NULL) AND (on_update IS NULL)))),
    CONSTRAINT constraints_check3 CHECK (("deferrable" OR (NOT initially_deferred))),
    CONSTRAINT constraints_foreign_target CHECK (
CASE
    WHEN (kind = 'foreign'::text) THEN ((num_nonnulls(to_object, to_name) = 1) AND ((to_namespace IS NULL) OR (to_name IS NOT NULL)))
    ELSE (num_nonnulls(to_object, to_name, to_namespace) = 0)
END),
    CONSTRAINT constraints_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT constraints_kind_check CHECK ((kind = ANY (ARRAY['primary'::text, 'unique'::text, 'check'::text, 'foreign'::text]))),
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
    CONSTRAINT dependencies_target CHECK (((num_nonnulls(uses, uses_name) = 1) AND ((uses_namespace IS NULL) OR (uses_name IS NOT NULL)) AND ((uses_kind IS NULL) = (uses_name IS NULL)))),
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
-- Name: index_activity; Type: TABLE; Schema: cortex; Owner: cortex_owner
--

CREATE TABLE cortex.index_activity (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    read uuid NOT NULL,
    index uuid NOT NULL,
    reads bigint NOT NULL,
    since timestamp with time zone,
    CONSTRAINT index_activity_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT index_activity_reads_check CHECK ((reads >= 0))
);


ALTER TABLE cortex.index_activity OWNER TO cortex_owner;

--
-- Name: TABLE index_activity; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON TABLE cortex.index_activity IS 'how often an index was read since the server''s counters started, read at an extract (the activity layer): an index not read is a candidate to look at, never to drop on that alone';


--
-- Name: COLUMN index_activity.id; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.index_activity.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN index_activity.design; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.index_activity.design IS 'the design';


--
-- Name: COLUMN index_activity.read; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.index_activity.read IS 'the extract that read it';


--
-- Name: COLUMN index_activity.index; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.index_activity.index IS 'the index';


--
-- Name: COLUMN index_activity.reads; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.index_activity.reads IS 'how many times it was read';


--
-- Name: COLUMN index_activity.since; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.index_activity.since IS 'since when the server counted';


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
    CONSTRAINT live_change_statements_check1 CHECK (((errno IS NULL) = (sqlstate IS NULL))),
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
    CONSTRAINT live_changes_check1 CHECK (((outcome = 'refused'::text) = ((errno IS NOT NULL) AND (message IS NOT NULL)))),
    CONSTRAINT live_changes_check2 CHECK (((errno IS NULL) = (sqlstate IS NULL))),
    CONSTRAINT live_changes_check3 CHECK (((what <> ALL (ARRAY['change'::text, 'alter'::text])) OR (NOT (typed IS DISTINCT FROM 'change'::text)))),
    CONSTRAINT live_changes_check4 CHECK (((what <> 'drop'::text) OR (NOT (typed IS DISTINCT FROM 'drop'::text)))),
    CONSTRAINT live_changes_check5 CHECK (((what = ANY (ARRAY['change'::text, 'alter'::text, 'drop'::text])) OR (typed IS NULL))),
    CONSTRAINT live_changes_check6 CHECK (((what <> 'setting'::text) OR (NOT (method IS DISTINCT FROM 'runtime'::text)) OR (NOT (method IS DISTINCT FROM 'persist'::text)) OR (NOT (method IS DISTINCT FROM 'persist_only'::text)) OR (NOT (method IS DISTINCT FROM 'config_file'::text)))),
    CONSTRAINT live_changes_check7 CHECK (((what = 'setting'::text) OR (method IS NULL) OR (method = ANY (ARRAY['alter'::text, 'recreate'::text])))),
    CONSTRAINT live_changes_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT live_changes_message_check CHECK ((length(message) >= 1)),
    CONSTRAINT live_changes_method_check CHECK ((method = ANY (ARRAY['alter'::text, 'recreate'::text, 'runtime'::text, 'persist'::text, 'persist_only'::text, 'config_file'::text]))),
    CONSTRAINT live_changes_object_name_check CHECK ((length(object_name) >= 1)),
    CONSTRAINT live_changes_outcome_check CHECK ((outcome = ANY (ARRAY['running'::text, 'applied'::text, 'refused'::text, 'lost'::text]))),
    CONSTRAINT live_changes_script_check CHECK ((length(script) >= 1)),
    CONSTRAINT live_changes_sqlstate_check CHECK ((sqlstate ~ '^[0-9A-Z]{5}$'::text)),
    CONSTRAINT live_changes_typed_check CHECK ((typed = ANY (ARRAY['change'::text, 'drop'::text]))),
    CONSTRAINT live_changes_what_check CHECK ((what = ANY (ARRAY['create'::text, 'change'::text, 'alter'::text, 'drop'::text, 'owner'::text, 'setting'::text])))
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
-- Name: object_activity; Type: TABLE; Schema: cortex; Owner: cortex_owner
--

CREATE TABLE cortex.object_activity (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    read uuid NOT NULL,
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
);


ALTER TABLE cortex.object_activity OWNER TO cortex_owner;

--
-- Name: TABLE object_activity; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON TABLE cortex.object_activity IS 'what an object did since the server''s counters started, read at an extract (the activity layer): a table''s reads and writes, a routine''s executions';


--
-- Name: COLUMN object_activity.id; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.object_activity.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN object_activity.design; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.object_activity.design IS 'the design';


--
-- Name: COLUMN object_activity.read; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.object_activity.read IS 'the extract that read it';


--
-- Name: COLUMN object_activity.object; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.object_activity.object IS 'the object';


--
-- Name: COLUMN object_activity.reads; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.object_activity.reads IS 'rows or reads, as the server counts them, for a table; NULL otherwise';


--
-- Name: COLUMN object_activity.inserts; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.object_activity.inserts IS 'rows inserted, for a table';


--
-- Name: COLUMN object_activity.updates; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.object_activity.updates IS 'rows updated, for a table';


--
-- Name: COLUMN object_activity.deletes; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.object_activity.deletes IS 'rows deleted, for a table';


--
-- Name: COLUMN object_activity.executions; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.object_activity.executions IS 'times run, for a routine, a trigger or an event';


--
-- Name: COLUMN object_activity.since; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.object_activity.since IS 'since when the server counted: its start, or its last reset';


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
-- Name: object_sizes; Type: TABLE; Schema: cortex; Owner: cortex_owner
--

CREATE TABLE cortex.object_sizes (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    read uuid NOT NULL,
    object uuid NOT NULL,
    rows_estimate bigint,
    data_bytes bigint,
    index_bytes bigint,
    as_of timestamp with time zone,
    CONSTRAINT object_sizes_data_bytes_check CHECK ((data_bytes >= 0)),
    CONSTRAINT object_sizes_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT object_sizes_index_bytes_check CHECK ((index_bytes >= 0)),
    CONSTRAINT object_sizes_rows_estimate_check CHECK ((rows_estimate >= 0))
);


ALTER TABLE cortex.object_sizes OWNER TO cortex_owner;

--
-- Name: TABLE object_sizes; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON TABLE cortex.object_sizes IS 'an object''s size as the server estimated it at an extract (the size layer): rows and bytes, with the age of the estimate; never counted, never analysed';


--
-- Name: COLUMN object_sizes.id; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.object_sizes.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN object_sizes.design; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.object_sizes.design IS 'the design';


--
-- Name: COLUMN object_sizes.read; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.object_sizes.read IS 'the extract that read it';


--
-- Name: COLUMN object_sizes.object; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.object_sizes.object IS 'the object (a table, a partitioned table)';


--
-- Name: COLUMN object_sizes.rows_estimate; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.object_sizes.rows_estimate IS 'its rows as the server estimates them; NULL where the server gives none';


--
-- Name: COLUMN object_sizes.data_bytes; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.object_sizes.data_bytes IS 'its data''s bytes as the server gives them';


--
-- Name: COLUMN object_sizes.index_bytes; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.object_sizes.index_bytes IS 'its indexes'' bytes as the server gives them';


--
-- Name: COLUMN object_sizes.as_of; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.object_sizes.as_of IS 'when the server last updated the estimate; NULL where it does not say';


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
    CONSTRAINT plugin_tables_global_extends CHECK (((NOT global) OR (extends IS NULL))),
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
    version integer NOT NULL,
    requires_cortex integer NOT NULL,
    owner text GENERATED ALWAYS AS ((namespace || '_owner'::text)) STORED,
    account text GENERATED ALWAYS AS ((namespace || '_service'::text)) STORED,
    installed_at timestamp with time zone DEFAULT now() NOT NULL,
    logged boolean DEFAULT true NOT NULL,
    CONSTRAINT plugins_check CHECK (((kind <> 'engine'::text) OR (namespace = ('engine_'::text || id)))),
    CONSTRAINT plugins_check1 CHECK (((kind <> 'core'::text) OR ((id = 'cortex'::text) AND (namespace = 'cortex'::text)))),
    CONSTRAINT plugins_id_check CHECK ((id ~ '^[a-z][a-z0-9_]*$'::text)),
    CONSTRAINT plugins_kind_check CHECK ((kind = ANY (ARRAY['core'::text, 'engine'::text, 'feature'::text]))),
    CONSTRAINT plugins_name_check CHECK ((length(name) >= 1)),
    CONSTRAINT plugins_namespace_check CHECK ((namespace ~ '^[a-z][a-z0-9_]*$'::text)),
    CONSTRAINT plugins_requires_cortex_check CHECK ((requires_cortex >= 1)),
    CONSTRAINT plugins_version_check CHECK ((version >= 1))
);


ALTER TABLE cortex.plugins OWNER TO cortex_owner;

--
-- Name: TABLE plugins; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON TABLE cortex.plugins IS 'every plugin installed in schema_forge, the cortex among them: its namespace, its schema version, the cortex version it needs, and its two roles, named after its namespace.';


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
-- Name: COLUMN plugins.version; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.plugins.version IS 'its newest schema version installed here';


--
-- Name: COLUMN plugins.requires_cortex; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.plugins.requires_cortex IS 'the lowest cortex version its tables are written against';


--
-- Name: COLUMN plugins.owner; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.plugins.owner IS 'the role that owns its namespace and runs its migrations, never signing in (engine_mysql_owner)';


--
-- Name: COLUMN plugins.account; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.plugins.account IS 'its service account: the only writer of its namespace, fenced to its engine''s designs (engine_mysql_service)';


--
-- Name: COLUMN plugins.installed_at; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.plugins.installed_at IS 'when it was plugged in';


--
-- Name: COLUMN plugins.logged; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.plugins.logged IS 'true when every change of its rows is an operation of a turn, logged in cortex.row_changes; false for a derived plugin, whose rows are worked out again from the design (insight), never logged';


--
-- Name: read_scope_kinds; Type: TABLE; Schema: cortex; Owner: cortex_owner
--

CREATE TABLE cortex.read_scope_kinds (
    id uuid DEFAULT uuidv7() NOT NULL,
    scope uuid NOT NULL,
    kind text NOT NULL,
    CONSTRAINT read_scope_kinds_id_check CHECK ((uuid_extract_version(id) = 7))
);


ALTER TABLE cortex.read_scope_kinds OWNER TO cortex_owner;

--
-- Name: TABLE read_scope_kinds; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON TABLE cortex.read_scope_kinds IS 'the kinds a choice reads; none: every kind';


--
-- Name: COLUMN read_scope_kinds.id; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.read_scope_kinds.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN read_scope_kinds.scope; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.read_scope_kinds.scope IS 'the choice';


--
-- Name: COLUMN read_scope_kinds.kind; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.read_scope_kinds.kind IS 'a kind, as cortex.object_kinds names it (mysql/table)';


--
-- Name: read_scope_objects; Type: TABLE; Schema: cortex; Owner: cortex_owner
--

CREATE TABLE cortex.read_scope_objects (
    id uuid DEFAULT uuidv7() NOT NULL,
    scope uuid NOT NULL,
    kind text,
    namespace text,
    name text,
    pattern text,
    CONSTRAINT read_scope_objects_check CHECK ((num_nonnulls(name, pattern) = 1)),
    CONSTRAINT read_scope_objects_check1 CHECK (((kind IS NOT NULL) = (name IS NOT NULL))),
    CONSTRAINT read_scope_objects_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT read_scope_objects_name_check CHECK ((length(name) >= 1)),
    CONSTRAINT read_scope_objects_namespace_check CHECK ((length(namespace) >= 1)),
    CONSTRAINT read_scope_objects_pattern_check CHECK ((length(pattern) >= 1))
);


ALTER TABLE cortex.read_scope_objects OWNER TO cortex_owner;

--
-- Name: TABLE read_scope_objects; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON TABLE cortex.read_scope_objects IS 'the objects a choice reads, each by its name or a pattern; none: every object; a whole database is its namespace with the pattern %';


--
-- Name: COLUMN read_scope_objects.id; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.read_scope_objects.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN read_scope_objects.scope; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.read_scope_objects.scope IS 'the choice';


--
-- Name: COLUMN read_scope_objects.kind; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.read_scope_objects.kind IS 'the kind of the object named, since a table and a procedure may share a name (mysql/table); NULL with a pattern, which matches every kind chosen';


--
-- Name: COLUMN read_scope_objects.namespace; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.read_scope_objects.namespace IS 'the database that holds it; NULL for an object of the server itself, which no database holds (an account, a role, a tablespace)';


--
-- Name: COLUMN read_scope_objects.name; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.read_scope_objects.name IS 'the object''s name, as the server holds it; exactly one of name and pattern';


--
-- Name: COLUMN read_scope_objects.pattern; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.read_scope_objects.pattern IS 'a LIKE pattern of names; exactly one of name and pattern';


--
-- Name: read_scopes; Type: TABLE; Schema: cortex; Owner: cortex_owner
--

CREATE TABLE cortex.read_scopes (
    id uuid DEFAULT uuidv7() NOT NULL,
    connection uuid NOT NULL,
    everything boolean NOT NULL,
    made_at timestamp with time zone DEFAULT now() NOT NULL,
    layers text[] DEFAULT '{definitions}'::text[] NOT NULL,
    CONSTRAINT read_scopes_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT read_scopes_layers_check CHECK (((layers <@ ARRAY['definitions'::text, 'size'::text, 'activity'::text, 'snapshot'::text]) AND ('definitions'::text = ANY (layers))))
);


ALTER TABLE cortex.read_scopes OWNER TO cortex_owner;

--
-- Name: TABLE read_scopes; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON TABLE cortex.read_scopes IS 'a choice of what to read from a connection: everything, or the kinds and objects chosen; never changed, a new choice is a new row';


--
-- Name: COLUMN read_scopes.id; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.read_scopes.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN read_scopes.connection; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.read_scopes.connection IS 'the connection it reads';


--
-- Name: COLUMN read_scopes.everything; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.read_scopes.everything IS 'true: every object the engine reads at the server''s version, with no kinds and no objects';


--
-- Name: COLUMN read_scopes.made_at; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.read_scopes.made_at IS 'when it was chosen';


--
-- Name: COLUMN read_scopes.layers; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.read_scopes.layers IS 'what the extract learns: definitions always; size (rows and bytes as the server estimates them), activity (reads and writes since the server started), snapshot (kept so the next extract can draw what grew)';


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
-- Name: schema_migrations; Type: TABLE; Schema: cortex; Owner: cortex_owner
--

CREATE TABLE cortex.schema_migrations (
    plugin text NOT NULL,
    version integer NOT NULL,
    applied_at timestamp with time zone DEFAULT now() NOT NULL,
    checksum text,
    CONSTRAINT schema_migrations_checksum_check CHECK ((checksum ~ '^[0-9a-f]{64}$'::text)),
    CONSTRAINT schema_migrations_version_check CHECK ((version >= 1))
);


ALTER TABLE cortex.schema_migrations OWNER TO cortex_owner;

--
-- Name: TABLE schema_migrations; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON TABLE cortex.schema_migrations IS 'every schema version of every plugin applied to schema_forge, the cortex''s among them.';


--
-- Name: COLUMN schema_migrations.plugin; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.schema_migrations.plugin IS 'the plugin';


--
-- Name: COLUMN schema_migrations.version; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.schema_migrations.version IS 'the version applied';


--
-- Name: COLUMN schema_migrations.applied_at; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.schema_migrations.applied_at IS 'when';


--
-- Name: COLUMN schema_migrations.checksum; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.schema_migrations.checksum IS 'the SHA-256 of the migration file applied, so a file changed after it was applied is refused; NULL for version 1, the table files';


--
-- Name: source_read_counts; Type: TABLE; Schema: cortex; Owner: cortex_owner
--

CREATE TABLE cortex.source_read_counts (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    step uuid NOT NULL,
    "position" integer NOT NULL,
    label text NOT NULL,
    value integer NOT NULL,
    CONSTRAINT source_read_counts_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT source_read_counts_label_check CHECK ((length(label) >= 1)),
    CONSTRAINT source_read_counts_position_check CHECK (("position" >= 1)),
    CONSTRAINT source_read_counts_value_check CHECK ((value >= 0))
);


ALTER TABLE cortex.source_read_counts OWNER TO cortex_owner;

--
-- Name: TABLE source_read_counts; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON TABLE cortex.source_read_counts IS 'what a step of a read gathered, counted (tables, views, foreign keys)';


--
-- Name: COLUMN source_read_counts.id; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_read_counts.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN source_read_counts.design; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_read_counts.design IS 'the design';


--
-- Name: COLUMN source_read_counts.step; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_read_counts.step IS 'the step';


--
-- Name: COLUMN source_read_counts."position"; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_read_counts."position" IS 'its place among the step''s counts';


--
-- Name: COLUMN source_read_counts.label; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_read_counts.label IS 'what is counted, in words (tables)';


--
-- Name: COLUMN source_read_counts.value; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_read_counts.value IS 'how many';


--
-- Name: source_read_statements; Type: TABLE; Schema: cortex; Owner: cortex_owner
--

CREATE TABLE cortex.source_read_statements (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    read uuid NOT NULL,
    step uuid NOT NULL,
    "position" integer NOT NULL,
    statement text NOT NULL,
    outcome text NOT NULL,
    rows_returned bigint,
    errno integer,
    sqlstate text,
    message text,
    sent_at timestamp with time zone DEFAULT now() NOT NULL,
    answered_at timestamp with time zone,
    CONSTRAINT source_read_statements_check CHECK (((outcome = 'refused'::text) = ((errno IS NOT NULL) AND (message IS NOT NULL)))),
    CONSTRAINT source_read_statements_check1 CHECK (((errno IS NULL) = (sqlstate IS NULL))),
    CONSTRAINT source_read_statements_check2 CHECK (((outcome <> 'answered'::text) OR (rows_returned IS NOT NULL))),
    CONSTRAINT source_read_statements_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT source_read_statements_message_check CHECK ((length(message) >= 1)),
    CONSTRAINT source_read_statements_outcome_check CHECK ((outcome = ANY (ARRAY['answered'::text, 'refused'::text, 'lost'::text]))),
    CONSTRAINT source_read_statements_position_check CHECK (("position" >= 1)),
    CONSTRAINT source_read_statements_rows_returned_check CHECK ((rows_returned >= 0)),
    CONSTRAINT source_read_statements_sqlstate_check CHECK ((sqlstate ~ '^[0-9A-Z]{5}$'::text)),
    CONSTRAINT source_read_statements_statement_check CHECK ((length(statement) >= 1))
);


ALTER TABLE cortex.source_read_statements OWNER TO cortex_owner;

--
-- Name: TABLE source_read_statements; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON TABLE cortex.source_read_statements IS 'every statement an extract sends, in order, exactly as sent, with the server''s answer: the rows it returned, or its refusal in the server''s own words, or the connection lost; what the extract screen''s terminal types';


--
-- Name: COLUMN source_read_statements.id; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_read_statements.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN source_read_statements.design; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_read_statements.design IS 'the design the extract fills';


--
-- Name: COLUMN source_read_statements.read; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_read_statements.read IS 'the extract';


--
-- Name: COLUMN source_read_statements.step; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_read_statements.step IS 'the step it was sent in';


--
-- Name: COLUMN source_read_statements."position"; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_read_statements."position" IS 'its place among the extract''s statements: 1 first';


--
-- Name: COLUMN source_read_statements.statement; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_read_statements.statement IS 'the statement, exactly as sent';


--
-- Name: COLUMN source_read_statements.outcome; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_read_statements.outcome IS 'answered; refused, with the server''s error; lost: the connection dropped';


--
-- Name: COLUMN source_read_statements.rows_returned; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_read_statements.rows_returned IS 'how many rows it returned, when answered';


--
-- Name: COLUMN source_read_statements.errno; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_read_statements.errno IS 'the server''s error number when refused or lost';


--
-- Name: COLUMN source_read_statements.sqlstate; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_read_statements.sqlstate IS 'its SQLSTATE';


--
-- Name: COLUMN source_read_statements.message; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_read_statements.message IS 'the server''s message, exactly as it gave it';


--
-- Name: COLUMN source_read_statements.sent_at; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_read_statements.sent_at IS 'when it was sent';


--
-- Name: COLUMN source_read_statements.answered_at; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_read_statements.answered_at IS 'when the answer came; NULL while it runs';


--
-- Name: source_read_steps; Type: TABLE; Schema: cortex; Owner: cortex_owner
--

CREATE TABLE cortex.source_read_steps (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    read uuid NOT NULL,
    "position" integer NOT NULL,
    step text NOT NULL,
    name text NOT NULL,
    state text DEFAULT 'running'::text NOT NULL,
    why text,
    statements integer DEFAULT 0 NOT NULL,
    last_statement text,
    started_at timestamp with time zone DEFAULT now() NOT NULL,
    ended_at timestamp with time zone,
    CONSTRAINT source_read_steps_check CHECK (((state = 'running'::text) = (ended_at IS NULL))),
    CONSTRAINT source_read_steps_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT source_read_steps_name_check CHECK ((length(name) >= 1)),
    CONSTRAINT source_read_steps_position_check CHECK (("position" >= 1)),
    CONSTRAINT source_read_steps_state_check CHECK ((state = ANY (ARRAY['running'::text, 'done'::text, 'skipped'::text, 'failed'::text]))),
    CONSTRAINT source_read_steps_statements_check CHECK ((statements >= 0)),
    CONSTRAINT source_read_steps_step_check CHECK ((step ~ '^[a-z][a-z0-9_]*$'::text))
);


ALTER TABLE cortex.source_read_steps OWNER TO cortex_owner;

--
-- Name: TABLE source_read_steps; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON TABLE cortex.source_read_steps IS 'the steps of a read, as its engine declares them, each as it went';


--
-- Name: COLUMN source_read_steps.id; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_read_steps.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN source_read_steps.design; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_read_steps.design IS 'the design';


--
-- Name: COLUMN source_read_steps.read; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_read_steps.read IS 'the read';


--
-- Name: COLUMN source_read_steps."position"; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_read_steps."position" IS 'its place in the read: 1 first';


--
-- Name: COLUMN source_read_steps.step; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_read_steps.step IS 'the engine''s id for the step';


--
-- Name: COLUMN source_read_steps.name; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_read_steps.name IS 'the step, in words people understand';


--
-- Name: COLUMN source_read_steps.state; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_read_steps.state IS 'running, done, skipped, or failed';


--
-- Name: COLUMN source_read_steps.why; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_read_steps.why IS 'why it was skipped or failed, in words; NULL otherwise';


--
-- Name: COLUMN source_read_steps.statements; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_read_steps.statements IS 'how many statements it sent the source';


--
-- Name: COLUMN source_read_steps.last_statement; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_read_steps.last_statement IS 'the newest statement it sent, as sent';


--
-- Name: COLUMN source_read_steps.started_at; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_read_steps.started_at IS 'when it began';


--
-- Name: COLUMN source_read_steps.ended_at; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_read_steps.ended_at IS 'when it ended; NULL while it runs';


--
-- Name: source_reads; Type: TABLE; Schema: cortex; Owner: cortex_owner
--

CREATE TABLE cortex.source_reads (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    connection uuid,
    scope uuid,
    turn uuid,
    started_at timestamp with time zone DEFAULT now() NOT NULL,
    ended_at timestamp with time zone,
    outcome text DEFAULT 'running'::text NOT NULL,
    source_version text,
    flavor text,
    source_identity text,
    account text,
    connections integer NOT NULL,
    objects integer,
    statements integer,
    error text,
    CONSTRAINT source_reads_check CHECK (((outcome = 'running'::text) = (ended_at IS NULL))),
    CONSTRAINT source_reads_check1 CHECK (((outcome <> 'stored'::text) OR (turn IS NOT NULL))),
    CONSTRAINT source_reads_connections_check CHECK ((connections >= 1)),
    CONSTRAINT source_reads_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT source_reads_objects_check CHECK ((objects >= 0)),
    CONSTRAINT source_reads_outcome_check CHECK ((outcome = ANY (ARRAY['running'::text, 'stored'::text, 'failed'::text]))),
    CONSTRAINT source_reads_statements_check CHECK ((statements >= 0))
);


ALTER TABLE cortex.source_reads OWNER TO cortex_owner;

--
-- Name: TABLE source_reads; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON TABLE cortex.source_reads IS 'every read of a source into a design, as it runs and once it ended: what the source gave and how it went; never logged, so it outlives its connection and its import turn''s undo';


--
-- Name: COLUMN source_reads.id; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_reads.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN source_reads.design; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_reads.design IS 'the design it reads into';


--
-- Name: COLUMN source_reads.connection; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_reads.connection IS 'the connection it read; NULL once that connection is removed, the read kept';


--
-- Name: COLUMN source_reads.scope; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_reads.scope IS 'what it was asked to read; NULL once its connection is removed';


--
-- Name: COLUMN source_reads.turn; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_reads.turn IS 'its import turn: NULL from the moment it claims its connection until the turn opens, never NULL once stored';


--
-- Name: COLUMN source_reads.started_at; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_reads.started_at IS 'when it began';


--
-- Name: COLUMN source_reads.ended_at; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_reads.ended_at IS 'when it ended; NULL while it runs';


--
-- Name: COLUMN source_reads.outcome; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_reads.outcome IS 'running, stored, or failed';


--
-- Name: COLUMN source_reads.source_version; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_reads.source_version IS 'the version the source gave, as it gave it';


--
-- Name: COLUMN source_reads.flavor; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_reads.flavor IS 'the flavor the engine found it to be';


--
-- Name: COLUMN source_reads.source_identity; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_reads.source_identity IS 'the source''s own identity as it gives it (MySQL: @@server_uuid), so two reads of one system are known as one; NULL for a source that gives none';


--
-- Name: COLUMN source_reads.account; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_reads.account IS 'the account it read as, as the source named it';


--
-- Name: COLUMN source_reads.connections; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_reads.connections IS 'how many connections to the source it held at once';


--
-- Name: COLUMN source_reads.objects; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_reads.objects IS 'how many objects it stored';


--
-- Name: COLUMN source_reads.statements; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_reads.statements IS 'how many statements it sent the source';


--
-- Name: COLUMN source_reads.error; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_reads.error IS 'where and why it failed, in words, never a secret; NULL unless it failed';


--
-- Name: statement_digests; Type: TABLE; Schema: cortex; Owner: cortex_owner
--

CREATE TABLE cortex.statement_digests (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    read uuid NOT NULL,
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
);


ALTER TABLE cortex.statement_digests OWNER TO cortex_owner;

--
-- Name: TABLE statement_digests; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON TABLE cortex.statement_digests IS 'a statement shape the server counted since its counters started, read at an extract (the activity layer), with the routine that ran it where the server says: how often, rows examined against rows returned, the time it took';


--
-- Name: COLUMN statement_digests.id; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.statement_digests.id IS 'a UUIDv7 made with its row';


--
-- Name: COLUMN statement_digests.design; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.statement_digests.design IS 'the design';


--
-- Name: COLUMN statement_digests.read; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.statement_digests.read IS 'the extract that read it';


--
-- Name: COLUMN statement_digests.object; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.statement_digests.object IS 'the routine, trigger or event that ran it; NULL when the server does not say';


--
-- Name: COLUMN statement_digests.digest; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.statement_digests.digest IS 'the server''s digest of the statement (MySQL''s DIGEST, PostgreSQL''s queryid)';


--
-- Name: COLUMN statement_digests.statement; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.statement_digests.statement IS 'the statement''s shape, as the server gives it';


--
-- Name: COLUMN statement_digests.executions; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.statement_digests.executions IS 'times run';


--
-- Name: COLUMN statement_digests.rows_examined; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.statement_digests.rows_examined IS 'rows examined in all, where the server counts them';


--
-- Name: COLUMN statement_digests.rows_returned; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.statement_digests.rows_returned IS 'rows returned in all';


--
-- Name: COLUMN statement_digests.total_time_us; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.statement_digests.total_time_us IS 'time taken in all, in microseconds';


--
-- Name: COLUMN statement_digests.since; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.statement_digests.since IS 'since when the server counted';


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
    CONSTRAINT turns_check1 CHECK (((seq IS NULL) = (state = ANY (ARRAY['open'::text, 'rejected'::text])))),
    CONSTRAINT turns_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT turns_kind_check CHECK ((kind = ANY (ARRAY['import'::text, 'edit'::text, 'agent'::text, 'undo'::text, 'restore'::text, 'switch'::text]))),
    CONSTRAINT turns_name_check CHECK (((length(name) >= 1) AND (length(name) <= 100))),
    CONSTRAINT turns_open_has_lease CHECK (((state <> 'open'::text) OR (lease_until IS NOT NULL))),
    CONSTRAINT turns_seq_check CHECK ((seq >= 1)),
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
-- Name: workspace_connections; Type: TABLE; Schema: cortex; Owner: cortex_owner
--

CREATE TABLE cortex.workspace_connections (
    id uuid DEFAULT uuidv7() NOT NULL,
    name text NOT NULL,
    engine text NOT NULL,
    comment text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT workspace_connections_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT workspace_connections_name_check CHECK (((length(name) >= 1) AND (length(name) <= 100)))
);


ALTER TABLE cortex.workspace_connections OWNER TO cortex_owner;

--
-- Name: TABLE workspace_connections; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON TABLE cortex.workspace_connections IS 'every connection of the workspace to a source, never a design''s: that it exists and its engine; where the source is and how it signs in are the engine''s, a row of its own table with the same id';


--
-- Name: COLUMN workspace_connections.id; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.workspace_connections.id IS 'a UUIDv7 made with its row: how everything names the connection, the engine''s row among them';


--
-- Name: COLUMN workspace_connections.name; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.workspace_connections.name IS 'as people call it (shop on the laptop); unique in the workspace';


--
-- Name: COLUMN workspace_connections.engine; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.workspace_connections.engine IS 'the engine the person picked, whose plugin owns everything else of the connection (mysql)';


--
-- Name: COLUMN workspace_connections.comment; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.workspace_connections.comment IS 'what it is for, in a sentence or two';


--
-- Name: COLUMN workspace_connections.created_at; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.workspace_connections.created_at IS 'when it was made';


--
-- Name: workspace_design_connections; Type: TABLE; Schema: cortex; Owner: cortex_owner
--

CREATE TABLE cortex.workspace_design_connections (
    design uuid NOT NULL,
    connection uuid NOT NULL,
    scope uuid NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL
);


ALTER TABLE cortex.workspace_design_connections OWNER TO cortex_owner;

--
-- Name: TABLE workspace_design_connections; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON TABLE cortex.workspace_design_connections IS 'the connection a design is read from and its newest choice, so a later read asks the same';


--
-- Name: COLUMN workspace_design_connections.design; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.workspace_design_connections.design IS 'the design';


--
-- Name: COLUMN workspace_design_connections.connection; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.workspace_design_connections.connection IS 'the connection it is read from';


--
-- Name: COLUMN workspace_design_connections.scope; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.workspace_design_connections.scope IS 'its newest choice of what to read';


--
-- Name: COLUMN workspace_design_connections.updated_at; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.workspace_design_connections.updated_at IS 'when it was last set';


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
-- Name: connection_test_rights connection_test_rights_pkey; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.connection_test_rights
    ADD CONSTRAINT connection_test_rights_pkey PRIMARY KEY (id);


--
-- Name: connection_test_rights connection_test_rights_test_position_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.connection_test_rights
    ADD CONSTRAINT connection_test_rights_test_position_key UNIQUE (test, "position");


--
-- Name: connection_test_steps connection_test_steps_pkey; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.connection_test_steps
    ADD CONSTRAINT connection_test_steps_pkey PRIMARY KEY (id);


--
-- Name: connection_test_steps connection_test_steps_test_position_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.connection_test_steps
    ADD CONSTRAINT connection_test_steps_test_position_key UNIQUE (test, "position");


--
-- Name: connection_tests connection_tests_pkey; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.connection_tests
    ADD CONSTRAINT connection_tests_pkey PRIMARY KEY (id);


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
-- Name: index_activity index_activity_design_id_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.index_activity
    ADD CONSTRAINT index_activity_design_id_key UNIQUE (design, id);


--
-- Name: index_activity index_activity_pkey; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.index_activity
    ADD CONSTRAINT index_activity_pkey PRIMARY KEY (id);


--
-- Name: index_activity index_activity_read_index_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.index_activity
    ADD CONSTRAINT index_activity_read_index_key UNIQUE (read, index);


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
-- Name: object_activity object_activity_design_id_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.object_activity
    ADD CONSTRAINT object_activity_design_id_key UNIQUE (design, id);


--
-- Name: object_activity object_activity_pkey; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.object_activity
    ADD CONSTRAINT object_activity_pkey PRIMARY KEY (id);


--
-- Name: object_activity object_activity_read_object_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.object_activity
    ADD CONSTRAINT object_activity_read_object_key UNIQUE (read, object);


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
-- Name: object_sizes object_sizes_design_id_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.object_sizes
    ADD CONSTRAINT object_sizes_design_id_key UNIQUE (design, id);


--
-- Name: object_sizes object_sizes_pkey; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.object_sizes
    ADD CONSTRAINT object_sizes_pkey PRIMARY KEY (id);


--
-- Name: object_sizes object_sizes_read_object_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.object_sizes
    ADD CONSTRAINT object_sizes_read_object_key UNIQUE (read, object);


--
-- Name: objects objects_design_id_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.objects
    ADD CONSTRAINT objects_design_id_key UNIQUE (design, id);


--
-- Name: objects objects_design_id_namespace_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.objects
    ADD CONSTRAINT objects_design_id_namespace_key UNIQUE (design, id, namespace);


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
-- Name: read_scope_kinds read_scope_kinds_pkey; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.read_scope_kinds
    ADD CONSTRAINT read_scope_kinds_pkey PRIMARY KEY (id);


--
-- Name: read_scope_kinds read_scope_kinds_scope_kind_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.read_scope_kinds
    ADD CONSTRAINT read_scope_kinds_scope_kind_key UNIQUE (scope, kind);


--
-- Name: read_scope_objects read_scope_objects_pkey; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.read_scope_objects
    ADD CONSTRAINT read_scope_objects_pkey PRIMARY KEY (id);


--
-- Name: read_scopes read_scopes_pkey; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.read_scopes
    ADD CONSTRAINT read_scopes_pkey PRIMARY KEY (id);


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
-- Name: schema_migrations schema_migrations_pkey; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.schema_migrations
    ADD CONSTRAINT schema_migrations_pkey PRIMARY KEY (plugin, version);


--
-- Name: source_read_counts source_read_counts_design_id_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.source_read_counts
    ADD CONSTRAINT source_read_counts_design_id_key UNIQUE (design, id);


--
-- Name: source_read_counts source_read_counts_pkey; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.source_read_counts
    ADD CONSTRAINT source_read_counts_pkey PRIMARY KEY (id);


--
-- Name: source_read_counts source_read_counts_step_position_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.source_read_counts
    ADD CONSTRAINT source_read_counts_step_position_key UNIQUE (step, "position");


--
-- Name: source_read_statements source_read_statements_design_id_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.source_read_statements
    ADD CONSTRAINT source_read_statements_design_id_key UNIQUE (design, id);


--
-- Name: source_read_statements source_read_statements_pkey; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.source_read_statements
    ADD CONSTRAINT source_read_statements_pkey PRIMARY KEY (id);


--
-- Name: source_read_statements source_read_statements_read_position_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.source_read_statements
    ADD CONSTRAINT source_read_statements_read_position_key UNIQUE (read, "position");


--
-- Name: source_read_steps source_read_steps_design_id_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.source_read_steps
    ADD CONSTRAINT source_read_steps_design_id_key UNIQUE (design, id);


--
-- Name: source_read_steps source_read_steps_pkey; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.source_read_steps
    ADD CONSTRAINT source_read_steps_pkey PRIMARY KEY (id);


--
-- Name: source_read_steps source_read_steps_read_position_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.source_read_steps
    ADD CONSTRAINT source_read_steps_read_position_key UNIQUE (read, "position");


--
-- Name: source_reads source_reads_design_id_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.source_reads
    ADD CONSTRAINT source_reads_design_id_key UNIQUE (design, id);


--
-- Name: source_reads source_reads_pkey; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.source_reads
    ADD CONSTRAINT source_reads_pkey PRIMARY KEY (id);


--
-- Name: statement_digests statement_digests_design_id_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.statement_digests
    ADD CONSTRAINT statement_digests_design_id_key UNIQUE (design, id);


--
-- Name: statement_digests statement_digests_pkey; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.statement_digests
    ADD CONSTRAINT statement_digests_pkey PRIMARY KEY (id);


--
-- Name: statement_digests statement_digests_read_object_digest_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.statement_digests
    ADD CONSTRAINT statement_digests_read_object_digest_key UNIQUE NULLS NOT DISTINCT (read, object, digest);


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
-- Name: workspace_connections workspace_connections_name_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.workspace_connections
    ADD CONSTRAINT workspace_connections_name_key UNIQUE (name);


--
-- Name: workspace_connections workspace_connections_pkey; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.workspace_connections
    ADD CONSTRAINT workspace_connections_pkey PRIMARY KEY (id);


--
-- Name: workspace_design_connections workspace_design_connections_pkey; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.workspace_design_connections
    ADD CONSTRAINT workspace_design_connections_pkey PRIMARY KEY (design);


--
-- Name: columns_object; Type: INDEX; Schema: cortex; Owner: cortex_owner
--

CREATE INDEX columns_object ON cortex.columns USING btree (design, object);


--
-- Name: connection_tests_connection; Type: INDEX; Schema: cortex; Owner: cortex_owner
--

CREATE INDEX connection_tests_connection ON cortex.connection_tests USING btree (connection, tested_at);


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
-- Name: locked_versions_turn; Type: INDEX; Schema: cortex; Owner: cortex_owner
--

CREATE INDEX locked_versions_turn ON cortex.locked_versions USING btree (design, turn);


--
-- Name: namespaces_parent; Type: INDEX; Schema: cortex; Owner: cortex_owner
--

CREATE INDEX namespaces_parent ON cortex.namespaces USING btree (design, parent);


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
-- Name: read_scope_objects_scope; Type: INDEX; Schema: cortex; Owner: cortex_owner
--

CREATE INDEX read_scope_objects_scope ON cortex.read_scope_objects USING btree (scope);


--
-- Name: read_scopes_connection; Type: INDEX; Schema: cortex; Owner: cortex_owner
--

CREATE INDEX read_scopes_connection ON cortex.read_scopes USING btree (connection);


--
-- Name: row_changes_operation; Type: INDEX; Schema: cortex; Owner: cortex_owner
--

CREATE INDEX row_changes_operation ON cortex.row_changes USING btree (design, operation);


--
-- Name: row_changes_row; Type: INDEX; Schema: cortex; Owner: cortex_owner
--

CREATE INDEX row_changes_row ON cortex.row_changes USING btree (design, row_id);


--
-- Name: source_read_counts_step; Type: INDEX; Schema: cortex; Owner: cortex_owner
--

CREATE INDEX source_read_counts_step ON cortex.source_read_counts USING btree (design, step);


--
-- Name: source_read_steps_read; Type: INDEX; Schema: cortex; Owner: cortex_owner
--

CREATE INDEX source_read_steps_read ON cortex.source_read_steps USING btree (design, read);


--
-- Name: source_reads_connection; Type: INDEX; Schema: cortex; Owner: cortex_owner
--

CREATE INDEX source_reads_connection ON cortex.source_reads USING btree (connection);


--
-- Name: source_reads_one_running; Type: INDEX; Schema: cortex; Owner: cortex_owner
--

CREATE UNIQUE INDEX source_reads_one_running ON cortex.source_reads USING btree (connection) WHERE (outcome = 'running'::text);


--
-- Name: source_reads_scope; Type: INDEX; Schema: cortex; Owner: cortex_owner
--

CREATE INDEX source_reads_scope ON cortex.source_reads USING btree (scope);


--
-- Name: source_reads_turn; Type: INDEX; Schema: cortex; Owner: cortex_owner
--

CREATE INDEX source_reads_turn ON cortex.source_reads USING btree (design, turn);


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
-- Name: workspace_connections_engine; Type: INDEX; Schema: cortex; Owner: cortex_owner
--

CREATE INDEX workspace_connections_engine ON cortex.workspace_connections USING btree (engine);


--
-- Name: workspace_design_connections_connection; Type: INDEX; Schema: cortex; Owner: cortex_owner
--

CREATE INDEX workspace_design_connections_connection ON cortex.workspace_design_connections USING btree (connection);


--
-- Name: workspace_design_connections_scope; Type: INDEX; Schema: cortex; Owner: cortex_owner
--

CREATE INDEX workspace_design_connections_scope ON cortex.workspace_design_connections USING btree (scope);


--
-- Name: workspace_connections check_connection_not_read; Type: TRIGGER; Schema: cortex; Owner: cortex_owner
--

CREATE TRIGGER check_connection_not_read BEFORE DELETE ON cortex.workspace_connections FOR EACH ROW EXECUTE FUNCTION cortex.check_connection_not_read();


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
-- Name: read_scope_kinds check_read_scope_part; Type: TRIGGER; Schema: cortex; Owner: cortex_owner
--

CREATE CONSTRAINT TRIGGER check_read_scope_part AFTER INSERT OR UPDATE ON cortex.read_scope_kinds DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION cortex.check_read_scope_part();


--
-- Name: read_scope_objects check_read_scope_part; Type: TRIGGER; Schema: cortex; Owner: cortex_owner
--

CREATE CONSTRAINT TRIGGER check_read_scope_part AFTER INSERT OR UPDATE ON cortex.read_scope_objects DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION cortex.check_read_scope_part();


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
-- Name: connection_test_rights connection_test_rights_test_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.connection_test_rights
    ADD CONSTRAINT connection_test_rights_test_fkey FOREIGN KEY (test) REFERENCES cortex.connection_tests(id) ON DELETE CASCADE;


--
-- Name: connection_test_steps connection_test_steps_test_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.connection_test_steps
    ADD CONSTRAINT connection_test_steps_test_fkey FOREIGN KEY (test) REFERENCES cortex.connection_tests(id) ON DELETE CASCADE;


--
-- Name: connection_tests connection_tests_connection_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.connection_tests
    ADD CONSTRAINT connection_tests_connection_fkey FOREIGN KEY (connection) REFERENCES cortex.workspace_connections(id) ON DELETE CASCADE;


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
-- Name: index_activity index_activity_design_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.index_activity
    ADD CONSTRAINT index_activity_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: index_activity index_activity_design_index_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.index_activity
    ADD CONSTRAINT index_activity_design_index_fkey FOREIGN KEY (design, index) REFERENCES cortex.indexes(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: index_activity index_activity_design_read_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.index_activity
    ADD CONSTRAINT index_activity_design_read_fkey FOREIGN KEY (design, read) REFERENCES cortex.source_reads(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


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
    ADD CONSTRAINT live_changes_connection_fkey FOREIGN KEY (connection) REFERENCES cortex.workspace_connections(id) ON DELETE RESTRICT;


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
    ADD CONSTRAINT live_changes_turn_fkey FOREIGN KEY (turn) REFERENCES cortex.turns(id);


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
-- Name: object_activity object_activity_design_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.object_activity
    ADD CONSTRAINT object_activity_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: object_activity object_activity_design_object_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.object_activity
    ADD CONSTRAINT object_activity_design_object_fkey FOREIGN KEY (design, object) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: object_activity object_activity_design_read_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.object_activity
    ADD CONSTRAINT object_activity_design_read_fkey FOREIGN KEY (design, read) REFERENCES cortex.source_reads(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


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
-- Name: object_sizes object_sizes_design_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.object_sizes
    ADD CONSTRAINT object_sizes_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: object_sizes object_sizes_design_object_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.object_sizes
    ADD CONSTRAINT object_sizes_design_object_fkey FOREIGN KEY (design, object) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: object_sizes object_sizes_design_read_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.object_sizes
    ADD CONSTRAINT object_sizes_design_read_fkey FOREIGN KEY (design, read) REFERENCES cortex.source_reads(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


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
-- Name: read_scope_kinds read_scope_kinds_kind_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.read_scope_kinds
    ADD CONSTRAINT read_scope_kinds_kind_fkey FOREIGN KEY (kind) REFERENCES cortex.object_kinds(id);


--
-- Name: read_scope_kinds read_scope_kinds_scope_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.read_scope_kinds
    ADD CONSTRAINT read_scope_kinds_scope_fkey FOREIGN KEY (scope) REFERENCES cortex.read_scopes(id) ON DELETE CASCADE;


--
-- Name: read_scope_objects read_scope_objects_kind_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.read_scope_objects
    ADD CONSTRAINT read_scope_objects_kind_fkey FOREIGN KEY (kind) REFERENCES cortex.object_kinds(id);


--
-- Name: read_scope_objects read_scope_objects_scope_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.read_scope_objects
    ADD CONSTRAINT read_scope_objects_scope_fkey FOREIGN KEY (scope) REFERENCES cortex.read_scopes(id) ON DELETE CASCADE;


--
-- Name: read_scopes read_scopes_connection_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.read_scopes
    ADD CONSTRAINT read_scopes_connection_fkey FOREIGN KEY (connection) REFERENCES cortex.workspace_connections(id) ON DELETE CASCADE;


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
-- Name: schema_migrations schema_migrations_plugin_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.schema_migrations
    ADD CONSTRAINT schema_migrations_plugin_fkey FOREIGN KEY (plugin) REFERENCES cortex.plugins(id) ON DELETE CASCADE;


--
-- Name: source_read_counts source_read_counts_design_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.source_read_counts
    ADD CONSTRAINT source_read_counts_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: source_read_counts source_read_counts_design_step_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.source_read_counts
    ADD CONSTRAINT source_read_counts_design_step_fkey FOREIGN KEY (design, step) REFERENCES cortex.source_read_steps(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: source_read_statements source_read_statements_design_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.source_read_statements
    ADD CONSTRAINT source_read_statements_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: source_read_statements source_read_statements_design_read_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.source_read_statements
    ADD CONSTRAINT source_read_statements_design_read_fkey FOREIGN KEY (design, read) REFERENCES cortex.source_reads(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: source_read_statements source_read_statements_design_step_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.source_read_statements
    ADD CONSTRAINT source_read_statements_design_step_fkey FOREIGN KEY (design, step) REFERENCES cortex.source_read_steps(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: source_read_steps source_read_steps_design_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.source_read_steps
    ADD CONSTRAINT source_read_steps_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: source_read_steps source_read_steps_design_read_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.source_read_steps
    ADD CONSTRAINT source_read_steps_design_read_fkey FOREIGN KEY (design, read) REFERENCES cortex.source_reads(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: source_reads source_reads_connection_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.source_reads
    ADD CONSTRAINT source_reads_connection_fkey FOREIGN KEY (connection) REFERENCES cortex.workspace_connections(id) ON DELETE SET NULL;


--
-- Name: source_reads source_reads_design_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.source_reads
    ADD CONSTRAINT source_reads_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: source_reads source_reads_design_turn_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.source_reads
    ADD CONSTRAINT source_reads_design_turn_fkey FOREIGN KEY (design, turn) REFERENCES cortex.turns(design, id) DEFERRABLE INITIALLY DEFERRED;


--
-- Name: source_reads source_reads_scope_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.source_reads
    ADD CONSTRAINT source_reads_scope_fkey FOREIGN KEY (scope) REFERENCES cortex.read_scopes(id) ON DELETE SET NULL;


--
-- Name: statement_digests statement_digests_design_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.statement_digests
    ADD CONSTRAINT statement_digests_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: statement_digests statement_digests_design_object_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.statement_digests
    ADD CONSTRAINT statement_digests_design_object_fkey FOREIGN KEY (design, object) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: statement_digests statement_digests_design_read_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.statement_digests
    ADD CONSTRAINT statement_digests_design_read_fkey FOREIGN KEY (design, read) REFERENCES cortex.source_reads(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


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
-- Name: workspace_connections workspace_connections_engine_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.workspace_connections
    ADD CONSTRAINT workspace_connections_engine_fkey FOREIGN KEY (engine) REFERENCES cortex.engines(id);


--
-- Name: workspace_design_connections workspace_design_connections_connection_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.workspace_design_connections
    ADD CONSTRAINT workspace_design_connections_connection_fkey FOREIGN KEY (connection) REFERENCES cortex.workspace_connections(id) ON DELETE CASCADE;


--
-- Name: workspace_design_connections workspace_design_connections_design_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.workspace_design_connections
    ADD CONSTRAINT workspace_design_connections_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;


--
-- Name: workspace_design_connections workspace_design_connections_scope_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.workspace_design_connections
    ADD CONSTRAINT workspace_design_connections_scope_fkey FOREIGN KEY (scope) REFERENCES cortex.read_scopes(id) ON DELETE CASCADE;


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

CREATE POLICY everyone ON cortex.branches TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);


--
-- Name: columns everyone; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY everyone ON cortex.columns TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);


--
-- Name: constraint_columns everyone; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY everyone ON cortex.constraint_columns TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);


--
-- Name: constraints everyone; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY everyone ON cortex.constraints TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);


--
-- Name: dependencies everyone; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY everyone ON cortex.dependencies TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);


--
-- Name: designs everyone; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY everyone ON cortex.designs TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);


--
-- Name: index_activity everyone; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY everyone ON cortex.index_activity TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);


--
-- Name: index_parts everyone; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY everyone ON cortex.index_parts TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);


--
-- Name: indexes everyone; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY everyone ON cortex.indexes TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);


--
-- Name: instance_settings everyone; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY everyone ON cortex.instance_settings TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);


--
-- Name: live_change_statements everyone; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY everyone ON cortex.live_change_statements TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);


--
-- Name: live_changes everyone; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY everyone ON cortex.live_changes TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);


--
-- Name: locked_versions everyone; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY everyone ON cortex.locked_versions TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);


--
-- Name: namespaces everyone; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY everyone ON cortex.namespaces TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);


--
-- Name: object_activity everyone; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY everyone ON cortex.object_activity TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);


--
-- Name: object_sizes everyone; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY everyone ON cortex.object_sizes TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);


--
-- Name: objects everyone; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY everyone ON cortex.objects TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);


--
-- Name: operations everyone; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY everyone ON cortex.operations TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);


--
-- Name: row_changes everyone; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY everyone ON cortex.row_changes TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);


--
-- Name: source_read_counts everyone; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY everyone ON cortex.source_read_counts TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);


--
-- Name: source_read_statements everyone; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY everyone ON cortex.source_read_statements TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);


--
-- Name: source_read_steps everyone; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY everyone ON cortex.source_read_steps TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);


--
-- Name: source_reads everyone; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY everyone ON cortex.source_reads TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);


--
-- Name: statement_digests everyone; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY everyone ON cortex.statement_digests TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);


--
-- Name: turns everyone; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY everyone ON cortex.turns TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);


--
-- Name: workspace_connections everyone; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY everyone ON cortex.workspace_connections TO cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);


--
-- Name: workspace_design_connections everyone; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY everyone ON cortex.workspace_design_connections TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);


--
-- Name: index_activity; Type: ROW SECURITY; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE cortex.index_activity ENABLE ROW LEVEL SECURITY;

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
-- Name: object_activity; Type: ROW SECURITY; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE cortex.object_activity ENABLE ROW LEVEL SECURITY;

--
-- Name: object_sizes; Type: ROW SECURITY; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE cortex.object_sizes ENABLE ROW LEVEL SECURITY;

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
-- Name: index_activity own_engine; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY own_engine ON cortex.index_activity USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));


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
-- Name: object_activity own_engine; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY own_engine ON cortex.object_activity USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));


--
-- Name: object_sizes own_engine; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY own_engine ON cortex.object_sizes USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));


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
-- Name: source_read_counts own_engine; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY own_engine ON cortex.source_read_counts USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));


--
-- Name: source_read_statements own_engine; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY own_engine ON cortex.source_read_statements USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));


--
-- Name: source_read_steps own_engine; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY own_engine ON cortex.source_read_steps USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));


--
-- Name: source_reads own_engine; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY own_engine ON cortex.source_reads USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));


--
-- Name: statement_digests own_engine; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY own_engine ON cortex.statement_digests USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));


--
-- Name: turns own_engine; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY own_engine ON cortex.turns USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));


--
-- Name: workspace_connections own_engine; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY own_engine ON cortex.workspace_connections USING ((engine IN ( SELECT cortex.engines_of(CURRENT_USER) AS engines_of))) WITH CHECK ((engine IN ( SELECT cortex.engines_of(CURRENT_USER) AS engines_of)));


--
-- Name: workspace_design_connections own_engine; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY own_engine ON cortex.workspace_design_connections USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));


--
-- Name: row_changes; Type: ROW SECURITY; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE cortex.row_changes ENABLE ROW LEVEL SECURITY;

--
-- Name: source_read_counts; Type: ROW SECURITY; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE cortex.source_read_counts ENABLE ROW LEVEL SECURITY;

--
-- Name: source_read_statements; Type: ROW SECURITY; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE cortex.source_read_statements ENABLE ROW LEVEL SECURITY;

--
-- Name: source_read_steps; Type: ROW SECURITY; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE cortex.source_read_steps ENABLE ROW LEVEL SECURITY;

--
-- Name: source_reads; Type: ROW SECURITY; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE cortex.source_reads ENABLE ROW LEVEL SECURITY;

--
-- Name: statement_digests; Type: ROW SECURITY; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE cortex.statement_digests ENABLE ROW LEVEL SECURITY;

--
-- Name: turns; Type: ROW SECURITY; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE cortex.turns ENABLE ROW LEVEL SECURITY;

--
-- Name: workspace_connections; Type: ROW SECURITY; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE cortex.workspace_connections ENABLE ROW LEVEL SECURITY;

--
-- Name: workspace_design_connections; Type: ROW SECURITY; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE cortex.workspace_design_connections ENABLE ROW LEVEL SECURITY;

--
-- Name: SCHEMA cortex; Type: ACL; Schema: -; Owner: cortex_owner
--

GRANT USAGE ON SCHEMA cortex TO cortex_service;
GRANT USAGE ON SCHEMA cortex TO cortex_agent;
GRANT USAGE ON SCHEMA cortex TO cortex_reader;


--
-- Name: SCHEMA public; Type: ACL; Schema: -; Owner: pg_database_owner
--

REVOKE USAGE ON SCHEMA public FROM PUBLIC;


--
-- Name: FUNCTION attach_history(ns text, tabs text[]); Type: ACL; Schema: cortex; Owner: cortex_owner
--

REVOKE ALL ON FUNCTION cortex.attach_history(ns text, tabs text[]) FROM PUBLIC;


--
-- Name: FUNCTION check_connection_not_read(); Type: ACL; Schema: cortex; Owner: cortex_owner
--

REVOKE ALL ON FUNCTION cortex.check_connection_not_read() FROM PUBLIC;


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
-- Name: FUNCTION check_read_scope_part(); Type: ACL; Schema: cortex; Owner: cortex_owner
--

REVOKE ALL ON FUNCTION cortex.check_read_scope_part() FROM PUBLIC;


--
-- Name: FUNCTION constraint_columns_target_matches(); Type: ACL; Schema: cortex; Owner: cortex_owner
--

REVOKE ALL ON FUNCTION cortex.constraint_columns_target_matches() FROM PUBLIC;


--
-- Name: FUNCTION designs_of(asking name); Type: ACL; Schema: cortex; Owner: cortex_owner
--

REVOKE ALL ON FUNCTION cortex.designs_of(asking name) FROM PUBLIC;
GRANT ALL ON FUNCTION cortex.designs_of(asking name) TO cortex_service;
GRANT ALL ON FUNCTION cortex.designs_of(asking name) TO cortex_agent;
GRANT ALL ON FUNCTION cortex.designs_of(asking name) TO cortex_reader;


--
-- Name: FUNCTION engines_of(asking name); Type: ACL; Schema: cortex; Owner: cortex_owner
--

REVOKE ALL ON FUNCTION cortex.engines_of(asking name) FROM PUBLIC;
GRANT ALL ON FUNCTION cortex.engines_of(asking name) TO cortex_service;
GRANT ALL ON FUNCTION cortex.engines_of(asking name) TO cortex_agent;
GRANT ALL ON FUNCTION cortex.engines_of(asking name) TO cortex_reader;


--
-- Name: FUNCTION fence(ns text, tabs text[]); Type: ACL; Schema: cortex; Owner: cortex_owner
--

REVOKE ALL ON FUNCTION cortex.fence(ns text, tabs text[]) FROM PUBLIC;


--
-- Name: FUNCTION fit_plugin(plugin text); Type: ACL; Schema: cortex; Owner: cortex_owner
--

REVOKE ALL ON FUNCTION cortex.fit_plugin(plugin text) FROM PUBLIC;


--
-- Name: FUNCTION grant_global(ns text, t text); Type: ACL; Schema: cortex; Owner: cortex_owner
--

REVOKE ALL ON FUNCTION cortex.grant_global(ns text, t text) FROM PUBLIC;


--
-- Name: FUNCTION log_row(); Type: ACL; Schema: cortex; Owner: cortex_owner
--

REVOKE ALL ON FUNCTION cortex.log_row() FROM PUBLIC;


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
-- Name: FUNCTION register_global_table(plugin text, name text, comment text); Type: ACL; Schema: cortex; Owner: cortex_owner
--

REVOKE ALL ON FUNCTION cortex.register_global_table(plugin text, name text, comment text) FROM PUBLIC;


--
-- Name: FUNCTION register_object_kind(plugin text, kind text, name text, has_columns boolean, details text, since text); Type: ACL; Schema: cortex; Owner: cortex_owner
--

REVOKE ALL ON FUNCTION cortex.register_object_kind(plugin text, kind text, name text, has_columns boolean, details text, since text) FROM PUBLIC;


--
-- Name: FUNCTION register_table(plugin text, name text, extends text, comment text); Type: ACL; Schema: cortex; Owner: cortex_owner
--

REVOKE ALL ON FUNCTION cortex.register_table(plugin text, name text, extends text, comment text) FROM PUBLIC;


--
-- Name: FUNCTION share_globals(plugin text); Type: ACL; Schema: cortex; Owner: cortex_owner
--

REVOKE ALL ON FUNCTION cortex.share_globals(plugin text) FROM PUBLIC;


--
-- Name: FUNCTION undo(turn uuid); Type: ACL; Schema: cortex; Owner: cortex_owner
--

REVOKE ALL ON FUNCTION cortex.undo(turn uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION cortex.undo(turn uuid) TO cortex_service;
GRANT ALL ON FUNCTION cortex.undo(turn uuid) TO cortex_agent;


--
-- Name: FUNCTION unregister_table(plugin text, name text); Type: ACL; Schema: cortex; Owner: cortex_owner
--

REVOKE ALL ON FUNCTION cortex.unregister_table(plugin text, name text) FROM PUBLIC;


--
-- Name: TABLE branches; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.branches TO cortex_service;
GRANT SELECT ON TABLE cortex.branches TO cortex_agent;
GRANT SELECT ON TABLE cortex.branches TO cortex_reader;


--
-- Name: TABLE columns; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.columns TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.columns TO cortex_agent;
GRANT SELECT ON TABLE cortex.columns TO cortex_reader;


--
-- Name: TABLE connection_test_rights; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT SELECT,INSERT ON TABLE cortex.connection_test_rights TO cortex_service;
GRANT SELECT ON TABLE cortex.connection_test_rights TO cortex_agent;
GRANT SELECT ON TABLE cortex.connection_test_rights TO cortex_reader;


--
-- Name: TABLE connection_test_steps; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT SELECT,INSERT ON TABLE cortex.connection_test_steps TO cortex_service;
GRANT SELECT ON TABLE cortex.connection_test_steps TO cortex_agent;
GRANT SELECT ON TABLE cortex.connection_test_steps TO cortex_reader;


--
-- Name: TABLE connection_tests; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT SELECT,INSERT ON TABLE cortex.connection_tests TO cortex_service;
GRANT SELECT ON TABLE cortex.connection_tests TO cortex_agent;
GRANT SELECT ON TABLE cortex.connection_tests TO cortex_reader;


--
-- Name: TABLE constraint_columns; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.constraint_columns TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.constraint_columns TO cortex_agent;
GRANT SELECT ON TABLE cortex.constraint_columns TO cortex_reader;


--
-- Name: TABLE constraints; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.constraints TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.constraints TO cortex_agent;
GRANT SELECT ON TABLE cortex.constraints TO cortex_reader;


--
-- Name: TABLE dependencies; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.dependencies TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.dependencies TO cortex_agent;
GRANT SELECT ON TABLE cortex.dependencies TO cortex_reader;


--
-- Name: TABLE designs; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.designs TO cortex_service;
GRANT SELECT ON TABLE cortex.designs TO cortex_agent;
GRANT SELECT ON TABLE cortex.designs TO cortex_reader;


--
-- Name: TABLE engine_flavors; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT SELECT ON TABLE cortex.engine_flavors TO cortex_service;
GRANT SELECT ON TABLE cortex.engine_flavors TO cortex_agent;
GRANT SELECT ON TABLE cortex.engine_flavors TO cortex_reader;


--
-- Name: TABLE engine_versions; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT SELECT ON TABLE cortex.engine_versions TO cortex_service;
GRANT SELECT ON TABLE cortex.engine_versions TO cortex_agent;
GRANT SELECT ON TABLE cortex.engine_versions TO cortex_reader;


--
-- Name: TABLE engines; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT SELECT ON TABLE cortex.engines TO cortex_service;
GRANT SELECT ON TABLE cortex.engines TO cortex_agent;
GRANT SELECT ON TABLE cortex.engines TO cortex_reader;


--
-- Name: TABLE index_activity; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT SELECT,INSERT ON TABLE cortex.index_activity TO cortex_service;
GRANT SELECT ON TABLE cortex.index_activity TO cortex_agent;
GRANT SELECT ON TABLE cortex.index_activity TO cortex_reader;


--
-- Name: TABLE index_parts; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.index_parts TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.index_parts TO cortex_agent;
GRANT SELECT ON TABLE cortex.index_parts TO cortex_reader;


--
-- Name: TABLE indexes; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.indexes TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.indexes TO cortex_agent;
GRANT SELECT ON TABLE cortex.indexes TO cortex_reader;


--
-- Name: TABLE instance_settings; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.instance_settings TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.instance_settings TO cortex_agent;
GRANT SELECT ON TABLE cortex.instance_settings TO cortex_reader;


--
-- Name: TABLE live_change_statements; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT SELECT,INSERT ON TABLE cortex.live_change_statements TO cortex_service;
GRANT SELECT ON TABLE cortex.live_change_statements TO cortex_agent;
GRANT SELECT ON TABLE cortex.live_change_statements TO cortex_reader;


--
-- Name: TABLE live_changes; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT SELECT,INSERT ON TABLE cortex.live_changes TO cortex_service;
GRANT SELECT ON TABLE cortex.live_changes TO cortex_agent;
GRANT SELECT ON TABLE cortex.live_changes TO cortex_reader;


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

GRANT SELECT,INSERT ON TABLE cortex.locked_versions TO cortex_service;
GRANT SELECT ON TABLE cortex.locked_versions TO cortex_agent;
GRANT SELECT ON TABLE cortex.locked_versions TO cortex_reader;


--
-- Name: TABLE namespaces; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.namespaces TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.namespaces TO cortex_agent;
GRANT SELECT ON TABLE cortex.namespaces TO cortex_reader;


--
-- Name: TABLE object_activity; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT SELECT,INSERT ON TABLE cortex.object_activity TO cortex_service;
GRANT SELECT ON TABLE cortex.object_activity TO cortex_agent;
GRANT SELECT ON TABLE cortex.object_activity TO cortex_reader;


--
-- Name: TABLE object_kinds; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT SELECT ON TABLE cortex.object_kinds TO cortex_service;
GRANT SELECT ON TABLE cortex.object_kinds TO cortex_agent;
GRANT SELECT ON TABLE cortex.object_kinds TO cortex_reader;


--
-- Name: TABLE object_sizes; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT SELECT,INSERT ON TABLE cortex.object_sizes TO cortex_service;
GRANT SELECT ON TABLE cortex.object_sizes TO cortex_agent;
GRANT SELECT ON TABLE cortex.object_sizes TO cortex_reader;


--
-- Name: TABLE objects; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.objects TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.objects TO cortex_agent;
GRANT SELECT ON TABLE cortex.objects TO cortex_reader;


--
-- Name: TABLE operations; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT SELECT,INSERT ON TABLE cortex.operations TO cortex_service;
GRANT SELECT,INSERT ON TABLE cortex.operations TO cortex_agent;
GRANT SELECT ON TABLE cortex.operations TO cortex_reader;


--
-- Name: TABLE plugin_tables; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT SELECT ON TABLE cortex.plugin_tables TO cortex_service;
GRANT SELECT ON TABLE cortex.plugin_tables TO cortex_agent;
GRANT SELECT ON TABLE cortex.plugin_tables TO cortex_reader;


--
-- Name: TABLE plugins; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT SELECT ON TABLE cortex.plugins TO cortex_service;
GRANT SELECT ON TABLE cortex.plugins TO cortex_agent;
GRANT SELECT ON TABLE cortex.plugins TO cortex_reader;


--
-- Name: TABLE read_scope_kinds; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT SELECT,INSERT ON TABLE cortex.read_scope_kinds TO cortex_service;
GRANT SELECT ON TABLE cortex.read_scope_kinds TO cortex_agent;
GRANT SELECT ON TABLE cortex.read_scope_kinds TO cortex_reader;


--
-- Name: TABLE read_scope_objects; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT SELECT,INSERT ON TABLE cortex.read_scope_objects TO cortex_service;
GRANT SELECT ON TABLE cortex.read_scope_objects TO cortex_agent;
GRANT SELECT ON TABLE cortex.read_scope_objects TO cortex_reader;


--
-- Name: TABLE read_scopes; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT SELECT,INSERT ON TABLE cortex.read_scopes TO cortex_service;
GRANT SELECT ON TABLE cortex.read_scopes TO cortex_agent;
GRANT SELECT ON TABLE cortex.read_scopes TO cortex_reader;


--
-- Name: TABLE row_changes; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT SELECT ON TABLE cortex.row_changes TO cortex_service;
GRANT SELECT ON TABLE cortex.row_changes TO cortex_agent;
GRANT SELECT ON TABLE cortex.row_changes TO cortex_reader;


--
-- Name: TABLE schema_migrations; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT SELECT ON TABLE cortex.schema_migrations TO cortex_service;
GRANT SELECT ON TABLE cortex.schema_migrations TO cortex_agent;
GRANT SELECT ON TABLE cortex.schema_migrations TO cortex_reader;


--
-- Name: TABLE source_read_counts; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT SELECT,INSERT ON TABLE cortex.source_read_counts TO cortex_service;
GRANT SELECT ON TABLE cortex.source_read_counts TO cortex_agent;
GRANT SELECT ON TABLE cortex.source_read_counts TO cortex_reader;


--
-- Name: TABLE source_read_statements; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT SELECT,INSERT ON TABLE cortex.source_read_statements TO cortex_service;
GRANT SELECT ON TABLE cortex.source_read_statements TO cortex_agent;
GRANT SELECT ON TABLE cortex.source_read_statements TO cortex_reader;


--
-- Name: COLUMN source_read_statements.outcome; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT UPDATE(outcome) ON TABLE cortex.source_read_statements TO cortex_service;


--
-- Name: COLUMN source_read_statements.rows_returned; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT UPDATE(rows_returned) ON TABLE cortex.source_read_statements TO cortex_service;


--
-- Name: COLUMN source_read_statements.errno; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT UPDATE(errno) ON TABLE cortex.source_read_statements TO cortex_service;


--
-- Name: COLUMN source_read_statements.sqlstate; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT UPDATE(sqlstate) ON TABLE cortex.source_read_statements TO cortex_service;


--
-- Name: COLUMN source_read_statements.message; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT UPDATE(message) ON TABLE cortex.source_read_statements TO cortex_service;


--
-- Name: COLUMN source_read_statements.answered_at; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT UPDATE(answered_at) ON TABLE cortex.source_read_statements TO cortex_service;


--
-- Name: TABLE source_read_steps; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT SELECT,INSERT ON TABLE cortex.source_read_steps TO cortex_service;
GRANT SELECT ON TABLE cortex.source_read_steps TO cortex_agent;
GRANT SELECT ON TABLE cortex.source_read_steps TO cortex_reader;


--
-- Name: COLUMN source_read_steps.state; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT UPDATE(state) ON TABLE cortex.source_read_steps TO cortex_service;


--
-- Name: COLUMN source_read_steps.why; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT UPDATE(why) ON TABLE cortex.source_read_steps TO cortex_service;


--
-- Name: COLUMN source_read_steps.statements; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT UPDATE(statements) ON TABLE cortex.source_read_steps TO cortex_service;


--
-- Name: COLUMN source_read_steps.last_statement; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT UPDATE(last_statement) ON TABLE cortex.source_read_steps TO cortex_service;


--
-- Name: COLUMN source_read_steps.ended_at; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT UPDATE(ended_at) ON TABLE cortex.source_read_steps TO cortex_service;


--
-- Name: TABLE source_reads; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT SELECT,INSERT ON TABLE cortex.source_reads TO cortex_service;
GRANT SELECT ON TABLE cortex.source_reads TO cortex_agent;
GRANT SELECT ON TABLE cortex.source_reads TO cortex_reader;


--
-- Name: COLUMN source_reads.turn; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT UPDATE(turn) ON TABLE cortex.source_reads TO cortex_service;


--
-- Name: COLUMN source_reads.ended_at; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT UPDATE(ended_at) ON TABLE cortex.source_reads TO cortex_service;


--
-- Name: COLUMN source_reads.outcome; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT UPDATE(outcome) ON TABLE cortex.source_reads TO cortex_service;


--
-- Name: COLUMN source_reads.source_version; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT UPDATE(source_version) ON TABLE cortex.source_reads TO cortex_service;


--
-- Name: COLUMN source_reads.flavor; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT UPDATE(flavor) ON TABLE cortex.source_reads TO cortex_service;


--
-- Name: COLUMN source_reads.source_identity; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT UPDATE(source_identity) ON TABLE cortex.source_reads TO cortex_service;


--
-- Name: COLUMN source_reads.objects; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT UPDATE(objects) ON TABLE cortex.source_reads TO cortex_service;


--
-- Name: COLUMN source_reads.statements; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT UPDATE(statements) ON TABLE cortex.source_reads TO cortex_service;


--
-- Name: COLUMN source_reads.error; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT UPDATE(error) ON TABLE cortex.source_reads TO cortex_service;


--
-- Name: TABLE statement_digests; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT SELECT,INSERT ON TABLE cortex.statement_digests TO cortex_service;
GRANT SELECT ON TABLE cortex.statement_digests TO cortex_agent;
GRANT SELECT ON TABLE cortex.statement_digests TO cortex_reader;


--
-- Name: TABLE turns; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT SELECT,INSERT,UPDATE ON TABLE cortex.turns TO cortex_service;
GRANT SELECT,INSERT,UPDATE ON TABLE cortex.turns TO cortex_agent;
GRANT SELECT ON TABLE cortex.turns TO cortex_reader;


--
-- Name: TABLE workspace_connections; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT SELECT ON TABLE cortex.workspace_connections TO cortex_service;
GRANT SELECT ON TABLE cortex.workspace_connections TO cortex_agent;
GRANT SELECT ON TABLE cortex.workspace_connections TO cortex_reader;


--
-- Name: TABLE workspace_design_connections; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT SELECT,INSERT ON TABLE cortex.workspace_design_connections TO cortex_service;
GRANT SELECT ON TABLE cortex.workspace_design_connections TO cortex_agent;
GRANT SELECT ON TABLE cortex.workspace_design_connections TO cortex_reader;


--
-- Name: COLUMN workspace_design_connections.connection; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT UPDATE(connection) ON TABLE cortex.workspace_design_connections TO cortex_service;


--
-- Name: COLUMN workspace_design_connections.scope; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT UPDATE(scope) ON TABLE cortex.workspace_design_connections TO cortex_service;


--
-- Name: COLUMN workspace_design_connections.updated_at; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT UPDATE(updated_at) ON TABLE cortex.workspace_design_connections TO cortex_service;


--
-- PostgreSQL database dump complete
--


