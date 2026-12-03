--
-- Name: object_activity; Type: TABLE; Schema: cortex; Owner: cortex_owner
--

CREATE TABLE cortex.object_activity (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    read uuid NOT NULL,
    object uuid NOT NULL,
    reads bigint,
    inserts bigint,
    updates bigint,
    deletes bigint,
    executions bigint,
    since timestamp with time zone,
    CONSTRAINT object_activity_deletes_check CHECK ((deletes >= 0)),
    CONSTRAINT object_activity_executions_check CHECK ((executions >= 0)),
    CONSTRAINT object_activity_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT object_activity_inserts_check CHECK ((inserts >= 0)),
    CONSTRAINT object_activity_reads_check CHECK ((reads >= 0)),
    CONSTRAINT object_activity_updates_check CHECK ((updates >= 0))
);


ALTER TABLE cortex.object_activity OWNER TO cortex_owner;

--
-- Name: TABLE object_activity; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON TABLE cortex.object_activity IS 'what an object did since the server''s counters started, read at an extract (the activity layer): a table''s reads and writes, a routine''s executions';

--
-- Name: COLUMN object_activity.id; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.object_activity.id IS 'a UUIDv7 made with its row';

--
-- Name: COLUMN object_activity.design; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.object_activity.design IS 'the design';

--
-- Name: COLUMN object_activity.read; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.object_activity.read IS 'the extract that read it';

--
-- Name: COLUMN object_activity.object; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.object_activity.object IS 'the object';

--
-- Name: COLUMN object_activity.reads; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.object_activity.reads IS 'rows or reads, as the server counts them, for a table; NULL otherwise';

--
-- Name: COLUMN object_activity.inserts; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.object_activity.inserts IS 'rows inserted, for a table';

--
-- Name: COLUMN object_activity.updates; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.object_activity.updates IS 'rows updated, for a table';

--
-- Name: COLUMN object_activity.deletes; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.object_activity.deletes IS 'rows deleted, for a table';

--
-- Name: COLUMN object_activity.executions; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.object_activity.executions IS 'times run, for a routine, a trigger or an event';

--
-- Name: COLUMN object_activity.since; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.object_activity.since IS 'since when the server counted: its start, or its last reset';

--
-- Data for Name: object_activity; Type: TABLE DATA; Schema: cortex; Owner: cortex_owner
--

COPY cortex.object_activity (id, design, read, object, reads, inserts, updates, deletes, executions, since) FROM stdin;
\.

--
-- Name: object_activity object_activity_design_id_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.object_activity
    ADD CONSTRAINT object_activity_design_id_key UNIQUE (design, id);

--
-- Name: object_activity object_activity_pkey; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.object_activity
    ADD CONSTRAINT object_activity_pkey PRIMARY KEY (id);

--
-- Name: object_activity object_activity_read_object_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.object_activity
    ADD CONSTRAINT object_activity_read_object_key UNIQUE (read, object);

--
-- Name: object_activity object_activity_design_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.object_activity
    ADD CONSTRAINT object_activity_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: object_activity object_activity_design_object_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.object_activity
    ADD CONSTRAINT object_activity_design_object_fkey FOREIGN KEY (design, object) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: object_activity object_activity_design_read_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.object_activity
    ADD CONSTRAINT object_activity_design_read_fkey FOREIGN KEY (design, read) REFERENCES cortex.source_reads(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: object_activity everyone; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY everyone ON cortex.object_activity TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

--
-- Name: object_activity; Type: ROW SECURITY; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE cortex.object_activity ENABLE ROW LEVEL SECURITY;

--
-- Name: object_activity own_engine; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY own_engine ON cortex.object_activity USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

--
-- Name: TABLE object_activity; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT SELECT,INSERT ON TABLE cortex.object_activity TO cortex_service;
GRANT SELECT ON TABLE cortex.object_activity TO cortex_agent;
GRANT SELECT ON TABLE cortex.object_activity TO cortex_reader;

