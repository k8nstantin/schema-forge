-- knowledge.subjects: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE knowledge_owner;

CREATE TABLE knowledge.subjects (
    id uuid DEFAULT uuidv7() NOT NULL,
    kind uuid NOT NULL,
    name text NOT NULL,
    first_seen uuid NOT NULL,
    CONSTRAINT subjects_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT subjects_name_check CHECK ((length(name) >= 1)),
    CONSTRAINT subjects_kind_name_key UNIQUE (kind, name),
    CONSTRAINT subjects_pkey PRIMARY KEY (id),
    CONSTRAINT subjects_first_seen_fkey FOREIGN KEY (first_seen) REFERENCES knowledge.stage_runs(id),
    CONSTRAINT subjects_kind_fkey FOREIGN KEY (kind) REFERENCES knowledge.subject_kinds(id)
);

COMMENT ON TABLE knowledge.subjects IS 'one thing facts are about (the system variable event_scheduler, the privilege SET_ANY_DEFINER), named as the engine names it, unique within its kind; made by the refresher the first time a harvest, a probe or a source meets it.';

COMMENT ON COLUMN knowledge.subjects.id IS 'a UUIDv7 made with its row';

COMMENT ON COLUMN knowledge.subjects.kind IS 'its kind';

COMMENT ON COLUMN knowledge.subjects.name IS 'as the engine names it, exactly (event_scheduler)';

COMMENT ON COLUMN knowledge.subjects.first_seen IS 'the stage run that first met it';

CREATE INDEX subjects_first_seen ON knowledge.subjects USING btree (first_seen);

GRANT SELECT ON TABLE knowledge.subjects TO cortex_service;
GRANT SELECT ON TABLE knowledge.subjects TO cortex_agent;
GRANT SELECT ON TABLE knowledge.subjects TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE knowledge.subjects TO knowledge_service;
GRANT INSERT,DELETE,UPDATE ON TABLE knowledge.subjects TO cortex_owner;
GRANT SELECT,REFERENCES ON TABLE knowledge.subjects TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.subjects TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.subjects TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.subjects TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.subjects TO ui_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.subjects TO engine_mysql_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.subjects TO engine_mysql_service;
RESET SESSION AUTHORIZATION;

RESET ROLE;
