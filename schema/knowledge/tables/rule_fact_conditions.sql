--
-- Name: rule_fact_conditions; Type: TABLE; Schema: knowledge; Owner: knowledge_owner
--

CREATE TABLE knowledge.rule_fact_conditions (
    id uuid DEFAULT uuidv7() NOT NULL,
    rule uuid NOT NULL,
    grp integer NOT NULL,
    subject uuid,
    subject_kind uuid,
    by_trait uuid,
    aspect text NOT NULL,
    test text NOT NULL,
    value text,
    CONSTRAINT rule_fact_conditions_aspect_check CHECK ((aspect ~ '^[a-z][a-z0-9_]*$'::text)),
    CONSTRAINT rule_fact_conditions_check CHECK (((test = ANY (ARRAY['becomes'::text, 'was'::text, 'is'::text, 'is_not'::text])) = (value IS NOT NULL))),
    CONSTRAINT rule_fact_conditions_check1 CHECK ((((subject IS NOT NULL) AND (subject_kind IS NULL) AND (by_trait IS NULL)) OR ((subject IS NULL) AND (subject_kind IS NOT NULL) AND (by_trait IS NOT NULL)))),
    CONSTRAINT rule_fact_conditions_grp_check CHECK ((grp >= 1)),
    CONSTRAINT rule_fact_conditions_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT rule_fact_conditions_test_check CHECK ((test = ANY (ARRAY['differs'::text, 'becomes'::text, 'was'::text, 'absent_after'::text, 'absent_before'::text, 'is'::text, 'is_not'::text])))
);


ALTER TABLE knowledge.rule_fact_conditions OWNER TO knowledge_owner;

--
-- Name: TABLE rule_fact_conditions; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON TABLE knowledge.rule_fact_conditions IS 'a rule''s condition on a fact: of one subject, or of every subject of a kind a design trait''s value names (the setting, privilege or collation the design uses); its aspect differs between the builds, becomes or was a value, is absent after or before, or, on the design''s own build, is or is not a value; conditions of one group all hold, and any group holding fires the rule.';

--
-- Name: COLUMN rule_fact_conditions.id; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.rule_fact_conditions.id IS 'a UUIDv7 made with its row';

--
-- Name: COLUMN rule_fact_conditions.rule; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.rule_fact_conditions.rule IS 'the rule';

--
-- Name: COLUMN rule_fact_conditions.grp; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.rule_fact_conditions.grp IS 'its group within the rule';

--
-- Name: COLUMN rule_fact_conditions.subject; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.rule_fact_conditions.subject IS 'the one subject (the system variable event_scheduler); NULL when the subject is named by a trait''s value';

--
-- Name: COLUMN rule_fact_conditions.subject_kind; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.rule_fact_conditions.subject_kind IS 'the kind of subject a trait''s value names (system_variable); NULL with one subject';

--
-- Name: COLUMN rule_fact_conditions.by_trait; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.rule_fact_conditions.by_trait IS 'the design trait whose value is the subject''s name (an instance setting''s name, a privilege, a table''s collation): one rule for every subject the design uses; NULL with one subject';

--
-- Name: COLUMN rule_fact_conditions.aspect; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.rule_fact_conditions.aspect IS 'its aspect (default_global, present)';

--
-- Name: COLUMN rule_fact_conditions.test; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.rule_fact_conditions.test IS 'across a move between builds: differs, becomes the value after, was the value before, is not on the build after, was not on the build before; on the design''s own build (a move on one server: set, grant, drop_account): is, or is not, the value';

--
-- Name: COLUMN rule_fact_conditions.value; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.rule_fact_conditions.value IS 'the value for becomes, was, is and is_not; NULL otherwise';

--
-- Data for Name: rule_fact_conditions; Type: TABLE DATA; Schema: knowledge; Owner: knowledge_owner
--

COPY knowledge.rule_fact_conditions (id, rule, grp, subject, subject_kind, by_trait, aspect, test, value) FROM stdin;
\.

--
-- Name: rule_fact_conditions rule_fact_conditions_pkey; Type: CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.rule_fact_conditions
    ADD CONSTRAINT rule_fact_conditions_pkey PRIMARY KEY (id);

--
-- Name: rule_fact_conditions rule_fact_conditions_rule_grp_subject_subject_kind_by_trait_key; Type: CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.rule_fact_conditions
    ADD CONSTRAINT rule_fact_conditions_rule_grp_subject_subject_kind_by_trait_key UNIQUE NULLS NOT DISTINCT (rule, grp, subject, subject_kind, by_trait, aspect, test);

--
-- Name: rule_fact_conditions rule_fact_conditions_by_trait_fkey; Type: FK CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.rule_fact_conditions
    ADD CONSTRAINT rule_fact_conditions_by_trait_fkey FOREIGN KEY (by_trait) REFERENCES knowledge.traits(id);

--
-- Name: rule_fact_conditions rule_fact_conditions_rule_fkey; Type: FK CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.rule_fact_conditions
    ADD CONSTRAINT rule_fact_conditions_rule_fkey FOREIGN KEY (rule) REFERENCES knowledge.rules(id) ON DELETE CASCADE;

--
-- Name: rule_fact_conditions rule_fact_conditions_subject_fkey; Type: FK CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.rule_fact_conditions
    ADD CONSTRAINT rule_fact_conditions_subject_fkey FOREIGN KEY (subject) REFERENCES knowledge.subjects(id);

--
-- Name: rule_fact_conditions rule_fact_conditions_subject_kind_fkey; Type: FK CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.rule_fact_conditions
    ADD CONSTRAINT rule_fact_conditions_subject_kind_fkey FOREIGN KEY (subject_kind) REFERENCES knowledge.subject_kinds(id);

--
-- Name: TABLE rule_fact_conditions; Type: ACL; Schema: knowledge; Owner: knowledge_owner
--

GRANT SELECT ON TABLE knowledge.rule_fact_conditions TO cortex_service;
GRANT SELECT ON TABLE knowledge.rule_fact_conditions TO cortex_agent;
GRANT SELECT ON TABLE knowledge.rule_fact_conditions TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE knowledge.rule_fact_conditions TO knowledge_service;
GRANT INSERT,DELETE,UPDATE ON TABLE knowledge.rule_fact_conditions TO cortex_owner;
GRANT SELECT,REFERENCES ON TABLE knowledge.rule_fact_conditions TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.rule_fact_conditions TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.rule_fact_conditions TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.rule_fact_conditions TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.rule_fact_conditions TO ui_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.rule_fact_conditions TO engine_mysql_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.rule_fact_conditions TO engine_mysql_service;
RESET SESSION AUTHORIZATION;

