--
-- Name: fence(text, text[]); Type: FUNCTION; Schema: cortex; Owner: cortex_owner
--

CREATE FUNCTION cortex.fence(ns text, tabs text[]) RETURNS void
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog', 'cortex'
    AS $$
DECLARE
  t   text;
  key text;
BEGIN
  FOREACH t IN ARRAY tabs LOOP
    key := CASE WHEN ns = 'cortex' AND t = 'designs' THEN 'id' ELSE 'design' END;
    EXECUTE format('ALTER TABLE %I.%I ENABLE ROW LEVEL SECURITY', ns, t);
    EXECUTE format('DROP POLICY IF EXISTS everyone ON %I.%I', ns, t);
    -- cortex_owner among them for cortex.undo, the one generic writer every engine's rows share, called by the app and the agent
    EXECUTE format('CREATE POLICY everyone ON %I.%I TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true)', ns, t);
    EXECUTE format('DROP POLICY IF EXISTS own_engine ON %I.%I', ns, t);
    EXECUTE format('CREATE POLICY own_engine ON %I.%I TO PUBLIC USING (%I IN (SELECT cortex.designs_of(current_user))) WITH CHECK (%I IN (SELECT cortex.designs_of(current_user)))', ns, t, key, key);
  END LOOP;
END $$;


ALTER FUNCTION cortex.fence(ns text, tabs text[]) OWNER TO cortex_owner;

--
-- Name: FUNCTION fence(ns text, tabs text[]); Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON FUNCTION cortex.fence(ns text, tabs text[]) IS 'row-level security on every table named: the cortex''s accounts see every design, a plugin''s service account only its engine''s';

--
-- Name: FUNCTION fence(ns text, tabs text[]); Type: ACL; Schema: cortex; Owner: cortex_owner
--

REVOKE ALL ON FUNCTION cortex.fence(ns text, tabs text[]) FROM PUBLIC;
GRANT ALL ON FUNCTION cortex.fence(ns text, tabs text[]) TO insight_owner;
GRANT ALL ON FUNCTION cortex.fence(ns text, tabs text[]) TO knowledge_owner;
GRANT ALL ON FUNCTION cortex.fence(ns text, tabs text[]) TO ui_owner;
GRANT ALL ON FUNCTION cortex.fence(ns text, tabs text[]) TO engine_mysql_owner;

