SET ROLE cortex_owner;

CREATE FUNCTION cortex.attach_history(ns text, tabs text[]) RETURNS void
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog', 'cortex'
    AS $$
DECLARE
  t text;
BEGIN
  FOREACH t IN ARRAY tabs LOOP
    EXECUTE format('DROP TRIGGER IF EXISTS log_row ON %I.%I', ns, t);
    EXECUTE format('CREATE TRIGGER log_row AFTER INSERT OR UPDATE OR DELETE ON %I.%I FOR EACH ROW EXECUTE FUNCTION cortex.log_row()', ns, t);
  END LOOP;
END $$;

COMMENT ON FUNCTION cortex.attach_history(ns text, tabs text[]) IS 'puts cortex.log_row on every table named, so every change of their rows is logged';

REVOKE ALL ON FUNCTION cortex.attach_history(ns text, tabs text[]) FROM PUBLIC;
GRANT ALL ON FUNCTION cortex.attach_history(ns text, tabs text[]) TO insight_owner;
GRANT ALL ON FUNCTION cortex.attach_history(ns text, tabs text[]) TO knowledge_owner;
GRANT ALL ON FUNCTION cortex.attach_history(ns text, tabs text[]) TO ui_owner;
GRANT ALL ON FUNCTION cortex.attach_history(ns text, tabs text[]) TO engine_mysql_owner;

RESET ROLE;
