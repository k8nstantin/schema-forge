--
-- Name: constraint_columns_target_matches(); Type: FUNCTION; Schema: cortex; Owner: cortex_owner
--

CREATE FUNCTION cortex.constraint_columns_target_matches() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'cortex'
    AS $$
DECLARE
  k   uuid;
  one uuid;
  bad record;
BEGIN
  IF TG_TABLE_NAME = 'constraints' THEN
    k := NEW.id;
  ELSE
    k := NEW."constraint";
    one := NEW.id;
  END IF;
  SELECT c.name, cc.position, c.to_object IS NOT NULL AS by_id INTO bad
    FROM cortex.constraints c JOIN cortex.constraint_columns cc ON cc."constraint" = c.id
   WHERE c.id = k AND c.kind = 'foreign' AND (one IS NULL OR cc.id = one)
     AND CASE WHEN c.to_object IS NOT NULL THEN cc.to_column IS NULL OR cc.to_column_name IS NOT NULL
              ELSE cc.to_column_name IS NULL OR cc.to_column IS NOT NULL END
   LIMIT 1;
  IF FOUND THEN
    RAISE EXCEPTION 'foreign key %: its column % must name its target %', coalesce(bad.name, k::text), bad.position,
      CASE WHEN bad.by_id THEN 'by id (to_column), as the key names its table by id' ELSE 'by name (to_column_name), as the key names its table by name' END
      USING ERRCODE = 'check_violation';
  END IF;
  RETURN NULL;
END $$;


ALTER FUNCTION cortex.constraint_columns_target_matches() OWNER TO cortex_owner;

--
-- Name: FUNCTION constraint_columns_target_matches(); Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON FUNCTION cortex.constraint_columns_target_matches() IS 'refuses, at commit, a foreign key''s column that names its target otherwise than its constraint: by id under to_object, by name under to_name, never neither; runs as the cortex''s owner, so a plugin''s account that writes the rows need read nothing more';

--
-- Name: FUNCTION constraint_columns_target_matches(); Type: ACL; Schema: cortex; Owner: cortex_owner
--

REVOKE ALL ON FUNCTION cortex.constraint_columns_target_matches() FROM PUBLIC;

