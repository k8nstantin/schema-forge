--
-- Name: link_builds; Type: TABLE; Schema: insight; Owner: insight_owner
--

CREATE TABLE insight.link_builds (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    seq integer NOT NULL,
    links integer NOT NULL,
    built_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT link_builds_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT link_builds_links_check CHECK ((links >= 0)),
    CONSTRAINT link_builds_seq_check CHECK ((seq >= 0))
);


ALTER TABLE insight.link_builds OWNER TO insight_owner;

--
-- Name: TABLE link_builds; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON TABLE insight.link_builds IS 'when a design''s links were last worked out: the turn they are current for, and how many there are; one row per design, rewritten with its links.';

--
-- Name: COLUMN link_builds.id; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON COLUMN insight.link_builds.id IS 'a UUIDv7 made with its row';

--
-- Name: COLUMN link_builds.design; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON COLUMN insight.link_builds.design IS 'the design';

--
-- Name: COLUMN link_builds.seq; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON COLUMN insight.link_builds.seq IS 'the number of the design''s newest committed turn when its links were worked out (cortex.turns.seq); 0 before its first';

--
-- Name: COLUMN link_builds.links; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON COLUMN insight.link_builds.links IS 'how many links were written';

--
-- Name: COLUMN link_builds.built_at; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON COLUMN insight.link_builds.built_at IS 'when they were written';

--
-- Data for Name: link_builds; Type: TABLE DATA; Schema: insight; Owner: insight_owner
--

COPY insight.link_builds (id, design, seq, links, built_at) FROM stdin;
\.

--
-- Name: link_builds link_builds_design_id_key; Type: CONSTRAINT; Schema: insight; Owner: insight_owner
--

ALTER TABLE ONLY insight.link_builds
    ADD CONSTRAINT link_builds_design_id_key UNIQUE (design, id);

--
-- Name: link_builds link_builds_design_key; Type: CONSTRAINT; Schema: insight; Owner: insight_owner
--

ALTER TABLE ONLY insight.link_builds
    ADD CONSTRAINT link_builds_design_key UNIQUE (design);

--
-- Name: link_builds link_builds_pkey; Type: CONSTRAINT; Schema: insight; Owner: insight_owner
--

ALTER TABLE ONLY insight.link_builds
    ADD CONSTRAINT link_builds_pkey PRIMARY KEY (id);

--
-- Name: link_builds link_builds_design_fkey; Type: FK CONSTRAINT; Schema: insight; Owner: insight_owner
--

ALTER TABLE ONLY insight.link_builds
    ADD CONSTRAINT link_builds_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: link_builds everyone; Type: POLICY; Schema: insight; Owner: insight_owner
--

CREATE POLICY everyone ON insight.link_builds TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

--
-- Name: link_builds; Type: ROW SECURITY; Schema: insight; Owner: insight_owner
--

ALTER TABLE insight.link_builds ENABLE ROW LEVEL SECURITY;

--
-- Name: link_builds own_engine; Type: POLICY; Schema: insight; Owner: insight_owner
--

CREATE POLICY own_engine ON insight.link_builds USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

--
-- Name: TABLE link_builds; Type: ACL; Schema: insight; Owner: insight_owner
--

GRANT SELECT ON TABLE insight.link_builds TO cortex_service;
GRANT SELECT ON TABLE insight.link_builds TO cortex_agent;
GRANT SELECT ON TABLE insight.link_builds TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE insight.link_builds TO insight_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE insight.link_builds TO cortex_owner;

