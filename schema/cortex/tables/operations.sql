-- cortex.operations: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE cortex_owner;

CREATE TABLE cortex.operations (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    turn uuid NOT NULL,
    "position" integer NOT NULL,
    kind text NOT NULL,
    summary text NOT NULL,
    undoes uuid,
    CONSTRAINT operations_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT operations_kind_check CHECK ((kind ~ '^[a-z][a-z0-9_]*$'::text)),
    CONSTRAINT operations_position_check CHECK (("position" >= 1)),
    CONSTRAINT operations_summary_check CHECK ((length(summary) >= 1)),
    CONSTRAINT operations_design_id_key UNIQUE (design, id),
    CONSTRAINT operations_pkey PRIMARY KEY (id),
    CONSTRAINT operations_turn_position_key UNIQUE (turn, "position"),
    CONSTRAINT operations_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT operations_design_turn_fkey FOREIGN KEY (design, turn) REFERENCES cortex.turns(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT operations_design_undoes_fkey FOREIGN KEY (design, undoes) REFERENCES cortex.turns(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED
);

COMMENT ON TABLE cortex.operations IS 'what a turn did, one operation at a time, each named as the agent and the canvas name it (add_table orders); its row changes are what it changed.';

COMMENT ON COLUMN cortex.operations.id IS 'a UUIDv7 made with its row';

COMMENT ON COLUMN cortex.operations.design IS 'the design';

COMMENT ON COLUMN cortex.operations.turn IS 'the turn it belongs to';

COMMENT ON COLUMN cortex.operations."position" IS 'its place in the turn: 1, 2, 3';

COMMENT ON COLUMN cortex.operations.kind IS 'what it is, as the agent and the canvas name it (add_table)';

COMMENT ON COLUMN cortex.operations.summary IS 'what it did, for people (added table orders)';

COMMENT ON COLUMN cortex.operations.undoes IS 'the turn it undid, for an undo; written by cortex.undo, NULL otherwise';

CREATE INDEX operations_turn ON cortex.operations USING btree (design, turn);

CREATE INDEX operations_undoes ON cortex.operations USING btree (design, undoes);

CREATE TRIGGER check_operation BEFORE INSERT ON cortex.operations FOR EACH ROW EXECUTE FUNCTION cortex.check_operation();

ALTER TABLE cortex.operations ENABLE ROW LEVEL SECURITY;

CREATE POLICY everyone ON cortex.operations TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

CREATE POLICY own_engine ON cortex.operations USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

GRANT SELECT,INSERT ON TABLE cortex.operations TO cortex_service;
GRANT SELECT,INSERT ON TABLE cortex.operations TO cortex_agent;
GRANT SELECT ON TABLE cortex.operations TO cortex_reader;
GRANT SELECT,INSERT ON TABLE cortex.operations TO insight_service;
GRANT SELECT,INSERT ON TABLE cortex.operations TO knowledge_service;
GRANT SELECT,INSERT ON TABLE cortex.operations TO ui_service;
GRANT SELECT,INSERT ON TABLE cortex.operations TO engine_mysql_service;

RESET ROLE;
