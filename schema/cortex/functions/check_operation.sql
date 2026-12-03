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
-- Name: FUNCTION check_operation(); Type: ACL; Schema: cortex; Owner: cortex_owner
--

REVOKE ALL ON FUNCTION cortex.check_operation() FROM PUBLIC;

