--
-- Name: read_scope_objects; Type: TABLE; Schema: cortex; Owner: cortex_owner
--

CREATE TABLE cortex.read_scope_objects (
    id uuid DEFAULT uuidv7() NOT NULL,
    scope uuid NOT NULL,
    kind text,
    namespace text,
    name text,
    pattern text,
    CONSTRAINT read_scope_objects_check CHECK ((num_nonnulls(name, pattern) = 1)),
    CONSTRAINT read_scope_objects_check1 CHECK (((kind IS NOT NULL) = (name IS NOT NULL))),
    CONSTRAINT read_scope_objects_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT read_scope_objects_name_check CHECK ((length(name) >= 1)),
    CONSTRAINT read_scope_objects_namespace_check CHECK ((length(namespace) >= 1)),
    CONSTRAINT read_scope_objects_pattern_check CHECK ((length(pattern) >= 1))
);


ALTER TABLE cortex.read_scope_objects OWNER TO cortex_owner;

--
-- Name: TABLE read_scope_objects; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON TABLE cortex.read_scope_objects IS 'the objects a choice reads, each by its name or a pattern; none: every object; a whole database is its namespace with the pattern %';

--
-- Name: COLUMN read_scope_objects.id; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.read_scope_objects.id IS 'a UUIDv7 made with its row';

--
-- Name: COLUMN read_scope_objects.scope; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.read_scope_objects.scope IS 'the choice';

--
-- Name: COLUMN read_scope_objects.kind; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.read_scope_objects.kind IS 'the kind of the object named, since a table and a procedure may share a name (mysql/table); NULL with a pattern, which matches every kind chosen';

--
-- Name: COLUMN read_scope_objects.namespace; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.read_scope_objects.namespace IS 'the database that holds it; NULL for an object of the server itself, which no database holds (an account, a role, a tablespace)';

--
-- Name: COLUMN read_scope_objects.name; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.read_scope_objects.name IS 'the object''s name, as the server holds it; exactly one of name and pattern';

--
-- Name: COLUMN read_scope_objects.pattern; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.read_scope_objects.pattern IS 'a LIKE pattern of names; exactly one of name and pattern';

--
-- Data for Name: read_scope_objects; Type: TABLE DATA; Schema: cortex; Owner: cortex_owner
--

COPY cortex.read_scope_objects (id, scope, kind, namespace, name, pattern) FROM stdin;
\.

--
-- Name: read_scope_objects read_scope_objects_pkey; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.read_scope_objects
    ADD CONSTRAINT read_scope_objects_pkey PRIMARY KEY (id);

--
-- Name: read_scope_objects_scope; Type: INDEX; Schema: cortex; Owner: cortex_owner
--

CREATE INDEX read_scope_objects_scope ON cortex.read_scope_objects USING btree (scope);

--
-- Name: read_scope_objects check_read_scope_part; Type: TRIGGER; Schema: cortex; Owner: cortex_owner
--

CREATE CONSTRAINT TRIGGER check_read_scope_part AFTER INSERT OR UPDATE ON cortex.read_scope_objects DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION cortex.check_read_scope_part();

--
-- Name: read_scope_objects read_scope_objects_kind_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.read_scope_objects
    ADD CONSTRAINT read_scope_objects_kind_fkey FOREIGN KEY (kind) REFERENCES cortex.object_kinds(id);

--
-- Name: read_scope_objects read_scope_objects_scope_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.read_scope_objects
    ADD CONSTRAINT read_scope_objects_scope_fkey FOREIGN KEY (scope) REFERENCES cortex.read_scopes(id) ON DELETE CASCADE;

--
-- Name: TABLE read_scope_objects; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT SELECT,INSERT ON TABLE cortex.read_scope_objects TO cortex_service;
GRANT SELECT ON TABLE cortex.read_scope_objects TO cortex_agent;
GRANT SELECT ON TABLE cortex.read_scope_objects TO cortex_reader;

