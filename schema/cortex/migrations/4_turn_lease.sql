-- The cortex's version 4: the turn lease (decision turn-lease). An open turn holds its design only while its holder is
-- alive: it carries lease_until, set when it opens and pushed forward by its holder, by the database's clock. A turn
-- whose lease has passed is stale, and the next opener ends it (crates/core: rejected with no operation, committed and
-- undone with operations). And the database refuses an operation on a turn that is not open, so a holder whose turn
-- was ended, or an operation still running when it was, can never land rows in it: until now cortex.operations only
-- checked that its turn existed.

ALTER TABLE cortex.turns ADD COLUMN lease_until TIMESTAMPTZ;
COMMENT ON COLUMN cortex.turns.lease_until IS 'while open, until when its holder holds it: set when it opens and pushed forward by its holder, by the database''s clock; past it the turn is stale and the next opener ends it (decision turn-lease)';
-- the turns open now are given a lease from now, so none of them is stale the moment the column appears
UPDATE cortex.turns SET lease_until = now() + interval '30 seconds' WHERE state = 'open';
ALTER TABLE cortex.turns ALTER COLUMN lease_until SET DEFAULT now() + interval '30 seconds';
ALTER TABLE cortex.turns ADD CONSTRAINT turns_open_has_lease CHECK (state <> 'open' OR lease_until IS NOT NULL);

CREATE FUNCTION cortex.check_operation() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, cortex AS $$
DECLARE
  st text := (SELECT state FROM cortex.turns WHERE id = NEW.turn AND design = NEW.design);
BEGIN
  IF st IS DISTINCT FROM 'open' THEN
    RAISE EXCEPTION 'operation: turn % is not open (it is %): its holder opens a new turn', NEW.turn, coalesce(st, 'missing')
      USING ERRCODE = 'object_not_in_prerequisite_state';
  END IF;
  RETURN NEW;
END $$;
COMMENT ON FUNCTION cortex.check_operation() IS 'refuses an operation on a turn that is not open (decision turn-lease): runs as the cortex''s owner, since a plugin''s account may not read the turns';
REVOKE ALL ON FUNCTION cortex.check_operation() FROM PUBLIC;
CREATE TRIGGER check_operation BEFORE INSERT ON cortex.operations FOR EACH ROW EXECUTE FUNCTION cortex.check_operation();
