-- cortex.row_changes: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE cortex_owner;

CREATE TABLE cortex.row_changes (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    operation uuid NOT NULL,
    tab text NOT NULL,
    row_id uuid NOT NULL,
    action text NOT NULL,
    before jsonb,
    after jsonb,
    CONSTRAINT row_changes_action_check CHECK ((action = ANY (ARRAY['insert'::text, 'update'::text, 'delete'::text]))),
    CONSTRAINT row_changes_check CHECK ((((before IS NULL) = (action = 'insert'::text)) AND ((after IS NULL) = (action = 'delete'::text)))),
    CONSTRAINT row_changes_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT row_changes_tab_check CHECK ((tab ~ '^[a-z][a-z0-9_]*\.[a-z][a-z0-9_]*$'::text)),
    CONSTRAINT row_changes_design_id_key UNIQUE (design, id),
    CONSTRAINT row_changes_pkey PRIMARY KEY (id),
    CONSTRAINT row_changes_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT row_changes_design_operation_fkey FOREIGN KEY (design, operation) REFERENCES cortex.operations(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED
);

COMMENT ON TABLE cortex.row_changes IS 'the log: every row an operation inserted, updated or deleted in any table of the model or a plugin, with its values before and after; written only by the trigger cortex.log_row, never by a person, the app or the agent.';

COMMENT ON COLUMN cortex.row_changes.id IS 'a UUIDv7 made with its row: the log reads in this order';

COMMENT ON COLUMN cortex.row_changes.design IS 'the design';

COMMENT ON COLUMN cortex.row_changes.operation IS 'the operation that changed the row';

COMMENT ON COLUMN cortex.row_changes.tab IS 'the table changed, with its namespace (engine_mysql.tables)';

COMMENT ON COLUMN cortex.row_changes.row_id IS 'the row''s id';

COMMENT ON COLUMN cortex.row_changes.action IS 'what was done to it';

COMMENT ON COLUMN cortex.row_changes.before IS 'the row before, every column; NULL for an insert';

COMMENT ON COLUMN cortex.row_changes.after IS 'the row after, every column; NULL for a delete';

CREATE INDEX row_changes_operation ON cortex.row_changes USING btree (design, operation);

CREATE INDEX row_changes_row ON cortex.row_changes USING btree (design, row_id);

ALTER TABLE cortex.row_changes ENABLE ROW LEVEL SECURITY;

CREATE POLICY everyone ON cortex.row_changes TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

CREATE POLICY own_engine ON cortex.row_changes USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

GRANT SELECT ON TABLE cortex.row_changes TO cortex_service;
GRANT SELECT ON TABLE cortex.row_changes TO cortex_agent;
GRANT SELECT ON TABLE cortex.row_changes TO cortex_reader;

RESET ROLE;
