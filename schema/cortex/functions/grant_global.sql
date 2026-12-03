SET ROLE cortex_owner;

CREATE FUNCTION cortex.grant_global(ns text, t text) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'cortex'
    AS $$
DECLARE
  o cortex.plugins;
BEGIN
  FOR o IN SELECT * FROM cortex.plugins WHERE kind <> 'core' AND namespace <> ns ORDER BY kind = 'engine', id LOOP
    EXECUTE format('REVOKE SELECT, REFERENCES ON %I.%I FROM %I, %I', ns, t, o.owner, o.account);
    EXECUTE format('REVOKE USAGE ON SCHEMA %I FROM %I, %I', ns, o.owner, o.account);
  END LOOP;
  FOR o IN SELECT * FROM cortex.plugins WHERE kind <> 'core' AND namespace <> ns ORDER BY kind = 'engine', id LOOP
    EXECUTE format('GRANT USAGE ON SCHEMA %I TO %I, %I', ns, o.owner, o.account);
    EXECUTE format('GRANT REFERENCES ON %I.%I TO %I', ns, t, o.owner);
    EXECUTE format('GRANT SELECT ON %I.%I TO %I', ns, t, o.account);
  END LOOP;
END $$;

COMMENT ON FUNCTION cortex.grant_global(ns text, t text) IS 'gives one global table to every plugin but its own (REFERENCES to its owner, SELECT to its service account) in one order, features then engines by id, as cortex_owner, taking back what it gave before so the grants read the same on every path';

REVOKE ALL ON FUNCTION cortex.grant_global(ns text, t text) FROM PUBLIC;

RESET ROLE;
