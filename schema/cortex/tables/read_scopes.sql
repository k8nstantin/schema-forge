--
-- Name: read_scopes; Type: TABLE; Schema: cortex; Owner: cortex_owner
--

CREATE TABLE cortex.read_scopes (
    id uuid DEFAULT uuidv7() NOT NULL,
    connection uuid NOT NULL,
    everything boolean NOT NULL,
    made_at timestamp with time zone DEFAULT now() NOT NULL,
    layers text[] DEFAULT '{definitions}'::text[] NOT NULL,
    CONSTRAINT read_scopes_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT read_scopes_layers_check CHECK (((layers <@ ARRAY['definitions'::text, 'size'::text, 'activity'::text, 'snapshot'::text]) AND ('definitions'::text = ANY (layers))))
);


ALTER TABLE cortex.read_scopes OWNER TO cortex_owner;

--
-- Name: TABLE read_scopes; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON TABLE cortex.read_scopes IS 'a choice of what to read from a connection: everything, or the kinds and objects chosen; never changed, a new choice is a new row';

--
-- Name: COLUMN read_scopes.id; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.read_scopes.id IS 'a UUIDv7 made with its row';

--
-- Name: COLUMN read_scopes.connection; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.read_scopes.connection IS 'the connection it reads';

--
-- Name: COLUMN read_scopes.everything; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.read_scopes.everything IS 'true: every object the engine reads at the server''s version, with no kinds and no objects';

--
-- Name: COLUMN read_scopes.made_at; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.read_scopes.made_at IS 'when it was chosen';

--
-- Name: COLUMN read_scopes.layers; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.read_scopes.layers IS 'what the extract learns: definitions always; size (rows and bytes as the server estimates them), activity (reads and writes since the server started), snapshot (kept so the next extract can draw what grew)';

--
-- Data for Name: read_scopes; Type: TABLE DATA; Schema: cortex; Owner: cortex_owner
--

COPY cortex.read_scopes (id, connection, everything, made_at, layers) FROM stdin;
\.

--
-- Name: read_scopes read_scopes_pkey; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.read_scopes
    ADD CONSTRAINT read_scopes_pkey PRIMARY KEY (id);

--
-- Name: read_scopes_connection; Type: INDEX; Schema: cortex; Owner: cortex_owner
--

CREATE INDEX read_scopes_connection ON cortex.read_scopes USING btree (connection);

--
-- Name: read_scopes read_scopes_connection_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.read_scopes
    ADD CONSTRAINT read_scopes_connection_fkey FOREIGN KEY (connection) REFERENCES cortex.workspace_connections(id) ON DELETE CASCADE;

--
-- Name: TABLE read_scopes; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT SELECT,INSERT ON TABLE cortex.read_scopes TO cortex_service;
GRANT SELECT ON TABLE cortex.read_scopes TO cortex_agent;
GRANT SELECT ON TABLE cortex.read_scopes TO cortex_reader;

