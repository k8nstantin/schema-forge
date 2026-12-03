-- engine_mysql.partitionings: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE engine_mysql_owner;

CREATE TABLE engine_mysql.partitionings (
    id uuid NOT NULL,
    design uuid NOT NULL,
    method text NOT NULL,
    expression text,
    key_algorithm integer,
    partition_count integer,
    sub_method text,
    sub_expression text,
    sub_key_algorithm integer,
    subpartition_count integer,
    CONSTRAINT partitionings_check CHECK ((((sub_method IS NULL) = (sub_expression IS NULL)) OR (sub_method ~~ '%KEY'::text))),
    CONSTRAINT partitionings_key_algorithm_check CHECK ((key_algorithm = ANY (ARRAY[1, 2]))),
    CONSTRAINT partitionings_method_check CHECK ((method = ANY (ARRAY['RANGE'::text, 'RANGE COLUMNS'::text, 'LIST'::text, 'LIST COLUMNS'::text, 'HASH'::text, 'LINEAR HASH'::text, 'KEY'::text, 'LINEAR KEY'::text]))),
    CONSTRAINT partitionings_partition_count_check CHECK ((partition_count >= 1)),
    CONSTRAINT partitionings_sub_key_algorithm_check CHECK ((sub_key_algorithm = ANY (ARRAY[1, 2]))),
    CONSTRAINT partitionings_sub_method_check CHECK ((sub_method = ANY (ARRAY['HASH'::text, 'LINEAR HASH'::text, 'KEY'::text, 'LINEAR KEY'::text]))),
    CONSTRAINT partitionings_subpartition_count_check CHECK ((subpartition_count >= 1)),
    CONSTRAINT partitionings_design_id_key UNIQUE (design, id),
    CONSTRAINT partitionings_pkey PRIMARY KEY (id),
    CONSTRAINT partitionings_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT partitionings_design_id_fkey FOREIGN KEY (design, id) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED
);

COMMENT ON TABLE engine_mysql.partitionings IS 'how a table is partitioned, and its subpartitions: one row per partitioned table, with the same id as the table.';

COMMENT ON COLUMN engine_mysql.partitionings.id IS 'its table''s cortex object';

COMMENT ON COLUMN engine_mysql.partitionings.design IS 'the design';

COMMENT ON COLUMN engine_mysql.partitionings.method IS 'PARTITION BY';

COMMENT ON COLUMN engine_mysql.partitionings.expression IS 'the expression or column list it partitions by, as the server writes it';

COMMENT ON COLUMN engine_mysql.partitionings.key_algorithm IS 'ALGORITHM of a KEY partitioning, where written';

COMMENT ON COLUMN engine_mysql.partitionings.partition_count IS 'PARTITIONS n, where the server writes the count and not each partition';

COMMENT ON COLUMN engine_mysql.partitionings.sub_method IS 'SUBPARTITION BY, where written';

COMMENT ON COLUMN engine_mysql.partitionings.sub_expression IS 'what it subpartitions by';

COMMENT ON COLUMN engine_mysql.partitionings.sub_key_algorithm IS 'ALGORITHM of a KEY subpartitioning, where written';

COMMENT ON COLUMN engine_mysql.partitionings.subpartition_count IS 'SUBPARTITIONS n, where written';

CREATE CONSTRAINT TRIGGER check_flavor AFTER INSERT OR UPDATE ON engine_mysql.partitionings DEFERRABLE INITIALLY IMMEDIATE FOR EACH ROW EXECUTE FUNCTION engine_mysql.check_flavor();

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON engine_mysql.partitionings FOR EACH ROW EXECUTE FUNCTION cortex.log_row();

ALTER TABLE engine_mysql.partitionings ENABLE ROW LEVEL SECURITY;

CREATE POLICY everyone ON engine_mysql.partitionings TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

CREATE POLICY own_engine ON engine_mysql.partitionings USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

GRANT SELECT ON TABLE engine_mysql.partitionings TO cortex_service;
GRANT SELECT ON TABLE engine_mysql.partitionings TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.partitionings TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.partitionings TO engine_mysql_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.partitionings TO cortex_owner;

RESET ROLE;
