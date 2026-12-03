--
-- Name: attach_history(text, text[]); Type: FUNCTION; Schema: cortex; Owner: cortex_owner
--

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


ALTER FUNCTION cortex.attach_history(ns text, tabs text[]) OWNER TO cortex_owner;

--
-- Name: FUNCTION attach_history(ns text, tabs text[]); Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON FUNCTION cortex.attach_history(ns text, tabs text[]) IS 'puts cortex.log_row on every table named, so every change of their rows is logged';

--
-- Name: FUNCTION attach_history(ns text, tabs text[]); Type: ACL; Schema: cortex; Owner: cortex_owner
--

REVOKE ALL ON FUNCTION cortex.attach_history(ns text, tabs text[]) FROM PUBLIC;
GRANT ALL ON FUNCTION cortex.attach_history(ns text, tabs text[]) TO insight_owner;
GRANT ALL ON FUNCTION cortex.attach_history(ns text, tabs text[]) TO knowledge_owner;
GRANT ALL ON FUNCTION cortex.attach_history(ns text, tabs text[]) TO ui_owner;
GRANT ALL ON FUNCTION cortex.attach_history(ns text, tabs text[]) TO engine_mysql_owner;

