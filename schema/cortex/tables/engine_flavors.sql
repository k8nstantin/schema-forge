--
-- Name: engine_flavors; Type: TABLE; Schema: cortex; Owner: cortex_owner
--

CREATE TABLE cortex.engine_flavors (
    id text NOT NULL,
    engine text NOT NULL,
    flavor text NOT NULL,
    name text NOT NULL,
    refuses jsonb DEFAULT '{}'::jsonb NOT NULL,
    options jsonb DEFAULT '{}'::jsonb NOT NULL,
    sources jsonb DEFAULT '[]'::jsonb NOT NULL,
    CONSTRAINT engine_flavors_check CHECK ((id = ((engine || '/'::text) || flavor))),
    CONSTRAINT engine_flavors_flavor_check CHECK ((flavor ~ '^[a-z][a-z0-9_]*$'::text)),
    CONSTRAINT engine_flavors_name_check CHECK ((length(name) >= 1)),
    CONSTRAINT engine_flavors_options_check CHECK ((jsonb_typeof(options) = 'object'::text)),
    CONSTRAINT engine_flavors_refuses_check CHECK ((jsonb_typeof(refuses) = 'object'::text)),
    CONSTRAINT engine_flavors_sources_check CHECK ((jsonb_typeof(sources) = 'array'::text))
);


ALTER TABLE cortex.engine_flavors OWNER TO cortex_owner;

--
-- Name: TABLE engine_flavors; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON TABLE cortex.engine_flavors IS 'the flavors of each engine a design may be made for: the engine itself, and each fork or managed service that is a subset of it (Percona Server, Cloud SQL, RDS, Aurora, AlloyDB), with what each refuses and the options it adds, declared by its plugin and checked by it.';

--
-- Name: COLUMN engine_flavors.id; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.engine_flavors.id IS '<engine>/<flavor>: mysql/aurora';

--
-- Name: COLUMN engine_flavors.engine; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.engine_flavors.engine IS 'the engine it is a flavor of';

--
-- Name: COLUMN engine_flavors.flavor; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.engine_flavors.flavor IS 'as the plugin names it; the engine''s own is named as the engine (mysql)';

--
-- Name: COLUMN engine_flavors.name; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.engine_flavors.name IS 'as people say it (Amazon Aurora MySQL)';

--
-- Name: COLUMN engine_flavors.refuses; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.engine_flavors.refuses IS 'what a design of it may not hold, by what the plugin checks: {"engines": ["MyISAM"], "kinds": ["resource_group"], "privileges": ["SUPER"]}';

--
-- Name: COLUMN engine_flavors.options; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.engine_flavors.options IS 'the flavor_options keys it adds, by table, each with its JSON type: {"tables": {"compression_dictionary": "string"}}';

--
-- Name: COLUMN engine_flavors.sources; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.engine_flavors.sources IS 'the documentation pages its facts come from';

--
-- Data for Name: engine_flavors; Type: TABLE DATA; Schema: cortex; Owner: cortex_owner
--

COPY cortex.engine_flavors (id, engine, flavor, name, refuses, options, sources) FROM stdin;
mysql/mysql	mysql	mysql	MySQL	{"kinds": ["compression_dictionary"]}	{}	["https://dev.mysql.com/doc/"]
mysql/percona	mysql	percona	Percona Server for MySQL	{"versions": ["9.7"]}	{}	["https://docs.percona.com/percona-server/8.4/", "https://docs.percona.com/percona-server/8.0/compressed-columns.html"]
mysql/rds	mysql	rds	Amazon RDS for MySQL	{"kinds": ["compression_dictionary"], "table_options": ["compression"], "database_names": ["InnoDB"]}	{}	["https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/MySQL.KnownIssuesAndLimitations.html"]
mysql/cloudsql	mysql	cloudsql	Cloud SQL for MySQL	{"kinds": ["compression_dictionary", "loadable_function"], "engines": ["MyISAM", "MRG_MYISAM", "MEMORY", "FEDERATED", "ARCHIVE", "CSV", "BLACKHOLE"], "versions": ["9.7"], "privileges": ["SUPER", "FILE", "TRANSACTION_GTID_TAG", "TELEMETRY_LOG_ADMIN"]}	{}	["https://docs.cloud.google.com/sql/docs/mysql/features"]
mysql/aurora	mysql	aurora	Amazon Aurora MySQL	{"kinds": ["compression_dictionary", "resource_group"], "engines": ["MyISAM", "MRG_MYISAM", "MEMORY", "FEDERATED", "ARCHIVE", "CSV", "BLACKHOLE"], "versions": ["5.7", "8.4", "9.7"]}	{}	["https://docs.aws.amazon.com/AmazonRDS/latest/AuroraUserGuide/AuroraMySQL.Compare-80-v3.html", "https://docs.aws.amazon.com/AmazonRDS/latest/AuroraUserGuide/AuroraMySQL.Migrating.ExtMySQL.Prechecks.html"]
\.

--
-- Name: engine_flavors engine_flavors_engine_flavor_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.engine_flavors
    ADD CONSTRAINT engine_flavors_engine_flavor_key UNIQUE (engine, flavor);

--
-- Name: engine_flavors engine_flavors_pkey; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.engine_flavors
    ADD CONSTRAINT engine_flavors_pkey PRIMARY KEY (id);

--
-- Name: engine_flavors engine_flavors_engine_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.engine_flavors
    ADD CONSTRAINT engine_flavors_engine_fkey FOREIGN KEY (engine) REFERENCES cortex.engines(id) ON DELETE CASCADE;

--
-- Name: TABLE engine_flavors; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT SELECT ON TABLE cortex.engine_flavors TO cortex_service;
GRANT SELECT ON TABLE cortex.engine_flavors TO cortex_agent;
GRANT SELECT ON TABLE cortex.engine_flavors TO cortex_reader;
GRANT REFERENCES ON TABLE cortex.engine_flavors TO insight_owner;
GRANT SELECT ON TABLE cortex.engine_flavors TO insight_service;
GRANT REFERENCES ON TABLE cortex.engine_flavors TO knowledge_owner;
GRANT SELECT ON TABLE cortex.engine_flavors TO knowledge_service;
GRANT REFERENCES ON TABLE cortex.engine_flavors TO ui_owner;
GRANT SELECT ON TABLE cortex.engine_flavors TO ui_service;
GRANT REFERENCES ON TABLE cortex.engine_flavors TO engine_mysql_owner;
GRANT SELECT ON TABLE cortex.engine_flavors TO engine_mysql_service;

