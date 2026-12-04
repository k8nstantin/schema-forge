SET ROLE sonar_owner;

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

COMMENT ON FUNCTION sonar.open_capture(capture uuid) IS 'makes a capture''s own tables, a partition of each table of Sonar kept a capture to a table (sonar.capture_partitioned), each named for the capture (<table>_<its id, hex>); the one way a table is made outside the source''s files; a second call finds them made; returns its rows'' table''s name';

REVOKE ALL ON FUNCTION sonar.open_capture(capture uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sonar.open_capture(capture uuid) TO sonar_service;

RESET ROLE;
