-- Every object of an installed schema_forge, one row each: (kind, name, detail), the detail being everything about it
-- that the repository decides. The installed store is compared with the repository object by object (decision
-- schema-dump): schema/dump/schema_forge_inventory.tsv is this query run on the store CI builds from the repository
-- (tools/local/installed_schema_lock.py --write), and tools/local/store_drift_check.py and the app (schema-forge,
-- crates/store store_drift.rs) run it on a live store and compare row by row. Read only; any account that signs in
-- to schema_forge may run it (the catalogs, and the cortex's declaration tables, which every account reads).
-- Privileges are listed in name order (a fresh store and an upgraded one grant in a different order, with the same
-- rights); a function's body is its SHA-256; times of install are left out.
WITH ns AS (
  SELECT oid, nspname FROM pg_namespace
   WHERE nspname NOT IN ('pg_catalog', 'information_schema') AND nspname !~ '^pg_'
), made AS (
  SELECT rolname FROM pg_roles
   WHERE rolname IN ('cortex_owner', 'cortex_service', 'cortex_agent', 'cortex_reader')
      OR rolname IN (SELECT owner FROM cortex.plugins UNION SELECT account FROM cortex.plugins)
), inv(kind, name, detail) AS (
  -- the database itself: its owner, who may reach it, its settings
  SELECT 'database', d.datname::text,
         concat_ws(' | ', 'owner ' || d.datdba::regrole::text, 'encoding ' || pg_encoding_to_char(d.encoding),
                   'acl ' || coalesce((SELECT string_agg(a::text, ',' ORDER BY a::text COLLATE "C") FROM unnest(d.datacl) a), '-'),
                   'settings ' || coalesce((SELECT string_agg(c, ',' ORDER BY c COLLATE "C") FROM pg_db_role_setting s, unnest(s.setconfig) c WHERE s.setdatabase = d.oid AND s.setrole = 0), '-'))
    FROM pg_database d WHERE d.datname = current_database()
  UNION ALL
  -- the server's default databases, closed to PUBLIC by the installer (their owners differ from server to server, so
  -- only PUBLIC's right to connect is compared)
  SELECT 'database-access', d.datname::text, 'public may connect ' || has_database_privilege('public', d.oid, 'CONNECT')
    FROM pg_database d WHERE d.datname IN ('postgres', 'template1')
  UNION ALL
  -- every role an install makes: what it may do, and whose member it is
  SELECT 'role', r.rolname::text,
         concat_ws(' | ', 'login ' || r.rolcanlogin, 'super ' || r.rolsuper, 'inherit ' || r.rolinherit, 'createrole ' || r.rolcreaterole,
                   'createdb ' || r.rolcreatedb, 'replication ' || r.rolreplication, 'bypassrls ' || r.rolbypassrls, 'connlimit ' || r.rolconnlimit,
                   'member of ' || coalesce((SELECT string_agg(g.rolname, ',' ORDER BY g.rolname COLLATE "C") FROM pg_auth_members m JOIN pg_roles g ON g.oid = m.roleid WHERE m.member = r.oid), '-'),
                   'settings ' || coalesce((SELECT string_agg(c, ',' ORDER BY c COLLATE "C") FROM pg_db_role_setting s, unnest(s.setconfig) c WHERE s.setrole = r.oid), '-'))
    FROM pg_roles r WHERE r.rolname IN (SELECT rolname FROM made)
  UNION ALL
  SELECT 'schema', n.nspname::text,
         concat_ws(' | ', 'owner ' || n.nspowner::regrole::text,
                   'acl ' || coalesce((SELECT string_agg(a::text, ',' ORDER BY a::text COLLATE "C") FROM unnest(n.nspacl) a), '-'),
                   'comment ' || coalesce(obj_description(n.oid, 'pg_namespace'), '-'))
    FROM pg_namespace n JOIN ns USING (oid)
  UNION ALL
  SELECT 'extension', e.extname::text, 'version ' || e.extversion || ' | schema ' || e.extnamespace::regnamespace::text
    FROM pg_extension e
  UNION ALL
  -- tables, views, sequences: owner, row-level security, privileges, options, comment
  SELECT CASE c.relkind WHEN 'r' THEN 'table' WHEN 'p' THEN 'table' WHEN 'v' THEN 'view' WHEN 'm' THEN 'materialized-view'
                        WHEN 'S' THEN 'sequence' WHEN 'f' THEN 'foreign-table' END,
         ns.nspname || '.' || c.relname,
         concat_ws(' | ', 'owner ' || c.relowner::regrole::text, 'rls ' || c.relrowsecurity, 'force rls ' || c.relforcerowsecurity,
                   'persistence ' || c.relpersistence::text, 'partitioned ' || (c.relkind = 'p'),
                   'options ' || coalesce(array_to_string(c.reloptions, ','), '-'),
                   'acl ' || coalesce((SELECT string_agg(a::text, ',' ORDER BY a::text COLLATE "C") FROM unnest(c.relacl) a), '-'),
                   'definition ' || CASE WHEN c.relkind IN ('v', 'm') THEN encode(sha256(convert_to(pg_get_viewdef(c.oid), 'UTF8')), 'hex') ELSE '-' END,
                   'comment ' || coalesce(obj_description(c.oid, 'pg_class'), '-'))
    FROM pg_class c JOIN ns ON ns.oid = c.relnamespace WHERE c.relkind IN ('r', 'p', 'v', 'm', 'S', 'f')
  UNION ALL
  -- every column: its type, null or not, default, identity, generation, collation, its own privileges, comment
  SELECT 'column', ns.nspname || '.' || c.relname || '.' || a.attname,
         concat_ws(' | ', 'position ' || a.attnum, 'type ' || format_type(a.atttypid, a.atttypmod), 'not null ' || a.attnotnull,
                   'default ' || coalesce(pg_get_expr(ad.adbin, ad.adrelid), '-'), 'identity ' || coalesce(nullif(a.attidentity::text, ''), '-'),
                   'generated ' || coalesce(nullif(a.attgenerated::text, ''), '-'),
                   'collation ' || CASE WHEN a.attcollation <> 0 AND a.attcollation <> t.typcollation THEN a.attcollation::regcollation::text ELSE '-' END,
                   'acl ' || coalesce((SELECT string_agg(x::text, ',' ORDER BY x::text COLLATE "C") FROM unnest(a.attacl) x), '-'),
                   'comment ' || coalesce(col_description(c.oid, a.attnum), '-'))
    FROM pg_attribute a JOIN pg_class c ON c.oid = a.attrelid JOIN ns ON ns.oid = c.relnamespace JOIN pg_type t ON t.oid = a.atttypid
    LEFT JOIN pg_attrdef ad ON ad.adrelid = a.attrelid AND ad.adnum = a.attnum
   WHERE c.relkind IN ('r', 'p', 'v', 'm', 'f') AND a.attnum > 0 AND NOT a.attisdropped
  UNION ALL
  -- constraints: primary keys, unique, foreign keys, checks, exclusions, not-null constraints, as PostgreSQL states them
  SELECT 'constraint', ns.nspname || '.' || coalesce(cl.relname, ty.typname) || '.' || co.conname,
         concat_ws(' | ', 'type ' || co.contype::text, 'definition ' || pg_get_constraintdef(co.oid), 'deferrable ' || co.condeferrable,
                   'deferred ' || co.condeferred, 'validated ' || co.convalidated, 'comment ' || coalesce(obj_description(co.oid, 'pg_constraint'), '-'))
    FROM pg_constraint co JOIN ns ON ns.oid = co.connamespace
    LEFT JOIN pg_class cl ON cl.oid = co.conrelid LEFT JOIN pg_type ty ON ty.oid = co.contypid
  UNION ALL
  SELECT 'index', ns.nspname || '.' || c.relname,
         concat_ws(' | ', 'definition ' || pg_get_indexdef(i.indexrelid), 'valid ' || i.indisvalid,
                   'comment ' || coalesce(obj_description(c.oid, 'pg_class'), '-'))
    FROM pg_index i JOIN pg_class c ON c.oid = i.indexrelid JOIN ns ON ns.oid = c.relnamespace
  UNION ALL
  -- functions and procedures: their whole definition (body, security, search_path, volatility) as its SHA-256, owner,
  -- who may run them, comment
  SELECT 'function', ns.nspname || '.' || p.proname || '(' || pg_get_function_identity_arguments(p.oid) || ')',
         concat_ws(' | ', 'owner ' || p.proowner::regrole::text,
                   'acl ' || coalesce((SELECT string_agg(a::text, ',' ORDER BY a::text COLLATE "C") FROM unnest(p.proacl) a), '-'),
                   'definition ' || encode(sha256(convert_to(pg_get_functiondef(p.oid), 'UTF8')), 'hex'),
                   'comment ' || coalesce(obj_description(p.oid, 'pg_proc'), '-'))
    FROM pg_proc p JOIN ns ON ns.oid = p.pronamespace
   WHERE p.prokind IN ('f', 'p', 'w') AND NOT EXISTS (SELECT 1 FROM pg_depend d WHERE d.objid = p.oid AND d.deptype = 'e')
  UNION ALL
  SELECT 'trigger', ns.nspname || '.' || c.relname || '.' || tg.tgname,
         concat_ws(' | ', 'definition ' || pg_get_triggerdef(tg.oid), 'enabled ' || tg.tgenabled::text,
                   'comment ' || coalesce(obj_description(tg.oid, 'pg_trigger'), '-'))
    FROM pg_trigger tg JOIN pg_class c ON c.oid = tg.tgrelid JOIN ns ON ns.oid = c.relnamespace WHERE NOT tg.tgisinternal
  UNION ALL
  -- row-level policies: the fence
  SELECT 'policy', ns.nspname || '.' || c.relname || '.' || po.polname,
         concat_ws(' | ', 'command ' || po.polcmd::text, 'permissive ' || po.polpermissive,
                   'to ' || coalesce((SELECT string_agg(n, ',' ORDER BY n COLLATE "C") FROM (SELECT CASE WHEN r = 0 THEN 'public' ELSE r::regrole::text END AS n FROM unnest(po.polroles) r) x), '-'),
                   'using ' || coalesce(pg_get_expr(po.polqual, po.polrelid), '-'),
                   'with check ' || coalesce(pg_get_expr(po.polwithcheck, po.polrelid), '-'))
    FROM pg_policy po JOIN pg_class c ON c.oid = po.polrelid JOIN ns ON ns.oid = c.relnamespace
  UNION ALL
  -- types of their own: enums, domains, composites, ranges
  SELECT 'type', ns.nspname || '.' || t.typname,
         concat_ws(' | ', 'kind ' || t.typtype::text, 'owner ' || t.typowner::regrole::text,
                   'labels ' || coalesce((SELECT string_agg(e.enumlabel, ',' ORDER BY e.enumsortorder) FROM pg_enum e WHERE e.enumtypid = t.oid), '-'),
                   'base ' || CASE WHEN t.typtype = 'd' THEN format_type(t.typbasetype, t.typtypmod) ELSE '-' END,
                   'acl ' || coalesce((SELECT string_agg(a::text, ',' ORDER BY a::text COLLATE "C") FROM unnest(t.typacl) a), '-'))
    FROM pg_type t JOIN ns ON ns.oid = t.typnamespace
   WHERE t.typtype IN ('e', 'd', 'r') OR (t.typtype = 'c' AND (SELECT relkind FROM pg_class WHERE oid = t.typrelid) = 'c')
  UNION ALL
  -- privileges granted ahead, for objects not made yet
  SELECT 'default-privilege', coalesce(da.defaclnamespace::regnamespace::text, '-') || '.' || da.defaclrole::regrole::text || '.' || da.defaclobjtype::text,
         'acl ' || coalesce((SELECT string_agg(a::text, ',' ORDER BY a::text COLLATE "C") FROM unnest(da.defaclacl) a), '-')
    FROM pg_default_acl da
  UNION ALL
  -- the rows the repository itself writes: the plugins and their tables, the engines with their versions, flavors and
  -- kinds, the migrations applied with their checksums (times of install left out)
  SELECT 'row', 'cortex.plugins.' || id, (to_jsonb(t) - 'installed_at')::text FROM cortex.plugins t
  UNION ALL
  SELECT 'row', 'cortex.plugin_tables.' || plugin || '.' || name, to_jsonb(t)::text FROM cortex.plugin_tables t
  UNION ALL
  SELECT 'row', 'cortex.engines.' || id, to_jsonb(t)::text FROM cortex.engines t
  UNION ALL
  SELECT 'row', 'cortex.engine_versions.' || id, to_jsonb(t)::text FROM cortex.engine_versions t
  UNION ALL
  SELECT 'row', 'cortex.engine_flavors.' || id, to_jsonb(t)::text FROM cortex.engine_flavors t
  UNION ALL
  SELECT 'row', 'cortex.object_kinds.' || id, to_jsonb(t)::text FROM cortex.object_kinds t
  UNION ALL
  SELECT 'row', 'cortex.schema_migrations.' || plugin || '.' || version, (to_jsonb(t) - 'applied_at')::text FROM cortex.schema_migrations t
)
SELECT kind, name, regexp_replace(detail, '[\t\n\r]+', ' ', 'g') AS detail FROM inv ORDER BY kind, name
