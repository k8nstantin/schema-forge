--
-- Name: log_row(); Type: FUNCTION; Schema: cortex; Owner: cortex_owner
--

CREATE FUNCTION cortex.log_row() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'cortex'
    AS $$
DECLARE
  op   uuid := nullif(current_setting('schema_forge.operation', true), '')::uuid;
  old_row jsonb := CASE WHEN TG_OP <> 'INSERT' THEN to_jsonb(OLD) END;
  new_row jsonb := CASE WHEN TG_OP <> 'DELETE' THEN to_jsonb(NEW) END;
BEGIN
  IF TG_OP = 'DELETE' AND NOT EXISTS (SELECT 1 FROM cortex.designs WHERE id = (old_row ->> 'design')::uuid) THEN
    RETURN NULL;   -- its design is being deleted: the design's whole log goes with it
  END IF;
  IF op IS NULL THEN
    RAISE EXCEPTION 'a change to %.% outside an operation: set schema_forge.operation first', TG_TABLE_SCHEMA, TG_TABLE_NAME
      USING ERRCODE = 'insufficient_privilege';
  END IF;
  IF TG_OP = 'UPDATE' AND old_row = new_row THEN
    RETURN NULL;
  END IF;
  INSERT INTO cortex.row_changes (design, operation, tab, row_id, action, before, after)
  VALUES ((coalesce(new_row, old_row) ->> 'design')::uuid, op, TG_TABLE_SCHEMA || '.' || TG_TABLE_NAME,
          (coalesce(new_row, old_row) ->> 'id')::uuid, lower(TG_OP), old_row, new_row);
  RETURN NULL;
END $$;


ALTER FUNCTION cortex.log_row() OWNER TO cortex_owner;

--
-- Name: FUNCTION log_row(); Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON FUNCTION cortex.log_row() IS 'writes every change of a model or plugin row to cortex.row_changes under the session''s operation; refuses a change made outside one';

--
-- Name: FUNCTION log_row(); Type: ACL; Schema: cortex; Owner: cortex_owner
--

REVOKE ALL ON FUNCTION cortex.log_row() FROM PUBLIC;
GRANT ALL ON FUNCTION cortex.log_row() TO insight_owner;
GRANT ALL ON FUNCTION cortex.log_row() TO knowledge_owner;
GRANT ALL ON FUNCTION cortex.log_row() TO ui_owner;
GRANT ALL ON FUNCTION cortex.log_row() TO engine_mysql_owner;

