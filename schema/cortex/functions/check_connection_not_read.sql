--
-- Name: check_connection_not_read(); Type: FUNCTION; Schema: cortex; Owner: cortex_owner
--

CREATE FUNCTION cortex.check_connection_not_read() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'cortex'
    AS $$
DECLARE
  r uuid := (SELECT id FROM cortex.source_reads WHERE connection = OLD.id AND outcome = 'running' LIMIT 1);
BEGIN
  IF r IS NOT NULL THEN
    RAISE EXCEPTION 'connection % is being read (source read %): remove it once the read ends', OLD.name, r USING ERRCODE = 'object_in_use';
  END IF;
  RETURN OLD;
END $$;


ALTER FUNCTION cortex.check_connection_not_read() OWNER TO cortex_owner;

--
-- Name: FUNCTION check_connection_not_read(); Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON FUNCTION cortex.check_connection_not_read() IS 'refuses to remove a connection while a read of it runs, naming the read: runs as the cortex''s owner, since the engine''s account that removes a connection may not read the reads';

--
-- Name: FUNCTION check_connection_not_read(); Type: ACL; Schema: cortex; Owner: cortex_owner
--

REVOKE ALL ON FUNCTION cortex.check_connection_not_read() FROM PUBLIC;

