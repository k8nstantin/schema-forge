--
-- Name: finding_objects; Type: TABLE; Schema: insight; Owner: insight_owner
--

CREATE TABLE insight.finding_objects (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    finding uuid NOT NULL,
    object uuid NOT NULL,
    role text NOT NULL,
    "position" integer NOT NULL,
    CONSTRAINT finding_objects_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT finding_objects_position_check CHECK (("position" >= 1)),
    CONSTRAINT finding_objects_role_check CHECK ((role = ANY (ARRAY['about'::text, 'evidence'::text])))
);


ALTER TABLE insight.finding_objects OWNER TO insight_owner;

--
-- Name: TABLE finding_objects; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON TABLE insight.finding_objects IS 'an object a finding names: what it is about (the table with no index) or its evidence (the procedure that searches it)';

--
-- Name: COLUMN finding_objects.id; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON COLUMN insight.finding_objects.id IS 'a UUIDv7 made with its row';

--
-- Name: COLUMN finding_objects.design; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON COLUMN insight.finding_objects.design IS 'the design';

--
-- Name: COLUMN finding_objects.finding; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON COLUMN insight.finding_objects.finding IS 'the finding';

--
-- Name: COLUMN finding_objects.object; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON COLUMN insight.finding_objects.object IS 'the object';

--
-- Name: COLUMN finding_objects.role; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON COLUMN insight.finding_objects.role IS 'about: what the finding is about; evidence: what shows it';

--
-- Name: COLUMN finding_objects."position"; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON COLUMN insight.finding_objects."position" IS 'its place among the finding''s objects';

--
-- Data for Name: finding_objects; Type: TABLE DATA; Schema: insight; Owner: insight_owner
--

COPY insight.finding_objects (id, design, finding, object, role, "position") FROM stdin;
\.

--
-- Name: finding_objects finding_objects_design_id_key; Type: CONSTRAINT; Schema: insight; Owner: insight_owner
--

ALTER TABLE ONLY insight.finding_objects
    ADD CONSTRAINT finding_objects_design_id_key UNIQUE (design, id);

--
-- Name: finding_objects finding_objects_finding_object_role_key; Type: CONSTRAINT; Schema: insight; Owner: insight_owner
--

ALTER TABLE ONLY insight.finding_objects
    ADD CONSTRAINT finding_objects_finding_object_role_key UNIQUE (finding, object, role);

--
-- Name: finding_objects finding_objects_finding_position_key; Type: CONSTRAINT; Schema: insight; Owner: insight_owner
--

ALTER TABLE ONLY insight.finding_objects
    ADD CONSTRAINT finding_objects_finding_position_key UNIQUE (finding, "position");

--
-- Name: finding_objects finding_objects_pkey; Type: CONSTRAINT; Schema: insight; Owner: insight_owner
--

ALTER TABLE ONLY insight.finding_objects
    ADD CONSTRAINT finding_objects_pkey PRIMARY KEY (id);

--
-- Name: finding_objects finding_objects_design_finding_fkey; Type: FK CONSTRAINT; Schema: insight; Owner: insight_owner
--

ALTER TABLE ONLY insight.finding_objects
    ADD CONSTRAINT finding_objects_design_finding_fkey FOREIGN KEY (design, finding) REFERENCES insight.findings(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: finding_objects finding_objects_design_fkey; Type: FK CONSTRAINT; Schema: insight; Owner: insight_owner
--

ALTER TABLE ONLY insight.finding_objects
    ADD CONSTRAINT finding_objects_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: finding_objects finding_objects_design_object_fkey; Type: FK CONSTRAINT; Schema: insight; Owner: insight_owner
--

ALTER TABLE ONLY insight.finding_objects
    ADD CONSTRAINT finding_objects_design_object_fkey FOREIGN KEY (design, object) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: finding_objects everyone; Type: POLICY; Schema: insight; Owner: insight_owner
--

CREATE POLICY everyone ON insight.finding_objects TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

--
-- Name: finding_objects; Type: ROW SECURITY; Schema: insight; Owner: insight_owner
--

ALTER TABLE insight.finding_objects ENABLE ROW LEVEL SECURITY;

--
-- Name: finding_objects own_engine; Type: POLICY; Schema: insight; Owner: insight_owner
--

CREATE POLICY own_engine ON insight.finding_objects USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

--
-- Name: TABLE finding_objects; Type: ACL; Schema: insight; Owner: insight_owner
--

GRANT SELECT ON TABLE insight.finding_objects TO cortex_service;
GRANT SELECT ON TABLE insight.finding_objects TO cortex_agent;
GRANT SELECT ON TABLE insight.finding_objects TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE insight.finding_objects TO insight_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE insight.finding_objects TO cortex_owner;

