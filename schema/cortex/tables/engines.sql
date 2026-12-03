--
-- Name: engines; Type: TABLE; Schema: cortex; Owner: cortex_owner
--

CREATE TABLE cortex.engines (
    id text NOT NULL,
    plugin text NOT NULL,
    name text NOT NULL,
    CONSTRAINT engines_id_check CHECK ((id ~ '^[a-z][a-z0-9_]*$'::text)),
    CONSTRAINT engines_name_check CHECK ((length(name) >= 1))
);


ALTER TABLE cortex.engines OWNER TO cortex_owner;

--
-- Name: TABLE engines; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON TABLE cortex.engines IS 'the databases designs are made for, each brought by its plugin.';

--
-- Name: COLUMN engines.id; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.engines.id IS 'as the registry knows it (mysql)';

--
-- Name: COLUMN engines.plugin; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.engines.plugin IS 'the plugin that brings it';

--
-- Name: COLUMN engines.name; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.engines.name IS 'as people say it (MySQL)';

--
-- Data for Name: engines; Type: TABLE DATA; Schema: cortex; Owner: cortex_owner
--

COPY cortex.engines (id, plugin, name) FROM stdin;
mysql	mysql	MySQL
\.

--
-- Name: engines engines_pkey; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.engines
    ADD CONSTRAINT engines_pkey PRIMARY KEY (id);

--
-- Name: engines engines_plugin_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.engines
    ADD CONSTRAINT engines_plugin_fkey FOREIGN KEY (plugin) REFERENCES cortex.plugins(id) ON DELETE CASCADE;

--
-- Name: TABLE engines; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT SELECT ON TABLE cortex.engines TO cortex_service;
GRANT SELECT ON TABLE cortex.engines TO cortex_agent;
GRANT SELECT ON TABLE cortex.engines TO cortex_reader;
GRANT REFERENCES ON TABLE cortex.engines TO insight_owner;
GRANT SELECT ON TABLE cortex.engines TO insight_service;
GRANT REFERENCES ON TABLE cortex.engines TO knowledge_owner;
GRANT SELECT ON TABLE cortex.engines TO knowledge_service;
GRANT REFERENCES ON TABLE cortex.engines TO ui_owner;
GRANT SELECT ON TABLE cortex.engines TO ui_service;
GRANT REFERENCES ON TABLE cortex.engines TO engine_mysql_owner;
GRANT SELECT ON TABLE cortex.engines TO engine_mysql_service;

