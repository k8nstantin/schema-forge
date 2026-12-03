--
-- Name: rule_move_conditions; Type: TABLE; Schema: knowledge; Owner: knowledge_owner
--

CREATE TABLE knowledge.rule_move_conditions (
    id uuid DEFAULT uuidv7() NOT NULL,
    rule uuid NOT NULL,
    grp integer NOT NULL,
    parameter text NOT NULL,
    test text NOT NULL,
    value text NOT NULL,
    CONSTRAINT rule_move_conditions_grp_check CHECK ((grp >= 1)),
    CONSTRAINT rule_move_conditions_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT rule_move_conditions_parameter_check CHECK ((parameter ~ '^[a-z][a-z0-9_]*$'::text)),
    CONSTRAINT rule_move_conditions_test_check CHECK ((test = ANY (ARRAY['equals'::text, 'not_equals'::text, 'in'::text, 'not_in'::text]))),
    CONSTRAINT rule_move_conditions_value_check CHECK ((length(value) >= 1))
);


ALTER TABLE knowledge.rule_move_conditions OWNER TO knowledge_owner;

--
-- Name: TABLE rule_move_conditions; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON TABLE knowledge.rule_move_conditions IS 'a rule''s condition on the move itself (the value a setting goes to, the method of an upgrade, the account dropped); conditions of one group all hold, and any group holding fires the rule.';

--
-- Name: COLUMN rule_move_conditions.id; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.rule_move_conditions.id IS 'a UUIDv7 made with its row';

--
-- Name: COLUMN rule_move_conditions.rule; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.rule_move_conditions.rule IS 'the rule';

--
-- Name: COLUMN rule_move_conditions.grp; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.rule_move_conditions.grp IS 'its group within the rule';

--
-- Name: COLUMN rule_move_conditions.parameter; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.rule_move_conditions.parameter IS 'the move''s parameter (to_value, method, account)';

--
-- Name: COLUMN rule_move_conditions.test; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.rule_move_conditions.test IS 'how it is compared';

--
-- Name: COLUMN rule_move_conditions.value; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.rule_move_conditions.value IS 'the value; for in and not_in, values separated by commas (OFF,DISABLED)';

--
-- Data for Name: rule_move_conditions; Type: TABLE DATA; Schema: knowledge; Owner: knowledge_owner
--

COPY knowledge.rule_move_conditions (id, rule, grp, parameter, test, value) FROM stdin;
\.

--
-- Name: rule_move_conditions rule_move_conditions_pkey; Type: CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.rule_move_conditions
    ADD CONSTRAINT rule_move_conditions_pkey PRIMARY KEY (id);

--
-- Name: rule_move_conditions rule_move_conditions_rule_grp_parameter_test_value_key; Type: CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.rule_move_conditions
    ADD CONSTRAINT rule_move_conditions_rule_grp_parameter_test_value_key UNIQUE (rule, grp, parameter, test, value);

--
-- Name: rule_move_conditions rule_move_conditions_rule_fkey; Type: FK CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.rule_move_conditions
    ADD CONSTRAINT rule_move_conditions_rule_fkey FOREIGN KEY (rule) REFERENCES knowledge.rules(id) ON DELETE CASCADE;

--
-- Name: TABLE rule_move_conditions; Type: ACL; Schema: knowledge; Owner: knowledge_owner
--

GRANT SELECT ON TABLE knowledge.rule_move_conditions TO cortex_service;
GRANT SELECT ON TABLE knowledge.rule_move_conditions TO cortex_agent;
GRANT SELECT ON TABLE knowledge.rule_move_conditions TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE knowledge.rule_move_conditions TO knowledge_service;
GRANT INSERT,DELETE,UPDATE ON TABLE knowledge.rule_move_conditions TO cortex_owner;
GRANT SELECT,REFERENCES ON TABLE knowledge.rule_move_conditions TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.rule_move_conditions TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.rule_move_conditions TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.rule_move_conditions TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.rule_move_conditions TO ui_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.rule_move_conditions TO engine_mysql_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.rule_move_conditions TO engine_mysql_service;
RESET SESSION AUTHORIZATION;

