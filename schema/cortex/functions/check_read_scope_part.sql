SET ROLE cortex_owner;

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

COMMENT ON FUNCTION cortex.check_read_scope_part() IS 'refuses, at commit, a kind or an object of a choice that reads everything';

REVOKE ALL ON FUNCTION cortex.check_read_scope_part() FROM PUBLIC;

RESET ROLE;
