-- knowledge.rules: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE knowledge_owner;

CREATE TABLE knowledge.rules (
    id uuid DEFAULT uuidv7() NOT NULL,
    engine text NOT NULL,
    key text NOT NULL,
    dimension uuid NOT NULL,
    move text NOT NULL,
    verdict text NOT NULL,
    reach text NOT NULL,
    sentence text NOT NULL,
    state text NOT NULL,
    proposed_by uuid NOT NULL,
    accepted_by text,
    CONSTRAINT rules_accepted_by_check CHECK ((length(accepted_by) >= 1)),
    CONSTRAINT rules_check CHECK (((state = 'proposed'::text) = (accepted_by IS NULL))),
    CONSTRAINT rules_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT rules_key_check CHECK ((key ~ '^[a-z][a-z0-9_.]*$'::text)),
    CONSTRAINT rules_move_check CHECK ((move = ANY (ARRAY['upgrade'::text, 'downgrade'::text, 'set'::text, 'lock'::text, 'drop_account'::text, 'grant'::text, 'revoke'::text, 'add'::text, 'remove'::text, 'modify'::text, 'rename'::text, 'move_server'::text]))),
    CONSTRAINT rules_reach_check CHECK ((reach = ANY (ARRAY['hard'::text, 'soft'::text]))),
    CONSTRAINT rules_sentence_check CHECK ((length(sentence) >= 1)),
    CONSTRAINT rules_state_check CHECK ((state = ANY (ARRAY['proposed'::text, 'documented'::text, 'proven'::text, 'retired'::text]))),
    CONSTRAINT rules_verdict_check CHECK ((verdict = ANY (ARRAY['breaks'::text, 'changes'::text, 'clear'::text, 'working'::text]))),
    CONSTRAINT rules_engine_key_key UNIQUE (engine, key),
    CONSTRAINT rules_pkey PRIMARY KEY (id),
    CONSTRAINT rules_dimension_fkey FOREIGN KEY (dimension) REFERENCES knowledge.dimensions(id),
    CONSTRAINT rules_engine_fkey FOREIGN KEY (engine) REFERENCES cortex.engines(id) ON DELETE CASCADE,
    CONSTRAINT rules_proposed_by_fkey FOREIGN KEY (proposed_by) REFERENCES knowledge.stage_runs(id)
);

COMMENT ON TABLE knowledge.rules IS 'one rule of an engine, as a row, never code: the dimension it belongs to, the move it judges (an upgrade, a setting changed, an account dropped, an object renamed), its verdict on what it catches, hard or soft, its sentence and how it is known; its conditions, evidence and crossings are rows of their own.';

COMMENT ON COLUMN knowledge.rules.id IS 'a UUIDv7 made with its row';

COMMENT ON COLUMN knowledge.rules.engine IS 'the engine whose designs it judges';

COMMENT ON COLUMN knowledge.rules.key IS 'as tools and screens name it (scheduling.events_stop)';

COMMENT ON COLUMN knowledge.rules.dimension IS 'the dimension (a tooth) it belongs to';

COMMENT ON COLUMN knowledge.rules.move IS 'the move it judges';

COMMENT ON COLUMN knowledge.rules.verdict IS 'what it says of each object it catches: breaks, changes, clear, or still being worked out';

COMMENT ON COLUMN knowledge.rules.reach IS 'hard: across versions of one engine; soft: across flavors or engines';

COMMENT ON COLUMN knowledge.rules.sentence IS 'what it says, as the screens show it (with the Event Scheduler off, no scheduled event runs)';

COMMENT ON COLUMN knowledge.rules.state IS 'proposed by the refresher''s inference and not yet accepted; documented: accepted, resting on passages; proven: resting on probe runs; retired: no longer applied';

COMMENT ON COLUMN knowledge.rules.proposed_by IS 'the stage run that proposed or recorded it';

COMMENT ON COLUMN knowledge.rules.accepted_by IS 'who accepted it; NULL while proposed';

CREATE INDEX rules_dimension ON knowledge.rules USING btree (dimension);

CREATE INDEX rules_proposed_by ON knowledge.rules USING btree (proposed_by);

GRANT SELECT ON TABLE knowledge.rules TO cortex_service;
GRANT SELECT ON TABLE knowledge.rules TO cortex_agent;
GRANT SELECT ON TABLE knowledge.rules TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE knowledge.rules TO knowledge_service;
GRANT INSERT,DELETE,UPDATE ON TABLE knowledge.rules TO cortex_owner;
GRANT SELECT,REFERENCES ON TABLE knowledge.rules TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.rules TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.rules TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.rules TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.rules TO ui_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.rules TO engine_mysql_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.rules TO engine_mysql_service;
RESET SESSION AUTHORIZATION;

RESET ROLE;
