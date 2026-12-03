--
-- Name: row_changes; Type: TABLE; Schema: cortex; Owner: cortex_owner
--

CREATE TABLE cortex.row_changes (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    operation uuid NOT NULL,
    tab text NOT NULL,
    row_id uuid NOT NULL,
    action text NOT NULL,
    before jsonb,
    after jsonb,
    CONSTRAINT row_changes_action_check CHECK ((action = ANY (ARRAY['insert'::text, 'update'::text, 'delete'::text]))),
    CONSTRAINT row_changes_check CHECK ((((before IS NULL) = (action = 'insert'::text)) AND ((after IS NULL) = (action = 'delete'::text)))),
    CONSTRAINT row_changes_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT row_changes_tab_check CHECK ((tab ~ '^[a-z][a-z0-9_]*\.[a-z][a-z0-9_]*$'::text))
);


ALTER TABLE cortex.row_changes OWNER TO cortex_owner;

--
-- Name: TABLE row_changes; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON TABLE cortex.row_changes IS 'the log: every row an operation inserted, updated or deleted in any table of the model or a plugin, with its values before and after; written only by the trigger cortex.log_row, never by a person, the app or the agent.';

--
-- Name: COLUMN row_changes.id; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.row_changes.id IS 'a UUIDv7 made with its row: the log reads in this order';

--
-- Name: COLUMN row_changes.design; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.row_changes.design IS 'the design';

--
-- Name: COLUMN row_changes.operation; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.row_changes.operation IS 'the operation that changed the row';

--
-- Name: COLUMN row_changes.tab; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.row_changes.tab IS 'the table changed, with its namespace (engine_mysql.tables)';

--
-- Name: COLUMN row_changes.row_id; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.row_changes.row_id IS 'the row''s id';

--
-- Name: COLUMN row_changes.action; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.row_changes.action IS 'what was done to it';

--
-- Name: COLUMN row_changes.before; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.row_changes.before IS 'the row before, every column; NULL for an insert';

--
-- Name: COLUMN row_changes.after; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.row_changes.after IS 'the row after, every column; NULL for a delete';

--
-- Data for Name: row_changes; Type: TABLE DATA; Schema: cortex; Owner: cortex_owner
--

COPY cortex.row_changes (id, design, operation, tab, row_id, action, before, after) FROM stdin;
\.

--
-- Name: row_changes row_changes_design_id_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.row_changes
    ADD CONSTRAINT row_changes_design_id_key UNIQUE (design, id);

--
-- Name: row_changes row_changes_pkey; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.row_changes
    ADD CONSTRAINT row_changes_pkey PRIMARY KEY (id);

--
-- Name: row_changes_operation; Type: INDEX; Schema: cortex; Owner: cortex_owner
--

CREATE INDEX row_changes_operation ON cortex.row_changes USING btree (design, operation);

--
-- Name: row_changes_row; Type: INDEX; Schema: cortex; Owner: cortex_owner
--

CREATE INDEX row_changes_row ON cortex.row_changes USING btree (design, row_id);

--
-- Name: row_changes row_changes_design_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.row_changes
    ADD CONSTRAINT row_changes_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: row_changes row_changes_design_operation_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.row_changes
    ADD CONSTRAINT row_changes_design_operation_fkey FOREIGN KEY (design, operation) REFERENCES cortex.operations(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: row_changes everyone; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY everyone ON cortex.row_changes TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

--
-- Name: row_changes own_engine; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY own_engine ON cortex.row_changes USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

--
-- Name: row_changes; Type: ROW SECURITY; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE cortex.row_changes ENABLE ROW LEVEL SECURITY;

--
-- Name: TABLE row_changes; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT SELECT ON TABLE cortex.row_changes TO cortex_service;
GRANT SELECT ON TABLE cortex.row_changes TO cortex_agent;
GRANT SELECT ON TABLE cortex.row_changes TO cortex_reader;

