--
-- Name: object_kinds; Type: TABLE; Schema: cortex; Owner: cortex_owner
--

CREATE TABLE cortex.object_kinds (
    id text NOT NULL,
    engine text NOT NULL,
    kind text NOT NULL,
    name text NOT NULL,
    has_columns boolean NOT NULL,
    details text,
    "position" numeric NOT NULL,
    since text,
    until text,
    details_plugin text GENERATED ALWAYS AS (
CASE
    WHEN (details IS NULL) THEN NULL::text
    ELSE engine
END) STORED,
    CONSTRAINT object_kinds_check CHECK ((id = ((engine || '/'::text) || kind))),
    CONSTRAINT object_kinds_kind_check CHECK ((kind ~ '^[a-z][a-z0-9_]*$'::text)),
    CONSTRAINT object_kinds_name_check CHECK ((length(name) >= 1)),
    CONSTRAINT object_kinds_position_check CHECK (("position" > (0)::numeric))
);


ALTER TABLE cortex.object_kinds OWNER TO cortex_owner;

--
-- Name: TABLE object_kinds; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON TABLE cortex.object_kinds IS 'the kinds of object each engine has, the versions that have each, and the plugin table that holds each kind''s details; an object of a kind its design''s engine or version lacks cannot be stored.';

--
-- Name: COLUMN object_kinds.id; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.object_kinds.id IS '<engine>/<kind>: mysql/table';

--
-- Name: COLUMN object_kinds.engine; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.object_kinds.engine IS 'the engine';

--
-- Name: COLUMN object_kinds.kind; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.object_kinds.kind IS 'as an object names its kind (table, view, procedure)';

--
-- Name: COLUMN object_kinds.name; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.object_kinds.name IS 'as people say it (Table)';

--
-- Name: COLUMN object_kinds.has_columns; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.object_kinds.has_columns IS 'true when its objects have columns the canvas draws (a table, a view)';

--
-- Name: COLUMN object_kinds.details; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.object_kinds.details IS 'the plugin table that extends its objects (tables); NULL when the cortex says all of it';

--
-- Name: COLUMN object_kinds."position"; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.object_kinds."position" IS 'its place in the engine''s list of kinds';

--
-- Name: COLUMN object_kinds.since; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.object_kinds.since IS 'the first version of the engine that has it (9.7 for a JavaScript library); NULL for every version';

--
-- Name: COLUMN object_kinds.until; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.object_kinds.until IS 'the last version that has it; NULL for every later one';

--
-- Name: COLUMN object_kinds.details_plugin; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.object_kinds.details_plugin IS 'the plugin of its details table: its engine''s';

--
-- Data for Name: object_kinds; Type: TABLE DATA; Schema: cortex; Owner: cortex_owner
--

COPY cortex.object_kinds (id, engine, kind, name, has_columns, details, "position", since, until) FROM stdin;
mysql/table	mysql	table	Table	t	tables	1	\N	\N
mysql/view	mysql	view	View	t	views	2	\N	\N
mysql/procedure	mysql	procedure	Procedure	f	routines	3	\N	\N
mysql/function	mysql	function	Function	f	routines	4	\N	\N
mysql/trigger	mysql	trigger	Trigger	f	triggers	5	\N	\N
mysql/event	mysql	event	Event	f	events	6	\N	\N
mysql/library	mysql	library	JavaScript library	f	libraries	7	9.7	\N
mysql/tablespace	mysql	tablespace	Tablespace	f	tablespaces	8	\N	\N
mysql/spatial_reference_system	mysql	spatial_reference_system	Spatial reference system	f	spatial_reference_systems	9	8.0	\N
mysql/account	mysql	account	Account	f	accounts	10	\N	\N
mysql/role	mysql	role	Role	f	accounts	11	8.0	\N
mysql/server	mysql	server	Server	f	servers	12	\N	\N
mysql/resource_group	mysql	resource_group	Resource group	f	resource_groups	13	8.0	\N
mysql/component	mysql	component	Component	f	components	14	8.0	\N
mysql/loadable_function	mysql	loadable_function	Loadable function	f	loadable_functions	15	\N	\N
mysql/compression_dictionary	mysql	compression_dictionary	Compression dictionary	f	compression_dictionaries	16	\N	\N
mysql/plugin	mysql	plugin	Plugin	f	plugins	17	\N	\N
\.

--
-- Name: object_kinds object_kinds_engine_kind_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.object_kinds
    ADD CONSTRAINT object_kinds_engine_kind_key UNIQUE (engine, kind);

--
-- Name: object_kinds object_kinds_engine_position_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.object_kinds
    ADD CONSTRAINT object_kinds_engine_position_key UNIQUE (engine, "position");

--
-- Name: object_kinds object_kinds_pkey; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.object_kinds
    ADD CONSTRAINT object_kinds_pkey PRIMARY KEY (id);

--
-- Name: object_kinds object_kinds_details_plugin_details_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.object_kinds
    ADD CONSTRAINT object_kinds_details_plugin_details_fkey FOREIGN KEY (details_plugin, details) REFERENCES cortex.plugin_tables(plugin, name) ON DELETE RESTRICT;

--
-- Name: object_kinds object_kinds_engine_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.object_kinds
    ADD CONSTRAINT object_kinds_engine_fkey FOREIGN KEY (engine) REFERENCES cortex.engines(id) ON DELETE CASCADE;

--
-- Name: object_kinds object_kinds_engine_since_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.object_kinds
    ADD CONSTRAINT object_kinds_engine_since_fkey FOREIGN KEY (engine, since) REFERENCES cortex.engine_versions(engine, version);

--
-- Name: object_kinds object_kinds_engine_until_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.object_kinds
    ADD CONSTRAINT object_kinds_engine_until_fkey FOREIGN KEY (engine, until) REFERENCES cortex.engine_versions(engine, version);

--
-- Name: TABLE object_kinds; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT SELECT ON TABLE cortex.object_kinds TO cortex_service;
GRANT SELECT ON TABLE cortex.object_kinds TO cortex_agent;
GRANT SELECT ON TABLE cortex.object_kinds TO cortex_reader;
GRANT REFERENCES ON TABLE cortex.object_kinds TO insight_owner;
GRANT SELECT ON TABLE cortex.object_kinds TO insight_service;
GRANT REFERENCES ON TABLE cortex.object_kinds TO knowledge_owner;
GRANT SELECT ON TABLE cortex.object_kinds TO knowledge_service;
GRANT REFERENCES ON TABLE cortex.object_kinds TO ui_owner;
GRANT SELECT ON TABLE cortex.object_kinds TO ui_service;
GRANT REFERENCES ON TABLE cortex.object_kinds TO engine_mysql_owner;
GRANT SELECT ON TABLE cortex.object_kinds TO engine_mysql_service;

