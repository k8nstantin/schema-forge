--
-- Name: dimensions; Type: TABLE; Schema: knowledge; Owner: knowledge_owner
--

CREATE TABLE knowledge.dimensions (
    id uuid DEFAULT uuidv7() NOT NULL,
    key text NOT NULL,
    family text NOT NULL,
    name text NOT NULL,
    reach text NOT NULL,
    "position" integer NOT NULL,
    CONSTRAINT dimensions_family_check CHECK ((family = ANY (ARRAY['server'::text, 'schema'::text, 'combined'::text]))),
    CONSTRAINT dimensions_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT dimensions_key_check CHECK ((key ~ '^[a-z][a-z_]*(\.[a-z][a-z_]*)?$'::text)),
    CONSTRAINT dimensions_name_check CHECK ((length(name) >= 1)),
    CONSTRAINT dimensions_position_check CHECK (("position" >= 1)),
    CONSTRAINT dimensions_reach_check CHECK ((reach = ANY (ARRAY['hard'::text, 'soft'::text])))
);


ALTER TABLE knowledge.dimensions OWNER TO knowledge_owner;

--
-- Name: TABLE dimensions; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON TABLE knowledge.dimensions IS 'what a change can come from (the whale''s teeth): a server''s version, its settings, its accounts, a change to an object, another server; each hard (across versions of one engine) or soft (across flavors or engines), engine-neutral, seeded by the knowledge owner.';

--
-- Name: COLUMN dimensions.id; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.dimensions.id IS 'a UUIDv7 made with its row';

--
-- Name: COLUMN dimensions.key; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.dimensions.key IS 'as rules and the screens name it (server.version, schema.change)';

--
-- Name: COLUMN dimensions.family; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.dimensions.family IS 'server: what the server is and how it is set; schema: what a design holds; combined: several at once';

--
-- Name: COLUMN dimensions.name; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.dimensions.name IS 'as people say it (Upgrade or downgrade)';

--
-- Name: COLUMN dimensions.reach; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.dimensions.reach IS 'hard: across versions of one engine, in scope now; soft: across flavors or engines, later';

--
-- Name: COLUMN dimensions."position"; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.dimensions."position" IS 'its place in the list the screens show';

--
-- Data for Name: dimensions; Type: TABLE DATA; Schema: knowledge; Owner: knowledge_owner
--

COPY knowledge.dimensions (id, key, family, name, reach, "position") FROM stdin;
\.

--
-- Name: dimensions dimensions_key_key; Type: CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.dimensions
    ADD CONSTRAINT dimensions_key_key UNIQUE (key);

--
-- Name: dimensions dimensions_pkey; Type: CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.dimensions
    ADD CONSTRAINT dimensions_pkey PRIMARY KEY (id);

--
-- Name: dimensions dimensions_position_key; Type: CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.dimensions
    ADD CONSTRAINT dimensions_position_key UNIQUE ("position");

--
-- Name: TABLE dimensions; Type: ACL; Schema: knowledge; Owner: knowledge_owner
--

GRANT SELECT ON TABLE knowledge.dimensions TO cortex_service;
GRANT SELECT ON TABLE knowledge.dimensions TO cortex_agent;
GRANT SELECT ON TABLE knowledge.dimensions TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE knowledge.dimensions TO knowledge_service;
GRANT INSERT,DELETE,UPDATE ON TABLE knowledge.dimensions TO cortex_owner;
GRANT SELECT,REFERENCES ON TABLE knowledge.dimensions TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.dimensions TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.dimensions TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.dimensions TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.dimensions TO ui_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.dimensions TO engine_mysql_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.dimensions TO engine_mysql_service;
RESET SESSION AUTHORIZATION;

