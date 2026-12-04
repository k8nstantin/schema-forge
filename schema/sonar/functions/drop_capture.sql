SET ROLE sonar_owner;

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

COMMENT ON FUNCTION sonar.drop_capture(capture uuid) IS 'drops a capture that has ended whole: its own tables (sonar.capture_partitioned), its populates marked capture deleted (kept, with the schemas they made), then the capture, its items and the settings it ran with going with it by their keys; refuses one still reading (cancel it first); the one way such a table is dropped';

REVOKE ALL ON FUNCTION sonar.drop_capture(capture uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sonar.drop_capture(capture uuid) TO sonar_service;

RESET ROLE;
