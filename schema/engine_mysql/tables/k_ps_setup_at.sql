--
-- Name: k_ps_setup_at; Type: TABLE; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE TABLE engine_mysql.k_ps_setup_at (
    id uuid DEFAULT uuidv7() NOT NULL,
    subject uuid NOT NULL,
    build uuid NOT NULL,
    state text NOT NULL,
    written_by uuid NOT NULL,
    harvest uuid,
    passage uuid,
    superseded_by uuid,
    setup text,
    enabled boolean,
    timed boolean,
    history boolean,
    properties text,
    flags text,
    volatility integer,
    documentation text,
    level text,
    frequency integer,
    meter text,
    metric_type text,
    num_type text,
    unit text,
    description text,
    timer_name text,
    CONSTRAINT k_ps_setup_at_check CHECK (((state <> 'documented'::text) OR (passage IS NOT NULL))),
    CONSTRAINT k_ps_setup_at_check1 CHECK (((state <> ALL (ARRAY['proven'::text, 'absent'::text])) OR (harvest IS NOT NULL))),
    CONSTRAINT k_ps_setup_at_check2 CHECK (((state <> 'contradicted'::text) OR ((passage IS NOT NULL) AND (harvest IS NOT NULL)))),
    CONSTRAINT k_ps_setup_at_check3 CHECK (((state = 'absent'::text) = (setup IS NULL))),
    CONSTRAINT k_ps_setup_at_check4 CHECK (((state <> 'absent'::text) OR (num_nonnulls(enabled, timed, history, properties, flags, volatility, documentation, level, frequency, meter, metric_type, num_type, unit, description, timer_name) = 0))),
    CONSTRAINT k_ps_setup_at_check5 CHECK ((superseded_by IS DISTINCT FROM id)),
    CONSTRAINT k_ps_setup_at_frequency_check CHECK ((frequency >= 0)),
    CONSTRAINT k_ps_setup_at_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT k_ps_setup_at_level_check CHECK ((level = ANY (ARRAY['none'::text, 'error'::text, 'warn'::text, 'info'::text, 'debug'::text]))),
    CONSTRAINT k_ps_setup_at_num_type_check CHECK ((num_type = ANY (ARRAY['INTEGER'::text, 'DOUBLE'::text]))),
    CONSTRAINT k_ps_setup_at_setup_check CHECK ((setup = ANY (ARRAY['instrument'::text, 'consumer'::text, 'thread'::text, 'logger'::text, 'meter'::text, 'metric'::text, 'actor'::text, 'object'::text, 'timer'::text]))),
    CONSTRAINT k_ps_setup_at_state_check CHECK ((state = ANY (ARRAY['proven'::text, 'documented'::text, 'contradicted'::text, 'absent'::text])))
);


ALTER TABLE engine_mysql.k_ps_setup_at OWNER TO engine_mysql_owner;

--
-- Name: TABLE k_ps_setup_at; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON TABLE engine_mysql.k_ps_setup_at IS 'a performance_schema setup entry as of one build (instrument, consumer, thread, logger, meter, metric, actor, object, timer), as a fresh server has it';

--
-- Name: COLUMN k_ps_setup_at.id; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_ps_setup_at.id IS 'a UUIDv7 made with its row';

--
-- Name: COLUMN k_ps_setup_at.subject; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_ps_setup_at.subject IS 'the subject it is a fact of (knowledge.subjects)';

--
-- Name: COLUMN k_ps_setup_at.build; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_ps_setup_at.build IS 'the build it is a fact of';

--
-- Name: COLUMN k_ps_setup_at.state; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_ps_setup_at.state IS 'proven: the build''s own server said so; documented: only a document says so; contradicted: a document says otherwise, the server''s value kept here; absent: a complete harvest of the build does not list it';

--
-- Name: COLUMN k_ps_setup_at.written_by; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_ps_setup_at.written_by IS 'the refresher''s stage run that wrote it';

--
-- Name: COLUMN k_ps_setup_at.harvest; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_ps_setup_at.harvest IS 'the harvest that listed it, or, when absent, the complete harvest that did not';

--
-- Name: COLUMN k_ps_setup_at.passage; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_ps_setup_at.passage IS 'the passage that documents it, or contradicts the server';

--
-- Name: COLUMN k_ps_setup_at.superseded_by; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_ps_setup_at.superseded_by IS 'the newer row that replaces it; NULL for the fact in force';

--
-- Name: COLUMN k_ps_setup_at.setup; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_ps_setup_at.setup IS 'which setup table it is of: instrument (setup_instruments), consumer, thread, logger, meter, metric (8.4 and later), actor, object, timer (5.7); the subject is named "<setup> <its name>" (instrument wait/io/file/sql/binlog)';

--
-- Name: COLUMN k_ps_setup_at.enabled; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_ps_setup_at.enabled IS 'ENABLED on a fresh server; NULL where the setup has none (a logger, a metric, a timer)';

--
-- Name: COLUMN k_ps_setup_at.timed; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_ps_setup_at.timed IS 'TIMED on a fresh server (an instrument, an object); NULL where the build gives none';

--
-- Name: COLUMN k_ps_setup_at.history; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_ps_setup_at.history IS 'HISTORY on a fresh server (a thread, an actor)';

--
-- Name: COLUMN k_ps_setup_at.properties; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_ps_setup_at.properties IS 'PROPERTIES as the build lists them (an instrument, a thread; 8.0 and later)';

--
-- Name: COLUMN k_ps_setup_at.flags; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_ps_setup_at.flags IS 'FLAGS as the build lists them (an instrument; 8.0 and later)';

--
-- Name: COLUMN k_ps_setup_at.volatility; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_ps_setup_at.volatility IS 'VOLATILITY (an instrument, a thread; 8.0 and later)';

--
-- Name: COLUMN k_ps_setup_at.documentation; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_ps_setup_at.documentation IS 'what it measures, as the build documents it (an instrument, a thread; 8.0 and later); NULL where none';

--
-- Name: COLUMN k_ps_setup_at.level; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_ps_setup_at.level IS 'a logger''s LEVEL on a fresh server (8.4 and later)';

--
-- Name: COLUMN k_ps_setup_at.frequency; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_ps_setup_at.frequency IS 'a meter''s FREQUENCY in seconds (8.4 and later)';

--
-- Name: COLUMN k_ps_setup_at.meter; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_ps_setup_at.meter IS 'a metric''s meter (8.4 and later)';

--
-- Name: COLUMN k_ps_setup_at.metric_type; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_ps_setup_at.metric_type IS 'a metric''s METRIC_TYPE as the build gives it (8.4 and later)';

--
-- Name: COLUMN k_ps_setup_at.num_type; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_ps_setup_at.num_type IS 'a metric''s NUM_TYPE: INTEGER or DOUBLE (8.4 and later)';

--
-- Name: COLUMN k_ps_setup_at.unit; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_ps_setup_at.unit IS 'a metric''s UNIT, as the build gives it (8.4 and later)';

--
-- Name: COLUMN k_ps_setup_at.description; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_ps_setup_at.description IS 'a logger''s, meter''s or metric''s DESCRIPTION (8.4 and later)';

--
-- Name: COLUMN k_ps_setup_at.timer_name; Type: COMMENT; Schema: engine_mysql; Owner: engine_mysql_owner
--

COMMENT ON COLUMN engine_mysql.k_ps_setup_at.timer_name IS 'a timer''s TIMER_NAME on a fresh server (5.7''s setup_timers)';

--
-- Data for Name: k_ps_setup_at; Type: TABLE DATA; Schema: engine_mysql; Owner: engine_mysql_owner
--

COPY engine_mysql.k_ps_setup_at (id, subject, build, state, written_by, harvest, passage, superseded_by, setup, enabled, timed, history, properties, flags, volatility, documentation, level, frequency, meter, metric_type, num_type, unit, description, timer_name) FROM stdin;
\.

--
-- Name: k_ps_setup_at k_ps_setup_at_pkey; Type: CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_ps_setup_at
    ADD CONSTRAINT k_ps_setup_at_pkey PRIMARY KEY (id);

--
-- Name: k_ps_setup_at_in_force; Type: INDEX; Schema: engine_mysql; Owner: engine_mysql_owner
--

CREATE UNIQUE INDEX k_ps_setup_at_in_force ON engine_mysql.k_ps_setup_at USING btree (subject, build) WHERE (superseded_by IS NULL);

--
-- Name: k_ps_setup_at k_ps_setup_at_build_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_ps_setup_at
    ADD CONSTRAINT k_ps_setup_at_build_fkey FOREIGN KEY (build) REFERENCES knowledge.builds(id);

--
-- Name: k_ps_setup_at k_ps_setup_at_harvest_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_ps_setup_at
    ADD CONSTRAINT k_ps_setup_at_harvest_fkey FOREIGN KEY (harvest) REFERENCES knowledge.harvests(id);

--
-- Name: k_ps_setup_at k_ps_setup_at_passage_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_ps_setup_at
    ADD CONSTRAINT k_ps_setup_at_passage_fkey FOREIGN KEY (passage) REFERENCES knowledge.passages(id);

--
-- Name: k_ps_setup_at k_ps_setup_at_subject_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_ps_setup_at
    ADD CONSTRAINT k_ps_setup_at_subject_fkey FOREIGN KEY (subject) REFERENCES knowledge.subjects(id);

--
-- Name: k_ps_setup_at k_ps_setup_at_superseded_by_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_ps_setup_at
    ADD CONSTRAINT k_ps_setup_at_superseded_by_fkey FOREIGN KEY (superseded_by) REFERENCES engine_mysql.k_ps_setup_at(id) DEFERRABLE INITIALLY DEFERRED;

--
-- Name: k_ps_setup_at k_ps_setup_at_written_by_fkey; Type: FK CONSTRAINT; Schema: engine_mysql; Owner: engine_mysql_owner
--

ALTER TABLE ONLY engine_mysql.k_ps_setup_at
    ADD CONSTRAINT k_ps_setup_at_written_by_fkey FOREIGN KEY (written_by) REFERENCES knowledge.stage_runs(id);

--
-- Name: TABLE k_ps_setup_at; Type: ACL; Schema: engine_mysql; Owner: engine_mysql_owner
--

GRANT SELECT ON TABLE engine_mysql.k_ps_setup_at TO cortex_service;
GRANT SELECT ON TABLE engine_mysql.k_ps_setup_at TO cortex_agent;
GRANT SELECT ON TABLE engine_mysql.k_ps_setup_at TO cortex_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE engine_mysql.k_ps_setup_at TO engine_mysql_service;
GRANT INSERT,DELETE,UPDATE ON TABLE engine_mysql.k_ps_setup_at TO cortex_owner;
GRANT SELECT,REFERENCES ON TABLE engine_mysql.k_ps_setup_at TO cortex_owner WITH GRANT OPTION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_ps_setup_at TO insight_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_ps_setup_at TO insight_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_ps_setup_at TO knowledge_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_ps_setup_at TO knowledge_service;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT REFERENCES ON TABLE engine_mysql.k_ps_setup_at TO ui_owner;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION cortex_owner;
GRANT SELECT ON TABLE engine_mysql.k_ps_setup_at TO ui_service;
RESET SESSION AUTHORIZATION;

