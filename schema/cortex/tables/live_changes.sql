-- cortex.live_changes: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE cortex_owner;

CREATE TABLE cortex.live_changes (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    connection uuid NOT NULL,
    object uuid,
    object_name text NOT NULL,
    what text NOT NULL,
    method text,
    typed text,
    script text NOT NULL,
    before text,
    outcome text DEFAULT 'running'::text NOT NULL,
    errno integer,
    sqlstate text,
    message text,
    turn uuid,
    started_at timestamp with time zone DEFAULT now() NOT NULL,
    ended_at timestamp with time zone,
    CONSTRAINT live_changes_check CHECK (((outcome = 'running'::text) = (ended_at IS NULL))),
    CONSTRAINT live_changes_outcome_check2 CHECK (((outcome = 'refused'::text) = ((errno IS NOT NULL) AND (message IS NOT NULL)))),
    CONSTRAINT live_changes_errno_check CHECK (((errno IS NULL) = (sqlstate IS NULL))),
    CONSTRAINT live_changes_what_check2 CHECK (((what <> ALL (ARRAY['change'::text, 'alter'::text])) OR (NOT (typed IS DISTINCT FROM 'change'::text)))),
    CONSTRAINT live_changes_what_check3 CHECK (((what <> 'drop'::text) OR (NOT (typed IS DISTINCT FROM 'drop'::text)))),
    CONSTRAINT live_changes_what_check4 CHECK (((what = ANY (ARRAY['change'::text, 'alter'::text, 'drop'::text])) OR (typed IS NULL))),
    CONSTRAINT live_changes_what_check5 CHECK (((what <> 'setting'::text) OR (NOT (method IS DISTINCT FROM 'runtime'::text)) OR (NOT (method IS DISTINCT FROM 'persist'::text)) OR (NOT (method IS DISTINCT FROM 'persist_only'::text)) OR (NOT (method IS DISTINCT FROM 'config_file'::text)))),
    CONSTRAINT live_changes_what_check6 CHECK (((what = 'setting'::text) OR (method IS NULL) OR (method = ANY (ARRAY['alter'::text, 'recreate'::text])))),
    CONSTRAINT live_changes_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT live_changes_message_check CHECK ((length(message) >= 1)),
    CONSTRAINT live_changes_method_check CHECK ((method = ANY (ARRAY['alter'::text, 'recreate'::text, 'runtime'::text, 'persist'::text, 'persist_only'::text, 'config_file'::text]))),
    CONSTRAINT live_changes_object_name_check CHECK ((length(object_name) >= 1)),
    CONSTRAINT live_changes_outcome_check CHECK ((outcome = ANY (ARRAY['running'::text, 'applied'::text, 'refused'::text, 'lost'::text]))),
    CONSTRAINT live_changes_script_check CHECK ((length(script) >= 1)),
    CONSTRAINT live_changes_sqlstate_check CHECK ((sqlstate ~ '^[0-9A-Z]{5}$'::text)),
    CONSTRAINT live_changes_typed_check CHECK ((typed = ANY (ARRAY['change'::text, 'drop'::text]))),
    CONSTRAINT live_changes_what_check CHECK ((what = ANY (ARRAY['create'::text, 'change'::text, 'alter'::text, 'drop'::text, 'owner'::text, 'setting'::text]))),
    CONSTRAINT live_changes_design_id_key UNIQUE (design, id),
    CONSTRAINT live_changes_pkey PRIMARY KEY (id),
    CONSTRAINT live_changes_connection_fkey FOREIGN KEY (connection) REFERENCES cortex.workspace_connections(id) ON DELETE RESTRICT,
    CONSTRAINT live_changes_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT live_changes_design_object_fkey FOREIGN KEY (design, object) REFERENCES cortex.objects(design, id) ON DELETE SET NULL (object) DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT live_changes_turn_fkey FOREIGN KEY (turn) REFERENCES cortex.turns(id) DEFERRABLE INITIALLY DEFERRED
);

COMMENT ON TABLE cortex.live_changes IS 'a change applied live on the server a design was opened from (super mode): what and how, the word typed to allow it, the script, the definition kept before anything ran so it can be put back, and how it ended in the server''s own words';

COMMENT ON COLUMN cortex.live_changes.id IS 'a UUIDv7 made with its row';

COMMENT ON COLUMN cortex.live_changes.design IS 'the design it was made from';

COMMENT ON COLUMN cortex.live_changes.connection IS 'the server it ran on: the connection the design was opened from';

COMMENT ON COLUMN cortex.live_changes.object IS 'the object changed; NULL for a setting, or once the object has gone from the design';

COMMENT ON COLUMN cortex.live_changes.object_name IS 'what was changed, by its name on the server (shop.place_order; a variable''s name for a setting)';

COMMENT ON COLUMN cortex.live_changes.what IS 'create, change (a routine, a view, an event), alter (a table), drop, owner (who it runs as or belongs to: MySQL''s DEFINER, PostgreSQL''s OWNER), or setting (a server setting)';

COMMENT ON COLUMN cortex.live_changes.method IS 'how, in every engine''s words alike: alter in place, or drop and recreate; for a setting runtime (lost at the next start: MySQL SET GLOBAL), persist (now and kept: MySQL SET PERSIST, PostgreSQL ALTER SYSTEM and a reload), persist_only (kept for the next start: MySQL SET PERSIST_ONLY, PostgreSQL ALTER SYSTEM of a setting read at start), config_file (the option file, then a restart)';

COMMENT ON COLUMN cortex.live_changes.typed IS 'the word typed to allow it: change for a change or an alter, drop for a drop; NULL where none is asked';

COMMENT ON COLUMN cortex.live_changes.script IS 'the whole script, exactly as run';

COMMENT ON COLUMN cortex.live_changes.before IS 'the definition kept before anything ran (SHOW CREATE), so the change can be put back with its own script; NULL where there was none';

COMMENT ON COLUMN cortex.live_changes.outcome IS 'running; applied; refused, with the server''s error; lost: the connection dropped part way';

COMMENT ON COLUMN cortex.live_changes.errno IS 'the server''s error number when refused or lost';

COMMENT ON COLUMN cortex.live_changes.sqlstate IS 'its SQLSTATE';

COMMENT ON COLUMN cortex.live_changes.message IS 'the server''s message, exactly as it gave it';

COMMENT ON COLUMN cortex.live_changes.turn IS 'the design''s turn that recorded the change in the design; NULL where the design was not changed';

COMMENT ON COLUMN cortex.live_changes.started_at IS 'when it started';

COMMENT ON COLUMN cortex.live_changes.ended_at IS 'when it ended; NULL while it runs';

CREATE INDEX live_changes_connection ON cortex.live_changes USING btree (connection);

CREATE INDEX live_changes_object ON cortex.live_changes USING btree (design, object);

CREATE INDEX live_changes_turn ON cortex.live_changes USING btree (turn);

ALTER TABLE cortex.live_changes ENABLE ROW LEVEL SECURITY;

CREATE POLICY everyone ON cortex.live_changes TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

CREATE POLICY own_engine ON cortex.live_changes USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

GRANT SELECT,INSERT ON TABLE cortex.live_changes TO cortex_service;
GRANT SELECT ON TABLE cortex.live_changes TO cortex_agent;
GRANT SELECT ON TABLE cortex.live_changes TO cortex_reader;

GRANT UPDATE(outcome) ON TABLE cortex.live_changes TO cortex_service;

GRANT UPDATE(errno) ON TABLE cortex.live_changes TO cortex_service;

GRANT UPDATE(sqlstate) ON TABLE cortex.live_changes TO cortex_service;

GRANT UPDATE(message) ON TABLE cortex.live_changes TO cortex_service;

GRANT UPDATE(turn) ON TABLE cortex.live_changes TO cortex_service;

GRANT UPDATE(ended_at) ON TABLE cortex.live_changes TO cortex_service;

RESET ROLE;
