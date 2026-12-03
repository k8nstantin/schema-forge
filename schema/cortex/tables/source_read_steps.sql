-- cortex.source_read_steps: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE cortex_owner;

CREATE TABLE cortex.source_read_steps (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    read uuid NOT NULL,
    "position" integer NOT NULL,
    step text NOT NULL,
    name text NOT NULL,
    state text DEFAULT 'running'::text NOT NULL,
    why text,
    statements integer DEFAULT 0 NOT NULL,
    last_statement text,
    started_at timestamp with time zone DEFAULT now() NOT NULL,
    ended_at timestamp with time zone,
    CONSTRAINT source_read_steps_check CHECK (((state = 'running'::text) = (ended_at IS NULL))),
    CONSTRAINT source_read_steps_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT source_read_steps_name_check CHECK ((length(name) >= 1)),
    CONSTRAINT source_read_steps_position_check CHECK (("position" >= 1)),
    CONSTRAINT source_read_steps_state_check CHECK ((state = ANY (ARRAY['running'::text, 'done'::text, 'skipped'::text, 'failed'::text]))),
    CONSTRAINT source_read_steps_statements_check CHECK ((statements >= 0)),
    CONSTRAINT source_read_steps_step_check CHECK ((step ~ '^[a-z][a-z0-9_]*$'::text)),
    CONSTRAINT source_read_steps_design_id_key UNIQUE (design, id),
    CONSTRAINT source_read_steps_pkey PRIMARY KEY (id),
    CONSTRAINT source_read_steps_read_position_key UNIQUE (read, "position"),
    CONSTRAINT source_read_steps_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT source_read_steps_design_read_fkey FOREIGN KEY (design, read) REFERENCES cortex.source_reads(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED
);

COMMENT ON TABLE cortex.source_read_steps IS 'the steps of a read, as its engine declares them, each as it went';

COMMENT ON COLUMN cortex.source_read_steps.id IS 'a UUIDv7 made with its row';

COMMENT ON COLUMN cortex.source_read_steps.design IS 'the design';

COMMENT ON COLUMN cortex.source_read_steps.read IS 'the read';

COMMENT ON COLUMN cortex.source_read_steps."position" IS 'its place in the read: 1 first';

COMMENT ON COLUMN cortex.source_read_steps.step IS 'the engine''s id for the step';

COMMENT ON COLUMN cortex.source_read_steps.name IS 'the step, in words people understand';

COMMENT ON COLUMN cortex.source_read_steps.state IS 'running, done, skipped, or failed';

COMMENT ON COLUMN cortex.source_read_steps.why IS 'why it was skipped or failed, in words; NULL otherwise';

COMMENT ON COLUMN cortex.source_read_steps.statements IS 'how many statements it sent the source';

COMMENT ON COLUMN cortex.source_read_steps.last_statement IS 'the newest statement it sent, as sent';

COMMENT ON COLUMN cortex.source_read_steps.started_at IS 'when it began';

COMMENT ON COLUMN cortex.source_read_steps.ended_at IS 'when it ended; NULL while it runs';

CREATE INDEX source_read_steps_read ON cortex.source_read_steps USING btree (design, read);

ALTER TABLE cortex.source_read_steps ENABLE ROW LEVEL SECURITY;

CREATE POLICY everyone ON cortex.source_read_steps TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

CREATE POLICY own_engine ON cortex.source_read_steps USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

GRANT SELECT,INSERT ON TABLE cortex.source_read_steps TO cortex_service;
GRANT SELECT ON TABLE cortex.source_read_steps TO cortex_agent;
GRANT SELECT ON TABLE cortex.source_read_steps TO cortex_reader;

GRANT UPDATE(state) ON TABLE cortex.source_read_steps TO cortex_service;

GRANT UPDATE(why) ON TABLE cortex.source_read_steps TO cortex_service;

GRANT UPDATE(statements) ON TABLE cortex.source_read_steps TO cortex_service;

GRANT UPDATE(last_statement) ON TABLE cortex.source_read_steps TO cortex_service;

GRANT UPDATE(ended_at) ON TABLE cortex.source_read_steps TO cortex_service;

RESET ROLE;
