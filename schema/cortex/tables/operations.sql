--
-- Name: operations; Type: TABLE; Schema: cortex; Owner: cortex_owner
--

CREATE TABLE cortex.operations (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    turn uuid NOT NULL,
    "position" integer NOT NULL,
    kind text NOT NULL,
    summary text NOT NULL,
    undoes uuid,
    CONSTRAINT operations_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT operations_kind_check CHECK ((kind ~ '^[a-z][a-z0-9_]*$'::text)),
    CONSTRAINT operations_position_check CHECK (("position" >= 1)),
    CONSTRAINT operations_summary_check CHECK ((length(summary) >= 1))
);


ALTER TABLE cortex.operations OWNER TO cortex_owner;

--
-- Name: TABLE operations; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON TABLE cortex.operations IS 'what a turn did, one operation at a time, each named as the agent and the canvas name it (add_table orders); its row changes are what it changed.';

--
-- Name: COLUMN operations.id; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.operations.id IS 'a UUIDv7 made with its row';

--
-- Name: COLUMN operations.design; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.operations.design IS 'the design';

--
-- Name: COLUMN operations.turn; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.operations.turn IS 'the turn it belongs to';

--
-- Name: COLUMN operations."position"; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.operations."position" IS 'its place in the turn: 1, 2, 3';

--
-- Name: COLUMN operations.kind; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.operations.kind IS 'what it is, as the agent and the canvas name it (add_table)';

--
-- Name: COLUMN operations.summary; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.operations.summary IS 'what it did, for people (added table orders)';

--
-- Name: COLUMN operations.undoes; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.operations.undoes IS 'the turn it undid, for an undo; written by cortex.undo, NULL otherwise';

--
-- Data for Name: operations; Type: TABLE DATA; Schema: cortex; Owner: cortex_owner
--

COPY cortex.operations (id, design, turn, "position", kind, summary, undoes) FROM stdin;
\.

--
-- Name: operations operations_design_id_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.operations
    ADD CONSTRAINT operations_design_id_key UNIQUE (design, id);

--
-- Name: operations operations_pkey; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.operations
    ADD CONSTRAINT operations_pkey PRIMARY KEY (id);

--
-- Name: operations operations_turn_position_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.operations
    ADD CONSTRAINT operations_turn_position_key UNIQUE (turn, "position");

--
-- Name: operations_turn; Type: INDEX; Schema: cortex; Owner: cortex_owner
--

CREATE INDEX operations_turn ON cortex.operations USING btree (design, turn);

--
-- Name: operations_undoes; Type: INDEX; Schema: cortex; Owner: cortex_owner
--

CREATE INDEX operations_undoes ON cortex.operations USING btree (design, undoes);

--
-- Name: operations check_operation; Type: TRIGGER; Schema: cortex; Owner: cortex_owner
--

CREATE TRIGGER check_operation BEFORE INSERT ON cortex.operations FOR EACH ROW EXECUTE FUNCTION cortex.check_operation();

--
-- Name: operations operations_design_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.operations
    ADD CONSTRAINT operations_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: operations operations_design_turn_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.operations
    ADD CONSTRAINT operations_design_turn_fkey FOREIGN KEY (design, turn) REFERENCES cortex.turns(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: operations operations_design_undoes_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.operations
    ADD CONSTRAINT operations_design_undoes_fkey FOREIGN KEY (design, undoes) REFERENCES cortex.turns(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: operations everyone; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY everyone ON cortex.operations TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

--
-- Name: operations; Type: ROW SECURITY; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE cortex.operations ENABLE ROW LEVEL SECURITY;

--
-- Name: operations own_engine; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY own_engine ON cortex.operations USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

--
-- Name: TABLE operations; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT SELECT,INSERT ON TABLE cortex.operations TO cortex_service;
GRANT SELECT,INSERT ON TABLE cortex.operations TO cortex_agent;
GRANT SELECT ON TABLE cortex.operations TO cortex_reader;
GRANT SELECT,INSERT ON TABLE cortex.operations TO insight_service;
GRANT SELECT,INSERT ON TABLE cortex.operations TO knowledge_service;
GRANT SELECT,INSERT ON TABLE cortex.operations TO ui_service;
GRANT SELECT,INSERT ON TABLE cortex.operations TO engine_mysql_service;

