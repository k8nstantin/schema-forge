-- The cortex's version 3: cortex.undo refuses a turn whose rows a later turn has changed since (the outside review of
-- 2026-11-28). Undoing such a turn would write the row's old image back over the later turn's change and still leave
-- that later turn marked committed. So a turn is undone only while every row it changed is exactly as it left it;
-- otherwise the undo is refused, naming the later turn to undo first (newest first, as restore does). An undo that
-- put a row back as the older turn left it does not stop it. CREATE OR REPLACE keeps the function's owner and its
-- grants; the body is version 1's (functions/undo.sql) plus the check.

CREATE OR REPLACE FUNCTION cortex.undo(turn uuid) RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, cortex AS $$
DECLARE
  op    uuid := nullif(current_setting('schema_forge.operation', true), '')::uuid;
  d     uuid := (SELECT design FROM cortex.turns WHERE id = undo.turn);
  gone  uuid[] := '{}';
  x     record;
  c     record;
  cols  text;
  n     integer := 0;
  current_row jsonb;
  later uuid;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM cortex.turns WHERE id = undo.turn AND state = 'committed') THEN
    RAISE EXCEPTION 'undo: turn % is not a committed turn', undo.turn;
  END IF;
  IF op IS NULL THEN
    RAISE EXCEPTION 'undo: outside an operation: set schema_forge.operation first' USING ERRCODE = 'insufficient_privilege';
  END IF;
  -- every row the turn changed must be as the turn left it (its last image of the row; none when it deleted the row)
  FOR c IN SELECT DISTINCT ON (r.tab, r.row_id) r.tab, r.row_id, r.after
             FROM cortex.row_changes r JOIN cortex.operations o ON o.id = r.operation
            WHERE o.turn = undo.turn ORDER BY r.tab, r.row_id, r.id DESC LOOP
    EXECUTE format('SELECT to_jsonb(t) FROM %s t WHERE id = $1', c.tab) INTO current_row USING c.row_id;
    IF current_row IS DISTINCT FROM c.after THEN
      SELECT o.turn INTO later FROM cortex.row_changes r JOIN cortex.operations o ON o.id = r.operation
       WHERE r.design = d AND r.tab = c.tab AND r.row_id = c.row_id AND o.turn <> undo.turn ORDER BY r.id DESC LIMIT 1;
      RAISE EXCEPTION 'undo: turn % changed a row of % that turn % has changed since: undo turn % first', undo.turn, c.tab, later, later
        USING ERRCODE = 'object_not_in_prerequisite_state';
    END IF;
  END LOOP;
  FOR c IN SELECT r.* FROM cortex.row_changes r JOIN cortex.operations o ON o.id = r.operation
            WHERE o.turn = undo.turn ORDER BY r.id DESC LOOP
    SELECT string_agg(quote_ident(attname), ', ' ORDER BY attnum) INTO cols FROM pg_attribute
     WHERE attrelid = c.tab::regclass AND attnum > 0 AND NOT attisdropped AND attgenerated = '';
    IF c.action = 'insert' THEN
      EXECUTE format('DELETE FROM %s WHERE id = $1', c.tab) USING c.row_id;
    ELSIF c.action = 'delete' THEN
      EXECUTE format('INSERT INTO %s (%s) SELECT %s FROM jsonb_populate_record(NULL::%s, $1)', c.tab, cols, cols, c.tab) USING c.before;
    ELSE
      EXECUTE format('UPDATE %s SET (%s) = (SELECT %s FROM jsonb_populate_record(NULL::%s, $1)) WHERE id = $2', c.tab, cols, cols, c.tab)
        USING c.before, c.row_id;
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
END $$;

COMMENT ON FUNCTION cortex.undo(uuid) IS 'undoes a committed turn, refused while a later turn has changed one of its rows since: the inverse of each of its row changes, newest first, logged under the current operation, which records the turn undone; then marks every turn of the design undone or committed by whether an undo in effect undid it';
