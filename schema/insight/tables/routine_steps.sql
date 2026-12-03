-- insight.routine_steps: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE insight_owner;

CREATE TABLE insight.routine_steps (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    object uuid NOT NULL,
    "position" integer NOT NULL,
    parent uuid,
    branch text,
    statement text NOT NULL,
    line integer NOT NULL,
    on_table uuid,
    uses_index uuid,
    scans boolean,
    calls uuid,
    on_error boolean DEFAULT false NOT NULL,
    CONSTRAINT routine_steps_branch_check CHECK ((length(branch) >= 1)),
    CONSTRAINT routine_steps_check CHECK (((parent IS NULL) = (branch IS NULL))),
    CONSTRAINT routine_steps_scans_check CHECK ((NOT (scans AND (uses_index IS NOT NULL)))),
    CONSTRAINT routine_steps_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT routine_steps_line_check CHECK ((line >= 1)),
    CONSTRAINT routine_steps_position_check CHECK (("position" >= 1)),
    CONSTRAINT routine_steps_statement_check CHECK ((length(statement) >= 1)),
    CONSTRAINT routine_steps_design_id_key UNIQUE (design, id),
    CONSTRAINT routine_steps_design_object_position_key UNIQUE (design, object, "position"),
    CONSTRAINT routine_steps_pkey PRIMARY KEY (id),
    CONSTRAINT routine_steps_design_calls_fkey FOREIGN KEY (design, calls) REFERENCES cortex.objects(design, id) ON DELETE SET NULL (calls) DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT routine_steps_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT routine_steps_design_object_fkey FOREIGN KEY (design, object) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT routine_steps_design_on_table_fkey FOREIGN KEY (design, on_table) REFERENCES cortex.objects(design, id) ON DELETE SET NULL (on_table) DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT routine_steps_design_parent_fkey FOREIGN KEY (design, parent) REFERENCES insight.routine_steps(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT routine_steps_design_uses_index_fkey FOREIGN KEY (design, uses_index) REFERENCES cortex.indexes(design, id) ON DELETE SET NULL (uses_index) DEFERRABLE INITIALLY DEFERRED
);

COMMENT ON TABLE insight.routine_steps IS 'a step of a routine''s body, read from the body, in order: its statement, the branch it is in, the table it reads or writes, the index it can use or the scan it makes, the routine it calls, and whether it runs on an error';

COMMENT ON COLUMN insight.routine_steps.id IS 'a UUIDv7 made with its row';

COMMENT ON COLUMN insight.routine_steps.design IS 'the design';

COMMENT ON COLUMN insight.routine_steps.object IS 'the routine (a procedure, a function, a trigger''s or an event''s body)';

COMMENT ON COLUMN insight.routine_steps."position" IS 'its place in the body: 1 first';

COMMENT ON COLUMN insight.routine_steps.parent IS 'the step whose branch it is in; NULL at the top';

COMMENT ON COLUMN insight.routine_steps.branch IS 'the branch''s condition, as written (RequestID = 6; else); NULL at the top';

COMMENT ON COLUMN insight.routine_steps.statement IS 'its statement, as written';

COMMENT ON COLUMN insight.routine_steps.line IS 'the line of the body it starts on';

COMMENT ON COLUMN insight.routine_steps.on_table IS 'the table it reads or writes; NULL for none, or a name not in the design';

COMMENT ON COLUMN insight.routine_steps.uses_index IS 'the index its condition can use; NULL where none can';

COMMENT ON COLUMN insight.routine_steps.scans IS 'true when it reads a table with no index its condition can use; NULL where it reads no table';

COMMENT ON COLUMN insight.routine_steps.calls IS 'the routine it calls; NULL for none';

COMMENT ON COLUMN insight.routine_steps.on_error IS 'true for a step that runs on an error (a handler''s)';

CREATE INDEX routine_steps_calls ON insight.routine_steps USING btree (design, calls);

CREATE INDEX routine_steps_on_table ON insight.routine_steps USING btree (design, on_table);

CREATE INDEX routine_steps_parent ON insight.routine_steps USING btree (design, parent);

CREATE INDEX routine_steps_uses_index ON insight.routine_steps USING btree (design, uses_index);

ALTER TABLE insight.routine_steps ENABLE ROW LEVEL SECURITY;

CREATE POLICY everyone ON insight.routine_steps TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

CREATE POLICY own_engine ON insight.routine_steps USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

GRANT SELECT ON TABLE insight.routine_steps TO cortex_service;
GRANT SELECT ON TABLE insight.routine_steps TO cortex_agent;
GRANT SELECT ON TABLE insight.routine_steps TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE insight.routine_steps TO insight_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE insight.routine_steps TO cortex_owner;

RESET ROLE;
