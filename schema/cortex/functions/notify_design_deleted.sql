--
-- Name: notify_design_deleted(); Type: FUNCTION; Schema: cortex; Owner: cortex_owner
--

CREATE FUNCTION cortex.notify_design_deleted() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog', 'cortex'
    AS $$
BEGIN
  PERFORM pg_notify('schema_forge_designs', OLD.id::text);
  RETURN NULL;
END $$;


ALTER FUNCTION cortex.notify_design_deleted() OWNER TO cortex_owner;

--
-- Name: FUNCTION notify_design_deleted(); Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON FUNCTION cortex.notify_design_deleted() IS 'rings schema_forge_designs with a design''s id when it is deleted, so every copy of it lets it go';

--
-- Name: FUNCTION notify_design_deleted(); Type: ACL; Schema: cortex; Owner: cortex_owner
--

REVOKE ALL ON FUNCTION cortex.notify_design_deleted() FROM PUBLIC;

