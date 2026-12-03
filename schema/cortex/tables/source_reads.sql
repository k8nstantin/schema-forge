-- cortex.source_reads: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE cortex_owner;

CREATE TABLE cortex.source_reads (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    connection uuid,
    scope uuid,
    turn uuid,
    started_at timestamp with time zone DEFAULT now() NOT NULL,
    ended_at timestamp with time zone,
    outcome text DEFAULT 'running'::text NOT NULL,
    source_version text,
    flavor text,
    source_identity text,
    account text,
    connections integer NOT NULL,
    objects integer,
    statements integer,
    error text,
    CONSTRAINT source_reads_check CHECK (((outcome = 'running'::text) = (ended_at IS NULL))),
    CONSTRAINT source_reads_outcome_check2 CHECK (((outcome <> 'stored'::text) OR (turn IS NOT NULL))),
    CONSTRAINT source_reads_connections_check CHECK ((connections >= 1)),
    CONSTRAINT source_reads_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT source_reads_objects_check CHECK ((objects >= 0)),
    CONSTRAINT source_reads_outcome_check CHECK ((outcome = ANY (ARRAY['running'::text, 'stored'::text, 'failed'::text]))),
    CONSTRAINT source_reads_statements_check CHECK ((statements >= 0)),
    CONSTRAINT source_reads_design_id_key UNIQUE (design, id),
    CONSTRAINT source_reads_pkey PRIMARY KEY (id),
    CONSTRAINT source_reads_connection_fkey FOREIGN KEY (connection) REFERENCES cortex.workspace_connections(id) ON DELETE SET NULL,
    CONSTRAINT source_reads_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT source_reads_design_turn_fkey FOREIGN KEY (design, turn) REFERENCES cortex.turns(design, id) DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT source_reads_scope_fkey FOREIGN KEY (scope) REFERENCES cortex.read_scopes(id) ON DELETE SET NULL
);

COMMENT ON TABLE cortex.source_reads IS 'every read of a source into a design, as it runs and once it ended: what the source gave and how it went; never logged, so it outlives its connection and its import turn''s undo';

COMMENT ON COLUMN cortex.source_reads.id IS 'a UUIDv7 made with its row';

COMMENT ON COLUMN cortex.source_reads.design IS 'the design it reads into';

COMMENT ON COLUMN cortex.source_reads.connection IS 'the connection it read; NULL once that connection is removed, the read kept';

COMMENT ON COLUMN cortex.source_reads.scope IS 'what it was asked to read; NULL once its connection is removed';

COMMENT ON COLUMN cortex.source_reads.turn IS 'its import turn: NULL from the moment it claims its connection until the turn opens, never NULL once stored';

COMMENT ON COLUMN cortex.source_reads.started_at IS 'when it began';

COMMENT ON COLUMN cortex.source_reads.ended_at IS 'when it ended; NULL while it runs';

COMMENT ON COLUMN cortex.source_reads.outcome IS 'running, stored, or failed';

COMMENT ON COLUMN cortex.source_reads.source_version IS 'the version the source gave, as it gave it';

COMMENT ON COLUMN cortex.source_reads.flavor IS 'the flavor the engine found it to be';

COMMENT ON COLUMN cortex.source_reads.source_identity IS 'the source''s own identity as it gives it (MySQL: @@server_uuid), so two reads of one system are known as one; NULL for a source that gives none';

COMMENT ON COLUMN cortex.source_reads.account IS 'the account it read as, as the source named it';

COMMENT ON COLUMN cortex.source_reads.connections IS 'how many connections to the source it held at once';

COMMENT ON COLUMN cortex.source_reads.objects IS 'how many objects it stored';

COMMENT ON COLUMN cortex.source_reads.statements IS 'how many statements it sent the source';

COMMENT ON COLUMN cortex.source_reads.error IS 'where and why it failed, in words, never a secret; NULL unless it failed';

CREATE INDEX source_reads_connection ON cortex.source_reads USING btree (connection);

CREATE UNIQUE INDEX source_reads_one_running ON cortex.source_reads USING btree (connection) WHERE (outcome = 'running'::text);

CREATE INDEX source_reads_scope ON cortex.source_reads USING btree (scope);

CREATE INDEX source_reads_turn ON cortex.source_reads USING btree (design, turn);

ALTER TABLE cortex.source_reads ENABLE ROW LEVEL SECURITY;

CREATE POLICY everyone ON cortex.source_reads TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

CREATE POLICY own_engine ON cortex.source_reads USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

GRANT SELECT,INSERT ON TABLE cortex.source_reads TO cortex_service;
GRANT SELECT ON TABLE cortex.source_reads TO cortex_agent;
GRANT SELECT ON TABLE cortex.source_reads TO cortex_reader;
GRANT REFERENCES ON TABLE cortex.source_reads TO insight_owner;
GRANT REFERENCES ON TABLE cortex.source_reads TO knowledge_owner;
GRANT REFERENCES ON TABLE cortex.source_reads TO ui_owner;
GRANT REFERENCES ON TABLE cortex.source_reads TO engine_mysql_owner;

GRANT UPDATE(turn) ON TABLE cortex.source_reads TO cortex_service;

GRANT UPDATE(ended_at) ON TABLE cortex.source_reads TO cortex_service;

GRANT UPDATE(outcome) ON TABLE cortex.source_reads TO cortex_service;

GRANT UPDATE(source_version) ON TABLE cortex.source_reads TO cortex_service;

GRANT UPDATE(flavor) ON TABLE cortex.source_reads TO cortex_service;

GRANT UPDATE(source_identity) ON TABLE cortex.source_reads TO cortex_service;

GRANT UPDATE(objects) ON TABLE cortex.source_reads TO cortex_service;

GRANT UPDATE(statements) ON TABLE cortex.source_reads TO cortex_service;

GRANT UPDATE(error) ON TABLE cortex.source_reads TO cortex_service;

RESET ROLE;
