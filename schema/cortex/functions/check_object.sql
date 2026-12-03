--
-- Name: check_object(); Type: FUNCTION; Schema: cortex; Owner: cortex_owner
--

CREATE FUNCTION cortex.check_object() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'cortex'
    AS $$
DECLARE
  bad record;
BEGIN
  SELECT d.engine_version, d.flavor, k.since, k."until", f.refuses INTO bad
    FROM cortex.designs d
    JOIN cortex.object_kinds k ON k.engine = d.engine AND k.kind = NEW.kind
    JOIN cortex.engine_versions v ON v.engine = d.engine AND v.version = d.engine_version
    JOIN cortex.engine_flavors f ON f.engine = d.engine AND f.flavor = d.flavor
    LEFT JOIN cortex.engine_versions s ON s.engine = d.engine AND s.version = k.since
    LEFT JOIN cortex.engine_versions u ON u.engine = d.engine AND u.version = k."until"
   WHERE d.id = NEW.design
     AND (v.position < s.position OR v.position > u.position OR coalesce(f.refuses -> 'kinds', '[]') ? NEW.kind);
  IF FOUND THEN
    IF bad.refuses -> 'kinds' ? NEW.kind THEN
      RAISE EXCEPTION '% refuses a % (%)', bad.flavor, NEW.kind, NEW.name USING ERRCODE = 'check_violation';
    END IF;
    RAISE EXCEPTION '% % has no % (from %, until %): %', NEW.engine, bad.engine_version, NEW.kind, coalesce(bad.since, 'the first'), coalesce(bad."until", 'the last'), NEW.name
      USING ERRCODE = 'check_violation';
  END IF;
  RETURN NULL;
END $$;


ALTER FUNCTION cortex.check_object() OWNER TO cortex_owner;

--
-- Name: FUNCTION check_object(); Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON FUNCTION cortex.check_object() IS 'refuses an object of a kind its design''s version lacks or its design''s flavor refuses';

--
-- Name: FUNCTION check_object(); Type: ACL; Schema: cortex; Owner: cortex_owner
--

REVOKE ALL ON FUNCTION cortex.check_object() FROM PUBLIC;

