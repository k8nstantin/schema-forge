-- knowledge.traits: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE knowledge_owner;

CREATE TABLE knowledge.traits (
    id uuid DEFAULT uuidv7() NOT NULL,
    engine text NOT NULL,
    object_kind text,
    key text NOT NULL,
    table_name text NOT NULL,
    column_name text NOT NULL,
    joins_by text DEFAULT 'id'::text NOT NULL,
    CONSTRAINT traits_check CHECK ((split_part(object_kind, '/'::text, 1) = engine)),
    CONSTRAINT traits_joins_by_check2 CHECK (((joins_by = 'design'::text) = (object_kind IS NULL))),
    CONSTRAINT traits_column_name_check CHECK ((column_name ~ '^[a-z][a-z0-9_]*$'::text)),
    CONSTRAINT traits_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT traits_joins_by_check CHECK ((joins_by = ANY (ARRAY['id'::text, 'object'::text, 'grantee'::text, 'design'::text]))),
    CONSTRAINT traits_key_check CHECK ((key ~ '^[a-z][a-z0-9_]*$'::text)),
    CONSTRAINT traits_table_name_check CHECK ((table_name ~ '^[a-z][a-z0-9_]*\.[a-z][a-z0-9_]*$'::text)),
    CONSTRAINT traits_engine_object_kind_key_key UNIQUE NULLS NOT DISTINCT (engine, object_kind, key),
    CONSTRAINT traits_pkey PRIMARY KEY (id),
    CONSTRAINT traits_engine_fkey FOREIGN KEY (engine) REFERENCES cortex.engines(id) ON DELETE CASCADE,
    CONSTRAINT traits_object_kind_fkey FOREIGN KEY (object_kind) REFERENCES cortex.object_kinds(id) ON DELETE CASCADE
);

COMMENT ON TABLE knowledge.traits IS 'a column of an engine''s design tables a rule may test (a table''s collation, the sql_mode a routine was made under, an event''s time zone, a privilege an account holds, a setting of the instance), registered by the engine with how its table reaches what is judged, so every trait condition names a real column and the evaluator joins it without a special case.';

COMMENT ON COLUMN knowledge.traits.id IS 'a UUIDv7 made with its row';

COMMENT ON COLUMN knowledge.traits.engine IS 'the engine whose design tables hold it';

COMMENT ON COLUMN knowledge.traits.object_kind IS 'the kind of object it belongs to (mysql/event); NULL for a trait of the whole instance (joins_by design)';

COMMENT ON COLUMN knowledge.traits.key IS 'as rules name it (time_zone)';

COMMENT ON COLUMN knowledge.traits.table_name IS 'the table holding it (engine_mysql.events; cortex.objects for what every object has)';

COMMENT ON COLUMN knowledge.traits.column_name IS 'its column (time_zone)';

COMMENT ON COLUMN knowledge.traits.joins_by IS 'how a row of its table reaches what is judged: id (the row is the object, its id the object''s), object (its object column), grantee (its grantee column, the account), design (its design: one instance per design)';

CREATE INDEX traits_object_kind ON knowledge.traits USING btree (object_kind);

GRANT SELECT ON TABLE knowledge.traits TO cortex_service;
GRANT SELECT ON TABLE knowledge.traits TO cortex_agent;
GRANT SELECT ON TABLE knowledge.traits TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE knowledge.traits TO knowledge_service;
GRANT INSERT,DELETE,UPDATE ON TABLE knowledge.traits TO cortex_owner;
GRANT SELECT,REFERENCES ON TABLE knowledge.traits TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.traits TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.traits TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.traits TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.traits TO ui_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE knowledge.traits TO engine_mysql_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE knowledge.traits TO engine_mysql_service;
RESET SESSION AUTHORIZATION;

RESET ROLE;
