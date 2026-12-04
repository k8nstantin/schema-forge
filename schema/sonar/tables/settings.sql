-- sonar.settings: the table whole, made as its owner, every key inline; no ALTER but row security, which
-- CREATE TABLE cannot turn on (decision no-migrations-ever: every deployment drops and recreates it from this file)
SET ROLE sonar_owner;

CREATE TABLE sonar.settings (
    id text NOT NULL,
    engine text,
    name text NOT NULL,
    value_type text NOT NULL,
    default_integer bigint,
    default_number numeric,
    default_text text,
    default_boolean boolean,
    minimum numeric,
    maximum numeric,
    unit text,
    meaning text NOT NULL,
    "position" numeric NOT NULL,
    CONSTRAINT settings_check CHECK (((engine IS NULL) = (POSITION(('/'::text) IN (id)) = 0))),
    CONSTRAINT settings_check1 CHECK (((engine IS NULL) OR (id ~~ ((engine || '/'::text) || '%'::text)))),
    CONSTRAINT settings_check2 CHECK ((((value_type = 'integer'::text) OR (default_integer IS NULL)) AND ((value_type = 'number'::text) OR (default_number IS NULL)) AND ((value_type = 'text'::text) OR (default_text IS NULL)) AND ((value_type = 'boolean'::text) OR (default_boolean IS NULL)))),
    CONSTRAINT settings_check3 CHECK ((((minimum IS NULL) AND (maximum IS NULL)) OR (value_type = ANY (ARRAY['integer'::text, 'number'::text])))),
    CONSTRAINT settings_check4 CHECK (((minimum IS NULL) OR (maximum IS NULL) OR (minimum <= maximum))),
    CONSTRAINT settings_id_check CHECK ((id ~ '^([a-z][a-z0-9_]*/)?[a-z][a-z0-9_]*$'::text)),
    CONSTRAINT settings_meaning_check CHECK ((length(meaning) >= 1)),
    CONSTRAINT settings_name_check CHECK ((length(name) >= 1)),
    CONSTRAINT settings_position_check CHECK (("position" > (0)::numeric)),
    CONSTRAINT settings_unit_check CHECK ((length(unit) >= 1)),
    CONSTRAINT settings_value_type_check CHECK ((value_type = ANY (ARRAY['integer'::text, 'number'::text, 'text'::text, 'boolean'::text]))),
    CONSTRAINT settings_id_value_type_key UNIQUE (id, value_type),
    CONSTRAINT settings_pkey PRIMARY KEY (id),
    CONSTRAINT settings_engine_fkey FOREIGN KEY (engine) REFERENCES cortex.engines(id) ON DELETE CASCADE
);

COMMENT ON TABLE sonar.settings IS 'every setting Sonar reads, declared once: every engine''s (no engine), or one engine''s own (its id prefixed with the engine''s); a new setting is a row, never a column; no maximum is set here: the person sets what their hardware and their source take, in the app (docs/reading_a_source.xml)';

COMMENT ON COLUMN sonar.settings.id IS 'its id: sessions, or mysql/pause_above';

COMMENT ON COLUMN sonar.settings.engine IS 'the engine whose setting it is; NULL for every engine''s';

COMMENT ON COLUMN sonar.settings.name IS 'as people say it';

COMMENT ON COLUMN sonar.settings.value_type IS 'integer, number, text or boolean: which value column a value of it fills';

COMMENT ON COLUMN sonar.settings.default_integer IS 'its default, an integer one''s; NULL when its engine works the default out (from its probe)';

COMMENT ON COLUMN sonar.settings.default_number IS 'its default, a number one''s';

COMMENT ON COLUMN sonar.settings.default_text IS 'its default, a text one''s';

COMMENT ON COLUMN sonar.settings.default_boolean IS 'its default, a boolean one''s';

COMMENT ON COLUMN sonar.settings.minimum IS 'the least value it takes, where less means nothing runs; NULL: no floor';

COMMENT ON COLUMN sonar.settings.maximum IS 'the most it takes; NULL: no ceiling (none is set by the install)';

COMMENT ON COLUMN sonar.settings.unit IS 'its unit (sessions, names, ms, s, threads); NULL for a count of nothing';

COMMENT ON COLUMN sonar.settings.meaning IS 'what it does, in words';

COMMENT ON COLUMN sonar.settings."position" IS 'its place on the settings screen: lowest first';

CREATE INDEX settings_engine ON sonar.settings USING btree (engine);

ALTER TABLE sonar.settings ENABLE ROW LEVEL SECURITY;

CREATE POLICY everyone ON sonar.settings TO cortex_owner, cortex_service, cortex_agent, cortex_reader, sonar_service USING (true) WITH CHECK (true);

GRANT SELECT ON TABLE sonar.settings TO cortex_service;
GRANT SELECT ON TABLE sonar.settings TO sonar_service;
GRANT SELECT ON TABLE sonar.settings TO cortex_agent;
GRANT SELECT ON TABLE sonar.settings TO cortex_reader;
GRANT REFERENCES ON TABLE sonar.settings TO engine_mysql_owner;

COPY sonar.settings (id, engine, name, value_type, default_integer, default_number, minimum, maximum, unit, meaning, "position") FROM stdin;
sessions	\N	Sessions at once	integer	1	\N	1	\N	sessions	how many sessions work at once, each taking the next item: capture, populate and check alike	1
batch	\N	Names per catalog batch	integer	500	\N	1	\N	names	how many objects one catalog query names	2
check_every	\N	Load checked every	integer	1000	\N	1	\N	ms	how often the source's load is asked for while a stage runs	3
nice_ratio	\N	Rest after each item	number	\N	0	0	\N	\N	a session rests this many times the time an item took before the next	4
statement_limit	\N	A statement's time limit	integer	10000	\N	1	\N	ms	the longest one statement may run on the source	5
lock_wait	\N	A lock wait	integer	5	\N	1	\N	s	the longest a statement waits for a lock before it is given up and tried again later	6
tries	\N	Tries of an item	integer	3	\N	1	\N	\N	how many times an item refused for a lock wait is tried	7
keep_captures	\N	Captures kept per schema	integer	\N	\N	1	\N	captures	how many of a schema's captures are kept, newest first; NULL: every one	8
pause_above	\N	Pause above	number	\N	\N	0	\N	\N	every session waits while the source's load, by its engine's measure, is above it; NULL: the probe's reading plus a fifth	9
stop_above	\N	Stop above	number	\N	\N	0	\N	\N	the stage stops, keeping what it did, when the source's load, by its engine's measure, is above it; NULL: double the probe's reading	10
\.

COPY sonar.settings (id, engine, name, value_type, default_text, meaning, "position") FROM stdin;
mysql/load_measure	mysql	Load measured by	text	Threads_running	the status variable a MySQL source's load is read from, against pause_above and stop_above	20
\.

RESET ROLE;
