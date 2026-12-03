--
-- Name: locked_versions; Type: TABLE; Schema: cortex; Owner: cortex_owner
--

CREATE TABLE cortex.locked_versions (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    turn uuid NOT NULL,
    number integer NOT NULL,
    hash text NOT NULL,
    locked_by text NOT NULL,
    locked_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT locked_versions_hash_check CHECK ((hash ~ '^[0-9a-f]{64}$'::text)),
    CONSTRAINT locked_versions_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT locked_versions_locked_by_check CHECK ((length(locked_by) >= 1)),
    CONSTRAINT locked_versions_number_check CHECK ((number >= 1))
);


ALTER TABLE cortex.locked_versions OWNER TO cortex_owner;

--
-- Name: TABLE locked_versions; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON TABLE cortex.locked_versions IS 'a locked version of a design: the log up to one committed turn, its number and the hash of the model it gives; locked once, never changed.';

--
-- Name: COLUMN locked_versions.id; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.locked_versions.id IS 'a UUIDv7 made with its row';

--
-- Name: COLUMN locked_versions.design; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.locked_versions.design IS 'the design';

--
-- Name: COLUMN locked_versions.turn; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.locked_versions.turn IS 'the last turn it holds';

--
-- Name: COLUMN locked_versions.number; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.locked_versions.number IS 'its number in the design: 1, 2, 3';

--
-- Name: COLUMN locked_versions.hash; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.locked_versions.hash IS 'the SHA-256 of the model at that turn';

--
-- Name: COLUMN locked_versions.locked_by; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.locked_versions.locked_by IS 'who locked it';

--
-- Name: COLUMN locked_versions.locked_at; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.locked_versions.locked_at IS 'when';

--
-- Data for Name: locked_versions; Type: TABLE DATA; Schema: cortex; Owner: cortex_owner
--

COPY cortex.locked_versions (id, design, turn, number, hash, locked_by, locked_at) FROM stdin;
\.

--
-- Name: locked_versions locked_versions_design_id_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.locked_versions
    ADD CONSTRAINT locked_versions_design_id_key UNIQUE (design, id);

--
-- Name: locked_versions locked_versions_design_number_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.locked_versions
    ADD CONSTRAINT locked_versions_design_number_key UNIQUE (design, number);

--
-- Name: locked_versions locked_versions_pkey; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.locked_versions
    ADD CONSTRAINT locked_versions_pkey PRIMARY KEY (id);

--
-- Name: locked_versions_turn; Type: INDEX; Schema: cortex; Owner: cortex_owner
--

CREATE INDEX locked_versions_turn ON cortex.locked_versions USING btree (design, turn);

--
-- Name: locked_versions locked_versions_design_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.locked_versions
    ADD CONSTRAINT locked_versions_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: locked_versions locked_versions_design_turn_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.locked_versions
    ADD CONSTRAINT locked_versions_design_turn_fkey FOREIGN KEY (design, turn) REFERENCES cortex.turns(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: locked_versions everyone; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY everyone ON cortex.locked_versions TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

--
-- Name: locked_versions; Type: ROW SECURITY; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE cortex.locked_versions ENABLE ROW LEVEL SECURITY;

--
-- Name: locked_versions own_engine; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY own_engine ON cortex.locked_versions USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

--
-- Name: TABLE locked_versions; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT SELECT,INSERT ON TABLE cortex.locked_versions TO cortex_service;
GRANT SELECT ON TABLE cortex.locked_versions TO cortex_agent;
GRANT SELECT ON TABLE cortex.locked_versions TO cortex_reader;

