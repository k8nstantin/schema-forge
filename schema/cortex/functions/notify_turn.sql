SET ROLE cortex_owner;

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

COMMENT ON FUNCTION cortex.notify_turn() IS 'numbers a turn in its design''s commit order as it commits, and rings schema_forge_turns with the design and the number';

REVOKE ALL ON FUNCTION cortex.notify_turn() FROM PUBLIC;

RESET ROLE;
