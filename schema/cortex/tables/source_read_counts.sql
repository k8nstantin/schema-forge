-- cortex.source_read_counts: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE cortex_owner;

CREATE TABLE cortex.source_read_counts (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    step uuid NOT NULL,
    "position" integer NOT NULL,
    label text NOT NULL,
    value integer NOT NULL,
    CONSTRAINT source_read_counts_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT source_read_counts_label_check CHECK ((length(label) >= 1)),
    CONSTRAINT source_read_counts_position_check CHECK (("position" >= 1)),
    CONSTRAINT source_read_counts_value_check CHECK ((value >= 0)),
    CONSTRAINT source_read_counts_design_id_key UNIQUE (design, id),
    CONSTRAINT source_read_counts_pkey PRIMARY KEY (id),
    CONSTRAINT source_read_counts_step_position_key UNIQUE (step, "position"),
    CONSTRAINT source_read_counts_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT source_read_counts_design_step_fkey FOREIGN KEY (design, step) REFERENCES cortex.source_read_steps(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED
);

COMMENT ON TABLE cortex.source_read_counts IS 'what a step of a read gathered, counted (tables, views, foreign keys)';

COMMENT ON COLUMN cortex.source_read_counts.id IS 'a UUIDv7 made with its row';

COMMENT ON COLUMN cortex.source_read_counts.design IS 'the design';

COMMENT ON COLUMN cortex.source_read_counts.step IS 'the step';

COMMENT ON COLUMN cortex.source_read_counts."position" IS 'its place among the step''s counts';

COMMENT ON COLUMN cortex.source_read_counts.label IS 'what is counted, in words (tables)';

COMMENT ON COLUMN cortex.source_read_counts.value IS 'how many';

CREATE INDEX source_read_counts_step ON cortex.source_read_counts USING btree (design, step);

ALTER TABLE cortex.source_read_counts ENABLE ROW LEVEL SECURITY;

CREATE POLICY everyone ON cortex.source_read_counts TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

CREATE POLICY own_engine ON cortex.source_read_counts USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

GRANT SELECT,INSERT ON TABLE cortex.source_read_counts TO cortex_service;
GRANT SELECT ON TABLE cortex.source_read_counts TO cortex_agent;
GRANT SELECT ON TABLE cortex.source_read_counts TO cortex_reader;

RESET ROLE;
