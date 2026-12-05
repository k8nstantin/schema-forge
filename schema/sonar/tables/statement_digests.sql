-- sonar.statement_digests: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file).
-- Partitioned by capture: a statistics capture's own table is made by sonar.open_capture and dropped by sonar.drop_capture
SET ROLE sonar_owner;

CREATE TABLE sonar.statement_digests (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    capture uuid NOT NULL,
    namespace uuid NOT NULL,
    object uuid,
    digest text NOT NULL,
    statement text NOT NULL,
    executions bigint NOT NULL,
    rows_examined bigint,
    rows_returned bigint,
    total_time_us bigint,
    since timestamp with time zone,
    CONSTRAINT statement_digests_digest_check CHECK ((length(digest) >= 1)),
    CONSTRAINT statement_digests_executions_check CHECK ((executions >= 0)),
    CONSTRAINT statement_digests_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT statement_digests_rows_examined_check CHECK ((rows_examined >= 0)),
    CONSTRAINT statement_digests_rows_returned_check CHECK ((rows_returned >= 0)),
    CONSTRAINT statement_digests_statement_check CHECK ((length(statement) >= 1)),
    CONSTRAINT statement_digests_total_time_us_check CHECK ((total_time_us >= 0)),
    CONSTRAINT statement_digests_capture_namespace_digest_key UNIQUE (capture, namespace, digest),
    CONSTRAINT statement_digests_pkey PRIMARY KEY (capture, id),
    CONSTRAINT statement_digests_capture_fkey FOREIGN KEY (capture) REFERENCES sonar.captures(id) ON DELETE CASCADE,
    CONSTRAINT statement_digests_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT statement_digests_design_namespace_fkey FOREIGN KEY (design, namespace) REFERENCES cortex.namespaces(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT statement_digests_design_object_fkey FOREIGN KEY (design, object) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED
) PARTITION BY LIST (capture);

COMMENT ON TABLE sonar.statement_digests IS 'a statement shape the server counted since its counters started, read by a statistics capture (its table its own, compared over time), with the routine that ran it where the server says: how often, rows examined against rows returned, the time it took';

COMMENT ON COLUMN sonar.statement_digests.id IS 'a UUIDv7 made with its row';

COMMENT ON COLUMN sonar.statement_digests.design IS 'the design the statement ran against';

COMMENT ON COLUMN sonar.statement_digests.capture IS 'the statistics capture that read it: its partition';

COMMENT ON COLUMN sonar.statement_digests.namespace IS 'the database the statement ran in, as the server keys a digest by it (MySQL''s SCHEMA_NAME): the same statement in two databases is two rows; one the server names no database for, or one outside the design, is not the design''s and is not kept';

COMMENT ON COLUMN sonar.statement_digests.object IS 'the routine, trigger or event that ran it; NULL when the server does not say';

COMMENT ON COLUMN sonar.statement_digests.digest IS 'the server''s digest of the statement (MySQL''s DIGEST, PostgreSQL''s queryid)';

COMMENT ON COLUMN sonar.statement_digests.statement IS 'the statement''s shape, as the server gives it';

COMMENT ON COLUMN sonar.statement_digests.executions IS 'times run';

COMMENT ON COLUMN sonar.statement_digests.rows_examined IS 'rows examined in all, where the server counts them';

COMMENT ON COLUMN sonar.statement_digests.rows_returned IS 'rows returned in all';

COMMENT ON COLUMN sonar.statement_digests.total_time_us IS 'time taken in all, in microseconds';

COMMENT ON COLUMN sonar.statement_digests.since IS 'since when the server counted';

CREATE INDEX statement_digests_namespace ON sonar.statement_digests USING btree (design, namespace);

CREATE INDEX statement_digests_object ON sonar.statement_digests USING btree (design, object);

ALTER TABLE sonar.statement_digests ENABLE ROW LEVEL SECURITY;

CREATE POLICY everyone ON sonar.statement_digests TO cortex_owner, cortex_service, cortex_agent, cortex_reader, sonar_service USING (true) WITH CHECK (true);

CREATE POLICY own_engine ON sonar.statement_digests USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

GRANT SELECT,INSERT ON TABLE sonar.statement_digests TO sonar_service;
GRANT SELECT ON TABLE sonar.statement_digests TO cortex_service;
GRANT SELECT ON TABLE sonar.statement_digests TO cortex_agent;
GRANT SELECT ON TABLE sonar.statement_digests TO cortex_reader;

RESET ROLE;
