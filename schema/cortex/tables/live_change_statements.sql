-- cortex.live_change_statements: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE cortex_owner;

CREATE TABLE cortex.live_change_statements (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    change uuid NOT NULL,
    "position" integer NOT NULL,
    statement text NOT NULL,
    outcome text NOT NULL,
    errno integer,
    sqlstate text,
    message text,
    sent_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT live_change_statements_check CHECK (((outcome = 'refused'::text) = ((errno IS NOT NULL) AND (message IS NOT NULL)))),
    CONSTRAINT live_change_statements_errno_check CHECK (((errno IS NULL) = (sqlstate IS NULL))),
    CONSTRAINT live_change_statements_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT live_change_statements_message_check CHECK ((length(message) >= 1)),
    CONSTRAINT live_change_statements_outcome_check CHECK ((outcome = ANY (ARRAY['answered'::text, 'refused'::text, 'lost'::text]))),
    CONSTRAINT live_change_statements_position_check CHECK (("position" >= 1)),
    CONSTRAINT live_change_statements_sqlstate_check CHECK ((sqlstate ~ '^[0-9A-Z]{5}$'::text)),
    CONSTRAINT live_change_statements_statement_check CHECK ((length(statement) >= 1)),
    CONSTRAINT live_change_statements_change_position_key UNIQUE (change, "position"),
    CONSTRAINT live_change_statements_design_id_key UNIQUE (design, id),
    CONSTRAINT live_change_statements_pkey PRIMARY KEY (id),
    CONSTRAINT live_change_statements_design_change_fkey FOREIGN KEY (design, change) REFERENCES cortex.live_changes(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT live_change_statements_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED
);

COMMENT ON TABLE cortex.live_change_statements IS 'every statement a live change ran, in order, exactly as sent, with the server''s answer; the run log super mode shows';

COMMENT ON COLUMN cortex.live_change_statements.id IS 'a UUIDv7 made with its row';

COMMENT ON COLUMN cortex.live_change_statements.design IS 'the design';

COMMENT ON COLUMN cortex.live_change_statements.change IS 'the live change';

COMMENT ON COLUMN cortex.live_change_statements."position" IS 'its place in the script: 1 first';

COMMENT ON COLUMN cortex.live_change_statements.statement IS 'the statement, exactly as sent';

COMMENT ON COLUMN cortex.live_change_statements.outcome IS 'answered; refused, with the server''s error; lost';

COMMENT ON COLUMN cortex.live_change_statements.errno IS 'the server''s error number when refused or lost';

COMMENT ON COLUMN cortex.live_change_statements.sqlstate IS 'its SQLSTATE';

COMMENT ON COLUMN cortex.live_change_statements.message IS 'the server''s message, exactly as it gave it';

COMMENT ON COLUMN cortex.live_change_statements.sent_at IS 'when it was sent';

CREATE INDEX live_change_statements_change ON cortex.live_change_statements USING btree (design, change);

ALTER TABLE cortex.live_change_statements ENABLE ROW LEVEL SECURITY;

CREATE POLICY everyone ON cortex.live_change_statements TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

CREATE POLICY own_engine ON cortex.live_change_statements USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

GRANT SELECT,INSERT ON TABLE cortex.live_change_statements TO cortex_service;
GRANT SELECT ON TABLE cortex.live_change_statements TO cortex_agent;
GRANT SELECT ON TABLE cortex.live_change_statements TO cortex_reader;

RESET ROLE;
