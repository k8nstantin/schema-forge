-- engine_mysql.histograms: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE engine_mysql_owner;

CREATE TABLE engine_mysql.histograms (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    "column" uuid NOT NULL,
    buckets integer NOT NULL,
    auto_update boolean,
    CONSTRAINT histograms_buckets_check CHECK (((buckets >= 1) AND (buckets <= 1024))),
    CONSTRAINT histograms_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT histograms_design_column_key UNIQUE (design, "column") DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT histograms_design_id_key UNIQUE (design, id),
    CONSTRAINT histograms_pkey PRIMARY KEY (id),
    CONSTRAINT histograms_design_column_fkey FOREIGN KEY (design, "column") REFERENCES cortex.columns(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT histograms_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED
);

COMMENT ON TABLE engine_mysql.histograms IS 'a column''s histogram as asked for (ANALYZE TABLE ... UPDATE HISTOGRAM ON column WITH n BUCKETS [AUTO UPDATE], 8.0 and later): the bucket count and how it is kept; its buckets are statistics of the data, never kept';

COMMENT ON COLUMN engine_mysql.histograms.id IS 'a UUIDv7 made with its row';

COMMENT ON COLUMN engine_mysql.histograms.design IS 'the design';

COMMENT ON COLUMN engine_mysql.histograms."column" IS 'the column it is of';

COMMENT ON COLUMN engine_mysql.histograms.buckets IS 'WITH n BUCKETS (the histogram''s number-of-buckets-specified)';

COMMENT ON COLUMN engine_mysql.histograms.auto_update IS 'AUTO UPDATE: true; MANUAL UPDATE: false (its auto-update, 8.4 and later); NULL before 8.4, which has neither';

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON engine_mysql.histograms FOR EACH ROW EXECUTE FUNCTION cortex.log_row();

ALTER TABLE engine_mysql.histograms ENABLE ROW LEVEL SECURITY;

CREATE POLICY everyone ON engine_mysql.histograms TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

CREATE POLICY own_engine ON engine_mysql.histograms USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

GRANT SELECT ON TABLE engine_mysql.histograms TO cortex_service;
GRANT SELECT ON TABLE engine_mysql.histograms TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.histograms TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.histograms TO engine_mysql_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.histograms TO cortex_owner;

RESET ROLE;
