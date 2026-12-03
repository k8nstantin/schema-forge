--
-- Name: spatial_reference_systems; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.spatial_reference_systems (
    id uuid NOT NULL,
    design uuid NOT NULL,
    srs_id bigint NOT NULL,
    definition text NOT NULL,
    organization text,
    organization_coordsys_id bigint,
    description text,
    CONSTRAINT spatial_reference_systems_definition_check CHECK ((length(definition) >= 1)),
    CONSTRAINT spatial_reference_systems_srs_id_check CHECK ((srs_id >= 0))
);


ALTER TABLE engine_mysql.spatial_reference_systems OWNER TO engine_mysql_owner;

--
-- Name: TABLE spatial_reference_systems; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.spatial_reference_systems IS 'a spatial reference system made on the server (CREATE SPATIAL REFERENCE SYSTEM, 8.0 and later), not one MySQL ships.';

--
-- Name: COLUMN spatial_reference_systems.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.spatial_reference_systems.id IS 'its cortex object; its name is the cortex object''s';

--
-- Name: COLUMN spatial_reference_systems.design; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.spatial_reference_systems.design IS 'the design';

--
-- Name: COLUMN spatial_reference_systems.srs_id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.spatial_reference_systems.srs_id IS 'its SRID';

--
-- Name: COLUMN spatial_reference_systems.definition; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.spatial_reference_systems.definition IS 'DEFINITION, its WKT';

--
-- Name: COLUMN spatial_reference_systems.organization; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.spatial_reference_systems.organization IS 'ORGANIZATION, where written';

--
-- Name: COLUMN spatial_reference_systems.organization_coordsys_id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.spatial_reference_systems.organization_coordsys_id IS 'the organization''s IDENTIFIED BY, where written';

--
-- Name: COLUMN spatial_reference_systems.description; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.spatial_reference_systems.description IS 'DESCRIPTION, where written';

--
-- Data for Name: spatial_reference_systems; Type: TABLE DATA; Schema: engine_mysql; Owner: engine_mysql_owner
--

COPY engine_mysql.spatial_reference_systems (id, design, srs_id, definition, organization, organization_coordsys_id, description) FROM stdin;
\.

--
-- Name: spatial_reference_systems spatial_reference_systems_design_id_key; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.spatial_reference_systems
    ADD CONSTRAINT spatial_reference_systems_design_id_key UNIQUE (design, id);

--
-- Name: spatial_reference_systems spatial_reference_systems_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.spatial_reference_systems
    ADD CONSTRAINT spatial_reference_systems_pkey PRIMARY KEY (id);

--
-- Name: spatial_reference_systems log_row; Type: TRIGGER; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON engine_mysql.spatial_reference_systems FOR EACH ROW EXECUTE FUNCTION cortex.log_row();

--
-- Name: spatial_reference_systems spatial_reference_systems_design_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.spatial_reference_systems
    ADD CONSTRAINT spatial_reference_systems_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: spatial_reference_systems spatial_reference_systems_design_id_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.spatial_reference_systems
    ADD CONSTRAINT spatial_reference_systems_design_id_fkey FOREIGN KEY (design, id) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: spatial_reference_systems everyone; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY everyone ON engine_mysql.spatial_reference_systems TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

--
-- Name: spatial_reference_systems own_engine; Type: POLICY; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE POLICY own_engine ON engine_mysql.spatial_reference_systems USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

--
-- Name: spatial_reference_systems; Type: ROW SECURITY; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE engine_mysql.spatial_reference_systems ENABLE ROW LEVEL SECURITY;

--
-- Name: TABLE spatial_reference_systems; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT SELECT ON TABLE engine_mysql.spatial_reference_systems TO cortex_service;
GRANT SELECT ON TABLE engine_mysql.spatial_reference_systems TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.spatial_reference_systems TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.spatial_reference_systems TO engine_mysql_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.spatial_reference_systems TO cortex_owner;

