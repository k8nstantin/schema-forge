--
-- Name: resource_groups; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.resource_groups (
    id uuid NOT NULL,
    design uuid NOT NULL,
    type text NOT NULL,
    enabled boolean DEFAULT true NOT NULL,
    vcpus text,
    thread_priority integer DEFAULT 0 NOT NULL,
    CONSTRAINT resource_groups_type_check CHECK ((type = ANY (ARRAY['SYSTEM'::text, 'USER'::text])))
);


ALTER TABLE engine_mysql.resource_groups OWNER TO engine_mysql_owner;

--
-- Name: TABLE resource_groups; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.resource_groups IS 'a resource group made on the server (CREATE RESOURCE GROUP, 8.0 and later), not one MySQL ships.';

--
-- Name: COLUMN resource_groups.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.resource_groups.id IS 'its cortex object';

--
-- Name: COLUMN resource_groups.design; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.resource_groups.design IS 'the design';

--
-- Name: COLUMN resource_groups.type; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.resource_groups.type IS 'TYPE';

--
-- Name: COLUMN resource_groups.enabled; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.resource_groups.enabled IS 'ENABLE or DISABLE';

--
-- Name: COLUMN resource_groups.vcpus; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.resource_groups.vcpus IS 'VCPU, as written (0-3,5); NULL for every CPU';

--
-- Name: COLUMN resource_groups.thread_priority; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.resource_groups.thread_priority IS 'THREAD_PRIORITY';

--
-- Data for Name: resource_groups; Type: TABLE DATA; Schema: engine_mysql; Owner: engine_mysql_owner
--

COPY engine_mysql.resource_groups (id, design, type, enabled, vcpus, thread_priority) FROM stdin;
\.

--
-- Name: resource_groups resource_groups_design_id_key; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.resource_groups
    ADD CONSTRAINT resource_groups_design_id_key UNIQUE (design, id);

--
-- Name: resource_groups resource_groups_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.resource_groups
    ADD CONSTRAINT resource_groups_pkey PRIMARY KEY (id);

--
-- Name: resource_groups log_row; Type: TRIGGER; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON engine_mysql.resource_groups FOR EACH ROW EXECUTE FUNCTION cortex.log_row();

--
-- Name: resource_groups resource_groups_design_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.resource_groups
    ADD CONSTRAINT resource_groups_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: resource_groups resource_groups_design_id_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.resource_groups
    ADD CONSTRAINT resource_groups_design_id_fkey FOREIGN KEY (design, id) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: resource_groups everyone; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY everyone ON engine_mysql.resource_groups TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

--
-- Name: resource_groups own_engine; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY own_engine ON engine_mysql.resource_groups USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

--
-- Name: resource_groups; Type: ROW SECURITY; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE engine_mysql.resource_groups ENABLE ROW LEVEL SECURITY;

--
-- Name: TABLE resource_groups; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT SELECT ON TABLE engine_mysql.resource_groups TO cortex_service;
GRANT SELECT ON TABLE engine_mysql.resource_groups TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.resource_groups TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.resource_groups TO engine_mysql_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.resource_groups TO cortex_owner;

