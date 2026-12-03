--
-- Name: triggers; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.triggers (
    id uuid NOT NULL,
    design uuid NOT NULL,
    timing text NOT NULL,
    event text NOT NULL,
    action_order integer NOT NULL,
    body text NOT NULL,
    definer text NOT NULL,
    sql_mode text NOT NULL,
    character_set_client text NOT NULL,
    collation_connection text NOT NULL,
    database_collation text NOT NULL,
    CONSTRAINT triggers_action_order_check CHECK ((action_order >= 1)),
    CONSTRAINT triggers_event_check CHECK ((event = ANY (ARRAY['INSERT'::text, 'UPDATE'::text, 'DELETE'::text]))),
    CONSTRAINT triggers_timing_check CHECK ((timing = ANY (ARRAY['BEFORE'::text, 'AFTER'::text])))
);


ALTER TABLE engine_mysql.triggers OWNER TO engine_mysql_owner;

--
-- Name: TABLE triggers; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.triggers IS 'a trigger: when it fires and its body as the server holds it, with the context it was made in; its table is its cortex object''s parent.';

--
-- Name: COLUMN triggers.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.triggers.id IS 'its cortex object';

--
-- Name: COLUMN triggers.design; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.triggers.design IS 'the design';

--
-- Name: COLUMN triggers.timing; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.triggers.timing IS 'BEFORE or AFTER';

--
-- Name: COLUMN triggers.event; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.triggers.event IS 'the change it fires on';

--
-- Name: COLUMN triggers.action_order; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.triggers.action_order IS 'its order among its table''s triggers of the same timing and event (FOLLOWS, PRECEDES)';

--
-- Name: COLUMN triggers.body; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.triggers.body IS 'its body, exactly as SHOW CREATE TRIGGER writes it';

--
-- Name: COLUMN triggers.definer; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.triggers.definer IS 'DEFINER, as written';

--
-- Name: COLUMN triggers.sql_mode; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.triggers.sql_mode IS 'the SQL mode it was made under';

--
-- Name: COLUMN triggers.character_set_client; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.triggers.character_set_client IS 'the client character set it was made with';

--
-- Name: COLUMN triggers.collation_connection; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.triggers.collation_connection IS 'the connection collation it was made with';

--
-- Name: COLUMN triggers.database_collation; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.triggers.database_collation IS 'its database''s collation when it was made';

--
-- Data for Name: triggers; Type: TABLE DATA; Schema: engine_mysql; Owner: engine_mysql_owner
--

COPY engine_mysql.triggers (id, design, timing, event, action_order, body, definer, sql_mode, character_set_client, collation_connection, database_collation) FROM stdin;
\.

--
-- Name: triggers triggers_design_id_key; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.triggers
    ADD CONSTRAINT triggers_design_id_key UNIQUE (design, id);

--
-- Name: triggers triggers_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.triggers
    ADD CONSTRAINT triggers_pkey PRIMARY KEY (id);

--
-- Name: triggers log_row; Type: TRIGGER; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON engine_mysql.triggers FOR EACH ROW EXECUTE FUNCTION cortex.log_row();

--
-- Name: triggers triggers_design_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.triggers
    ADD CONSTRAINT triggers_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: triggers triggers_design_id_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.triggers
    ADD CONSTRAINT triggers_design_id_fkey FOREIGN KEY (design, id) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: triggers everyone; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY everyone ON engine_mysql.triggers TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

--
-- Name: triggers own_engine; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY own_engine ON engine_mysql.triggers USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

--
-- Name: triggers; Type: ROW SECURITY; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE engine_mysql.triggers ENABLE ROW LEVEL SECURITY;

--
-- Name: TABLE triggers; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT SELECT ON TABLE engine_mysql.triggers TO cortex_service;
GRANT SELECT ON TABLE engine_mysql.triggers TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.triggers TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.triggers TO engine_mysql_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.triggers TO cortex_owner;

