--
-- Name: category_members; Type: TABLE; Schema: ui; Owner: ui_owner
--

CREATE TABLE ui.category_members (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    category uuid NOT NULL,
    object uuid NOT NULL,
    CONSTRAINT category_members_id_check CHECK ((uuid_extract_version(id) = 7))
);


ALTER TABLE ui.category_members OWNER TO ui_owner;

--
-- Name: TABLE category_members; Type: COMMENT; Schema: ui; Owner: ui_owner
--

COMMENT ON TABLE ui.category_members IS 'an object in a category; an object is in one category at most, and goes from it when it goes from the design';

--
-- Name: COLUMN category_members.id; Type: COMMENT; Schema: ui; Owner: ui_owner
--

COMMENT ON COLUMN ui.category_members.id IS 'a UUIDv7 made with its row';

--
-- Name: COLUMN category_members.design; Type: COMMENT; Schema: ui; Owner: ui_owner
--

COMMENT ON COLUMN ui.category_members.design IS 'the design';

--
-- Name: COLUMN category_members.category; Type: COMMENT; Schema: ui; Owner: ui_owner
--

COMMENT ON COLUMN ui.category_members.category IS 'the category';

--
-- Name: COLUMN category_members.object; Type: COMMENT; Schema: ui; Owner: ui_owner
--

COMMENT ON COLUMN ui.category_members.object IS 'the object';

--
-- Data for Name: category_members; Type: TABLE DATA; Schema: ui; Owner: ui_owner
--

COPY ui.category_members (id, design, category, object) FROM stdin;
\.

--
-- Name: category_members category_members_design_id_key; Type: CONSTRAINT; Schema: ui; Owner: ui_owner
--

ALTER TABLE ONLY ui.category_members
    ADD CONSTRAINT category_members_design_id_key UNIQUE (design, id);

--
-- Name: category_members category_members_design_object_key; Type: CONSTRAINT; Schema: ui; Owner: ui_owner
--

ALTER TABLE ONLY ui.category_members
    ADD CONSTRAINT category_members_design_object_key UNIQUE (design, object) DEFERRABLE INITIALLY DEFERRED;

--
-- Name: category_members category_members_pkey; Type: CONSTRAINT; Schema: ui; Owner: ui_owner
--

ALTER TABLE ONLY ui.category_members
    ADD CONSTRAINT category_members_pkey PRIMARY KEY (id);

--
-- Name: category_members log_row; Type: TRIGGER; Schema: ui; Owner: ui_owner
--

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON ui.category_members FOR EACH ROW EXECUTE FUNCTION cortex.log_row();

--
-- Name: category_members category_members_design_category_fkey; Type: FK CONSTRAINT; Schema: ui; Owner: ui_owner
--

ALTER TABLE ONLY ui.category_members
    ADD CONSTRAINT category_members_design_category_fkey FOREIGN KEY (design, category) REFERENCES ui.categories(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: category_members category_members_design_fkey; Type: FK CONSTRAINT; Schema: ui; Owner: ui_owner
--

ALTER TABLE ONLY ui.category_members
    ADD CONSTRAINT category_members_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: category_members category_members_design_object_fkey; Type: FK CONSTRAINT; Schema: ui; Owner: ui_owner
--

ALTER TABLE ONLY ui.category_members
    ADD CONSTRAINT category_members_design_object_fkey FOREIGN KEY (design, object) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: category_members; Type: ROW SECURITY; Schema: ui; Owner: ui_owner
--

ALTER TABLE ui.category_members ENABLE ROW LEVEL SECURITY;

--
-- Name: category_members everyone; Type: POLICY; Schema: ui; Owner: ui_owner
--

CREATE POLICY everyone ON ui.category_members TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

--
-- Name: category_members own_engine; Type: POLICY; Schema: ui; Owner: ui_owner
--

CREATE POLICY own_engine ON ui.category_members USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

--
-- Name: TABLE category_members; Type: ACL; Schema: ui; Owner: ui_owner
--

GRANT SELECT ON TABLE ui.category_members TO cortex_service;
GRANT SELECT ON TABLE ui.category_members TO cortex_agent;
GRANT SELECT ON TABLE ui.category_members TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE ui.category_members TO ui_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE ui.category_members TO cortex_owner;


--
-- PostgreSQL database dump complete
--

