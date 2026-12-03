--
-- Name: builds; Type: TABLE; Schema: knowledge; Owner: knowledge_owner
--

CREATE TABLE knowledge.builds (
    id uuid DEFAULT uuidv7() NOT NULL,
    engine_version text NOT NULL,
    flavor text NOT NULL,
    build text NOT NULL,
    image text NOT NULL,
    digest text NOT NULL,
    "position" numeric NOT NULL,
    found_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT builds_build_check CHECK ((build ~ '^[0-9]+(\.[0-9]+)+([.-][0-9A-Za-z]+)*$'::text)),
    CONSTRAINT builds_check CHECK ((split_part(engine_version, '/'::text, 1) = split_part(flavor, '/'::text, 1))),
    CONSTRAINT builds_check1 CHECK (((build = split_part(engine_version, '/'::text, 2)) OR (build ~~ (split_part(engine_version, '/'::text, 2) || '.%'::text)))),
    CONSTRAINT builds_digest_check CHECK ((digest ~ '^sha256:[0-9a-f]{64}$'::text)),
    CONSTRAINT builds_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT builds_image_check CHECK ((length(image) >= 1)),
    CONSTRAINT builds_position_check CHECK (("position" > (0)::numeric))
);


ALTER TABLE knowledge.builds OWNER TO knowledge_owner;

--
-- Name: TABLE builds; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON TABLE knowledge.builds IS 'every server build the knowledge has met, each the official image of one version of one flavor of an engine, with its image''s digest: what every fact, probe run and harvest is of.';

--
-- Name: COLUMN builds.id; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.builds.id IS 'a UUIDv7 made with its row';

--
-- Name: COLUMN builds.engine_version; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.builds.engine_version IS 'the version line it belongs to (mysql/8.0)';

--
-- Name: COLUMN builds.flavor; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.builds.flavor IS 'the flavor (mysql/mysql, mysql/percona)';

--
-- Name: COLUMN builds.build; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.builds.build IS 'as the server names itself in VERSION() (8.0.46)';

--
-- Name: COLUMN builds.image; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.builds.image IS 'the image it was run from (mysql:8.0)';

--
-- Name: COLUMN builds.digest; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.builds.digest IS 'the image''s content digest: a tag that moves to other content is another build';

--
-- Name: COLUMN builds."position"; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.builds."position" IS 'its place among its flavor''s builds, oldest first: builds compare by it';

--
-- Name: COLUMN builds.found_at; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.builds.found_at IS 'when the knowledge first met it';

--
-- Data for Name: builds; Type: TABLE DATA; Schema: knowledge; Owner: knowledge_owner
--

COPY knowledge.builds (id, engine_version, flavor, build, image, digest, "position", found_at) FROM stdin;
\.

--
-- Name: builds builds_digest_key; Type: CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.builds
    ADD CONSTRAINT builds_digest_key UNIQUE (digest);

--
-- Name: builds builds_flavor_build_key; Type: CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.builds
    ADD CONSTRAINT builds_flavor_build_key UNIQUE (flavor, build);

--
-- Name: builds builds_flavor_position_key; Type: CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.builds
    ADD CONSTRAINT builds_flavor_position_key UNIQUE (flavor, "position");

--
-- Name: builds builds_pkey; Type: CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.builds
    ADD CONSTRAINT builds_pkey PRIMARY KEY (id);

--
-- Name: builds builds_engine_version_fkey; Type: FK CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.builds
    ADD CONSTRAINT builds_engine_version_fkey FOREIGN KEY (engine_version) REFERENCES cortex.engine_versions(id);

--
-- Name: builds builds_flavor_fkey; Type: FK CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.builds
    ADD CONSTRAINT builds_flavor_fkey FOREIGN KEY (flavor) REFERENCES cortex.engine_flavors(id);

--
-- Name: TABLE builds; Type: ACL; Schema: knowledge; Owner: knowledge_owner
--

GRANT SELECT ON TABLE knowledge.builds TO cortex_service;
GRANT SELECT ON TABLE knowledge.builds TO cortex_agent;
GRANT SELECT ON TABLE knowledge.builds TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE knowledge.builds TO knowledge_service;
GRANT INSERT,DELETE,UPDATE ON TABLE knowledge.builds TO cortex_owner;
GRANT SELECT,REFERENCES ON TABLE knowledge.builds TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.builds TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.builds TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.builds TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.builds TO ui_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.builds TO engine_mysql_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.builds TO engine_mysql_service;
RESET SESSION AUTHORIZATION;

