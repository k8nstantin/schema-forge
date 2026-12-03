--
-- Name: read_scope_kinds; Type: TABLE; Schema: cortex; Owner: cortex_owner
--

CREATE TABLE cortex.read_scope_kinds (
    id uuid DEFAULT uuidv7() NOT NULL,
    scope uuid NOT NULL,
    kind text NOT NULL,
    CONSTRAINT read_scope_kinds_id_check CHECK ((uuid_extract_version(id) = 7))
);


ALTER TABLE cortex.read_scope_kinds OWNER TO cortex_owner;

--
-- Name: TABLE read_scope_kinds; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON TABLE cortex.read_scope_kinds IS 'the kinds a choice reads; none: every kind';

--
-- Name: COLUMN read_scope_kinds.id; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.read_scope_kinds.id IS 'a UUIDv7 made with its row';

--
-- Name: COLUMN read_scope_kinds.scope; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.read_scope_kinds.scope IS 'the choice';

--
-- Name: COLUMN read_scope_kinds.kind; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.read_scope_kinds.kind IS 'a kind, as cortex.object_kinds names it (mysql/table)';

--
-- Data for Name: read_scope_kinds; Type: TABLE DATA; Schema: cortex; Owner: cortex_owner
--

COPY cortex.read_scope_kinds (id, scope, kind) FROM stdin;
\.

--
-- Name: read_scope_kinds read_scope_kinds_pkey; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.read_scope_kinds
    ADD CONSTRAINT read_scope_kinds_pkey PRIMARY KEY (id);

--
-- Name: read_scope_kinds read_scope_kinds_scope_kind_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.read_scope_kinds
    ADD CONSTRAINT read_scope_kinds_scope_kind_key UNIQUE (scope, kind);

--
-- Name: read_scope_kinds check_read_scope_part; Type: TRIGGER; Schema: cortex; Owner: cortex_owner
--

CREATE CONSTRAINT TRIGGER check_read_scope_part AFTER INSERT OR UPDATE ON cortex.read_scope_kinds DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION cortex.check_read_scope_part();

--
-- Name: read_scope_kinds read_scope_kinds_kind_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.read_scope_kinds
    ADD CONSTRAINT read_scope_kinds_kind_fkey FOREIGN KEY (kind) REFERENCES cortex.object_kinds(id);

--
-- Name: read_scope_kinds read_scope_kinds_scope_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.read_scope_kinds
    ADD CONSTRAINT read_scope_kinds_scope_fkey FOREIGN KEY (scope) REFERENCES cortex.read_scopes(id) ON DELETE CASCADE;

--
-- Name: TABLE read_scope_kinds; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT SELECT,INSERT ON TABLE cortex.read_scope_kinds TO cortex_service;
GRANT SELECT ON TABLE cortex.read_scope_kinds TO cortex_agent;
GRANT SELECT ON TABLE cortex.read_scope_kinds TO cortex_reader;

