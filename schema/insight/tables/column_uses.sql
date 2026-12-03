-- insight.column_uses: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE insight_owner;

CREATE TABLE insight.column_uses (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    "column" uuid NOT NULL,
    object uuid NOT NULL,
    verb text NOT NULL,
    value text,
    line integer NOT NULL,
    statement text NOT NULL,
    "position" integer NOT NULL,
    CONSTRAINT column_uses_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT column_uses_line_check CHECK ((line >= 1)),
    CONSTRAINT column_uses_position_check CHECK (("position" >= 1)),
    CONSTRAINT column_uses_statement_check CHECK ((length(statement) >= 1)),
    CONSTRAINT column_uses_verb_check CHECK ((verb ~ '^[a-z][a-z0-9_]*$'::text)),
    CONSTRAINT column_uses_design_id_key UNIQUE (design, id),
    CONSTRAINT column_uses_design_object_position_key UNIQUE (design, object, "position"),
    CONSTRAINT column_uses_pkey PRIMARY KEY (id),
    CONSTRAINT column_uses_design_column_fkey FOREIGN KEY (design, "column") REFERENCES cortex.columns(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT column_uses_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT column_uses_design_object_fkey FOREIGN KEY (design, object) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED
);

COMMENT ON TABLE insight.column_uses IS 'a column as a body uses it, read from the body: what it sets the column to, what it compares it with, what it filters, orders or groups on; a column''s life is its sets in order';

COMMENT ON COLUMN insight.column_uses.id IS 'a UUIDv7 made with its row';

COMMENT ON COLUMN insight.column_uses.design IS 'the design';

COMMENT ON COLUMN insight.column_uses."column" IS 'the column used';

COMMENT ON COLUMN insight.column_uses.object IS 'the object whose body uses it (a procedure, a trigger, a view, an event)';

COMMENT ON COLUMN insight.column_uses.verb IS 'how, a word of an open vocabulary: sets, reads, compares, filters, orders, groups';

COMMENT ON COLUMN insight.column_uses.value IS 'the value it sets or compares with, exactly as written (''X'', 6); NULL where none is written';

COMMENT ON COLUMN insight.column_uses.line IS 'the line of the body it is on';

COMMENT ON COLUMN insight.column_uses.statement IS 'the statement it is in, as written';

COMMENT ON COLUMN insight.column_uses."position" IS 'its place among the object''s column uses, in the order read';

CREATE INDEX column_uses_column ON insight.column_uses USING btree (design, "column");

ALTER TABLE insight.column_uses ENABLE ROW LEVEL SECURITY;

CREATE POLICY everyone ON insight.column_uses TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

CREATE POLICY own_engine ON insight.column_uses USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

GRANT SELECT ON TABLE insight.column_uses TO cortex_service;
GRANT SELECT ON TABLE insight.column_uses TO cortex_agent;
GRANT SELECT ON TABLE insight.column_uses TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE insight.column_uses TO insight_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE insight.column_uses TO cortex_owner;

RESET ROLE;
