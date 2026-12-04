-- sonar.steps: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE sonar_owner;

CREATE TABLE sonar.steps (
    id text NOT NULL,
    engine text NOT NULL,
    stage text NOT NULL,
    step text NOT NULL,
    name text NOT NULL,
    short text NOT NULL,
    "position" numeric NOT NULL,
    function text,
    CONSTRAINT steps_check CHECK ((id = ((((engine || '/'::text) || stage) || '/'::text) || step))),
    CONSTRAINT steps_check1 CHECK (((stage = 'capture'::text) = (function IS NULL))),
    CONSTRAINT steps_function_check CHECK ((function ~ '^[a-z][a-z0-9_]*\.[a-z][a-z0-9_]*$'::text)),
    CONSTRAINT steps_name_check CHECK ((length(name) >= 1)),
    CONSTRAINT steps_position_check CHECK (("position" > (0)::numeric)),
    CONSTRAINT steps_short_check CHECK ((length(short) >= 1)),
    CONSTRAINT steps_stage_check CHECK ((stage = ANY (ARRAY['capture'::text, 'populate'::text, 'check'::text]))),
    CONSTRAINT steps_step_check CHECK ((step ~ '^[a-z][a-z0-9_]*$'::text)),
    CONSTRAINT steps_engine_stage_position_key UNIQUE (engine, stage, "position"),
    CONSTRAINT steps_engine_stage_step_key UNIQUE (engine, stage, step),
    CONSTRAINT steps_pkey PRIMARY KEY (id),
    CONSTRAINT steps_engine_fkey FOREIGN KEY (engine) REFERENCES cortex.engines(id) ON DELETE CASCADE
);

COMMENT ON TABLE sonar.steps IS 'the steps of each of Sonar''s stages (capture, populate, check), as each engine declares them, in order: the gears the screen turns and the steps its terminal names; an engine''s new step is a row (docs/reading_a_source.xml)';

COMMENT ON COLUMN sonar.steps.id IS 'its id: <engine>/<stage>/<step>';

COMMENT ON COLUMN sonar.steps.engine IS 'the engine that declares it';

COMMENT ON COLUMN sonar.steps.stage IS 'capture, populate or check: Sonar''s stages, each its own process';

COMMENT ON COLUMN sonar.steps.step IS 'the engine''s id for it, as an item names its step';

COMMENT ON COLUMN sonar.steps.name IS 'its name in words (Views & Routines)';

COMMENT ON COLUMN sonar.steps.short IS 'its short name, a gear''s label (Views/Proc)';

COMMENT ON COLUMN sonar.steps."position" IS 'its place in its stage: lowest first';

COMMENT ON COLUMN sonar.steps.function IS 'a populate''s or a check''s step: the store''s function that does one item of it, schema-qualified (engine_mysql.populate_columns), which Sonar calls item by item and names nothing else; NULL for a capture''s step, which the engine''s driver runs against the source';

ALTER TABLE sonar.steps ENABLE ROW LEVEL SECURITY;

CREATE POLICY everyone ON sonar.steps TO cortex_owner, cortex_service, cortex_agent, cortex_reader, sonar_service USING (true) WITH CHECK (true);

GRANT SELECT ON TABLE sonar.steps TO cortex_service;
GRANT SELECT ON TABLE sonar.steps TO sonar_service;
GRANT SELECT ON TABLE sonar.steps TO cortex_agent;
GRANT SELECT ON TABLE sonar.steps TO cortex_reader;

COPY sonar.steps (id, engine, stage, step, name, short, "position", function) FROM stdin;
mysql/capture/settings	mysql	capture	settings	Connect & Settings	Connect	1	\N
mysql/capture/tables	mysql	capture	tables	Tables	Tables	2	\N
mysql/capture/views_routines	mysql	capture	views_routines	Views & Routines	Views/Proc	3	\N
mysql/capture/triggers_events	mysql	capture	triggers_events	Triggers & Events	Triggers	4	\N
mysql/capture/keys	mysql	capture	keys	Keys & Cross-Links	Keys	5	\N
mysql/populate/databases	mysql	populate	databases	Databases	Databases	1	engine_mysql.populate_databases
mysql/populate/objects	mysql	populate	objects	Objects	Objects	2	engine_mysql.populate_objects
mysql/populate/columns	mysql	populate	columns	Columns	Columns	3	engine_mysql.populate_columns
mysql/populate/keys	mysql	populate	keys	Keys	Keys	4	engine_mysql.populate_keys
mysql/populate/indexes	mysql	populate	indexes	Indexes	Indexes	5	engine_mysql.populate_indexes
mysql/populate/details	mysql	populate	details	The engine's details	Details	6	engine_mysql.populate_details
mysql/populate/dependencies	mysql	populate	dependencies	Dependencies	Links	7	engine_mysql.populate_dependencies
mysql/check/objects	mysql	check	objects	Every object against the source	Check	1	engine_mysql.count_in_store
\.

RESET ROLE;
