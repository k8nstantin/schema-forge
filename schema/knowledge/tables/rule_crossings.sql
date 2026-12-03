--
-- Name: rule_crossings; Type: TABLE; Schema: knowledge; Owner: knowledge_owner
--

CREATE TABLE knowledge.rule_crossings (
    id uuid DEFAULT uuidv7() NOT NULL,
    rule uuid NOT NULL,
    leads_to uuid NOT NULL,
    why text NOT NULL,
    CONSTRAINT rule_crossings_check CHECK ((rule <> leads_to)),
    CONSTRAINT rule_crossings_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT rule_crossings_why_check CHECK ((length(why) >= 1))
);


ALTER TABLE knowledge.rule_crossings OWNER TO knowledge_owner;

--
-- Name: TABLE rule_crossings; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON TABLE knowledge.rule_crossings IS 'one rule leading into another dimension (a version moved by dump and load starts a fresh server, so the scheduling rule over its defaults applies too), so an answer follows a consequence across the teeth.';

--
-- Name: COLUMN rule_crossings.id; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.rule_crossings.id IS 'a UUIDv7 made with its row';

--
-- Name: COLUMN rule_crossings.rule; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.rule_crossings.rule IS 'the rule that leads';

--
-- Name: COLUMN rule_crossings.leads_to; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.rule_crossings.leads_to IS 'the rule it leads into';

--
-- Name: COLUMN rule_crossings.why; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.rule_crossings.why IS 'why, in one sentence (a dump and load starts a fresh server, whose defaults then apply)';

--
-- Data for Name: rule_crossings; Type: TABLE DATA; Schema: knowledge; Owner: knowledge_owner
--

COPY knowledge.rule_crossings (id, rule, leads_to, why) FROM stdin;
\.

--
-- Name: rule_crossings rule_crossings_pkey; Type: CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.rule_crossings
    ADD CONSTRAINT rule_crossings_pkey PRIMARY KEY (id);

--
-- Name: rule_crossings rule_crossings_rule_leads_to_key; Type: CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.rule_crossings
    ADD CONSTRAINT rule_crossings_rule_leads_to_key UNIQUE (rule, leads_to);

--
-- Name: rule_crossings rule_crossings_leads_to_fkey; Type: FK CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.rule_crossings
    ADD CONSTRAINT rule_crossings_leads_to_fkey FOREIGN KEY (leads_to) REFERENCES knowledge.rules(id) ON DELETE CASCADE;

--
-- Name: rule_crossings rule_crossings_rule_fkey; Type: FK CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.rule_crossings
    ADD CONSTRAINT rule_crossings_rule_fkey FOREIGN KEY (rule) REFERENCES knowledge.rules(id) ON DELETE CASCADE;

--
-- Name: TABLE rule_crossings; Type: ACL; Schema: knowledge; Owner: knowledge_owner
--

GRANT SELECT ON TABLE knowledge.rule_crossings TO cortex_service;
GRANT SELECT ON TABLE knowledge.rule_crossings TO cortex_agent;
GRANT SELECT ON TABLE knowledge.rule_crossings TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE knowledge.rule_crossings TO knowledge_service;
GRANT INSERT,DELETE,UPDATE ON TABLE knowledge.rule_crossings TO cortex_owner;
GRANT SELECT,REFERENCES ON TABLE knowledge.rule_crossings TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.rule_crossings TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.rule_crossings TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.rule_crossings TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.rule_crossings TO ui_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.rule_crossings TO engine_mysql_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.rule_crossings TO engine_mysql_service;
RESET SESSION AUTHORIZATION;

