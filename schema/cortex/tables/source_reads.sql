--
-- Name: source_reads; Type: TABLE; Schema: cortex; Owner: cortex_owner
--

CREATE TABLE cortex.source_reads (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    connection uuid,
    scope uuid,
    turn uuid,
    started_at timestamp with time zone DEFAULT now() NOT NULL,
    ended_at timestamp with time zone,
    outcome text DEFAULT 'running'::text NOT NULL,
    source_version text,
    flavor text,
    source_identity text,
    account text,
    connections integer NOT NULL,
    objects integer,
    statements integer,
    error text,
    CONSTRAINT source_reads_check CHECK (((outcome = 'running'::text) = (ended_at IS NULL))),
    CONSTRAINT source_reads_check1 CHECK (((outcome <> 'stored'::text) OR (turn IS NOT NULL))),
    CONSTRAINT source_reads_connections_check CHECK ((connections >= 1)),
    CONSTRAINT source_reads_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT source_reads_objects_check CHECK ((objects >= 0)),
    CONSTRAINT source_reads_outcome_check CHECK ((outcome = ANY (ARRAY['running'::text, 'stored'::text, 'failed'::text]))),
    CONSTRAINT source_reads_statements_check CHECK ((statements >= 0))
);


ALTER TABLE cortex.source_reads OWNER TO cortex_owner;

--
-- Name: TABLE source_reads; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON TABLE cortex.source_reads IS 'every read of a source into a design, as it runs and once it ended: what the source gave and how it went; never logged, so it outlives its connection and its import turn''s undo';

--
-- Name: COLUMN source_reads.id; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_reads.id IS 'a UUIDv7 made with its row';

--
-- Name: COLUMN source_reads.design; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_reads.design IS 'the design it reads into';

--
-- Name: COLUMN source_reads.connection; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_reads.connection IS 'the connection it read; NULL once that connection is removed, the read kept';

--
-- Name: COLUMN source_reads.scope; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_reads.scope IS 'what it was asked to read; NULL once its connection is removed';

--
-- Name: COLUMN source_reads.turn; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_reads.turn IS 'its import turn: NULL from the moment it claims its connection until the turn opens, never NULL once stored';

--
-- Name: COLUMN source_reads.started_at; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_reads.started_at IS 'when it began';

--
-- Name: COLUMN source_reads.ended_at; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_reads.ended_at IS 'when it ended; NULL while it runs';

--
-- Name: COLUMN source_reads.outcome; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_reads.outcome IS 'running, stored, or failed';

--
-- Name: COLUMN source_reads.source_version; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_reads.source_version IS 'the version the source gave, as it gave it';

--
-- Name: COLUMN source_reads.flavor; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_reads.flavor IS 'the flavor the engine found it to be';

--
-- Name: COLUMN source_reads.source_identity; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_reads.source_identity IS 'the source''s own identity as it gives it (MySQL: @@server_uuid), so two reads of one system are known as one; NULL for a source that gives none';

--
-- Name: COLUMN source_reads.account; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_reads.account IS 'the account it read as, as the source named it';

--
-- Name: COLUMN source_reads.connections; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_reads.connections IS 'how many connections to the source it held at once';

--
-- Name: COLUMN source_reads.objects; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_reads.objects IS 'how many objects it stored';

--
-- Name: COLUMN source_reads.statements; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_reads.statements IS 'how many statements it sent the source';

--
-- Name: COLUMN source_reads.error; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.source_reads.error IS 'where and why it failed, in words, never a secret; NULL unless it failed';

--
-- Data for Name: source_reads; Type: TABLE DATA; Schema: cortex; Owner: cortex_owner
--

COPY cortex.source_reads (id, design, connection, scope, turn, started_at, ended_at, outcome, source_version, flavor, source_identity, account, connections, objects, statements, error) FROM stdin;
\.

--
-- Name: source_reads source_reads_design_id_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.source_reads
    ADD CONSTRAINT source_reads_design_id_key UNIQUE (design, id);

--
-- Name: source_reads source_reads_pkey; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.source_reads
    ADD CONSTRAINT source_reads_pkey PRIMARY KEY (id);

--
-- Name: source_reads_connection; Type: INDEX; Schema: cortex; Owner: cortex_owner
--

CREATE INDEX source_reads_connection ON cortex.source_reads USING btree (connection);

--
-- Name: source_reads_one_running; Type: INDEX; Schema: cortex; Owner: cortex_owner
--

CREATE UNIQUE INDEX source_reads_one_running ON cortex.source_reads USING btree (connection) WHERE (outcome = 'running'::text);

--
-- Name: source_reads_scope; Type: INDEX; Schema: cortex; Owner: cortex_owner
--

CREATE INDEX source_reads_scope ON cortex.source_reads USING btree (scope);

--
-- Name: source_reads_turn; Type: INDEX; Schema: cortex; Owner: cortex_owner
--

CREATE INDEX source_reads_turn ON cortex.source_reads USING btree (design, turn);

--
-- Name: source_reads source_reads_connection_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.source_reads
    ADD CONSTRAINT source_reads_connection_fkey FOREIGN KEY (connection) REFERENCES cortex.workspace_connections(id) ON DELETE SET NULL;

--
-- Name: source_reads source_reads_design_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.source_reads
    ADD CONSTRAINT source_reads_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: source_reads source_reads_design_turn_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.source_reads
    ADD CONSTRAINT source_reads_design_turn_fkey FOREIGN KEY (design, turn) REFERENCES cortex.turns(design, id) DEFERRABLE INITIALLY DEFERRED;

--
-- Name: source_reads source_reads_scope_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.source_reads
    ADD CONSTRAINT source_reads_scope_fkey FOREIGN KEY (scope) REFERENCES cortex.read_scopes(id) ON DELETE SET NULL;

--
-- Name: source_reads everyone; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY everyone ON cortex.source_reads TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

--
-- Name: source_reads own_engine; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY own_engine ON cortex.source_reads USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

--
-- Name: source_reads; Type: ROW SECURITY; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE cortex.source_reads ENABLE ROW LEVEL SECURITY;

--
-- Name: TABLE source_reads; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT SELECT,INSERT ON TABLE cortex.source_reads TO cortex_service;
GRANT SELECT ON TABLE cortex.source_reads TO cortex_agent;
GRANT SELECT ON TABLE cortex.source_reads TO cortex_reader;
GRANT REFERENCES ON TABLE cortex.source_reads TO insight_owner;
GRANT REFERENCES ON TABLE cortex.source_reads TO knowledge_owner;
GRANT REFERENCES ON TABLE cortex.source_reads TO ui_owner;
GRANT REFERENCES ON TABLE cortex.source_reads TO engine_mysql_owner;

--
-- Name: COLUMN source_reads.turn; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT UPDATE(turn) ON TABLE cortex.source_reads TO cortex_service;

--
-- Name: COLUMN source_reads.ended_at; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT UPDATE(ended_at) ON TABLE cortex.source_reads TO cortex_service;

--
-- Name: COLUMN source_reads.outcome; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT UPDATE(outcome) ON TABLE cortex.source_reads TO cortex_service;

--
-- Name: COLUMN source_reads.source_version; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT UPDATE(source_version) ON TABLE cortex.source_reads TO cortex_service;

--
-- Name: COLUMN source_reads.flavor; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT UPDATE(flavor) ON TABLE cortex.source_reads TO cortex_service;

--
-- Name: COLUMN source_reads.source_identity; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT UPDATE(source_identity) ON TABLE cortex.source_reads TO cortex_service;

--
-- Name: COLUMN source_reads.objects; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT UPDATE(objects) ON TABLE cortex.source_reads TO cortex_service;

--
-- Name: COLUMN source_reads.statements; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT UPDATE(statements) ON TABLE cortex.source_reads TO cortex_service;

--
-- Name: COLUMN source_reads.error; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT UPDATE(error) ON TABLE cortex.source_reads TO cortex_service;

