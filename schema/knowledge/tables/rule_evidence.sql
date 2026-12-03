--
-- Name: rule_evidence; Type: TABLE; Schema: knowledge; Owner: knowledge_owner
--

CREATE TABLE knowledge.rule_evidence (
    id uuid DEFAULT uuidv7() NOT NULL,
    rule uuid NOT NULL,
    probe_run uuid,
    passage uuid,
    harvest uuid,
    CONSTRAINT rule_evidence_check CHECK ((num_nonnulls(probe_run, passage, harvest) = 1)),
    CONSTRAINT rule_evidence_id_check CHECK ((uuid_extract_version(id) = 7))
);


ALTER TABLE knowledge.rule_evidence OWNER TO knowledge_owner;

--
-- Name: TABLE rule_evidence; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON TABLE knowledge.rule_evidence IS 'what a rule rests on, each one row of evidence: a probe run that proves it, a passage that documents it, or a harvest that lists what it depends on.';

--
-- Name: COLUMN rule_evidence.id; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.rule_evidence.id IS 'a UUIDv7 made with its row';

--
-- Name: COLUMN rule_evidence.rule; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.rule_evidence.rule IS 'the rule';

--
-- Name: COLUMN rule_evidence.probe_run; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.rule_evidence.probe_run IS 'a probe run that proves it';

--
-- Name: COLUMN rule_evidence.passage; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.rule_evidence.passage IS 'a passage that documents it';

--
-- Name: COLUMN rule_evidence.harvest; Type: COMMENT; Schema: knowledge; Owner: knowledge_owner
--

COMMENT ON COLUMN knowledge.rule_evidence.harvest IS 'a harvest it depends on';

--
-- Data for Name: rule_evidence; Type: TABLE DATA; Schema: knowledge; Owner: knowledge_owner
--

COPY knowledge.rule_evidence (id, rule, probe_run, passage, harvest) FROM stdin;
\.

--
-- Name: rule_evidence rule_evidence_pkey; Type: CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.rule_evidence
    ADD CONSTRAINT rule_evidence_pkey PRIMARY KEY (id);

--
-- Name: rule_evidence_one; Type: INDEX; Schema: knowledge; Owner: knowledge_owner
--

CREATE UNIQUE INDEX rule_evidence_one ON knowledge.rule_evidence USING btree (rule, COALESCE(probe_run, passage, harvest));

--
-- Name: rule_evidence rule_evidence_harvest_fkey; Type: FK CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.rule_evidence
    ADD CONSTRAINT rule_evidence_harvest_fkey FOREIGN KEY (harvest) REFERENCES knowledge.harvests(id);

--
-- Name: rule_evidence rule_evidence_passage_fkey; Type: FK CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.rule_evidence
    ADD CONSTRAINT rule_evidence_passage_fkey FOREIGN KEY (passage) REFERENCES knowledge.passages(id);

--
-- Name: rule_evidence rule_evidence_probe_run_fkey; Type: FK CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.rule_evidence
    ADD CONSTRAINT rule_evidence_probe_run_fkey FOREIGN KEY (probe_run) REFERENCES knowledge.probe_runs(id);

--
-- Name: rule_evidence rule_evidence_rule_fkey; Type: FK CONSTRAINT; Schema: knowledge; Owner: knowledge_owner
--

ALTER TABLE ONLY knowledge.rule_evidence
    ADD CONSTRAINT rule_evidence_rule_fkey FOREIGN KEY (rule) REFERENCES knowledge.rules(id) ON DELETE CASCADE;

--
-- Name: TABLE rule_evidence; Type: ACL; Schema: knowledge; Owner: knowledge_owner
--

GRANT SELECT ON TABLE knowledge.rule_evidence TO cortex_service;
GRANT SELECT ON TABLE knowledge.rule_evidence TO cortex_agent;
GRANT SELECT ON TABLE knowledge.rule_evidence TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE knowledge.rule_evidence TO knowledge_service;
GRANT INSERT,DELETE,UPDATE ON TABLE knowledge.rule_evidence TO cortex_owner;
GRANT SELECT,REFERENCES ON TABLE knowledge.rule_evidence TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.rule_evidence TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.rule_evidence TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.rule_evidence TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.rule_evidence TO ui_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.rule_evidence TO engine_mysql_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.rule_evidence TO engine_mysql_service;
RESET SESSION AUTHORIZATION;

