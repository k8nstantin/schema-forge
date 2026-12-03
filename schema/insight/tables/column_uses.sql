--
-- Name: column_uses; Type: TABLE; Schema: insight; Owner: insight_owner
--

CREATE TABLE insight.column_uses (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    "column" uuid NOT NULL,
    object uuid NOT NULL,
    verb text NOT NULL,
    value text,
    line integer NOT NULL,
    statement text NOT NULL,
    "position" integer NOT NULL,
    CONSTRAINT column_uses_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT column_uses_line_check CHECK ((line >= 1)),
    CONSTRAINT column_uses_position_check CHECK (("position" >= 1)),
    CONSTRAINT column_uses_statement_check CHECK ((length(statement) >= 1)),
    CONSTRAINT column_uses_verb_check CHECK ((verb ~ '^[a-z][a-z0-9_]*$'::text))
);


ALTER TABLE insight.column_uses OWNER TO insight_owner;

--
-- Name: TABLE column_uses; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON TABLE insight.column_uses IS 'a column as a body uses it, read from the body: what it sets the column to, what it compares it with, what it filters, orders or groups on; a column''s life is its sets in order';

--
-- Name: COLUMN column_uses.id; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON COLUMN insight.column_uses.id IS 'a UUIDv7 made with its row';

--
-- Name: COLUMN column_uses.design; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON COLUMN insight.column_uses.design IS 'the design';

--
-- Name: COLUMN column_uses."column"; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON COLUMN insight.column_uses."column" IS 'the column used';

--
-- Name: COLUMN column_uses.object; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON COLUMN insight.column_uses.object IS 'the object whose body uses it (a procedure, a trigger, a view, an event)';

--
-- Name: COLUMN column_uses.verb; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON COLUMN insight.column_uses.verb IS 'how, a word of an open vocabulary: sets, reads, compares, filters, orders, groups';

--
-- Name: COLUMN column_uses.value; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON COLUMN insight.column_uses.value IS 'the value it sets or compares with, exactly as written (''X'', 6); NULL where none is written';

--
-- Name: COLUMN column_uses.line; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON COLUMN insight.column_uses.line IS 'the line of the body it is on';

--
-- Name: COLUMN column_uses.statement; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON COLUMN insight.column_uses.statement IS 'the statement it is in, as written';

--
-- Name: COLUMN column_uses."position"; Type: COMMENT; Schema: insight; Owner: insight_owner
--

COMMENT ON COLUMN insight.column_uses."position" IS 'its place among the object''s column uses, in the order read';

--
-- Data for Name: column_uses; Type: TABLE DATA; Schema: insight; Owner: insight_owner
--

COPY insight.column_uses (id, design, "column", object, verb, value, line, statement, "position") FROM stdin;
\.

--
-- Name: column_uses column_uses_design_id_key; Type: CONSTRAINT; Schema: insight; Owner: insight_owner
--

ALTER TABLE ONLY insight.column_uses
    ADD CONSTRAINT column_uses_design_id_key UNIQUE (design, id);

--
-- Name: column_uses column_uses_design_object_position_key; Type: CONSTRAINT; Schema: insight; Owner: insight_owner
--

ALTER TABLE ONLY insight.column_uses
    ADD CONSTRAINT column_uses_design_object_position_key UNIQUE (design, object, "position");

--
-- Name: column_uses column_uses_pkey; Type: CONSTRAINT; Schema: insight; Owner: insight_owner
--

ALTER TABLE ONLY insight.column_uses
    ADD CONSTRAINT column_uses_pkey PRIMARY KEY (id);

--
-- Name: column_uses column_uses_design_column_fkey; Type: FK CONSTRAINT; Schema: insight; Owner: insight_owner
--

ALTER TABLE ONLY insight.column_uses
    ADD CONSTRAINT column_uses_design_column_fkey FOREIGN KEY (design, "column") REFERENCES cortex.columns(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: column_uses column_uses_design_fkey; Type: FK CONSTRAINT; Schema: insight; Owner: insight_owner
--

ALTER TABLE ONLY insight.column_uses
    ADD CONSTRAINT column_uses_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: column_uses column_uses_design_object_fkey; Type: FK CONSTRAINT; Schema: insight; Owner: insight_owner
--

ALTER TABLE ONLY insight.column_uses
    ADD CONSTRAINT column_uses_design_object_fkey FOREIGN KEY (design, object) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: column_uses; Type: ROW SECURITY; Schema: insight; Owner: insight_owner
--

ALTER TABLE insight.column_uses ENABLE ROW LEVEL SECURITY;

--
-- Name: column_uses everyone; Type: POLICY; Schema: insight; Owner: insight_owner
--

CREATE POLICY everyone ON insight.column_uses TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

--
-- Name: column_uses own_engine; Type: POLICY; Schema: insight; Owner: insight_owner
--

CREATE POLICY own_engine ON insight.column_uses USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

--
-- Name: TABLE column_uses; Type: ACL; Schema: insight; Owner: insight_owner
--

GRANT SELECT ON TABLE insight.column_uses TO cortex_service;
GRANT SELECT ON TABLE insight.column_uses TO cortex_agent;
GRANT SELECT ON TABLE insight.column_uses TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE insight.column_uses TO insight_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE insight.column_uses TO cortex_owner;

