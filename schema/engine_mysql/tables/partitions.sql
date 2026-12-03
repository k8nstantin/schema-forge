-- engine_mysql.partitions: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE engine_mysql_owner;

CREATE TABLE engine_mysql.partitions (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    partitioning uuid NOT NULL,
    parent uuid,
    "position" integer NOT NULL,
    name text NOT NULL,
    "values" text,
    engine text,
    comment text,
    data_directory text,
    index_directory text,
    max_rows bigint,
    min_rows bigint,
    tablespace text,
    flavor_options jsonb DEFAULT '{}'::jsonb NOT NULL,
    CONSTRAINT partitions_flavor_options_check CHECK ((jsonb_typeof(flavor_options) = 'object'::text)),
    CONSTRAINT partitions_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT partitions_name_check CHECK ((length(name) >= 1)),
    CONSTRAINT partitions_position_check CHECK (("position" >= 1)),
    CONSTRAINT partitions_design_id_key UNIQUE (design, id),
    CONSTRAINT partitions_partitioning_name_key UNIQUE (partitioning, name) DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT partitions_partitioning_parent_position_key UNIQUE NULLS NOT DISTINCT (partitioning, parent, "position") DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT partitions_pkey PRIMARY KEY (id),
    CONSTRAINT partitions_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT partitions_design_parent_fkey FOREIGN KEY (design, parent) REFERENCES engine_mysql.partitions(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
    CONSTRAINT partitions_design_partitioning_fkey FOREIGN KEY (design, partitioning) REFERENCES engine_mysql.partitionings(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED
);

COMMENT ON TABLE engine_mysql.partitions IS 'the partitions of a partitioned table in order, and each one''s subpartitions under it, with the options each writes.';

COMMENT ON COLUMN engine_mysql.partitions.id IS 'a UUIDv7 made with its row';

COMMENT ON COLUMN engine_mysql.partitions.design IS 'the design';

COMMENT ON COLUMN engine_mysql.partitions.partitioning IS 'the table''s partitioning';

COMMENT ON COLUMN engine_mysql.partitions.parent IS 'for a subpartition, its partition; NULL for a partition';

COMMENT ON COLUMN engine_mysql.partitions."position" IS 'its place among its siblings, as the server orders them';

COMMENT ON COLUMN engine_mysql.partitions.name IS 'as the server names it (p0)';

COMMENT ON COLUMN engine_mysql.partitions."values" IS 'VALUES LESS THAN (...) or VALUES IN (...), as written; NULL for HASH and KEY';

COMMENT ON COLUMN engine_mysql.partitions.engine IS 'ENGINE, where written';

COMMENT ON COLUMN engine_mysql.partitions.comment IS 'COMMENT, where written';

COMMENT ON COLUMN engine_mysql.partitions.data_directory IS 'DATA DIRECTORY, where written';

COMMENT ON COLUMN engine_mysql.partitions.index_directory IS 'INDEX DIRECTORY, where written';

COMMENT ON COLUMN engine_mysql.partitions.max_rows IS 'MAX_ROWS, where written';

COMMENT ON COLUMN engine_mysql.partitions.min_rows IS 'MIN_ROWS, where written';

COMMENT ON COLUMN engine_mysql.partitions.tablespace IS 'TABLESPACE, where written';

COMMENT ON COLUMN engine_mysql.partitions.flavor_options IS 'what only its flavor says of it, by the keys its flavor declares';

CREATE INDEX partitions_parent ON engine_mysql.partitions USING btree (design, parent);

CREATE INDEX partitions_partitioning ON engine_mysql.partitions USING btree (design, partitioning);

CREATE CONSTRAINT TRIGGER check_flavor AFTER INSERT OR UPDATE ON engine_mysql.partitions DEFERRABLE INITIALLY IMMEDIATE FOR EACH ROW EXECUTE FUNCTION engine_mysql.check_flavor();

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON engine_mysql.partitions FOR EACH ROW EXECUTE FUNCTION cortex.log_row();

ALTER TABLE engine_mysql.partitions ENABLE ROW LEVEL SECURITY;

CREATE POLICY everyone ON engine_mysql.partitions TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

CREATE POLICY own_engine ON engine_mysql.partitions USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

GRANT SELECT ON TABLE engine_mysql.partitions TO cortex_service;
GRANT SELECT ON TABLE engine_mysql.partitions TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.partitions TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.partitions TO engine_mysql_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.partitions TO cortex_owner;

RESET ROLE;
