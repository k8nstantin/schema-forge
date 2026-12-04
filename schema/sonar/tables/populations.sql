-- sonar.populations: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE sonar_owner;

CREATE TABLE sonar.populations (
    id uuid DEFAULT uuidv7() NOT NULL,
    workspace uuid NOT NULL,
    capture uuid,
    capture_dropped_at timestamp with time zone,
    kind text NOT NULL,
    design uuid NOT NULL,
    turn uuid,
    state text DEFAULT 'listing'::text NOT NULL,
    why text,
    expected jsonb NOT NULL,
    verified jsonb,
    started_at timestamp with time zone DEFAULT now() NOT NULL,
    ended_at timestamp with time zone,
    CONSTRAINT populations_check CHECK (((capture IS NULL) = (capture_dropped_at IS NOT NULL))),
    CONSTRAINT populations_check1 CHECK (((state = ANY (ARRAY['listing'::text, 'populating'::text, 'verifying'::text])) = (ended_at IS NULL))),
    CONSTRAINT populations_check2 CHECK (((state = ANY (ARRAY['failed'::text, 'cancelled'::text])) = (why IS NOT NULL))),
    CONSTRAINT populations_check3 CHECK (((state = 'populated'::text) = (verified IS NOT NULL))),
    CONSTRAINT populations_check4 CHECK (((state <> 'populated'::text) OR (verified = expected))),
    CONSTRAINT populations_expected_check CHECK ((jsonb_typeof(expected) = 'object'::text)),
    CONSTRAINT populations_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT populations_state_check CHECK ((state = ANY (ARRAY['listing'::text, 'populating'::text, 'verifying'::text, 'populated'::text, 'failed'::text, 'cancelled'::text]))),
    CONSTRAINT populations_verified_check CHECK ((jsonb_typeof(verified) = 'object'::text)),
    CONSTRAINT populations_why_check CHECK ((length(why) >= 1)),
    CONSTRAINT populations_capture_id_key UNIQUE (capture, id),
    CONSTRAINT populations_design_id_key UNIQUE (design, id),
    CONSTRAINT populations_pkey PRIMARY KEY (id),
    CONSTRAINT populations_capture_fkey FOREIGN KEY (capture) REFERENCES sonar.captures(id) ON DELETE SET NULL,
    CONSTRAINT populations_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE,
    CONSTRAINT populations_kind_fkey FOREIGN KEY (kind) REFERENCES sonar.capture_kinds(id),
    CONSTRAINT populations_turn_fkey FOREIGN KEY (turn) REFERENCES cortex.turns(id) ON DELETE SET NULL,
    CONSTRAINT populations_workspace_fkey FOREIGN KEY (workspace) REFERENCES workspace.workspaces(id) ON DELETE CASCADE
);

COMMENT ON TABLE sonar.populations IS 'one populate: a capture turned into a schema''s rows (a schema capture''s into its definitions, a statistics capture''s into its measures), as a process: a list of items with their expected counts, gone through and each verified, then every object checked against the source; kept when its capture is dropped, marked so (docs/reading_a_source.xml)';

COMMENT ON COLUMN sonar.populations.id IS 'a UUIDv7 made with its row';

COMMENT ON COLUMN sonar.populations.workspace IS 'the workspace';

COMMENT ON COLUMN sonar.populations.capture IS 'the capture it populates from; NULL once that capture is dropped';

COMMENT ON COLUMN sonar.populations.capture_dropped_at IS 'when its capture was dropped (cortex.drop_capture marks it); NULL while the capture is kept';

COMMENT ON COLUMN sonar.populations.kind IS 'its capture''s kind: what it populates';

COMMENT ON COLUMN sonar.populations.design IS 'the schema it populates';

COMMENT ON COLUMN sonar.populations.turn IS 'the import turn its items are written under; NULL until it opens';

COMMENT ON COLUMN sonar.populations.state IS 'listing, populating, verifying (every object against the source), populated, failed, cancelled';

COMMENT ON COLUMN sonar.populations.why IS 'why it failed or was cancelled, in words';

COMMENT ON COLUMN sonar.populations.expected IS 'the counts the whole list is to write, by what is counted ({"objects": 25, "columns": 120, ...}), kept before any item is written';

COMMENT ON COLUMN sonar.populations.verified IS 'the counts written, counted when every item was verified; equal to expected when it is populated';

COMMENT ON COLUMN sonar.populations.started_at IS 'when it began';

COMMENT ON COLUMN sonar.populations.ended_at IS 'when it ended; NULL while it runs';

CREATE INDEX populations_capture ON sonar.populations USING btree (capture);

CREATE INDEX populations_design ON sonar.populations USING btree (design);

CREATE INDEX populations_kind ON sonar.populations USING btree (kind);

CREATE INDEX populations_turn ON sonar.populations USING btree (turn);

CREATE INDEX populations_workspace ON sonar.populations USING btree (workspace);

ALTER TABLE sonar.populations ENABLE ROW LEVEL SECURITY;

CREATE POLICY everyone ON sonar.populations TO cortex_owner, cortex_service, cortex_agent, cortex_reader, sonar_service USING (true) WITH CHECK (true);

GRANT SELECT,INSERT ON TABLE sonar.populations TO sonar_service;
GRANT SELECT ON TABLE sonar.populations TO cortex_service;
GRANT SELECT ON TABLE sonar.populations TO cortex_agent;
GRANT SELECT ON TABLE sonar.populations TO cortex_reader;
GRANT SELECT ON TABLE sonar.populations TO engine_mysql_owner;

GRANT UPDATE(turn) ON TABLE sonar.populations TO sonar_service;

GRANT UPDATE(state) ON TABLE sonar.populations TO sonar_service;

GRANT UPDATE(why) ON TABLE sonar.populations TO sonar_service;

GRANT UPDATE(verified) ON TABLE sonar.populations TO sonar_service;

GRANT UPDATE(ended_at) ON TABLE sonar.populations TO sonar_service;

RESET ROLE;
