SET ROLE sonar_owner;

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

COMMENT ON FUNCTION sonar.analyze_capture(capture uuid) IS 'gathers the planner''s statistics of a capture''s own tables (sonar.capture_partitioned), once its rows are landed and before they are populated, as their owner: Sonar''s account may not analyze a table it does not own';

REVOKE ALL ON FUNCTION sonar.analyze_capture(capture uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sonar.analyze_capture(capture uuid) TO sonar_service;

RESET ROLE;
