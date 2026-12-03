--
-- Name: constraints; Type: TABLE; Schema: cortex; Owner: cortex_owner
--

CREATE TABLE cortex.constraints (
    id uuid DEFAULT uuidv7() NOT NULL,
    design uuid NOT NULL,
    object uuid NOT NULL,
    "position" integer NOT NULL,
    name text,
    kind text NOT NULL,
    expression text,
    to_object uuid,
    on_delete text,
    on_update text,
    enforced boolean DEFAULT true NOT NULL,
    "deferrable" boolean DEFAULT false NOT NULL,
    initially_deferred boolean DEFAULT false NOT NULL,
    to_namespace text,
    to_name text,
    CONSTRAINT constraints_check CHECK (((kind = 'check'::text) = (expression IS NOT NULL))),
    CONSTRAINT constraints_check2 CHECK (((kind = 'foreign'::text) OR ((on_delete IS NULL) AND (on_update IS NULL)))),
    CONSTRAINT constraints_check3 CHECK (("deferrable" OR (NOT initially_deferred))),
    CONSTRAINT constraints_foreign_target CHECK (
CASE
    WHEN (kind = 'foreign'::text) THEN ((num_nonnulls(to_object, to_name) = 1) AND ((to_namespace IS NULL) OR (to_name IS NOT NULL)))
    ELSE (num_nonnulls(to_object, to_name, to_namespace) = 0)
END),
    CONSTRAINT constraints_id_check CHECK ((uuid_extract_version(id) = 7)),
    CONSTRAINT constraints_kind_check CHECK ((kind = ANY (ARRAY['primary'::text, 'unique'::text, 'check'::text, 'foreign'::text]))),
    CONSTRAINT constraints_on_delete_check CHECK ((on_delete = ANY (ARRAY['no_action'::text, 'restrict'::text, 'cascade'::text, 'set_null'::text, 'set_default'::text]))),
    CONSTRAINT constraints_on_update_check CHECK ((on_update = ANY (ARRAY['no_action'::text, 'restrict'::text, 'cascade'::text, 'set_null'::text, 'set_default'::text]))),
    CONSTRAINT constraints_position_check CHECK (("position" >= 1)),
    CONSTRAINT constraints_to_name_check CHECK ((length(to_name) >= 1)),
    CONSTRAINT constraints_to_namespace_check CHECK ((length(to_namespace) >= 1))
);


ALTER TABLE cortex.constraints OWNER TO cortex_owner;

--
-- Name: TABLE constraints; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON TABLE cortex.constraints IS 'a table''s primary key, unique keys, checks and foreign keys, with what every engine says of them; what only one engine has (an exclusion constraint, a NOT NULL constraint by name) is its plugin''s.';

--
-- Name: COLUMN constraints.id; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.constraints.id IS 'a UUIDv7 made with its row, kept when the name changes';

--
-- Name: COLUMN constraints.design; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.constraints.design IS 'the design';

--
-- Name: COLUMN constraints.object; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.constraints.object IS 'the table it is on';

--
-- Name: COLUMN constraints."position"; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.constraints."position" IS 'its place among the table''s constraints, as the server lists them';

--
-- Name: COLUMN constraints.name; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.constraints.name IS 'its name; NULL where the engine gives it none';

--
-- Name: COLUMN constraints.kind; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.constraints.kind IS 'what it is';

--
-- Name: COLUMN constraints.expression; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.constraints.expression IS 'a check''s expression, as the engine writes it; NULL otherwise';

--
-- Name: COLUMN constraints.to_object; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.constraints.to_object IS 'the table a foreign key refers to; NULL otherwise';

--
-- Name: COLUMN constraints.on_delete; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.constraints.on_delete IS 'what a foreign key does when the row it refers to is deleted; NULL otherwise';

--
-- Name: COLUMN constraints.on_update; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.constraints.on_update IS 'what a foreign key does when the key it refers to changes; NULL otherwise';

--
-- Name: COLUMN constraints.enforced; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.constraints.enforced IS 'false for one the database holds but does not enforce (NOT ENFORCED)';

--
-- Name: COLUMN constraints."deferrable"; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.constraints."deferrable" IS 'true when it may be checked at the end of a transaction';

--
-- Name: COLUMN constraints.initially_deferred; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.constraints.initially_deferred IS 'true when it is checked at the end unless said otherwise';

--
-- Name: COLUMN constraints.to_namespace; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.constraints.to_namespace IS 'for a foreign key to a table not in the design, the namespace that holds it, as the server names it; NULL otherwise';

--
-- Name: COLUMN constraints.to_name; Type: COMMENT; Schema: cortex; Owner: cortex_owner
--

COMMENT ON COLUMN cortex.constraints.to_name IS 'for a foreign key to a table not in the design, its name, as the server holds it; NULL otherwise';

--
-- Data for Name: constraints; Type: TABLE DATA; Schema: cortex; Owner: cortex_owner
--

COPY cortex.constraints (id, design, object, "position", name, kind, expression, to_object, on_delete, on_update, enforced, "deferrable", initially_deferred, to_namespace, to_name) FROM stdin;
\.

--
-- Name: constraints constraints_design_id_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.constraints
    ADD CONSTRAINT constraints_design_id_key UNIQUE (design, id);

--
-- Name: constraints constraints_object_position_key; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.constraints
    ADD CONSTRAINT constraints_object_position_key UNIQUE (object, "position") DEFERRABLE INITIALLY DEFERRED;

--
-- Name: constraints constraints_pkey; Type: CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.constraints
    ADD CONSTRAINT constraints_pkey PRIMARY KEY (id);

--
-- Name: constraints_object; Type: INDEX; Schema: cortex; Owner: cortex_owner
--

CREATE INDEX constraints_object ON cortex.constraints USING btree (design, object);

--
-- Name: constraints_to_object; Type: INDEX; Schema: cortex; Owner: cortex_owner
--

CREATE INDEX constraints_to_object ON cortex.constraints USING btree (design, to_object);

--
-- Name: constraints constraint_columns_target_matches; Type: TRIGGER; Schema: cortex; Owner: cortex_owner
--

CREATE CONSTRAINT TRIGGER constraint_columns_target_matches AFTER INSERT OR UPDATE OF kind, to_object, to_name ON cortex.constraints DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN ((new.kind = 'foreign'::text)) EXECUTE FUNCTION cortex.constraint_columns_target_matches();

--
-- Name: constraints log_row; Type: TRIGGER; Schema: cortex; Owner: cortex_owner
--

CREATE TRIGGER log_row AFTER INSERT OR DELETE OR UPDATE ON cortex.constraints FOR EACH ROW EXECUTE FUNCTION cortex.log_row();

--
-- Name: constraints constraints_design_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.constraints
    ADD CONSTRAINT constraints_design_fkey FOREIGN KEY (design) REFERENCES cortex.designs(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: constraints constraints_design_object_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.constraints
    ADD CONSTRAINT constraints_design_object_fkey FOREIGN KEY (design, object) REFERENCES cortex.objects(design, id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

--
-- Name: constraints constraints_design_to_object_fkey; Type: FK CONSTRAINT; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE ONLY cortex.constraints
    ADD CONSTRAINT constraints_design_to_object_fkey FOREIGN KEY (design, to_object) REFERENCES cortex.objects(design, id) ON DELETE RESTRICT DEFERRABLE INITIALLY DEFERRED;

--
-- Name: constraints; Type: ROW SECURITY; Schema: cortex; Owner: cortex_owner
--

ALTER TABLE cortex.constraints ENABLE ROW LEVEL SECURITY;

--
-- Name: constraints everyone; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY everyone ON cortex.constraints TO cortex_owner, cortex_service, cortex_agent, cortex_reader USING (true) WITH CHECK (true);

--
-- Name: constraints own_engine; Type: POLICY; Schema: cortex; Owner: cortex_owner
--

CREATE POLICY own_engine ON cortex.constraints USING ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of))) WITH CHECK ((design IN ( SELECT cortex.designs_of(CURRENT_USER) AS designs_of)));

--
-- Name: TABLE constraints; Type: ACL; Schema: cortex; Owner: cortex_owner
--

GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.constraints TO cortex_service;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.constraints TO cortex_agent;
GRANT SELECT ON TABLE cortex.constraints TO cortex_reader;
GRANT REFERENCES ON TABLE cortex.constraints TO insight_owner;
GRANT SELECT ON TABLE cortex.constraints TO insight_service;
GRANT REFERENCES ON TABLE cortex.constraints TO knowledge_owner;
GRANT SELECT ON TABLE cortex.constraints TO knowledge_service;
GRANT REFERENCES ON TABLE cortex.constraints TO ui_owner;
GRANT SELECT ON TABLE cortex.constraints TO ui_service;
GRANT REFERENCES ON TABLE cortex.constraints TO engine_mysql_owner;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE cortex.constraints TO engine_mysql_service;

