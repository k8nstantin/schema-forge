--
-- Name: k_spatial_systems_at; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.k_spatial_systems_at (
    id uuid DEFAULT uuidv7() NOT NULL,
    subject uuid NOT NULL,
    build uuid NOT NULL,
    state text NOT NULL,
    written_by uuid NOT NULL,
    harvest uuid,
    passage uuid,
    superseded_by uuid,
    srs_name text,
    organization text,
    organization_id bigint,
    definition text,
    description text,
    CONSTRAINT k_spatial_systems_at_check CHECK (((state <> 'documented'::text) OR (passage IS NOT NULL))),
    CONSTRAINT k_spatial_systems_at_check1 CHECK (((state <> ALL (ARRAY['proven'::text, 'absent'::text])) OR (harvest IS NOT NULL))),
    CONSTRAINT k_spatial_systems_at_check2 CHECK (((state <> 'contradicted'::text) OR ((passage IS NOT NULL) AND (harvest IS NOT NULL)))),
    CONSTRAINT k_spatial_systems_at_check3 CHECK (((state = 'absent'::text) = (srs_name IS NULL))),
    CONSTRAINT k_spatial_systems_at_check4 CHECK (((state <> 'absent'::text) OR (num_nonnulls(organization, organization_id, definition, description) = 0))),
    CONSTRAINT k_spatial_systems_at_check5 CHECK ((superseded_by IS DISTINCT FROM id)),
    CONSTRAINT k_spatial_systems_at_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT k_spatial_systems_at_organization_id_check CHECK ((organization_id >= 0)),
    CONSTRAINT k_spatial_systems_at_state_check CHECK ((state = ANY (ARRAY['proven'::text, 'documented'::text, 'contradicted'::text, 'absent'::text])))
);


ALTER TABLE engine_mysql.k_spatial_systems_at OWNER TO engine_mysql_owner;

--
-- Name: TABLE k_spatial_systems_at; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.k_spatial_systems_at IS 'a spatial reference system the build ships (8.0 and later), named by its SRID';

--
-- Name: COLUMN k_spatial_systems_at.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_spatial_systems_at.id IS 'a UUIDv7 made with its row';

--
-- Name: COLUMN k_spatial_systems_at.subject; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_spatial_systems_at.subject IS 'the subject it is a fact of (knowledge.subjects)';

--
-- Name: COLUMN k_spatial_systems_at.build; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_spatial_systems_at.build IS 'the build it is a fact of';

--
-- Name: COLUMN k_spatial_systems_at.state; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_spatial_systems_at.state IS 'proven: the build''s own server said so; documented: only a document says so; contradicted: a document says otherwise, the server''s value kept here; absent: a complete harvest of the build does not list it';

--
-- Name: COLUMN k_spatial_systems_at.written_by; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_spatial_systems_at.written_by IS 'the refresher''s stage run that wrote it';

--
-- Name: COLUMN k_spatial_systems_at.harvest; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_spatial_systems_at.harvest IS 'the harvest that listed it, or, when absent, the complete harvest that did not';

--
-- Name: COLUMN k_spatial_systems_at.passage; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_spatial_systems_at.passage IS 'the passage that documents it, or contradicts the server';

--
-- Name: COLUMN k_spatial_systems_at.superseded_by; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_spatial_systems_at.superseded_by IS 'the newer row that replaces it; NULL for the fact in force';

--
-- Name: COLUMN k_spatial_systems_at.srs_name; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_spatial_systems_at.srs_name IS 'SRS_NAME as the build gives it; the subject is its SRS_ID';

--
-- Name: COLUMN k_spatial_systems_at.organization; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_spatial_systems_at.organization IS 'ORGANIZATION that defines it (EPSG); NULL where none';

--
-- Name: COLUMN k_spatial_systems_at.organization_id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_spatial_systems_at.organization_id IS 'ORGANIZATION_COORDSYS_ID; NULL where none';

--
-- Name: COLUMN k_spatial_systems_at.definition; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_spatial_systems_at.definition IS 'DEFINITION, exactly as the build gives it';

--
-- Name: COLUMN k_spatial_systems_at.description; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_spatial_systems_at.description IS 'DESCRIPTION; NULL where none';

--
-- Data for Name: k_spatial_systems_at; Type: TABLE DATA; Schema: engine_mysql; Owner: engine_mysql_owner
--

COPY engine_mysql.k_spatial_systems_at (id, subject, build, state, written_by, harvest, passage, superseded_by, srs_name, organization, organization_id, definition, description) FROM stdin;
\.

--
-- Name: k_spatial_systems_at k_spatial_systems_at_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_spatial_systems_at
    ADD CONSTRAINT k_spatial_systems_at_pkey PRIMARY KEY (id);

--
-- Name: k_spatial_systems_at_in_force; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE UNIQUE INDEX k_spatial_systems_at_in_force ON engine_mysql.k_spatial_systems_at USING btree (subject, build) WHERE (superseded_by IS NULL);

--
-- Name: k_spatial_systems_at k_spatial_systems_at_build_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_spatial_systems_at
    ADD CONSTRAINT k_spatial_systems_at_build_fkey FOREIGN KEY (build) REFERENCES knowledge.builds(id);

--
-- Name: k_spatial_systems_at k_spatial_systems_at_harvest_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_spatial_systems_at
    ADD CONSTRAINT k_spatial_systems_at_harvest_fkey FOREIGN KEY (harvest) REFERENCES knowledge.harvests(id);

--
-- Name: k_spatial_systems_at k_spatial_systems_at_passage_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_spatial_systems_at
    ADD CONSTRAINT k_spatial_systems_at_passage_fkey FOREIGN KEY (passage) REFERENCES knowledge.passages(id);

--
-- Name: k_spatial_systems_at k_spatial_systems_at_subject_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_spatial_systems_at
    ADD CONSTRAINT k_spatial_systems_at_subject_fkey FOREIGN KEY (subject) REFERENCES knowledge.subjects(id);

--
-- Name: k_spatial_systems_at k_spatial_systems_at_superseded_by_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_spatial_systems_at
    ADD CONSTRAINT k_spatial_systems_at_superseded_by_fkey FOREIGN KEY (superseded_by) REFERENCES engine_mysql.k_spatial_systems_at(id) DEFERRABLE INITIALLY DEFERRED;

--
-- Name: k_spatial_systems_at k_spatial_systems_at_written_by_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_spatial_systems_at
    ADD CONSTRAINT k_spatial_systems_at_written_by_fkey FOREIGN KEY (written_by) REFERENCES knowledge.stage_runs(id);

--
-- Name: TABLE k_spatial_systems_at; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT SELECT ON TABLE engine_mysql.k_spatial_systems_at TO cortex_service;
GRANT SELECT ON TABLE engine_mysql.k_spatial_systems_at TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.k_spatial_systems_at TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.k_spatial_systems_at TO engine_mysql_service;
GRANT INSERT,DELETE,UPDATE ON TABLE engine_mysql.k_spatial_systems_at TO cortex_owner;
GRANT SELECT,REFERENCES ON TABLE engine_mysql.k_spatial_systems_at TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_spatial_systems_at TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_spatial_systems_at TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_spatial_systems_at TO knowledge_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_spatial_systems_at TO knowledge_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_spatial_systems_at TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_spatial_systems_at TO ui_service;
RESET SESSION AUTHORIZATION;

