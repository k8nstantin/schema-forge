-- insight.findings: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE insight_owner;

CREATE TABLE insight.findings (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    kind text NOT NULL,
    severity text NOT NULL,
    sentence text NOT NULL,
    "position" integer NOT NULL,
    CONSTRAINT findings_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT findings_kind_check CHECK ((kind ~ '^[a-z][a-z0-9_]*$'::text)),
    CONSTRAINT findings_position_check CHECK (("position" >= 1)),
    CONSTRAINT findings_sentence_check CHECK ((length(sentence) >= 1)),
    CONSTRAINT findings_severity_check CHECK ((severity = ANY (ARRAY['warn'::text, 'info'::text]))),
    CONSTRAINT findings_design_id_key UNIQUE (design, id),
    CONSTRAINT findings_design_position_key UNIQUE (design, "position"),
    CONSTRAINT findings_pkey PRIMARY KEY (id),
    CONSTRAINT findings_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED
);

COMMENT ON TABLE insight.findings IS 'a fact a design''s definitions show, worked out from them (a search every minute on a column with no index, an index repeating the primary key, a job switched off, no declared foreign keys), in the order the overview shows them';

COMMENT ON COLUMN insight.findings.id IS 'a UUIDv7 made with its row';

COMMENT ON COLUMN insight.findings.design IS 'the design';

COMMENT ON COLUMN insight.findings.kind IS 'what kind of finding, a word of an open vocabulary (unindexed_search, duplicate_index, disabled_event, no_foreign_keys)';

COMMENT ON COLUMN insight.findings.severity IS 'warn: worth acting on; info: worth knowing';

COMMENT ON COLUMN insight.findings.sentence IS 'what it says, as the screens show it';

COMMENT ON COLUMN insight.findings."position" IS 'its place among the design''s findings: 1 first';

ALTER TABLE insight.findings ENABLE ROW LEVEL SECURITY;

CREATE POLICY everyone ON insight.findings TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

CREATE POLICY own_engine ON insight.findings USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

GRANT SELECT ON TABLE insight.findings TO cortex_service;
GRANT SELECT ON TABLE insight.findings TO cortex_agent;
GRANT SELECT ON TABLE insight.findings TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE insight.findings TO insight_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE insight.findings TO cortex_owner;

RESET ROLE;
