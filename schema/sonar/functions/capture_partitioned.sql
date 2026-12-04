SET ROLE sonar_owner;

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

COMMENT ON FUNCTION sonar.capture_partitioned() IS 'Sonar''s tables kept a capture to a table: every one declared PARTITION BY LIST (capture), read from the catalog, so open_capture and drop_capture name none';

REVOKE ALL ON FUNCTION sonar.capture_partitioned() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sonar.capture_partitioned() TO sonar_service;

RESET ROLE;
