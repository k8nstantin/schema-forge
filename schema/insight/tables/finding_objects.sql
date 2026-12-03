-- insight.finding_objects: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE insight_owner;

CREATE TABLE insight.finding_objects (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    finding uuid NOT NULL,
    object uuid NOT NULL,
    role text NOT NULL,
    "position" integer NOT NULL,
    CONSTRAINT finding_objects_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT finding_objects_position_check CHECK (("position" >= 1)),
    CONSTRAINT finding_objects_role_check CHECK ((role = ANY (ARRAY['about'::text, 'evidence'::text]))),
    CONSTRAINT finding_objects_design_id_key UNIQUE (design, id),
    CONSTRAINT finding_objects_finding_object_role_key UNIQUE (finding, object, role),
    CONSTRAINT finding_objects_finding_position_key UNIQUE (finding, "position"),
    CONSTRAINT finding_objects_pkey PRIMARY KEY (id),
    CONSTRAINT finding_objects_design_finding_fkey FOREIGN KEY (design, finding) REFERENCES insight.findings(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT finding_objects_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT finding_objects_design_object_fkey FOREIGN KEY (design, object) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED
);

COMMENT ON TABLE insight.finding_objects IS 'an object a finding names: what it is about (the table with no index) or its evidence (the procedure that searches it)';

COMMENT ON COLUMN insight.finding_objects.id IS 'a UUIDv7 made with its row';

COMMENT ON COLUMN insight.finding_objects.design IS 'the design';

COMMENT ON COLUMN insight.finding_objects.finding IS 'the finding';

COMMENT ON COLUMN insight.finding_objects.object IS 'the object';

COMMENT ON COLUMN insight.finding_objects.role IS 'about: what the finding is about; evidence: what shows it';

COMMENT ON COLUMN insight.finding_objects."position" IS 'its place among the finding''s objects';

CREATE INDEX finding_objects_finding ON insight.finding_objects USING btree (design, finding);

CREATE INDEX finding_objects_object ON insight.finding_objects USING btree (design, object);

ALTER TABLE insight.finding_objects ENABLE ROW LEVEL SECURITY;

CREATE POLICY everyone ON insight.finding_objects TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

CREATE POLICY own_engine ON insight.finding_objects USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

GRANT SELECT ON TABLE insight.finding_objects TO cortex_service;
GRANT SELECT ON TABLE insight.finding_objects TO cortex_agent;
GRANT SELECT ON TABLE insight.finding_objects TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE insight.finding_objects TO insight_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE insight.finding_objects TO cortex_owner;

RESET ROLE;
