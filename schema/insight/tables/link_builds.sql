-- insight.link_builds: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE insight_owner;

CREATE TABLE insight.link_builds (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    seq integer NOT NULL,
    links integer NOT NULL,
    built_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT link_builds_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT link_builds_links_check CHECK ((links >= 0)),
    CONSTRAINT link_builds_seq_check CHECK ((seq >= 0)),
    CONSTRAINT link_builds_design_id_key UNIQUE (design, id),
    CONSTRAINT link_builds_design_key UNIQUE (design),
    CONSTRAINT link_builds_pkey PRIMARY KEY (id),
    CONSTRAINT link_builds_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED
);

COMMENT ON TABLE insight.link_builds IS 'when a design''s links were last worked out: the turn they are current for, and how many there are; one row per design, rewritten with its links.';

COMMENT ON COLUMN insight.link_builds.id IS 'a UUIDv7 made with its row';

COMMENT ON COLUMN insight.link_builds.design IS 'the design';

COMMENT ON COLUMN insight.link_builds.seq IS 'the number of the design''s newest committed turn when its links were worked out (cortex.turns.seq); 0 before its first';

COMMENT ON COLUMN insight.link_builds.links IS 'how many links were written';

COMMENT ON COLUMN insight.link_builds.built_at IS 'when they were written';

ALTER TABLE insight.link_builds ENABLE ROW LEVEL SECURITY;

CREATE POLICY everyone ON insight.link_builds TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

CREATE POLICY own_engine ON insight.link_builds USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

GRANT SELECT ON TABLE insight.link_builds TO cortex_service;
GRANT SELECT ON TABLE insight.link_builds TO cortex_agent;
GRANT SELECT ON TABLE insight.link_builds TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE insight.link_builds TO insight_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE insight.link_builds TO cortex_owner;

RESET ROLE;
