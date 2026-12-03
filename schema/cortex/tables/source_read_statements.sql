-- cortex.source_read_statements: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE cortex_owner;

CREATE TABLE cortex.source_read_statements (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    read uuid NOT NULL,
    step uuid NOT NULL,
    "position" integer NOT NULL,
    statement text NOT NULL,
    outcome text NOT NULL,
    rows_returned bigint,
    errno integer,
    sqlstate text,
    message text,
    sent_at timestamp with time zone DEFAULT now() NOT NULL,
    answered_at timestamp with time zone,
    CONSTRAINT source_read_statements_check CHECK (((outcome = 'refused'::text) = ((errno IS NOT NULL) AND (message IS NOT NULL)))),
    CONSTRAINT source_read_statements_errno_check CHECK (((errno IS NULL) = (sqlstate IS NULL))),
    CONSTRAINT source_read_statements_outcome_check2 CHECK (((outcome <> 'answered'::text) OR (rows_returned IS NOT NULL))),
    CONSTRAINT source_read_statements_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT source_read_statements_message_check CHECK ((length(message) >= 1)),
    CONSTRAINT source_read_statements_outcome_check CHECK ((outcome = ANY (ARRAY['answered'::text, 'refused'::text, 'lost'::text]))),
    CONSTRAINT source_read_statements_position_check CHECK (("position" >= 1)),
    CONSTRAINT source_read_statements_rows_returned_check CHECK ((rows_returned >= 0)),
    CONSTRAINT source_read_statements_sqlstate_check CHECK ((sqlstate ~ '^[0-9A-Z]{5}$'::text)),
    CONSTRAINT source_read_statements_statement_check CHECK ((length(statement) >= 1)),
    CONSTRAINT source_read_statements_design_id_key UNIQUE (design, id),
    CONSTRAINT source_read_statements_pkey PRIMARY KEY (id),
    CONSTRAINT source_read_statements_read_position_key UNIQUE (read, "position"),
    CONSTRAINT source_read_statements_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT source_read_statements_design_read_fkey FOREIGN KEY (design, read) REFERENCES cortex.source_reads(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT source_read_statements_design_step_fkey FOREIGN KEY (design, step) REFERENCES cortex.source_read_steps(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED
);

COMMENT ON TABLE cortex.source_read_statements IS 'every statement an extract sends, in order, exactly as sent, with the server''s answer: the rows it returned, or its refusal in the server''s own words, or the connection lost; what the extract screen''s terminal types';

COMMENT ON COLUMN cortex.source_read_statements.id IS 'a UUIDv7 made with its row';

COMMENT ON COLUMN cortex.source_read_statements.design IS 'the design the extract fills';

COMMENT ON COLUMN cortex.source_read_statements.read IS 'the extract';

COMMENT ON COLUMN cortex.source_read_statements.step IS 'the step it was sent in';

COMMENT ON COLUMN cortex.source_read_statements."position" IS 'its place among the extract''s statements: 1 first';

COMMENT ON COLUMN cortex.source_read_statements.statement IS 'the statement, exactly as sent';

COMMENT ON COLUMN cortex.source_read_statements.outcome IS 'answered; refused, with the server''s error; lost: the connection dropped';

COMMENT ON COLUMN cortex.source_read_statements.rows_returned IS 'how many rows it returned, when answered';

COMMENT ON COLUMN cortex.source_read_statements.errno IS 'the server''s error number when refused or lost';

COMMENT ON COLUMN cortex.source_read_statements.sqlstate IS 'its SQLSTATE';

COMMENT ON COLUMN cortex.source_read_statements.message IS 'the server''s message, exactly as it gave it';

COMMENT ON COLUMN cortex.source_read_statements.sent_at IS 'when it was sent';

COMMENT ON COLUMN cortex.source_read_statements.answered_at IS 'when the answer came; NULL while it runs';

CREATE INDEX source_read_statements_read ON cortex.source_read_statements USING btree (design, read);

CREATE INDEX source_read_statements_step ON cortex.source_read_statements USING btree (design, step);

ALTER TABLE cortex.source_read_statements ENABLE ROW LEVEL SECURITY;

CREATE POLICY everyone ON cortex.source_read_statements TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

CREATE POLICY own_engine ON cortex.source_read_statements USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

GRANT SELECT,INSERT ON TABLE cortex.source_read_statements TO cortex_service;
GRANT SELECT ON TABLE cortex.source_read_statements TO cortex_agent;
GRANT SELECT ON TABLE cortex.source_read_statements TO cortex_reader;

GRANT UPDATE(outcome) ON TABLE cortex.source_read_statements TO cortex_service;

GRANT UPDATE(rows_returned) ON TABLE cortex.source_read_statements TO cortex_service;

GRANT UPDATE(errno) ON TABLE cortex.source_read_statements TO cortex_service;

GRANT UPDATE(sqlstate) ON TABLE cortex.source_read_statements TO cortex_service;

GRANT UPDATE(message) ON TABLE cortex.source_read_statements TO cortex_service;

GRANT UPDATE(answered_at) ON TABLE cortex.source_read_statements TO cortex_service;

RESET ROLE;
