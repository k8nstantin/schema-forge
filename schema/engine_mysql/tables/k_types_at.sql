-- engine_mysql.k_types_at: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE engine_mysql_owner;

CREATE TABLE engine_mysql.k_types_at (
    id uuid DEFAULT uuidv7() NOT NULL,
    subject uuid NOT NULL,
    build uuid NOT NULL,
    state text NOT NULL,
    written_by uuid NOT NULL,
    harvest uuid,
    passage uuid,
    superseded_by uuid,
    deprecated boolean,
    stored_as text,
    probe_run uuid,
    CONSTRAINT k_types_at_check CHECK (((state <> 'documented'::text) OR (passage IS NOT NULL))),
    CONSTRAINT k_types_at_state_check2 CHECK (((state <> ALL (ARRAY['proven'::text, 'absent'::text])) OR (num_nonnulls(harvest, probe_run) >= 1))),
    CONSTRAINT k_types_at_state_check3 CHECK (((state <> 'contradicted'::text) OR ((passage IS NOT NULL) AND (num_nonnulls(harvest, probe_run) >= 1)))),
    CONSTRAINT k_types_at_state_check4 CHECK (((state <> 'absent'::text) OR (num_nonnulls(deprecated, stored_as) = 0))),
    CONSTRAINT k_types_at_superseded_by_check CHECK ((superseded_by IS DISTINCT FROM id)),
    CONSTRAINT k_types_at_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT k_types_at_state_check CHECK ((state = ANY (ARRAY['proven'::text, 'documented'::text, 'contradicted'::text, 'absent'::text]))),
    CONSTRAINT k_types_at_pkey PRIMARY KEY (id),
    CONSTRAINT k_types_at_build_fkey FOREIGN KEY (build) REFERENCES knowledge.builds(id),
    CONSTRAINT k_types_at_harvest_fkey FOREIGN KEY (harvest) REFERENCES knowledge.harvests(id),
    CONSTRAINT k_types_at_passage_fkey FOREIGN KEY (passage) REFERENCES knowledge.passages(id),
    CONSTRAINT k_types_at_probe_run_fkey FOREIGN KEY (probe_run) REFERENCES knowledge.probe_runs(id),
    CONSTRAINT k_types_at_subject_fkey FOREIGN KEY (subject) REFERENCES knowledge.subjects(id),
    CONSTRAINT k_types_at_superseded_by_fkey FOREIGN KEY (superseded_by) REFERENCES engine_mysql.k_types_at(id) DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT k_types_at_written_by_fkey FOREIGN KEY (written_by) REFERENCES knowledge.stage_runs(id)
);

COMMENT ON TABLE engine_mysql.k_types_at IS 'a data type as of one build: there or not, deprecated or not, and what it is read back as';

COMMENT ON COLUMN engine_mysql.k_types_at.id IS 'a UUIDv7 made with its row';

COMMENT ON COLUMN engine_mysql.k_types_at.subject IS 'the subject it is a fact of (knowledge.subjects)';

COMMENT ON COLUMN engine_mysql.k_types_at.build IS 'the build it is a fact of';

COMMENT ON COLUMN engine_mysql.k_types_at.state IS 'proven: the build''s own server said so; documented: only a document says so; contradicted: a document says otherwise, the server''s value kept here; absent: a complete harvest of the build does not list it';

COMMENT ON COLUMN engine_mysql.k_types_at.written_by IS 'the refresher''s stage run that wrote it';

COMMENT ON COLUMN engine_mysql.k_types_at.harvest IS 'the harvest that listed it, or, when absent, the complete harvest that did not';

COMMENT ON COLUMN engine_mysql.k_types_at.passage IS 'the passage that documents it, or contradicts the server';

COMMENT ON COLUMN engine_mysql.k_types_at.superseded_by IS 'the newer row that replaces it; NULL for the fact in force';

COMMENT ON COLUMN engine_mysql.k_types_at.deprecated IS 'true when the build warns it is deprecated; NULL where nothing says';

COMMENT ON COLUMN engine_mysql.k_types_at.stored_as IS 'what SHOW CREATE TABLE gives back for a column of it (a synonym read back as another type); NULL when the same';

COMMENT ON COLUMN engine_mysql.k_types_at.probe_run IS 'the probe run that made a column of it and read it back';

CREATE INDEX k_types_at_build ON engine_mysql.k_types_at USING btree (build);

CREATE INDEX k_types_at_harvest ON engine_mysql.k_types_at USING btree (harvest);

CREATE UNIQUE INDEX k_types_at_in_force ON engine_mysql.k_types_at USING btree (subject, build) WHERE (superseded_by IS NULL);

CREATE INDEX k_types_at_passage ON engine_mysql.k_types_at USING btree (passage);

CREATE INDEX k_types_at_probe_run ON engine_mysql.k_types_at USING btree (probe_run);

CREATE INDEX k_types_at_superseded_by ON engine_mysql.k_types_at USING btree (superseded_by);

CREATE INDEX k_types_at_written_by ON engine_mysql.k_types_at USING btree (written_by);

GRANT SELECT ON TABLE engine_mysql.k_types_at TO cortex_service;
GRANT SELECT ON TABLE engine_mysql.k_types_at TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.k_types_at TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.k_types_at TO engine_mysql_service;
GRANT INSERT,DELETE,UPDATE ON TABLE engine_mysql.k_types_at TO cortex_owner;
GRANT SELECT,REFERENCES ON TABLE engine_mysql.k_types_at TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_types_at TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_types_at TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_types_at TO knowledge_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_types_at TO knowledge_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_types_at TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_types_at TO ui_service;
RESET SESSION AUTHORIZATION;

RESET ROLE;
