--
-- Name: check_read_scope_part(); Type: FUNCTION; Schema: cortex; Owner: cortex_owner
--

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


ALTER FUNCTION cortex.check_read_scope_part() OWNER TO cortex_owner;

--
-- Name: FUNCTION check_read_scope_part(); Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON FUNCTION cortex.check_read_scope_part() IS 'refuses, at commit, a kind or an object of a choice that reads everything';

--
-- Name: FUNCTION check_read_scope_part(); Type: ACL; Schema: cortex; Owner: cortex_owner
--

REVOKE ALL ON FUNCTION cortex.check_read_scope_part() FROM PUBLIC;

