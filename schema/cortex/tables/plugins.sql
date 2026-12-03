--
-- Name: plugins; Type: TABLE; Schema: cortex; Owner: cortex_owner
--

CREATE TABLE cortex.plugins (
    id text NOT NULL,
    kind text NOT NULL,
    namespace text NOT NULL,
    name text NOT NULL,
    owner text GENERATED ALWAYS AS ((namespace || '_owner'::text)) STORED,
    account text GENERATED ALWAYS AS ((namespace || '_service'::text)) STORED,
    logged boolean DEFAULT true NOT NULL,
    CONSTRAINT plugins_check CHECK (((kind <> 'engine'::text) OR (namespace = ('engine_'::text || id)))),
    CONSTRAINT plugins_check1 CHECK (((kind <> 'core'::text) OR ((id = 'cortex'::text) AND (namespace = 'cortex'::text)))),
    CONSTRAINT plugins_id_check CHECK ((id ~ '^[a-z][a-z0-9_]*$'::text)),
    CONSTRAINT plugins_kind_check CHECK ((kind = ANY (ARRAY['core'::text, 'engine'::text, 'feature'::text]))),
    CONSTRAINT plugins_name_check CHECK ((length(name) >= 1)),
    CONSTRAINT plugins_namespace_check CHECK ((namespace ~ '^[a-z][a-z0-9_]*$'::text))
);


ALTER TABLE cortex.plugins OWNER TO cortex_owner;

--
-- Name: TABLE plugins; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON TABLE cortex.plugins IS 'every plugin of schema_forge, the cortex among them: its kind, its namespace and its two roles, named after its namespace.';

--
-- Name: COLUMN plugins.id; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.plugins.id IS 'as the registry knows it (mysql)';

--
-- Name: COLUMN plugins.kind; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.plugins.kind IS 'core: the cortex; engine: a database''s plugin; feature: one that adds tables of its own';

--
-- Name: COLUMN plugins.namespace; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.plugins.namespace IS 'the PostgreSQL schema its tables are in (engine_mysql)';

--
-- Name: COLUMN plugins.name; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.plugins.name IS 'as people say it (MySQL)';

--
-- Name: COLUMN plugins.owner; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.plugins.owner IS 'the role that owns its namespace, never signing in (engine_mysql_owner)';

--
-- Name: COLUMN plugins.account; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.plugins.account IS 'its service account: the only writer of its namespace, fenced to its engine''s designs (engine_mysql_service)';

--
-- Name: COLUMN plugins.logged; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.plugins.logged IS 'true when every change of its rows is an operation of a turn, logged in cortex.row_changes; false for a derived plugin, whose rows are worked out again from the design (insight), never logged';

--
-- Data for Name: plugins; Type: TABLE DATA; Schema: cortex; Owner: cortex_owner
--

COPY cortex.plugins (id, kind, namespace, name, logged) FROM stdin;
cortex	core	cortex	SchemaForge cortex	t
insight	feature	insight	Insight	f
knowledge	feature	knowledge	Knowledge	f
ui	feature	ui	Canvas	t
mysql	engine	engine_mysql	MySQL	t
\.

--
-- Name: plugins plugins_namespace_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.plugins
    ADD CONSTRAINT plugins_namespace_key UNIQUE (namespace);

--
-- Name: plugins plugins_pkey; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.plugins
    ADD CONSTRAINT plugins_pkey PRIMARY KEY (id);

--
-- Name: TABLE plugins; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT SELECT ON TABLE cortex.plugins TO cortex_service;
GRANT SELECT ON TABLE cortex.plugins TO cortex_agent;
GRANT SELECT ON TABLE cortex.plugins TO cortex_reader;
GRANT SELECT ON TABLE cortex.plugins TO insight_owner;
GRANT SELECT ON TABLE cortex.plugins TO knowledge_owner;
GRANT SELECT ON TABLE cortex.plugins TO ui_owner;
GRANT SELECT ON TABLE cortex.plugins TO engine_mysql_owner;

