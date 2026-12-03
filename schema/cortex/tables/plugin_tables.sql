--
-- Name: plugin_tables; Type: TABLE; Schema: cortex; Owner: cortex_owner
--

CREATE TABLE cortex.plugin_tables (
    plugin text NOT NULL,
    name text NOT NULL,
    extends text,
    comment text NOT NULL,
    global boolean DEFAULT false NOT NULL,
    CONSTRAINT plugin_tables_comment_check CHECK ((length(comment) >= 1)),
    CONSTRAINT plugin_tables_extends_check CHECK ((extends = ANY (ARRAY['namespaces'::text, 'objects'::text, 'columns'::text, 'indexes'::text, 'index_parts'::text, 'constraints'::text, 'constraint_columns'::text, 'workspace_connections'::text]))),
    CONSTRAINT plugin_tables_global_extends CHECK (((NOT global) OR (extends IS NULL))),
    CONSTRAINT plugin_tables_name_check CHECK ((name ~ '^[a-z][a-z0-9_]*$'::text))
);


ALTER TABLE cortex.plugin_tables OWNER TO cortex_owner;

--
-- Name: TABLE plugin_tables; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON TABLE cortex.plugin_tables IS 'every table a plugin brings, and the cortex table each extends: how the canvas, the agent and the log find an object''s engine details.';

--
-- Name: COLUMN plugin_tables.plugin; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.plugin_tables.plugin IS 'the plugin that brings it';

--
-- Name: COLUMN plugin_tables.name; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.plugin_tables.name IS 'its name in the plugin''s namespace (tables)';

--
-- Name: COLUMN plugin_tables.extends; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.plugin_tables.extends IS 'the cortex table whose rows it extends, one row each with the same id; NULL for a part of its own (a routine''s parameters)';

--
-- Name: COLUMN plugin_tables.comment; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.plugin_tables.comment IS 'what it holds';

--
-- Name: COLUMN plugin_tables.global; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.plugin_tables.global IS 'true for a table of no design (the engine''s knowledge): keyed by id alone, never fenced or logged per design, read by every plugin''s service account and referenced by every plugin''s owner; false for a design''s or a connection''s';

--
-- Data for Name: plugin_tables; Type: TABLE DATA; Schema: cortex; Owner: cortex_owner
--

COPY cortex.plugin_tables (plugin, name, extends, comment, global) FROM stdin;
insight	link_builds	\N	when a design's links were last worked out, and how many	f
insight	links	\N	one fact an object states about another, read from its body or taken from the model	f
insight	findings	\N	a fact a design's definitions show	f
insight	finding_objects	\N	an object a finding names	f
insight	column_uses	\N	a column as a body uses it	f
insight	routine_steps	\N	a step of a routine's body	f
knowledge	dimensions	\N	what a change can come from, each hard or soft	t
knowledge	builds	\N	every server build the knowledge has met, with its image's digest	t
knowledge	refreshes	\N	one run of the refresher, asked for by a person	t
knowledge	stage_runs	\N	one stage of one refresh, on one build or none	t
knowledge	verifications	\N	one self-check of one stage run, passed or failed	t
knowledge	subject_kinds	\N	the kinds of thing an engine's facts are about	t
knowledge	subjects	\N	one thing facts are about, as the engine names it	t
knowledge	subject_categories	\N	what a subject governs, our grouping	t
knowledge	sources	\N	one document or source file read as evidence	t
knowledge	passages	\N	one passage of a source, with its embedding where vectors are on	t
knowledge	harvests	\N	one sweep of one kind on one build, and whether it was complete	t
knowledge	probes	\N	one test run on every build, kept as data	t
knowledge	probe_runs	\N	one run of one probe on one subject on one build, with the server's answer	t
knowledge	traits	\N	a design column a rule may test	t
knowledge	rules	\N	one rule of an engine, as a row	t
knowledge	rule_fact_conditions	\N	a rule's condition on a fact across the move	t
knowledge	rule_trait_conditions	\N	a rule's condition on a design's object	t
knowledge	rule_move_conditions	\N	a rule's condition on the move itself	t
knowledge	rule_evidence	\N	what a rule rests on	t
knowledge	rule_crossings	\N	one rule leading into another dimension	t
knowledge	hops	\N	one move between two version lines, by one method	t
ui	categories	\N	a category a person makes on the map	f
ui	category_members	\N	an object in a category	f
mysql	instances	namespaces	the MySQL server a design is of: its top namespace	f
mysql	databases	namespaces	a database of the server	f
mysql	tables	objects	a table and its table options	f
mysql	columns	columns	what MySQL says of a column beyond the cortex	f
mysql	indexes	indexes	what MySQL says of an index beyond the cortex	f
mysql	index_parts	index_parts	the prefix length of an index part	f
mysql	partitionings	objects	how a table is partitioned	f
mysql	partitions	\N	the partitions and subpartitions of a table	f
mysql	views	objects	a view	f
mysql	routines	objects	a stored procedure or function	f
mysql	routine_parameters	\N	the parameters of a procedure or function	f
mysql	triggers	objects	a trigger	f
mysql	events	objects	a scheduled event	f
mysql	tablespaces	objects	a general tablespace	f
mysql	spatial_reference_systems	objects	a spatial reference system made on the server	f
mysql	libraries	objects	a JavaScript library	f
mysql	accounts	objects	an account or a role	f
mysql	role_grants	\N	a role granted to an account or role	f
mysql	privileges	\N	a privilege granted to an account or role	f
mysql	servers	objects	a server a FEDERATED table connects through	f
mysql	resource_groups	objects	a resource group made on the server	f
mysql	components	objects	a component installed on the server	f
mysql	loadable_functions	objects	a loadable function installed on the server	f
mysql	compression_dictionaries	objects	a Percona Server compression dictionary	f
mysql	connections	workspace_connections	MySQL's connection to a server: where it is and how this app signs in, never a secret	f
mysql	k_variables_at	\N	a system variable as of one build: defaults, scope, range, and whether it changes while the server runs, proven by probe	t
mysql	k_privileges_at	\N	a privilege as of one build, as SHOW PRIVILEGES lists it	t
mysql	k_keywords_at	\N	a word as of one build, reserved or not	t
mysql	k_charsets_at	\N	a character set as of one build	t
mysql	k_collations_at	\N	a collation as of one build	t
mysql	k_storage_engines_at	\N	a storage engine as of one build	t
mysql	k_plugins_at	\N	a server plugin as of one build	t
mysql	k_sql_mode_flags_at	\N	a sql_mode flag as of one build	t
mysql	k_errors_at	\N	a server error as of one build	t
mysql	k_functions_at	\N	a function as of one build	t
mysql	k_types_at	\N	a data type as of one build	t
mysql	k_components_at	\N	a server component as of one build	t
mysql	k_status_variables_at	\N	a status variable as of one build	t
mysql	k_accounts_at	\N	an account a fresh server of one build ships with	t
mysql	k_time_zones_at	\N	a named time zone as of one build, loaded or not	t
mysql	k_limits_at	\N	a hard limit as of one build, proven at and past it	t
mysql	k_syntax_at	\N	a statement or clause as of one build, accepted or refused, and its effect	t
mysql	k_catalog_columns_at	\N	a column of the server's own catalog as of one build	t
mysql	k_help_topics_at	\N	a topic of the server's own help as of one build	t
mysql	k_ps_setup_at	\N	a performance_schema setup entry as of one build	t
mysql	k_costs_at	\N	an optimizer cost constant as of one build	t
mysql	k_innodb_metrics_at	\N	an InnoDB metric as of one build	t
mysql	k_stopwords_at	\N	a word of InnoDB's default full-text stopwords as of one build	t
mysql	k_spatial_systems_at	\N	a spatial reference system the build ships	t
mysql	k_units_at	\N	a unit of measure as of one build	t
mysql	k_optimizer_switches_at	\N	an optimizer_switch flag as of one build	t
mysql	k_builtin_routines_at	\N	a routine a fresh server ships in sys or mysql as of one build	t
mysql	k_sys_config_at	\N	a setting of the sys schema as of one build	t
mysql	k_account_grants_at	\N	a grant a fresh server holds as of one build	t
mysql	k_startup_options_at	\N	a command-line option of one build's server	t
mysql	plugins	objects	a plugin installed on the instance	f
mysql	histograms	\N	a column's histogram as asked for	f
mysql	replication_channels	\N	a replication channel of the instance	f
mysql	replication_filters	\N	a replication filter of the instance	f
mysql	replication_failover_sources	\N	a source or managed group a channel fails over to	f
mysql	group_replication_actions	\N	an action a group replication member takes	f
\.

--
-- Name: plugin_tables plugin_tables_pkey; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.plugin_tables
    ADD CONSTRAINT plugin_tables_pkey PRIMARY KEY (plugin, name);

--
-- Name: plugin_tables plugin_tables_plugin_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.plugin_tables
    ADD CONSTRAINT plugin_tables_plugin_fkey FOREIGN KEY (plugin) REFERENCES cortex.plugins(id) ON DELETE CASCADE;

--
-- Name: TABLE plugin_tables; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT SELECT ON TABLE cortex.plugin_tables TO cortex_service;
GRANT SELECT ON TABLE cortex.plugin_tables TO cortex_agent;
GRANT SELECT ON TABLE cortex.plugin_tables TO cortex_reader;
GRANT SELECT ON TABLE cortex.plugin_tables TO insight_owner;
GRANT SELECT ON TABLE cortex.plugin_tables TO knowledge_owner;
GRANT SELECT ON TABLE cortex.plugin_tables TO ui_owner;
GRANT SELECT ON TABLE cortex.plugin_tables TO engine_mysql_owner;

