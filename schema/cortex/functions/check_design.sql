SET ROLE cortex_owner;

CREATE FUNCTION cortex.check_design() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'cortex'
    AS $$
BEGIN
  IF EXISTS (SELECT 1 FROM cortex.engine_flavors f WHERE f.engine = NEW.engine AND f.flavor = NEW.flavor
              AND coalesce(f.refuses -> 'versions', '[]') ? NEW.engine_version) THEN
    RAISE EXCEPTION '% does not run % %', (SELECT name FROM cortex.engine_flavors WHERE engine = NEW.engine AND flavor = NEW.flavor), NEW.engine, NEW.engine_version
      USING ERRCODE = 'check_violation';
  END IF;
  RETURN NULL;
END $$;

COMMENT ON FUNCTION cortex.check_design() IS 'refuses a design of a version its flavor does not run';

REVOKE ALL ON FUNCTION cortex.check_design() FROM PUBLIC;

RESET ROLE;
