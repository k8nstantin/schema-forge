--
-- Name: branches; Type: TABLE; Schema: cortex; Owner: cortex_owner
--

CREATE TABLE cortex.branches (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    name text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT branches_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT branches_name_check CHECK (((length(name) >= 1) AND (length(name) <= 100)))
);


ALTER TABLE cortex.branches OWNER TO cortex_owner;

--
-- Name: TABLE branches; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON TABLE cortex.branches IS 'the lines of work of a design; a design has its first, main, from when it is made, and its head is its newest committed turn.';

--
-- Name: COLUMN branches.id; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.branches.id IS 'a UUIDv7 made with its row';

--
-- Name: COLUMN branches.design; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.branches.design IS 'the design';

--
-- Name: COLUMN branches.name; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.branches.name IS 'as people call it (main)';

--
-- Name: COLUMN branches.created_at; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.branches.created_at IS 'when it was made';

--
-- Data for Name: branches; Type: TABLE DATA; Schema: cortex; Owner: cortex_owner
--

COPY cortex.branches (id, design, name, created_at) FROM stdin;
\.

--
-- Name: branches branches_design_id_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.branches
    ADD CONSTRAINT branches_design_id_key UNIQUE (design, id);

--
-- Name: branches branches_design_name_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.branches
    ADD CONSTRAINT branches_design_name_key UNIQUE (design, name);

--
-- Name: branches branches_pkey; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.branches
    ADD CONSTRAINT branches_pkey PRIMARY KEY (id);

--
-- Name: branches branches_design_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.branches
    ADD CONSTRAINT branches_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: branches; Type: ROW SECURITY; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE cortex.branches ENABLE ROW LEVEL SECURITY;

--
-- Name: branches everyone; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY everyone ON cortex.branches TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

--
-- Name: branches own_engine; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY own_engine ON cortex.branches USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

--
-- Name: TABLE branches; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.branches TO cortex_service;
GRANT SELECT ON TABLE cortex.branches TO cortex_agent;
GRANT SELECT ON TABLE cortex.branches TO cortex_reader;

